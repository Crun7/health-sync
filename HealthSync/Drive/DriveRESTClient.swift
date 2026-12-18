import CryptoKit
import Foundation

/// Drive v3. Everything is rooted in My Drive. Fail closed on a shared or ambiguous path.
actor DriveRESTClient: DriveClient {
    typealias TokenProvider = @Sendable () async throws -> String
    private static let api = URL(string: "https://www.googleapis.com/drive/v3/files")!
    private static let upload = URL(string: "https://www.googleapis.com/upload/drive/v3/files")!
    private static let folderMime = "application/vnd.google-apps.folder"
    private static let fields = "id,name,parents,mimeType,shared,ownedByMe,trashed,md5Checksum"
    private let token: TokenProvider
    private let session: URLSession
    private let cache: DriveIDCache
    private var foldersChecked: [String: (id: String, parent: String, until: Date)] = [:]
    private var ids: [String] = []

    init(
        token: @escaping TokenProvider, session: URLSession = URLSession(configuration: .ephemeral),
        cache: DriveIDCache
    ) {
        self.token = token
        self.session = session
        self.cache = cache
    }

    func beginRun() async { foldersChecked.removeAll() }

    func upsert(folders: [String], name: String, data: Data, mimeType: String) async throws -> String {
        guard folders.first == ExportPaths.root else { throw DriveError.unsafeDestination }
        for attempt in 0...1 {
            do {
                var parent = "root"
                var path = ""
                for folder in folders {
                    path += (path.isEmpty ? "" : "/") + folder
                    if let known = foldersChecked[path], known.parent == parent, known.until > .now {
                        parent = known.id
                    } else {
                        let id = try await write(
                            path: path, name: folder, parent: parent,
                            data: nil, mime: Self.folderMime)
                        foldersChecked[path] = (id, parent, Date.now.addingTimeInterval(30))
                        parent = id
                    }
                }
                return try await write(
                    path: path + "/" + name, name: name, parent: parent, data: data, mime: mimeType)
            } catch HTTPError.stale {
                foldersChecked.removeAll()
                if attempt == 1 { throw DriveError.transient }
            }
        }
        throw DriveError.transient
    }

    private func write(path: String, name: String, parent: String, data: Data?, mime: String) async throws -> String
    {
        var existing = try await find(name: name, parent: parent, folder: data == nil)
        if existing == nil, let known = try await cache.driveID(for: path) {
            // A recent write may already be visible by ID but missing from files.list.
            // A moved or shared file must not receive data via an old cached ID.
            existing = try await recover(known, name: name, parent: parent, folder: data == nil)
        }
        let reservation = "creating/" + path
        let id: String
        if let existing {
            id = existing
            if let data {
                var request = URLRequest(
                    url: Self.upload.appending(path: id).appending(queryItems: [
                        .init(name: "uploadType", value: "media"), .init(name: "fields", value: Self.fields),
                    ]))
                request.httpMethod = "PATCH"
                request.setValue(mime, forHTTPHeaderField: "Content-Type")
                request.httpBody = data
                let response = try await send(request)
                try verify(response, id: id, data: data)
            }
        } else {
            // Persist a pre-generated ID *before* POST. If Drive accepted the upload but the
            // response was lost, a retry cannot create a second copy even during index lag.
            if let reserved = try await cache.driveID(for: reservation) {
                id = reserved
            } else {
                id = try await reserve()
                try await cache.setDriveID(id, for: reservation)
            }
            try await create(id: id, name: name, parent: parent, data: data, mime: mime)
        }
        if try await cache.driveID(for: path) != id { try await cache.setDriveID(id, for: path) }
        if try await cache.driveID(for: reservation) != nil { try await cache.setDriveID(nil, for: reservation) }
        return id
    }

    private func create(id: String, name: String, parent: String, data: Data?, mime: String) async throws {
        let metadata = try JSONSerialization.data(
            withJSONObject: [
                "id": id, "name": name, "mimeType": mime, "parents": [parent],
            ] as [String: Any])
        var request: URLRequest
        if let data {
            let boundary = "healthsync-\(UUID())"
            var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
            body.append(metadata)
            body.append(Data("\r\n--\(boundary)\r\nContent-Type: \(mime)\r\n\r\n".utf8))
            body.append(data)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            request = URLRequest(
                url: Self.upload.appending(queryItems: [
                    .init(name: "uploadType", value: "multipart"), .init(name: "fields", value: Self.fields),
                ]))
            request.setValue("multipart/related; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        } else {
            request = URLRequest(url: Self.api.appending(queryItems: [.init(name: "fields", value: Self.fields)]))
            request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = metadata
        }
        request.httpMethod = "POST"
        let response = try await send(request)
        try verify(response, id: id, data: data)
    }

    private func reserve() async throws -> String {
        if ids.isEmpty {
            let result = try await send(
                URLRequest(
                    url: Self.api.appending(path: "generateIds")
                        .appending(queryItems: [
                            .init(name: "count", value: "100"), .init(name: "space", value: "drive"),
                        ])))
            ids = result["ids"] as? [String] ?? []
        }
        guard let id = ids.popLast(), !id.isEmpty else { throw DriveError.transient }
        return id
    }

    private func recover(_ id: String, name: String, parent: String, folder: Bool) async throws -> String? {
        let url = Self.api.appending(path: id).appending(queryItems: [.init(name: "fields", value: Self.fields)])
        let item: [String: Any]
        do {
            item = try await send(URLRequest(url: url))
        } catch HTTPError.stale {
            return nil
        }
        if item["trashed"] as? Bool == true { return nil }
        try verify(item, id: id)
        // "root" is an alias, so only a successful parent query can confirm that directory.
        guard parent != "root", item["name"] as? String == name,
            (item["mimeType"] as? String == Self.folderMime) == folder,
            item["parents"] as? [String] == [parent]
        else { throw DriveError.unsafeDestination }
        return id
    }

    private func verify(_ item: [String: Any], id: String, data: Data? = nil) throws {
        guard !id.isEmpty, item["id"] as? String == id, item["ownedByMe"] as? Bool == true,
            item["shared"] as? Bool == false, item["trashed"] as? Bool == false
        else {
            throw DriveError.unsafeDestination
        }
        if let data {
            // Compare the exact uploaded bytes with Drive's content checksum, never used for authentication.
            let checksum = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard item["md5Checksum"] as? String == checksum else { throw DriveError.checksumMismatch }
        }
    }

    private func find(name: String, parent: String, folder: Bool) async throws -> String? {
        let kind = folder ? "mimeType = '\(Self.folderMime)'" : "mimeType != '\(Self.folderMime)'"
        let q =
            "name = '\(Self.escape(name))' and '\(Self.escape(parent))' in parents and \(kind) and trashed = false"
        let url = Self.api.appending(queryItems: [
            .init(name: "q", value: q),
            .init(name: "fields", value: "nextPageToken,incompleteSearch,files(\(Self.fields))"),
            .init(name: "spaces", value: "drive"),
        ])
        let json = try await send(URLRequest(url: url))
        guard let files = json["files"] as? [[String: Any]], json["incompleteSearch"] as? Bool != true
        else { throw DriveError.transient }
        guard files.count <= 1, json["nextPageToken"] == nil else { throw DriveError.ambiguousPath }
        guard let item = files.first else { return nil }
        guard let id = item["id"] as? String else { throw DriveError.transient }
        try verify(item, id: id)
        return id
    }

    private enum HTTPError: Error { case stale }

    private func send(_ request: URLRequest) async throws -> [String: Any] {
        try Task.checkCancellation()
        var request = request
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw DriveError.transient
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let errors = (json["error"] as? [String: Any])?["errors"] as? [[String: Any]] ?? []
        switch status {
        case 200..<300: return json
        case 401: throw DriveError.authExpired
        case 404, 409: throw HTTPError.stale
        case 429: throw DriveError.rateLimited
        case 403
        where errors.contains(where: {
            ["rateLimitExceeded", "userRateLimitExceeded"].contains($0["reason"] as? String)
        }):
            throw DriveError.rateLimited
        case 500..<600: throw DriveError.transient
        default: throw DriveError.other("HTTP \(status)")
        }
    }

    static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    }
}
