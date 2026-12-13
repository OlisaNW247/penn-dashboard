import SwiftUI
import LowHangingFruitKit

// Editing a proposed plan (2026-12-12, Olisa: "You should be able to edit
// proposed plans both manually (with the edit button that allows you to delete
// courses and search up specific courses to add) and through the chat. Maybe
// once you click on a proposed plan that's brought up, the chat feature is
// still there, allowing you to edit it with the chat, with the plan open").
//
// Every edit lands on a Sandbox entry (`AppState.updateDegreeSandboxPlan`),
// never on the student's own plan: only "lock this in" writes that. A proposal
// that came from the chat is saved to the Sandbox the first time it is edited
// and the page carries on with the saved entry. The wrong fix is editing
// `state.degreePlan` while the page is open and diffing back afterwards: a
// failure half-way would leave the student's real plan changed.

/// Where an edit sheet reads and writes the plan, in place of `state.degreePlan`.
struct DegreePlanEditing {
    let plan: () -> DegreePlan
    let write: (DegreePlan) -> Void
    /// The audits the proposal was made against, for "fits" lines and suggestions.
    let audits: [DegreeLabeledAudit]
}

/// What a question about a proposed plan came back with.
struct DegreeProposalChatResult: Equatable {
    let answer: String
    let failed: Bool
    /// "+2 · 1 moved · 1 dropped", only when the plan changed.
    let summary: String?
    /// The entry's plan before this reply, for undo; only when it changed.
    let planBefore: DegreePlan?
}

extension AppState {
    /// Asks the planner about a saved proposal's plan and writes the edited
    /// plan back to the entry, never to `degreePlan` and never into the chat's
    /// messages: the page keeps its own short transcript. The request is the
    /// ordinary one, built from the entry's plan and audits
    /// (`askDegreeAdvisor(editing:)`).
    func askAboutProposedPlan(entryID: UUID, question: String, turns: [DegreeAdvisorTurn],
                              onStage: @escaping @MainActor (String) -> Void = { _ in }) async -> DegreeProposalChatResult {
        guard let entry = degreeSandboxPlan(id: entryID), entry.status == .open else {
            return DegreeProposalChatResult(answer: "this plan is gone. ask again.", failed: true,
                                            summary: nil, planBefore: nil)
        }
        let reply = await askDegreeAdvisor(question: question, turns: turns,
                                           audits: entry.audits.map(\.labeled),
                                           editing: entry.plan, onStage: onStage)
        guard !reply.failed else {
            return DegreeProposalChatResult(answer: reply.answer, failed: true, summary: nil, planBefore: nil)
        }
        guard let edited = reply.editedPlan, edited != entry.plan,
              let summary = DegreeSandbox.changeSummary(from: entry.plan, to: edited) else {
            return DegreeProposalChatResult(answer: reply.answer, failed: false, summary: nil, planBefore: nil)
        }
        // The student may have edited by hand while the planner worked; the
        // reply was built on the older plan and would overwrite that.
        guard degreeSandboxPlan(id: entryID)?.plan == entry.plan else {
            return DegreeProposalChatResult(answer: "the plan changed while that was working. ask again.",
                                            failed: true, summary: nil, planBefore: nil)
        }
        updateDegreeSandboxPlan(id: entryID, plan: edited)
        return DegreeProposalChatResult(answer: reply.answer, failed: false, summary: summary,
                                        planBefore: entry.plan)
    }
}

/// One line of the page's own transcript (this visit only).
struct DegreeProposalChatLine: Identifiable, Equatable {
    let id = UUID()
    let isUser: Bool
    let text: String
    var summary: String?
    var planBefore: DegreePlan?
    var undone = false
    var failed = false
}

/// The transcript under the schedule: the student's lines, the answers folded
/// to three lines, and under a reply that changed the plan its summary with
/// "undo" (the latest only).
struct DegreeProposalChatSection: View {
    let lines: [DegreeProposalChatLine]
    let waiting: Bool
    let stage: String?
    let latestUndoableID: UUID?
    let canRetry: Bool
    let undo: (DegreeProposalChatLine) -> Void
    let retry: () -> Void

    @State private var expanded: Set<UUID> = []

    var body: some View {
        if !lines.isEmpty || waiting {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(lines) { line in
                    if line.isUser {
                        Text(line.text)
                            .font(.lhfSans(14))
                            .foregroundStyle(Color.smoothInk)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    } else {
                        answer(line)
                    }
                }
                if waiting {
                    Text(stage ?? "planning…")
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothMuted)
                }
            }
            .padding(.top, 6)
        }
    }

    private func answer(_ line: DegreeProposalChatLine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.text)
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothInk)
                .lineLimit(expanded.contains(line.id) ? nil : 3)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !expanded.contains(line.id), line.text.count > 140 {
                Button("more") { expanded.insert(line.id) }
                    .font(.lhfSans(13, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
                    .buttonStyle(.plain)
            }
            if let summary = line.summary {
                HStack(spacing: 10) {
                    Text(line.undone ? "undone" : summary)
                        .font(.lhfSans(13, weight: .semibold))
                        .foregroundStyle(Color.smoothGrapeInk)
                    if line.id == latestUndoableID, !line.undone, !waiting {
                        Button("undo") { undo(line) }
                            .font(.lhfSans(13, weight: .semibold))
                            .foregroundStyle(Color.smoothGrapeInk)
                            .buttonStyle(.plain)
                            .frame(minHeight: 32)
                    }
                }
            }
            if line.failed, canRetry, line.id == lines.last?.id, !waiting {
                Button("try again") { retry() }
                    .font(.lhfSans(14, weight: .semibold))
                    .foregroundStyle(Color.smoothGrapeInk)
                    .buttonStyle(.plain)
                    .frame(minHeight: 32)
            }
        }
    }
}
