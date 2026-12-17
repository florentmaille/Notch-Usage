import Foundation

/// Journée chargée (022) : part d'une limite hebdomadaire consommée depuis le début du jour. Fonction pure, sur
/// l'historique horaire de la 021 ; la notification passe par `NotificationGate`, une par limite et par jour.
public struct HeavyDay: Sendable, Equatable {
    public let limit: UsageLimit
    /// Points de pourcentage de la limite consommés depuis `dayStart`.
    public let consumed: Double
    /// Minuit local, ou début de la période s'il tombe plus tard : identifie le jour pour la notification.
    public let dayStart: Date

    /// Limites hebdomadaires dont la consommation du jour atteint `threshold` points, au moment du relevé.
    public static func detect(snapshot: UsageSnapshot, hourly: HourlyHistory, threshold: Int,
                              calendar: Calendar = .current) -> [HeavyDay] {
        snapshot.limits.compactMap { limit in
            guard limit.kind != .rollingFiveHour,
                  let today = consumedToday(limit: limit, readings: hourly.readings(for: limit.id), at: snapshot.fetchedAt,
                                            calendar: calendar),
                  today.consumed >= Double(threshold) else { return nil }
            return HeavyDay(limit: limit, consumed: today.consumed, dayStart: today.dayStart)
        }
    }

    /// Usage de `limit` (relevé à `at`) moins l'usage au début du jour. Le début du jour est le plus tard de minuit
    /// et du début de la période (usage 0) ; l'usage à minuit est interpolé entre les relevés qui l'encadrent, le
    /// relevé courant fermant l'intervalle. `nil` sans heure de reset, hors période, ou sans relevé de la période
    /// avant minuit : la consommation du jour est alors inconnue.
    public static func consumedToday(limit: UsageLimit, readings: [Reading], at: Date,
                                     calendar: Calendar) -> (consumed: Double, dayStart: Date)? {
        guard let resetsAt = limit.resetsAt else { return nil }
        let periodStart = resetsAt.addingTimeInterval(-PaceForecaster.weekPeriod)
        guard at > periodStart, at <= resetsAt else { return nil }
        let midnight = calendar.startOfDay(for: at)
        if periodStart >= midnight { return (limit.utilization, periodStart) }

        let points = readings
            .filter { $0.isSamePeriod(as: resetsAt) && $0.at >= periodStart && $0.at < at }
            .sorted { $0.at < $1.at }
        guard let before = points.last(where: { $0.at <= midnight }) else { return nil }
        let after = points.first(where: { $0.at > midnight }).map { ($0.at, $0.utilization) } ?? (at, limit.utilization)
        let span = after.0.timeIntervalSince(before.at)
        let atMidnight = span > 0
            ? before.utilization + (after.1 - before.utilization) * midnight.timeIntervalSince(before.at) / span
            : before.utilization
        return (max(0, limit.utilization - atMidnight), midnight)
    }
}
