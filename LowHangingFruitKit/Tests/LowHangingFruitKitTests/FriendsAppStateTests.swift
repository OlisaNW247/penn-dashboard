import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// MARK: Fakes

/// A friends server in memory. Config is fixed at init; only the log mutates,
/// under a lock. Every request is recorded as the JSON the live client would
/// have sent, so a test can read the whole conversation.
final class FakeFriendsAPI: FriendsAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [String] = []
    private var actions: [String] = []
    private var sizes: [Int] = []

    let statusAnswer: FriendsStatus
    let matchAnswer: FriendsList
    let listAnswer: FriendsList
    let tookAnswer: [FriendsTookCourse]
    let failing: Set<String>

    init(status: FriendsStatus = FriendsStatus(verified: true, email: "m•••@upenn.edu", firstName: "Sam", lastName: "Rivera",
                                               hasPhone: true, visible: true),
         match: FriendsList = .empty, list: FriendsList = .empty, took: [FriendsTookCourse] = [], failing: Set<String> = []) {
        statusAnswer = status; matchAnswer = match; listAnswer = list; tookAnswer = took; self.failing = failing
    }

    private func record(_ request: FriendsRequest) throws {
        let json = (try? BackendJSON.encoder().encode(request)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        lock.lock(); bodies.append(json); actions.append(request.action); lock.unlock()
        if failing.contains(request.action) { throw BackendError.transport }
    }

    private func noteMatch(_ n: Int) { lock.lock(); sizes.append(n); lock.unlock() }

    var allBodies: [String] { lock.lock(); defer { lock.unlock() }; return bodies }
    var allActions: [String] { lock.lock(); defer { lock.unlock() }; return actions }
    var matchSizes: [Int] { lock.lock(); defer { lock.unlock() }; return sizes }
    func count(_ action: String) -> Int { allActions.filter { $0 == action }.count }

    func sendCode(email: String) async throws { try record(.send(email: email)) }
    func checkCode(email: String, code: String) async throws { try record(.check(email: email, code: code)) }
    func saveProfile(firstName: String?, lastName: String?, phoneHash: String?, classYear: Int?) async throws {
        try record(.profile(firstName: firstName, lastName: lastName, phoneHash: phoneHash, classYear: classYear))
    }
    func status() async throws -> FriendsStatus { try record(.status); return statusAnswer }
    func leave() async throws { try record(.leave) }
    func list() async throws -> FriendsList { try record(.list); return decided ?? listAnswer }
    func settings(visible: Bool?, hiddenCourses: [String]?) async throws -> FriendsSettings {
        try record(.settings(visible: visible, hiddenCourses: hiddenCourses))
        return FriendsSettings(visible: visible ?? statusAnswer.visible, hiddenCourses: hiddenCourses ?? [])
    }
    func pastCourses(_ courses: [PastCourse]) async throws { try record(.pastCourses(courses)) }
    func match(hashes: [String]) async throws -> FriendsList {
        try record(.match(hashes: hashes))
        noteMatch(hashes.count)
        return decided ?? matchAnswer
    }
    func confirm(userId: String) async throws { try record(.confirm(userId: userId)) }
    func reject(userId: String) async throws { try record(.reject(userId: userId)) }
    func course(courseId: String?, code: String?) async throws -> [FriendsPerson] {
        try record(.course(courseId: courseId, code: code)); return []
    }
    func took(codes: [String]) async throws -> [FriendsTookCourse] { try record(.took(codes: codes)); return tookAnswer }
    func friend(userId: String) async throws -> FriendsDetail {
        try record(.friend(userId: userId)); return FriendsDetail(id: userId, firstName: "X")
    }
    func boop(userId: String, emoji: String) async throws { try record(.boop(userId: userId, emoji: emoji)) }
    func boopsSeen(userIds: [String]) async throws { try record(.boopsSeen(userIds: userIds)) }
    func block(userId: String) async throws { try record(.block(userId: userId)) }
    func unblock(userId: String) async throws { try record(.unblock(userId: userId)) }
    func blocks() async throws -> [FriendsPerson] { try record(.blocks); return [] }
    func report(userId: String, reason: FriendsReportReason, note: String?) async throws {
        try record(.report(userId: userId, reason: reason, note: note))
    }
    func pushToken(_ token: String, environment: String) async throws { try record(.pushToken(token, environment: environment)) }
    func pushTokenDelete(_ token: String) async throws { try record(.pushTokenDelete(token)) }

    /// What `list` and `match` answer once a confirm or reject has landed.
    var afterDecision: FriendsList?
    private var decided: FriendsList? {
        count("confirm") + count("reject") > 0 ? afterDecision : nil
    }

    // Avatars: the version the fake hands out, and the pictures it holds by id.
    var avatarVersion: Int? = 7
    var pictures: [String: String] = [:]
    /// Runs while an upload is "on the wire", for the double-tap test.
    var duringAvatarSet: (@Sendable () async -> Void)?
    func avatarSet(jpeg: Data) async throws -> Int? {
        try record(.avatarSet(jpegBase64: jpeg.base64EncodedString()))
        await duringAvatarSet?()
        return avatarVersion
    }
    func avatarDelete() async throws { try record(.avatarDelete) }
    func avatarFetch(id: String) async throws -> FriendsAvatarImage {
        try record(.avatar(id: id))
        return FriendsAvatarImage(jpeg: pictures[id], avatar: pictures[id] == nil ? nil : 3)
    }
}

struct FakeContacts: ContactsReading {
    var authorization: ContactsAuthorization = .authorized
    var cards: [ContactCard] = []
    func requestAccess() async -> Bool { authorization == .authorized }
    func readContacts() async throws -> [ContactCard] { cards }
}

/// A Canvas that answers from fixed values, so no test reaches a cookie jar.
struct FakeFriendsCanvas: FriendsCanvasReading {
    var name: CanvasSelfName.Name?
    var sites: [CanvasConcludedCourses.Site]?
    func selfName() async -> CanvasSelfName.Name? { name }
    func concludedCourses() async -> [CanvasConcludedCourses.Site]? { sites }
}

// MARK: Pure and source-level pins

@Suite("Friends: copy, plists and wiring")
struct FriendsWiringTests {
    private func packageRoot() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private func repoRoot() -> URL { packageRoot().deletingLastPathComponent() }
    private func read(_ url: URL) throws -> String {
        try #require(FileManager.default.fileExists(atPath: url.path), "\(url.path) is not there")
        return try String(contentsOf: url, encoding: .utf8)
    }
    private func ui(_ name: String) throws -> String {
        try read(packageRoot().appendingPathComponent("Sources/LowHangingFruitUI/\(name)"))
    }

    @Test("every string is lowercase and says neither anonymous nor hashed")
    func register() {
        for s in FriendsCopy.allStrings {
            #expect(s == s.lowercased(), "\(s)")
            #expect(!s.lowercased().contains("anonymous"), "\(s)")
            #expect(!s.lowercased().contains("hashed"), "\(s)")
        }
        for error in FriendsCopyCases.errors {
            let m = FriendsCopy.message(for: error)
            #expect(m == m.lowercased() && !m.isEmpty, "\(m)")
            #expect(!m.lowercased().contains("anonymous") && !m.lowercased().contains("hashed"))
        }
    }

    @Test("no string a student reads says boop: the word is tap")
    func noBoop() {
        for s in FriendsCopy.allSamples + FriendsCopyCases.errors.map(FriendsCopy.message(for:)) {
            #expect(!s.lowercased().contains("boop"), "\(s)")
        }
        #expect(FriendsCopy.booped == "tapped 👋")
        #expect(FriendsCopy.boopedYou(name: "Maya", emoji: "👋") == "maya tapped you 👋")
        #expect(FriendsCopy.boopLabel("🔥") == "tap 🔥")
        #expect(FriendsCopy.message(for: .waiting) == "waiting for a tap back")
        #expect(FriendsCopy.message(for: .boopCap) == "that's enough taps for today")
    }

    @Test("the spec's fixed strings are exact")
    func fixed() {
        #expect(FriendsCopy.showMeToContacts == "show me to my contacts")
        #expect(FriendsCopy.classNamesOnly == "class names only. never times or rooms.")
        #expect(FriendsCopy.seeWhosInThisClass == "see who's in this class")
        #expect(FriendsCopy.fromYourContacts == "from your contacts. nobody to add.")
        #expect(FriendsCopy.hereNow == "here now")
        #expect(FriendsCopy.tookIt == "took it")
        #expect(FriendsCopy.boop == "tap")
        #expect(FriendsCopy.boopBack == "tap back")
        #expect(FriendsCopy.showMeInThisClass == "show me in this class")
        #expect(FriendsCopy.leaveFriends == "leave friends")
    }

    @Test("the hint, the opened-card line and the boop bar")
    func lines() {
        #expect(FriendsCopy.cardHint(count: 0) == nil)
        #expect(FriendsCopy.cardHint(count: 2) == "· 2")
        #expect(FriendsCopy.inThisClass(names: []) == nil)
        #expect(FriendsCopy.inThisClass(names: ["maya"]) == "maya is in this class")
        #expect(FriendsCopy.inThisClass(names: ["maya", "jordan"]) == "maya, jordan are in this class")
        #expect(FriendsCopy.inThisClass(names: ["maya", "jordan", "a", "b", "c"]) == "maya, jordan +3 are in this class")
        #expect(FriendsCopy.boopBar(name: "Maya", emoji: "👋", code: "CIS 1210") == "maya tapped you 👋 · CIS 1210 · tap back")
        #expect(FriendsCopy.boopBar(name: "Maya", emoji: "👋", code: nil) == "maya tapped you 👋 · tap back")
    }

    @Test("NSContactsUsageDescription is in Info.plist and in project.yml's app target, and nowhere else")
    func contactsString() throws {
        let expected = "finds friends who use smooth. names stay on your phone."
        let plistData = try Data(contentsOf: repoRoot().appendingPathComponent("App/Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any])
        #expect(plist["NSContactsUsageDescription"] as? String == expected)

        let yml = try read(repoRoot().appendingPathComponent("project.yml"))
        let widget = try #require(yml.range(of: "\n  LHFWidgetExtension:"))
        let found = try #require(yml.range(of: "NSContactsUsageDescription:"))
        #expect(found.lowerBound < widget.lowerBound)
        let line = yml[found.upperBound...].prefix(while: { $0 != "\n" })
        #expect(line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) == expected)
        #expect(yml.components(separatedBy: "NSContactsUsageDescription:").count == 2)
        // The widget's own plist, if any, must not ask for contacts.
        let widgetPlist = repoRoot().appendingPathComponent("LHFWidget/Info.plist")
        if FileManager.default.fileExists(atPath: widgetPlist.path) {
            #expect(!(try read(widgetPlist)).contains("NSContactsUsageDescription"))
        }
    }

    @Test("the flag is off")
    func flagOff() {
        #expect(FeatureFlags.friends == false)
    }

    @Test("the background refresh never names friends")
    func backgroundIsClean() throws {
        let text = try ui("BackgroundRefresh.swift").lowercased()
        #expect(!text.contains("friend"))
        #expect(!text.contains("boop"))
    }

    @Test("the pass is called from the foreground refresh and the launch task, after the snapshot passes")
    func callSites() throws {
        let content = try ui("ContentView.swift")
        let root = try ui("RootView.swift")
        #expect(content.contains("await state.friendsPass()"))
        #expect(root.contains("await state.friendsPass()"))
        let a = try #require(content.range(of: "await state.agentSnapshotPass()"))
        let b = try #require(content.range(of: "await state.friendsPass()"))
        #expect(a.lowerBound < b.lowerBound)
    }

    @Test("a Canvas disconnect leaves friends and clears the cache")
    func disconnect() throws {
        let state = try ui("AppState.swift")
        let body = try #require(state.range(of: "func disconnectCanvas("))
        let rest = state[body.lowerBound...]
        #expect(rest.prefix(8_000).contains("leaveFriendsOnDisconnect()"))
    }

    @Test("only the contacts file imports Contacts, and no friends request has a contact-name field")
    func contactNamesStayHome() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: packageRoot().appendingPathComponent("Sources").path + "/LowHangingFruitUI")
        for name in files where name.hasSuffix(".swift") && name != "FriendsContacts.swift" {
            let text = try ui(name)
            #expect(!text.contains("import Contacts"), "\(name)")
        }
        let wire = try read(packageRoot().appendingPathComponent("Sources/LowHangingFruitKit/Friends/FriendsWire.swift"))
        #expect(!wire.contains("givenName") && !wire.contains("familyName") && !wire.contains("contactName"))
    }

    @Test("the pass is behind the availability check and refuses a background wake")
    func passGuards() throws {
        let text = try ui("AppState+Friends.swift")
        #expect(text.contains("available: friendsAvailable"))
        #expect(text.contains("renewalContext == .background"))
    }
}

enum FriendsCopyCases {
    static let errors: [FriendsError] = [
        .offline, .updateRequired, .rateLimited, .boopCap, .invalidCode, .emailFailed, .badRequest, .nameLocked,
        .notReady, .notVisible, .waiting, .notVerified, .notFound, .forbidden, .disabled, .tooLarge, .badNumber,
        .needsName, .contactsDenied, .other,
    ]
}

@Suite("Friends: error mapping")
struct FriendsErrorMappingTests {
    @Test("by status and by call")
    func table() {
        func map(_ e: BackendError, _ c: FriendsError.Call) -> FriendsError { FriendsError.map(e, call: c) }
        #expect(map(.transport, .other) == .offline)
        #expect(map(.http(400), .check) == .invalidCode)
        #expect(map(.http(400), .other) == .badRequest)
        #expect(map(.http(409), .boop) == .waiting)
        #expect(map(.http(409), .pastCourses) == .notVisible)
        #expect(map(.http(409), .profile(nameSent: true)) == .nameLocked)
        #expect(map(.http(409), .profile(nameSent: false)) == .notVerified)
        #expect(map(.http(409), .settings(visibleOn: true)) == .notReady)
        #expect(map(.http(409), .settings(visibleOn: false)) == .notVerified)
        #expect(map(.quotaExceeded(resetAt: nil), .boop) == .boopCap)
        #expect(map(.quotaExceeded(resetAt: nil), .send) == .rateLimited)
        #expect(map(.http(426), .other) == .updateRequired)
        #expect(map(.http(503), .other) == .disabled)
        #expect(map(.http(404), .other) == .notFound)
        #expect(map(.http(403), .other) == .forbidden)
        #expect(map(.http(413), .other) == .tooLarge)
        #expect(map(.http(502), .send) == .emailFailed)
        #expect(map(.http(502), .other) == .offline)
        #expect(map(.unauthorized, .other) == .other)
        #expect(map(.decoding, .other) == .other)
        #expect(FriendsError.map(CancellationError(), call: .other) == .other)
        #expect(FriendsError.map(FriendsError.badNumber, call: .other) == .badNumber)
    }

    @Test("a name splits into first and last, and the greeting's placeholder is nothing")
    func splitting() {
        #expect(AppState.friendsSplitName("Maya Chen") == ("Maya", "Chen"))
        #expect(AppState.friendsSplitName("  Maya  van der Berg ") == ("Maya", "van der Berg"))
        #expect(AppState.friendsSplitName("Maya") == ("Maya", ""))
        #expect(AppState.friendsSplitName("there") == ("", ""))
        #expect(AppState.friendsSplitName("") == ("", ""))
    }
}

@Suite("Friends: sample data")
struct FriendsSampleDataTests {
    @Test("invented friends, with counts on the sample courses")
    func sample() {
        let snapshot = SampleData.friendsSnapshot()
        #expect(snapshot.classCount(for: "CIS 1210") == 2)
        #expect(snapshot.classCount(for: "MGMT 1010") == 2)
        #expect(snapshot.classCount(for: "MEAM 1010") == 1)
        let names = Set((snapshot.friends.map(\.person) + snapshot.candidates).map { "\($0.firstName) \($0.lastName)".lowercased() })
        #expect(names == ["maya chen", "jordan lee", "alex kim", "priya shah", "sam ortiz"])
        #expect(snapshot.newestBoop?.from == "demo-maya")
        #expect(!SampleData.friendsTook(codes: ["cis1200"]).isEmpty)
        #expect(SampleData.friendsTook(codes: ["ECON 1"]).isEmpty)
        #expect(SampleData.friendsDetail(id: "demo-maya")?.firstName == "Maya")
        #expect(SampleData.friendsDetail(id: "nobody") == nil)
        #expect(SampleData.friendsSetup().isActive)
    }
}

// MARK: AppState against fakes

@MainActor
@Suite("Friends: the pass and the actions", .serialized)
struct FriendsPassTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func makeState(api: FakeFriendsAPI?, contacts: FakeContacts = FakeContacts(),
                           canvas: FakeFriendsCanvas = FakeFriendsCanvas(),
                           available: Bool? = true, fixture: Bool = false) throws -> (AppState, URL) {
        let suite = "FriendsPassTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(fixture)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("friends-pass-\(UUID().uuidString)")
        state.friendsAvailableOverrideForTesting = available
        state.friendsAPIOverride = api
        state.friendsContacts = contacts
        state.friendsCanvasOverride = canvas
        state.friendsDefaults = defaults
        state.friendsCache = FriendsCache(directory: dir)
        return (state, dir)
    }

    private func numbers(_ n: Int) -> [ContactCard] {
        (0..<n).map { ContactCard(givenName: "Contact", familyName: "\($0)", phoneNumbers: [String(format: "(215) 555-%04d", $0)]) }
    }

    private static let maya = FriendsPerson(id: "u-maya", firstName: "Maya", lastName: "Chen")
    private static let jordan = FriendsPerson(id: "u-jordan", firstName: "Jordan", lastName: "Lee")

    @Test("with the flag off and no override, a pass makes no call")
    func flagOffNoCall() async throws {
        let api = FakeFriendsAPI()
        let (state, _) = try makeState(api: api, available: nil)
        #expect(state.friendsAvailable == false)
        await state.friendsPass(force: true, now: now)
        #expect(api.allActions.isEmpty)
        #expect(state.friends.isEmpty)
    }

    @Test("a background wake makes no call")
    func backgroundNoCall() async throws {
        let api = FakeFriendsAPI()
        let (state, _) = try makeState(api: api)
        state.renewalContext = .background
        await state.friendsPass(force: true, now: now)
        #expect(api.allActions.isEmpty)
    }

    @Test("a student who is not set up gets one status call and nothing else")
    func notSetUp() async throws {
        let api = FakeFriendsAPI(status: FriendsStatus(verified: false))
        let (state, _) = try makeState(api: api, contacts: FakeContacts(cards: numbers(5)))
        await state.friendsPass(now: now)
        #expect(api.allActions == ["status"])
        #expect(!state.friendsSetup.isActive)
        #expect(state.friendsSetup.loaded)
    }

    @Test("the full pass: batches of 1,000, names checked, confirm or ask, nothing of a contact's name in any request")
    func fullPass() async throws {
        var cards = numbers(2_500)
        cards.append(ContactCard(givenName: "Maya", familyName: "econ", phoneNumbers: ["+1 215 555 9999"]))
        let friend = FriendsFriend(id: Self.maya.id, firstName: "Maya", lastName: "Chen",
                                   shared: [FriendsSharedClass(code: "CIS 1210")])
        let tagged = ["u-maya": PhoneE164.hashOfRaw("+1 215 555 9999")!, "u-jordan": PhoneE164.hashOfRaw("(215) 555-0007")!]
        let api = FakeFriendsAPI(match: FriendsList(candidates: [Self.maya, Self.jordan], friends: [], boops: [],
                                                    candidateHashes: tagged),
                                 list: FriendsList(candidates: [], friends: [friend], boops: []))
        let (state, dir) = try makeState(api: api, contacts: FakeContacts(cards: cards))
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)

        #expect(api.matchSizes == [1000, 1000, 501])
        #expect(api.count("confirm") == 1)
        // "Jordan" is saved as "Contact 7": the student is asked, never rejected.
        #expect(api.count("reject") == 0)
        #expect(api.allBodies.contains { $0.contains("u-maya") && $0.contains("confirm") })
        #expect(state.friends.friends.map(\.id) == ["u-maya"])
        #expect(state.friends.classCount(for: "cis1210") == 1)
        #expect(FriendsCache(directory: dir).load().friends.map(\.id) == ["u-maya"])

        let wire = api.allBodies.joined(separator: "\n").lowercased()
        for name in ["contact", "econ", "maya econ"] { #expect(!wire.contains("\"\(name)\"") && !wire.contains("givenname")) }
        #expect(!wire.contains("2155550142") && !wire.contains("215555"))
        for body in api.allBodies where body.contains("\"hashes\"") {
            #expect(!body.contains("+1"))
        }
    }

    @Test("the name is checked against the one card whose number matched")
    func nameCheckTable() async throws {
        let cards = [ContactCard(givenName: "maya", familyName: "econ", phoneNumbers: ["2155550101"]),
                     ContactCard(givenName: "", familyName: "", phoneNumbers: ["2155550102"]),
                     ContactCard(givenName: "Max", familyName: "", phoneNumbers: ["2155550103"]),
                     ContactCard(givenName: "Alex", familyName: "", phoneNumbers: ["2155550104"])]
        func h(_ n: String) -> String { PhoneE164.hashOfRaw(n)! }
        let impostor = FriendsPerson(id: "u-impostor", firstName: "Maya", lastName: "Chen")
        let candidates = [Self.maya, FriendsPerson(id: "u-maxwell", firstName: "Maxwell", lastName: "Z"),
                          Self.jordan, impostor]
        let tags = ["u-maya": h("2155550101"), "u-maxwell": h("2155550103"),
                    "u-jordan": h("2155550102"),
                    // "Maya Chen" whose number is the one saved as "Alex", while another contact is a Maya.
                    "u-impostor": h("2155550104")]
        let api = FakeFriendsAPI(match: FriendsList(candidates: candidates, friends: [], boops: [], candidateHashes: tags))
        let (state, _) = try makeState(api: api, contacts: FakeContacts(cards: cards))
        await state.friendsPass(now: now)
        #expect(api.allBodies.filter { $0.contains("\"confirm\"") }.count == 2)
        // "Alex" is a name to ask about; the card with no name is still rejected.
        #expect(api.allBodies.filter { $0.contains("\"reject\"") }.count == 1)
        #expect(api.allBodies.contains { $0.contains("\"reject\"") && $0.contains("u-jordan") })
        #expect(api.allBodies.contains { $0.contains("\"confirm\"") && $0.contains("u-maya") })
    }

    @Test("the same name on the right card is confirmed")
    func hashOnTheMayaCard() async throws {
        let cards = [ContactCard(givenName: "Alex", familyName: "", phoneNumbers: ["2155550104"]),
                     ContactCard(givenName: "Maya", familyName: "", phoneNumbers: ["2155550105"])]
        let tags = ["u-maya": PhoneE164.hashOfRaw("2155550105")!]
        let api = FakeFriendsAPI(match: FriendsList(candidates: [Self.maya], friends: [], boops: [], candidateHashes: tags))
        let (state, _) = try makeState(api: api, contacts: FakeContacts(cards: cards))
        await state.friendsPass(now: now)
        #expect(api.count("confirm") == 1 && api.count("reject") == 0)
    }

    @Test("a candidate with no hash is left undecided: neither confirm nor reject")
    func noHashUndecided() async throws {
        let cards = [ContactCard(givenName: "Maya", familyName: "", phoneNumbers: ["2155550105"])]
        let api = FakeFriendsAPI(match: FriendsList(candidates: [Self.maya], friends: [], boops: []))
        let (state, _) = try makeState(api: api, contacts: FakeContacts(cards: cards))
        await state.friendsPass(now: now)
        #expect(api.count("match") == 1)
        #expect(api.count("confirm") == 0 && api.count("reject") == 0)
        #expect(state.friends.candidates.map(\.id) == ["u-maya"])
    }

    @Test("tags from every match batch are kept, not only the last batch's")
    func tagsAcrossBatches() async throws {
        // 1,001 numbers make two batches; the fake answers both with the same
        // list, so a tag seen in batch one must still decide the candidate.
        var cards = numbers(1_000)
        cards.append(ContactCard(givenName: "Maya", familyName: "", phoneNumbers: ["2155559999"]))
        let tags = ["u-maya": PhoneE164.hashOfRaw("2155559999")!]
        let api = FakeFriendsAPI(match: FriendsList(candidates: [Self.maya], friends: [], boops: [], candidateHashes: tags))
        let (state, _) = try makeState(api: api, contacts: FakeContacts(cards: cards))
        await state.friendsPass(now: now)
        #expect(api.matchSizes.count == 2)
        #expect(api.count("confirm") == 1)
    }

    @Test("saving a profile uses the Canvas name over a typed one, and falls back when Canvas gives none")
    func canvasNameWins() async throws {
        let api = FakeFriendsAPI(status: FriendsStatus(verified: true))
        let (state, _) = try makeState(api: api, canvas: FakeFriendsCanvas(name: .init(first: "Maya", last: "Chen")))
        #expect(await state.friendsSaveProfile(phone: "(215) 555-0142", firstName: "Mimi", lastName: "C") == .ok)
        let sent = try #require(api.allBodies.first)
        #expect(sent.contains("\"firstName\":\"Maya\"") && sent.contains("\"lastName\":\"Chen\""))
        #expect(!sent.contains("Mimi"))

        let fallbackAPI = FakeFriendsAPI(status: FriendsStatus(verified: true))
        let (plain, _) = try makeState(api: fallbackAPI)
        #expect(await plain.friendsSaveProfile(phone: "(215) 555-0142", firstName: "Mimi", lastName: "Cee") == .ok)
        #expect(try #require(fallbackAPI.allBodies.first).contains("\"firstName\":\"Mimi\""))

        let none = FakeFriendsAPI(status: FriendsStatus(verified: true))
        let (empty, _) = try makeState(api: none)
        #expect(await empty.friendsSaveProfile(phone: "(215) 555-0142") == .failed(.needsName))
        #expect(none.allActions.isEmpty)
    }

    @Test("past classes join Canvas's concluded courses with the degree history, once; a Canvas failure keeps the degree list")
    func canvasPastClasses() async throws {
        let sites = [CanvasConcludedCourses.Site(descriptor: "CIS 1200-001 202530 Programming", termCode: "202530"),
                     CanvasConcludedCourses.Site(descriptor: "BIOL 1101", termCode: "202410")]
        let api = FakeFriendsAPI()
        let (state, _) = try makeState(api: api, contacts: FakeContacts(authorization: .denied),
                                       canvas: FakeFriendsCanvas(sites: sites))
        state.degree = DegreeSnapshot(history: ["202530": ["CIS 1200", "CIS 1210"]])
        await state.friendsPass(now: now)
        let body = try #require(api.allBodies.last { $0.contains("past_courses") })
        #expect(body.contains("BIOL 1101") && body.contains("CIS 1210"))
        #expect(body.components(separatedBy: "CIS 1200").count == 2)  // deduped by (code, term)
        await state.friendsPass(now: now.addingTimeInterval(700))
        #expect(api.count("past_courses") == 1)

        let broken = FakeFriendsAPI()
        let (down, _) = try makeState(api: broken, contacts: FakeContacts(authorization: .denied))
        down.degree = DegreeSnapshot(history: ["202530": ["CIS 1200"]])
        await down.friendsPass(now: now)
        #expect(try #require(broken.allBodies.last { $0.contains("past_courses") }).contains("CIS 1200"))
    }

    @Test("a pass inside ten minutes does nothing; a later one lists without uploading contacts; a day later uploads again")
    func throttleAndDaily() async throws {
        let api = FakeFriendsAPI()
        let (state, _) = try makeState(api: api, contacts: FakeContacts(cards: numbers(10)))
        await state.friendsPass(now: now)
        let first = api.allActions.count
        #expect(api.count("match") == 1)
        await state.friendsPass(now: now.addingTimeInterval(300))
        #expect(api.allActions.count == first)
        await state.friendsPass(now: now.addingTimeInterval(700))
        #expect(api.count("match") == 1)
        #expect(api.count("list") == 1)
        await state.friendsPass(now: now.addingTimeInterval(90_000))
        #expect(api.count("match") == 2)
    }

    @Test("without contacts permission the pass only lists, and candidates stay undecided")
    func contactsDenied() async throws {
        let api = FakeFriendsAPI(list: FriendsList(candidates: [Self.maya], friends: [], boops: []))
        let (state, _) = try makeState(api: api, contacts: FakeContacts(authorization: .denied, cards: numbers(3)))
        await state.friendsPass(now: now)
        #expect(api.count("match") == 0)
        #expect(api.count("list") == 1)
        #expect(api.count("confirm") == 0 && api.count("reject") == 0)
        #expect(state.friends.candidates.map(\.id) == ["u-maya"])
    }

    @Test("a failing match is silent and does not stamp the daily upload")
    func failureSilent() async throws {
        let api = FakeFriendsAPI(failing: ["match"])
        let (state, _) = try makeState(api: api, contacts: FakeContacts(cards: numbers(3)))
        await state.friendsPass(now: now)
        await state.friendsPass(now: now.addingTimeInterval(700))
        #expect(api.count("match") == 2)
    }

    @Test("past classes upload when they change, once")
    func pastClasses() async throws {
        let api = FakeFriendsAPI()
        let (state, _) = try makeState(api: api, contacts: FakeContacts(authorization: .denied))
        state.degree = DegreeSnapshot(history: ["202530": ["CIS 1200", "ECON 1"], "202610": ["MATH 1400"]])
        await state.friendsPass(now: now)
        #expect(api.count("past_courses") == 1)
        await state.friendsPass(now: now.addingTimeInterval(700))
        #expect(api.count("past_courses") == 1)
        state.degree = DegreeSnapshot(history: ["202530": ["CIS 1200", "CIS 1210"]])
        await state.friendsPass(now: now.addingTimeInterval(1_400))
        #expect(api.count("past_courses") == 2)
        let body = try #require(api.allBodies.last { $0.contains("past_courses") })
        #expect(body.contains("CIS 1210") && !body.contains("ECON 1\""))
    }

    @Test("fixture data publishes the sample friends and makes no request")
    func fixture() async throws {
        let api = FakeFriendsAPI()
        let (state, _) = try makeState(api: api, fixture: true)
        await state.friendsPass(now: now)
        #expect(api.allActions.isEmpty)
        #expect(state.friends.classCount(for: "CIS 1210") == 2)
        #expect(state.friendsSetup.isActive)
        #expect(await state.friendsWhoTook(codes: ["cis 1200"]).count == 1)
        #expect(await state.friendDetail(id: "demo-maya") != nil)
        _ = await state.boop("demo-jordan")
        #expect(state.friends.friend(id: "demo-jordan")?.boop == .waiting)
        #expect(api.allActions.isEmpty)
    }

    @Test("leaving clears the cache, the state and calls leave; a failed leave changes nothing")
    func leaving() async throws {
        let friend = FriendsFriend(id: "u-maya", firstName: "Maya", shared: [FriendsSharedClass(code: "CIS 1210")])
        let api = FakeFriendsAPI(list: FriendsList(candidates: [], friends: [friend], boops: []))
        let (state, dir) = try makeState(api: api, contacts: FakeContacts(authorization: .denied))
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        #expect(!FriendsCache(directory: dir).load().isEmpty)
        #expect(await state.leaveFriends() == .ok)
        #expect(api.count("leave") == 1)
        #expect(FriendsCache(directory: dir).load().isEmpty)
        #expect(state.friends.isEmpty)
        #expect(state.friendsSetup == .empty)

        let failing = FakeFriendsAPI(list: FriendsList(candidates: [], friends: [friend], boops: []), failing: ["leave"])
        let (second, dir2) = try makeState(api: failing, contacts: FakeContacts(authorization: .denied))
        defer { try? FileManager.default.removeItem(at: dir2) }
        await second.friendsPass(now: now)
        #expect(await second.leaveFriends() == .failed(.offline))
        #expect(!second.friends.isEmpty)
        #expect(!FriendsCache(directory: dir2).load().isEmpty)
    }

    @Test("a Canvas disconnect calls leave for someone who used friends, and clears at once")
    func disconnectLeaves() async throws {
        let friend = FriendsFriend(id: "u-maya", firstName: "Maya")
        let api = FakeFriendsAPI(list: FriendsList(candidates: [], friends: [friend], boops: []))
        let (state, dir) = try makeState(api: api, contacts: FakeContacts(authorization: .denied))
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        state.leaveFriendsOnDisconnect()
        #expect(state.friends.isEmpty)
        #expect(FriendsCache(directory: dir).load().isEmpty)
        for _ in 0..<50 where api.count("leave") == 0 { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(api.count("leave") == 1)

        // Someone who never used friends makes no call.
        let quiet = FakeFriendsAPI()
        let (other, dir2) = try makeState(api: quiet)
        defer { try? FileManager.default.removeItem(at: dir2) }
        other.leaveFriendsOnDisconnect()
        try await Task.sleep(nanoseconds: 60_000_000)
        #expect(quiet.allActions.isEmpty)
    }

    @Test("saving a profile hashes the number, never sends the raw one, and refuses what is not a number or has no name")
    func saveProfile() async throws {
        let api = FakeFriendsAPI()
        let (state, _) = try makeState(api: api)
        #expect(await state.friendsSaveProfile(phone: "12", firstName: "Sam", lastName: "R") == .failed(.badNumber))
        #expect(await state.friendsSaveProfile(phone: "(215) 555-0142", firstName: "Sam", lastName: "") == .failed(.needsName))
        #expect(api.allActions.isEmpty)
        #expect(await state.friendsSaveProfile(phone: "(215) 555-0142", firstName: "Sam", lastName: "Rivera") == .ok)
        let body = try #require(api.allBodies.first)
        #expect(body.contains("81732d1535e7212b307e175b7a94b6b255dfbc90ebb96452fcd471e6718e747a"))
        #expect(!body.contains("5550142") && body.contains("\"firstName\":\"Sam\""))
        #expect(state.friendsSetup.hasPhone && state.friendsSetup.firstName == "Sam")
        // The server now holds the name, so a second save sends the number alone.
        #expect(await state.friendsSaveProfile(phone: "2155550199", firstName: "SAM", lastName: "rivera") == .ok)
        let second = try #require(api.allBodies.last)
        #expect(!second.contains("firstName") && second.contains("phoneHash"))
    }

    @Test("a wrong code is invalid, a right one verifies and is remembered as used")
    func codes() async throws {
        let bad = FakeFriendsAPI(failing: ["check"])
        let (state, _) = try makeState(api: bad)
        // The fake throws BackendError.transport; the map gives offline. A 400 is
        // pinned in the error table, so here only the flow is checked.
        #expect(await state.friendsCheckCode(email: "x@upenn.edu", code: "123456") == .failed(.offline))
        #expect(!state.friendsSetup.verified)

        let api = FakeFriendsAPI()
        let (good, _) = try makeState(api: api)
        #expect(await good.friendsSendCode(email: " X@UPENN.edu ") == .ok)
        #expect(api.allBodies.first?.contains("x@upenn.edu") == true)
        #expect(await good.friendsCheckCode(email: "x@upenn.edu", code: " 123456 ") == .ok)
        #expect(good.friendsSetup.verified)
        #expect(good.friendsDefaults.bool(forKey: AppState.friendsEverUsedKey))
    }

    @Test("boops: a send marks the friend waiting and answers the pending boop; seen drops it; block and report drop the person")
    func boops() async throws {
        let friend = FriendsFriend(id: "u-maya", firstName: "Maya", shared: [FriendsSharedClass(code: "CIS 1210")], boop: .canReply)
        let other = FriendsFriend(id: "u-sam", firstName: "Sam")
        let list = FriendsList(candidates: [], friends: [friend, other],
                               boops: [FriendsBoop(from: "u-maya", emoji: "👋"), FriendsBoop(from: "u-sam", emoji: "🔥")])
        let api = FakeFriendsAPI(list: list)
        let (state, _) = try makeState(api: api, contacts: FakeContacts(authorization: .denied))
        await state.friendsPass(now: now)
        #expect(state.friends.boops.count == 2)
        #expect(await state.boop("u-maya") == .ok)
        #expect(state.friends.friend(id: "u-maya")?.boop == .waiting)
        #expect(state.friends.boops.map(\.from) == ["u-sam"])
        #expect(api.allBodies.contains { $0.contains("\"emoji\":\"👋\"") })
        await state.markBoopsSeen(["u-sam"])
        #expect(state.friends.boops.isEmpty)
        #expect(api.count("boops_seen") == 1)
        #expect(await state.block("u-sam") == .ok)
        #expect(state.friends.friend(id: "u-sam") == nil)
        #expect(await state.report("u-maya", reason: .impersonation, note: "  ") == .ok)
        #expect(state.friends.friends.isEmpty)
        let reportBody = try #require(api.allBodies.last { $0.contains("\"report\"") })
        #expect(!reportBody.contains("note"))
    }

    @Test("a failed boop leaves the snapshot alone")
    func boopFails() async throws {
        let friend = FriendsFriend(id: "u-maya", firstName: "Maya", boop: .canSend)
        let api = FakeFriendsAPI(list: FriendsList(candidates: [], friends: [friend], boops: []), failing: ["boop"])
        let (state, _) = try makeState(api: api, contacts: FakeContacts(authorization: .denied))
        await state.friendsPass(now: now)
        #expect(await state.boop("u-maya") == .failed(.offline))
        #expect(state.friends.friend(id: "u-maya")?.boop == .canSend)
    }

    @Test("visibility and hidden classes go through settings, normalised")
    func settings() async throws {
        let api = FakeFriendsAPI(status: FriendsStatus(verified: true, firstName: "S", lastName: "R", hasPhone: true, visible: false))
        let (state, _) = try makeState(api: api, contacts: FakeContacts(authorization: .denied))
        state.friendsSetup.loaded = true
        #expect(await state.friendsSetHidden(code: "cis2400", hidden: true) == .ok)
        #expect(state.friendsSetup.hiddenCourses == ["CIS 2400"])
        #expect(await state.friendsSetHidden(code: "CIS-2400", hidden: false) == .ok)
        #expect(state.friendsSetup.hiddenCourses.isEmpty)
        #expect(await state.friendsSetHidden(code: "ECON 1", hidden: true) == .failed(.badRequest))
        #expect(await state.friendsSetVisible(true) == .ok)
        #expect(state.friendsSetup.visible)
        #expect(api.allBodies.contains { $0.contains("\"visible\":true") })
    }

    @Test("the chat's question is answered from took and the snapshot, with no advisor call")
    func chatAnswer() async throws {
        let took = [FriendsTookCourse(code: "CIS 2400", took: [FriendsTook(id: "a", firstName: "Alex", lastName: "Kim", term: "fall 2025")],
                                      taking: [FriendsPerson(id: "p", firstName: "Priya", lastName: "Shah")])]
        let api = FakeFriendsAPI(took: took)
        let (state, _) = try makeState(api: api)
        state.friendsSetup = FriendsSetup(loaded: true, verified: true, firstName: "S", lastName: "R", hasPhone: true, visible: true)
        let answer = try #require(await state.friendsAnswer(to: "who took cis 2400?"))
        #expect(answer.text == "alex took it in fall 2025. priya is in it now.")
        #expect(api.allBodies.first?.contains("CIS 2400") == true)
        #expect(await state.friendsAnswer(to: "plan my classes") == nil)
        let (off, _) = try makeState(api: api, available: nil)
        #expect(await off.friendsAnswer(to: "who took cis 2400?") == nil)
    }
}
