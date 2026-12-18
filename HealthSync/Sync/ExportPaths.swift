import Foundation

/// Where each document lives, relative to the export root.
/// Keep the same names as the original on-device exports.
enum ExportPaths {
    static let root = "HealthExport"

    struct Location: Equatable, Sendable {
        let folders: [String]
        let name: String
    }

    static func daily(_ day: LocalDay) -> Location {
        Location(folders: [root, "daily", String(format: "%04d", day.year)], name: "\(day.string).json")
    }

    static func raw(_ day: LocalDay) -> Location {
        Location(
            folders: [root, "raw", String(format: "%04d-%02d", day.year, day.month)], name: "\(day.string).json")
    }
}
