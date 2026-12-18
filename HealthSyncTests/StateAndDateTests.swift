import Foundation
import Testing

@testable import HealthSync

struct StateAndDateTests {
    @Test func diskRoundTripCorruptFileAndDefault() async throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "sync-state.json")
        let store = SyncStateStore(file: file)
        #expect(try await store.load() == SyncState())
        let saved = try await store.update {
            $0.enabled = true
            $0.pendingDays.insert(LocalDay(string: "2026-10-09")!)
            $0.anchors["x"] = Data([1, 2, 3])
            $0.driveIDs["example"] = "id"
            $0.lastSuccessAt = Date(timeIntervalSince1970: 1)
        }
        #expect(try await SyncStateStore(file: file).load() == saved)
        try Data("invalid".utf8).write(to: file)
        #expect(try await SyncStateStore(file: file).load() == SyncState())
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        #expect(files.contains { $0.pathExtension == "corrupt" })
    }

    @Test func intervalsAndSleepAtMidnight() {
        let start = Fx.t("2026-10-09 23:00")
        let midnight = Fx.t("2026-10-10 00:00")
        #expect(days(touchedBy: start, end: midnight, isSleep: false, tz: Fx.tz).count == 1)
        #expect(days(touchedBy: midnight, end: midnight, isSleep: false, tz: Fx.tz).count == 1)
        #expect(days(touchedBy: start, end: midnight, isSleep: true, tz: Fx.tz).count == 2)
        #expect(days(touchedBy: start, end: Fx.t("2026-10-12 01:00"), isSleep: false, tz: Fx.tz).count == 4)
    }

    @Test func readmeShowsLayoutAndUnits() {
        let text = ReadmeWriter().readme(schemaVersion: 1, sources: ["Watch", "Ring"], lastSync: .now)
        for key in [
            "daily/", "raw/", "sleep", "heart", "activity", "workouts", "recovery", "mind",
            "body", "complete", "schema_version", "generated_at", "bpm", "Ring", "Watch",
        ] {
            #expect(text.contains(key))
        }
    }

    @Test func incrementalCatalogCoversAuthorizedTypes() {
        #expect(Set(HealthTypes.catalog.map(\.0)).count == HealthTypes.readTypes.count)
        #expect(HealthTypes.catalog.allSatisfy { HealthTypes.readTypes.contains($0.1) })
    }
}
