import Foundation
import Testing

@testable import HealthSync

struct LocalDayTests {
    @Test func rejectsDamagedQueueDates() {
        for s in ["2025-02-29", "2026-02-31", "2026-13-01", "2026-09-00", "2026-x-09-30"] {
            #expect(LocalDay(string: s) == nil)
        }
        #expect(LocalDay(string: "2024-02-29") != nil)
    }

    @Test func addingDaysCrossesMonthAndYear() {
        #expect(LocalDay(year: 2026, month: 10, day: 31).adding(days: 1).string == "2026-11-01")
        #expect(LocalDay(year: 2026, month: 12, day: 31).adding(days: 1).string == "2027-01-01")
        #expect(LocalDay(year: 2026, month: 3, day: 1).adding(days: -1).string == "2026-02-28")
    }

    @Test func dstDayIs23Hours() {
        let ny = TimeZone(identifier: "America/New_York")!
        let day = LocalDay(year: 2026, month: 3, day: 8)  // spring forward
        #expect(day.end(in: ny).timeIntervalSince(day.start(in: ny)) == 23 * 3600)
    }

    @Test func roundTripsThroughJSON() throws {
        let day = LocalDay(year: 2026, month: 1, day: 5)
        let data = try JSONEncoder().encode([day])
        #expect(String(data: data, encoding: .utf8) == "[\"2026-01-05\"]")
        #expect(try JSONDecoder().decode([LocalDay].self, from: data) == [day])
    }

    @Test func sampleEndingAtMidnightBelongsToPreviousDay() {
        let day = LocalDay.owning(start: Fx.t("2026-10-09 23:00"), end: Fx.t("2026-10-10 00:00"), timeZone: Fx.tz)
        #expect(day.string == "2026-10-09")
    }

    @Test func timestampHasLocalOffset() {
        #expect(JSONCoding.timestamp(Fx.t("2026-10-08 23:41"), in: Fx.tz) == "2026-10-08T23:41:00+08:00")
    }
}
