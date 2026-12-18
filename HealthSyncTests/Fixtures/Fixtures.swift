import Foundation

@testable import HealthSync

/// Helpers for building DayInput fixtures in Asia/Shanghai (UTC+8, no DST).
enum Fx {
    static let tz = TimeZone(identifier: "Asia/Shanghai")!
    static let watch = "Apple Watch"
    static let oura = "Oura"

    /// "2026-10-09 07:12" in Fx.tz.
    static func t(_ s: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: s)!
    }

    static func sleep(_ start: String, _ end: String, _ stage: SleepStage, _ source: String = watch) -> SleepSample
    {
        SleepSample(start: t(start), end: t(end), stage: stage, source: source)
    }

    static func q(_ metric: Metric, _ at: String, _ value: Double, _ source: String = watch, end: String? = nil)
        -> QuantitySample
    {
        QuantitySample(
            type: metric.rawValue, start: t(at), end: t(end ?? at), value: value, unit: "x", source: source,
            device: nil)
    }

    static func input(
        _ day: String, quantities: [QuantitySample] = [], sleep: [SleepSample] = [],
        workouts: [WorkoutSample] = [], mind: [MindSample] = [], totals: DayTotals = DayTotals()
    ) -> DayInput {
        DayInput(
            day: LocalDay(string: day)!, timeZone: tz, quantities: quantities, sleep: sleep,
            workouts: workouts, mind: mind, totals: totals)
    }
}
