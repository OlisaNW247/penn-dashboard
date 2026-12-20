import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// The friends screens (direction C, docs/friends-ui/BUILD_SPEC_C.md). The
// house way to pin view wiring is a scan of the source: these read the files
// and check the flag gates, the chat short-circuit, that the planner never
// sees the friends snapshot, and that no view builds friend data in `body`.

private func src(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func kitSrc(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitKit/\(name)"), encoding: .utf8)
}

@Suite("Friends screens: the index and the pieces")
struct FriendsScreensPureTests {
    @Test("the card index counts and names per normalised class")
    func index() {
        let index = FriendsCardIndex.make(from: SampleData.friendsSnapshot())
        #expect(index.count(for: "CIS 1210") == 2)
        #expect(index.count(for: "cis1210") == 2)
        #expect(index.count(for: "MGMT 1010") == 2)
        #expect(index.count(for: "MEAM 1010") == 1)
        #expect(index.count(for: "ECON 0100") == 0)
        #expect(index.names(for: "CIS 1210") == ["maya", "jordan"])
        #expect(FriendsCardIndex.make(from: .empty) == .empty)
    }

    @Test("the default environment is off, so every card draws as before")
    func off() {
        #expect(FriendsUIContext.off.isOn == false)
        #expect(FriendsUIContext.off.index == .empty)
    }

    @Test("initials")
    func initials() {
        #expect(FriendsFace.initials(first: "maya", last: "Chen") == "MC")
        #expect(FriendsFace.initials(first: "Sam", last: "") == "S")
    }

    @Test("degree rows count people once, took and taking together")
    func termCounts() {
        let courses = [
            FriendsTookCourse(code: "CIS 1210",
                              took: [FriendsTook(id: "a", firstName: "A", lastName: "B", term: nil)],
                              taking: [FriendsPerson(id: "a", firstName: "A", lastName: "B"),
                                       FriendsPerson(id: "c", firstName: "C", lastName: "D")]),
            FriendsTookCourse(code: "MATH 1400", took: [], taking: []),
        ]
        #expect(DegreeTermBlock.friendCounts(from: courses) == ["CIS 1210": 2])
    }

    @Test("new copy: the strings, the counts and the accessibility lines")
    func copy() {
        #expect(FriendsCopy.boopedYou(name: "Maya", emoji: "👋") == "maya tapped you 👋")
        #expect(FriendsCopy.pennYear(2028) == "penn · 2028")
        #expect(FriendsCopy.reportName("Maya") == "report maya")
        #expect(FriendsCopy.reportAndBlock == "report and block")
        #expect(FriendsCopy.shown(9) == "9 shown")
        #expect(FriendsCopy.friendsInClass(1) == "1 friend in this class")
        #expect(FriendsCopy.friendsInClass(2) == "2 friends in this class")
        #expect(FriendsCopy.friendsTookClass(3) == "3 friends took this")
        #expect(FriendsCopy.emoji.count == 6 && FriendsCopy.emoji.first == "👋")
        #expect(FriendsCopy.switchSubtitle(name: "olisa n.", year: 2028) == "olisa n. · 2028 · class names only")
    }
}

@Suite("Friends screens: the source")
struct FriendsScreensSourceTests {
    @Test("the card's friends additions sit behind the context's switch")
    func cardGate() throws {
        let card = try src("AssignmentCardView.swift")
        #expect(card.contains("if friendsUI.isOn {\n                        friendsCodeButton(now: now)"))
        #expect(card.contains("if friendsUI.isOn, let friendsLine"))
        // The collapsed code reads its count from the precomputed index.
        #expect(card.contains("friendsUI.index.hintCount(for:"))
        #expect(!card.contains("friendsWhoTook("))
        #expect(!card.contains("FriendsCardIndex.make("))
        // A Button, so the swipe and the open tap are untouched.
        let button = try #require(card.range(of: "private func friendsCodeButton"))
        #expect(card[button.lowerBound...].prefix(1200).contains("Button {"))
    }

    @Test("the filter menu, the degree rows and the page read the context, never the store")
    func gates() throws {
        let controls = try src("DashboardControls.swift")
        #expect(controls.contains("friendsUI.isOn ? friendsUI.index.count(for: course.key) : 0"))
        let block = try src("DegreeTermBlock.swift")
        #expect(block.contains(".task(id: friendsUI.isOn ?"))
        #expect(block.contains("guard friendsUI.isOn"))
        #expect(block.contains("if friendsUI.isOn, let key = FriendsCourseCode.normalize(row.code)"))
        #expect(block.contains("person.2.fill"))
        #expect(block.contains(".tookIt"))
        // One `took` call per block, inside the task.
        #expect(block.components(separatedBy: "friendsUI.loadTook(").count == 2)
    }

    @Test("the menu row, the route and the boop bar exist only while friends is available")
    func menuRoute() throws {
        let content = try src("ContentView.swift")
        #expect(content.contains("if state.friendsAvailable { Button(FriendsCopy.menuRow) { path.append(.friends) } }"))
        #expect(content.contains("case friends"))
        #expect(content.contains("if state.friendsAvailable, let boop = state.friends.newestBoop"))
        #expect(content.contains("FriendsPage()"))
        let host = try src("FriendsUIContext.swift")
        #expect(host.contains("state.friendsAvailable\n            ? state.friendsUIContext("))
        #expect(host.contains(": FriendsUIContext.off"))
        #expect(host.contains("if state.friendsAvailable {\n                    switch item"))
        // Dismissing or answering marks the boop seen.
        #expect(content.contains("markBoopsSeen([boop.from])"))
        // No "add by link or qr" row.
        let page = try src("FriendsPage.swift")
        #expect(!page.lowercased().contains("add by link"))
        #expect(!page.lowercased().contains(" qr"))
        #expect(page.contains("confirmationDialog(FriendsCopy.leaveConfirmTitle"))
    }

    @Test("block and report each ask once")
    func confirmations() throws {
        let sheet = try src("FriendSheet.swift")
        #expect(sheet.contains("confirmationDialog(FriendsCopy.blockTitle("))
        #expect(sheet.contains("confirmationDialog(FriendsCopy.reportConfirmTitle("))
        #expect(sheet.contains("state.block(id)"))
        #expect(sheet.contains("state.report(id, reason: reason)"))
    }

    @Test("a boop: one tap sends the wave, a long press offers six, a haptic on send")
    func boops() throws {
        let ctx = try src("FriendsUIContext.swift")
        #expect(ctx.contains(".onLongPressGesture"))
        #expect(ctx.contains("FriendsCopy.emoji"))
        let ui = try src("AppState+FriendsUI.swift")
        #expect(ui.contains("lhfHapticLight()"))
        let sheet = try src("ClassSheet.swift")
        #expect(sheet.contains("send(person.id, emoji: \"👋\")"))
        let bar = try src("FriendsBoopBar.swift")
        #expect(bar.contains("DragGesture"))
        #expect(bar.contains("FriendsCopy.dismiss"))
    }

    @Test("the setup rows show only before setup is done, and data loads in a task")
    func classSheet() throws {
        let sheet = try src("ClassSheet.swift")
        #expect(sheet.contains("if state.friendsNeedsSetup {\n                    if lockedHere { lockedBody } else { setup }"))
        #expect(sheet.contains(".task(id: code)"))
        #expect(sheet.contains("state.friendsClassSheetData(code: code)"))
        #expect(sheet.contains("presentationDetents"))
        for call in ["friendsSendCode", "friendsCheckCode", "friendsSaveProfile", "friendsAllowContacts", "friendsSetVisible"] {
            #expect(sheet.contains(call), "\(call)")
        }
        // Canvas gave no name: the number step asks for it.
        #expect(sheet.contains("result.error == .needsName"))
    }

    @Test("the degree chat asks the friends answer first and makes no advisor request for it")
    func chatShortCircuit() throws {
        let chat = try src("DegreeConversationView.swift")
        let ask = try #require(chat.range(of: "if let friendsAnswer = await state.friendsAnswer(to: question)"))
        let advisor = try #require(chat.range(of: "await state.askDegreeAdvisor("))
        #expect(ask.lowerBound < advisor.lowerBound)
        let block = String(chat[ask.lowerBound..<advisor.lowerBound])
        #expect(block.contains("return"))
        #expect(block.contains("line.isLocal = true"))
        #expect(!block.contains("askDegreeAdvisor"))
        #expect(chat.contains("FriendsNameChip"))
    }

    @Test("the friends answer is local, so it is never a turn sent to the advisor")
    func localTurns() {
        var local = DegreeAdvisorMessage(id: UUID(), isUser: false, text: "alex took it", changes: [],
                                         planBefore: nil, undone: false, failed: false)
        local.isLocal = true
        local.friendNames = ["alex kim"]
        let turns = AppState.degreeAdvisorTurns(from: [local])
        #expect(turns.isEmpty)
    }

    @Test("the planner's document and request never name the friends snapshot")
    func plannerNeverSeesFriends() throws {
        for name in ["AppState+DegreeAdvisor.swift", "AppState+DegreeProposal.swift",
                     "AppState+DegreeConversation.swift", "AppState+DegreeAskScript.swift"] {
            let text = try src(name).lowercased()
            #expect(!text.contains("friends"), "\(name) mentions friends")
        }
        let kit = try kitSrc("Degree/DegreeAdvisor.swift").lowercased()
        #expect(!kit.contains("friends"))
        let questions = try kitSrc("Degree/DegreeAdvisorQuestions.swift").lowercased()
        #expect(!questions.contains("friends"))
    }

    @Test("no friends view builds friend data in body")
    func nothingInBody() throws {
        for name in ["AssignmentCardView.swift", "DashboardControls.swift", "FriendsPage.swift",
                     "FriendSheet.swift", "FriendsBoopBar.swift", "DegreeTermBlock.swift"] {
            let text = try src(name)
            #expect(!text.contains("FriendsCardIndex.make("), Comment(rawValue: name))
            #expect(!text.contains("friendsWhoTook("), Comment(rawValue: name))
            #expect(!text.contains("friendsInCourse("), Comment(rawValue: name))
            #expect(!text.contains("friendsClassSheetData("), Comment(rawValue: name))
        }
        // The pages that load do it in a task.
        let page = try src("FriendsPage.swift")
        let task = try #require(page.range(of: ".task {"))
        #expect(page[task.lowerBound...].prefix(200).contains("friendsBlocked()"))
        let sheet = try src("FriendSheet.swift")
        #expect(sheet.contains(".task(id: id) { detail = await state.friendDetail(id: id) }"))
        // The index is rebuilt when the snapshot changes, not in a body.
        let host = try src("FriendsUIContext.swift")
        #expect(host.contains(".onChange(of: state.friends)"))
    }

    @Test("every touched dashboard view keeps its friends additions inside an availability check")
    func everyAdditionIsGated() throws {
        let content = try src("ContentView.swift")
        for line in content.split(separator: "\n") where line.contains("friends") && !line.contains("//") {
            let text = String(line)
            let gated = text.contains("friendsAvailable") || text.contains("friendsTarget")
                || text.contains("friendsBoopBar") || text.contains("FriendsHost") || text.contains("FriendsPage")
                || text.contains("friendsPass") || text.contains("case friends") || text.contains(".friends")
                || text.contains("friendsAnswer") || text.contains("friendsSendBoop") || text.contains("markBoopsSeen")
                || text.contains("state.friends") || text.contains("-LHF") || text.contains("loadFriendsCache")
                || text.contains("sample") || text.contains("FriendsBoopBar") || text.contains("friendsDemo")
                || text.contains("friendsJoinedLine") || text.contains("friendsNoticeLine")
            #expect(gated, "ungated friends line: \(text)")
        }
    }
}
