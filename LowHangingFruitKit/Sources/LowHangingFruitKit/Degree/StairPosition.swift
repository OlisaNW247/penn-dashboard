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

    /// Fewest distinct courses for a term to read as a real semester.
    public static let realSemesterCourseFloor = 3

    /// The first semester of the stair: where the student's enrollment began.
    ///
    /// The history is not a clean enrollment record. Credit earned before
    /// enrolling (exam or language credit) is filed under the term Penn
    /// recorded it, so on a real phone on 2026-12-08 a student who enrolled in
    /// fall 2024 had one course under spring 2023, and "earliest term with any
    /// course" read "step 8 of 8, goal fall 2026" instead of "step 5 of 8, goal
    /// spring 2028". The degree record carries the true first term as the
    /// catalog term, so it anchors the walk.
    ///
    /// A. When the catalog term parses (any season) and some enrolled term is
    /// at or after it, the anchor is the first enrolled term at or after the
    /// catalog term. Enrolled terms directly before the anchor are kept only
    /// as a chain: walking backwards, each term must be the very next fall or
    /// spring after the one before it in the chain and hold at least
    /// `realSemesterCourseFloor` distinct courses. A chain of two or more
    /// terms starts the stair at its earliest term; otherwise the anchor does.
    ///
    /// B. With no usable catalog term (nil, malformed such as "2024", or later
    /// than every enrolled term) the walk starts at the earliest enrolled term,
    /// and drops a leading term while more than one term is left, it holds
    /// fewer than the floor, and the next enrolled term is not adjacent to it.
    ///
    /// Why not the obvious fixes. "Always start at the catalog term" is wrong:
    /// Penn Engineering states that requirements follow the year the student
    /// entered, so for a plain entrant the catalog term is the first semester,
    /// but nothing Penn publishes says it stays put when a College student
    /// declares a major, transfers between Penn's schools or is readmitted. If
    /// it moves later, real semesters would be dropped for many students who
    /// are counted correctly today; hence the backwards chain, where two or
    /// more consecutive full semesters before the catalog term are real
    /// enrollment and are kept. "Drop early terms followed by a gap" alone is
    /// wrong too: exam credit from the spring of the last school year sits
    /// directly before the first fall with no gap; hence the catalog anchor,
    /// and why a single term before it is not kept even when it holds several
    /// courses.
    ///
    /// The floor of 3 is the College's full-time minimum (3 course units;
    /// Engineering and Wharton require 4). Terms at or after the anchor are
    /// never judged by load: a part-time final semester and a term abroad
    /// (Penn registers placeholder credit) count as steps. Summers never count
    /// toward adjacency. Known limits: a student whose catalog term moved
    /// after exactly one semester loses that step; an external transfer's
    /// record cannot say how many semesters they did elsewhere; a leave still
    /// counts as steps, because the walk is by calendar.
    public static func firstTerm(history: [String: [String]], catalogTermCode: String?) -> Term? {
        var enrolled: [(term: Term, courses: Int)] = []
        for (key, list) in history {
            guard let term = Term(code: key), term.season != .summer, !list.isEmpty else { continue }
            enrolled.append((term, Set(list.map { DegreePlanMath.normalizedCode($0) }).count))
        }
        enrolled.sort { $0.term < $1.term }
        guard !enrolled.isEmpty else { return nil }

        func adjacent(_ earlier: Term, _ later: Term) -> Bool {
            DegreePlanMath.nextTermCode(after: DegreePlanMath.termCode(of: earlier))
                == DegreePlanMath.termCode(of: later)
        }

        if let catalogTermCode, let catalog = Term(code: catalogTermCode),
           let anchorIndex = enrolled.firstIndex(where: { $0.term >= catalog }) {
            var start = anchorIndex
            var i = anchorIndex - 1
            while i >= 0, adjacent(enrolled[i].term, enrolled[i + 1].term),
                  enrolled[i].courses >= realSemesterCourseFloor {
                start = i
                i -= 1
            }
            // A chain of one is a lone term before the anchor: credit, not a semester.
            return anchorIndex - start >= 2 ? enrolled[start].term : enrolled[anchorIndex].term
        }

        var start = 0
        while enrolled.count - start > 1, enrolled[start].courses < realSemesterCourseFloor,
              !adjacent(enrolled[start].term, enrolled[start + 1].term) {
            start += 1
        }
        return enrolled[start].term
    }

    /// The catalog term the stair anchors on: the earliest of the degrees' own
    /// catalog terms that parse, so a second degree added later (a later term)
    /// cannot move the stair and switching degree does not change it. When none
    /// parses, the audit's label if it parses; otherwise nil. The audit label is
    /// sometimes a bare year ("2024"), which says too little and yields nil.
    public static func catalogTermCode(degreeCatalogTerms: [String?], auditLabel: String?) -> String? {
        let parsed = degreeCatalogTerms.compactMap { raw -> Term? in raw.flatMap { Term(code: $0) } }
        if let earliest = parsed.min() { return DegreePlanMath.termCode(of: earliest) }
        if let auditLabel, let term = Term(code: auditLabel) { return DegreePlanMath.termCode(of: term) }
        return nil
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
        history: [String: [String]], catalogTermCode: String? = nil,
        storedGoalTermCode: String? = nil, targetTermCode: String?,
        now: Date, calendar: Calendar
    ) -> StairPosition? {
        guard let first = firstTerm(history: history, catalogTermCode: catalogTermCode) else { return nil }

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
