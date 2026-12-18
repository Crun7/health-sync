import BackgroundTasks
import SwiftUI
import UserNotifications

@MainActor @Observable
final class AppEnvironment {
    static let shared = AppEnvironment()
    private let auth: GoogleAuth
    private let reader = HealthKitReader()
    private let store = SyncStateStore()
    private let engine: SyncEngine
    private(set) var state = SyncState()
    private(set) var account: String?
    private(set) var busy = false
    private(set) var cancellable = false
    private(set) var message: String?
    private(set) var ready = false
    private(set) var scheduled: Bool?
    private var lastCheck = ""
    private var outcome = ""
    private var lastCheckAt: Date?
    private var operation: Task<Bool, Never>?
    private var automaticRetry: Task<Void, Never>?
    private var foreground = false

    func reportSchedule(_ queued: Bool) {
        scheduled = queued && UIApplication.shared.backgroundRefreshStatus == .available
    }

    private init() {
        let auth = GoogleAuth()
        self.auth = auth
        let drive = DriveRESTClient(token: { try await auth.accessToken() }, cache: store)
        engine = SyncEngine(reader: reader, drive: drive, store: store)
    }

    func handle(_ url: URL) { _ = auth.handle(url) }

    func active(_ active: Bool) {
        foreground = active
        guard active else {
            automaticRetry?.cancel()
            if cancellable { operation?.cancel() }
            return
        }
        guard !busy else { return }
        start(.foreground, trigger: String(localized: "App opened"))
    }

    func start(_ mode: SyncMode, trigger: String = String(localized: "Manual"), connect: Bool = false) {
        guard !busy else { return }
        operation = Task { await run(mode, trigger: trigger, connect: connect) }
    }

    func stop() { operation?.cancel() }

    func signOut() async {
        guard !busy else { return }
        busy = true
        defer {
            busy = false
            receipt()
        }
        do {
            state = try await store.update {
                $0.enabled = false
                $0.needsReauth = false
                $0.reauthNotified = false
            }
            automaticRetry?.cancel()
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: BackgroundSync.identifier)
            scheduled = nil
            auth.signOut()
            account = nil
            message = String(localized: "Sync stopped. Your files in Drive have been kept.")
        } catch { message = String(localized: "Could not save settings. Please try again.") }
    }

    func requestHealth() async {
        guard !busy else { return }
        busy = true
        defer {
            busy = false
            receipt()
        }
        do {
            try await healthAccess()
            message = String(localized: "Types with samples: \(state.lastSampleAtByType.count)")
        } catch { message = SyncEngine.message(for: error) }
    }

    private func healthAccess() async throws {
        try await reader.requestAuthorization()
        let samples = try await reader.sampleDates(earliest: false)
        state = try await store.update { $0.lastSampleAtByType = samples }
        guard !samples.isEmpty else { throw SyncError.noReadableSamples }
    }

    func run(_ mode: SyncMode, trigger: String, connect: Bool = false) async -> Bool {
        guard !busy else { return true }
        guard UIApplication.shared.isProtectedDataAvailable else { return true }
        automaticRetry?.cancel()
        busy = true
        lastCheck = trigger
        lastCheckAt = .now
        outcome = String(localized: "Checking")
        message = nil
        defer {
            busy = false
            cancellable = false
            ready = true
            account = auth.email
            receipt()
        }
        do {
            state = try await store.load()
            guard try await prepareAccount(for: mode, connect: connect) else {
                return !state.needsReauth
            }
            account = auth.email
            ready = true
            let background: Bool = if case .background = mode { true } else { false }
            cancellable = !background
            let previous = UIApplication.shared.isIdleTimerDisabled
            if !background { UIApplication.shared.isIdleTimerDisabled = true }
            defer { if !background { UIApplication.shared.isIdleTimerDisabled = previous } }
            message = String(localized: "Checking health records…")
            receipt()
            let progress: @Sendable (SyncState) async -> Void = { [weak self] value in
                await self?.show(value)
            }
            var result = try await runChecked(mode, trigger, progress)
            // Establish a small, usable export first. Continue the requested one-year import
            // only while the app is visible. A suspended import is resumed on next open.
            if !background, !result.failed, !state.importRequested, foreground,
                connect || mode.isAutomatic || state.firstDay != nil, state.lastSuccessAt != nil
            {
                message = String(localized: "The last seven days are in Drive. Importing the past year…")
                result = try await runChecked(.backfill(days: 365), String(localized: "First import"), progress)
            }
            if state.needsReauth { await notifyOnce() }
            message =
                result.skippedReason
                ?? String(localized: "Days uploaded: \(result.uploadedDays) · Remaining: \(result.remainingDays)")
            outcome = result.skippedReason ?? String(localized: "Complete")
            if result.retryable { scheduleRetry() }
            return !result.failed
        } catch is CancellationError {
            outcome = String(localized: "Paused")
            message = String(localized: "Paused. Open Health Sync to resume.")
        } catch {
            outcome = String(localized: "Incomplete")
            message = SyncEngine.message(for: error)
            if !connect && (error as? DriveError) == .authExpired {
                if let value = try? await store.update({ $0.needsReauth = true }) { state = value }
                await notifyOnce()
            } else if !connect {
                scheduleRetry()
            }
        }
        return false
    }

    private func prepareAccount(for mode: SyncMode, connect: Bool) async throws -> Bool {
        if connect {
            message = String(localized: "Checking Health access…")
            try await healthAccess()
            message = String(localized: "Sign in with your own Google account…")
            try await auth.signIn()
            state = try await store.update {
                $0.needsReauth = false
                $0.reauthNotified = false
                $0.enabled = true
                $0.lastError = nil
            }
            reportSchedule(await BackgroundSync.ensureScheduled())
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["login"])
        } else {
            guard state.enabled else {
                outcome = String(localized: "Disabled")
                return false
            }
            if case .foreground = mode { reportSchedule(await BackgroundSync.ensureScheduled()) }
            if state.needsReauth {
                outcome = String(localized: "Sign-in required")
                await notifyOnce()
                return false
            }
            try await auth.restore()
        }
        return true
    }

    private func runChecked(
        _ mode: SyncMode, _ trigger: String,
        _ progress: @Sendable (SyncState) async -> Void
    ) async throws -> SyncResult {
        try Task.checkCancellation()
        let result = await engine.run(mode, trigger: trigger, progress: progress)
        state = try await store.load()
        try Task.checkCancellation()
        return result
    }

    private func show(_ value: SyncState) {
        state = value
        message = value.lastError ?? String(localized: "Days synced this time: \(value.uploadedDays)")
        receipt()
    }

    private func scheduleRetry() {
        guard foreground, !state.needsReauth else { return }
        automaticRetry?.cancel()
        automaticRetry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(120)) } catch { return }
            guard let self, self.foreground, !self.busy else { return }
            self.start(.foreground, trigger: String(localized: "Retry"))
        }
    }

    func enableNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }

    private func notifyOnce() async {
        guard !state.reauthNotified else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = "Health Sync"
        content.body = String(localized: "Open Health Sync and sign in to Google to continue syncing.")
        do {
            try await center.add(UNNotificationRequest(identifier: "login", content: content, trigger: nil))
            state = try await store.update { $0.reauthNotified = true }
        } catch {
            // The in-app prompt remains available if a notification cannot be posted.
        }
    }

    /// Development diagnostics. No account identifier, token, sample values, source names or Drive IDs.
    private func receipt() {
        let info: [String: Any] = [
            "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
            "lastCheck": lastCheck, "checkedAt": lastCheckAt?.ISO8601Format() ?? "",
            "outcome": outcome, "refreshScheduled": scheduled == true,
            "accountReady": account != nil, "readableTypes": state.lastSampleAtByType.count,
            "pending": state.pendingDays.count, "finished": state.backfillDone, "running": busy,
            "lastTrigger": state.lastTrigger, "lastSuccess": state.lastSuccessAt?.ISO8601Format() ?? "",
            "lastError": state.lastError ?? "", "uploadedDays": state.uploadedDays, "reauth": state.needsReauth,
        ]
        try? JSONSerialization.data(withJSONObject: info).write(
            to: URL.cachesDirectory.appending(path: "healthsync-status.json"),
            options: [.atomic, .completeFileProtection])
    }
}
