import Foundation

actor SyncStateStore: StateStore, DriveIDCache {
    private let file: URL
    private var current: SyncState?

    init(file: URL = URL.applicationSupportDirectory.appending(path: "sync-state.json")) {
        self.file = file
    }

    func load() throws -> SyncState {
        if let current { return current }
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return SyncState()
        }
        do {
            let state = try JSONDecoder().decode(SyncState.self, from: data)
            current = state
            return state
        } catch is DecodingError {
            // Never discard a file that was merely inaccessible during device lock.
            try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("\(UUID()).corrupt"))
            return SyncState()
        }
    }

    @discardableResult
    func update(_ change: @Sendable (inout SyncState) -> Void) throws -> SyncState {
        var next = try load()
        change(&next)
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
        current = next
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var path = file
        try? path.setResourceValues(values)
        return next
    }

    func driveID(for path: String) throws -> String? { try load().driveIDs[path] }
    func setDriveID(_ id: String?, for path: String) throws {
        try update { $0.driveIDs[path] = id }
    }
}
