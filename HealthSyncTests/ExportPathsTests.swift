import Testing

@testable import HealthSync

struct ExportPathsTests {
    @Test func layoutMatchesSpec() {
        let day = LocalDay(year: 2026, month: 3, day: 9)
        #expect(
            ExportPaths.daily(day) == .init(folders: ["HealthExport", "daily", "2026"], name: "2026-03-09.json"))
        #expect(
            ExportPaths.raw(day) == .init(folders: ["HealthExport", "raw", "2026-03"], name: "2026-03-09.json"))
    }
}
