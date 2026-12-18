import CryptoKit
import Foundation
import SwiftUI
import Testing

@testable import HealthSync

@MainActor
struct DashboardTests {
    @Test func actionsFollowAuthorizationAndTaskState() {
        var model = SyncDashboard.Model(state: SyncState())
        #expect(model.primaryAction == .connect)
        #expect(model.progress == 0)
        model.state.enabled = true
        #expect(model.primaryAction == .sync)
        model.cancellable = true
        #expect(model.primaryAction == .pause)
        model.cancellable = false
        model.state.needsReauth = true
        #expect(model.primaryAction == .connect)
    }

    @Test func everyMetricHasALabelInBothLanguages() throws {
        for language in ["en", "zh-Hans"] {
            let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
            let resources = try #require(Bundle(path: path))
            for (key, _) in HealthTypes.catalog {
                let label = resources.localizedString(forKey: key, value: "MISSING", table: "Metrics")
                #expect(label != "MISSING", "\(language): \(key)")
            }
        }
    }

    @Test func refreshIdentifierMatchesTheHostApp() {
        let identifiers =
            Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        #expect(identifiers == [BackgroundSync.identifier])
        #expect(BackgroundSync.identifier.hasSuffix(".refresh"))
    }

    @Test func ownerCheckNormalizesCaseAndRejectsOtherAccounts() {
        let hash = SHA256.hash(data: Data("demo@example.org".utf8)).map { String(format: "%02x", $0) }.joined()
        #expect(GoogleAuth.matches("Demo@Example.org", hash: hash))
        #expect(!GoogleAuth.matches("different@example.org", hash: hash))
    }

    @Test func progressUsesQueuedDates() {
        var state = SyncState()
        state.enabled = true
        state.importRequested = true
        state.backfillCount = 10
        state.pendingDays = [LocalDay(year: 2025, month: 1, day: 1)]
        #expect(SyncDashboard.Model(state: state).progress == 0.9)
        state.pendingDays = []
        state.backfillDone = true
        #expect(SyncDashboard.Model(state: state).progress == 1)
    }
}
