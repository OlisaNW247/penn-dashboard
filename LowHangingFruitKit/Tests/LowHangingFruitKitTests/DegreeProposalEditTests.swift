import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// Editing a proposed plan (2026-12-12, Olisa: "You should be able to edit
// proposed plans both manually ... and through the chat"). The replacement rule
// is Kit and pure; the AppState half runs on the harness of DegreeSandboxTests;
// the page and the planner call are pinned in source because no test can draw
// a sheet or answer a network round trip.

private func editSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func plan(_ terms: [(String, [String])]) -> DegreePlan {
    DegreePlan(terms: terms.map { term, codes in
        PlannedTerm(termCode: term, courses: codes.map { PlannedCourse(code: $0, title: nil, credits: 1) })
    })
}

private let moment = Date(timeIntervalSince1970: 1_800_000_000)

private func entry(plan p: DegreePlan, baseline: DegreePlan, status: DegreeSandboxEntry.Status = .open) -> DegreeSandboxEntry {
    DegreeSandboxEntry(name: "philosophy", savedAt: moment, plan: p, baseline: baseline, audits: [],
                       finishTerm: "202710", status: status, sourceKey: "k")
}

@Suite("Degree proposal edit: the rule")
struct DegreeProposalEditRuleTests {
    @Test("replacing the plan keeps the baseline, name, source key and audits, and updates the finish")
    func replaces() {
        let base = plan([("202710", ["CIS 1200"])])
        let original = entry(plan: plan([("202710", ["CIS 1200", "PHIL 1000"])]), baseline: base)
        let edited = plan([("202710", ["CIS 1200"]), ("202720", ["PHIL 2100"])])
        let out = DegreeSandbox.replacingPlan(id: original.id, plan: edited, in: [original])
        #expect(out.count == 1)
        #expect(out[0].plan == edited)
        #expect(out[0].baseline == base)
        #expect(out[0].name == "philosophy")
        #expect(out[0].sourceKey == "k")
        #expect(out[0].id == original.id)
        #expect(out[0].finishTerm == "202720")
    }

    @Test("an edited entry can still be locked in while the student's plan has not changed")
    func stillLocksIn() {
        let base = plan([("202710", ["CIS 1200"])])
        let original = entry(plan: plan([("202710", ["CIS 1200", "PHIL 1000"])]), baseline: base)
        let edited = plan([("202710", ["CIS 1200", "PHIL 2100"])])
        let out = DegreeSandbox.replacingPlan(id: original.id, plan: edited, in: [original])[0]
        #expect(out.pageStatus(current: base) == .open)
        #expect(out.proposal.lockIn(current: base) == .commit(edited))
        #expect(out.pageStatus(current: plan([("202710", ["MATH 1400"])])) == .stale)
    }

    @Test("a locked-in entry and an unknown id are never changed")
    func lockedAndUnknown() {
        let base = plan([("202710", ["CIS 1200"])])
        let locked = entry(plan: plan([("202710", ["PHIL 1000"])]), baseline: base, status: .lockedIn)
        let other = plan([("202710", ["PHIL 9999"])])
        #expect(DegreeSandbox.replacingPlan(id: locked.id, plan: other, in: [locked]) == [locked])
        #expect(DegreeSandbox.replacingPlan(id: UUID(), plan: other, in: [locked]) == [locked])
    }

    @Test("the change line counts added, moved and dropped by code")
    func summary() {
        let old = plan([("202710", ["CIS 1200", "PHIL 1000", "MATH 1400"]), ("202720", [])])
        let new = plan([("202710", ["CIS 1200", "ECON 0100", "ECON 0200"]), ("202720", ["MATH 1400"])])
        #expect(DegreeSandbox.changeSummary(from: old, to: new) == "+2 · 1 moved · 1 dropped")
        #expect(DegreeSandbox.changeSummary(from: old, to: old) == nil)
        #expect(DegreeSandbox.changeSummary(from: old, to: plan([("202710", ["CIS 1200", "PHIL 1000"])])) == "1 dropped")
    }
}

@MainActor
@Suite("Degree proposal edit: the live state")
struct DegreeProposalEditStateTests {
    private func makeState(fixture: Bool) throws -> AppState {
        let suite = "DegreeProposalEditStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(fixture)
        return state
    }

    @Test("updating persists, never touches the student's plan, and skips a locked-in entry")
    func update() throws {
        let state = try makeState(fixture: false)
        let base = plan([("202710", ["CIS 1200"])])
        state.degreePlan = base
        let saved = entry(plan: plan([("202710", ["CIS 1200", "PHIL 1000"])]), baseline: base)
        state.degreeSandboxLoaded = true
        state.degreeSandboxPlans = [saved]
        let edited = plan([("202710", ["CIS 1200", "PHIL 2100"])])
        state.updateDegreeSandboxPlan(id: saved.id, plan: edited)
        #expect(state.degreeSandboxPlan(id: saved.id)?.plan == edited)
        #expect(state.degreeSandboxStore.load().first?.plan == edited)
        #expect(state.degreePlan == base)
        state.degreeSandboxPlans = DegreeSandbox.markingLockedIn(id: saved.id, in: state.degreeSandboxPlans)
        state.updateDegreeSandboxPlan(id: saved.id, plan: base)
        #expect(state.degreeSandboxPlan(id: saved.id)?.plan == edited)
        #expect(state.lockInDegreeSandboxPlan(id: saved.id) == .gone)
    }

    @Test("editing a chat proposal saves it to the sandbox once")
    func savesOnce() throws {
        let state = try makeState(fixture: false)
        let base = plan([("202710", ["CIS 1200"])])
        state.degreePlan = base
        var message = DegreeAdvisorMessage(
            id: UUID(), isUser: false, text: "here", changes: [], planBefore: nil, undone: false, failed: false)
        message.proposal = DegreeProposal(program: "philosophy", plan: plan([("202710", ["CIS 1200", "PHIL 1000"])]),
                                          baseline: base, audits: [])
        state.degreeAdvisorMessages = [message]
        let first = state.degreeSandboxEntryForEditing(messageID: message.id)
        let second = state.degreeSandboxEntryForEditing(messageID: message.id)
        #expect(first.result == .saved)
        #expect(first.id != nil)
        #expect(second.id == first.id)
        #expect(state.degreeSandboxPlans.count == 1)
        #expect(state.degreeSandboxEntryForEditing(messageID: UUID()).id == nil)
    }
}

@Suite("Degree proposal edit: the source")
struct DegreeProposalEditSourceTests {
    @Test("the page has the pencil, the composer and no commit to the real plan")
    func page() throws {
        let page = try editSource("DegreeProposalPage.swift")
        #expect(page.contains("DegreeEditButton"))
        #expect(page.contains("\"change this plan\""))
        #expect(!page.contains("commitDegreePlan("))
        #expect(!page.contains("degreeAdvisorMessages.append"))
        #expect(page.contains("DegreeComposerBar("))
        #expect(page.contains("state.degreeAdvisorAvailable"))
    }

    @Test("the proposal chat path never writes the chat's messages or the real plan")
    func chatPath() throws {
        let edit = try editSource("DegreeProposalEdit.swift")
        #expect(!edit.contains("degreeAdvisorMessages.append"))
        #expect(!edit.contains("commitDegreePlan("))
        #expect(edit.contains("editing: entry.plan"))
        #expect(edit.contains("updateDegreeSandboxPlan("))
    }

    @Test("the planner takes the plan to edit as a parameter and never commits it")
    func planner() throws {
        let source = try editSource("AppState+DegreeAdvisor.swift")
        #expect(source.contains("editing editedBase: DegreePlan? = nil"))
        #expect(source.contains("let proposing = editedBase != nil || DegreeProposal.isProposal(auditsUsed: auditsUsed)"))
        #expect(source.contains("let planBefore = editedBase ?? degreePlan"))
        #expect(source.contains("editedPlan: editedBase == nil ? nil : working"))
    }

    @Test("the real chat and the page share one composer; the sheets take a plan to edit")
    func shared() throws {
        let chat = try editSource("DegreeConversationView.swift")
        #expect(chat.contains("DegreeComposerBar("))
        let bar = try editSource("DegreeComposerBar.swift")
        #expect(bar.contains("Image(systemName: \"arrow.up\")"))
        #expect(bar.contains("if canSend {"))
        #expect(try editSource("DegreeSemesterSheet.swift").contains("var proposalEdit: DegreePlanEditing? = nil"))
        #expect(try editSource("DegreePlanView.swift").contains("var proposalEdit: DegreePlanEditing? = nil"))
    }
}
