import Foundation

/// Seuils de repli (FR-017, FR-018) et notifications (008). Invariant : 1 ≤ warning < critical ≤ 100.
public struct AlertSettings: Codable, Sendable, Equatable {
    /// Les seuils colorent le liseré et le panneau quand aucune prévision n'existe.
    public var enabled: Bool
    /// Notification système à l'entrée en palier imminent, au seuil critique et à l'épuisement.
    public var notifications: Bool
    public private(set) var warningThreshold: Int
    public private(set) var criticalThreshold: Int
    /// Notification d'une journée chargée (022) : part d'une limite hebdomadaire consommée depuis minuit.
    public var heavyDay: Bool
    /// Points de la limite hebdomadaire consommés dans la journée qui la déclenchent, de 5 à 50.
    public private(set) var heavyDayThreshold: Int

    public static let heavyDayRange = 5...50

    public init(enabled: Bool = true, notifications: Bool = true, warningThreshold: Int = 80, criticalThreshold: Int = 95,
                heavyDay: Bool = true, heavyDayThreshold: Int = 20) {
        self.enabled = enabled
        self.notifications = notifications
        let (w, c) = Self.normalize(warning: warningThreshold, critical: criticalThreshold)
        self.warningThreshold = w
        self.criticalThreshold = c
        self.heavyDay = heavyDay
        self.heavyDayThreshold = min(Self.heavyDayRange.upperBound, max(Self.heavyDayRange.lowerBound, heavyDayThreshold))
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, notifications, warningThreshold, criticalThreshold, heavyDay, heavyDayThreshold
    }

    /// Réglages enregistrés avant la 008 (pas de `notifications`) ou la 022 (pas de journée chargée) : valeurs par défaut.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(enabled: try c.decode(Bool.self, forKey: .enabled),
                  notifications: try c.decodeIfPresent(Bool.self, forKey: .notifications) ?? true,
                  warningThreshold: try c.decode(Int.self, forKey: .warningThreshold),
                  criticalThreshold: try c.decode(Int.self, forKey: .criticalThreshold),
                  heavyDay: try c.decodeIfPresent(Bool.self, forKey: .heavyDay) ?? true,
                  heavyDayThreshold: try c.decodeIfPresent(Int.self, forKey: .heavyDayThreshold) ?? 20)
    }

    public mutating func setHeavyDayThreshold(_ value: Int) {
        heavyDayThreshold = min(Self.heavyDayRange.upperBound, max(Self.heavyDayRange.lowerBound, value))
    }

    public mutating func setWarning(_ value: Int) {
        (warningThreshold, criticalThreshold) = Self.normalize(warning: value, critical: max(criticalThreshold, value + 1))
    }

    public mutating func setCritical(_ value: Int) {
        (warningThreshold, criticalThreshold) = Self.normalize(warning: min(warningThreshold, value - 1), critical: value)
    }

    static func normalize(warning: Int, critical: Int) -> (Int, Int) {
        var c = min(100, max(2, critical))
        var w = min(99, max(1, warning))
        if w >= c {
            // Priorité au critique : on abaisse l'avertissement juste en dessous.
            w = max(1, c - 1)
            if w >= c { c = min(100, w + 1) }
        }
        return (w, c)
    }
}
