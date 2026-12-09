import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

@Suite("Stair first term")
struct StairFirstTermTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    /// `n` made-up course codes, distinct per term.
    private func courses(_ term: String, _ n: Int) -> [String] {
        (0..<n).map { "AAAA \(term.suffix(4))\($0)" }
    }

    private func history(_ spec: [(String, Int)]) -> [String: [String]] {
        Dictionary(uniqueKeysWithValues: spec.map { ($0.0, courses($0.0, $0.1)) })
    }

    // Credit filed under spring 2023, enrolled fall 2024 (the 2026-12-08 phone).
    private var bug: [String: [String]] {
        history([("202310", 1), ("202430", 4), ("202510", 5), ("202530", 4),
                 ("202610", 5), ("202620", 1), ("202630", 4)])
    }

    private func first(_ h: [String: [String]], _ catalog: String?) -> String? {
        StairPosition.firstTerm(history: h, catalogTermCode: catalog).map(DegreePlanMath.termCode(of:))
    }

    @Test("the bug shape with the catalog term reads step 5 of 8, goal spring 2028")
    func bugWithCatalog() {
        let p = StairPosition.make(history: bug, catalogTermCode: "202430", targetTermCode: nil,
                                   now: date(2026, 12, 8), calendar: cal)
        #expect(p == StairPosition(current: 5, total: 8, goalTermCode: "202810"))
    }

    @Test("the bug shape with no catalog term still starts at fall 2024 (rule B)")
    func bugWithoutCatalog() {
        #expect(first(bug, nil) == "202430")
    }

    @Test("with no early term the catalog term changes nothing")
    func noEarlyTerm() {
        let h = history([("202430", 4), ("202510", 4), ("202530", 4)])
        #expect(first(h, nil) == "202430")
        #expect(first(h, "202430") == "202430")
        #expect(first(h, "202430") == first(h, nil))
    }

    @Test("a catalog term later than the real start does not move the start")
    func catalogLater() {
        let h = history([("202430", 4), ("202510", 4), ("202530", 4), ("202610", 4)])
        #expect(first(h, "202610") == "202430")
    }

    @Test("one full term directly before the catalog term is credit, not a semester")
    func oneFullTermBefore() {
        let h = history([("202410", 5), ("202430", 4), ("202510", 4)])
        #expect(first(h, "202430") == "202430")
    }

    @Test("two full consecutive terms before the catalog term are kept")
    func chainKept() {
        let h = history([("202330", 4), ("202410", 4), ("202430", 4), ("202510", 4)])
        #expect(first(h, "202430") == "202330")
        // A light term breaks the chain.
        let broken = history([("202330", 2), ("202410", 4), ("202430", 4)])
        #expect(first(broken, "202430") == "202430")
    }

    @Test("light terms directly before the catalog term are dropped")
    func lightBefore() {
        let h = history([("202330", 1), ("202410", 2), ("202430", 4), ("202510", 4)])
        #expect(first(h, "202430") == "202430")
    }

    @Test("a summer or malformed catalog term")
    func odd() {
        #expect(first(bug, "202420") == "202430")
        for bad in ["2024", "", "20243", "2024A"] as [String] {
            #expect(first(bug, bad) == "202430")
        }
    }

    @Test("a catalog term later than every enrolled term falls back to rule B")
    func catalogBeyond() {
        #expect(first(bug, "203010") == "202430")
    }

    @Test("rule B keeps a light first term followed directly, and a lone term")
    func ruleBKeeps() {
        let h = history([("202430", 2), ("202510", 4)])
        #expect(first(h, nil) == "202430")
        #expect(first(history([("202430", 1)]), nil) == "202430")
        #expect(StairPosition.firstTerm(history: [:], catalogTermCode: nil) == nil)
        #expect(StairPosition.firstTerm(history: ["202430": []], catalogTermCode: "202430") == nil)
    }

    @Test("a light term after the anchor still counts")
    func lightAfter() {
        let h = history([("202430", 4), ("202510", 4), ("202530", 4), ("202610", 1)])
        #expect(first(h, "202430") == "202430")
        let p = StairPosition.make(history: h, catalogTermCode: "202430", targetTermCode: nil,
                                   now: date(2026, 3, 1), calendar: cal)
        #expect(p?.current == 4)
    }

    @Test("a leave after the anchor still counts as steps (known limit: the walk is by calendar)")
    func leave() {
        let h = history([("202430", 4), ("202510", 4), ("202630", 4)])
        let p = StairPosition.make(history: h, catalogTermCode: "202430", targetTermCode: nil,
                                   now: date(2026, 12, 8), calendar: cal)
        #expect(p == StairPosition(current: 5, total: 8, goalTermCode: "202810"))
    }

    @Test("the catalog term of several degrees is the earliest that parses")
    func catalogHelper() {
        #expect(StairPosition.catalogTermCode(degreeCatalogTerms: ["202530", "202430", nil], auditLabel: nil) == "202430")
        #expect(StairPosition.catalogTermCode(degreeCatalogTerms: ["junk", nil, "202510"], auditLabel: "202430") == "202510")
        #expect(StairPosition.catalogTermCode(degreeCatalogTerms: [nil, "2024"], auditLabel: "202430") == "202430")
        #expect(StairPosition.catalogTermCode(degreeCatalogTerms: [], auditLabel: "2024") == nil)
        #expect(StairPosition.catalogTermCode(degreeCatalogTerms: [], auditLabel: nil) == nil)
    }

    // MARK: FINISH

    private func finish(_ h: [String: [String]], catalog: String?) -> String {
        let audit = DegreeAudit(
            goals: DegreeGoals(), isWhatIf: false, percentComplete: 40, degreeLabel: nil,
            catalogYearLabel: nil, blocks: [], courses: [], fetchedAt: Date(timeIntervalSince1970: 0))
        return DegreeAdvisor.brief(
            audits: [DegreeLabeledAudit(degreeID: "x", label: "Deg x", audit: audit)], plan: .empty,
            history: h, catalogTermCode: catalog, now: date(2026, 12, 8), calendar: cal).context
    }

    @Test("FINISH starts at the catalog-anchored term and says why earlier terms were skipped")
    func finishSkipped() {
        let text = finish(bug, catalog: "202430")
        #expect(text.contains("expected final semester: spring 2028"))
        #expect(text.contains("(eight fall and spring semesters from fall 2024, the student's first semester at Penn; earlier terms in SEMESTERS hold credit from before enrolling; the student may say otherwise)"))
    }

    @Test("FINISH is the old line when nothing was skipped")
    func finishUnchanged() {
        let h = history([("202510", 1), ("202530", 1)])
        for catalog in [nil, "202510"] as [String?] {
            #expect(finish(h, catalog: catalog).contains(
                "expected final semester: fall 2028 (eight fall and spring semesters from spring 2025, the first in SEMESTERS; the student may say otherwise)"))
        }
    }

    // MARK: Sample data

    @Test("the sample history gives the same stair with and without the sample's catalog term")
    func sample() {
        let now = date(2026, 12, 8)
        let snapshot = SampleData.degreeSnapshot(now: now)
        let catalog = StairPosition.catalogTermCode(
            degreeCatalogTerms: snapshot.degrees.map(\.catalogTerm), auditLabel: snapshot.current?.catalogYearLabel)
        #expect(catalog == "202430")
        let with = StairPosition.make(history: snapshot.history, catalogTermCode: catalog,
                                      targetTermCode: nil, now: now, calendar: cal)
        let without = StairPosition.make(history: snapshot.history, targetTermCode: nil,
                                         now: now, calendar: cal)
        #expect(with != nil && with == without)
    }
}
