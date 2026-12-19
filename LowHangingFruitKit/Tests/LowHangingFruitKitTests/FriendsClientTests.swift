import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

/// Answers `friends` calls with a scripted reply and records what was sent;
/// GoTrue paths go to `GoTrueScript`. Its own statics so no other stub's suite
/// is disturbed.
final class FriendsStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var goTrue = GoTrueScript()
    nonisolated(unsafe) static var reply: (status: Int, body: String) = (200, "{}")
    nonisolated(unsafe) static var seen: [(path: String, raw: Data, version: String?)] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? ""
        let status: Int, body: Data
        if path.contains("/functions/v1/") {
            var data = request.httpBody ?? Data()
            if data.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let n = stream.read(&buffer, maxLength: buffer.count)
                    if n <= 0 { break }
                    data.append(buffer, count: n)
                }
                stream.close()
            }
            Self.seen.append((path, data, request.value(forHTTPHeaderField: BackendVersionHeader.name)))
            (status, body) = (Self.reply.status, Data(Self.reply.body.utf8))
        } else {
            let r = Self.goTrue.reply(to: request)
            (status, body) = (r.status, r.body)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("Friends: the live client", .serialized)
struct LiveFriendsClientTests {
    private func make(_ status: Int = 200, _ body: String = "{}") -> LiveFriendsClient {
        FriendsStubProtocol.goTrue = GoTrueScript()
        FriendsStubProtocol.reply = (status, body)
        FriendsStubProtocol.seen = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FriendsStubProtocol.self]
        let urlSession = URLSession(configuration: configuration)
        let session = BackendSession(
            configuration: BackendTestConfiguration.configuration, urlSession: urlSession,
            persistence: MemoryIdentity().persistence)
        return LiveFriendsClient(client: BackendClient(
            configuration: BackendTestConfiguration.configuration, session: session, urlSession: urlSession))
    }

    private var lastBody: [String: Any] {
        guard let raw = FriendsStubProtocol.seen.last?.raw else { return [:] }
        return (try? JSONSerialization.jsonObject(with: raw) as? [String: Any]) ?? [:]
    }

    @Test("match posts exactly action and hashes to the friends function, with the version header the app sends everywhere")
    func matchBody() async throws {
        let tag = String(repeating: "cd", count: 32)
        let client = make(200, """
        {"candidates":[{"id":"u1","firstName":"Maya","lastName":"Chen","hash":"\(tag)"}],"friends":[],"boops":[]}
        """)
        let hashes = [String(repeating: "ab", count: 32)]
        let list = try await client.match(hashes: hashes)
        let sent = try #require(FriendsStubProtocol.seen.last)
        #expect(sent.path.hasSuffix("/functions/v1/friends"))
        #expect(Set(lastBody.keys) == ["action", "hashes"])
        #expect(lastBody["action"] as? String == "match")
        #expect(lastBody["hashes"] as? [String] == hashes)
        // `swift test` has no marketing version in `Bundle.main`, so the header
        // is absent here; what is pinned is that the request carries exactly
        // what `BackendVersionHeader` yields, which the live app sets.
        #expect(sent.version == BackendVersionHeader.value())
        #expect(list.candidateHashes == ["u1": tag])
    }

    @Test("statuses map to the cases the screens branch on")
    func statusMapping() async {
        func error(_ status: Int, _ run: (LiveFriendsClient) async throws -> Void) async -> FriendsError? {
            let client = make(status, #"{"error":{"code":"x","message":"y"}}"#)
            do { try await run(client); return nil } catch { return error as? FriendsError }
        }
        let match: (LiveFriendsClient) async throws -> Void = { _ = try await $0.match(hashes: []) }
        #expect(await error(429, match) == .rateLimited)
        #expect(await error(426, match) == .updateRequired)
        #expect(await error(503, match) == .disabled)
        #expect(await error(409, { try await $0.pastCourses([]) }) == .notVisible)
        #expect(await error(409, { try await $0.boop(userId: "u", emoji: "👋") }) == .waiting)
        #expect(await error(429, { try await $0.boop(userId: "u", emoji: "👋") }) == .boopCap)
        #expect(await error(409, { try await $0.saveProfile(firstName: "A", lastName: "B", phoneHash: nil, classYear: nil) }) == .nameLocked)
    }
}
