import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// Growth pieces of friends: invites and links, the not-on-smooth list, locked
// counts, "maya joined" and the on-by-default switch at the end of setup.

private func ui(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func repoFile(_ path: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent(path), encoding: .utf8)
}

@Suite("Friends invite: words and links")
struct FriendsInviteTextTests {
    @Test("the invite lines are the owner's picks, and a counted line needs friends in the class")
    func message() {
        let link = URL(string: "https://apps.apple.com/app/id6783911002")!
        let alone = FriendsInvite.messageOptions(code: "CIS 1210", friends: 0)
        #expect(alone == [
            "smooth tells me who's in CIS 1210 and what's due. get it so i can see you in there",
            "need someone to suffer through CIS 1210 with. get smooth",
            "tap me on smooth \u{1F44B} we're both in CIS 1210"
        ])
        let withFriends = FriendsInvite.messageOptions(code: "CIS 1210", friends: 2)
        #expect(withFriends.count == 5)
        #expect(withFriends[0] == "3 people from CIS 1210 are already on smooth. you're not one of them")
        #expect(withFriends[1] == "found out who's in CIS 1210 with us. get on smooth")
        // Any pick lands on a line, and the link always follows it.
        for pick in [0, 1, 4, 5, 999, -3] {
            let text = FriendsInvite.message(code: "CIS 1210", friends: 2, pick: pick, link: link)
            #expect(text.hasSuffix(" https://apps.apple.com/app/id6783911002"))
            #expect(withFriends.contains(String(text.dropLast(" https://apps.apple.com/app/id6783911002".count))))
        }
        #expect(!FriendsInvite.message(code: "CIS 1210", friends: 0, pick: 0, link: link).contains("already"))
    }

    @Test("the link is percent-encoded and carries a code and a first name only")
    func link() {
        let url = FriendsInvite.link(code: "CIS 1210", firstName: "Maya Chen")
        #expect(url.absoluteString == "https://olisanw247.github.io/penn-dashboard/site/join.html?c=CIS%201210&n=Maya")
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        #expect(parts?.queryItems?.map(\.name) == ["c", "n"])
        #expect(!url.absoluteString.contains("Chen"))
    }

    @Test("hostile parts are stripped to letters, digits, spaces and hyphens, and capped")
    func sanitised() {
        let url = FriendsInvite.link(code: "CIS<script>1210&x=1", firstName: String(repeating: "a", count: 90))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let c = items.first { $0.name == "c" }?.value ?? ""
        let n = items.first { $0.name == "n" }?.value ?? ""
        #expect(c == "CISscript1210x1")
        #expect(n.count == 40)
        #expect(!url.absoluteString.contains("<") && !url.absoluteString.contains("&x="))
        #expect(FriendsInvite.link(code: nil, firstName: nil).absoluteString == FriendsInvite.landingPageBase)
        #expect(FriendsInvite.clean("O'Brien +1 215-555").allSatisfy { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" })
    }

    @Test("until the page is confirmed hosted, the App Store link is what is sent")
    func fallback() {
        #expect(FriendsInvite.useLandingPage == false)
        #expect(FriendsInvite.shareURL(code: "CIS 1210", firstName: "Maya").absoluteString
                == "https://apps.apple.com/app/id6783911002")
        #expect(FriendsInvite.shareURL(code: "CIS 1210", firstName: "Maya", useLandingPage: true).absoluteString
                .hasPrefix(FriendsInvite.landingPageBase))
    }

    @Test("the class chat line counts the student too, and has a line for none")
    func chat() {
        let link = URL(string: "https://x.test/a")!
        #expect(FriendsInvite.classChatMessage(code: "CIS 1210", friends: 3, pick: 0, link: link)
                == "4 of us from CIS 1210 are on smooth. see who: https://x.test/a")
        #expect(FriendsInvite.classChatMessage(code: "CIS 1210", friends: 3, pick: 1, link: link)
                == "who else is in CIS 1210? we're finding out on smooth https://x.test/a")
        #expect(FriendsInvite.classChatMessage(code: "CIS 1210", friends: 0, pick: 7, link: link)
                == "who else is in CIS 1210? we're finding out on smooth https://x.test/a")
    }

    @Test("the new strings keep the register")
    func copy() {
        for s in FriendsCopy.allSamples {
            #expect(!s.lowercased().contains("boop"), "\(s)")
            #expect(!s.contains("\u{2014}"), "\(s)")
        }
        #expect(FriendsCopy.contactsCanSee == "friends in your contacts can see your classes")
        #expect(FriendsCopy.inviteSomeone(in: "CIS 1210") == "invite someone in CIS 1210")
        #expect(FriendsCopy.inviteFriends(count: 4) == "invite friends \u{00B7} 4 not on smooth")
        #expect(FriendsCopy.lockedPeople(3) == "3 friends are in your classes")
        #expect(FriendsCopy.noFriendsHere == "no friends here yet")
        #expect(FriendsCopy.turnOnToSee == "turn on to see who")
    }
}

@Suite("Friends invite: who is not on smooth")
struct FriendsNotOnSmoothTests {
    private let maya = FriendsPerson(id: "u-maya", firstName: "Maya", lastName: "Chen")
    private func card(_ g: String, _ f: String, _ n: String...) -> ContactCard {
        ContactCard(givenName: g, familyName: f, phoneNumbers: n)
    }

    @Test("friends and candidates drop out, the rest stay, alphabetical")
    func set() {
        let cards = [card("Zed", "Q", "(215) 555-0101"), card("Maya", "econ", "(215) 555-0102"),
                     card("Alex", "", "(215) 555-0103"), card("Priya", "S", "(215) 555-0104")]
        let out = FriendsNotOnSmooth.make(cards: cards, friends: [maya],
                                          candidates: [FriendsPerson(id: "c", firstName: "Priya", lastName: "Shah")])
        #expect(out.map(\.name) == ["Alex", "Zed Q"])
    }

    @Test("no name, no usable number and repeated numbers are left out")
    func skips() {
        let cards = [card("", "", "(215) 555-0101"), card("Bo", "X", "12"), card("Cy", "", "(215) 555-0105"),
                     card("Cy dup", "", "215-555-0105"), card("Di", "", "x", "(215) 555-0106")]
        let out = FriendsNotOnSmooth.make(cards: cards, friends: [], candidates: [])
        #expect(out.map(\.name) == ["Cy", "Di"])
        #expect(out.last?.number == "(215) 555-0106")
    }

    @Test("the list stops at 300")
    func cap() {
        let cards = (0..<400).map { card("P\(String(format: "%03d", $0))", "", String(format: "(215) 555-%04d", $0)) }
        let out = FriendsNotOnSmooth.make(cards: cards, friends: [], candidates: [])
        #expect(out.count == 300)
        #expect(out.first?.name == "P000")
    }
}

@Suite("Friends: locked counts")
struct FriendsLockedTests {
    private func decode(_ json: String) throws -> FriendsList {
        try JSONDecoder().decode(FriendsList.self, from: Data(json.utf8))
    }

    @Test("locked decodes leniently, and absent is empty")
    func decodes() throws {
        let list = try decode(#"{"candidates":[],"friends":[],"boops":[],"locked":{"CIS 1210":2,"MATH 1400":"x","ECON 0100":0}}"#)
        #expect(list.locked == ["CIS 1210": 2])
        #expect(try decode(#"{"candidates":[],"friends":[],"boops":[]}"#).locked.isEmpty)
        #expect(try decode(#"{"locked":[1,2]}"#).locked.isEmpty)
    }

    @Test("the snapshot answers a count for a normalised code and keeps an old cache loadable")
    func snapshot() throws {
        let snap = FriendsSnapshot(locked: ["CIS 1210": 2, "MGMT 1010": 3])
        #expect(snap.lockedCount(for: "cis1210") == 2)
        #expect(snap.lockedCount(for: "ECON 0100") == 0)
        #expect(snap.lockedPeople == 3)
        #expect(!snap.isEmpty)
        let old = Data(#"{"candidates":[],"friends":[],"boops":[]}"#.utf8)
        #expect(try JSONDecoder().decode(FriendsSnapshot.self, from: old).locked.isEmpty)
        let again = try JSONDecoder().decode(FriendsSnapshot.self, from: JSONEncoder().encode(snap))
        #expect(again == snap)
    }

    @Test("a card's hint falls back to the locked count")
    func hint() {
        let index = FriendsCardIndex.make(from: SampleData.friendsLockedSnapshot())
        #expect(index.count(for: "CIS 1210") == 0)
        #expect(index.hintCount(for: "cis1210") == 2)
        let live = FriendsCardIndex.make(from: SampleData.friendsSnapshot())
        #expect(live.hintCount(for: "CIS 1210") == live.count(for: "CIS 1210"))
    }

    @Test("switched off means set up with the switch off")
    func switchedOff() {
        #expect(SampleData.friendsSetup(visible: false).isSwitchedOff)
        #expect(!SampleData.friendsSetup(visible: true).isSwitchedOff)
        #expect(!FriendsSetup.empty.isSwitchedOff)
    }
}

@Suite("Friends: the switch at the end of setup")
struct FriendsSetupDefaultTests {
    @Test("on for a profile being set up, mirrors the server for an existing one")
    func defaults() {
        #expect(FriendsSetup.switchDefault(startedWithoutNumber: true, serverVisible: false))
        #expect(!FriendsSetup.switchDefault(startedWithoutNumber: false, serverVisible: false))
        #expect(FriendsSetup.switchDefault(startedWithoutNumber: false, serverVisible: true))
    }

    @Test("done sends the switch only when it differs and the profile can take it")
    func done() {
        #expect(FriendsSetup.doneAction(want: true, serverVisible: false, verified: true, hasPhone: true) == true)
        #expect(FriendsSetup.doneAction(want: false, serverVisible: true, verified: true, hasPhone: true) == false)
        #expect(FriendsSetup.doneAction(want: true, serverVisible: true, verified: true, hasPhone: true) == nil)
        #expect(FriendsSetup.doneAction(want: true, serverVisible: false, verified: true, hasPhone: false) == nil)
        #expect(FriendsSetup.doneAction(want: true, serverVisible: false, verified: false, hasPhone: true) == nil)
    }

    @Test("the sheet commits nothing before done")
    func wiring() throws {
        let sheet = try ui("ClassSheet.swift")
        #expect(sheet.contains("set: { wantsVisible = $0 }"))
        #expect(sheet.contains("FriendsSetup.doneAction("))
        #expect(sheet.contains("FriendsCopy.contactsCanSee"))
        #expect(!sheet.contains("set: { on in Task { await run { await state.friendsSetVisible(on) } } }"))
    }
}

@Suite("Friends: who joined")
struct FriendsJoinedRuleTests {
    private func friend(_ id: String, _ name: String, classes: [String] = ["CIS 1210"]) -> FriendsFriend {
        FriendsFriend(id: id, firstName: name, lastName: "X", shared: classes.map { FriendsSharedClass(code: $0) })
    }
    private let t = Date(timeIntervalSince1970: 1_000)

    @Test("the first-ever fill announces nobody")
    func firstFill() {
        let now = FriendsSnapshot(friends: [friend("a", "Maya")], updatedAt: t)
        #expect(FriendsJoined.newFriends(previous: .empty, current: now, announced: []).isEmpty)
    }

    @Test("a friend the last snapshot lacked is new, once")
    func newOnes() {
        let before = FriendsSnapshot(friends: [friend("a", "Maya")], updatedAt: t)
        let after = FriendsSnapshot(friends: [friend("a", "Maya"), friend("b", "Jordan", classes: ["CIS 1210", "MGMT 1010"])],
                                    updatedAt: t)
        let joined = FriendsJoined.newFriends(previous: before, current: after, announced: [])
        #expect(joined.map(\.id) == ["b"])
        #expect(FriendsJoined.newFriends(previous: before, current: after, announced: ["b"]).isEmpty)
        #expect(FriendsJoined.notice(for: joined, in: after)?.text == "jordan joined \u{00B7} in 2 of your classes")
        #expect(FriendsJoined.notice(for: joined, in: after)?.id == "b")
        #expect(FriendsJoined.notice(for: [], in: after) == nil)
    }

    @Test("an empty cached snapshot with a date is not a first fill")
    func emptyButDated() {
        let before = FriendsSnapshot(updatedAt: t)
        let after = FriendsSnapshot(friends: [friend("a", "Maya", classes: [])], updatedAt: t)
        let joined = FriendsJoined.newFriends(previous: before, current: after, announced: [])
        #expect(FriendsJoined.notice(for: joined, in: after)?.text == "maya joined")
    }

    @Test("the announced list is bounded at 500 and drops the oldest")
    func bounded() {
        let existing = (0..<499).map { "id\($0)" }
        let out = FriendsJoined.remembered(existing, adding: ["new1", "new2", "new3"])
        #expect(out.count == 500)
        #expect(out.last == "new3")
        #expect(!out.contains("id0") && out.contains("id2"))
    }

    @Test("a notification only when the app is not in front, under a prefix the scheduler spares")
    func notify() throws {
        #expect(FriendsJoined.shouldNotify(appActive: false))
        #expect(!FriendsJoined.shouldNotify(appActive: true))
        #expect(FriendsJoined.isJoinedIdentifier("friends:joined:abc"))
        #expect(!FriendsJoined.isJoinedIdentifier("due:abc"))
        #expect(try ui("BerserkAlarmDelivery.swift").contains("FriendsJoined.isJoinedIdentifier"))
        let scheduler = try ui("NotificationScheduler.swift")
        #expect(scheduler.contains("postFriendsJoinedNotification"))
        let body = scheduler.components(separatedBy: "func postFriendsJoinedNotification").last ?? ""
        #expect(!body.prefix(900).contains("requestAuthorization"))
    }
}

@MainActor
@Suite("Friends: the pass and the new pieces", .serialized)
struct FriendsGrowthPassTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func makeState(api: FakeFriendsAPI) throws -> AppState {
        let suite = "FriendsGrowthTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(false)
        state.friendsAvailableOverrideForTesting = true
        state.friendsAPIOverride = api
        state.friendsContacts = FakeContacts(authorization: .denied)
        state.friendsCanvasOverride = FakeFriendsCanvas()
        state.friendsDefaults = defaults
        state.friendsCache = FriendsCache(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("friends-growth-\(UUID().uuidString)"))
        return state
    }

    private func friend(_ id: String, _ name: String) -> FriendsFriend {
        FriendsFriend(id: id, firstName: name, lastName: "Z", shared: [FriendsSharedClass(code: "CIS 1210")])
    }

    @Test("a friend who appears after the first fill is announced once")
    func joinedThroughThePass() async throws {
        let state = try makeState(api: FakeFriendsAPI(list: FriendsList(candidates: [], friends: [friend("a", "Maya")], boops: [])))
        await state.friendsPass(force: true, now: now)
        #expect(state.friends.friends.count == 1)
        #expect(state.friendsJoinedNotice == nil)

        state.friendsAPIOverride = FakeFriendsAPI(list: FriendsList(
            candidates: [], friends: [friend("a", "Maya"), friend("b", "Jordan")], boops: []))
        await state.friendsPass(force: true, now: now.addingTimeInterval(700))
        #expect(state.friendsJoinedNotice?.text == "jordan joined \u{00B7} in 1 of your classes")
        #expect(state.friendsJoinedNotice?.id == "b")
        #expect(state.friendsJoinedToNotify.count == 1)

        state.dismissFriendsJoinedNotice()
        await state.friendsPass(force: true, now: now.addingTimeInterval(1_400))
        #expect(state.friendsJoinedNotice == nil)
        #expect(state.friendsDefaults.stringArray(forKey: FriendsJoined.announcedKey) == ["b"])

        state.clearFriendsLocally()
        #expect(state.friendsDefaults.stringArray(forKey: FriendsJoined.announcedKey) == nil)
    }

    @Test("with the switch off after setup, the pass keeps the server's counts and announces nothing")
    func lockedThroughThePass() async throws {
        let off = FriendsStatus(verified: true, email: "m•••@upenn.edu", firstName: "Sam", lastName: "Rivera",
                                hasPhone: true, visible: false)
        let api = FakeFriendsAPI(status: off, list: FriendsList(candidates: [], friends: [], boops: [],
                                                                locked: ["CIS 1210": 2]))
        let state = try makeState(api: api)
        await state.friendsPass(force: true, now: now)
        #expect(state.friends.lockedCount(for: "CIS 1210") == 2)
        #expect(state.friends.updatedAt == nil)
        #expect(api.count("match") == 0)
        #expect(state.friendsJoinedNotice == nil)
    }

    @Test("the invite list is built from the address book and the snapshot, in memory")
    func invitable() async throws {
        let state = try makeState(api: FakeFriendsAPI())
        state.friends = FriendsSnapshot(friends: [friend("a", "Maya")], updatedAt: now)
        state.friendsContacts = FakeContacts(cards: [
            ContactCard(givenName: "Maya", familyName: "", phoneNumbers: ["(215) 555-0100"]),
            ContactCard(givenName: "Kai", familyName: "Ng", phoneNumbers: ["(215) 555-0111"]),
        ])
        await state.friendsLoadInvitable()
        #expect(state.friendsInvitable.map(\.name) == ["Kai Ng"])
        state.friendsMarkInvited(state.friendsInvitable[0].id)
        #expect(state.friendsInvited.count == 1)
        state.clearFriendsLocally()
        #expect(state.friendsInvitable.isEmpty && state.friendsInvited.isEmpty)
    }

    @Test("the demo shows three invented contacts and the locked demo starts switched off")
    func demo() {
        #expect(SampleData.friendsInvitable().count == 3)
        #expect(SampleData.friendsLockedSnapshot().lockedCount(for: "CIS 1210") == 2)
    }
}

@Suite("Friends: the new screens are wired and gated")
struct FriendsGrowthWiringTests {
    @Test("the class sheet invites, shares to the chat and has a locked state")
    func classSheet() throws {
        let sheet = try ui("ClassSheet.swift")
        #expect(sheet.contains("ShareLink(item: inviteText)"))
        #expect(sheet.contains("FriendsCopy.shareToClassChat"))
        #expect(sheet.contains("FriendsCopy.turnOnToSee"))
        #expect(sheet.contains("lock.fill"))
        #expect(sheet.contains("FriendsInvite.classChatMessage("))
    }

    @Test("the Friends page links the invite list and hints the locked count")
    func page() throws {
        let page = try ui("FriendsPage.swift")
        #expect(page.contains("FriendsInvitePage()"))
        #expect(page.contains("FriendsCopy.lockedPeople"))
        let invite = try ui("FriendsInvitePage.swift")
        #expect(invite.contains("MFMessageComposeViewController"))
        #expect(invite.contains("#if os(iOS) && canImport(MessageUI)"))
        #expect(invite.contains(".searchable("))
        #expect(!invite.contains("UserDefaults"))
    }

    @Test("the dashboard line and the notification are gated on availability")
    func dashboard() throws {
        let content = try ui("ContentView.swift")
        #expect(content.contains("if state.friendsAvailable, let joined = state.friendsJoinedNotice"))
        #expect(content.contains("postFriendsJoinedNoticesIfDue"))
        let growth = try ui("AppState+FriendsInvite.swift")
        #expect(growth.contains("guard friendsAvailable"))
        #expect(!growth.contains("requestAuthorization"))
    }

    @Test("the demo argument exists and the card uses the locked hint")
    func demoArg() throws {
        #expect(try ui("AppState+Friends.swift").contains("-LHFFriendsLockedDemo"))
        #expect(try ui("AssignmentCardView.swift").contains("friendsUI.index.hintCount("))
    }

    @Test("the landing page writes with textContent only, caps its input and asks nothing of anyone")
    func landing() throws {
        let page = try repoFile("docs/site/join.html")
        #expect(page.contains("textContent"))
        #expect(!page.contains("innerHTML") && !page.contains("document.write"))
        #expect(page.contains("slice(0, 40)"))
        #expect(page.contains(#"content="noindex""#))
        #expect(page.contains(#"name="referrer" content="no-referrer""#))
        #expect(page.contains("URLSearchParams"))
        #expect(page.contains("https://apps.apple.com/app/id6783911002"))
        #expect(!page.contains("<script src") && !page.contains("<link rel=\"stylesheet\""))
        #expect(!page.contains("googletagmanager") && !page.contains("analytics"))
    }
}
