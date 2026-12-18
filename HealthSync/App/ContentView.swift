import SwiftUI

struct ContentView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var showHistory = false
    @State private var showDisconnect = false

    var body: some View {
        ScrollView {
            SyncDashboard(model: model, action: handle)
        }
        .background(Palette.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .confirmationDialog("Refresh past days", isPresented: $showHistory) {
            Button("Last 365 days") { app.start(.backfill(days: 365), trigger: String(localized: "Past year")) }
            Button("All available history") { app.start(.allHistory, trigger: String(localized: "All history")) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Existing dates are updated in place. Keep Health Sync open during the import.")
        }
        .confirmationDialog("Stop syncing and sign out?", isPresented: $showDisconnect) {
            Button("Stop and sign out", role: .destructive) { Task { await app.signOut() } }
        } message: {
            Text("Files in Drive and your progress on this iPhone will be kept.")
        }
    }

    private var model: SyncDashboard.Model {
        .init(
            state: app.state, account: app.account, message: app.message,
            busy: app.busy, cancellable: app.cancellable, ready: app.ready, scheduled: app.scheduled)
    }

    private func handle(_ action: SyncDashboard.Action) {
        switch action {
        case .connect: app.start(.week, trigger: String(localized: "Connect"), connect: true)
        case .sync: app.start(.manual)
        case .pause: app.stop()
        case .checkHealth: Task { await app.requestHealth() }
        case .history: showHistory = true
        case .notify: Task { await app.enableNotifications() }
        case .disconnect: showDisconnect = true
        }
    }
}
