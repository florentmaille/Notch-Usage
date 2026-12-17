import Foundation
import Testing
@testable import NotchUsageCore

@Suite("HeavyDay (022)")
struct HeavyDayTests {
    /// Période du jeudi 10 décembre 22:00 au jeudi 17 décembre 22:00 (UTC).
    let reset = Date.iso("2026-12-17T22:00:00Z")
    let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    func weekly(_ usage: Double, id: String = "weekly_all", kind: LimitKind = .weeklyAll, reset: Date? = nil) -> UsageLimit {
        UsageLimit(id: id, kind: kind, modelName: kind == .weeklyModel ? "Fable" : nil, utilization: usage, resetsAt: reset ?? self.reset)
    }

    func reading(_ usage: Double, at: String, id: String = "weekly_all") -> Reading {
        Reading(limitID: id, at: .iso(at), utilization: usage, resetsAt: reset)
    }

    func hourly(_ readings: [Reading]) -> HourlyHistory { HourlyHistory(readings: readings) }

    @Test func consumptionSinceMidnightIsInterpolatedBetweenReadings() {
        // 4 % à 23:00, 6 % à 01:00 : 5 % à minuit ; 25 % maintenant, donc 20 points aujourd'hui.
        let r = [reading(4, at: "2026-12-14T23:00:00Z"), reading(6, at: "2026-12-15T01:00:00Z")]
        let today = HeavyDay.consumedToday(limit: weekly(25), readings: r, at: .iso("2026-12-15T15:00:00Z"), calendar: utc)
        #expect(today?.consumed == 20)
        #expect(today?.dayStart == .iso("2026-12-15T00:00:00Z"))
    }

    @Test func withoutAReadingAfterMidnightTheCurrentValueClosesTheInterval() {
        let r = [reading(10, at: "2026-12-14T22:00:00Z")]
        // Entre 10 % à 22:00 et 40 % à 02:00 : 25 % à minuit, 15 points aujourd'hui.
        let today = HeavyDay.consumedToday(limit: weekly(40), readings: r, at: .iso("2026-12-15T02:00:00Z"), calendar: utc)
        #expect(today?.consumed == 15)
    }

    @Test func theDayOfAResetStartsAtTheResetFromZero() {
        // La période a commencé le 10 à 22:00 : ce soir-là, la journée commence au reset, à 0 %.
        let today = HeavyDay.consumedToday(limit: weekly(21), readings: [], at: .iso("2026-12-10T23:30:00Z"), calendar: utc)
        #expect(today?.consumed == 21)
        #expect(today?.dayStart == .iso("2026-12-10T22:00:00Z"))
    }

    @Test func withoutAReadingBeforeMidnightTheDayIsUnknown() {
        let r = [reading(30, at: "2026-12-15T09:00:00Z")]
        #expect(HeavyDay.consumedToday(limit: weekly(50), readings: r, at: .iso("2026-12-15T15:00:00Z"), calendar: utc) == nil)
    }

    @Test func readingsOfAnotherPeriodAreIgnored() {
        let old = Reading(limitID: "weekly_all", at: .iso("2026-12-14T23:00:00Z"), utilization: 90, resetsAt: .iso("2026-12-10T22:00:00Z"))
        #expect(HeavyDay.consumedToday(limit: weekly(25), readings: [old], at: .iso("2026-12-15T15:00:00Z"), calendar: utc) == nil)
    }

    @Test func noResetOrAStaleSnapshotPastTheResetGivesNothing() {
        let r = [reading(4, at: "2026-12-14T23:00:00Z")]
        #expect(HeavyDay.consumedToday(limit: UsageLimit(id: "weekly_all", kind: .weeklyAll, modelName: nil, utilization: 25, resetsAt: nil),
                                       readings: r, at: .iso("2026-12-15T15:00:00Z"), calendar: utc) == nil)
        #expect(HeavyDay.consumedToday(limit: weekly(25), readings: r, at: .iso("2026-12-17T23:00:00Z"), calendar: utc) == nil)
    }

    @Test func detectKeepsWeeklyLimitsAtOrAboveTheThreshold() {
        let readings = [
            reading(5, at: "2026-12-15T00:00:00Z"),
            reading(10, at: "2026-12-15T00:00:00Z", id: "weekly_fable"),
            reading(50, at: "2026-12-15T00:00:00Z", id: "session"),
        ]
        let snapshot = UsageSnapshot(limits: [
            UsageLimit(id: "session", kind: .rollingFiveHour, modelName: nil, utilization: 95, resetsAt: .iso("2026-12-15T17:00:00Z")),
            weekly(25),
            weekly(29, id: "weekly_fable", kind: .weeklyModel),
        ], fetchedAt: .iso("2026-12-15T15:00:00Z"))
        let days = HeavyDay.detect(snapshot: snapshot, hourly: hourly(readings), threshold: 20, calendar: utc)
        #expect(days.map(\.limit.id) == ["weekly_all"])
        #expect(days.first?.consumed == 20)
        #expect(days.first?.dayStart == .iso("2026-12-15T00:00:00Z"))
    }
}
