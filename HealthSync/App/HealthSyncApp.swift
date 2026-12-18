import SwiftUI

@main
struct HealthSyncApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var model = AppEnvironment.shared

    init() { BackgroundSync.register() }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .onOpenURL { model.handle($0) }
                .onChange(of: phase, initial: true) { _, phase in
                    if phase == .active { model.active(true) }
                    if phase == .background { model.active(false) }
                }
        }
    }
}
