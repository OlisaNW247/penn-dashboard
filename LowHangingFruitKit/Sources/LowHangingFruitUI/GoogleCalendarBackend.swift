import Foundation
import LowHangingFruitKit

/// Google Calendar through its REST API, from this phone, with the
/// `calendar.app.created` scope: Smooth can see and change only calendars it
/// made, so the "only the Smooth calendar" rule is also Google's own.
///
/// Everything outside the network and the Keychain is injected (`transport`,
/// the three token closures, `now`), so tests drive it with stubs. A token or
/// a URL carrying one is never logged, and no request carries a client
/// secret (there is none: PKCE).
struct GoogleCalendarBackend: CalendarBackend {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    var config: GoogleCalendarOAuth.Config
    var transport: Transport
    var loadToken: @Sendable () -> GoogleCalendarToken?
    var saveToken: @Sendable (GoogleCalendarToken) -> Bool
    var deleteToken: @Sendable () -> Void
    var now: @Sendable () -> Date

    init(
        config: GoogleCalendarOAuth.Config = GoogleCalendarConfig.oauth,
        transport: @escaping Transport = GoogleCalendarBackend.ephemeralTransport,
        loadToken: @escaping @Sendable () -> GoogleCalendarToken? = { GoogleCalendarTokenStore.load() },
        saveToken: @escaping @Sendable (GoogleCalendarToken) -> Bool = { GoogleCalendarTokenStore.save($0) },
        deleteToken: @escaping @Sendable () -> Void = { GoogleCalendarTokenStore.delete() },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.config = config
        self.transport = transport
        self.loadToken = loadToken
        self.saveToken = saveToken
        self.deleteToken = deleteToken
        self.now = now
    }

    /// An ephemeral session with no cookie storage: nothing the Google
    /// endpoints set is kept, and nothing of the student's browser is sent.
    static let ephemeralTransport: Transport = { request in
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        let (data, response) = try await URLSession(configuration: configuration).data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    // MARK: CalendarBackend

    func ensureCalendar(existingID: String?) async throws -> (id: String, created: Bool) {
        if let existingID {
            let (_, outcome) = try await send { GoogleCalendarRequests.getCalendar(id: existingID, accessToken: $0) }
            switch outcome {
            case .ok: return (existingID, false)
            case .gone: break
            default: throw CalendarBackendError.transient
            }
        }
        let (data, outcome) = try await send { GoogleCalendarRequests.createCalendar(summary: "Smooth", accessToken: $0) }
        guard outcome == .ok, let id = GoogleCalendarRequests.decodeID(data) else { throw CalendarBackendError.transient }
        return (id, true)
    }

    func create(_ draft: CalendarEventDraft, calendarID: String) async throws -> String {
        let (data, outcome) = try await send {
            GoogleCalendarRequests.insertEvent(calendarID: calendarID, draft: draft, accessToken: $0)
        }
        switch outcome {
        case .ok:
            guard let id = GoogleCalendarRequests.decodeID(data) else { throw CalendarBackendError.transient }
            return id
        case .gone: throw CalendarBackendError.calendarGone
        default: throw CalendarBackendError.transient
        }
    }

    func update(eventID: String, draft: CalendarEventDraft, calendarID: String) async throws -> String {
        let (data, outcome) = try await send {
            GoogleCalendarRequests.updateEvent(calendarID: calendarID, eventID: eventID, draft: draft, accessToken: $0)
        }
        switch outcome {
        case .ok: return GoogleCalendarRequests.decodeID(data) ?? eventID
        case .gone: throw CalendarBackendError.eventGone
        default: throw CalendarBackendError.transient
        }
    }

    func delete(eventID: String, calendarID: String) async throws {
        let (_, outcome) = try await send {
            GoogleCalendarRequests.deleteEvent(calendarID: calendarID, eventID: eventID, accessToken: $0)
        }
        switch outcome {
        case .ok, .gone: return
        default: throw CalendarBackendError.transient
        }
    }

    func removeCalendar(id: String) async throws {
        let (_, outcome) = try await send { GoogleCalendarRequests.deleteCalendar(id: id, accessToken: $0) }
        switch outcome {
        case .ok, .gone: return
        default: throw CalendarBackendError.transient
        }
    }

    /// Best-effort: ask Google to revoke the grant, then forget the token
    /// whatever the answer was.
    func signOut() async {
        if let token = loadToken() {
            _ = try? await transport(GoogleCalendarOAuth.revokeRequest(token: token.refreshToken))
        }
        deleteToken()
    }

    // MARK: Requests

    /// One call with a good token. A near-expired token is refreshed first; a
    /// 401 forces one refresh and one retry, and a second 401 means the grant
    /// is dead.
    private func send(_ build: (String) -> URLRequest) async throws -> (Data, GoogleCalendarRequests.Outcome) {
        var forceRefresh = false
        while true {
            let access = try await accessToken(forceRefresh: forceRefresh)
            let data: Data
            let status: Int
            do {
                let (body, response) = try await transport(build(access))
                data = body
                status = response.statusCode
            } catch {
                throw CalendarBackendError.transient
            }
            let outcome = GoogleCalendarRequests.classify(status: status)
            if outcome == .unauthorized {
                guard !forceRefresh else { throw CalendarBackendError.revoked }
                forceRefresh = true
                continue
            }
            return (data, outcome)
        }
    }

    private func accessToken(forceRefresh: Bool) async throws -> String {
        guard let token = loadToken() else { throw CalendarBackendError.revoked }
        guard forceRefresh || token.needsRefresh(now: now()) else { return token.accessToken }

        let data: Data
        let status: Int
        do {
            let (body, response) = try await transport(
                GoogleCalendarOAuth.refreshRequest(config: config, refreshToken: token.refreshToken))
            data = body
            status = response.statusCode
        } catch {
            throw CalendarBackendError.transient
        }
        guard (200...299).contains(status) else {
            if GoogleCalendarOAuth.classifyTokenFailure(status: status, body: data) == .revoked {
                deleteToken()
                throw CalendarBackendError.revoked
            }
            throw CalendarBackendError.transient
        }
        guard let fresh = GoogleCalendarOAuth.decodeTokenResponse(data, now: now(), existingRefreshToken: token.refreshToken) else {
            throw CalendarBackendError.transient
        }
        _ = saveToken(fresh)
        return fresh.accessToken
    }
}
