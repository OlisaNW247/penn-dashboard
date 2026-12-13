import Foundation

// The three views degree mode opens on (Olisa, 2026-12-11: "current sem, next
// sem and full schedule ... the penncoursereview difficulty ... the full
// schedule will be a group of smaller blocks showing the average difficulty
// for each sem and showing the amount of CUs"). This file is the arithmetic
// behind them and nothing else: pure, no clock (the caller passes `now`), no
// SwiftUI.
//
// Difficulty is Penn Course Review's own course-level figure
// (`CourseReview.average.difficulty`, the same one `CourseReviewText.courseLine`
// prints), never a section's or an instructor's: the app holds neither. A term's
// figure is the plain mean over the courses that have one, which is this app's
// arithmetic and is drawn with a "≈". It is never used to sort or rank.

/// One course row of a term block.
public struct DegreeTermRow: Sendable, Equatable, Identifiable {
    public enum State: Sendable, Equatable {
        /// In a finished semester.
        case taken
        /// In the semester the date is in.
        case now
        /// Held by Penn for a semester ahead.
        case registered
        /// The student's own sketch.
        case planned

        /// The student's own sketch, as opposed to something Penn holds or
        /// recorded. The schedule draws it lighter, with no word (2026-12-12,
        /// Olisa: "a more discreet visual way of showing this").
        public var isPlanned: Bool { self == .planned }

        /// The word the opened row and VoiceOver use; nil when the block already says it.
        public var word: String? {
            switch self {
            case .registered: return "registered"
            case .planned: return "planned"
            case .taken, .now: return nil
            }
        }
    }

    public let code: String
    public let title: String?
    public let credits: Double?
    public let state: State
    /// Penn Course Review's course-level difficulty, nil when unknown.
    public let difficulty: Double?
    public var id: String { code }

    public init(code: String, title: String?, credits: Double?, state: State, difficulty: Double?) {
        self.code = code
        self.title = title
        self.credits = credits
        self.state = state
        self.difficulty = difficulty
    }
}

/// One semester as a block: its name, credits, rows and mean difficulty.
public struct DegreeTermSummary: Sendable, Equatable, Identifiable {
    public let termCode: String
    public let kind: TimelineColumn.Kind
    public let rows: [DegreeTermRow]
    public var id: String { termCode }

    public init(termCode: String, kind: TimelineColumn.Kind, rows: [DegreeTermRow]) {
        self.termCode = termCode
        self.kind = kind
        self.rows = rows
    }

    /// "Fall 2026".
    public var name: String {
        guard let term = Term(code: termCode) else { return termCode }
        return term.displayName
    }

    /// Credits of every row; a course whose credits are unknown counts nothing.
    public var credits: Double { rows.reduce(0) { $0 + ($1.credits ?? 0) } }

    /// The courses that have a difficulty.
    public var ratedCount: Int { rows.filter { $0.difficulty != nil }.count }

    /// The plain mean over the rated courses; nil when none is rated.
    public var averageDifficulty: Double? {
        let values = rows.compactMap(\.difficulty)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    public var isEmpty: Bool { rows.isEmpty }

    /// Whether the cu column is drawn at all (2026-12-12, Olisa's declutter):
    /// only when some class with a known credit figure is not exactly 1 cu.
    /// A term of plain one-credit courses carries the total in its header and
    /// nothing in the rows; a row's figure is printed only when it is not 1
    /// (`rowCreditsText`).
    public var showsCreditColumn: Bool {
        rows.contains { row in row.credits.map { $0 != 1 } ?? false }
    }

    /// A row's cu figure for the column: blank for a 1 cu class or an unknown one.
    public static func rowCreditsText(_ credits: Double?) -> String {
        guard let credits, credits != 1 else { return "" }
        return DegreePlanSummary.creditsText(credits)
    }

    /// True when the term holds classes and every one is the student's sketch;
    /// the full schedule draws such a block's name in the lighter weight.
    public var isPlannedOnly: Bool {
        !rows.isEmpty && rows.allSatisfy { $0.state.isPlanned }
    }

    /// The header's one line: "3 cu · 3.3", "3 cu" when no difficulty is
    /// known or ratings are off, the figure alone when the term holds no
    /// credits, empty when neither. No caption, no tilde.
    public func headerLine(showsDifficulty: Bool) -> String {
        [creditsText, difficultyFigure(showsDifficulty: showsDifficulty)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// "3 cu", nil when the term holds no credits.
    public var creditsText: String? {
        credits > 0 ? "\(DegreePlanSummary.creditsText(credits)) cu" : nil
    }

    /// The mean difficulty to one decimal, nil when unknown or hidden.
    public func difficultyFigure(showsDifficulty: Bool) -> String? {
        guard showsDifficulty, let averageDifficulty else { return nil }
        return CourseReviewText.oneDecimal(averageDifficulty)
    }

    // MARK: Building

    /// One course's difficulty: Penn Course Review's course-level average for
    /// the code, nil for a tombstone, an unknown code or a missing figure.
    public static func difficulty(for code: String, in reviews: [String: CourseReview]) -> Double? {
        guard let review = CourseReviewIndex.review(for: code, in: reviews), !review.missing,
              let value = review.average.difficulty, value.isFinite else { return nil }
        return value
    }

    /// The summary of one timeline column. Taken (or registered) courses come
    /// first, then the planned ones, in the column's own order.
    public static func summary(of column: TimelineColumn, reviews: [String: CourseReview]) -> DegreeTermSummary {
        var rows: [DegreeTermRow] = []
        let heldState: DegreeTermRow.State
        switch column.kind {
        case .past: heldState = .taken
        case .current: heldState = .now
        case .future: heldState = .registered
        }
        for course in column.taken {
            rows.append(DegreeTermRow(
                code: course.code, title: course.title, credits: course.credits, state: heldState,
                difficulty: difficulty(for: course.code, in: reviews)))
        }
        for course in column.planned {
            rows.append(DegreeTermRow(
                code: course.code, title: course.title, credits: course.credits, state: .planned,
                difficulty: difficulty(for: course.code, in: reviews)))
        }
        return DegreeTermSummary(termCode: column.termCode, kind: column.kind, rows: rows)
    }

    /// Every semester from the first the columns name through the last, in
    /// order. A fall or spring between them that holds nothing is included as
    /// an empty block so the schedule has no hole; a summer is included only
    /// when it holds something.
    public static func fullSchedule(
        columns: [TimelineColumn], reviews: [String: CourseReview], now: Date, calendar: Calendar = .current
    ) -> [DegreeTermSummary] {
        let sorted = columns.sorted { $0.termCode < $1.termCode }
        guard let first = sorted.first, let last = sorted.last else { return [] }
        var byCode: [String: DegreeTermSummary] = [:]
        for column in sorted { byCode[column.termCode] = summary(of: column, reviews: reviews) }
        var codes = Set(byCode.keys)
        var cursor = first.termCode
        var guardCount = 0
        while cursor < last.termCode, guardCount < 60 {
            codes.insert(cursor)
            guard let next = DegreePlanMath.nextTermCode(after: cursor) else { break }
            cursor = next
            guardCount += 1
        }
        return codes.sorted().map { code in
            byCode[code] ?? emptySummary(termCode: code, now: now, calendar: calendar)
        }
    }

    /// The block for the semester the date is in, empty when nothing is there.
    public static func current(
        columns: [TimelineColumn], reviews: [String: CourseReview], now: Date, calendar: Calendar = .current
    ) -> DegreeTermSummary {
        let code = Term(date: now, calendar: calendar).code
        return term(code, columns: columns, reviews: reviews, now: now, calendar: calendar)
    }

    /// The block for the next fall or spring after the current term (a
    /// summer is skipped, as the plan's own columns skip it).
    public static func next(
        columns: [TimelineColumn], reviews: [String: CourseReview], now: Date, calendar: Calendar = .current
    ) -> DegreeTermSummary {
        let code = DegreePlanMath.firstPlanTermCode(now: now, calendar: calendar)
        return term(code, columns: columns, reviews: reviews, now: now, calendar: calendar)
    }

    /// The block for any term code, empty when the columns do not name it.
    public static func term(
        _ code: String, columns: [TimelineColumn], reviews: [String: CourseReview], now: Date,
        calendar: Calendar = .current
    ) -> DegreeTermSummary {
        if let column = columns.first(where: { $0.termCode == code }) {
            return summary(of: column, reviews: reviews)
        }
        return emptySummary(termCode: code, now: now, calendar: calendar)
    }

    private static func emptySummary(termCode: String, now: Date, calendar: Calendar) -> DegreeTermSummary {
        let kind: TimelineColumn.Kind
        if let term = Term(code: termCode) {
            let current = Term(date: now, calendar: calendar)
            kind = term < current ? .past : (term == current ? .current : .future)
        } else {
            kind = .future
        }
        return DegreeTermSummary(termCode: termCode, kind: kind, rows: [])
    }

    /// Every distinct code across the blocks, for the review load.
    public static func codes(of summaries: [DegreeTermSummary]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for summary in summaries {
            for row in summary.rows where seen.insert(row.code).inserted { out.append(row.code) }
        }
        return out
    }

    /// "3.1" for a course, "≈ 3.1" for a term's mean, "–" for none.
    public static func difficultyText(_ value: Double?, estimate: Bool = false) -> String {
        guard let value else { return "–" }
        let figure = CourseReviewText.oneDecimal(value)
        return estimate ? "≈ \(figure)" : figure
    }
}

/// The full schedule with its finished terms folded (2026-12-12, Olisa's
/// declutter): every past term becomes one muted "done" block at the start,
/// with the sum of their credits; current and future terms are untouched.
public struct DegreeScheduleFold: Sendable, Equatable {
    public let past: [DegreeTermSummary]
    public let upcoming: [DegreeTermSummary]

    public init(_ summaries: [DegreeTermSummary]) {
        past = summaries.filter { $0.kind == .past }
        upcoming = summaries.filter { $0.kind != .past }
    }

    /// The credits of every folded term.
    public var pastCredits: Double { past.reduce(0) { $0 + $1.credits } }

    /// "9 cu", or nil when nothing is folded.
    public var pastCreditsText: String? {
        past.isEmpty ? nil : "\(DegreePlanSummary.creditsText(pastCredits)) cu"
    }
}
