import Foundation

enum JSONCoding {
    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    /// ISO 8601 with the local offset, e.g. "2026-10-08T23:41:00+08:00".
    static func timestamp(_ date: Date, in timeZone: TimeZone) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: timeZone))
    }
}

extension Double {
    /// Rounded to one decimal place, for compact JSON.
    var r1: Double { (self * 10).rounded() / 10 }
}
