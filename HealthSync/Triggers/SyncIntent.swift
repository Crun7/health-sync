import AppIntents

struct SyncHealthIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync Health Data"
    static let description = IntentDescription("Sync changed health records to your own Google Drive.")
    static let openAppWhenRun = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult {
        _ = await BackgroundSync.run(trigger: String(localized: "Shortcuts"))
        return .result()
    }
}

struct HealthShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SyncHealthIntent(), phrases: ["Sync health data with \(.applicationName)"],
            shortTitle: "Sync Health Data", systemImageName: "heart.text.square")
    }
}
