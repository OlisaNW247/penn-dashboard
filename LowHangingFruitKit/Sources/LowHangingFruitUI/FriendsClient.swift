import Foundation
import LowHangingFruitKit

/// Why a friends call failed, in the terms the screens branch on. The shared
/// `BackendError` carries a status and not the server's error code, so the
/// mapping is by status and by which call it was: the same 409 means "waiting"
/// for a boop and "not visible" for past classes. Nothing here holds an email,
/// a code, a hash or a name, and nothing logs one.
enum FriendsError: Error, Equatable, Sendable {
    /// No answer at all (offline, a timeout, a dropped connection).
    case offline
    /// 426: this build is below the update floor.
    case updateRequired
    /// 429: too many tries; wait.
    case rateLimited
    /// 429 on a boop: thirty a day.
    case boopCap
    /// The email code was wrong, expired or used up. One answer for all of
    /// them, as the server's.
    case invalidCode
    /// 502 on `send`: the mail provider refused.
    case emailFailed
    /// 400 elsewhere: the server refused the body.
    case badRequest
    /// 409 on `profile` with a name in it: the name was set less than thirty
    /// days ago.
    case nameLocked
    /// 409 turning visibility on without a name and a number.
    case notReady
    /// 409 uploading past classes while not visible.
    case notVisible
    /// 409 on a boop: the friend has not replied to the last one.
    case waiting
    /// 409 on anything else: there is no verified profile.
    case notVerified
    case notFound
    case forbidden
    /// 503: the kill switch is on.
    case disabled
    case tooLarge
    /// Raised by the phone before any request: the number is not one.
    case badNumber
    /// Raised by the phone before any request: a first and last name are both
    /// needed and the app holds only part of one.
    case needsName
    /// Raised by the phone: contacts permission is not given.
    case contactsDenied
    case other

    enum Call: Equatable, Sendable {
        case send, check
        case profile(nameSent: Bool)
        case settings(visibleOn: Bool)
        case pastCourses, boop, other
    }

    static func map(_ error: Error, call: Call) -> FriendsError {
        if let known = error as? FriendsError { return known }
        guard let backend = error as? BackendError else { return .other }
        switch backend {
        case .transport: return .offline
        case .unauthorized, .notConfigured, .decoding: return .other
        case .quotaExceeded: return call == .boop ? .boopCap : .rateLimited
        case .http(let status):
            switch status {
            case 400: return call == .check ? .invalidCode : .badRequest
            case 403: return .forbidden
            case 404: return .notFound
            case 409:
                switch call {
                case .profile(let nameSent): return nameSent ? .nameLocked : .notVerified
                case .settings(let visibleOn): return visibleOn ? .notReady : .notVerified
                case .pastCourses: return .notVisible
                case .boop: return .waiting
                default: return .notVerified
                }
            case 413: return .tooLarge
            case 426: return .updateRequired
            case 429: return call == .boop ? .boopCap : .rateLimited
            case 502: return call == .send ? .emailFailed : .offline
            case 503: return .disabled
            default: return status >= 500 ? .offline : .other
            }
        }
    }
}

/// One method per action of `penn-verify` and `friends` (`backend/PROTOCOL.md`
/// → Friends). `AppState` talks to this and never to `BackendClient`, so the
/// pass and the actions are tested against a fake.
protocol FriendsAPI: Sendable {
    // penn-verify
    func sendCode(email: String) async throws
    func checkCode(email: String, code: String) async throws
    func saveProfile(firstName: String?, lastName: String?, phoneHash: String?, classYear: Int?) async throws
    func status() async throws -> FriendsStatus
    func leave() async throws

    // friends
    func list() async throws -> FriendsList
    func settings(visible: Bool?, hiddenCourses: [String]?) async throws -> FriendsSettings
    func pastCourses(_ courses: [PastCourse]) async throws
    func match(hashes: [String]) async throws -> FriendsList
    func confirm(userId: String) async throws
    func reject(userId: String) async throws
    func course(courseId: String?, code: String?) async throws -> [FriendsPerson]
    func took(codes: [String]) async throws -> [FriendsTookCourse]
    func friend(userId: String) async throws -> FriendsDetail
    func boop(userId: String, emoji: String) async throws
    func boopsSeen(userIds: [String]) async throws
    func block(userId: String) async throws
    func unblock(userId: String) async throws
    func blocks() async throws -> [FriendsPerson]
    func report(userId: String, reason: FriendsReportReason, note: String?) async throws
    func pushToken(_ token: String, environment: String) async throws
    func pushTokenDelete(_ token: String) async throws

    // Profile pictures. `avatarSet` answers the new version (nil when the
    // server did not say); `avatarFetch` answers base64 JPEG or null.
    func avatarSet(jpeg: Data) async throws -> Int?
    func avatarDelete() async throws
    func avatarFetch(id: String) async throws -> FriendsAvatarImage
}

/// The live implementation over the app's one backend client, which attaches
/// the bearer, `apikey` and `X-Smooth-Version` and retries a stale token once.
/// Errors leave here as `FriendsError`.
struct LiveFriendsClient: FriendsAPI {
    let client: BackendClient

    private static let verify = "penn-verify"
    private static let friends = "friends"

    private func send<T: Decodable>(_ function: String, _ request: FriendsRequest,
                                    call: FriendsError.Call = .other) async throws -> T {
        do {
            return try await client.post(function, body: request)
        } catch {
            throw FriendsError.map(error, call: call)
        }
    }

    // MARK: penn-verify

    func sendCode(email: String) async throws {
        let _: FriendsAck = try await send(Self.verify, .send(email: email), call: .send)
    }

    func checkCode(email: String, code: String) async throws {
        let _: FriendsAck = try await send(Self.verify, .check(email: email, code: code), call: .check)
    }

    func saveProfile(firstName: String?, lastName: String?, phoneHash: String?, classYear: Int?) async throws {
        let nameSent = firstName != nil || lastName != nil
        let _: FriendsAck = try await send(
            Self.verify, .profile(firstName: firstName, lastName: lastName, phoneHash: phoneHash, classYear: classYear),
            call: .profile(nameSent: nameSent))
    }

    func status() async throws -> FriendsStatus { try await send(Self.verify, .status) }

    func leave() async throws {
        let _: FriendsAck = try await send(Self.verify, .leave)
    }

    // MARK: friends

    func list() async throws -> FriendsList { try await send(Self.friends, .list) }

    func settings(visible: Bool?, hiddenCourses: [String]?) async throws -> FriendsSettings {
        try await send(Self.friends, .settings(visible: visible, hiddenCourses: hiddenCourses),
                       call: .settings(visibleOn: visible == true))
    }

    func pastCourses(_ courses: [PastCourse]) async throws {
        let _: FriendsAck = try await send(Self.friends, .pastCourses(courses), call: .pastCourses)
    }

    func match(hashes: [String]) async throws -> FriendsList {
        try await send(Self.friends, .match(hashes: hashes))
    }

    func confirm(userId: String) async throws {
        let _: FriendsAck = try await send(Self.friends, .confirm(userId: userId))
    }

    func reject(userId: String) async throws {
        let _: FriendsAck = try await send(Self.friends, .reject(userId: userId))
    }

    func course(courseId: String?, code: String?) async throws -> [FriendsPerson] {
        let answer: FriendsCoursePeople = try await send(Self.friends, .course(courseId: courseId, code: code))
        return answer.friends
    }

    func took(codes: [String]) async throws -> [FriendsTookCourse] {
        let answer: FriendsTookResponse = try await send(Self.friends, .took(codes: codes))
        return answer.courses
    }

    func friend(userId: String) async throws -> FriendsDetail {
        try await send(Self.friends, .friend(userId: userId))
    }

    func boop(userId: String, emoji: String) async throws {
        let _: FriendsAck = try await send(Self.friends, .boop(userId: userId, emoji: emoji), call: .boop)
    }

    func boopsSeen(userIds: [String]) async throws {
        let _: FriendsAck = try await send(Self.friends, .boopsSeen(userIds: userIds))
    }

    func block(userId: String) async throws {
        let _: FriendsAck = try await send(Self.friends, .block(userId: userId))
    }

    func unblock(userId: String) async throws {
        let _: FriendsAck = try await send(Self.friends, .unblock(userId: userId))
    }

    func blocks() async throws -> [FriendsPerson] {
        let answer: FriendsBlocked = try await send(Self.friends, .blocks)
        return answer.blocked
    }

    func report(userId: String, reason: FriendsReportReason, note: String?) async throws {
        let _: FriendsAck = try await send(Self.friends, .report(userId: userId, reason: reason, note: note))
    }

    func pushToken(_ token: String, environment: String) async throws {
        let _: FriendsAck = try await send(Self.friends, .pushToken(token, environment: environment))
    }

    func pushTokenDelete(_ token: String) async throws {
        let _: FriendsAck = try await send(Self.friends, .pushTokenDelete(token))
    }

    func avatarSet(jpeg: Data) async throws -> Int? {
        let answer: FriendsAvatarSet = try await send(Self.friends, .avatarSet(jpegBase64: jpeg.base64EncodedString()))
        return answer.avatar
    }

    func avatarDelete() async throws {
        let _: FriendsAck = try await send(Self.friends, .avatarDelete)
    }

    func avatarFetch(id: String) async throws -> FriendsAvatarImage {
        try await send(Self.friends, .avatar(id: id))
    }
}
