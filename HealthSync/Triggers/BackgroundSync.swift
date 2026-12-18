import BackgroundTasks
import Foundation

enum BackgroundSync {
    static let identifier = (Bundle.main.bundleIdentifier ?? "org.example.HealthSync") + ".refresh"

    @MainActor static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                let job = Task { @MainActor in
                    // A delivered request has been consumed even if HealthKit is locked.
                    // Replace it before attempting to read any protected state.
                    let scheduled = await ensureScheduled()
                    AppEnvironment.shared.reportSchedule(scheduled)
                    let success = await run(trigger: String(localized: "Background"))
                    task.setTaskCompleted(success: success && !Task.isCancelled)
                }
                task.expirationHandler = { job.cancel() }
            }
        }
    }

    private static func pending() async -> Bool {
        await withCheckedContinuation { result in
            BGTaskScheduler.shared.getPendingTaskRequests { tasks in
                result.resume(returning: tasks.contains { $0.identifier == identifier })
            }
        }
    }

    /// Keep the earlier date when a request is already queued. Repeated foreground
    /// transitions should not push the next opportunity another hour into the future.
    static func ensureScheduled() async -> Bool {
        if await pending() { return true }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        do {
            if #available(iOS 27.0, *) {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
            } else {
                try BGTaskScheduler.shared.submit(request)
            }
            return await pending()
        } catch { return false }
    }

    static func run(trigger: String) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await AppEnvironment.shared.run(.background(budget: .seconds(25)), trigger: trigger)
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(25))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}
