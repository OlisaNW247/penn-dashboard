import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// Olisa, 2026-12-12: "I want the page to be less cluttered and a lot more
// minimalist ... instead of 'registered' versus 'planned' written out, I want a
// more discreet visual way of showing this." The pure rules are Kit; the
// wiring is pinned in the source, the way the other degree suites do.

private func source(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func row(_ code: String, _ credits: Double?, _ state: DegreeTermRow.State = .registered,
                 difficulty: Double? = nil) -> DegreeTermRow {
    DegreeTermRow(code: code, title: code.lowercased(), credits: credits, state: state, difficulty: difficulty)
}

private func term(_ code: String, _ kind: TimelineColumn.Kind, _ rows: [DegreeTermRow]) -> DegreeTermSummary {
    DegreeTermSummary(termCode: code, kind: kind, rows: rows)
}

@Suite("Degree declutter: the pure rules")
struct DegreeDeclutterRuleTests {
    @Test("the cu column shows only when some known figure is not 1")
    func cuVaries() {
        #expect(!term("202710", .future, [row("A 1", 1), row("B 1", 1)]).showsCreditColumn)
        #expect(!term("202710", .future, [row("A 1", 1), row("B 1", nil)]).showsCreditColumn)
        #expect(!term("202710", .future, []).showsCreditColumn)
        #expect(term("202710", .future, [row("A 1", 1), row("B 1", 0.5)]).showsCreditColumn)
        #expect(term("202710", .future, [row("A 1", 2)]).showsCreditColumn)
    }

    @Test("a row prints its cu only when it is not 1")
    func rowText() {
        #expect(DegreeTermSummary.rowCreditsText(1) == "")
        #expect(DegreeTermSummary.rowCreditsText(nil) == "")
        #expect(DegreeTermSummary.rowCreditsText(0.5) == "0.5")
        #expect(DegreeTermSummary.rowCreditsText(2) == "2")
    }

    @Test("the header line is one line: cu, a dot, the mean; no caption, no tilde")
    func headerLine() {
        let rated = term("202710", .future, [row("A 1", 1, difficulty: 3.0), row("B 1", 2, difficulty: 3.6)])
        #expect(rated.headerLine(showsDifficulty: true) == "3 cu · 3.3")
        #expect(rated.headerLine(showsDifficulty: false) == "3 cu")
        let unrated = term("202710", .future, [row("A 1", 1)])
        #expect(unrated.headerLine(showsDifficulty: true) == "1 cu")
        #expect(term("202710", .future, []).headerLine(showsDifficulty: true) == "")
        #expect(!rated.headerLine(showsDifficulty: true).contains("≈"))
        #expect(!rated.headerLine(showsDifficulty: true).contains("avg"))
    }

    @Test("only a planned state is the lighter weight, and a planned-only term is flagged")
    func planned() {
        #expect(DegreeTermRow.State.planned.isPlanned)
        for state in [DegreeTermRow.State.taken, .now, .registered] { #expect(!state.isPlanned) }
        #expect(term("202710", .future, [row("A 1", 1, .planned)]).isPlannedOnly)
        #expect(!term("202710", .future, [row("A 1", 1, .planned), row("B 1", 1, .registered)]).isPlannedOnly)
        #expect(!term("202710", .future, []).isPlannedOnly)
        #expect(DegreeRowWeight.opacity(planned: true) == 0.6)
        #expect(DegreeRowWeight.opacity(planned: false) == 1)
    }

    @Test("past terms fold into one block with their credits summed; none folds nothing")
    func fold() {
        let all = [
            term("202530", .past, [row("A 1", 1, .taken), row("B 1", 0.5, .taken)]),
            term("202610", .past, [row("C 1", 1, .taken)]),
            term("202630", .current, [row("D 1", 1, .now)]),
            term("202710", .future, [row("E 1", 1, .planned)]),
        ]
        let fold = DegreeScheduleFold(all)
        #expect(fold.past.map(\.termCode) == ["202530", "202610"])
        #expect(fold.upcoming.map(\.termCode) == ["202630", "202710"])
        #expect(fold.pastCredits == 2.5)
        #expect(fold.pastCreditsText == "2.5 cu")
        let none = DegreeScheduleFold(Array(all.suffix(2)))
        #expect(none.past.isEmpty && none.pastCreditsText == nil && none.pastCredits == 0)
    }

    @Test("a saved card's bars: one per future term, at most 8, proportional, no numbers")
    func bars() {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let first = DegreePlanMath.firstPlanTermCode(now: now)
        var terms: [PlannedTerm] = [PlannedTerm(termCode: "200010", courses: [
            PlannedCourse(code: "OLD 1", title: nil, credits: 1)])]
        var code = first
        for index in 0..<10 {
            let credits = index == 0 ? 6.5 : 3.25
            terms.append(PlannedTerm(termCode: code, courses: [
                PlannedCourse(code: "X \(index)", title: nil, credits: credits)]))
            code = DegreePlanMath.nextTermCode(after: code) ?? code
        }
        let entry = DegreeSandboxEntry(
            name: "x", savedAt: now, plan: DegreePlan(terms: terms), baseline: .empty,
            audits: [], finishTerm: nil)
        let bars = entry.termBars(now: now)
        #expect(bars.count == 8)
        #expect(bars[0] == 1)
        #expect(bars[1] == 0.5)
    }
}

@Suite("Degree declutter: the source")
struct DegreeDeclutterSourceTests {
    @Test("no row prints a state word; VoiceOver still says it; a tap opens the title line")
    func noWordInRows() throws {
        let block = try source("DegreeTermBlock.swift")
        let rows = block.components(separatedBy: "private func rowView").dropFirst().first?
            .components(separatedBy: "private func rowLabel").first ?? ""
        let label = block.components(separatedBy: "private func rowLabel").dropFirst().first?
            .components(separatedBy: "/// The full schedule").first ?? ""
        #expect(!rows.contains("\"planned\""))
        #expect(!rows.contains("\"registered\""))
        // The word appears only in the on-demand line, one row open at a time.
        #expect(rows.contains("if isOpen {"))
        #expect(rows.contains("openRowID = isOpen ? nil : row.id"))
        #expect(rows.contains("row.state.word"))
        #expect(label.contains("row.state.word"))
        #expect(label.contains("row.title"))
        // One lighter style for a planned class, from one helper.
        #expect(rows.contains(".font(.degreeCode(15, planned: planned))"))
        #expect(rows.contains(".opacity(dim)"))
        #expect(rows.contains("DegreeRowWeight.opacity(planned: planned)"))
        // Code only on the row: the title is not drawn until opened.
        #expect(!rows.contains("lineLimit(2)\n                    }\n                }\n            }\n            Spacer"))
    }

    @Test("the term header is one line and the cu column is conditional")
    func header() throws {
        let block = try source("DegreeTermBlock.swift")
        let flat = block.components(separatedBy: "struct DegreeFullSchedule").first ?? ""
        #expect(flat.contains("DegreeCuDifficultyLine("))
        #expect(!flat.contains("DegreeAverageDifficulty"))
        #expect(flat.contains("summary.showsCreditColumn"))
        #expect(flat.contains("DegreeTermSummary.rowCreditsText(row.credits)"))
        let style = try source("DegreeTypeStyle.swift")
        #expect(!style.contains("avg difficulty"))
        #expect(!style.contains("≈"))
        #expect(style.contains("\"average difficulty \\(CourseReviewText.oneDecimal($0)), \\(DegreeDifficultyBand.band(for: $0).word)\""))
    }

    @Test("full-schedule blocks carry two facts with no label, and the finished terms fold into done")
    func fullSchedule() throws {
        let block = try source("DegreeTermBlock.swift")
        let full = block.components(separatedBy: "struct DegreeFullSchedule").dropFirst().first?
            .components(separatedBy: "struct DegreeEditButton").first ?? ""
        #expect(!full.contains("avg difficulty"))
        #expect(!full.contains("DegreeAverageDifficulty"))
        #expect(full.contains("DegreeCuDifficultyLine("))
        #expect(full.contains("\"now\""))
        #expect(full.contains("DegreeScheduleFold(summaries)"))
        #expect(full.contains("Text(\"done\")"))
        #expect(full.contains("doneOpen ? \"chevron.up\" : \"chevron.down\""))
        #expect(full.contains("if doneOpen {"))
        #expect(full.contains("summary.isPlannedOnly"))
    }

    @Test("the schedule header's two buttons, then only a small pencil under the table")
    func buttons() throws {
        let hub = try source("DegreeHubPage.swift")
        let whats = try #require(hub.range(of: "Button { open(.whatsLeft) }"))
        let sandbox = try #require(hub.range(of: "sandboxButton\n"))
        #expect(whats.lowerBound < sandbox.lowerBound)
        #expect(hub.contains("private var editRow: some View"))
        #expect(!hub.contains("linksRow"))
    }

    @Test("every schedule file still carries no lemon")
    func stillNoLemon() throws {
        for name in ["DegreeTermBlock.swift", "DegreeHubPage.swift", "DegreeProposalPage.swift"] {
            let text = try source(name)
            #expect(!text.contains("emon"), "\(name) names lemon")
        }
    }
}
