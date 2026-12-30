import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// The four friends growth pieces: the registration prompt, the schedule card,
// the widget's "friends today" line and the start-of-term digest. The rules are
// pure and pinned with fixed dates; the wiring is pinned by scanning sources,
// the house way (see FriendsScreensTests).

private func uiSrc(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func widgetSrc(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("LHFWidget/\(name)"), encoding: .utf8)
}

private var utc: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@Suite("Friends growth: registration prompt")
struct FriendsRegistrationPromptTests {
    @Test("the windows and their ids, at the edges")
    func windows() {
        #expect(FriendsRegistrationPrompt.windowID(now: day(2026, 10, 19, hour: 23), calendar: utc) == nil)
        #expect(FriendsRegistrationPrompt.windowID(now: day(2026, 10, 20, hour: 0), calendar: utc) == "2026-fall-reg")
        #expect(FriendsRegistrationPrompt.windowID(now: day(2026, 11, 20, hour: 23), calendar: utc) == "2026-fall-reg")
        #expect(FriendsRegistrationPrompt.windowID(now: day(2026, 11, 21, hour: 0), calendar: utc) == nil)
        #expect(FriendsRegistrationPrompt.windowID(now: day(2027, 3, 19), calendar: utc) == nil)
        #expect(FriendsRegistrationPrompt.windowID(now: day(2027, 3, 20), calendar: utc) == "2027-spring-reg")
        #expect(FriendsRegistrationPrompt.windowID(now: day(2027, 4, 20, hour: 23), calendar: utc) == "2027-spring-reg")
        #expect(FriendsRegistrationPrompt.windowID(now: day(2027, 4, 21), calendar: utc) == nil)
        #expect(FriendsRegistrationPrompt.windowID(now: day(2026, 12, 19), calendar: utc) == nil)
    }

    @Test("the windows agree with the degree conversation's registration term")
    func agrees() {
        for date in [day(2026, 10, 19), day(2026, 10, 20), day(2026, 11, 20), day(2026, 11, 21),
                     day(2027, 3, 19), day(2027, 3, 20), day(2027, 4, 20), day(2027, 4, 21)] {
            #expect((FriendsRegistrationPrompt.windowID(now: date, calendar: utc) != nil)
                    == (DegreeConversation.registrationTerm(now: date, calendar: utc) != nil))
        }
    }

    @Test("what the line says, by setup, count and dismissal")
    func states() {
        let now = day(2026, 10, 25)
        #expect(FriendsRegistrationPrompt.state(now: now, calendar: utc, setup: true, tookCount: 3, dismissed: nil)
                == .friends(count: 3, window: "2026-fall-reg"))
        #expect(FriendsRegistrationPrompt.state(now: now, calendar: utc, setup: true, tookCount: 0, dismissed: nil) == .hidden)
        #expect(FriendsRegistrationPrompt.state(now: now, calendar: utc, setup: false, tookCount: 0, dismissed: nil)
                == .setup(window: "2026-fall-reg"))
        // A count with no setup is still the way in: nothing else can be said.
        #expect(FriendsRegistrationPrompt.state(now: now, calendar: utc, setup: false, tookCount: 4, dismissed: nil)
                == .setup(window: "2026-fall-reg"))
        #expect(FriendsRegistrationPrompt.state(now: day(2026, 12, 1), calendar: utc, setup: false, tookCount: 0, dismissed: nil) == .hidden)
    }

    @Test("a dismissal lasts one window and not the next")
    func dismissal() {
        let now = day(2026, 10, 25)
        #expect(FriendsRegistrationPrompt.state(now: now, calendar: utc, setup: false, tookCount: 0,
                                                dismissed: "2026-fall-reg") == .hidden)
        #expect(FriendsRegistrationPrompt.state(now: day(2027, 3, 25), calendar: utc, setup: false, tookCount: 0,
                                                dismissed: "2026-fall-reg") == .setup(window: "2027-spring-reg"))
    }

    @Test("the summary counts distinct friends and names the busiest class")
    func summary() {
        let a = FriendsTook(id: "a", firstName: "A"), b = FriendsTook(id: "b", firstName: "B")
        let c = FriendsTook(id: "c", firstName: "C")
        let result = FriendsRegistrationPrompt.summary(of: [
            FriendsTookCourse(code: "CIS 1200", took: [a]),
            FriendsTookCourse(code: "CIS 1210", took: [a, b, c]),
            FriendsTookCourse(code: "MGMT 1010"),
        ])
        #expect(result.count == 3)
        #expect(result.topCode == "CIS 1210")
        #expect(FriendsRegistrationPrompt.summary(of: []).count == 0)
        #expect(FriendsRegistrationPrompt.summary(of: []).topCode == nil)
    }
}

@Suite("Friends growth: schedule card")
struct FriendsScheduleCardTests {
    @Test("sorted, normalised, deduplicated and capped at eight")
    func model() {
        let card = FriendsScheduleCard.model(term: "202710", codes: ["cis1210", "CIS 1210", "MGMT 1010", "ECON 0100",
            "A", "CIS 2400", "PHYS 0151", "MATH 1400", "ACCT 1010", "LGST 1010", "STAT 4300", "BIO 101"])
        #expect(card.termLabel == "spring 2027")
        #expect(card.codes.count == 8)
        #expect(card.codes == card.codes.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(Set(card.codes).count == card.codes.count)
        #expect(!card.codes.contains("A"))
        #expect(card.codes.first == "ACCT 1010")
    }

    @Test("a class the student hides is left out, in any spelling")
    func hidden() {
        let card = FriendsScheduleCard.model(term: "202710", codes: ["CIS 1210", "MGMT 1010"], hidden: ["cis-1210"])
        #expect(card.codes == ["MGMT 1010"])
        #expect(FriendsScheduleCard.model(term: "202710", codes: ["CIS 1210"], hidden: ["CIS 1210"]).isEmpty)
    }

    @Test("the picture is 9:16 and carries no names, times, rooms or figures")
    func sizeAndPrivacy() throws {
        #expect(FriendsScheduleCard.pixelSize.width * 16 == FriendsScheduleCard.pixelSize.height * 9)
        #expect(FriendsScheduleCard.pixelSize.height == 1920)
        let view = try uiSrc("FriendsScheduleShare.swift")
        for word in ["difficulty", "room", "title", "dueAt", "instructor"] {
            #expect(!view.lowercased().contains("model.\(word)"), "the card model has no \(word)")
        }
        #expect(view.contains("renderer.scale = 3"))
        #expect(view.contains("ImageRenderer"))
        #expect(view.contains("ShareLink(item: image"))
        // The picture is rendered in a `.task`, never in `body`.
        #expect(view.contains(".task(id: Input("))
        #expect(!view.contains("body: some View {\n        Group {\n            if state.friendsAvailable, let image {\n                ShareLink(item: FriendsScheduleImage.render"))
    }
}

@Suite("Friends growth: widget line")
struct FriendsTodayTests {
    private func friend(_ id: String, _ codes: [String]) -> FriendsFriend {
        FriendsFriend(id: id, firstName: id, shared: codes.map { FriendsSharedClass(code: $0) })
    }

    @Test("distinct friends in the classes with work today")
    func count() {
        let friends = [friend("a", ["CIS 1210", "MGMT 1010"]), friend("b", ["MGMT 1010"]), friend("c", ["ECON 0100"])]
        #expect(FriendsToday.count(friends: friends, codes: ["CIS 1210", "MGMT 1010"]) == 2)
        #expect(FriendsToday.count(friends: friends, codes: ["cis1210"]) == 1)
        #expect(FriendsToday.count(friends: friends, codes: []) == 0)
        #expect(FriendsToday.count(friends: [], codes: ["CIS 1210"]) == 0)
    }

    @Test("the line is quiet at zero and nil")
    func line() {
        #expect(FriendsToday.line(nil) == nil)
        #expect(FriendsToday.line(0) == nil)
        #expect(FriendsToday.line(1) == "1 friend in today's classes")
        #expect(FriendsToday.line(3) == "3 friends in today's classes")
    }

    @Test("an older snapshot still decodes, and an older reader ignores the new key")
    func compatibility() throws {
        let old = #"{"items":[],"generatedAt":0}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: old)
        #expect(decoded.friendsToday == nil)

        let new = WidgetSnapshot(items: [], generatedAt: Date(timeIntervalSince1970: 0), friendsToday: 2)
        let data = try JSONEncoder().encode(new)
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: data).friendsToday == 2)

        // What an older widget does: decode the new file into a type that does
        // not know the key.
        struct OldSnapshot: Decodable { let items: [WidgetItem]; let generatedAt: Date }
        #expect(throws: Never.self) { try JSONDecoder().decode(OldSnapshot.self, from: data) }

        // A nil count is omitted rather than written as null.
        let nilData = try JSONEncoder().encode(WidgetSnapshot(items: [], generatedAt: Date(timeIntervalSince1970: 0)))
        #expect(!String(decoding: nilData, as: UTF8.self).contains("friendsToday"))
    }

    @Test("published where the snapshot is, and drawn by the widget without the UI module")
    func wiring() throws {
        let app = try uiSrc("AppState.swift")
        #expect(app.contains("friendsToday: widgetFriendsToday(now: now)"))
        let growth = try uiSrc("AppState+FriendsGrowth.swift")
        #expect(growth.contains("guard friendsAvailable, !friendsUsesFixtures, friendsSetup.isActive else { return nil }"))
        let views = try widgetSrc("NextDueWidgetViews.swift")
        #expect(views.contains("FriendsToday.line("))
        #expect(!views.contains("\nimport LowHangingFruitUI"))
    }
}

@Suite("Friends growth: term digest")
struct FriendsTermDigestTests {
    @Test("the first 21 days of a term, at the edges")
    func window() {
        #expect(FriendsTermDigest.termID(now: day(2026, 8, 24), calendar: utc) == nil)
        #expect(FriendsTermDigest.termID(now: day(2026, 8, 25, hour: 0), calendar: utc) == "2026-fall")
        #expect(FriendsTermDigest.termID(now: day(2026, 9, 14, hour: 23), calendar: utc) == "2026-fall")
        #expect(FriendsTermDigest.termID(now: day(2026, 9, 15, hour: 0), calendar: utc) == nil)
        #expect(FriendsTermDigest.termID(now: day(2027, 1, 11), calendar: utc) == nil)
        #expect(FriendsTermDigest.termID(now: day(2027, 1, 12, hour: 0), calendar: utc) == "2027-spring")
        #expect(FriendsTermDigest.termID(now: day(2027, 2, 1, hour: 23), calendar: utc) == "2027-spring")
        #expect(FriendsTermDigest.termID(now: day(2027, 2, 2), calendar: utc) == nil)
        #expect(FriendsTermDigest.termID(now: day(2026, 12, 19), calendar: utc) == nil)
    }

    @Test("once per term, never with a join, never with nobody")
    func shouldShow() {
        let now = day(2026, 9, 1)
        func ask(n: Int = 2, shown: String? = nil, joined: Bool = false, showing: Bool = false) -> String? {
            FriendsTermDigest.shouldShow(now: now, calendar: utc, friendsInClasses: n, shownTerm: shown,
                                         joinedThisPass: joined, joinedShowing: showing)
        }
        #expect(ask() == "2026-fall")
        #expect(ask(n: 0) == nil)
        #expect(ask(shown: "2026-fall") == nil)
        #expect(ask(shown: "2026-spring") == "2026-fall")
        #expect(ask(joined: true) == nil)
        #expect(ask(showing: true) == nil)
        #expect(FriendsTermDigest.shouldShow(now: day(2026, 12, 1), calendar: utc, friendsInClasses: 3, shownTerm: nil,
                                             joinedThisPass: false, joinedShowing: false) == nil)
    }

    @Test("only friends with a shared class count")
    func inClasses() {
        let snapshot = FriendsSnapshot(candidates: [], friends: [
            FriendsFriend(id: "a", firstName: "a", shared: [FriendsSharedClass(code: "CIS 1210")]),
            FriendsFriend(id: "b", firstName: "b"),
        ], boops: [], updatedAt: nil)
        #expect(FriendsTermDigest.friendsInClasses(snapshot) == 1)
    }

    @Test("the words")
    func words() {
        #expect(FriendsCopy.termDigest(1) == "1 friend is in your classes this term")
        #expect(FriendsCopy.termDigest(3) == "3 friends are in your classes this term")
    }
}

@Suite("Friends growth: wiring")
struct FriendsGrowthTwoWiringTests {
    @Test("the prompt sits above the term list, loads in a task and gates on availability")
    func prompt() throws {
        let hub = try uiSrc("DegreeHubPage.swift")
        #expect(hub.contains("registrationPrompt\n                selected"))
        #expect(hub.contains("friendsRegistrationLoad("))
        #expect(hub.contains("friendsUI.openClass(regTop, .tookIt)"))
        let growth = try uiSrc("AppState+FriendsGrowth.swift")
        #expect(growth.contains("guard friendsAvailable else { return (.hidden, nil) }"))
        #expect(growth.contains("-LHFFriendsRegDemo"))
        #expect(growth.contains("-LHFFriendsDigestDemo"))
        #expect(FriendsRegistrationPrompt.dismissedKey == "friendsRegistrationPromptDismissedV1")
    }

    @Test("share schedule is on the current term and on the Friends page")
    func share() throws {
        let hub = try uiSrc("DegreeHubPage.swift")
        #expect(hub.contains("sharesSchedule: true"))
        let block = try uiSrc("DegreeTermBlock.swift")
        #expect(block.contains("sharesSchedule, friendsUI.isOn"))
        let page = try uiSrc("FriendsPage.swift")
        #expect(page.contains("FriendsScheduleShareButton("))
    }

    @Test("the digest runs in the pass after the join check, shows in app only, and is cleared on leave")
    func digest() throws {
        let pass = try uiSrc("AppState+Friends.swift")
        let joinedAt = try #require(pass.range(of: "let joinedThisPass = recordFriendsJoined("))
        let digestAt = try #require(pass.range(of: "recordFriendsTermDigest(snapshot: next, now: now, joinedThisPass: joinedThisPass)"))
        #expect(joinedAt.lowerBound < digestAt.lowerBound)
        #expect(pass.contains("FriendsTermDigest.shownKey"))
        #expect(pass.contains("FriendsRegistrationPrompt.dismissedKey"))
        let growth = try uiSrc("AppState+FriendsGrowth.swift")
        let digestBody = try #require(growth.range(of: "func recordFriendsTermDigest"))
        let tail = String(growth[digestBody.lowerBound...].prefix(900))
        #expect(!tail.contains("Notification"))
        #expect(tail.contains("guard friendsAvailable"))
        let content = try uiSrc("ContentView.swift")
        #expect(content.contains("state.friendsDigestNotice"))
        #expect(content.contains("path.append(.friends)"))
    }

    @Test("every new string is lowercase and says no boop")
    func register() {
        for text in [FriendsCopy.seeWhoTookYourClasses, FriendsCopy.shareSchedule, FriendsCopy.scheduleTagline,
                     FriendsCopy.registrationFriends(1), FriendsCopy.registrationFriends(2),
                     FriendsCopy.termDigest(1), FriendsCopy.termDigest(2)] {
            #expect(text == text.lowercased())
            #expect(!text.lowercased().contains("boop"))
        }
        #expect(FriendsCopy.registrationFriends(2) == "2 friends took classes you're planning \u{00B7} see who")
        #expect(FriendsCopy.allStrings.contains(FriendsCopy.shareSchedule))
    }
}
