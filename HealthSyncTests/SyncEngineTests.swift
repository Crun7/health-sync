import Foundation
import Testing

@testable import HealthSync

private let today = LocalDay(string: "2026-10-10")!
private let yesterday = today.adding(days: -1)
private let yesterday2 = today.adding(days: -2)
private let instant = Fx.t("2026-10-10 11:00")

private struct TestReader: HealthReader {
    var dirty: Set<LocalDay> = []
    var deleted = false
    var locked = false
    var empty = false
    var pause = false

    func requestAuthorization() async throws {}
    func sampleDates(earliest: Bool) async throws -> [String: Date] {
        empty ? [:] : ["heartRate": earliest ? Fx.t("2026-10-01 09:00") : instant]
    }
    func changes(since anchors: [String: Data], from: Date, timeZone: TimeZone) async throws -> HealthChanges {
        if locked { throw SyncError.healthLocked }
        return HealthChanges(
            dirtyDays: anchors.isEmpty ? dirty : [], hadDeletions: deleted, newAnchors: ["hr": Data([1])])
    }
    func dayInput(for day: LocalDay, timeZone: TimeZone) async throws -> DayInput {
        if pause { try await Task.sleep(for: .seconds(2)) }
        return Fx.input(day.string, quantities: [Fx.q(.heartRate, day.string + " 07:00", 60)])
    }
}

private final class Ticks: @unchecked Sendable {
    private let lock = NSLock()
    private var duration: Duration = .zero
    func read() -> Duration { lock.withLock { duration } }
    func tick() { lock.withLock { duration += .seconds(10) } }
}

private actor TestDrive: DriveClient {
    var files: [String: Data] = [:]
    var order: [String] = []
    var failAt: Int?
    let failure: DriveError
    let ticks: Ticks?
    init(failAt: Int? = nil, error: DriveError = .transient, ticks: Ticks? = nil) {
        self.failAt = failAt
        self.failure = error
        self.ticks = ticks
    }
    func upsert(folders: [String], name: String, data: Data, mimeType: String) throws -> String {
        let path = (folders + [name]).joined(separator: "/")
        order.append(path)
        if order.count == failAt { throw failure }
        files[path] = data
        ticks?.tick()
        return path
    }
}

private actor TestStore: StateStore {
    var current: SyncState
    var crashBeforeAnchor: Bool

    init(finished: Bool = true, crash: Bool = false, pending: Set<LocalDay> = []) {
        var state = SyncState()
        state.firstDay = today.adding(days: -364)
        state.anchorStart = state.firstDay?.start(in: Fx.tz)
        state.backfillDone = finished
        state.importRequested = finished
        state.enabled = true
        state.pendingDays = pending
        current = state
        crashBeforeAnchor = crash
    }
    func load() -> SyncState { current }
    func update(_ change: @Sendable (inout SyncState) -> Void) throws -> SyncState {
        var next = current
        change(&next)
        if crashBeforeAnchor && next.anchors != current.anchors { throw CocoaError(.fileWriteUnknown) }
        current = next
        return next
    }
}

struct SyncEngineTests {
    private func engine(
        _ reader: TestReader = TestReader(), _ drive: TestDrive, _ store: TestStore,
        time: Ticks = Ticks()
    ) -> SyncEngine {
        SyncEngine(
            reader: reader, drive: drive, store: store, now: { instant },
            timeZone: { Fx.tz }, elapsed: { time.read() })
    }

    @Test func uploadsOldestFirstThenUpdatesSamePaths() async throws {
        let drive = TestDrive()
        let store = TestStore()
        let sync = engine(TestReader(dirty: [yesterday2]), drive, store)
        let result = await sync.run(.manual)
        #expect(result.uploadedDays == 3 && result.remainingDays == 0)
        let files = await drive.files
        #expect(files.count == 7)
        #expect(await drive.order.first == "HealthExport/daily/2026/2026-10-08.json")
        #expect(await drive.order.last == "HealthExport/README.md")
        let summary = try JSONDecoder().decode(
            DailySummary.self, from: #require(files["HealthExport/daily/2026/2026-10-10.json"]))
        let raw = try JSONDecoder().decode(
            RawDay.self, from: #require(files["HealthExport/raw/2026-10/2026-10-10.json"]))
        #expect(!summary.complete && !raw.complete)
        #expect(raw.generatedAt == summary.generatedAt)
        #expect(raw.samples["heartRate"]?.count == 1)
        #expect(await sync.run(.background(budget: .seconds(25))).uploadedDays == 0)
        #expect(await sync.run(.manual).uploadedDays == 2)
        #expect(await drive.files.count == 7)
    }

    @Test func interruptedAfterSummaryResumesAtSameDay() async {
        let drive = TestDrive(failAt: 4)
        let store = TestStore()
        let sync = engine(TestReader(dirty: [yesterday2]), drive, store)
        let first = await sync.run(.manual)
        #expect(first.failed && first.retryable && first.uploadedDays == 1)
        #expect(await store.load().pendingDays == [today, yesterday])
        let second = await engine(TestReader(), drive, store).run(.manual)
        #expect(second.uploadedDays == 2 && !second.failed)
        #expect(await drive.order[4] == "HealthExport/daily/2026/2026-10-09.json")
        #expect(await store.load().lastError == nil)
        #expect(await drive.files.count == 7)
    }

    @Test func timeBudgetCheckpointsWithoutClaimingSuccess() async {
        let ticks = Ticks()
        let store = TestStore()
        let drive = TestDrive(ticks: ticks)
        let result = await engine(TestReader(), drive, store, time: ticks).run(.background(budget: .seconds(25)))
        #expect(result.uploadedDays == 1 && result.remainingDays == 1)
        #expect(await store.load().lastSuccessAt == nil)
        #expect(await store.load().readmePending)
    }

    @Test func dirtyDaysSurviveFailureWritingAnchor() async {
        let drive = TestDrive()
        let store = TestStore(crash: true)
        let result = await engine(TestReader(dirty: [yesterday2]), drive, store).run(.manual)
        #expect(result.failed)
        let state = await store.load()
        #expect(state.anchors.isEmpty && state.pendingDays == [yesterday2, yesterday, today])
        #expect(await drive.order.isEmpty)
    }

    @Test func expiredCredentialsPauseUntilLogin() async {
        let drive = TestDrive(failAt: 1, error: .authExpired)
        let store = TestStore()
        let sync = engine(TestReader(), drive, store)
        #expect(await sync.run(.manual).failed)
        #expect(await store.load().needsReauth)
        #expect(await store.load().pendingDays.count == 2)
        #expect(await sync.run(.manual).uploadedDays == 0)
        #expect(await drive.order.count == 1)
    }

    @Test func backgroundExcludesUnfinishedImport() async {
        let drive = TestDrive()
        let store = TestStore(finished: false, pending: [yesterday2])
        let result = await engine(TestReader(), drive, store).run(.background(budget: .seconds(25)))
        #expect(result.uploadedDays == 2)
        #expect(await store.load().pendingDays == [yesterday2])
        #expect(await !store.load().backfillDone)
    }

    @Test func deletionRechecksLastWeek() async {
        let drive = TestDrive()
        let store = TestStore()
        let result = await engine(TestReader(deleted: true), drive, store).run(.manual)
        #expect(result.uploadedDays == 7)
    }

    @Test func unfinishedReadmeIsRetriedAndNeverCountsAsFullSuccess() async {
        let drive = TestDrive(failAt: 5)
        let store = TestStore()
        let sync = engine(TestReader(), drive, store)
        let first = await sync.run(.manual)
        #expect(first.failed && first.remainingDays == 0)
        #expect(await store.load().readmePending)
        #expect(await store.load().lastSuccessAt == nil)
        let next = await sync.run(.foreground)
        #expect(!next.failed)
        #expect(await !store.load().readmePending)
        #expect(await store.load().lastSuccessAt == instant)
        #expect(await drive.files.count == 5)
    }

    @Test func exactThrottleBoundaryAndDayChange() async throws {
        let drive = TestDrive()
        let store = TestStore()
        _ = try await store.update { state in
            state.lastDay = today
            state.lastSuccessAt = instant.addingTimeInterval(-1799)
        }
        let sync = engine(TestReader(), drive, store)
        #expect(await sync.run(.foreground).uploadedDays == 0)
        _ = try await store.update { $0.lastSuccessAt = instant.addingTimeInterval(-1800) }
        #expect(await sync.run(.foreground).uploadedDays == 2)
        _ = try await store.update { $0.lastDay = yesterday }
        #expect(await sync.run(.foreground).uploadedDays == 2)
    }

    @Test func signedOutSkipsEvenWithOutstandingHistory() async throws {
        let drive = TestDrive()
        let store = TestStore(finished: false, pending: [yesterday2])
        _ = try await store.update { $0.enabled = false }
        let result = await engine(TestReader(), drive, store).run(.foreground)
        #expect(result.uploadedDays == 0)
        #expect(await store.load().pendingDays == [yesterday2])
        #expect(await drive.order.isEmpty)
    }

    @Test func lockedAndDeniedDoNotOverwriteDrive() async {
        let drive = TestDrive()
        let store = TestStore(pending: [yesterday2])
        let locked = await engine(TestReader(locked: true), drive, store).run(.manual)
        #expect(!locked.failed && locked.uploadedDays == 0)
        #expect(await store.load().pendingDays.contains(yesterday2))
        #expect(await store.load().lastError == nil)
        let empty = await engine(TestReader(empty: true), drive, store).run(.manual)
        #expect(empty.failed)
        #expect(await drive.order.isEmpty)
    }

    @Test func fullYearCanResumeAfterRateLimit() async {
        let drive = TestDrive(failAt: 5, error: .rateLimited)
        let store = TestStore(finished: false)
        let sync = engine(TestReader(), drive, store)
        let first = await sync.run(.backfill(days: 365))
        #expect(first.failed && first.remainingDays == 363)
        #expect(await !store.load().backfillDone)
        let second = await sync.run(.foreground)
        #expect(second.uploadedDays == 363 && second.remainingDays == 0)
        #expect(await drive.files.count == 731)
        #expect(await store.load().backfillDone)
    }

    @Test func allHistoryStartsAtOldestSample() async {
        let drive = TestDrive()
        let store = TestStore(finished: false)
        let result = await engine(TestReader(), drive, store).run(.allHistory)
        #expect(result.uploadedDays == 10)
    }

    @Test func cancellationAndOverlappingTriggersKeepQueue() async throws {
        let drive = TestDrive()
        let store = TestStore()
        let sync = engine(TestReader(pause: true), drive, store)
        let first = Task { await sync.run(.manual) }
        for _ in 0..<200 {
            if await !store.load().anchors.isEmpty { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        let second = await sync.run(.background(budget: .seconds(25)))
        #expect(second.skippedReason == String(localized: "Syncing"))
        first.cancel()
        #expect(await first.value.uploadedDays == 0)
        #expect(await store.load().pendingDays.count == 2)
        #expect(await drive.order.isEmpty)
    }
}
