import SwiftUI

enum Palette {
    static let paper = Color(red: 0.973, green: 0.963, blue: 0.935)
    static let ink = Color(red: 0.155, green: 0.16, blue: 0.145)
    static let accent = Color(red: 0.53, green: 0.21, blue: 0.15)
    static let muted = Color(red: 0.36, green: 0.35, blue: 0.32)
}

/// A presentation-only view. It can be rendered and tested without an account or access to HealthKit.
struct SyncDashboard: View {
    enum Action: Equatable {
        case connect, sync, pause, checkHealth, history, notify, disconnect
    }

    struct Model {
        var state: SyncState
        var account: String?
        var message: String?
        var busy = false
        var cancellable = false
        var ready = true
        var scheduled: Bool?

        var title: LocalizedStringKey {
            if state.needsReauth { return "Reconnect Drive" }
            if !state.enabled { return "A daily archive of your health" }
            if busy { return state.importRequested && !state.backfillDone ? "Importing history" : "Syncing" }
            if state.lastError != nil { return "Sync paused" }
            if state.pendingDays.isEmpty && !state.readmePending && state.lastSuccessAt != nil {
                return "Up to date"
            }
            return "Ready to resume"
        }

        var progress: Double {
            guard state.enabled else { return 0 }
            if state.backfillDone && state.pendingDays.isEmpty { return 1 }
            return Double(state.completedDays) / Double(max(state.backfillCount, 1))
        }

        var primaryAction: Action {
            if cancellable { return .pause }
            if !state.enabled || state.needsReauth { return .connect }
            return .sync
        }

        var primaryTitle: LocalizedStringKey {
            if cancellable { return "Pause sync" }
            if busy || !ready { return "Preparing…" }
            if state.needsReauth { return "Sign in again" }
            return state.enabled ? "Sync now" : "Connect and sync a year"
        }
    }

    let model: Model
    let action: (Action) -> Void
    var date: Date = .now
    private var state: SyncState { model.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack {
                Text(verbatim: "HEALTH SYNC").tracking(2)
                Spacer()
                Text(date, format: .dateTime.year().month(.twoDigits).day(.twoDigits))
            }
            .font(.caption.monospaced().weight(.semibold))
            Divider()
            Text(model.title)
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            DayScale(progress: model.progress)
                .frame(height: 70)
                .accessibilityHidden(true)
            if state.enabled {
                status
            } else {
                Text(
                    "Save daily summaries and raw samples from Apple Health to a private folder in your Google Drive."
                )
                .lineSpacing(4)
            }
            if let message = model.message ?? state.lastError {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(state.lastError == nil ? Palette.muted : Palette.accent)
                    .accessibilityIdentifier("sync-message")
            }
            Button {
                action(model.primaryAction)
            } label: {
                Text(model.primaryTitle)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Palette.ink, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(Palette.paper)
            }
            .disabled(!model.ready || (model.busy && !model.cancellable))
            .accessibilityIdentifier("sync-action")
            if let account = model.account {
                Text(account).font(.footnote.monospaced()).foregroundStyle(Palette.muted).privacySensitive()
            }
            if state.enabled { settings } else { explanation }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .frame(maxWidth: 540, alignment: .leading)
        .foregroundStyle(Palette.ink)
        .tint(Palette.ink)
        .background(Palette.paper)
    }

    private var status: some View {
        VStack(spacing: 12) {
            if state.importRequested && !state.backfillDone {
                LabeledContent("Initial import", value: "\(state.completedDays) / \(state.backfillCount)")
            }
            LabeledContent("Days queued", value: String(state.pendingDays.count))
            LabeledContent("Last success") {
                if let date = state.lastSuccessAt {
                    Text(date, format: .dateTime.year().month(.abbreviated).day().hour().minute())
                } else {
                    Text("Never")
                }
            }
            if !state.lastTrigger.isEmpty { LabeledContent("Last trigger", value: state.lastTrigger) }
        }
        .monospacedDigit()
        .font(.subheadline)
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("First sync").font(.headline)
            Text(
                "Choose what to read, then sign in to Google. Your latest seven days sync first. Keep the app open to finish importing the year."
            )
            Divider()
            Text("Your files stay private").font(.headline)
            Text(
                "Health Sync requests read access to Health and access to files it uses in Drive. It creates no sharing links."
            )
        }
        .font(.subheadline)
        .lineSpacing(3)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            DisclosureGroup {
                Text("Counts show types with data. Check permissions in Settings → Apps → Health Sync → Health.")
                    .font(.footnote).foregroundStyle(Palette.muted).padding(.vertical, 10)
                VStack(spacing: 10) {
                    ForEach(HealthTypes.catalog.map(\.0), id: \.self) { name in
                        LabeledContent(
                            NSLocalizedString(name, tableName: "Metrics", comment: "Health metric"),
                            value: state.lastSampleAtByType[name]?.formatted(date: .numeric, time: .shortened)
                                ?? String(localized: "No samples"))
                    }
                }.font(.caption)
            } label: {
                HStack {
                    Text("Types with samples")
                    Spacer()
                    Text("\(state.lastSampleAtByType.count) / \(HealthTypes.readTypes.count)").monospacedDigit()
                }
            }
            Button("Check Health access") { action(.checkHealth) }
            Button("Refresh past days") { action(.history) }
            Button("Allow sign-in reminders") { action(.notify) }
            Divider()
            LabeledContent("Background refresh") { Text(refreshState) }
            if model.scheduled == false {
                Text("Check Background App Refresh and Low Power Mode in Settings.").font(.footnote)
                    .foregroundStyle(Palette.accent)
            }
            Text("Automatic sync").font(.headline)
            Text(
                "Opening the app checks for changes. iOS can also refresh in the background. The Sync Health Data action in Shortcuts uses the same 30-minute interval."
            )
            .font(.footnote).lineSpacing(3)
            Button("Stop syncing and sign out") { action(.disconnect) }.foregroundStyle(Palette.accent)
        }
        .font(.subheadline)
        .disabled(model.busy)
    }

    private var refreshState: LocalizedStringKey {
        guard let scheduled = model.scheduled else { return "Not checked" }
        return scheduled ? "Scheduled" : "Not scheduled"
    }
}

private struct DayScale: View {
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let y = size.height * 0.53
            let width = max(0, size.width - 8)
            for index in 0...100 {
                let x = CGFloat(index) * width / 100 + 4
                let long = index.isMultiple(of: 10)
                let height: CGFloat = long ? 26 : index.isMultiple(of: 5) ? 15 : 7
                var mark = Path()
                mark.move(to: CGPoint(x: x, y: y - height))
                mark.addLine(to: CGPoint(x: x, y: y + (long ? 8 : 3)))
                let done = Double(index) / 100 <= progress
                let color = done ? Palette.accent : Palette.ink.opacity(long ? 0.75 : 0.35)
                context.stroke(mark, with: .color(color), lineWidth: long ? 1.5 : 0.7)
            }
            let marker = CGFloat(progress) * width + 4
            context.fill(
                Path(ellipseIn: CGRect(x: marker - 3, y: y - 35, width: 6, height: 6)),
                with: .color(Palette.accent))
            for (x, text, anchor) in [
                (0.0, "0%", UnitPoint.leading), (0.5, "50%", .center), (1.0, "100%", .trailing),
            ] {
                let label = Text(verbatim: text).font(.caption2.monospaced()).foregroundColor(Palette.muted)
                context.draw(label, at: CGPoint(x: x * size.width, y: y + 23), anchor: anchor)
            }
        }
    }
}
