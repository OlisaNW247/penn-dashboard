import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

/// Stubs the transport and the token closures, so the backend is driven with
/// no network and no Keychain.
private final class GoogleStub: @unchecked Sendable {
    struct Reply { var status: Int; var body: String }
    private let lock = NSLock()
    var requests: [URLRequest] = []
    var replies: [Reply] = []
    var token: GoogleCalendarToken?
    var saved: [GoogleCalendarToken] = []
    var deleted = 0

    init(token: GoogleCalendarToken? = GoogleCalendarToken(accessToken: "old", refreshToken: "refresh", expiresAt: .distantFuture)) {
        self.token = token
    }

    func reply(_ status: Int, _ body: String = "{}") { lock.withLock { replies.append(.init(status: status, body: body)) } }
    var sent: [URLRequest] { lock.withLock { requests } }

    var backend: GoogleCalendarBackend {
        GoogleCalendarBackend(
            config: .init(clientID: "abc123.apps.googleusercontent.com"),
            transport: { [self] request in
                let next: Reply = lock.withLock {
                    requests.append(request)
                    return replies.isEmpty ? Reply(status: 200, body: "{}") : replies.removeFirst()
                }
                let response = HTTPURLResponse(url: request.url!, statusCode: next.status, httpVersion: nil, headerFields: nil)!
                return (Data(next.body.utf8), response)
            },
            loadToken: { [self] in lock.withLock { token } },
            saveToken: { [self] t in lock.withLock { token = t; saved.append(t) }; return true },
            deleteToken: { [self] in lock.withLock { token = nil; deleted += 1 } },
            now: { Date(timeIntervalSince1970: 1_800_000_000) })
    }
}

private let draft = CalendarEventDraft(
    key: "exam:x", title: "CIS 2400 · final exam", location: nil, timing: .allDay(day: "2026-12-15"),
    recurrence: nil, timeZoneID: "America/New_York")

@Suite("CalendarSync Google backend")
struct CalendarSyncGoogleBackendTests {
    @Test("a token near expiry is refreshed first and the new one is saved")
    func refreshes() async throws {
        let stub = GoogleStub(token: .init(accessToken: "old", refreshToken: "refresh", expiresAt: Date(timeIntervalSince1970: 1_800_000_010)))
        stub.reply(200, #"{"access_token":"fresh","expires_in":3600}"#)
        stub.reply(200, #"{"id":"ev1"}"#)
        let id = try await stub.backend.create(draft, calendarID: "cal")
        #expect(id == "ev1")
        #expect(stub.sent.count == 2)
        #expect(stub.sent[0].url?.host == "oauth2.googleapis.com")
        #expect(stub.sent[1].value(forHTTPHeaderField: "Authorization") == "Bearer fresh")
        #expect(stub.saved.last?.accessToken == "fresh")
        #expect(stub.saved.last?.refreshToken == "refresh")
    }

    @Test("invalid_grant deletes the token and reports revoked")
    func revoked() async throws {
        let stub = GoogleStub(token: .init(accessToken: "old", refreshToken: "refresh", expiresAt: Date(timeIntervalSince1970: 1_800_000_010)))
        stub.reply(400, #"{"error":"invalid_grant"}"#)
        await #expect(throws: CalendarBackendError.revoked) { try await stub.backend.create(draft, calendarID: "cal") }
        #expect(stub.deleted == 1)
        #expect(stub.token == nil)
    }

    @Test("no token at all reads as revoked")
    func noToken() async {
        let stub = GoogleStub(token: nil)
        await #expect(throws: CalendarBackendError.revoked) { try await stub.backend.create(draft, calendarID: "cal") }
        #expect(stub.sent.isEmpty)
    }

    @Test("a 401 forces one refresh and one retry; a second 401 is revoked")
    func unauthorized() async throws {
        let stub = GoogleStub()
        stub.reply(401)
        stub.reply(200, #"{"access_token":"fresh","expires_in":3600}"#)
        stub.reply(200, #"{"id":"ev9"}"#)
        #expect(try await stub.backend.create(draft, calendarID: "cal") == "ev9")
        #expect(stub.sent.count == 3)

        let dead = GoogleStub()
        dead.reply(401)
        dead.reply(200, #"{"access_token":"fresh","expires_in":3600}"#)
        dead.reply(401)
        await #expect(throws: CalendarBackendError.revoked) { try await dead.backend.create(draft, calendarID: "cal") }
    }

    @Test("a 404 on an event delete is success; on an update it is eventGone")
    func goneEvents() async throws {
        let stub = GoogleStub()
        stub.reply(404)
        try await stub.backend.delete(eventID: "e", calendarID: "c")
        stub.reply(404)
        await #expect(throws: CalendarBackendError.eventGone) {
            try await stub.backend.update(eventID: "e", draft: draft, calendarID: "c")
        }
        stub.reply(410)
        try await stub.backend.removeCalendar(id: "c")
    }

    @Test("a 404 on the calendar creates a new one")
    func calendarGone() async throws {
        let stub = GoogleStub()
        stub.reply(404)
        stub.reply(200, #"{"id":"newcal"}"#)
        let result = try await stub.backend.ensureCalendar(existingID: "oldcal")
        #expect(result.id == "newcal" && result.created)
        #expect(stub.sent.count == 2)
        let kept = GoogleStub()
        kept.reply(200, #"{"id":"oldcal"}"#)
        let again = try await kept.backend.ensureCalendar(existingID: "oldcal")
        #expect(again.id == "oldcal" && !again.created)
    }

    @Test("a server error or a dead network is transient")
    func transient() async {
        let stub = GoogleStub()
        stub.reply(503)
        await #expect(throws: CalendarBackendError.transient) { try await stub.backend.create(draft, calendarID: "c") }
        stub.reply(403)
        await #expect(throws: CalendarBackendError.transient) { try await stub.backend.create(draft, calendarID: "c") }
    }

    @Test("no request carries a client secret, and sign-out revokes then forgets")
    func noSecret() async {
        let stub = GoogleStub(token: .init(accessToken: "old", refreshToken: "refresh", expiresAt: Date(timeIntervalSince1970: 1_800_000_010)))
        stub.reply(200, #"{"access_token":"fresh","expires_in":3600}"#)
        stub.reply(200, #"{"id":"ev1"}"#)
        _ = try? await stub.backend.create(draft, calendarID: "cal")
        await stub.backend.signOut()
        for request in stub.sent {
            let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
            let urlText = request.url?.absoluteString ?? ""
            #expect(body.contains("client_secret") == false)
            #expect(urlText.contains("client_secret") == false)
        }
        #expect(stub.sent.last?.url?.host == "oauth2.googleapis.com")
        #expect(stub.sent.last?.url?.path == "/revoke")
        #expect(stub.deleted == 1)
    }
}
