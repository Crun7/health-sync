import Foundation

@testable import HealthSync

actor InMemoryDriveIDCache: DriveIDCache {
    private var ids: [String: String] = [:]
    func driveID(for path: String) -> String? { ids[path] }
    func setDriveID(_ id: String?, for path: String) { ids[path] = id }
}

/// Scripted HTTP responses for URLSession, isolated per test via a header so suites can run in parallel.
final class StubHTTP: @unchecked Sendable {
    struct Recorded {
        let method: String
        let url: URL
        let headers: [String: String]
        let body: Data
    }
    typealias Handler = (Recorded) -> (Int, String)

    private let lock = NSLock()
    private var handler: Handler
    private(set) var requests: [Recorded] = []
    let id = UUID().uuidString

    init(_ handler: @escaping Handler) {
        self.handler = handler
        StubProtocol.register(self)
    }

    var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        config.httpAdditionalHeaders = ["X-Stub-ID": id]
        return URLSession(configuration: config)
    }

    fileprivate func respond(_ r: Recorded) -> (Int, String) {
        lock.lock()
        defer { lock.unlock() }
        requests.append(r)
        return handler(r)
    }
}

final class StubProtocol: URLProtocol {
    nonisolated(unsafe) private static var stubs: [String: StubHTTP] = [:]
    private static let lock = NSLock()

    static func register(_ stub: StubHTTP) {
        lock.lock()
        stubs[stub.id] = stub
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: "X-Stub-ID") ?? ""
        Self.lock.lock()
        let stub = Self.stubs[id]
        Self.lock.unlock()
        let recorded = StubHTTP.Recorded(
            method: request.httpMethod ?? "GET", url: request.url!,
            headers: request.allHTTPHeaderFields ?? [:], body: request.httpBody ?? readStream())
        let (status, body) = stub?.respond(recorded) ?? (599, "no stub")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private func readStream() -> Data {
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }
}

extension StubHTTP.Recorded {
    var query: [String: String] {
        Dictionary(
            uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
                .map { ($0.name, $0.value ?? "") })
    }
    var path: String { url.path() }
}
