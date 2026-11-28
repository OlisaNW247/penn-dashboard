import Foundation

// Where the student is on the stairs. The foot under the dashboard's list and
// the moment it opens with draw one step per fall or spring semester, from the
// first semester the history shows to the goal, and a ball stands on the step
// the student is on now. The owner chose this over a forecast ("would finish
// ..."): a forecast is the planner's opinion and was often wrong or missing,
// while a position is only a count of semesters already lived, which the
// student's own record states. Summers never count, as in the advisor's FINISH
// line (`DegreeAdvisor`), because most students are not enrolled in one.
// Pure: nothing here reads a clock, a store or the network.

public struct StairPosition: Sendable, Equatable {
    /// The 1-based step the student is on.
    public let current: Int
    public let total: Int
    public let goalTermCode: String

    public init(current: Int, total: Int, goalTermCode: String) {
        self.current = current
        self.total = total
        self.goalTermCode = goalTermCode
    }

    /// The most steps ever drawn; a longer ask is cut so the stair stays legible.
    public static let maxSteps = 12

    /// Nil when the history holds no fall or spring semester with courses.
    ///
    /// `current` counts fall and spring semesters from the first through the
    /// term `now` falls in; a summer `now` counts as the spring before it (the
    /// student has not started the next step). The goal is, in order,
    /// `storedGoalTermCode` (the student's own word), `targetTermCode` (the plan
    /// summary's, read from a sentence), each when it is a fall or spring code
    /// at or after the first term, otherwise the eighth fall or spring semester
    /// from the first. The wrong shortcut
    /// is to count months: the term walk is what skips summers correctly.
    public static func make(
        history: [String: [String]], storedGoalTermCode: String? = nil, targetTermCode: String?,
        now: Date, calendar: Calendar
    ) -> StairPosition? {
        let first = history.keys.compactMap { key -> Term? in
            guard let term = Term(code: key), term.season != .summer,
                  !(history[key] ?? []).isEmpty else { return nil }
            return term
        }.min()
        guard let first else { return nil }

        // The fall and spring codes from the first term, at most `maxSteps`.
        var codes = [DegreePlanMath.termCode(of: first)]
        while codes.count < maxSteps, let next = DegreePlanMath.nextTermCode(after: codes[codes.count - 1]) {
            codes.append(next)
        }

        var nowTerm = Term(date: now, calendar: calendar)
        if nowTerm.season == .summer { nowTerm = Term(year: nowTerm.year, season: .spring) }
        let nowCode = DegreePlanMath.termCode(of: nowTerm)
        // Term codes of one length compare as numbers, so a plain string
        // compare orders them.
        let reached = codes.filter { $0 <= nowCode }.count
        let current = max(1, reached)

        // The goal, by precedence: the student's own word, then the term the
        // planner read from their sentence, then the eighth semester. A
        // candidate that is not a fall or spring term at or after the first
        // one is passed over, not clamped, so a stale stored goal cannot hide
        // a better one behind it.
        func index(of candidate: String?) -> Int? {
            guard let candidate, let term = Term(code: candidate), term.season != .summer else { return nil }
            if let at = codes.firstIndex(of: DegreePlanMath.termCode(of: term)) { return at + 1 }
            // Beyond the twelve steps drawn: the stair ends at the twelfth.
            return term >= first ? maxSteps : nil
        }
        let goalIndex = index(of: storedGoalTermCode) ?? index(of: targetTermCode)
            ?? DegreeAdvisor.finishSemesters
        let total = min(maxSteps, max(current, goalIndex))
        return StairPosition(current: min(current, total), total: total, goalTermCode: codes[total - 1])
    }
}
