import Foundation
import LowHangingFruitKit

// The degree conversation's state outside the view: the goal, the ball's place
// (shared with the dashboard's foot), the turns a question carries, and the
// conversation kept on the phone for the term (`DegreeConversationStore`).
// Stored properties live in `AppState.swift`; an extension cannot hold them.

extension AppState {
    /// Sets the student's goal term and publishes it. A summer or malformed
    /// code is refused (the stair counts fall and spring only).
    @discardableResult
    func setDegreeGoalTerm(_ code: String) -> Bool {
        guard DegreeGoalStore.save(code, to: UserDefaults.lhf) else { return false }
        if degreeGoalTerm != code { degreeGoalTerm = code }
        return true
    }

    /// Where the ball stands, from the stored history and plan; the one place
    /// the goal's precedence is applied (stored goal, then the plan summary's
    /// target, then the eighth semester). Never read from a `body`.
    /// The term the student's requirements follow, which anchors the stair's
    /// first step. The earliest across declared degrees; the current audit's
    /// label only as a fallback, and never a what-if's.
    var degreeCatalogTermCode: String? {
        let label = degree.current.flatMap { $0.isWhatIf ? nil : $0.catalogYearLabel }
        return StairPosition.catalogTermCode(
            degreeCatalogTerms: degree.degrees.map(\.catalogTerm), auditLabel: label)
    }

    func degreeStairPosition(now: Date = Date(), calendar: Calendar = .current) -> StairPosition? {
        StairPosition.make(
            history: degree.history, catalogTermCode: degreeCatalogTermCode,
            storedGoalTermCode: degreeGoalTerm,
            targetTermCode: degreePlan.summary?.targetTerm, now: now, calendar: calendar)
    }

    /// The turns the server is given: what was said, minus failed replies and
    /// the phone's own lines.
    nonisolated static func degreeAdvisorTurns(from messages: [DegreeAdvisorMessage]) -> [DegreeAdvisorTurn] {
        messages.compactMap { message in
            (message.failed || message.isLocal) ? nil
                : DegreeAdvisorTurn(role: message.isUser ? "user" : "assistant", content: message.text)
        }
    }

    // MARK: Kept for the term

    nonisolated static func degreeConversationLines(_ messages: [DegreeAdvisorMessage]) -> [DegreeConversationRecord.Line] {
        messages.compactMap { message in
            guard !message.failed else { return nil }
            var rows = message.restoredLines
            // The plan of a proposal is not kept (it would go stale); one line
            // says it was made and how it ended.
            if let proposal = message.proposal {
                rows.append(proposal.restoredLine(status: message.proposalStatus))
            }
            rows.append(contentsOf: DegreeAdvisor.summary(message.changes))
            if let plan = message.planLines {
                rows.append(contentsOf: plan.scenarios.map { $0.text })
                rows.append(plan.totals)
                rows.append(contentsOf: plan.unfilled)
                rows.append(contentsOf: plan.petitions)
            }
            let role = message.isLocal ? "smooth" : (message.isUser ? "user" : "assistant")
            return DegreeConversationRecord.Line(role: role, text: message.text, lines: rows)
        }
    }

    nonisolated static func degreeConversationMessages(_ lines: [DegreeConversationRecord.Line]) -> [DegreeAdvisorMessage] {
        lines.map { line in
            DegreeAdvisorMessage(
                id: UUID(), isUser: line.role == "user", text: line.text, changes: [], planBefore: nil,
                undone: false, failed: false, isLocal: line.role == "smooth", kept: true,
                restoredLines: line.lines)
        }
    }

    /// The term key a kept conversation is filed under.
    func degreeConversationTermKey(now: Date = Date(), calendar: Calendar = .current) -> String {
        StairMomentPlan.termKey(for: now, calendar: calendar)
    }

    /// Reads the kept conversation into `degreeAdvisorMessages` when nothing is
    /// there yet, and returns the last question the student asked in it (the
    /// briefing's "last time"). Preview and demo keep nothing.
    @discardableResult
    func loadDegreeConversationIfEmpty(now: Date = Date()) -> String? {
        guard degreeAdvisorMessages.isEmpty, !isUsingFixtureData else { return nil }
        let lines = degreeConversationStore.load(termKey: degreeConversationTermKey(now: now))
        guard !lines.isEmpty else { return nil }
        degreeAdvisorMessages = Self.degreeConversationMessages(lines)
        return lines.last(where: { $0.role == "user" })?.text
    }

    func saveDegreeConversation(now: Date = Date()) {
        guard !isUsingFixtureData else { return }
        let lines = Self.degreeConversationLines(degreeAdvisorMessages)
        try? degreeConversationStore.save(termKey: degreeConversationTermKey(now: now), messages: lines)
    }
}
