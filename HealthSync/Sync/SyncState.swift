import Foundation

struct SyncState: Codable, Equatable, Sendable {
    var enabled = false
    var anchors: [String: Data] = [:]
    var pendingDays: Set<LocalDay> = []
    var driveIDs: [String: String] = [:]
    var lastSuccessAt: Date?
    var lastAttemptAt: Date?
    var firstDay: LocalDay?
    var anchorStart: Date?
    var lastDay: LocalDay?
    var backfillDone = false
    var backfillCount = 0
    var importRequested = false
    var readmePending = false
    var needsReauth = false
    var reauthNotified = false
    var lastError: String?
    var lastSampleAtByType: [String: Date] = [:]
    var sources: Set<String> = []
    var lastTrigger = ""
    var uploadedDays = 0
    var completedDays: Int { max(0, backfillCount - pendingDays.count) }
}

protocol StateStore: Sendable {
    func load() async throws -> SyncState
    @discardableResult func update(_ change: @Sendable (inout SyncState) -> Void) async throws -> SyncState
}
