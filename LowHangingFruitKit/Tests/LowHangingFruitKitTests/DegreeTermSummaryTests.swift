import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// Olisa, 2026-12-11: degree mode opens on current sem, next sem and full
// schedule, each a block with Penn Course Review's difficulty.

private func uiSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func date(_ y: Int, _ m: Int, _ d: Int = 10) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    return cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
}

private func review(_ code: String, _ difficulty: Double?, missing: Bool = false) -> CourseReview {
    CourseReview(code: code, average: CourseReviewRatings(difficulty: difficulty), missing: missing)
}

private func taken(_ code: String, _ credits: Double = 1) -> TimelineCourse {
    TimelineCourse(code: code, title: code.lowercased(), credits: credits)
}

@Suite("Degree term summary")
struct DegreeTermSummaryTests {
    private let reviews = CourseReviewIndex.build([
        review("CIS-1200", 2.0), review("CIS-1210", 4.0), review("MATH-1400", nil),
        review("ECON-0100", 3.0, missing: true),
    ])

    @Test("current is the term the date is in, next skips a summer")
    func selection() {
        let columns = [
            TimelineColumn(termCode: "202630", kind: .current, taken: [taken("CIS 1200")], planned: []),
            TimelineColumn(termCode: "202710", kind: .future, taken: [], planned: [
                PlannedCourse(code: "CIS 1210", title: nil, credits: 1)]),
        ]
        // Fall -> spring.
        let fall = date(2026, 10)
        #expect(DegreeTermSummary.current(columns: columns, reviews: reviews, now: fall).termCode == "202630")
        #expect(DegreeTermSummary.next(columns: columns, reviews: reviews, now: fall).termCode == "202710")
        // Spring -> fall; a summer date also leads to fall.
        #expect(DegreeTermSummary.next(columns: columns, reviews: reviews, now: date(2027, 2)).termCode == "202730")
        let summer = date(2027, 6)
        #expect(DegreeTermSummary.current(columns: columns, reviews: reviews, now: summer).termCode == "202720")
        #expect(DegreeTermSummary.next(columns: columns, reviews: reviews, now: summer).termCode == "202730")
    }

    @Test("a term nothing names is an empty block of the right kind")
    func empty() {
        let next = DegreeTermSummary.next(columns: [], reviews: reviews, now: date(2026, 10))
        #expect(next.isEmpty && next.kind == .future && next.credits == 0 && next.averageDifficulty == nil)
        #expect(DegreeTermSummary.current(columns: [], reviews: reviews, now: date(2026, 10)).kind == .current)
    }

    @Test("the mean leaves out unknowns, tombstones and unparseable codes; nil when none")
    func mean() {
        let column = TimelineColumn(termCode: "202630", kind: .current, taken: [
            taken("CIS 1200"), taken("CIS 1210"), taken("MATH 1400"), taken("ECON 100"), taken("PSYC 1"),
        ], planned: [])
        let summary = DegreeTermSummary.summary(of: column, reviews: reviews)
        #expect(summary.averageDifficulty == 3.0)
        #expect(summary.ratedCount == 2)
        #expect(summary.rows.map(\.difficulty) == [2.0, 4.0, nil, nil, nil])
        let none = DegreeTermSummary.summary(
            of: TimelineColumn(termCode: "202630", kind: .current, taken: [taken("PSYC 1")], planned: []),
            reviews: reviews)
        #expect(none.averageDifficulty == nil)
    }

    @Test("credits add up, unknown credits count nothing, states follow the column")
    func creditsAndStates() {
        let column = TimelineColumn(
            termCode: "202710", kind: .future,
            taken: [taken("CIS 1200", 1), TimelineCourse(code: "CIS 1210", title: nil, credits: nil)],
            planned: [PlannedCourse(code: "MATH 1400", title: "calc", credits: 0.5)])
        let summary = DegreeTermSummary.summary(of: column, reviews: reviews)
        #expect(summary.credits == 1.5)
        #expect(summary.rows.map(\.state) == [.registered, .registered, .planned])
        #expect(summary.rows.map { $0.state.word } == ["registered", "registered", "planned"])
        let past = DegreeTermSummary.summary(
            of: TimelineColumn(termCode: "202530", kind: .past, taken: [taken("CIS 1200")], planned: []),
            reviews: reviews)
        #expect(past.rows[0].state == .taken && past.rows[0].state.word == nil)
        #expect(summary.name == "Spring 2027")
    }

    @Test("the full schedule runs in order from the first term to the last, filling fall and spring gaps")
    func fullSchedule() {
        let columns = [
            TimelineColumn(termCode: "202710", kind: .future, taken: [], planned: [
                PlannedCourse(code: "CIS 1210", title: nil, credits: 1)]),
            TimelineColumn(termCode: "202530", kind: .past, taken: [taken("CIS 1200")], planned: []),
            TimelineColumn(termCode: "202630", kind: .current, taken: [taken("CIS 1210")], planned: []),
        ]
        let all = DegreeTermSummary.fullSchedule(columns: columns, reviews: reviews, now: date(2026, 10))
        #expect(all.map(\.termCode) == ["202530", "202610", "202630", "202710"])
        #expect(all[1].isEmpty && all[1].kind == .past)
        #expect(all[2].kind == .current)
        #expect(DegreeTermSummary.fullSchedule(columns: [], reviews: reviews, now: date(2026, 10)).isEmpty)
        #expect(DegreeTermSummary.codes(of: all) == ["CIS 1200", "CIS 1210"])
    }

    @Test("the words: one decimal, a tilde for a mean, a dash for none")
    func words() {
        #expect(DegreeTermSummary.difficultyText(3.14) == "3.1")
        #expect(DegreeTermSummary.difficultyText(3.14, estimate: true) == "≈ 3.1")
        #expect(DegreeTermSummary.difficultyText(nil) == "–")
    }

    @Test("the sample reviews exist for the sample courses")
    func sampleReviews() {
        let index = SampleData.courseReviews()
        #expect(DegreeTermSummary.difficulty(for: "CIS 3200", in: index) != nil)
        #expect(DegreeTermSummary.difficulty(for: "CIS 1210", in: index) != nil)
    }
}

@Suite("Degree hub: three block views")
struct DegreeHubBlockViewTests {
    @Test("the switch has the three labels in order and opens on current")
    func switchOrder() throws {
        #expect(DegreeHubView.allCases.map(\.label) == ["current sem", "next sem", "full schedule"])
        let hub = try uiSource("DegreeHubPage.swift")
        #expect(hub.contains("SmoothSegmentPicker(selection: $view)"))
        #expect(hub.contains("@State private var view: DegreeHubView = .currentSem"))
    }

    @Test("current, next and the single-term page all draw the one block view")
    func oneBlock() throws {
        let hub = try uiSource("DegreeHubPage.swift")
        let block = try uiSource("DegreeTermBlock.swift")
        #expect(hub.contains("DegreeTermBlock(summary: board.current"))
        #expect(hub.contains("DegreeTermBlock(summary: board.next"))
        #expect(block.contains("DegreeTermBlock(summary: shown"))
        #expect(block.components(separatedBy: "struct DegreeTermBlock:").count == 2)
    }

    @Test("a full-schedule block pushes the term route")
    func pushesTerm() throws {
        let page = try uiSource("DegreeProgressView.swift")
        let block = try uiSource("DegreeTermBlock.swift")
        #expect(block.contains("Button { open(summary.termCode) }"))
        #expect(page.contains("openTerm: { termRoute = DegreeTermRoute(termCode: $0) }"))
        #expect(page.contains(".navigationDestination(item: $termRoute)"))
        #expect(page.contains("DegreeTermPage(termCode: term.termCode, openEdit:"))
    }

    @Test("the summaries are built outside body and nothing says section")
    func notInBody() throws {
        let hub = try uiSource("DegreeHubPage.swift")
        let block = try uiSource("DegreeTermBlock.swift")
        #expect(hub.contains(".task { reloadBoard(); state.loadDegreeSandboxIfNeeded() }"))
        let body = hub.components(separatedBy: "var body: some View").dropFirst().first?
            .components(separatedBy: "private var selected").first ?? ""
        #expect(!body.contains("degreeTermBoard("))
        #expect(!body.contains("DegreeTermSummary."))
        #expect(!(hub + block).replacingOccurrences(of: "SmoothSectionHeader", with: "").lowercased().contains("section"))
        // Course-level only: the difficulty is the cached average, no instructor field.
        #expect(!(hub + block).contains("instructor"))
    }

    @Test("difficulty is hidden without reviews and the sign-in line is kept")
    func gating() throws {
        let hub = try uiSource("DegreeHubPage.swift")
        let block = try uiSource("DegreeTermBlock.swift")
        #expect(block.contains("if showsDifficulty"))
        #expect(block.contains("courseReviewsAvailable"))
        #expect(hub.contains("CourseReviewSignInLine("))
        // 2026-12-11: no tiles on the hub any more.
        #expect(!hub.contains("ForEach(DegreeHubRoute.allCases)"))
    }

    // Added 2026-12-11 (Olisa: "the dashboard shouldn't be yellow ... no longer
    // going to be in a bubble").
    @Test("the three schedule views carry no lemon and no card around the term")
    func noLemon() throws {
        let block = try uiSource("DegreeTermBlock.swift")
        let hub = try uiSource("DegreeHubPage.swift")
        let proposal = try uiSource("DegreeProposalPage.swift")
        for source in [block, hub, proposal] {
            #expect(!source.contains("Lemon"), "a schedule view still uses lemon")
            #expect(!source.contains("lemon"))
        }
        // The flat term has no fill or outline of its own; the small blocks
        // are the card fill with a hairline.
        let flat = block.components(separatedBy: "struct DegreeFullSchedule").first ?? ""
        #expect(!flat.contains(".background("))
        #expect(!flat.contains(".overlay {\n            RoundedRectangle"))
        let full = block.components(separatedBy: "struct DegreeFullSchedule").dropFirst().first?
            .components(separatedBy: "struct DegreeEditButton").first ?? ""
        #expect(full.contains("Color.v2Card"))
        #expect(full.contains("Color.smoothRule"))
        #expect(full.contains("Color.smoothInk"))
        // Hairline rules between the classes.
        #expect(flat.contains("Divider().overlay(Color.smoothRule"))
    }
}
