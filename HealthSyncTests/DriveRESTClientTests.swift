import CryptoKit
import Foundation
import Testing

@testable import HealthSync

struct DriveRESTClientTests {
    let folders = ["HealthExport", "daily", "2026"]
    let payload = Data("{\"a\":1}".utf8)

    func item(_ id: String, shared: Bool = false) -> String {
        let digest = Insecure.MD5.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        return #"{"id":"\#(id)","ownedByMe":true,"trashed":false,"shared":\#(shared),"md5Checksum":"\#(digest)"}"#
    }

    func client(_ stub: StubHTTP, cache: DriveIDCache = InMemoryDriveIDCache()) -> DriveRESTClient {
        DriveRESTClient(token: { "tok" }, session: stub.session, cache: cache)
    }

    @Test func firstUploadCreatesFoldersThenMultipartFile() async throws {
        var created = 0
        let stub = StubHTTP { r in
            switch (r.method, r.path) {
            case ("GET", "/drive/v3/files/generateIds"):
                return (200, #"{"ids":["file1","folder3","folder2","folder1"]}"#)
            case ("GET", "/drive/v3/files"): return (200, #"{"files":[]}"#)
            case ("POST", "/drive/v3/files"):
                created += 1
                return (200, item("folder\(created)"))
            case ("POST", "/upload/drive/v3/files"): return (200, item("file1"))
            default: return (500, "")
            }
        }
        let id = try await client(stub).upsert(
            folders: folders, name: "2026-10-09.json", data: payload, mimeType: "application/json")
        #expect(id == "file1")
        let calls = stub.requests.map { "\($0.method) \($0.path)" }
        #expect(
            calls == [
                "GET /drive/v3/files", "GET /drive/v3/files/generateIds", "POST /drive/v3/files",
                "GET /drive/v3/files", "POST /drive/v3/files",
                "GET /drive/v3/files", "POST /drive/v3/files",
                "GET /drive/v3/files", "POST /upload/drive/v3/files",
            ])
        #expect(stub.requests[0].query["q"]?.contains("name = 'HealthExport' and 'root' in parents") == true)
        #expect(stub.requests[3].query["q"]?.contains("'folder1' in parents") == true)
        #expect(stub.requests.allSatisfy { $0.headers["Authorization"] == "Bearer tok" })
        let upload = try #require(stub.requests.last)
        #expect(upload.query["uploadType"] == "multipart")
        let body = String(decoding: upload.body, as: UTF8.self)
        #expect(body.contains(#""parents":["folder3"]"#))
        #expect(body.contains(#""id":"file1""#))
        #expect(body.contains(#"{"a":1}"#))
    }

    @Test func secondUploadRechecksPrivacyBeforePatch() async throws {
        let stub = StubHTTP { r in
            switch (r.method, r.path) {
            case ("GET", _): return (200, #"{"files":[\#(item("x"))]}"#)
            case ("PATCH", "/upload/drive/v3/files/x"): return (200, item("x"))
            default: return (500, "")
            }
        }
        let c = client(stub)
        _ = try await c.upsert(folders: folders, name: "f.json", data: payload, mimeType: "application/json")
        let before = stub.requests.count
        _ = try await c.upsert(folders: folders, name: "f.json", data: payload, mimeType: "application/json")
        #expect(stub.requests.count == before + 2)
        #expect(stub.requests.last?.method == "PATCH")
        #expect(stub.requests.last?.query["uploadType"] == "media")
        #expect(stub.requests.last?.body == payload)
    }

    @Test func staleCachedIDIsForgottenAndRecreated() async throws {
        let cache = InMemoryDriveIDCache()
        await cache.setDriveID("gone", for: "HealthExport/daily/2026/f.json")
        var gone = false
        let stub = StubHTTP { r in
            switch (r.method, r.path) {
            case ("PATCH", "/upload/drive/v3/files/gone"):
                gone = true
                return (404, "{}")
            case ("GET", "/drive/v3/files/gone"): return (404, "{}")
            case ("GET", "/drive/v3/files/generateIds"): return (200, #"{"ids":["new"]}"#)
            case ("GET", _):
                return gone && r.query["q"]?.contains("name = 'f.json'") == true
                    ? (200, #"{"files":[]}"#) : (200, #"{"files":[\#(item("gone"))]}"#)
            case ("POST", "/upload/drive/v3/files"): return (200, item("new"))
            default: return (500, "")
            }
        }
        let id = try await client(stub, cache: cache).upsert(
            folders: folders, name: "f.json", data: payload, mimeType: "application/json")
        #expect(gone && id == "new")
        #expect(await cache.driveID(for: "HealthExport/daily/2026/f.json") == "new")
    }

    @Test func uncertainUploadRetainsSameReservedIDAcrossLaunches() async throws {
        let cache = InMemoryDriveIDCache()
        var attempt = 0
        let stub = StubHTTP { request in
            if request.path.hasSuffix("generateIds") { return (200, #"{"ids":["reserved"]}"#) }
            if request.method == "GET" {
                return request.query["q"]?.contains("f.json") == true
                    ? (200, #"{"files":[]}"#)
                    : (200, #"{"files":[\#(item("dir"))]}"#)
            }
            attempt += 1
            return attempt == 1 ? (503, "{}") : (200, item("reserved"))
        }
        await #expect(throws: DriveError.transient) {
            try await client(stub, cache: cache).upsert(
                folders: folders, name: "f.json", data: payload, mimeType: "application/json")
        }
        let id = try await client(stub, cache: cache).upsert(
            folders: folders, name: "f.json", data: payload, mimeType: "application/json")
        #expect(id == "reserved")
        #expect(stub.requests.filter { $0.path.hasSuffix("generateIds") }.count == 1)
        #expect(
            stub.requests.filter { $0.method == "POST" }.allSatisfy {
                String(decoding: $0.body, as: UTF8.self).contains(#""id":"reserved""#)
            })
    }

    @Test func delayedSearchIndexDoesNotCauseDuplicateFile() async throws {
        let cache = InMemoryDriveIDCache()
        await cache.setDriveID("existing", for: "HealthExport/daily/2026/f.json")
        let stub = StubHTTP { request in
            if request.method == "PATCH" { return (200, item("existing")) }
            if request.path.hasSuffix("/existing") {
                return (
                    200,
                    #"{"id":"existing","ownedByMe":true,"shared":false,"trashed":false,"name":"f.json","mimeType":"application/json","parents":["dir"]}"#
                )
            }
            return request.query["q"]?.contains("f.json") == true
                ? (200, #"{"files":[]}"#)
                : (200, #"{"files":[\#(item("dir"))]}"#)
        }
        let id = try await client(stub, cache: cache).upsert(
            folders: folders, name: "f.json",
            data: payload, mimeType: "application/json")
        #expect(id == "existing")
        #expect(stub.requests.last?.method == "PATCH")
        #expect(!stub.requests.contains { $0.method == "POST" })
    }

    @Test func neverSendCachedContentToMovedFile() async {
        let cache = InMemoryDriveIDCache()
        await cache.setDriveID("moved", for: "HealthExport/daily/2026/f.json")
        let stub = StubHTTP { request in
            if request.path.hasSuffix("/moved") {
                return (
                    200,
                    #"{"id":"moved","ownedByMe":true,"shared":false,"trashed":false,"name":"f.json","parents":["somewhereElse"]}"#
                )
            }
            return request.query["q"]?.contains("f.json") == true
                ? (200, #"{"files":[]}"#)
                : (200, #"{"files":[\#(item("dir"))]}"#)
        }
        await #expect(throws: DriveError.unsafeDestination) {
            try await client(stub, cache: cache).upsert(
                folders: folders, name: "f.json",
                data: payload, mimeType: "application/json")
        }
        #expect(stub.requests.allSatisfy { $0.method == "GET" })
    }

    @Test func neverUploadToSharedOrAmbiguousDestination() async {
        for (list, error) in [
            (item("dir", shared: true), DriveError.unsafeDestination),
            (item("a") + "," + item("b"), DriveError.ambiguousPath),
            (#"{"id":"missing-owner"}"#, DriveError.unsafeDestination),
        ] {
            let stub = StubHTTP { _ in (200, #"{"files":[\#(list)]}"#) }
            await #expect(throws: error) {
                try await client(stub).upsert(
                    folders: folders, name: "f.json", data: payload, mimeType: "application/json")
            }
            #expect(stub.requests.allSatisfy { $0.method == "GET" })
        }
    }

    @Test func rejectsMismatchedBytes() async {
        let stub = StubHTTP { r in
            r.method == "GET" ? (200, #"{"files":[\#(item("id"))]}"#) : (200, item("id"))
        }
        await #expect(throws: DriveError.checksumMismatch) {
            try await client(stub).upsert(
                folders: folders, name: "f.json", data: Data(), mimeType: "application/json")
        }
    }

    @Test(arguments: [
        (401, "{}", DriveError.authExpired), (429, "{}", DriveError.rateLimited),
        (403, #"{"error":{"errors":[{"reason":"userRateLimitExceeded"}]}}"#, DriveError.rateLimited),
        (503, "{}", DriveError.transient),
    ])
    func httpErrorsMapToDriveErrors(status: Int, body: String, expected: DriveError) async {
        let stub = StubHTTP { _ in (status, body) }
        await #expect(throws: expected) {
            try await client(stub).upsert(
                folders: folders, name: "f.json", data: payload, mimeType: "application/json")
        }
    }

    @Test func quotesInNamesAreEscaped() {
        #expect(DriveRESTClient.escape("it's") == #"it\'s"#)
        #expect(DriveRESTClient.escape(#"a\b"#) == #"a\\b"#)
    }
}
