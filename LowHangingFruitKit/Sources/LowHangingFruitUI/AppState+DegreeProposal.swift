import Foundation
import LowHangingFruitKit

// "Lock this in" and what leads up to it (2026-12-11, Olisa: when the chat
// proposes a new major, "look at the new full schedule in a new screen ... You
// can be like, 'Lock this in'"). The proposal itself is `DegreeProposal` (Kit,
// pure); this is the part that touches the live plan and the chat's messages.

/// What "lock this in" did.
enum DegreeLockResult: Equatable {
    case locked
    /// The student's plan changed since the proposal; nothing was written.
    case stale
    /// The message or its proposal is gone (a new chat).
    case gone
}

extension AppState {
    func degreeProposal(forMessage id: UUID) -> (proposal: DegreeProposal, status: DegreeProposalStatus)? {
        guard let message = degreeAdvisorMessages.first(where: { $0.id == id }),
              let proposal = message.proposal else { return nil }
        return (proposal, message.proposalStatus)
    }

    private func setProposalStatus(_ status: DegreeProposalStatus, forMessage id: UUID) {
        guard let index = degreeAdvisorMessages.firstIndex(where: { $0.id == id }) else { return }
        degreeAdvisorMessages[index].proposalStatus = status
    }

    /// Commits the proposed plan as the student's own, through the same
    /// `commitDegreePlan` an at-once edit uses (so the summary, with its
    /// stand-ins, comes with it and the rings keep drawing), but only while the
    /// plan is still the one the proposal was made beside. It does not declare
    /// anything at Penn.
    @discardableResult
    func lockInDegreeProposal(messageID: UUID) -> DegreeLockResult {
        guard let held = degreeProposal(forMessage: messageID), held.status == .open else { return .gone }
        switch held.proposal.lockIn(current: degreePlan) {
        case .commit(let plan):
            commitDegreePlan(plan)
            setProposalStatus(.lockedIn, forMessage: messageID)
            return .locked
        case .stale:
            setProposalStatus(.stale, forMessage: messageID)
            return .stale
        }
    }

    /// Undo after a lock-in: the plan as it was when the proposal was made.
    func undoDegreeProposal(messageID: UUID) {
        guard let held = degreeProposal(forMessage: messageID), held.status == .lockedIn else { return }
        undoDegreeAdvisor(to: held.proposal.baseline)
        setProposalStatus(.undone, forMessage: messageID)
    }

    /// The proposed plan's semesters, built the way the hub's board is, from
    /// the plan and audits the proposal carries.
    func degreeProposalSummaries(_ proposal: DegreeProposal, now: Date = Date()) -> [DegreeTermSummary] {
        DegreeTermSummary.fullSchedule(
            columns: courseReviewColumns(plan: proposal.plan, audits: proposal.audits),
            reviews: degreeReviewIndex, now: now)
    }

#if DEBUG
    /// `-LHFProposalDemo`: an invented question and an invented reply carrying
    /// an invented proposal for a sample program, so the card and the proposal
    /// page can be looked at with no server. Invented data only.
    func installDegreeProposalDemo(now: Date = Date()) {
        guard degreeAdvisorMessages.isEmpty else { return }
        var proposed = degreePlan
        let first = DegreePlanMath.firstPlanTermCode(now: now)
        let second = DegreePlanMath.nextTermCode(after: first) ?? first
        proposed = DegreePlanMath.ensuringTerm(second, in: DegreePlanMath.ensuringTerm(first, in: proposed))
        proposed = DegreePlanMath.adding(
            PlannedCourse(code: "PHIL 1000", title: "Introduction to Philosophy", credits: 1), to: first, in: proposed)
        proposed = DegreePlanMath.adding(
            PlannedCourse(code: "PHIL 2100", title: "Logic", credits: 1), to: second, in: proposed)
        let audit = degreeOwnAudits.first?.audit
        let audits = audit.map { [DegreeLabeledAudit(degreeID: "demo", label: "philosophy\(DegreeAdvisor.whatIfLabelSuffix)",
                                                      audit: DegreeAudit(goals: $0.goals, isWhatIf: true,
                                                                         percentComplete: $0.percentComplete,
                                                                         degreeLabel: "philosophy", catalogYearLabel: nil,
                                                                         blocks: $0.blocks, courses: $0.courses,
                                                                         fetchedAt: $0.fetchedAt))] } ?? []
        let proposal = DegreeProposal(program: "philosophy", plan: proposed, baseline: degreePlan, audits: audits)
        degreeAdvisorMessages.append(DegreeAdvisorMessage(
            id: UUID(), isUser: true, text: "what if i switched to philosophy?", changes: [], planBefore: nil,
            undone: false, failed: false))
        var reply = DegreeAdvisorMessage(
            id: UUID(), isUser: false,
            text: "philosophy would keep most of what you have and add logic in the spring. here is the schedule it makes.",
            changes: [], planBefore: nil, undone: false, failed: false,
            notice: "read path@penn's audit for philosophy")
        reply.proposal = proposal
        degreeAdvisorMessages.append(reply)
    }
#endif
}
