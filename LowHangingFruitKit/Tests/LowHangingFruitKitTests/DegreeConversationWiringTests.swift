import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

private func uiSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func repoText(_ relative: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent(relative), encoding: .utf8)
}

@Suite("Degree conversation page: the source")
struct DegreeConversationSourceTests {
    // Rewritten 2026-12-09 (Marco's redesign): the conversation is no longer
    // the first screen. Before any audit it is the start page; after, the hub,
    // and the conversation is "Ask", one of its four pages.
    @Test("the first screen is the start page or the hub; the conversation is ask's")
    func firstScreen() throws {
        let page = try uiSource("DegreeProgressView.swift")
        let start = try #require(page.range(of: "struct DegreeProgressView: View"))
        let end = try #require(page.range(of: "struct DegreeLegend"))
        let screen = String(page[start.lowerBound..<end.lowerBound])
        #expect(screen.contains("DegreeHubPage(open:"))
        #expect(screen.contains("DegreeStartPage(onAudit:"))
        #expect(!screen.contains("DegreeConversationView("))
        for gone in ["DegreeRingView(", "\"sparkles\"", "plan with ai", "would finish", "Menu {"] {
            #expect(!screen.contains(gone), "the first screen still has \(gone)")
        }
        let ask = try uiSource("DegreeHubPage.swift")
        #expect(ask.contains("DegreeConversationView(\n            audits: state.degreeOwnAudits"))
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(!conversation.contains("DegreeStairHeader"))
        // 2026-12-12: the field itself moved to the shared `DegreeComposerBar`.
        #expect(conversation.contains("DegreeComposerBar(placeholder: DegreeAsk.placeholder"))
        #expect(try uiSource("DegreeComposerBar.swift").contains("TextField(placeholder"))
        for gone in ["would finish", "DegreeBar(", "\"sparkles\"", "StairTilesView("] {
            #expect(!conversation.contains(gone))
        }
    }

    // Rewritten 2026-12-09: the "⋯" menu is gone. Its items are the hub's
    // buttons, the official audit link was cut (Marco: "I would clip that"),
    // and the Selarón credit is found from the stairs on "What's Left".
    @Test("no menu: the hub's buttons replace it, the credit lives on what's left, pull to refresh reads penn")
    func menu() throws {
        let page = try uiSource("DegreeProgressView.swift")
        #expect(!page.contains("official audit ↗"))
        #expect(!page.contains("PathPage.officialAuditURL"))
        #expect(!page.contains("\"the whole plan\""))
        let left = try uiSource("DegreeWhatsLeftPage.swift")
        #expect(left.contains("stairs after jorge selarón"))
        #expect(left.contains("SelaronCreditSheet()"))
        let hub = try uiSource("DegreeHubPage.swift")
        #expect(hub.contains("refreshDegreeAudit(force: true, userInitiated: true)"))
        #expect(hub.contains(".refreshable"))
    }

    @Test("plan classes is the road with its sheets, and no sparkle")
    func wholePlan() throws {
        let plan = try uiSource("DegreePlanClassesPage.swift")
        #expect(plan.contains("DegreeRoadView("))
        #expect(plan.contains("DegreeSemesterSheet("))
        #expect(plan.contains("DegreePlanAddSheet("))
        #expect(plan.contains("DegreeAdvisorQuestionsSheet("))
        #expect(!plan.contains("sparkles"))
        #expect(!plan.contains("✦"))
        #expect(try uiSource("DegreeWhatsLeftPage.swift").contains("DegreeAuditSection(entry:"))
    }

    // Rewritten 2026-12-09: the stair header left the conversation with the
    // stairs; the goal is set from the menu beside the stairs on "What's Left".
    @Test("the goal is a menu on what's left; choosing one in an old chat stays local")
    func headerTaps() throws {
        let left = try uiSource("DegreeWhatsLeftPage.swift")
        #expect(left.contains("DegreeConversation.goalChips("))
        #expect(left.contains("setDegreeGoalTerm("))
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(!conversation.contains("DegreeConversation.stepQuestion("))
        // Choosing a goal answers locally: the chooser never reaches the server.
        let start = try #require(conversation.range(of: "private func chooseGoal"))
        let body = String(conversation[start.lowerBound...].prefix(500))
        #expect(!body.contains("askDegreeAdvisor"))
        #expect(!body.contains("send("))
    }

    @Test("the mic is the ask screen's controller, iOS only, and nothing auto-sends")
    func dictation() throws {
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(conversation.contains("VoiceDictationController()"))
        // 2026-12-12: the merge and the mic button moved to the shared composer;
        // the chat still owns the controller.
        let bar = try uiSource("DegreeComposerBar.swift")
        #expect(bar.contains("VoiceDictationRules.merged("))
        #expect(bar.contains("dictation.availability != .hidden"))
        let start = try #require(bar.range(of: "VoiceDictationRules.merged("))
        let window = String(bar[start.lowerBound...].prefix(160))
        #expect(!window.contains("send("))
    }

    @Test("edits still land at once; each lands as a card with keep and undo")
    func keepAndUndo() throws {
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(conversation.contains("textButton(\"keep\")"))
        #expect(conversation.contains("textButton(\"undo\")"))
        #expect(conversation.contains("state.undoDegreeAdvisor(to: plan)"))
        // No confirmation step before an edit.
        #expect(!conversation.contains("confirmationDialog"))
        #expect(!conversation.contains("use this"))
    }

    @Test("the disconnect path deletes the conversation and the goal")
    func disconnectScan() throws {
        let degree = try uiSource("AppState+Degree.swift")
        let start = try #require(degree.range(of: "func clearDegreeData()"))
        let body = String(degree[start.lowerBound...].prefix(2200))
        #expect(body.contains("degreeConversationStore.clear()"))
        #expect(body.contains("degreeSandboxStore.clear()"))
        #expect(body.contains("DegreeGoalStore.clear("))
        #expect(body.contains("degreeAdvisorMessages = []"))
        #expect(try uiSource("AppState.swift").contains("        clearDegreeData()"))
    }

    @Test("the privacy text says the conversation is kept on the phone until the term ends")
    func privacy() throws {
        let sentence = "The conversation is kept on this phone until the term ends or you disconnect canvas."
        #expect(try repoText("docs/PRIVACY.md").contains(sentence))
        #expect(try repoText("docs/site/privacy.html").contains(sentence))
    }
}

@MainActor
@Suite("Degree conversation page: state")
struct DegreeConversationStateTests {
    private func makeState() throws -> AppState {
        let suite = "DegreeConversationStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(false)
        return state
    }

    private func message(_ text: String, user: Bool, local: Bool = false, failed: Bool = false) -> DegreeAdvisorMessage {
        DegreeAdvisorMessage(id: UUID(), isUser: user, text: text, changes: [], planBefore: nil,
                             undone: false, failed: failed, isLocal: local)
    }

    @Test("the phone's own lines and failed replies are never sent as turns")
    func turns() {
        let turns = AppState.degreeAdvisorTurns(from: [
            message("hi", user: true), message("goal?", user: false, local: true),
            message("oops", user: false, failed: true), message("ok", user: false),
        ])
        #expect(turns == [DegreeAdvisorTurn(role: "user", content: "hi"),
                          DegreeAdvisorTurn(role: "assistant", content: "ok")])
    }

    @Test("kept lines round-trip into messages, the phone's own stay local, failures are not kept")
    func linesAndBack() {
        let lines = AppState.degreeConversationLines([
            message("q", user: true), message("a", user: false),
            message("goal set: fall 2028.", user: false, local: true), message("x", user: false, failed: true),
        ])
        #expect(lines.map(\.role) == ["user", "assistant", "smooth"])
        let back = AppState.degreeConversationMessages(lines)
        #expect(back.map(\.isUser) == [true, false, false])
        #expect(back.map(\.isLocal) == [false, false, true])
        #expect(AppState.degreeAdvisorTurns(from: back).count == 2)
    }

    @Test("a kept conversation loads once into an empty page and offers the last question")
    func loadsOnce() throws {
        let state = try makeState()
        let store = state.degreeConversationStore
        defer { store.clear() }
        let key = state.degreeConversationTermKey()
        try store.save(termKey: key, messages: [
            DegreeConversationRecord.Line(role: "user", text: "can i finish early?"),
            DegreeConversationRecord.Line(role: "assistant", text: "maybe."),
        ])
        #expect(state.loadDegreeConversationIfEmpty() == "can i finish early?")
        #expect(state.degreeAdvisorMessages.count == 2)
        // Already there: not loaded again, no "last time".
        #expect(state.loadDegreeConversationIfEmpty() == nil)
        #expect(state.degreeAdvisorMessages.count == 2)
    }

    @Test("saving writes the file and disconnecting deletes it with the goal")
    func saveAndDisconnect() throws {
        let state = try makeState()
        let store = state.degreeConversationStore
        defer { store.clear(); DegreeGoalStore.clear(UserDefaults.lhf) }
        state.degreeAdvisorMessages = [message("q", user: true)]
        state.saveDegreeConversation()
        #expect(FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(state.setDegreeGoalTerm("202830"))
        #expect(!state.setDegreeGoalTerm("202820"))
        #expect(state.degreeGoalTerm == "202830")
        state.clearDegreeData()
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(state.degreeAdvisorMessages.isEmpty)
        #expect(state.degreeGoalTerm == nil)
        #expect(DegreeGoalStore.load(UserDefaults.lhf) == nil)
    }

    @Test("the stored goal moves the ball's stair")
    func goalMovesStair() throws {
        let state = try makeState()
        defer { DegreeGoalStore.clear(UserDefaults.lhf) }
        state.degree = DegreeSnapshot(history: ["202430": ["CIS 1200"], "202510": ["CIS 1600"]])
        let before = state.degreeStairPosition(now: Date(timeIntervalSince1970: 1_800_000_000), calendar: .current)
        #expect(before != nil)
        #expect(state.setDegreeGoalTerm("202730"))
        let after = state.degreeStairPosition(now: Date(timeIntervalSince1970: 1_800_000_000), calendar: .current)
        #expect(after?.goalTermCode == "202730")
    }
}

/// Penn Course Review's numbers: still read when degree mode opens, for the
/// semester and add sheets. The "≈ work" sums the conversation's change cards
/// carried (the merge of 2026-11-28) went with the redesign of 2026-12-09, a
/// hedged figure in a second unit.
@Suite("Degree conversation page: course review work")
struct DegreeConversationWorkLineTests {
    @Test("the card carries no work sum, and the page still reads ratings")
    func wiring() throws {
        let view = try uiSource("DegreeConversationView.swift")
        #expect(!view.contains("workLines("))
        #expect(!view.contains("courseReviewWorkLinesByTerm"))
        let page = try uiSource("DegreeProgressView.swift")
        #expect(page.contains(".task { await refreshCourseReviewsForRoad() }"))
    }
}
