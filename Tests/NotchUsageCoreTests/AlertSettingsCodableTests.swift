import Foundation
import Testing
@testable import NotchUsageCore

@Suite("AlertSettings Codable")
struct AlertSettingsCodableTests {
    @Test func settingsDefaultsAndRoundTrip() throws {
        let s = AlertSettings()
        #expect(s.enabled && s.warningThreshold == 80 && s.criticalThreshold == 95)
        let decoded = try JSONDecoder().decode(AlertSettings.self, from: try JSONEncoder().encode(s))
        #expect(decoded == s)
    }

    @Test func heavyDayDefaultsWhenMissingAndThresholdIsClamped() throws {
        let legacy = #"{"enabled":true,"notifications":false,"warningThreshold":70,"criticalThreshold":90}"#
        let decoded = try JSONDecoder().decode(AlertSettings.self, from: Data(legacy.utf8))
        #expect(decoded.heavyDay && decoded.heavyDayThreshold == 20 && !decoded.notifications)
        var s = AlertSettings(heavyDay: false, heavyDayThreshold: 30)
        #expect(try JSONDecoder().decode(AlertSettings.self, from: try JSONEncoder().encode(s)) == s)
        s.setHeavyDayThreshold(80)
        #expect(s.heavyDayThreshold == 50)
        s.setHeavyDayThreshold(1)
        #expect(s.heavyDayThreshold == 5)
    }
}
