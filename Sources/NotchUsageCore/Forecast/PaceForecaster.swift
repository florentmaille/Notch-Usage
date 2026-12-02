import Foundation

/// Prévision de blocage à partir du rythme observé (feature 003, contrat forecast.md, research R1). 015 : les relevés
/// récents pèsent plus, et 10 min sans hausse valent une pause.
public enum PaceForecaster {
    /// Fenêtre d'observation, durée minimale entre premier et dernier relevé, trou maximal entre deux relevés.
    public static let window: TimeInterval = 3600
    public static let minimumSpan: TimeInterval = 600
    public static let maximumGap: TimeInterval = 1800
    /// Constante de temps de la pondération (015) : un relevé de 20 min pèse 1/e d'un relevé actuel, demi-vie ≈ 14 min.
    public static let recencyTau: TimeInterval = 1200
    /// Durée sans hausse au-delà de laquelle l'utilisateur est considéré en pause (015).
    public static let pauseSpan: TimeInterval = 600

    public static func forecast(readings: [Reading], resetsAt: Date?, now: Date) -> Forecast {
        let points = readings
            .filter { $0.at <= now && now.timeIntervalSince($0.at) <= window }
            .sorted { $0.at < $1.at }
        guard let first = points.first, let last = points.last, points.count >= 2 else { return .unavailable }
        guard last.at.timeIntervalSince(first.at) >= minimumSpan else { return .unavailable }
        for (a, b) in zip(points, points.dropFirst()) where b.at.timeIntervalSince(a.at) > maximumGap { return .unavailable }
        guard last.utilization < 100 else { return .unavailable }

        // Pause : aucune hausse depuis au moins `pauseSpan`. Une rafale passée ne doit pas annoncer un blocage.
        if let pauseStart = points.last(where: { $0.utilization < last.utilization })
            .flatMap({ below in points.first(where: { $0.at > below.at }) }) ?? points.first,
           last.at.timeIntervalSince(pauseStart.at) >= pauseSpan {
            return .holdsUntilReset
        }

        // Régression linéaire pondérée (moindres carrés, poids exp(x / τ)) : pente en points par seconde.
        let xs = points.map { $0.at.timeIntervalSince(now) }
        let ys = points.map(\.utilization)
        let ws = xs.map { exp($0 / recencyTau) }
        let sw = ws.reduce(0, +)
        let mx = zip(ws, xs).map(*).reduce(0, +) / sw
        let my = zip(ws, ys).map(*).reduce(0, +) / sw
        var sxy = 0.0, sxx = 0.0
        for ((x, y), w) in zip(zip(xs, ys), ws) { sxy += w * (x - mx) * (y - my); sxx += w * (x - mx) * (x - mx) }
        guard sxx > 0 else { return .unavailable }
        let slope = sxy / sxx
        guard slope > 0 else { return .holdsUntilReset }

        let blockAt = now.addingTimeInterval((100 - last.utilization) / slope)
        // Sans heure de reset, rien ne dit qu'il arrive avant le blocage : pas de prévision, les seuils reprennent la main.
        guard let resetsAt else { return .unavailable }
        return blockAt < resetsAt ? .blockAt(blockAt) : .holdsUntilReset
    }

    /// Durée d'une période hebdomadaire et part écoulée minimale avant d'extrapoler (016).
    public static let weekPeriod: TimeInterval = 7 * 24 * 3600
    public static let weeklyMinimumElapsed: TimeInterval = 12 * 3600
    /// Tranches de 24 h : toujours un jour et une nuit, le rythme ne dépend pas de l'heure où on le calcule.
    public static let weeklySlice: TimeInterval = 24 * 3600
    /// Demi-vie du poids d'une tranche : celle d'hier pèse moitié moins que les dernières 24 h.
    public static let weeklyHalfLife: TimeInterval = 24 * 3600

    /// Rythme hebdomadaire en points par seconde : moyenne des consommations par tranche de 24 h depuis maintenant,
    /// pondérée par l'âge, nuits et pauses comprises (016, puis usage récent). L'usage est interpolé entre les relevés
    /// horaires, ancré à 0 au début de la période : sans relevés, c'est le rythme moyen depuis le reset.
    public static func weeklyPace(utilization: Double, resetsAt: Date, readings: [Reading], now: Date) -> Double {
        let start = resetsAt.addingTimeInterval(-weekPeriod)
        let curve = [(start, 0.0)]
            + readings.filter { $0.isSamePeriod(as: resetsAt) && $0.at > start && $0.at < now }
                .sorted { $0.at < $1.at }.map { ($0.at, $0.utilization) }
            + [(now, utilization)]
        func usage(at t: Date) -> Double {
            guard let i = curve.firstIndex(where: { $0.0 >= t }) else { return utilization }
            guard i > 0 else { return curve[0].1 }
            let (a, b) = (curve[i - 1], curve[i])
            return a.1 + (b.1 - a.1) * t.timeIntervalSince(a.0) / b.0.timeIntervalSince(a.0)
        }
        var consumed = 0.0, duration = 0.0
        var end = now, age = 0.0
        while end > start {
            let begin = max(start, end.addingTimeInterval(-weeklySlice))
            let weight = pow(0.5, age / weeklyHalfLife)
            consumed += weight * (usage(at: end) - usage(at: begin))
            duration += weight * end.timeIntervalSince(begin)
            end = begin
            age += weeklySlice
        }
        return duration > 0 ? consumed / duration : 0
    }

    /// Prévision hebdomadaire (016) : le rythme pondéré de `weeklyPace`, et non la pente de la dernière heure, qui
    /// projetée sur des jours supposerait un travail continu (003, R7).
    public static func weeklyForecast(utilization: Double, resetsAt: Date?, readings: [Reading] = [], now: Date) -> Forecast {
        guard let resetsAt, resetsAt > now, utilization < 100 else { return .unavailable }
        let elapsed = now.timeIntervalSince(resetsAt.addingTimeInterval(-weekPeriod))
        guard elapsed >= weeklyMinimumElapsed else { return .unavailable }
        let pace = weeklyPace(utilization: utilization, resetsAt: resetsAt, readings: readings, now: now)
        guard pace > 0 else { return .holdsUntilReset }
        let blockAt = now.addingTimeInterval((100 - utilization) / pace)
        return blockAt < resetsAt ? .blockAt(blockAt) : .holdsUntilReset
    }

    /// Une entrée par limite : pente récente pour la fenêtre de 5 h, rythme pondéré par jour pour les hebdomadaires (016).
    public static func forecasts(history: UsageHistory, hourly: HourlyHistory = HourlyHistory(), snapshot: UsageSnapshot,
                                 now: Date) -> [String: Forecast] {
        var result: [String: Forecast] = [:]
        for limit in snapshot.limits {
            switch limit.kind {
            case .rollingFiveHour:
                result[limit.id] = forecast(readings: history.readings(for: limit.id), resetsAt: limit.resetsAt, now: now)
            case .weeklyAll, .weeklyModel:
                result[limit.id] = weeklyForecast(utilization: limit.utilization, resetsAt: limit.resetsAt,
                                                  readings: hourly.readings(for: limit.id), now: now)
            }
        }
        return result
    }
}
