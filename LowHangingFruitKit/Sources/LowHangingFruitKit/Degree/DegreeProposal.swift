import Foundation

// A plan the chat made against a program the student has NOT declared
// (2026-12-11, Olisa: "when it proposes a new major to you, [I want] to look at
// the new full schedule in a new screen ... You can be like, 'Lock this in'").
//
// Until then a reply planned against a what-if audit was written into the
// student's own plan at once, with an undo card. For an ordinary edit to the
// declared degrees that stays right (the plan is a sketch; one tap restores
// it). For a program the student has not declared it is wrong: the whole
// future of their plan would change on the strength of a question that began
// "what if". So such a reply carries its plan in memory as a `DegreeProposal`,
// the phone shows it on a page of its own, and only "lock this in" commits it.
//
// Everything here is pure. A proposal is never persisted: after a relaunch the
// conversation shows a line, not a button, because the what-if audit and the
// plan it was made from are gone (the wrong fix is to write the plan into
// `degree-conversation.json`: a stale proposal could then overwrite work the
// student did in the meantime).

public enum DegreeProposalStatus: Sendable, Equatable {
    /// Shown with "see the schedule", not yet decided. "not now" on the page
    /// leaves it here: the card stays as it was.
    case open
    /// Committed as the student's plan.
    case lockedIn
    /// A lock-in was refused because the plan changed since the proposal.
    case stale
    /// A locked-in proposal the student then undid.
    case undone
}

public struct DegreeProposal: Sendable, Equatable {
    /// The program the plan was made for, lower case ("management (general)").
    public let program: String
    /// The plan as the reply would leave it.
    public let plan: DegreePlan
    /// The student's plan when the question was answered; "lock this in" is
    /// refused unless the live plan still equals it.
    public let baseline: DegreePlan
    /// The audits (declared ones, with the what-if standing in for its degree)
    /// the plan was made against, for drawing titles and credits.
    public let audits: [DegreeLabeledAudit]

    public init(program: String, plan: DegreePlan, baseline: DegreePlan, audits: [DegreeLabeledAudit]) {
        self.program = program
        self.plan = plan
        self.baseline = baseline
        self.audits = audits
    }

    /// Whether a reply planned against these audits is a proposal: some audit
    /// in them is a what-if standing in for a degree. The audits an ordinary
    /// edit is planned against are the declared ones, which are never what-ifs.
    public static func isProposal(auditsUsed: [DegreeLabeledAudit]) -> Bool {
        !DegreePlanStandIn.standIns(from: auditsUsed).isEmpty
    }

    /// The proposal for a reply, or nil when the reply is an ordinary edit or
    /// changed nothing.
    public static func make(
        auditsUsed: [DegreeLabeledAudit], baseline: DegreePlan, proposed: DegreePlan
    ) -> DegreeProposal? {
        guard isProposal(auditsUsed: auditsUsed), proposed != baseline else { return nil }
        let names = DegreePlanStandIn.standIns(from: auditsUsed).map(\.label).filter { !$0.isEmpty }
        let program = names.isEmpty ? "another program" : names.joined(separator: " + ")
        return DegreeProposal(program: program, plan: proposed, baseline: baseline, audits: auditsUsed)
    }

    /// The semester the proposed plan ends in: the engine's finish term when
    /// it gave one, else the last semester that holds a planned course.
    public var finishTerm: String? {
        if let finish = plan.summary?.finishTerm, !finish.isEmpty { return finish }
        return plan.terms.last(where: { !$0.courses.isEmpty })?.termCode
    }

    /// "spring 2029", or nil.
    public var finishText: String? {
        finishTerm.map { DegreePlanMath.termLabel($0).lowercased() }
    }

    /// Whether "lock this in" may commit: only while the student's plan is
    /// still the one the proposal was made beside.
    ///
    /// "Still the one" means the same courses in the same semesters, nothing
    /// else. 2026-12-12, Olisa's phone: a computer engineering schedule made a
    /// second earlier read "your plan changed since · ask again" and had no
    /// edit button, because this compared the whole `DegreePlan`, and making a
    /// proposal itself writes onto the student's plan things that are not
    /// courses (the advisor's questions, the summary). The wrong fix is to
    /// stop those writes: they are wanted; they are just not a changed plan.
    public func canLockIn(against current: DegreePlan) -> Bool {
        Self.schedule(of: current) == Self.schedule(of: baseline)
    }

    /// A plan reduced to what a student would call their plan: each semester
    /// that holds a course, with its course codes in order.
    static func schedule(of plan: DegreePlan) -> [String] {
        plan.terms.filter { !$0.courses.isEmpty }.map { term in
            term.termCode + ":" + term.courses.map { DegreePlanMath.normalizedCode($0.code) }.joined(separator: ",")
        }
    }

    /// The codes the proposal plans that the student's plan did not have,
    /// normalised, for the quiet "new" mark on the proposal page.
    public var newCodes: Set<String> {
        func codes(_ plan: DegreePlan) -> Set<String> {
            Set(plan.terms.flatMap { $0.courses.map { DegreePlanMath.normalizedCode($0.code) } })
        }
        return codes(plan).subtracting(codes(baseline))
    }

    /// What deciding on a proposal does to the live plan.
    public enum Decision: Sendable, Equatable {
        /// Commit `plan`.
        case commit(DegreePlan)
        /// Refuse: the plan changed since the proposal.
        case stale
    }

    /// The pure half of "lock this in".
    public func lockIn(current: DegreePlan) -> Decision {
        canLockIn(against: current) ? .commit(plan) : .stale
    }

    /// The line a restored conversation keeps for a proposal, since the plan
    /// itself is not kept.
    public func restoredLine(status: DegreeProposalStatus) -> String {
        let word: String
        switch status {
        case .lockedIn: word = "locked in"
        case .stale: word = "plan changed · not locked in"
        case .undone: word = "locked in, then undone"
        case .open: word = "not locked in"
        }
        return "proposed · \(program) · \(word)"
    }
}
