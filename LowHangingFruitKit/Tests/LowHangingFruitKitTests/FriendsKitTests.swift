import Foundation
import Testing
@testable import LowHangingFruitKit

/// The pure half of friends: number normal form and hash, the name check, the
/// wire, the snapshot, past classes and the chat matcher. No network, no real
/// contacts, no Keychain.
@Suite("Friends: phone numbers")
struct FriendsPhoneNumberTests {
    @Test("E.164 table", arguments: [
        ("2155550142", "+12155550142"),
        ("(215) 555-0142", "+12155550142"),
        ("215.555.0142", "+12155550142"),
        ("1-215-555-0142", "+12155550142"),
        ("+1 (215) 555 0142", "+12155550142"),
        ("12155550142", "+12155550142"),
        ("+44 7911 123456", "+447911123456"),
        ("0044 7911 123456", "+447911123456"),
        ("  +12155550142  ", "+12155550142"),
        ("447911123456", "+447911123456"),
    ])
    func accepted(raw: String, expected: String) {
        #expect(PhoneE164.normalize(raw) == expected)
    }

    @Test("what is not a number is nil", arguments: [
        "", "   ", "555-0142", "1234567", "+1234567", "1-800-FLOWERS",
        "call me", "+0 215 555 0142", "+1234567890123456", "1234567890123456", "+",
    ])
    func rejected(raw: String) {
        #expect(PhoneE164.normalize(raw) == nil)
    }

    @Test("a pinned SHA-256 vector, the one the Deno tests pin")
    func pinnedHash() {
        #expect(PhoneE164.hash("+12155550142")
                == "81732d1535e7212b307e175b7a94b6b255dfbc90ebb96452fcd471e6718e747a")
    }

    @Test("a hash is 64 lowercase hex characters")
    func shape() throws {
        let h = try #require(PhoneE164.hashOfRaw("(215) 555-0142"))
        #expect(h.count == 64)
        #expect(h.allSatisfy { "0123456789abcdef".contains($0) })
        #expect(h == PhoneE164.hash("+12155550142"))
        #expect(PhoneE164.hashOfRaw("nope") == nil)
    }

    @Test("two spellings of one number hash alike")
    func sameNumber() {
        #expect(PhoneE164.hashOfRaw("215-555-0142") == PhoneE164.hashOfRaw("+1 215 555 0142"))
    }
}

@Suite("Friends: name check")
struct FriendNameCheckTests {
    private func m(_ given: String, _ family: String, _ first: String, _ last: String = "") -> Bool {
        FriendNameCheck.matches(contactGiven: given, contactFamily: family, verifiedFirst: first, verifiedLast: last)
    }

    @Test("case, diacritics and punctuation fold away")
    func folding() {
        #expect(m("MAYA", "", "maya"))
        #expect(m("José", "", "Jose"))
        #expect(m("jose", "", "José"))
        #expect(m("D'Angelo", "", "dangelo"))
        #expect(m("Anne-Marie", "", "Anne Marie"))
    }

    @Test("a nickname prefix of three or more letters matches")
    func prefix() {
        #expect(m("Max", "", "Maxwell"))
        #expect(m("Maxwell", "", "Max"))
        #expect(!m("Al", "", "Alex"))
        #expect(!m("Max", "", "Maya"))
    }

    @Test("a contact saved by class matches: the last name is never compared")
    func savedByClass() {
        #expect(m("maya", "econ", "Maya", "Chen"))
        #expect(m("Maya (econ)", "", "Maya", "Chen"))
        #expect(m("econ", "maya", "Maya", "Chen"))
    }

    @Test("a different name does not match")
    func different() {
        #expect(!m("Jordan", "Lee", "Maya", "Chen"))
        #expect(!m("Priya", "Chen", "Maya", "Chen"))
    }

    @Test("a card with no name never matches")
    func empty() {
        #expect(!m("", "", "Maya"))
        #expect(!m("  ", "...", "Maya"))
    }

    @Test("an empty verified name never matches")
    func emptyVerified() {
        #expect(!m("Maya", "", ""))
    }
}

@Suite("Friends: course codes")
struct FriendsCourseCodeTests {
    @Test("normal form", arguments: [
        ("cis2400", "CIS 2400"), ("CIS-2400", "CIS 2400"), ("CIS 2400", "CIS 2400"),
        (" econ 1010 ", "ECON 1010"), ("PHYS 0151", "PHYS 0151"), ("cis 1200a", "CIS 1200A"),
        ("MATH_1400", "MATH 1400"),
    ])
    func accepted(raw: String, expected: String) {
        #expect(FriendsCourseCode.normalize(raw) == expected)
    }

    @Test("not a class", arguments: ["", "ECON 1", "TAP 2028 club", "C 1200", "CISSSS 1200", "CIS 12", "CIS 12000", "1200", "CIS 1200 AB"])
    func rejected(raw: String) {
        #expect(FriendsCourseCode.normalize(raw) == nil)
    }
}

@Suite("Friends: wire")
struct FriendsWireTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try BackendJSON.decoder().decode(type, from: Data(json.utf8))
    }

    @Test("the protocol's list example decodes")
    func listExample() throws {
        let list = try decode(FriendsList.self, """
        { "candidates": [ { "id": "u1", "firstName": "Priya", "lastName": "S" } ],
          "friends": [ { "id": "u2", "firstName": "Sam", "lastName": "K", "classYear": 2027,
             "shared": [ { "code": "CIS 2400", "name": "Machine Programming", "term": "fall 2026" } ],
             "boop": "can_send" } ],
          "boops": [ { "from": "u2", "emoji": "👋", "at": "2026-12-19T15:00:00.000Z" } ] }
        """)
        #expect(list.candidates.map(\.firstName) == ["Priya"])
        #expect(list.friends.first?.shared.first?.code == "CIS 2400")
        #expect(list.friends.first?.boop == .canSend)
        #expect(list.friends.first?.classYear == 2027)
        #expect(list.boops.first?.emoji == "👋")
        #expect(list.boops.first?.at != nil)
    }

    @Test("one malformed element does not cost the list")
    func lenient() throws {
        let list = try decode(FriendsList.self, """
        { "candidates": [ { "id": "a", "firstName": "A" }, 7, { "firstName": "no id" }, "x", { "id": "b", "firstName": "B" } ],
          "friends": [ { "id": "f1", "firstName": "Ok", "shared": [ { "code": "CIS 1200" }, 3, { "name": "no code" } ] }, null, [] ],
          "boops": [ { "from": "f1" }, { "from": "f1", "emoji": "🔥" } ] }
        """)
        #expect(list.candidates.map(\.id) == ["a", "b"])
        #expect(list.friends.count == 1)
        #expect(list.friends[0].shared.map(\.code) == ["CIS 1200"])
        #expect(list.boops.count == 1)
    }

    @Test("missing arrays and unknown boop words are tolerated")
    func tolerant() throws {
        let list = try decode(FriendsList.self, #"{ "friends": [ { "id": "f", "firstName": "F", "boop": "mystery" } ] }"#)
        #expect(list.candidates.isEmpty && list.boops.isEmpty)
        #expect(list.friends.first?.boop == .canSend)
        #expect(try decode(FriendsList.self, "{}") == .empty)
    }

    @Test("status and settings decode, with and without a profile")
    func statusAndSettings() throws {
        let s = try decode(FriendsStatus.self, """
        { "verified": true, "email": "m•••@upenn.edu", "firstName": "Maya", "lastName": "R", "hasPhone": true,
          "visible": false, "classYear": 2028, "nameLockedUntil": "2027-01-18T15:00:00.000Z" }
        """)
        #expect(s.verified && s.hasPhone && !s.visible)
        #expect(s.nameLockedUntil != nil)
        let none = try decode(FriendsStatus.self, #"{ "verified": false, "email": null, "firstName": null, "hasPhone": false, "visible": false }"#)
        #expect(!none.verified && none.firstName == nil)
        let st = try decode(FriendsSettings.self, #"{ "visible": true, "hiddenCourses": ["CIS 2400"] }"#)
        #expect(st.visible && st.hiddenCourses == ["CIS 2400"])
    }

    @Test("took and friend decode")
    func tookAndFriend() throws {
        let took = try decode(FriendsTookResponse.self, """
        { "courses": [ { "code": "CIS 1200",
           "took": [ { "id": "a", "firstName": "Sam", "lastName": "K", "term": "fall 2025" }, 4 ],
           "taking": [ { "id": "b", "firstName": "Priya", "lastName": "S" } ] }, "bad" ] }
        """)
        #expect(took.courses.count == 1)
        #expect(took.courses[0].took.map(\.term) == ["fall 2025"])
        #expect(took.courses[0].taking.map(\.firstName) == ["Priya"])
        let detail = try decode(FriendsDetail.self, """
        { "id": "a", "firstName": "Sam", "lastName": "K", "classYear": 2027,
          "sharedNow": [ { "code": "CIS 2400", "name": "MP", "term": "fall 2026" } ],
          "tookYours": [ { "code": "CIS 1200", "term": "fall 2025" } ], "bothTook": [], "boop": "waiting" }
        """)
        #expect(detail.boop == .waiting)
        #expect(detail.tookYours.first?.code == "CIS 1200")
    }

    @Test("requests omit what does not apply and carry only the action's fields")
    func requests() throws {
        func json(_ r: FriendsRequest) throws -> [String: Any] {
            let data = try BackendJSON.encoder().encode(r)
            return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let m = try json(.match(hashes: ["ab"]))
        #expect(Set(m.keys) == ["action", "hashes"])
        #expect(m["action"] as? String == "match")
        let p = try json(.profile(firstName: nil, lastName: nil, phoneHash: String(repeating: "a", count: 64)))
        #expect(Set(p.keys) == ["action", "phoneHash"])
        let b = try json(.boop(userId: "u", emoji: "👋"))
        #expect(Set(b.keys) == ["action", "userId", "emoji"])
        let r = try json(.report(userId: "u", reason: .notAStudent, note: nil))
        #expect(r["reason"] as? String == "not_a_student")
        #expect(Set(r.keys) == ["action", "userId", "reason"])
        let s = try json(.settings(visible: nil, hiddenCourses: []))
        #expect(Set(s.keys) == ["action", "hiddenCourses"])
        #expect(try json(.list).keys.sorted() == ["action"])
        let past = try json(.pastCourses([PastCourse(code: "CIS 1200", term: "fall 2025")]))
        #expect((past["courses"] as? [[String: String]])?.first?["term"] == "fall 2025")
    }

    @Test("the report reasons are the protocol's four")
    func reasons() {
        #expect(FriendsReportReason.allCases.map(\.rawValue) == ["impersonation", "harassment", "not_a_student", "other"])
    }
}

@Suite("Friends: snapshot and state")
struct FriendsSnapshotTests {
    static let snapshot = FriendsSnapshot(
        candidates: [FriendsPerson(id: "c", firstName: "Priya", lastName: "Shah")],
        friends: [
            FriendsFriend(id: "a", firstName: "Maya", lastName: "Chen",
                          shared: [FriendsSharedClass(code: "CIS 1210"), FriendsSharedClass(code: "MGMT 1010")]),
            FriendsFriend(id: "b", firstName: "Maya", lastName: "Ross", shared: [FriendsSharedClass(code: "cis1210")]),
            FriendsFriend(id: "d", firstName: "Sam", lastName: "Ortiz", shared: []),
        ],
        boops: [FriendsBoop(from: "a", emoji: "👋", at: Date(timeIntervalSince1970: 100)),
                FriendsBoop(from: "b", emoji: "🔥", at: Date(timeIntervalSince1970: 200))])

    @Test("class counts normalise both sides")
    func counts() {
        #expect(Self.snapshot.classCount(for: "CIS 1210") == 2)
        #expect(Self.snapshot.classCount(for: "cis-1210") == 2)
        #expect(Self.snapshot.classCount(for: "MGMT 1010") == 1)
        #expect(Self.snapshot.classCount(for: "ECON 1") == 0)
        #expect(Self.snapshot.classCount(for: "PHYS 0151") == 0)
    }

    @Test("the newest boop is the later one")
    func newest() {
        #expect(Self.snapshot.newestBoop?.from == "b")
        #expect(FriendsSnapshot.empty.newestBoop == nil)
    }

    @Test("short names add an initial only when two share a first name")
    func shortNames() {
        let s = Self.snapshot
        #expect(s.shortName(of: s.friends[0].person) == "maya c")
        #expect(s.shortName(of: s.friends[1].person) == "maya r")
        #expect(s.shortName(of: s.friends[2].person) == "sam")
    }

    @Test("names join the way a sentence does")
    func joining() {
        #expect(FriendsNames.list([]) == "")
        #expect(FriendsNames.list(["a"]) == "a")
        #expect(FriendsNames.list(["a", "b"]) == "a and b")
        #expect(FriendsNames.list(["a", "b", "c"]) == "a, b and c")
    }

    @Test("a snapshot survives a round trip through the cache file")
    func cacheRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("friends-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = FriendsCache(directory: dir)
        #expect(cache.load().isEmpty)
        cache.save(Self.snapshot)
        let back = cache.load()
        #expect(back.friends == Self.snapshot.friends)
        #expect(back.boops.count == 2)
        cache.clear()
        #expect(cache.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: try #require(cache.fileURL).path))
    }

    @Test("a cache with no directory is inert, and so is the default under tests")
    func inert() {
        let none = FriendsCache(directory: nil)
        none.save(Self.snapshot)
        #expect(none.load().isEmpty)
        #expect(FriendsCache.default().fileURL == nil)
    }

    @Test("a damaged cache file reads as empty")
    func damaged() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("friends-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appendingPathComponent("friends.json"))
        #expect(FriendsCache(directory: dir).load().isEmpty)
    }

    @Test("setup asks for the next thing in order")
    func steps() {
        var setup = FriendsSetup.empty
        #expect(setup.nextStep == .email)
        setup.verified = true
        #expect(setup.nextStep == .name)
        setup.firstName = "Maya"; setup.lastName = "Chen"
        #expect(setup.nextStep == .phone)
        setup.hasPhone = true
        #expect(setup.nextStep == .contacts)
        setup.contactsAllowed = true
        #expect(setup.nextStep == .visible)
        setup.visible = true
        #expect(setup.nextStep == .done)
        #expect(setup.isActive)
    }

    @Test("the pass runs only when it may, and a full upload at most daily")
    func rules() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func go(_ available: Bool = true, bg: Bool = false, running: Bool = false, last: Date? = nil, force: Bool = false) -> Bool {
            FriendsPassRules.shouldStart(available: available, isBackground: bg, isRunning: running, lastRun: last, now: now, force: force)
        }
        #expect(go())
        #expect(!go(false))
        #expect(!go(bg: true))
        #expect(!go(running: true))
        #expect(!go(last: now.addingTimeInterval(-599)))
        #expect(go(last: now.addingTimeInterval(-600)))
        #expect(go(last: now.addingTimeInterval(-5), force: true))
        #expect(!go(false, force: true))
        #expect(FriendsPassRules.fullMatchDue(lastFull: nil, now: now, force: false))
        // An hour between uploads, because a friend who joins later is only
        // found by a fresh upload.
        #expect(!FriendsPassRules.fullMatchDue(lastFull: now.addingTimeInterval(-3_599), now: now, force: false))
        #expect(FriendsPassRules.fullMatchDue(lastFull: now.addingTimeInterval(-3_600), now: now, force: false))
        #expect(FriendsPassRules.fullMatchDue(lastFull: now.addingTimeInterval(-5), now: now, force: true))
        // Fifteen minutes while the fast window is open, the hour again after it.
        let open = now.addingTimeInterval(60), closed = now.addingTimeInterval(-60)
        #expect(!FriendsPassRules.fullMatchDue(lastFull: now.addingTimeInterval(-899), now: now, force: false, fastUntil: open))
        #expect(FriendsPassRules.fullMatchDue(lastFull: now.addingTimeInterval(-900), now: now, force: false, fastUntil: open))
        #expect(!FriendsPassRules.fullMatchDue(lastFull: now.addingTimeInterval(-900), now: now, force: false, fastUntil: closed))
        // A nudge is news until an upload fails to answer it; it is news
        // again once a list comes back without it.
        #expect(FriendsPassRules.nudgeIsNews(nudge: true, spent: false))
        #expect(!FriendsPassRules.nudgeIsNews(nudge: true, spent: true))
        #expect(!FriendsPassRules.nudgeIsNews(nudge: false, spent: false))
        #expect(FriendsPassRules.nudgeSpent(after: true, wasSpent: false, checkingAfterUpload: true))
        #expect(!FriendsPassRules.nudgeSpent(after: true, wasSpent: false, checkingAfterUpload: false))
        #expect(FriendsPassRules.nudgeSpent(after: true, wasSpent: true, checkingAfterUpload: false))
        #expect(!FriendsPassRules.nudgeSpent(after: false, wasSpent: true, checkingAfterUpload: false))
        // A candidate not yet looked at uploads now; none does not, and one
        // waiting on the student's answer does not either.
        #expect(FriendsPassRules.candidatesNeedUpload(["a"], asked: []))
        #expect(!FriendsPassRules.candidatesNeedUpload([], asked: []))
        #expect(!FriendsPassRules.candidatesNeedUpload(["a"], asked: ["a"]))
        #expect(FriendsPassRules.candidatesNeedUpload(["a", "b"], asked: ["a"]))
        // Three batches four times an hour is the server's twelve calls.
        #expect(Int(3_600 / FriendsPassRules.fastMatchSpacing) * 3 <= 12)
    }

    @Test("batches are at most a thousand")
    func batching() {
        let hashes = (0..<2_500).map(String.init)
        let batches = FriendsPassRules.batches(of: hashes)
        #expect(batches.map(\.count) == [1000, 1000, 500])
        #expect(batches.flatMap { $0 } == hashes)
        #expect(FriendsPassRules.batches(of: []).isEmpty)
        #expect(FriendsPassRules.batches(of: Array(hashes.prefix(1000))).count == 1)
    }

    @Test("availability: the flag, Penn past onboarding and a backend, or fixtures")
    func availability() {
        func a(flag: Bool = true, demo: Bool = false, fixture: Bool = false, penn: Bool = true,
               onboarded: Bool = true, backend: Bool = true) -> Bool {
            FriendsPassRules.isAvailable(flag: flag, demoArgument: demo, isFixtureData: fixture,
                                         isPenn: penn, pastOnboarding: onboarded, hasBackend: backend)
        }
        #expect(a())
        #expect(!a(flag: false))
        #expect(!a(penn: false))
        #expect(!a(onboarded: false))
        #expect(!a(backend: false))
        #expect(a(fixture: true, penn: false, backend: false))
        #expect(!a(flag: false, fixture: true))
        #expect(a(flag: false, demo: true, fixture: true))
        #expect(!a(flag: false, demo: true, fixture: false))
    }

    @Test("a contact index dedupes numbers, drops unusable ones and checks names")
    func contactIndex() {
        let cards = [
            ContactCard(givenName: "Maya", familyName: "econ", phoneNumbers: ["(215) 555-0142", "215-555-0142", "abc"]),
            ContactCard(givenName: "Nobody", familyName: "", phoneNumbers: ["12"]),
            ContactCard(givenName: "Jordan", familyName: "", phoneNumbers: ["+1 215 555 0199"]),
        ]
        let index = FriendsContactIndex(cards: cards)
        #expect(index.hashes.count == 2)
        #expect(index.cards.count == 2)
        let maya = PhoneE164.hashOfRaw("(215) 555-0142")!
        let jordan = PhoneE164.hashOfRaw("+1 215 555 0199")!
        let nobody = PhoneE164.hashOfRaw("2155550123")!
        #expect(index.hasCard(matching: FriendsPerson(id: "x", firstName: "Maya", lastName: "Chen"), hash: maya))
        // The right name on the wrong number's card is not a match.
        #expect(!index.hasCard(matching: FriendsPerson(id: "x", firstName: "Maya", lastName: "Chen"), hash: jordan))
        #expect(!index.hasCard(matching: FriendsPerson(id: "y", firstName: "Priya", lastName: "Shah"), hash: maya))
        #expect(!index.hasCard(matching: FriendsPerson(id: "z", firstName: "Nobody", lastName: ""), hash: maya))
        // A hash the phone never uploaded has no cards.
        #expect(!index.hasCard(matching: FriendsPerson(id: "x", firstName: "Maya", lastName: "Chen"), hash: nobody))
    }

    @Test("two cards sharing a number: any one matching is enough")
    func sharedNumber() {
        let index = FriendsContactIndex(cards: [
            ContactCard(givenName: "Mom", familyName: "", phoneNumbers: ["2155550142"]),
            ContactCard(givenName: "Maya", familyName: "econ", phoneNumbers: ["2155550142"]),
        ])
        let hash = PhoneE164.hashOfRaw("2155550142")!
        #expect(index.hasCard(matching: FriendsPerson(id: "x", firstName: "Maya", lastName: "Chen"), hash: hash))
    }

    @Test("a match answer's candidate hash is decoded, a malformed one is dropped, and a list has none")
    func candidateHashDecoding() throws {
        let good = String(repeating: "ab", count: 32)
        let json = """
        {"candidates":[{"id":"a","firstName":"Maya","lastName":"Chen","hash":"\(good)"},
                       {"id":"b","firstName":"Sam","lastName":"K","hash":"NOT-A-HASH"},
                       {"id":"c","firstName":"Jo","lastName":"L"},
                       {"id":"d","firstName":"Al","lastName":"M","hash":7}],
         "friends":[],"boops":[]}
        """
        let list = try BackendJSON.decoder().decode(FriendsList.self, from: Data(json.utf8))
        #expect(list.candidates.map(\.id) == ["a", "b", "c", "d"])
        #expect(list.candidateHashes == ["a": good])
        let plain = try BackendJSON.decoder().decode(FriendsList.self, from: Data(#"{"candidates":[{"id":"a","firstName":"M"}]}"#.utf8))
        #expect(plain.candidateHashes.isEmpty)
    }
}

@Suite("Friends: past classes")
struct PastCoursesTests {
    private let now = Term(year: 2026, season: .fall)

    @Test("term labels")
    func labels() {
        #expect(PastCourses.termLabel(code: "202530") == "fall 2025")
        #expect(PastCourses.termLabel(code: "202610") == "spring 2026")
        #expect(PastCourses.termLabel(code: "202620") == "summer 2026")
        #expect(PastCourses.termLabel(code: "nope") == nil)
    }

    @Test("Canvas sites become classes before this term; program sites and odd codes are dropped")
    func fromCanvas() {
        let out = PastCourses.extract(fromCanvas: [
            ("CIS 1200-001 202530 Programming Languages", nil),
            ("TAP 2028", "202530"),
            ("ECON 1010-002 202610 Micro", nil),
            ("PHYS 0151-401 202630 Physics", nil),
            ("Student Club", "202530"),
            ("CIS 1200-002 202530 Programming Languages", nil),
            ("MATH 1400-001", "202510"),
        ], before: now)
        #expect(out == [
            PastCourse(code: "ECON 1010", term: "spring 2026", section: "002"),
            PastCourse(code: "CIS 1200", term: "fall 2025", section: "001"),
            PastCourse(code: "MATH 1400", term: "spring 2025", section: "001"),
        ])
    }

    @Test("a timeline keeps only earlier terms and valid codes")
    func fromTimeline() {
        let out = PastCourses.extract(fromTimeline: [
            "202530": ["CIS 1200", "CIS 1210", "ECON 1"],
            "202610": ["MATH 1400"],
            "202630": ["PHYS 0151"],
            "202710": ["CIS 4000"],
            "junk": ["CIS 9999"],
        ], before: now)
        #expect(out.map(\.code) == ["MATH 1400", "CIS 1200", "CIS 1210"])
        #expect(out.map(\.term) == ["spring 2026", "fall 2025", "fall 2025"])
    }

    @Test("the list is capped at 80 and the signature changes with the list")
    func capAndSignature() {
        let many = (1000..<1100).map { PastCourse(code: "CIS \($0)", term: "fall 2025") }
        #expect(PastCourses.finalize(many).count == 80)
        let a = PastCourses.signature([PastCourse(code: "CIS 1200", term: "fall 2025")])
        let b = PastCourses.signature([PastCourse(code: "CIS 1200", term: "fall 2025"), PastCourse(code: "CIS 1210", term: "fall 2025")])
        #expect(a != b)
        #expect(PastCourses.signature([]) == "")
        // Order of input does not change the signature.
        let c = PastCourses.signature([PastCourse(code: "CIS 1210", term: "fall 2025"), PastCourse(code: "CIS 1200", term: "fall 2025")])
        #expect(c == b)
    }
}

@Suite("Friends: the chat question")
struct FriendsQuestionTests {
    @Test("questions that ask who took or is in a course", arguments: [
        ("who took cis 2400?", ["CIS 2400"]),
        ("Who took CIS-2400", ["CIS 2400"]),
        ("who's in cis2400 right now", ["CIS 2400"]),
        ("whos in econ 1010", ["ECON 1010"]),
        ("anyone in math 1400?", ["MATH 1400"]),
        ("who is taking CIS 1210 and 1200?", ["CIS 1210", "CIS 1200"]),
        ("who took cis 1200 and math 1400", ["CIS 1200", "MATH 1400"]),
        ("who\u{2019}s in phys 0151", ["PHYS 0151"]),
        ("anyone taking cis 1200 & 1210", ["CIS 1200", "CIS 1210"]),
    ])
    func matches(question: String, expected: [String]) {
        #expect(FriendsQuestion.codes(in: question) == expected)
    }

    @Test("everything else is not a friends question", arguments: [
        "what should i take next semester", "who took cis", "when is the cis 2400 midterm", "plan my classes",
        "who's in charge of cis 2400 grading?", "what is cis 2400 about", "", "hello",
    ])
    func notMatches(question: String) {
        #expect(FriendsQuestion.codes(in: question) == nil)
    }

    @Test("a joiner without a number does not invent a code")
    func noInvented() {
        #expect(FriendsQuestion.codes(in: "who took the class 2400") == nil)
    }

    private func answer(_ took: [FriendsTookCourse], codes: [String] = ["CIS 2400"], snapshot: FriendsSnapshot = .empty) -> FriendsQuestion.Answer {
        FriendsQuestion.answer(codes: codes, took: took, snapshot: snapshot)
    }

    @Test("a took and a taking friend")
    func both() {
        let a = answer([FriendsTookCourse(code: "CIS 2400",
            took: [FriendsTook(id: "1", firstName: "Alex", lastName: "Kim", term: "fall 2025")],
            taking: [FriendsPerson(id: "2", firstName: "Priya", lastName: "Shah")])])
        #expect(a.text == "alex took it in fall 2025. priya is in it now.")
        #expect(a.names == ["alex", "priya"])
    }

    @Test("nobody")
    func nobody() {
        let a = answer([])
        #expect(a.text == "nobody you know yet.")
        #expect(a.names.isEmpty)
        #expect(answer([FriendsTookCourse(code: "CIS 2400")]).text == "nobody you know yet.")
    }

    @Test("several took in one term, and several in it now")
    func several() {
        let a = answer([FriendsTookCourse(code: "CIS 2400",
            took: [FriendsTook(id: "1", firstName: "Alex", term: "fall 2025"), FriendsTook(id: "2", firstName: "Sam", term: "fall 2025"),
                   FriendsTook(id: "3", firstName: "Jo", term: "spring 2026")],
            taking: [FriendsPerson(id: "4", firstName: "Priya"), FriendsPerson(id: "5", firstName: "Maya")])])
        #expect(a.text == "alex and sam took it in fall 2025. jo took it in spring 2026. priya and maya are in it now.")
    }

    @Test("the snapshot tops up who is in it now, and several codes are led by their code")
    func snapshotAndMany() {
        let snap = FriendsSnapshot(friends: [FriendsFriend(id: "9", firstName: "Maya", lastName: "Chen",
                                                           shared: [FriendsSharedClass(code: "CIS 2400")])])
        let a = answer([], codes: ["CIS 2400", "CIS 1200"], snapshot: snap)
        #expect(a.text == "cis 2400: maya is in it now. cis 1200: nobody you know yet.")
        #expect(a.names == ["maya"])
    }

    @Test("the same friend in both lists is named once")
    func dedupe() {
        let snap = FriendsSnapshot(friends: [FriendsFriend(id: "2", firstName: "Priya", shared: [FriendsSharedClass(code: "CIS 2400")])])
        let a = answer([FriendsTookCourse(code: "CIS 2400", taking: [FriendsPerson(id: "2", firstName: "Priya")])], snapshot: snap)
        #expect(a.text == "priya is in it now.")
    }
}


@Suite("Friends: the name Canvas shows")
struct CanvasSelfNameTests {
    private func name(_ json: String) -> CanvasSelfName.Name? { CanvasSelfName.parse(Data(json.utf8)) }

    @Test("the comma form wins and splits on the comma")
    func comma() {
        #expect(name(#"{"name":"Maya Chen","short_name":"Maya","sortable_name":"Chen, Maya"}"#) == .init(first: "Maya", last: "Chen"))
        #expect(name(#"{"sortable_name":"van der Berg, Maya Louise"}"#) == .init(first: "Maya Louise", last: "van der Berg"))
    }

    @Test("with no comma the display name splits at its first space")
    func noComma() {
        #expect(name(#"{"name":"Maya Chen","sortable_name":"Maya Chen"}"#) == .init(first: "Maya", last: "Chen"))
        #expect(name(#"{"name":"Maya van der Berg"}"#) == .init(first: "Maya", last: "van der Berg"))
    }

    @Test("one word, empty halves and extra spaces")
    func edges() {
        #expect(name(#"{"name":"Maya","sortable_name":"Maya"}"#) == nil)
        #expect(name(#"{"sortable_name":"Chen,"}"#) == nil)
        #expect(name(#"{"sortable_name":", Maya"}"#) == nil)
        #expect(name(#"{"sortable_name":"Chen,","name":"Maya Chen"}"#) == .init(first: "Maya", last: "Chen"))
        #expect(name(#"{"sortable_name":"  Chen  ,   Maya   "}"#) == .init(first: "Maya", last: "Chen"))
        #expect(name(#"{"name":"  Maya    Chen "}"#) == .init(first: "Maya", last: "Chen"))
    }

    @Test("missing, non-string and non-object bodies")
    func hostile() {
        #expect(name("{}") == nil)
        #expect(name(#"{"name":7,"sortable_name":["a, b"]}"#) == nil)
        #expect(name(#"{"name":null,"sortable_name":"Chen, Maya"}"#) == .init(first: "Maya", last: "Chen"))
        #expect(name("[]") == nil)
        #expect(name("not json") == nil)
    }

    @Test("fetch asks the profile endpoint and believes only a 200")
    func fetching() async {
        let base = URL(string: "https://canvas.example.edu")!
        let seen = Box()
        let ok = await CanvasSelfName.fetch(baseURL: base) { url in
            seen.set(url)
            return (Data(#"{"sortable_name":"Chen, Maya"}"#.utf8),
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        #expect(ok == .init(first: "Maya", last: "Chen"))
        #expect(seen.url?.path == "/api/v1/users/self/profile")
        let denied = await CanvasSelfName.fetch(baseURL: base) { url in
            (Data(#"{"sortable_name":"Chen, Maya"}"#.utf8), HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)!)
        }
        #expect(denied == nil)
        let threw = await CanvasSelfName.fetch(baseURL: base) { _ in throw URLError(.notConnectedToInternet) }
        #expect(threw == nil)
    }

    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var _url: URL?
        var url: URL? { lock.lock(); defer { lock.unlock() }; return _url }
        func set(_ u: URL) { lock.lock(); _url = u; lock.unlock() }
    }
}

@Suite("Friends: Canvas's concluded courses")
struct CanvasConcludedCoursesTests {
    @Test("term names become term codes")
    func terms() {
        #expect(CanvasConcludedCourses.termCode(fromName: "Fall 2025") == "202530")
        #expect(CanvasConcludedCourses.termCode(fromName: "Spring 2026") == "202610")
        #expect(CanvasConcludedCourses.termCode(fromName: "Summer 2026 Session I") == "202620")
        #expect(CanvasConcludedCourses.termCode(fromName: "Default Term") == nil)
        #expect(CanvasConcludedCourses.termCode(fromName: "Fall") == nil)
    }

    @Test("a page decodes leniently and feeds the extractor")
    func decode() throws {
        let json = """
        [{"id":1,"course_code":"CIS 1200-001 202530 Programming","name":"x","term":{"name":"Fall 2025"}},
         {"id":2,"course_code":"Club","name":"MATH 1400 Calculus","term":{"name":"Spring 2025"}},
         {"id":3,"name":"TAP 2028","term":{"name":"Default Term"}},
         {"id":4,"course_code":5,"name":5},
         "junk",
         {"id":5,"course_code":"ECON 0100-002","term":{"name":"Fall 2024"}}]
        """
        let sites = try #require(CanvasConcludedCourses.parse(Data(json.utf8)))
        #expect(sites.count == 4)
        #expect(sites[0] == .init(descriptor: "CIS 1200-001 202530 Programming", termCode: "202530"))
        #expect(sites[1].descriptor == "MATH 1400 Calculus")
        let courses = PastCourses.extract(fromCanvas: sites.map { (descriptor: $0.descriptor, termCode: $0.termCode) },
                                          before: Term(year: 2026, season: .fall))
        #expect(Set(courses.map(\.term)) == ["fall 2025", "spring 2025", "fall 2024"])
        #expect(courses.contains(PastCourse(code: "CIS 1200", term: "fall 2025", section: "001")))
        #expect(courses.contains(PastCourse(code: "MATH 1400", term: "spring 2025")))
        #expect(CanvasConcludedCourses.parse(Data("{}".utf8)) == nil)
    }

    @Test("fetch pages at most five times and asks for completed courses with the term")
    func paging() async {
        let base = URL(string: "https://canvas.example.edu")!
        let count = CanvasSelfNameTests.Box()
        let calls = Counter()
        let sites = await CanvasConcludedCourses.fetch(baseURL: base) { url in
            calls.bump()
            if calls.value == 1 { count.set(url) }
            let link = "<https://canvas.example.edu/api/v1/courses?page=\(calls.value + 1)>; rel=\"next\""
            return (Data(#"[{"course_code":"CIS 1200","term":{"name":"Fall 2025"}}]"#.utf8),
                    HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Link": link])!)
        }
        #expect(calls.value == 5)
        #expect(sites?.count == 5)
        let query = count.url?.query ?? ""
        #expect(count.url?.path == "/api/v1/courses")
        #expect(query.contains("enrollment_state=completed") && query.contains("per_page=100"))
        #expect(query.contains("include[]=term") || query.contains("include%5B%5D=term"))
        let failing = await CanvasConcludedCourses.fetch(baseURL: base) { url in
            (Data("[]".utf8), HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!)
        }
        #expect(failing == nil)
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        func bump() { lock.lock(); n += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return n }
    }
}
