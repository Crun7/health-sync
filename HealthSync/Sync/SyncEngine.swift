import Foundation

enum SyncMode: Sendable {
    case week
    case backfill(days: Int)
    case allHistory, manual, foreground
    case background(budget: Duration)

    var isAutomatic: Bool {
        switch self {
        case .background, .foreground: true
        default: false
        }
    }
}

struct SyncResult: Sendable {
    var uploadedDays = 0
    var remainingDays = 0
    var skippedReason: String?
    var failed = false
    var retryable = false
}

actor SyncEngine {
    private let reader: any HealthReader
    private let drive: any DriveClient
    private let store: any StateStore
    private let now: @Sendable () -> Date
    private let timeZone: @Sendable () -> TimeZone
    private let elapsed: @Sendable () -> Duration
    private var running = false

    init(
        reader: any HealthReader, drive: any DriveClient, store: any StateStore,
        now: @escaping @Sendable () -> Date = { .now },
        timeZone: @escaping @Sendable () -> TimeZone = { .current },
        elapsed: (@Sendable () -> Duration)? = nil
    ) {
        self.reader = reader
        self.drive = drive
        self.store = store
        self.now = now
        self.timeZone = timeZone
        let origin = ContinuousClock.now
        self.elapsed = elapsed ?? { origin.duration(to: .now) }
    }

    func run(
        _ mode: SyncMode, trigger: String = String(localized: "Manual"),
        progress: @Sendable (SyncState) async -> Void = { _ in }
    ) async -> SyncResult {
        // Actors are reentrant across awaits. An intent and a foreground tap must never race two POSTs.
        guard !running else { return SyncResult(skippedReason: String(localized: "Syncing")) }
        running = true
        defer { running = false }
        var result = SyncResult()
        let started = elapsed()
        let budget: Duration? = if case .background(let limit) = mode { limit } else { nil }
        func checkpoint() throws {
            try Task.checkCancellation()
            if let budget, elapsed() - started + .seconds(5) >= budget { throw Pause.budget }
        }
        do {
            let initial = try await store.load()
            guard initial.enabled else { return SyncResult(skippedReason: String(localized: "Sync not enabled")) }
            guard !initial.needsReauth else {
                return SyncResult(skippedReason: String(localized: "Sign in again to continue"), failed: true)
            }
            let ts = now()
            let tz = timeZone()
            let today = LocalDay(date: ts, timeZone: tz)
            let recent: Set<LocalDay> = [today.adding(days: -1), today]
            let resuming =
                !initial.pendingDays.isEmpty
                && (budget == nil || initial.backfillDone || !initial.pendingDays.isDisjoint(with: recent))
            if mode.isAutomatic, !resuming, !initial.readmePending, initial.lastDay == today,
                let success = initial.lastSuccessAt, (0..<1800).contains(ts.timeIntervalSince(success))
            {
                return SyncResult(
                    remainingDays: initial.pendingDays.count,
                    skippedReason: String(localized: "Synced within the last 30 minutes"))
            }
            try checkpoint()
            var state = try await prepareQueue(
                mode, initial: initial, today: today, recent: recent, timeZone: tz, timestamp: ts, trigger: trigger)
            await progress(state)
            state = try await collectChanges(from: state, through: today, timeZone: tz, checkpoint: checkpoint)
            await progress(state)
            await drive.beginRun()
            let work =
                budget != nil && !state.backfillDone ? state.pendingDays.intersection(recent) : state.pendingDays
            for day in work.sorted() {
                try checkpoint()
                state = try await upload(day, timeZone: tz)
                result.uploadedDays += 1
                await progress(state)
            }
            if state.readmePending {
                try checkpoint()
                let readme = ReadmeWriter().readme(schemaVersion: 1, sources: Array(state.sources), lastSync: now())
                _ = try await drive.upsert(
                    folders: [ExportPaths.root], name: "README.md",
                    data: Data(readme.utf8), mimeType: "text/markdown")
            }
            let finished = now()
            state = try await store.update {
                $0.readmePending = false
                if $0.pendingDays.isEmpty && $0.importRequested { $0.backfillDone = true }
                $0.lastSuccessAt = finished
                $0.lastError = nil
            }
            await progress(state)
        } catch is CancellationError {
            result.skippedReason = String(localized: "Paused")
        } catch Pause.budget {
            result.skippedReason = String(localized: "Waiting for the next run")
        } catch SyncError.healthLocked {
            result.skippedReason = String(localized: "Waiting for unlock")
        } catch {
            result.failed = true
            result.retryable = (error as? DriveError) == .transient || (error as? DriveError) == .rateLimited
            let message = Self.message(for: error)
            result.skippedReason = message
            let auth = error as? DriveError == .authExpired
            let reset = error as? SyncError == .badAnchor
            let empty = error as? SyncError == .noReadableSamples
            if let state = try? await store.update({
                $0.lastError = message
                if empty { $0.lastSampleAtByType = [:] }
                if auth { $0.needsReauth = true }
                if reset { $0.anchors = [:] }
            }) {
                await progress(state)
            }
        }
        result.remainingDays = (try? await store.load().pendingDays.count) ?? 0
        return result
    }

    // MARK: - Durable work queue

    private func prepareQueue(
        _ mode: SyncMode, initial: SyncState, today: LocalDay, recent: Set<LocalDay>,
        timeZone tz: TimeZone, timestamp ts: Date, trigger: String
    ) async throws -> SyncState {
        let samples = try await reader.sampleDates(earliest: false)
        guard !samples.isEmpty else { throw SyncError.noReadableSamples }

        let start: LocalDay
        let importing: Bool
        switch mode {
        case .backfill(let days):
            start = today.adding(days: 1 - max(1, days))
            importing = true
        case .allHistory:
            let oldest = try await reader.sampleDates(earliest: true).values.min()
            guard let oldest else { throw SyncError.noReadableSamples }
            start = min(LocalDay(date: oldest, timeZone: tz), today)
            importing = true
        default:
            start = initial.firstDay ?? today.adding(days: -6)
            importing = false
        }
        var seed = recent
        if importing || initial.firstDay == nil {
            var day = start
            while day <= today {
                seed.insert(day)
                day = day.adding(days: 1)
            }
        } else if case .week = mode {
            seed.formUnion((0..<7).map { today.adding(days: -$0) })
        }
        // Include gaps after long periods offline even if HealthKit has no samples for a day.
        if var day = initial.lastDay, day < today {
            while day < today {
                seed.insert(day)
                day = day.adding(days: 1)
            }
        }
        let queued = seed
        let boundary = min(initial.firstDay ?? start, start)
        return try await store.update {
            $0.lastAttemptAt = ts
            $0.lastTrigger = trigger
            $0.lastSampleAtByType = samples
            $0.lastDay = today
            $0.lastError = nil
            $0.uploadedDays = 0
            if $0.firstDay != boundary || $0.anchorStart == nil {
                $0.firstDay = boundary
                $0.anchorStart = boundary.start(in: tz)
                $0.anchors = [:]
            }
            if importing {
                $0.backfillCount = queued.count
                $0.backfillDone = false
                $0.importRequested = true
            }
            $0.pendingDays.formUnion(queued)
        }
    }

    private func collectChanges(
        from initial: SyncState, through today: LocalDay, timeZone tz: TimeZone, checkpoint: () throws -> Void
    ) async throws -> SyncState {
        var state = initial
        guard let anchorStart = state.anchorStart, let boundary = state.firstDay else { throw SyncError.badAnchor }
        repeat {
            try checkpoint()
            let changes = try await reader.changes(since: state.anchors, from: anchorStart, timeZone: tz)
            // Durability barrier: never advance a cursor past a day that isn't already on disk.
            try await store.update {
                $0.pendingDays.formUnion(changes.dirtyDays.filter { $0 >= boundary && $0 <= today })
                if changes.hadDeletions {
                    $0.pendingDays.formUnion((0..<7).map { today.adding(days: -$0) })
                }
            }
            state = try await store.update {
                $0.anchors.merge(changes.newAnchors) { _, new in new }
                $0.lastSampleAtByType.merge(changes.latestSampleAt, uniquingKeysWith: max)
            }
            if !changes.more { break }
        } while true
        return state
    }

    /// Only acknowledge a date after both writes have passed Drive's checksum verification.
    private func upload(_ day: LocalDay, timeZone tz: TimeZone) async throws -> SyncState {
        let input = try await reader.dayInput(for: day, timeZone: tz)
        let (summary, raw) = DayBuilder(now: now()).build(input)
        let encoder = JSONCoding.encoder()
        let daily = ExportPaths.daily(day)
        let detailed = ExportPaths.raw(day)
        try Task.checkCancellation()
        _ = try await drive.upsert(
            folders: daily.folders, name: daily.name,
            data: encoder.encode(summary), mimeType: "application/json")
        try Task.checkCancellation()
        _ = try await drive.upsert(
            folders: detailed.folders, name: detailed.name,
            data: encoder.encode(raw), mimeType: "application/json")
        let sources = Set(input.quantities.map(\.source) + input.sleep.map(\.source) + input.workouts.map(\.source))
        return try await store.update {
            $0.sources.formUnion(sources)
            $0.pendingDays.remove(day)
            $0.readmePending = true
            $0.uploadedDays += 1
        }
    }

    // MARK: - Error handling

    private enum Pause: Error { case budget }

    static func message(for error: Error) -> String {
        switch error {
        case SyncError.noReadableSamples:
            String(localized: "No samples found. Check Health permissions and data on this iPhone.")
        case SyncError.healthUnavailable: String(localized: "Health data is unavailable on this device.")
        case SyncError.healthLocked: String(localized: "Unlock this iPhone and try again.")
        case SyncError.badAnchor:
            String(localized: "Read position reset. Changes will be checked again on the next run.")
        case DriveError.authExpired: String(localized: "Sign in again and allow access to files used by the app.")
        case DriveError.transient: String(localized: "Drive or the network is unavailable. Sync will retry.")
        case DriveError.rateLimited: String(localized: "Drive rate limit reached. Sync will resume later.")
        case DriveError.unsafeDestination:
            String(localized: "Check ownership and sharing settings for the Drive destination.")
        case DriveError.ambiguousPath:
            String(localized: "Multiple matching items in Drive. Sync paused to avoid overwriting files.")
        case DriveError.checksumMismatch: String(localized: "Upload checksum mismatch. This day will be retried.")
        case DriveError.other(let code): String(localized: "Drive request failed (\(code)).")
        default: String(localized: "Sync paused. Check permissions, storage and network.")
        }
    }
}
