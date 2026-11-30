import Foundation
@testable import NotchUsageCore

/// Client HTTP factice : enregistre les requêtes et rejoue des réponses dans l'ordre.
actor StubHTTPClient: HTTPClient {
    private(set) var requests: [URLRequest] = []
    private var queue: [Result<HTTPResponse, Error>]

    init(_ responses: [Result<HTTPResponse, Error>]) { queue = responses }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        requests.append(request)
        guard !queue.isEmpty else { fatalError("StubHTTPClient : plus de réponse en file") }
        return try queue.removeFirst().get()
    }

    func lastRequest() -> URLRequest? { requests.last }
}

extension HTTPResponse {
    static func ok(_ body: Data, contentType: String = "application/json", headers: [String: String] = [:]) -> HTTPResponse {
        var h = headers
        h["content-type"] = contentType
        return HTTPResponse(status: 200, headers: h, body: body)
    }
    static func status(_ code: Int, body: Data = Data(), headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(status: code, headers: headers, body: body)
    }
}

/// Magasin d'identifiants en mémoire.
final class MemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [CredentialKey: String]
    init(_ values: [CredentialKey: String] = [:]) { self.values = values }
    func read(_ key: CredentialKey) throws -> String? { lock.withLock { values[key] } }
    func write(_ value: String, for key: CredentialKey) throws { lock.withLock { values[key] = value } }
    func delete(_ key: CredentialKey) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}

/// Persistance en mémoire du relevé et des historiques.
final class MemorySnapshotStore: SnapshotStore, @unchecked Sendable {
    private let lock = NSLock()
    var snapshot: UsageSnapshot?
    var history: UsageHistory?
    var hourly: HourlyHistory?
    private(set) var wiped = false
    init(snapshot: UsageSnapshot? = nil) { self.snapshot = snapshot }
    func loadSnapshot() throws -> UsageSnapshot? { lock.withLock { snapshot } }
    func saveSnapshot(_ s: UsageSnapshot) throws { lock.withLock { snapshot = s } }
    func loadHistory() throws -> UsageHistory? { lock.withLock { history } }
    func saveHistory(_ h: UsageHistory) throws { lock.withLock { history = h } }
    func loadHourlyHistory() throws -> HourlyHistory? { lock.withLock { hourly } }
    func saveHourlyHistory(_ h: HourlyHistory) throws { lock.withLock { hourly = h } }
    func wipe() throws { lock.withLock { snapshot = nil; history = nil; hourly = nil; wiped = true } }
}

/// Fournisseur factice : séquence de résultats, compte les appels.
actor StubUsageProvider: UsageProvider {
    nonisolated let method: ConnectionMethod = .claudeCode
    private var results: [Result<UsageSnapshot, FetchError>]
    private(set) var calls = 0
    init(_ results: [Result<UsageSnapshot, FetchError>]) { self.results = results }
    func fetch() async throws(FetchError) -> UsageSnapshot {
        calls += 1
        let r = results.isEmpty ? results.last ?? .failure(.emptyBody) : results.removeFirst()
        if results.isEmpty, case .success = r { results = [r] } // dernier succès rejoué
        switch r {
        case .success(let s): return s
        case .failure(let e): throw e
        }
    }
}

/// Fournisseur dont la requête reste en vol jusqu'à `release()` : arrêt ou déconnexion pendant un relevé.
actor GatedUsageProvider: UsageProvider {
    nonisolated let method: ConnectionMethod = .claudeCode
    private let snapshot: UsageSnapshot
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private(set) var calls = 0
    /// Requêtes suspendues dans `fetch`, que `release()` libérera.
    var inFlight: Int { waiters.count }
    init(_ snapshot: UsageSnapshot) { self.snapshot = snapshot }
    func fetch() async throws(FetchError) -> UsageSnapshot {
        calls += 1
        await withCheckedContinuation { waiters.append($0) }
        return snapshot
    }
    func release() {
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

/// Attend qu'une condition devienne vraie, borné en temps réel. Un nombre fixe de `Task.yield()` ne suffit pas sur
/// un runner de CI chargé : la tâche observée peut ne pas encore avoir tourné.
func eventually(within timeout: Duration = .seconds(5), _ condition: () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return await condition()
}

/// Horloge pilotée par les tests : `sleep` suspend jusqu'à `advance`. Sans actor : un sommeil s'enregistre et
/// s'annule de façon synchrone, donc `pendingSleepers` dit vrai dès que `cancel()` est revenu.
final class TestClock: Clock, @unchecked Sendable {
    private let lock = NSLock()
    private var _current: Date
    private var sleepers: [(id: UUID, deadline: Date, continuation: CheckedContinuation<Void, Error>)] = []
    /// Vrai quand le système testé n'a plus rien à faire sans événement extérieur. Sans lui, `settle` retombe sur
    /// des `Task.yield()`, insuffisants sur un runner chargé.
    private var _isQuiescent: (@Sendable () async -> Bool)?

    init(start: Date = .iso("2026-11-01T10:00:00Z")) { _current = start }

    var now: Date { lock.withLock { _current } }
    var current: Date { now }
    var pendingSleepers: Int { lock.withLock { sleepers.count } }
    var isQuiescent: (@Sendable () async -> Bool)? {
        get { lock.withLock { _isQuiescent } }
        set { lock.withLock { _isQuiescent = newValue } }
    }

    func sleep(for duration: Duration, tolerance: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                lock.withLock {
                    // Annulé avant l'enregistrement : le gestionnaire d'annulation n'a rien trouvé à retirer.
                    if Task.isCancelled { c.resume(throwing: CancellationError()); return }
                    sleepers.append((id, _current.addingTimeInterval(duration.seconds), c))
                }
            }
        } onCancel: {
            let removed = lock.withLock { () -> CheckedContinuation<Void, Error>? in
                guard let i = sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return sleepers.remove(at: i).continuation
            }
            removed?.resume(throwing: CancellationError())
        }
    }

    /// Avance le temps et réveille les dormeurs échus, un par un, dans l'ordre des échéances ; chaque réveil est
    /// suivi d'un retour au repos, pour qu'un sommeil réarmé parte de la bonne heure.
    func advance(by seconds: TimeInterval) async {
        await settle()
        let target = now.addingTimeInterval(seconds)
        while let next = lock.withLock({ () -> CheckedContinuation<Void, Error>? in
            guard let s = sleepers.filter({ $0.deadline <= target }).min(by: { $0.deadline < $1.deadline }) else { return nil }
            sleepers.removeAll { $0.id == s.id }
            _current = max(_current, s.deadline)
            return s.continuation
        }) {
            next.resume()
            await settle()
        }
        lock.withLock { _current = target }
        await settle()
    }

    /// Laisse les tâches en cours progresser jusqu'au repos.
    func settle() async {
        if let isQuiescent {
            _ = await eventually { await isQuiescent() }
        } else {
            for _ in 0..<50 { await Task.yield() }
        }
    }
}

extension Duration {
    var seconds: TimeInterval {
        let c = components
        return TimeInterval(c.seconds) + TimeInterval(c.attoseconds) / 1e18
    }
}

func makeSnapshot(_ pairs: [(String, Double)], fetchedAt: Date = .iso("2026-11-01T10:00:00Z"), resetsAt: Date? = .iso("2026-11-01T14:00:00Z")) -> UsageSnapshot {
    UsageSnapshot(limits: pairs.map { id, pct in
        let kind: LimitKind = id == "session" ? .rollingFiveHour : (id == "weekly_all" ? .weeklyAll : .weeklyModel)
        let model = kind == .weeklyModel ? String(id.dropFirst("weekly_scoped:".count)) : nil
        return UsageLimit(id: id, kind: kind, modelName: model, utilization: pct, resetsAt: resetsAt)
    }, fetchedAt: fetchedAt)
}

/// Entrée Trousseau de Claude Code factice : contenu fixe, compte les lectures et leur mode.
final class StubClaudeCodeSource: ClaudeCodeCredentialSource, @unchecked Sendable {
    private let lock = NSLock()
    var json: Data?
    var exists: Bool
    /// L'entrée a été réécrite par Claude Code : macOS refuse la lecture sans dialogue, l'accorde avec.
    var deniesSilentReads = false
    private(set) var reads: [Bool] = []
    init(json: Data?, exists: Bool = true) { self.json = json; self.exists = exists }
    func entryExists() -> Bool { exists }
    func readRawJSON(interactive: Bool) async throws -> Data? {
        lock.withLock {
            reads.append(interactive)
            return !interactive && deniesSilentReads ? nil : json
        }
    }
}
