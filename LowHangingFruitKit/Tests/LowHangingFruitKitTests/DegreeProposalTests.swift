import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// The degree tab's chat and the proposal page (2026-12-11, Olisa: the schedule
// with the chat filling the page, and a proposed major on a screen of its own
// with "lock this in"). The rule is Kit and pure; the wiring is pinned in the
// source because no test can drive the chat's network round trip.

private func proposalSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func audit(whatIf: Bool, majors: [String] = ["MGMT"]) -> DegreeAudit {
    DegreeAudit(
        goals: DegreeGoals(school: "WU", majors: majors), isWhatIf: whatIf, percentComplete: nil,
        degreeLabel: nil, catalogYearLabel: nil, blocks: [], courses: [],
        fetchedAt: Date(timeIntervalSince1970: 0))
}

private func plan(_ courses: [(String, [String])]) -> DegreePlan {
    DegreePlan(terms: courses.map { term, codes in
        PlannedTerm(termCode: term, courses: codes.map { PlannedCourse(code: $0, title: nil, credits: 1) })
    })
}

@Suite("Degree proposal: the rule")
struct DegreeProposalRuleTests {
    private let declared = [DegreeLabeledAudit(degreeID: "d1", label: "computer science", audit: audit(whatIf: false))]
    private let withWhatIf = [
        DegreeLabeledAudit(degreeID: "d1", label: "computer science", audit: audit(whatIf: false)),
        DegreeLabeledAudit(degreeID: "d2",
                           label: "management (general)\(DegreeAdvisor.whatIfLabelSuffix)",
                           audit: audit(whatIf: true)),
    ]

    @Test("a plan that only gained advisor notes, a summary or an empty semester has not changed")
    func lockInIgnoresWhatIsNotACourse() {
        let course = PlannedCourse(code: "CIS 1210", title: "", credits: 1)
        let base = DegreePlan(terms: [PlannedTerm(termCode: "202710", courses: [course])])
        var noted = base
        noted.advisor = DegreeAdvisorNotes()
        noted.terms.append(PlannedTerm(termCode: "202730", courses: []))
        let proposal = DegreeProposal(program: "x", plan: base, baseline: base, audits: [])
        #expect(proposal.canLockIn(against: noted))
        var moved = base
        moved.terms = [PlannedTerm(termCode: "202730", courses: [course])]
        #expect(!proposal.canLockIn(against: moved))
        var added = base
        added.terms[0].courses.append(PlannedCourse(code: "MATH 2400", title: "", credits: 1))
        #expect(!proposal.canLockIn(against: added))
    }

    @Test("a reply planned against a what-if is a proposal; one against declared audits is an ordinary edit")
    func isProposal() {
        #expect(DegreeProposal.isProposal(auditsUsed: withWhatIf))
        #expect(!DegreeProposal.isProposal(auditsUsed: declared))
        #expect(!DegreeProposal.isProposal(auditsUsed: []))
    }

    @Test("make is nil for an ordinary edit and for a proposal that changes nothing")
    func make() {
        let base = plan([("202710", ["CIS 1200"])])
        let proposed = plan([("202710", ["CIS 1200", "MGMT 1010"])])
        #expect(DegreeProposal.make(auditsUsed: declared, baseline: base, proposed: proposed) == nil)
        #expect(DegreeProposal.make(auditsUsed: withWhatIf, baseline: base, proposed: base) == nil)
        let made = DegreeProposal.make(auditsUsed: withWhatIf, baseline: base, proposed: proposed)
        #expect(made?.program == "management (general)")
        #expect(made?.plan == proposed)
        #expect(made?.baseline == base)
    }

    @Test("new codes are what the proposal adds to the student's plan, normalised")
    func newCodes() {
        let base = plan([("202710", ["CIS 1200"])])
        let proposed = plan([("202710", ["CIS 1200"]), ("202720", ["mgmt1010"])])
        let made = DegreeProposal(program: "x", plan: proposed, baseline: base, audits: [])
        #expect(made.newCodes == [DegreePlanMath.normalizedCode("mgmt1010")])
    }

    @Test("lock this in commits only while the plan is the one the proposal was made beside")
    func lockIn() {
        let base = plan([("202710", ["CIS 1200"])])
        let proposed = plan([("202710", ["CIS 1200", "MGMT 1010"])])
        let made = DegreeProposal(program: "x", plan: proposed, baseline: base, audits: [])
        #expect(made.lockIn(current: base) == .commit(proposed))
        let edited = plan([("202710", ["CIS 1200", "STAT 4300"])])
        #expect(made.lockIn(current: edited) == .stale)
        #expect(made.canLockIn(against: base))
        #expect(!made.canLockIn(against: edited))
    }

    @Test("the finish is the engine's term, else the last planned semester")
    func finish() {
        let plain = DegreeProposal(program: "x", plan: plan([("202710", ["A 1"]), ("202810", ["B 2"]), ("202820", [])]),
                                   baseline: .empty, audits: [])
        #expect(plain.finishTerm == "202810")
        #expect(plain.finishText == DegreePlanMath.termLabel("202810").lowercased())
        #expect(DegreeProposal(program: "x", plan: .empty, baseline: .empty, audits: []).finishTerm == nil)
    }

    @Test("a restored conversation keeps a line, never the plan")
    func restored() {
        let made = DegreeProposal(program: "finance", plan: .empty, baseline: .empty, audits: [])
        #expect(made.restoredLine(status: .open) == "proposed · finance · not locked in")
        #expect(made.restoredLine(status: .lockedIn) == "proposed · finance · locked in")
        #expect(made.restoredLine(status: .stale) == "proposed · finance · plan changed · not locked in")
    }

    @Test("a semester the plan lacks can be inserted in order, once, and changes nothing else")
    func ensuringTerm() {
        let base = plan([("202710", ["CIS 1200"]), ("202810", [])])
        let out = DegreePlanMath.ensuringTerm("202720", in: base)
        #expect(out.terms.map(\.termCode) == ["202710", "202720", "202810"])
        #expect(DegreePlanMath.ensuringTerm("202720", in: out) == out)
        #expect(DegreePlanMath.ensuringTerm("nope", in: base) == base)
    }
}

@MainActor
@Suite("Degree proposal: the live plan")
struct DegreeProposalStateTests {
    private func makeState() throws -> AppState {
        let suite = "DegreeProposalStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        // Fixture mode: a commit never writes the plan file.
        state.forceFixtureDataForTesting(true)
        return state
    }

    private func message(_ proposal: DegreeProposal) -> DegreeAdvisorMessage {
        var message = DegreeAdvisorMessage(
            id: UUID(), isUser: false, text: "here", changes: [], planBefore: nil, undone: false, failed: false)
        message.proposal = proposal
        return message
    }

    @Test("lock this in commits the plan, then undo puts the baseline back")
    func lockAndUndo() throws {
        let state = try makeState()
        let base = plan([("202710", ["CIS 1200"])])
        let proposed = plan([("202710", ["CIS 1200", "MGMT 1010"])])
        state.degreePlan = base
        let line = message(DegreeProposal(program: "x", plan: proposed, baseline: base, audits: []))
        state.degreeAdvisorMessages = [line]
        #expect(state.lockInDegreeProposal(messageID: line.id) == .locked)
        #expect(state.degreePlan == proposed)
        #expect(state.degreeAdvisorMessages[0].proposalStatus == .lockedIn)
        // A second tap does nothing.
        #expect(state.lockInDegreeProposal(messageID: line.id) == .gone)
        state.undoDegreeProposal(messageID: line.id)
        #expect(state.degreePlan == base)
        #expect(state.degreeAdvisorMessages[0].proposalStatus == .undone)
    }

    @Test("a plan that changed since refuses the lock-in and writes nothing")
    func stale() throws {
        let state = try makeState()
        let base = plan([("202710", ["CIS 1200"])])
        let proposed = plan([("202710", ["CIS 1200", "MGMT 1010"])])
        let line = message(DegreeProposal(program: "x", plan: proposed, baseline: base, audits: []))
        state.degreeAdvisorMessages = [line]
        let edited = plan([("202710", ["CIS 1200", "STAT 4300"])])
        state.degreePlan = edited
        #expect(state.lockInDegreeProposal(messageID: line.id) == .stale)
        #expect(state.degreePlan == edited)
        #expect(state.degreeAdvisorMessages[0].proposalStatus == .stale)
    }

    @Test("a message with no proposal, or a new chat, has nothing to lock")
    func gone() throws {
        let state = try makeState()
        #expect(state.lockInDegreeProposal(messageID: UUID()) == .gone)
    }

    @Test("a restored message never carries a live proposal, only a line")
    func restoredHasNoPlan() throws {
        let made = DegreeProposal(program: "finance", plan: .empty, baseline: .empty, audits: [])
        var line = message(made)
        line.proposalStatus = .lockedIn
        let kept = AppState.degreeConversationLines([line])
        #expect(kept.first?.lines.contains("proposed · finance · locked in") == true)
        let restored = AppState.degreeConversationMessages(kept)
        #expect(restored.allSatisfy { $0.proposal == nil })
    }
}

@Suite("Degree tab: the chat under the schedule, in the source")
struct DegreeTabLayoutSourceTests {
    @Test("the chat is embedded in the hub: one scroll view, the composer pinned, the schedule as its header")
    func embedded() throws {
        let chat = try proposalSource("DegreeConversationView.swift")
        #expect(chat.contains("struct DegreeConversationView<Header: View>"))
        #expect(chat.contains("let header: Header"))
        #expect(chat.contains(".safeAreaInset(edge: .bottom)"))
        #expect(chat.contains("composer"))
        #expect(chat.contains("scrollDismissesKeyboard"))
        // One scroll view holds the header and the chat.
        let body = chat.components(separatedBy: "var body: some View").dropFirst().first?
            .components(separatedBy: "/// The empty state").first ?? ""
        #expect(body.contains("header"))
        #expect(body.contains("chat"))
        #expect(!body.contains(".toolbar"))
        #expect(!FileManager.default.fileExists(
            atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Sources/LowHangingFruitUI/DegreeAskPage.swift").path))
    }

    @Test("the empty chat: no mark, no headline, nothing above the composer")
    func emptyState() throws {
        let chat = try proposalSource("DegreeConversationView.swift")
        #expect(!chat.contains("DegreeStepsMark"))
        #expect(!chat.contains("DegreeAsk.greeting"))
        #expect(DegreeAsk.placeholder == "talk through your degree")
        // 2026-12-12: nothing sits above the composer: no notice, no starters.
        #expect(!chat.contains("starterStrip"))
        #expect(!chat.contains("privacyLine"))
        #expect(!chat.contains("hubStarters"))
        let inset = chat.components(separatedBy: ".safeAreaInset(edge: .bottom)").dropFirst().first?
            .components(separatedBy: ".task {").first ?? ""
        #expect(inset.contains("composer"))
    }

    @Test("the chat does not read Penn's program list when the tab opens, only when a question is sent")
    func programsOnSend() throws {
        let chat = try proposalSource("DegreeConversationView.swift")
        let task = chat.components(separatedBy: ".task {").dropFirst().first?
            .components(separatedBy: ".onChange(of: state.degreeAdvisorPendingPrompt)").first ?? ""
        #expect(!task.contains("loadDegreePrograms"))
        let send = chat.components(separatedBy: "private func send(").dropFirst().first ?? ""
        #expect(send.contains("loadDegreePrograms()"))
    }
}

@Suite("Degree proposal: the page, in the source")
struct DegreeProposalSourceTests {
    @Test("a what-if reply is never committed by the advisor; the commit sits behind the proposing flag")
    func noCommitForAProposal() throws {
        let advisor = try proposalSource("AppState+DegreeAdvisor.swift")
        let finish = advisor.components(separatedBy: "private func finishDegreeAdvisor(").dropFirst().first?
            .components(separatedBy: "/// Fetches the what-if audit").first ?? ""
        #expect(finish.contains("DegreeProposal.isProposal(auditsUsed: auditsUsed)"))
        #expect(finish.contains("if proposing { working = outcome.plan } else { commitDegreePlan(outcome.plan) }"))
        // The only commit in the function is that one.
        #expect(finish.components(separatedBy: "commitDegreePlan(").count - 1 == 1)
        #expect(finish.contains("DegreeProposal.make("))
        #expect(finish.contains("if !proposing, let named"))
    }

    @Test("the only caller of the plan commit for a proposal is lock this in")
    func lockInIsTheOnlyCommit() throws {
        let state = try proposalSource("AppState+DegreeProposal.swift")
        #expect(state.contains("case .commit(let plan):"))
        #expect(state.components(separatedBy: "commitDegreePlan(").count - 1 == 1)
        let page = try proposalSource("DegreeProposalPage.swift")
        #expect(page.contains("state.lockInDegreeProposal(messageID: id)"))
        #expect(!page.contains("commitDegreePlan"))
        #expect(!page.contains("degreePlan ="))
    }

    @Test("the page: program title, not-your-plan tag, the full schedule grid, one line, two buttons")
    func page() throws {
        let page = try proposalSource("DegreeProposalPage.swift")
        #expect(page.contains("proposed · not your plan"))
        #expect(page.contains("DegreeFullSchedule(summaries: summaries"))
        #expect(page.contains("this changes your plan in smooth, not your major at penn"))
        #expect(page.contains("Text(\"lock this in\")"))
        #expect(page.contains("Text(\"not now\")"))
        #expect(page.contains("your plan changed since · ask again"))
        #expect(page.contains("newCodes: held?.proposal.newCodes"))
        #expect(page.contains("accessibilityLabel(\"lock this in"))
        // Built in a task, not in body.
        #expect(page.contains(".task(id: sourceID) { rebuild() }"))
        let body = page.components(separatedBy: "var body: some View").dropFirst().first?
            .components(separatedBy: "@ViewBuilder").first ?? ""
        #expect(!body.contains("degreeProposalSummaries("))
    }

    @Test("the card under the answer opens the page; the progress view pushes it")
    func card() throws {
        let chat = try proposalSource("DegreeConversationView.swift")
        #expect(chat.contains("if let proposal = message.proposal { proposalCard(message, proposal) }"))
        // 2026-12-12: the chat's proposal is the Sandbox's own card, tapped to open.
        #expect(chat.contains("Button { openProposal(message.id) } label: {"))
        #expect(chat.contains("DegreeSandboxCard(name: proposal.program"))
        #expect(!chat.contains("see the schedule ›"))
        #expect(chat.contains("message.proposal = reply.proposal"))
        let progress = try proposalSource("DegreeProgressView.swift")
        #expect(progress.contains(".navigationDestination(item: $proposalRoute)"))
        #expect(progress.contains("DegreeProposalPage(messageID: proposal.messageID)"))
    }

    @Test("a demo seam shows the card and the page without a server")
    func demo() throws {
        let chat = try proposalSource("DegreeConversationView.swift")
        #expect(chat.contains("-LHFProposalDemo"))
        #expect(try proposalSource("AppState+DegreeProposal.swift").contains("func installDegreeProposalDemo("))
    }
}
