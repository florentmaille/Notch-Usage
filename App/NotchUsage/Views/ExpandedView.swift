import NotchUsageCore
import SwiftUI

/// Panneau déplié : chaque limite, ancienneté, bandeaux d'état, actions (US1).
struct ExpandedView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let d = model.display
        VStack(alignment: .leading, spacing: 10) {
            header(d)
            if let banner = d.banner { bannerView(banner) }
            if !model.claude.visibleSessions.waiting.isEmpty { ClaudeSessionsSection() }
            switch d.content {
            case .limits:
                if model.claudeCodeLoginEndsSoon, let end = model.claudeCodeLoginEndsAt { loginNotice(end) }
                ForEach(d.limits) { limit in
                    LimitRow(limit: limit, now: model.now, highlighted: d.alertLevel != .none && limit.id == d.headline?.limit.id,
                             settings: model.alertSettings, forecast: d.forecasts[limit.id])
                }
                // Courbe de la semaine (021), sous les limites ; absente sans limite hebdomadaire toutes modèles.
                if let week = model.weekCurve { WeekSection(state: week) }
            case .reauthRequired:
                statusBlock(icon: "exclamationmark.lock", title: String(localized: "Reconnect required"),
                            message: reauthMessage)
                reconnectButtons
                if let error = model.connectionError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            case .unsupported:
                statusBlock(icon: "questionmark.circle", title: String(localized: "Plan not supported"),
                            message: String(localized: "This Claude plan does not expose usage limits. Pro, Max or Team is required."))
            case .unavailable:
                statusBlock(icon: "wifi.exclamationmark", title: String(localized: "Data unavailable"),
                            message: String(localized: "Waiting for the first reading…"))
            case .connect:
                EmptyView()
            }
            Spacer(minLength: 0)
            footer(d)
        }
    }

    private func header(_ d: DisplayState) -> some View {
        HStack {
            Text("Claude usage").font(.headline)
            Spacer()
            if d.isLoading {
                ProgressView().controlSize(.mini).tint(.white)
            } else if let fetchedAt = d.fetchedAt, d.freshness != .fresh {
                Text(RelativeTimeFormatter.age(fetchedAt, now: model.now, language: AppLanguage.current))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func bannerView(_ banner: DisplayState.Banner) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            switch banner {
            case .unavailable: Text("Data unavailable, showing the last reading.")
            case .stale: Text("Last reading is older than 30 minutes.")
            case .challenge:
                Text("claude.ai asked for a browser check.")
                Button("Open sign-in") { model.connectWithBrowser() }.buttonStyle(.link)
            }
        }
        .font(.caption)
        .foregroundStyle(.orange)
    }

    private func statusBlock(icon: String, title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
            Text(message).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var reauthMessage: String {
        guard model.account?.connectionMethod == .claudeCode else {
            return String(localized: "Your claude.ai session has expired. Sign in again.")
        }
        if model.claudeCodeSignedOut { return ConnectionError.claudeCodeSignedOut.localizedDescription }
        // Lecture du Trousseau refusée sans dialogue : le jeton est bon, il ne manque que l'accord.
        return model.claudeCodeAccessNeeded
            ? String(localized: "macOS asks again before Notch Usage can read the Claude Code session in your Keychain. Allow access to reconnect: nothing is sent to Claude.")
            : String(localized: "Your Claude Code session has expired. Renew it here: Notch Usage asks Claude Code for a one-word reply, which counts as a tiny request. Or run claude in Terminal, or sign in with your browser.")
    }

    /// Fin du login de Claude Code dans moins d'une semaine (ou passée, le jeton en cours servant encore).
    private func loginNotice(_ end: Date) -> some View {
        let date = end.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())
        let ahead = end > model.now
        let title = ahead ? String(localized: "Claude Code sign-in ends soon") : String(localized: "Claude Code sign-in has ended")
        let message = ahead
            ? String(localized: "Claude Code will sign you out on \(date). Sign in again now to keep Notch Usage connected.")
            : String(localized: "Claude Code signed you out on \(date). Sign in again before Notch Usage disconnects.")
        return VStack(alignment: .leading, spacing: 6) {
            statusBlock(icon: "clock.badge.exclamationmark", title: title, message: message)
            HStack {
                if model.claudeCodeAccessNeeded {
                    Button("Allow access") { model.connectWithClaudeCode() }
                } else {
                    Button("Sign in to Claude Code") { model.signInToClaudeCode() }
                }
            }
            .controlSize(.small)
            .disabled(model.isConnecting)
            if let error = model.connectionError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var reconnectButtons: some View {
        HStack {
            if model.claudeCodeSignedOut {
                // Rien à renouveler : la reconnexion se fait dans Claude Code.
                Button("Sign in to Claude Code") { model.signInToClaudeCode() }
                    .buttonStyle(.borderedProminent)
            } else if model.claudeCodeAvailable && model.account?.connectionMethod == .claudeCode {
                Button { model.renewClaudeCodeSession() } label: {
                    if model.isRenewing {
                        HStack(spacing: 4) { ProgressView().controlSize(.mini); Text("Renewing…") }
                    } else if model.claudeCodeAccessNeeded {
                        Text("Allow access")
                    } else {
                        Text("Renew session")
                    }
                }
                .buttonStyle(.borderedProminent)
            } else if model.claudeCodeAvailable {
                Button("Use Claude Code session") { model.connectWithClaudeCode() }
            }
            Button("Sign in with browser") { model.connectWithBrowser() }
        }
        .controlSize(.small)
        .disabled(model.isConnecting)
    }

    private func footer(_ d: DisplayState) -> some View {
        HStack {
            Button { model.refreshNow() } label: { Label("Refresh now", systemImage: "arrow.clockwise").contentShape(Rectangle()) }
                .disabled(d.isLoading || d.content == .reauthRequired)
            Spacer()
            Button { model.showSettings = true } label: { Label("Settings", systemImage: "gearshape").contentShape(Rectangle()) }
            Button(role: .destructive) { model.signOut() } label: { Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right").contentShape(Rectangle()) }
            QuitButton()
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Sessions Claude Code en attente (017, contrat attention.md) : une ligne par session, triées par urgence puis
/// ancienneté ; clic : l'application d'origine passe devant.
struct ClaudeSessionsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Claude Code")
                .font(.caption2.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
            ForEach(model.claude.visibleSessions.waiting) { session in
                ClaudeSessionRow(session: session, now: model.now) { model.activateSession(session.id) }
            }
            Text("Click a session to bring it to the front.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

struct ClaudeSessionRow: View {
    let session: ClaudeSession
    let now: Date
    let activate: () -> Void

    var body: some View {
        let waiting = session.waiting!
        let strings = CompactStrip.Strings.app.claude
        let name = session.displayName(fallback: strings.sessionFallback)
        let since = AttentionFormat.since(waiting.since, now: now, language: AppLanguage.current)
        Button(action: activate) {
            HStack(spacing: 8) {
                Circle().fill(waiting.kind.color).frame(width: 7, height: 7)
                Text(name).font(.subheadline).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: 170, alignment: .leading)
                Text(strings.rowLabel(waiting.kind)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Text(since).font(.caption).monospacedDigit().foregroundStyle(.tertiary)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(name), \(strings.rowLabel(waiting.kind)), \(since)"))
        .accessibilityAddTraits(.isButton)
    }
}

/// Une limite : libellé, pourcentage, barre, réinitialisation (heure locale + relative). VoiceOver (FR-016).
struct LimitRow: View {
    let limit: UsageLimit
    let now: Date
    let highlighted: Bool
    let settings: AlertSettings
    var forecast: Forecast? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(LimitLabel.text(for: limit)).font(.subheadline)
                Spacer()
                Text("\(Int(limit.isBlocked ? 100 : limit.utilization.rounded()))%")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(color)
            }
            UsageBar(value: limit.utilization, color: color).frame(height: 5)
            HStack {
                Text(resetText).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let resetsAt = limit.resetsAt {
                    Text(resetsAt, format: .dateTime.weekday(.abbreviated).hour().minute())
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let paceText {
                Text(paceText).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        // Le fond déborde dans la marge du panneau : le texte reste aligné sur les autres lignes.
        .padding(.horizontal, 6)
        .background(highlighted ? color.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal, -6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    /// Ligne « À ce rythme » (003, FR-016) ; aucune sans prévision exploitable.
    private var paceText: String? { PaceText.line(for: limit, forecast: forecast) }

    private var accessibilityText: String {
        var text = String(localized: "\(LimitLabel.text(for: limit)), \(Int(limit.utilization.rounded())) percent, resets \(untilReset)")
        switch forecast {
        case .blockAt(let date)?: text += String(localized: ", at this pace blocked at \(PaceText.when(date, for: limit))")
        case .holdsUntilReset?: text += String(localized: ", at this pace holds until reset")
        default: break
        }
        return text
    }

    private var resetText: String {
        // Phrase autonome une fois l'heure passée : sinon « Resets reset pending ».
        if let resetsAt = limit.resetsAt, resetsAt <= now { return String(localized: "Reset pending") }
        return limit.isBlocked ? String(localized: "Blocked, resets \(untilReset)") : String(localized: "Resets \(untilReset)")
    }

    private var untilReset: String {
        RelativeTimeFormatter.untilReset(limit.resetsAt, now: now, language: AppLanguage.current)
    }

    private var color: Color {
        if limit.isBlocked { return .red }
        switch AlertEvaluator().level(for: limit, settings: settings) {
        case .critical: return .red
        case .warning: return .orange
        case .none: return .white
        }
    }
}

/// Ligne « À ce rythme » partagée par le panneau et le menu de la barre (003, 016).
enum PaceText {
    static func line(for limit: UsageLimit, forecast: Forecast?) -> String? {
        switch forecast {
        case .blockAt(let date)? where limit.kind == .rollingFiveHour:
            return String(localized: "At this pace (last hour): blocked at \(when(date, for: limit))")
        case .blockAt(let date)?:
            return String(localized: "At this pace (this week): blocked \(when(date, for: limit))")
        case .holdsUntilReset?: return String(localized: "At this pace: holds until reset")
        default: return nil
        }
    }

    /// Heure seule pour la fenêtre de 5 h ; jour + heure pour une limite hebdomadaire.
    static func when(_ date: Date, for limit: UsageLimit) -> String {
        limit.kind == .rollingFiveHour
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

/// Sans icône dans le Dock ni menu, c'est le seul moyen de quitter l'app hors du Moniteur d'activité.
struct QuitButton: View {
    var body: some View {
        Button { NSApp.terminate(nil) } label: { Label("Quit", systemImage: "power").contentShape(Rectangle()) }
            .keyboardShortcut("q")
    }
}
