import Foundation

protocol DriveClient: Sendable {
    func beginRun() async
    /// Writes `data` as `name` inside the folder path `folders` (created as needed under My Drive),
    /// replacing the file's content if it already exists. Returns the file ID.
    func upsert(folders: [String], name: String, data: Data, mimeType: String) async throws -> String
}

extension DriveClient { func beginRun() async {} }

enum DriveError: Error, Equatable {
    /// The access token was rejected; the user has to sign in again.
    case authExpired
    case rateLimited
    case unsafeDestination
    case ambiguousPath
    case checksumMismatch
    /// Network failure or 5xx; retry later.
    case transient
    case other(String)
}

/// Keeps known and reserved IDs across retries without skipping destination checks.
protocol DriveIDCache: Sendable {
    func driveID(for path: String) async throws -> String?
    func setDriveID(_ id: String?, for path: String) async throws
}
