import Foundation

/// A calendar day in a specific time zone, independent of any instant.
/// Encodes as "YYYY-MM-DD".
struct LocalDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(date: Date, timeZone: TimeZone) {
        let c = Self.calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    init?(string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
            year > 0,
            DateComponents(year: year, month: month, day: day)
                .isValidDate(in: Self.calendar(.gmt))
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// Midnight at the start of this day.
    func start(in timeZone: TimeZone) -> Date {
        Self.calendar(timeZone).date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// Midnight at the start of the following day (exclusive end).
    func end(in timeZone: TimeZone) -> Date {
        adding(days: 1).start(in: timeZone)
    }

    func adding(days: Int) -> LocalDay {
        let utc = TimeZone(identifier: "UTC")!
        let shifted = Self.calendar(utc).date(byAdding: .day, value: days, to: start(in: utc))!
        return LocalDay(date: shifted, timeZone: utc)
    }

    var string: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var description: String { string }

    static func < (a: LocalDay, b: LocalDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }
}

extension LocalDay: Codable {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let day = LocalDay(string: raw) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Bad day \(raw)"))
        }
        self = day
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(string)
    }
}

extension LocalDay {
    /// The day a sample is filed under: the day it ends on. Sleep and overnight readings
    /// (wrist temperature, breathing disturbances) therefore land on the wake-up day.
    /// A sample ending exactly at midnight belongs to the day before.
    static func owning(start: Date, end: Date, timeZone: TimeZone) -> LocalDay {
        LocalDay(date: max(start, end.addingTimeInterval(-0.001)), timeZone: timeZone)
    }
}
