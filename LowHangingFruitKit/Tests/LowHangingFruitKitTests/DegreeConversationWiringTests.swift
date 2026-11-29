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
    @Test("the first screen is the conversation: composer and stair header in, bars and sparkle out")
    func firstScreen() throws {
        let page = try uiSource("DegreeProgressView.swift")
        // The page struct only: the requirement cards below it keep their own bars.
        let start = try #require(page.range(of: "struct DegreeProgressView: View"))
        let end = try #require(page.range(of: "struct DegreeWholePlanPage"))
        let screen = String(page[start.lowerBound..<end.lowerBound])
        #expect(screen.contains("DegreeConversationView("))
        for gone in ["DegreeBar(", "DegreeRingView(", "DegreeRoadView(", "\"sparkles\"", "plan with ai",
                     "would finish", "calloutButton", "DegreeAdvisorView("] {
            #expect(!screen.contains(gone), "the first screen still has \(gone)")
        }
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(conversation.contains("DegreeStairHeader("))
        #expect(conversation.contains("ask about your degree…"))
        for gone in ["would finish", "DegreeBar(", "\"sparkles\""] {
            #expect(!conversation.contains(gone))
        }
    }

    @Test("the menu holds the whole plan, what's left, the what-if sheet, the audit link and the credit")
    func menu() throws {
        let page = try uiSource("DegreeProgressView.swift")
        for item in ["the whole plan", "what's left", "try another major", "official audit ↗",
                     "stairs after jorge selarón", "PathPage.officialAuditURL", "SelaronCreditSheet()"] {
            #expect(page.contains(item), "the menu is missing \(item)")
        }
        // Pull to refresh stays: it re-reads the audit, as before.
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(conversation.contains("refreshDegreeAudit(force: true, userInitiated: true)"))
        #expect(conversation.contains(".refreshable"))
    }

    @Test("the whole plan is today's road, unchanged, with no sparkle of its own")
    func wholePlan() throws {
        let page = try uiSource("DegreeProgressView.swift")
        let start = try #require(page.range(of: "struct DegreeWholePlanPage"))
        let end = try #require(page.range(of: "struct DegreeWhatsLeftPage"))
        let whole = String(page[start.lowerBound..<end.lowerBound])
        #expect(whole.contains("DegreeRoadView("))
        #expect(whole.contains("DegreeSemesterSheet("))
        #expect(whole.contains("DegreePlanAddSheet("))
        #expect(whole.contains("DegreeAdvisorQuestionsSheet("))
        #expect(!whole.contains("sparkles"))
        #expect(page.contains("DegreeRequirementsPage(entry:"))
    }

    @Test("the stair header's taps: a step asks, the goal asks locally, the name opens what's left")
    func headerTaps() throws {
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(conversation.contains("DegreeConversation.stepQuestion("))
        #expect(conversation.contains("DegreeConversation.goalChips("))
        #expect(conversation.contains("setDegreeGoalTerm("))
        #expect(conversation.contains("onDegree: openWhatsLeft"))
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
        #expect(conversation.contains("VoiceDictationRules.merged("))
        #expect(conversation.contains("dictation.availability != .hidden"))
        let start = try #require(conversation.range(of: "VoiceDictationRules.merged("))
        let window = String(conversation[start.lowerBound...].prefix(160))
        #expect(!window.contains("send("))
    }

    @Test("edits still land at once; each lands as a card with keep and undo")
    func keepAndUndo() throws {
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(conversation.contains("Text(\"keep\")"))
        #expect(conversation.contains("Text(\"undo\")"))
        #expect(conversation.contains("state.undoDegreeAdvisor(to: plan)"))
        // No confirmation step before an edit.
        #expect(!conversation.contains("confirmationDialog"))
        #expect(!conversation.contains("use this"))
    }

    // Rewritten 2026-11-28: Olisa asked for his model everywhere (the quiet
    // stairs and one goal line), so the card and its registration line are
    // gone; the briefing on the degree page still carries the nudge.
    @Test("the foot is the quiet form everywhere, with no card and no nudge line")
    func footNudge() throws {
        let foot = try uiSource("DegreeStairFootView.swift")
        #expect(!foot.contains("DegreeConversation.footNudge("))
        #expect(!foot.contains("private var card"))
        #expect(foot.contains("case .underList:\n            Button(action: open) { quiet }"))
        let quiet = try #require(foot.range(of: "private var quiet"))
        #expect(!String(foot[quiet.lowerBound...].prefix(700)).contains("registrationTerm"))
    }

    @Test("the disconnect path deletes the conversation and the goal")
    func disconnectScan() throws {
        let degree = try uiSource("AppState+Degree.swift")
        let start = try #require(degree.range(of: "func clearDegreeData()"))
        let body = String(degree[start.lowerBound...].prefix(2200))
        #expect(body.contains("degreeConversationStore.clear()"))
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

/// Penn Course Review's work figures on the conversation's plan cards (the
/// merge of 2026-11-28): one line per semester an edit lands in, keyed by
/// label to the road's work lines, nothing when no rating is known.
@Suite("Degree conversation page: course review work on plan cards")
struct DegreeConversationWorkLineTests {
    private func code(_ year: Int, _ season: Term.Season) -> String {
        DegreePlanMath.termCode(of: Term(year: year, season: season))
    }

    @Test("one line per touched semester, a move counts where it lands, none without ratings")
    func lines() {
        let fall = code(2027, .fall), spring = code(2028, .spring)
        let fallLabel = DegreePlanMath.termLabel(fall), springLabel = DegreePlanMath.termLabel(spring)
        let byTerm = [fall: "≈ work 12", spring: "≈ work 9.5 · 2 of 3 rated"]
        let changes = [
            DegreeAdvisorChange(op: .add, code: "CIS 3200", termLabel: fallLabel, toTermLabel: nil),
            DegreeAdvisorChange(op: .add, code: "STAT 4300", termLabel: fallLabel, toTermLabel: nil),
            DegreeAdvisorChange(op: .move, code: "MATH 2400", termLabel: fallLabel, toTermLabel: springLabel),
        ]
        #expect(DegreeConversationView.workLines(for: changes, byTerm: byTerm)
                == ["\(fallLabel) · ≈ work 12", "\(springLabel) · ≈ work 9.5 · 2 of 3 rated"])
        #expect(DegreeConversationView.workLines(for: changes, byTerm: [:]).isEmpty)
        #expect(DegreeConversationView.workLines(for: [], byTerm: byTerm).isEmpty)
    }

    @Test("the card draws them, and the page still reads ratings for the road")
    func wiring() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI")
        let view = try String(contentsOf: root.appendingPathComponent("DegreeConversationView.swift"), encoding: .utf8)
        #expect(view.contains("Self.workLines(for: message.changes, byTerm: state.courseReviewWorkLinesByTerm)"))
        let page = try String(contentsOf: root.appendingPathComponent("DegreeProgressView.swift"), encoding: .utf8)
        #expect(page.contains(".task { await refreshCourseReviewsForRoad() }"))
    }
}
