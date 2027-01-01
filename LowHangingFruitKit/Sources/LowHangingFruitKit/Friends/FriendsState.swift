import Foundation

/// "is this them?": a candidate whose verified name does not look like the name
/// the student saved for that number ("Roomie" for Ben Carter). Rejecting was
/// permanent and silent, so the student is asked instead.
///
/// `savedName` is the one piece of a contact card the phone keeps. It is here
/// so the question survives a relaunch, and it goes nowhere else: no request,
/// no log, no widget, no notification, no chat context.
public struct FriendsNameQuestion: Codable, Hashable, Sendable, Identifiable {
    /// The candidate's id, which `confirm` and `reject` take.
    public let id: String
    public let firstName: String
    public let lastName: String
    public let savedName: String

    public init(id: String, firstName: String, lastName: String, savedName: String) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.savedName = savedName
    }

    /// The page shows this many; the rest wait their turn.
    public static let shownCap = 3

    /// The questions that still stand after a pass. Only a current candidate
    /// can be asked about (the server takes a decision for nobody else), a name
    /// that now agrees ends the question, and the older ones keep their place
    /// so a row does not jump under a finger.
    public static func carried(_ previous: [FriendsNameQuestion], asked: [FriendsNameQuestion] = [],
                               agreed: Set<String> = [], candidates: [FriendsPerson]) -> [FriendsNameQuestion] {
        let current = Set(candidates.map(\.id))
        var out = previous
        for question in asked {
            if let index = out.firstIndex(where: { $0.id == question.id }) { out[index] = question }
            else { out.append(question) }
        }
        return out.filter { current.contains($0.id) && !agreed.contains($0.id) }
    }
}

/// What the phone knows about the student's friends right now: names and class
/// codes only, the `list` answer kept as the screens draw it. The one piece of
/// a contact card in it is the saved name inside an unanswered question
/// (`FriendsNameQuestion`); there is no number and no hash.
public struct FriendsSnapshot: Codable, Hashable, Sendable {
    public var candidates: [FriendsPerson]
    public var friends: [FriendsFriend]
    public var boops: [FriendsBoop]
    public var updatedAt: Date?
    /// Friends per class code while the switch is off (counts, no names).
    public var locked: [String: Int]
    /// Short names of friends who took a current class with the student's
    /// professor, keyed by class code. From one `took` call per foreground
    /// pass, kept here so the card reads it without asking anyone.
    public var tookWithProfessor: [String: [String]]
    /// Candidates waiting for the student to say whether it is them.
    public var questions: [FriendsNameQuestion]

    public static let empty = FriendsSnapshot(candidates: [], friends: [], boops: [], updatedAt: nil)

    public init(candidates: [FriendsPerson] = [], friends: [FriendsFriend] = [],
                boops: [FriendsBoop] = [], updatedAt: Date? = nil, locked: [String: Int] = [:],
                tookWithProfessor: [String: [String]] = [:], questions: [FriendsNameQuestion] = []) {
        self.questions = questions
        self.candidates = candidates
        self.friends = friends
        self.boops = boops
        self.updatedAt = updatedAt
        self.locked = locked
        self.tookWithProfessor = tookWithProfessor
    }

    public init(list: FriendsList, at date: Date? = nil) {
        self.init(candidates: list.candidates, friends: list.friends, boops: list.boops, updatedAt: date,
                  locked: list.locked)
    }

    enum CodingKeys: String, CodingKey { case candidates, friends, boops, updatedAt, locked, tookWithProfessor, questions }

    /// A file written before `locked` existed has no such key, and must still
    /// load: the cache is the card's first paint.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        candidates = try c.decode([FriendsPerson].self, forKey: .candidates)
        friends = try c.decode([FriendsFriend].self, forKey: .friends)
        boops = try c.decode([FriendsBoop].self, forKey: .boops)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt)
        locked = (try? c.decodeIfPresent([String: Int].self, forKey: .locked)) ?? [:]
        tookWithProfessor = (try? c.decodeIfPresent([String: [String]].self, forKey: .tookWithProfessor)) ?? [:]
        questions = (try? c.decodeIfPresent([FriendsNameQuestion].self, forKey: .questions)) ?? []
    }

    public var isEmpty: Bool { candidates.isEmpty && friends.isEmpty && boops.isEmpty && locked.isEmpty && questions.isEmpty }

    /// Friends in a class while the switch is off, from the server's counts.
    public func lockedCount(for code: String) -> Int {
        guard let key = FriendsCourseCode.normalize(code) else { return 0 }
        return locked.first { FriendsCourseCode.normalize($0.key) == key }?.value ?? 0
    }

    /// The most friends any one class holds: a lower bound on how many people
    /// the switch hides, since the server gives per-class counts only.
    public var lockedPeople: Int { locked.values.max() ?? 0 }

    /// Friends in the class right now. `code` is normalised first, so a card's
    /// "cis1210" and the server's "CIS 1210" meet.
    public func friends(in code: String) -> [FriendsFriend] {
        guard let key = FriendsCourseCode.normalize(code) else { return [] }
        return friends.filter { friend in
            friend.shared.contains { FriendsCourseCode.normalize($0.code) == key }
        }
    }

    /// From a `took` answer: per normalised code, the short names of people
    /// flagged `sameProfessor`, in the server's order, once each. A code with
    /// nobody flagged is left out.
    public func professorNames(from courses: [FriendsTookCourse]) -> [String: [String]] {
        let known = friends.map(\.person) + candidates
        var out: [String: [String]] = [:]
        for course in courses {
            guard let key = FriendsCourseCode.normalize(course.code) else { continue }
            var seen = Set<String>()
            let flagged = course.took.filter { $0.sameProfessor && seen.insert($0.id).inserted }
            guard !flagged.isEmpty else { continue }
            let people = flagged.map { FriendsPerson(id: $0.id, firstName: $0.firstName, lastName: $0.lastName) }
            out[key] = people.map { FriendsNames.short($0, among: known + people) }
        }
        return out
    }

    /// The number a card shows after its code. Zero hides the hint.
    public func classCount(for code: String) -> Int { friends(in: code).count }

    /// The newest unseen boop (the dark bar's one line), or nil.
    public var newestBoop: FriendsBoop? {
        boops.max { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) }
    }

    public func friend(id: String) -> FriendsFriend? { friends.first { $0.id == id } }

    /// "maya" for a first name, with the last initial only when two people
    /// share a first name, so a chip row never has two the same.
    public func shortName(of person: FriendsPerson) -> String {
        FriendsNames.short(person, among: friends.map(\.person) + candidates)
    }
}

/// Short lowercase names for rows, chips and answers.
public enum FriendsNames {
    public static func short(_ person: FriendsPerson, among others: [FriendsPerson]) -> String {
        let first = person.firstName.trimmingCharacters(in: .whitespaces).lowercased()
        let clash = others.contains {
            $0.id != person.id && $0.firstName.trimmingCharacters(in: .whitespaces).lowercased() == first
        }
        guard clash, let initial = person.lastName.trimmingCharacters(in: .whitespaces).first else { return first }
        return "\(first) \(String(initial).lowercased())"
    }

    /// "maya", "maya and jordan", "maya, jordan and sam".
    public static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
    }
}

/// Where the student stands in setting friends up, as the pass and the screens
/// read it. `contactsAllowed` is the phone's own permission; the rest is what
/// the server said (`status`, `settings`).
public struct FriendsSetup: Hashable, Sendable {
    public var loaded: Bool
    public var verified: Bool
    public var email: String?
    public var firstName: String?
    public var lastName: String?
    public var hasPhone: Bool
    public var visible: Bool
    public var contactsAllowed: Bool
    public var hiddenCourses: [String]
    /// The version of the student's own profile picture, nil when none.
    public var avatar: Int?

    public static let empty = FriendsSetup(loaded: false, verified: false, email: nil, firstName: nil,
                                           lastName: nil, hasPhone: false, visible: false,
                                           contactsAllowed: false, hiddenCourses: [])

    public init(loaded: Bool = false, verified: Bool = false, email: String? = nil, firstName: String? = nil,
                lastName: String? = nil, hasPhone: Bool = false, visible: Bool = false,
                contactsAllowed: Bool = false, hiddenCourses: [String] = [], avatar: Int? = nil) {
        self.avatar = avatar
        self.loaded = loaded
        self.verified = verified
        self.email = email
        self.firstName = firstName
        self.lastName = lastName
        self.hasPhone = hasPhone
        self.visible = visible
        self.contactsAllowed = contactsAllowed
        self.hiddenCourses = hiddenCourses
    }

    /// Setup finished (verified, named, a number held) with the switch off:
    /// the state in which the server sends `locked` counts.
    public var isSwitchedOff: Bool {
        verified && hasPhone && !visible && !(firstName ?? "").isEmpty && !(lastName ?? "").isEmpty
    }

    /// What the setup's last-step switch shows before the student touches it:
    /// on for a profile being set up now (no number yet when the sheet
    /// opened), and whatever the server holds for an existing one, which is
    /// never flipped on its behalf.
    public static func switchDefault(startedWithoutNumber: Bool, serverVisible: Bool) -> Bool {
        serverVisible || startedWithoutNumber
    }

    /// What "done" sends: the switch's value, only when it differs from the
    /// server's and the profile can take it (verified, holding a number).
    public static func doneAction(want: Bool, serverVisible: Bool, verified: Bool, hasPhone: Bool) -> Bool? {
        guard verified, hasPhone, want != serverVisible else { return nil }
        return want
    }

    /// The server will give this student results: verified, a number held and
    /// visible. Until then every answer is the empty shape.
    public var isActive: Bool { verified && hasPhone && visible }

    /// The next thing the setup screen should ask for, in order.
    public enum Step: Equatable, Sendable { case email, name, phone, contacts, visible, done }

    public var nextStep: Step {
        if !verified { return .email }
        if (firstName ?? "").isEmpty || (lastName ?? "").isEmpty { return .name }
        if !hasPhone { return .phone }
        if !contactsAllowed { return .contacts }
        if !visible { return .visible }
        return .done
    }

    public mutating func apply(_ status: FriendsStatus) {
        loaded = true
        verified = status.verified
        email = status.email
        firstName = status.firstName
        lastName = status.lastName
        hasPhone = status.hasPhone
        visible = status.visible
        avatar = status.avatar
    }
}

/// The one dashboard line that says a class code can be tapped. In the
/// two-phone run nothing told a student who had not set up.
public enum FriendsIntro {
    public static let dismissedKey = "friendsIntroDismissedV1"

    /// `setupLoaded` so the line never shows before the server has said where
    /// the student stands. The joined and term lines win the slot.
    public static func shouldShow(available: Bool, setupLoaded: Bool, verified: Bool, dismissed: Bool,
                                  otherLine: Bool) -> Bool {
        available && setupLoaded && !verified && !dismissed && !otherLine
    }
}

/// Pure rules for when the pass runs and what it sends.
public enum FriendsPassRules {
    /// An automatic run at most this often.
    public static let throttle: TimeInterval = 600
    /// A full contact upload at most this often; between them the pass only
    /// asks for `list`.
    ///
    /// It was a day until the first run of two phones against a local server
    /// (2026-12-30): the server never stores a number that is not a student's,
    /// so when a friend joins AFTER you, nothing on the server remembers that
    /// you have their number, and the two of you only match when your phone
    /// uploads its contacts again. With a day between uploads, a friend you
    /// invited was invisible for up to a day after joining. An hour keeps the
    /// wait short; the server allows 12 `match` calls an hour.
    public static let fullMatchSpacing: TimeInterval = 3_600
    /// The faster spacing while someone is likely to be joining because of
    /// this student: right after setup and right after an invite is sent.
    /// Fifteen minutes, so a student with three batches of contacts still
    /// stays inside the server's 12 calls an hour.
    public static let fastMatchSpacing: TimeInterval = 900
    /// How long the faster spacing lasts after setup or an invite.
    public static let fastMatchWindow: TimeInterval = 3 * 86_400
    /// How often the screens may re-read `list` for tap states.
    public static let lightRefreshSpacing: TimeInterval = 20
    /// The same, when the app merely comes back to the foreground.
    public static let foregroundRefreshSpacing: TimeInterval = 60

    public static func lightRefreshDue(last: Date?, now: Date, minimum: TimeInterval) -> Bool {
        guard let last else { return true }
        return now < last || now.timeIntervalSince(last) >= minimum
    }

    /// The server's cap per `match`.
    public static let batchSize = 1_000

    public static func shouldStart(available: Bool, isBackground: Bool, isRunning: Bool,
                                   lastRun: Date?, now: Date, force: Bool) -> Bool {
        guard available, !isBackground, !isRunning else { return false }
        if force { return true }
        guard let lastRun else { return true }
        return now < lastRun || now.timeIntervalSince(lastRun) >= throttle
    }

    public static func fullMatchDue(lastFull: Date?, now: Date, force: Bool, fastUntil: Date? = nil) -> Bool {
        if force { return true }
        guard let lastFull else { return true }
        let fast = fastUntil.map { now < $0 } ?? false
        let spacing = fast ? fastMatchSpacing : fullMatchSpacing
        return now < lastFull || now.timeIntervalSince(lastFull) >= spacing
    }

    /// A candidate the phone has not looked at yet needs a fresh upload
    /// whatever the spacing says, because only a `match` answer says which
    /// contact card to check it against. One already waiting on the student's
    /// answer does not count: it stays a candidate until they tap, and counting
    /// it would upload the address book on every pass until then.
    public static func candidatesNeedUpload(_ candidates: [String], asked: Set<String>) -> Bool {
        candidates.contains { !asked.contains($0) }
    }

    /// How often a nudged light refresh may force a pass. A friend whose
    /// number the student does not have keeps the nudge on for good, so it
    /// needs a floor of its own.
    public static let nudgePassSpacing: TimeInterval = 5 * 60

    /// Whether a nudge is news. Someone who has this student's number while
    /// the student does not have theirs keeps the server's nudge on for good,
    /// and acting on it every time would upload the address book on every
    /// pass for nothing. So an upload made because of a nudge is followed by
    /// one `list`: a nudge still there is one an upload cannot answer, and it
    /// is `spent` until a `list` comes back without it. The cost: while a
    /// stale nudge stands, a real newcomer waits for the ordinary spacing.
    public static func nudgeIsNews(nudge: Bool, spent: Bool) -> Bool { nudge && !spent }

    /// The spent flag after a `list` answer: cleared the moment the nudge
    /// goes away, set only by the check that follows a nudge-driven upload.
    public static func nudgeSpent(after nudge: Bool, wasSpent: Bool, checkingAfterUpload: Bool) -> Bool {
        if !nudge { return false }
        return checkingAfterUpload ? true : wasSpent
    }

    public static func nudgePassDue(nudge: Bool, last: Date?, now: Date) -> Bool {
        nudge && lightRefreshDue(last: last, now: now, minimum: nudgePassSpacing)
    }

    public static func batches(of hashes: [String]) -> [[String]] {
        stride(from: 0, to: hashes.count, by: batchSize).map {
            Array(hashes[$0..<min($0 + batchSize, hashes.count)])
        }
    }

    /// Whether the feature exists on this install. `demoArgument` is the DEBUG
    /// launch argument, honoured only together with fixture data.
    public static func isAvailable(flag: Bool, demoArgument: Bool, isFixtureData: Bool,
                                   isPenn: Bool, pastOnboarding: Bool, hasBackend: Bool) -> Bool {
        if demoArgument && isFixtureData { return true }
        guard flag else { return false }
        if isFixtureData { return true }
        return isPenn && pastOnboarding && hasBackend
    }
}

/// A contact card as the phone reads it. Names are used for the name check
/// and nowhere else.
public struct ContactCard: Hashable, Sendable {
    public var givenName: String
    public var familyName: String
    public var phoneNumbers: [String]

    public init(givenName: String, familyName: String, phoneNumbers: [String]) {
        self.givenName = givenName
        self.familyName = familyName
        self.phoneNumbers = phoneNumbers
    }
}

/// The hashes to upload and the cards behind them. Built once per full run.
public struct FriendsContactIndex: Sendable {
    /// Unique hashes, in first-seen order.
    public let hashes: [String]
    /// Every card that held at least one usable number.
    public let cards: [ContactCard]
    /// The cards behind each uploaded hash. Several cards can share a number
    /// ("Maya" and "Maya econ"), and any one of them matching is enough.
    private let cardsByHash: [String: [ContactCard]]

    public init(cards allCards: [ContactCard]) {
        var seen = Set<String>()
        var out: [String] = []
        var kept: [ContactCard] = []
        var byHash: [String: [ContactCard]] = [:]
        for card in allCards {
            var useful = false
            for raw in card.phoneNumbers {
                guard let hash = PhoneE164.hashOfRaw(raw) else { continue }
                useful = true
                if seen.insert(hash).inserted { out.append(hash) }
                if byHash[hash]?.contains(card) != true { byHash[hash, default: []].append(card) }
            }
            if useful { kept.append(card) }
        }
        hashes = out
        cards = kept
        cardsByHash = byHash
    }

    /// What the student calls the person behind this number, for the question
    /// asked when the names disagree. Nil when no card there has any name,
    /// because there is then nothing to ask with.
    public func savedName(for hash: String) -> String? {
        (cardsByHash[hash] ?? []).lazy.map { card in
            [card.givenName, card.familyName]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }.first { !$0.isEmpty }
    }

    /// Whether the contact card(s) saved under `hash` plausibly are
    /// `candidate`. The server tells the phone which uploaded hash matched a
    /// candidate, so the name is compared with that number's cards and no
    /// others: a stranger claiming "Maya" with a number saved as "Alex" does
    /// not pass even though some other contact is a Maya. An unknown hash has
    /// no cards and so never matches.
    public func hasCard(matching candidate: FriendsPerson, hash: String) -> Bool {
        (cardsByHash[hash] ?? []).contains {
            FriendNameCheck.matches(contactGiven: $0.givenName, contactFamily: $0.familyName,
                                    verifiedFirst: candidate.firstName, verifiedLast: candidate.lastName)
        }
    }
}

/// A file of the `FriendsSnapshot`, names and codes only. Inert (never reads or
/// writes) when it has no directory, and `default()` is inert under the test
/// runner, so a unit test cannot reach a real phone's file. Cleared on leave
/// and on a Canvas disconnect.
public struct FriendsCache: Sendable {
    private static let fileName = "friends.json"
    public let fileURL: URL?

    public init(directory: URL?) {
        fileURL = directory?.appendingPathComponent(Self.fileName)
    }

    public static func `default`() -> FriendsCache {
        guard !SharedDefaults.isTestRunner else { return FriendsCache(directory: nil) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return FriendsCache(directory: base.appendingPathComponent("LowHangingFruit", isDirectory: true))
    }

    public func load() -> FriendsSnapshot {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return .empty }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(FriendsSnapshot.self, from: data)) ?? .empty
    }

    public func save(_ snapshot: FriendsSnapshot) {
        guard let fileURL else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
        #if os(iOS)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                               ofItemAtPath: fileURL.path)
        #endif
    }

    public func clear() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }
}
