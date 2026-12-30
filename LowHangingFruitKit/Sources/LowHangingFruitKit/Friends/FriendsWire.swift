import Foundation

// The wire of `penn-verify` and `friends` (`backend/PROTOCOL.md` → Friends).
// The server is camelCase; `BackendJSON` leaves keys alone, so the property
// names here are the wire names.
//
// Decoding is lenient element by element (the `AgentDraftList` lesson): a list
// that held one malformed friend must not turn into "no friends" because a
// plain `[T]` threw for the whole array. Every list below decodes through
// `LenientList`, which always advances the unkeyed container and drops what is
// not a well-formed element.

/// One element, or nil for anything that is not one. Always decodes, so the
/// unkeyed container always advances.
struct LenientElement<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

private func lenientArray<T: Decodable, K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, as: T.Type) -> [T] {
    guard let raw = try? c.decodeIfPresent([LenientElement<T>].self, forKey: key) else { return [] }
    return raw.compactMap(\.value)
}

/// Another student, as the server shows them: an id only a person who may see
/// them is ever given, and a name as they typed it.
public struct FriendsPerson: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let firstName: String
    public let lastName: String
    /// The version of the person's profile picture, when they have one. A new
    /// number means a new picture, so a cached file is keyed on it.
    public let avatar: Int?

    public init(id: String, firstName: String, lastName: String = "", avatar: Int? = nil) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.avatar = avatar
    }

    enum CodingKeys: String, CodingKey { case id, firstName, lastName, avatar }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        firstName = try c.decode(String.self, forKey: .firstName)
        lastName = (try? c.decodeIfPresent(String.self, forKey: .lastName)) ?? ""
        avatar = (try? c.decodeIfPresent(Int.self, forKey: .avatar)) ?? nil
    }
}

/// A class two students are in, with the name and term when Canvas gave them.
public struct FriendsSharedClass: Codable, Hashable, Sendable {
    public let code: String
    public let name: String?
    public let term: String?

    public init(code: String, name: String? = nil, term: String? = nil) {
        self.code = code
        self.name = name
        self.term = term
    }

    enum CodingKeys: String, CodingKey { case code, name, term }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil
        term = (try? c.decodeIfPresent(String.self, forKey: .term)) ?? nil
    }
}

/// Whose turn it is on a boop. An unknown word reads as "can_send": the worst
/// outcome is a boop button the server then answers with 409.
public enum FriendsBoopState: String, Codable, Hashable, Sendable {
    case canSend = "can_send"
    case waiting
    case canReply = "can_reply"

    public init(from decoder: Decoder) throws {
        let raw = try? decoder.singleValueContainer().decode(String.self)
        self = raw.flatMap(FriendsBoopState.init(rawValue:)) ?? .canSend
    }
}

public struct FriendsFriend: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let firstName: String
    public let lastName: String
    public let classYear: Int?
    public let shared: [FriendsSharedClass]
    public let boop: FriendsBoopState
    public let avatar: Int?

    public init(id: String, firstName: String, lastName: String = "", classYear: Int? = nil,
                shared: [FriendsSharedClass] = [], boop: FriendsBoopState = .canSend, avatar: Int? = nil) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.classYear = classYear
        self.shared = shared
        self.boop = boop
        self.avatar = avatar
    }

    enum CodingKeys: String, CodingKey { case id, firstName, lastName, classYear, shared, boop, avatar }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        firstName = try c.decode(String.self, forKey: .firstName)
        lastName = (try? c.decodeIfPresent(String.self, forKey: .lastName)) ?? ""
        classYear = (try? c.decodeIfPresent(Int.self, forKey: .classYear)) ?? nil
        shared = lenientArray(c, .shared, as: FriendsSharedClass.self)
        boop = (try? c.decodeIfPresent(FriendsBoopState.self, forKey: .boop)) ?? .canSend
        avatar = (try? c.decodeIfPresent(Int.self, forKey: .avatar)) ?? nil
    }

    public var person: FriendsPerson { FriendsPerson(id: id, firstName: firstName, lastName: lastName, avatar: avatar) }
}

/// An unseen boop from a friend.
public struct FriendsBoop: Codable, Hashable, Sendable {
    public let from: String
    public let emoji: String
    public let at: Date?

    public init(from: String, emoji: String, at: Date? = nil) {
        self.from = from
        self.emoji = emoji
        self.at = at
    }

    enum CodingKeys: String, CodingKey { case from, emoji, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        from = try c.decode(String.self, forKey: .from)
        emoji = try c.decode(String.self, forKey: .emoji)
        at = (try? c.decodeIfPresent(Date.self, forKey: .at)) ?? nil
    }
}

/// The `list` shape, which `match` answers too.
public struct FriendsList: Decodable, Hashable, Sendable {
    public var candidates: [FriendsPerson]
    public var friends: [FriendsFriend]
    public var boops: [FriendsBoop]
    /// Candidate id to the caller's own uploaded hash that matched, for the
    /// candidates a `match` answer tagged with one (`"hash"`, PROTOCOL.md). Kept
    /// out of `FriendsPerson` on purpose: a person is cached to disk and drawn
    /// by screens, and a phone-number hash belongs in neither. Empty for a
    /// `list` answer, whose candidates carry no hash.
    public var candidateHashes: [String: String]
    /// Class code to how many friends are in it, sent when the student has
    /// finished setup but the switch is off: counts only, no names. Absent
    /// (an older server, or the switch on) reads as none.
    public var locked: [String: Int]
    /// Someone who has the student's number is waiting for this phone's
    /// upload (PROTOCOL.md). Only `list` says it; absent reads as false.
    public var nudge: Bool

    public static let empty = FriendsList(candidates: [], friends: [], boops: [])

    public init(candidates: [FriendsPerson], friends: [FriendsFriend], boops: [FriendsBoop],
                candidateHashes: [String: String] = [:], locked: [String: Int] = [:], nudge: Bool = false) {
        self.candidates = candidates
        self.friends = friends
        self.boops = boops
        self.candidateHashes = candidateHashes
        self.locked = locked
        self.nudge = nudge
    }

    /// One candidate's id and optional hash, read on its own so a malformed
    /// element costs only itself. A hash that is not 64 lowercase hex
    /// characters is read as absent: it could not match anything uploaded.
    private struct TaggedCandidate: Decodable {
        let id: String
        let hash: String?
        enum CodingKeys: String, CodingKey { case id, hash }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            let raw = (try? c.decodeIfPresent(String.self, forKey: .hash)) ?? nil
            hash = raw.flatMap { $0.count == 64 && $0.allSatisfy { "0123456789abcdef".contains($0) } ? $0 : nil }
        }
    }

    enum CodingKeys: String, CodingKey { case candidates, friends, boops, locked, nudge }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        candidates = lenientArray(c, .candidates, as: FriendsPerson.self)
        friends = lenientArray(c, .friends, as: FriendsFriend.self)
        boops = lenientArray(c, .boops, as: FriendsBoop.self)
        var hashes: [String: String] = [:]
        for tagged in lenientArray(c, .candidates, as: TaggedCandidate.self) {
            if let hash = tagged.hash { hashes[tagged.id] = hash }
        }
        candidateHashes = hashes
        // One bad count costs only itself, and a count under one is nothing.
        var counts: [String: Int] = [:]
        if let raw = try? c.decodeIfPresent([String: LenientElement<Int>].self, forKey: .locked) {
            for (code, element) in raw { if let n = element.value, n > 0 { counts[code] = n } }
        }
        locked = counts
        nudge = ((try? c.decodeIfPresent(Bool.self, forKey: .nudge)) ?? nil) ?? false
    }
}

/// `penn-verify` `status`.
public struct FriendsStatus: Decodable, Hashable, Sendable {
    public let verified: Bool
    public let email: String?
    public let firstName: String?
    public let lastName: String?
    public let hasPhone: Bool
    public let visible: Bool
    public let classYear: Int?
    public let nameLockedUntil: Date?
    /// The version of the student's own picture, when they have set one.
    public let avatar: Int?

    public init(verified: Bool, email: String? = nil, firstName: String? = nil, lastName: String? = nil,
                hasPhone: Bool = false, visible: Bool = false, classYear: Int? = nil,
                nameLockedUntil: Date? = nil, avatar: Int? = nil) {
        self.avatar = avatar
        self.verified = verified
        self.email = email
        self.firstName = firstName
        self.lastName = lastName
        self.hasPhone = hasPhone
        self.visible = visible
        self.classYear = classYear
        self.nameLockedUntil = nameLockedUntil
    }

    enum CodingKeys: String, CodingKey {
        case verified, email, firstName, lastName, hasPhone, visible, classYear, nameLockedUntil, avatar
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verified = (try? c.decodeIfPresent(Bool.self, forKey: .verified)) ?? false
        email = (try? c.decodeIfPresent(String.self, forKey: .email)) ?? nil
        firstName = (try? c.decodeIfPresent(String.self, forKey: .firstName)) ?? nil
        lastName = (try? c.decodeIfPresent(String.self, forKey: .lastName)) ?? nil
        hasPhone = (try? c.decodeIfPresent(Bool.self, forKey: .hasPhone)) ?? false
        visible = (try? c.decodeIfPresent(Bool.self, forKey: .visible)) ?? false
        classYear = (try? c.decodeIfPresent(Int.self, forKey: .classYear)) ?? nil
        nameLockedUntil = (try? c.decodeIfPresent(Date.self, forKey: .nameLockedUntil)) ?? nil
        avatar = (try? c.decodeIfPresent(Int.self, forKey: .avatar)) ?? nil
    }
}

/// `settings`.
public struct FriendsSettings: Decodable, Hashable, Sendable {
    public let visible: Bool
    public let hiddenCourses: [String]

    public init(visible: Bool, hiddenCourses: [String] = []) {
        self.visible = visible
        self.hiddenCourses = hiddenCourses
    }

    enum CodingKeys: String, CodingKey { case visible, hiddenCourses }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        visible = (try? c.decodeIfPresent(Bool.self, forKey: .visible)) ?? false
        hiddenCourses = (try? c.decodeIfPresent([String].self, forKey: .hiddenCourses)) ?? []
    }
}

/// `course`: the friends in one Canvas course.
public struct FriendsCoursePeople: Decodable, Hashable, Sendable {
    public let friends: [FriendsPerson]
    public init(friends: [FriendsPerson]) { self.friends = friends }

    enum CodingKeys: String, CodingKey { case friends }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        friends = lenientArray(c, .friends, as: FriendsPerson.self)
    }
}

/// A friend who took a class, with the term they told us.
public struct FriendsTook: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let firstName: String
    public let lastName: String
    public let term: String?
    public let avatar: Int?
    /// The server's flag that this person took the class with the professor
    /// the student has now. Absent or not a bool reads as false: unknown is
    /// never shown as a claim.
    public let sameProfessor: Bool

    public init(id: String, firstName: String, lastName: String = "", term: String? = nil, avatar: Int? = nil,
                sameProfessor: Bool = false) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.term = term
        self.avatar = avatar
        self.sameProfessor = sameProfessor
    }

    enum CodingKeys: String, CodingKey { case id, firstName, lastName, term, avatar, sameProfessor }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        firstName = try c.decode(String.self, forKey: .firstName)
        lastName = (try? c.decodeIfPresent(String.self, forKey: .lastName)) ?? ""
        term = (try? c.decodeIfPresent(String.self, forKey: .term)) ?? nil
        avatar = (try? c.decodeIfPresent(Int.self, forKey: .avatar)) ?? nil
        sameProfessor = (try? c.decodeIfPresent(Bool.self, forKey: .sameProfessor)) ?? false
    }
}

/// One entry of `took`: who took a code, and who is in it now.
public struct FriendsTookCourse: Codable, Hashable, Sendable {
    public let code: String
    public let took: [FriendsTook]
    public let taking: [FriendsPerson]

    public init(code: String, took: [FriendsTook] = [], taking: [FriendsPerson] = []) {
        self.code = code
        self.took = took
        self.taking = taking
    }

    enum CodingKeys: String, CodingKey { case code, took, taking }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        took = lenientArray(c, .took, as: FriendsTook.self)
        taking = lenientArray(c, .taking, as: FriendsPerson.self)
    }
}

public struct FriendsTookResponse: Decodable, Hashable, Sendable {
    public let courses: [FriendsTookCourse]
    public init(courses: [FriendsTookCourse]) { self.courses = courses }

    enum CodingKeys: String, CodingKey { case courses }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        courses = lenientArray(c, .courses, as: FriendsTookCourse.self)
    }
}

/// A class a student took (code and term), as uploaded by `past_courses` and
/// echoed in `friend`.
public struct PastCourse: Codable, Hashable, Sendable {
    public let code: String
    public let term: String
    /// The registrar section ("001") when it is known from a Canvas concluded
    /// course's name; nil for a degree-history entry, which carries none. The
    /// server uses it to tell a class taken with the same professor from the
    /// same code taken with another.
    public let section: String?
    /// Set by the server in `friend` rows only: this class was taken with the
    /// professor the student has now. Never part of an upload.
    public let sameProfessor: Bool

    public init(code: String, term: String, section: String? = nil, sameProfessor: Bool = false) {
        self.code = code
        self.term = term
        self.section = Self.validSection(section)
        self.sameProfessor = sameProfessor
    }

    /// One to four ASCII digits, else nil, so the server's own check never has
    /// to refuse a whole upload for one odd name.
    public static func validSection(_ raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              (1...4).contains(text.count),
              text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return text
    }

    enum CodingKeys: String, CodingKey { case code, term, section, sameProfessor }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        term = (try? c.decodeIfPresent(String.self, forKey: .term)) ?? ""
        section = Self.validSection((try? c.decodeIfPresent(String.self, forKey: .section)) ?? nil)
        sameProfessor = (try? c.decodeIfPresent(Bool.self, forKey: .sameProfessor)) ?? false
    }

    /// The upload shape: `section` only when there is one, and no flag.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .code)
        try c.encode(term, forKey: .term)
        try c.encodeIfPresent(section, forKey: .section)
    }
}

/// `friend`: one friend's sheet.
public struct FriendsDetail: Decodable, Hashable, Sendable {
    public let id: String
    public let firstName: String
    public let lastName: String
    public let classYear: Int?
    public let sharedNow: [FriendsSharedClass]
    public let tookYours: [PastCourse]
    public let bothTook: [PastCourse]
    public let boop: FriendsBoopState
    public let avatar: Int?

    public init(id: String, firstName: String, lastName: String = "", classYear: Int? = nil,
                sharedNow: [FriendsSharedClass] = [], tookYours: [PastCourse] = [],
                bothTook: [PastCourse] = [], boop: FriendsBoopState = .canSend, avatar: Int? = nil) {
        self.avatar = avatar
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.classYear = classYear
        self.sharedNow = sharedNow
        self.tookYours = tookYours
        self.bothTook = bothTook
        self.boop = boop
    }

    enum CodingKeys: String, CodingKey {
        case id, firstName, lastName, classYear, sharedNow, tookYours, bothTook, boop, avatar
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        firstName = try c.decode(String.self, forKey: .firstName)
        lastName = (try? c.decodeIfPresent(String.self, forKey: .lastName)) ?? ""
        classYear = (try? c.decodeIfPresent(Int.self, forKey: .classYear)) ?? nil
        sharedNow = lenientArray(c, .sharedNow, as: FriendsSharedClass.self)
        tookYours = lenientArray(c, .tookYours, as: PastCourse.self)
        bothTook = lenientArray(c, .bothTook, as: PastCourse.self)
        boop = (try? c.decodeIfPresent(FriendsBoopState.self, forKey: .boop)) ?? .canSend
        avatar = (try? c.decodeIfPresent(Int.self, forKey: .avatar)) ?? nil
    }
}

/// `blocks`.
public struct FriendsBlocked: Decodable, Hashable, Sendable {
    public let blocked: [FriendsPerson]
    public init(blocked: [FriendsPerson]) { self.blocked = blocked }

    enum CodingKeys: String, CodingKey { case blocked }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blocked = lenientArray(c, .blocked, as: FriendsPerson.self)
    }
}

/// The answer of every action whose body the phone does not read
/// (`{"ok":true}`, `{"sent":true}`, `{"left":true}`, `{"stored":n}`).
public struct FriendsAck: Decodable, Sendable {
    public init() {}
    public init(from decoder: Decoder) throws {}
}

/// `avatar_set`: the new version of the student's own picture.
public struct FriendsAvatarSet: Decodable, Hashable, Sendable {
    public let avatar: Int?
    public init(avatar: Int?) { self.avatar = avatar }

    enum CodingKeys: String, CodingKey { case avatar }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        avatar = (try? c.decodeIfPresent(Int.self, forKey: .avatar)) ?? nil
    }
}

/// `avatar`: one person's picture as base64 JPEG, or null when they have none.
public struct FriendsAvatarImage: Decodable, Hashable, Sendable {
    public let jpeg: String?
    public let avatar: Int?
    public init(jpeg: String?, avatar: Int? = nil) {
        self.jpeg = jpeg
        self.avatar = avatar
    }

    enum CodingKeys: String, CodingKey { case jpeg, avatar }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jpeg = (try? c.decodeIfPresent(String.self, forKey: .jpeg)) ?? nil
        avatar = (try? c.decodeIfPresent(Int.self, forKey: .avatar)) ?? nil
    }
}

/// The four reasons a report may carry.
public enum FriendsReportReason: String, Codable, CaseIterable, Sendable {
    case impersonation
    case harassment
    case notAStudent = "not_a_student"
    case other
}

/// Every request body of both functions. One struct with optional fields, so a
/// field that does not apply is absent from the JSON (the synthesized encoder
/// omits nils). The only text about a person that can be in a body is the
/// student's own first and last name in `profile`; a contact's name has no
/// field here, which is the point.
public struct FriendsRequest: Encodable, Sendable, Equatable {
    public var action: String
    public var email: String?
    public var code: String?
    public var firstName: String?
    public var lastName: String?
    public var phoneHash: String?
    public var classYear: Int?
    public var visible: Bool?
    public var hiddenCourses: [String]?
    public var courses: [PastCourse]?
    public var hashes: [String]?
    public var userId: String?
    public var userIds: [String]?
    public var courseId: String?
    public var codes: [String]?
    public var emoji: String?
    public var reason: String?
    public var note: String?
    public var token: String?
    public var environment: String?
    public var id: String?
    public var jpeg: String?

    public init(action: String) { self.action = action }

    // MARK: penn-verify
    public static func send(email: String) -> FriendsRequest { var r = Self(action: "send"); r.email = email; return r }
    public static func check(email: String, code: String) -> FriendsRequest {
        var r = Self(action: "check"); r.email = email; r.code = code; return r
    }
    public static func profile(firstName: String?, lastName: String?, phoneHash: String?, classYear: Int? = nil) -> FriendsRequest {
        var r = Self(action: "profile"); r.firstName = firstName; r.lastName = lastName
        r.phoneHash = phoneHash; r.classYear = classYear; return r
    }
    public static let status = FriendsRequest(action: "status")
    public static let leave = FriendsRequest(action: "leave")

    // MARK: friends
    public static let list = FriendsRequest(action: "list")
    public static func settings(visible: Bool? = nil, hiddenCourses: [String]? = nil) -> FriendsRequest {
        var r = Self(action: "settings"); r.visible = visible; r.hiddenCourses = hiddenCourses; return r
    }
    public static func pastCourses(_ courses: [PastCourse]) -> FriendsRequest {
        var r = Self(action: "past_courses"); r.courses = courses; return r
    }
    public static func match(hashes: [String]) -> FriendsRequest { var r = Self(action: "match"); r.hashes = hashes; return r }
    public static func confirm(userId: String) -> FriendsRequest { var r = Self(action: "confirm"); r.userId = userId; return r }
    public static func reject(userId: String) -> FriendsRequest { var r = Self(action: "reject"); r.userId = userId; return r }
    public static func course(courseId: String?, code: String?) -> FriendsRequest {
        var r = Self(action: "course"); r.courseId = courseId; r.code = code; return r
    }
    public static func took(codes: [String]) -> FriendsRequest { var r = Self(action: "took"); r.codes = codes; return r }
    public static func friend(userId: String) -> FriendsRequest { var r = Self(action: "friend"); r.userId = userId; return r }
    public static func boop(userId: String, emoji: String) -> FriendsRequest {
        var r = Self(action: "boop"); r.userId = userId; r.emoji = emoji; return r
    }
    public static func boopsSeen(userIds: [String]) -> FriendsRequest {
        var r = Self(action: "boops_seen"); r.userIds = userIds; return r
    }
    public static func block(userId: String) -> FriendsRequest { var r = Self(action: "block"); r.userId = userId; return r }
    public static func unblock(userId: String) -> FriendsRequest { var r = Self(action: "unblock"); r.userId = userId; return r }
    public static let blocks = FriendsRequest(action: "blocks")
    public static func report(userId: String, reason: FriendsReportReason, note: String?) -> FriendsRequest {
        var r = Self(action: "report"); r.userId = userId; r.reason = reason.rawValue; r.note = note; return r
    }
    public static func avatarSet(jpegBase64: String) -> FriendsRequest {
        var r = Self(action: "avatar_set"); r.jpeg = jpegBase64; return r
    }
    public static let avatarDelete = FriendsRequest(action: "avatar_delete")
    public static func avatar(id: String) -> FriendsRequest { var r = Self(action: "avatar"); r.id = id; return r }
    public static func pushToken(_ token: String, environment: String) -> FriendsRequest {
        var r = Self(action: "push_token"); r.token = token; r.environment = environment; return r
    }
    public static func pushTokenDelete(_ token: String) -> FriendsRequest {
        var r = Self(action: "push_token_delete"); r.token = token; return r
    }
}
