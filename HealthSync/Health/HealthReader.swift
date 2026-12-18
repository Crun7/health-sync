import Foundation

protocol HealthReader: Sendable {
    func changes(since anchors: [String: Data], from: Date, timeZone: TimeZone) async throws -> HealthChanges
    func sampleDates(earliest: Bool) async throws -> [String: Date]
    func requestAuthorization() async throws
    /// Everything needed to build one day's documents. May include samples from neighbouring
    /// days (e.g. last evening's sleep); DayBuilder decides what belongs to `day`.
    func dayInput(for day: LocalDay, timeZone: TimeZone) async throws -> DayInput
}

enum SyncError: Error, Equatable {
    /// The device is locked, so HealthKit's store is encrypted and unreadable.
    case healthLocked
    case healthUnavailable
    case noReadableSamples
    case badAnchor
}

struct HealthChanges: Sendable {
    var dirtyDays: Set<LocalDay> = []
    var hadDeletions = false
    var newAnchors: [String: Data] = [:]
    var latestSampleAt: [String: Date] = [:]
    var more = false
}

/// Intervals are half-open. An instantaneous reading belongs to its timestamp.
/// A sleep stage can join the next day's session, including across midnight.
func days(touchedBy start: Date, end: Date, isSleep: Bool, tz: TimeZone) -> Set<LocalDay> {
    var day = LocalDay(date: start, timeZone: tz)
    let last = LocalDay.owning(start: start, end: end, timeZone: tz)
    var days: Set<LocalDay> = []
    while day <= last {
        days.insert(day)
        day = day.adding(days: 1)
    }
    if isSleep { days.insert(LocalDay(date: end, timeZone: tz)) }
    return days
}
