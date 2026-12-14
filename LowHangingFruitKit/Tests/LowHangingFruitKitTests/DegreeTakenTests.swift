import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// 2026-12-11: Marco saw degree mode suggest a class he had taken. One shared
// rule (`DegreeTaken`) now answers for every surface that offers or writes a
// class; these pin it, and pin that the server's schedule goes through it.

private func course(_ code: String, inProgress: Bool = false) -> AuditCourse {
    AuditCourse(code: code, title: "", credits: 1, termCode: nil, isInProgress: inProgress, isTransfer: false)
}

private func audit(_ courses: [AuditCourse], rules: [AuditRule] = []) -> DegreeAudit {
    DegreeAudit(
        goals: DegreeGoals(), isWhatIf: false, percentComplete: 40, degreeLabel: nil, catalogYearLabel: nil,
        blocks: [AuditBlock(id: "B", type: "MAJOR", value: "B", title: "Major", percentComplete: nil, rules: rules)],
        courses: courses, fetchedAt: Date(timeIntervalSince1970: 0))
}

private func labeled(_ id: String, _ courses: [AuditCourse], rules: [AuditRule] = []) -> DegreeLabeledAudit {
    DegreeLabeledAudit(degreeID: id, label: id, audit: audit(courses, rules: rules))
}

private func review(_ code: String, aliases: [String]) -> CourseReview {
    CourseReview(code: code, requested: code, aliases: aliases)
}

private func taken(
    _ courses: [AuditCourse] = [], history: [String: [String]] = [:], reviews: [CourseReview] = []
) -> DegreeTaken {
    var map: [String: CourseReview] = [:]
    for item in reviews { map[PCRCode.catalog(item.code)] = item }
    return DegreeTaken(audits: [labeled("d", courses)], history: history, reviews: map)
}

@Suite("Degree taken")
struct DegreeTakenTests {
    @Test("exact, case, spacing and the hyphen form")
    func exact() {
        let t = taken([course("CIS 1200")])
        #expect(t.contains("CIS 1200") && t.contains("cis1200") && t.contains("  cis   1200 ") && t.contains("CIS-1200"))
        #expect(!t.contains("CIS 1210") && !t.contains("MATH 1200"))
    }

    @Test("registered and history count, and say so")
    func registeredAndHistory() {
        let t = taken([course("CIS 2400", inProgress: true)], history: ["202610": ["MATH 1400"]])
        #expect(t.contains("CIS 2400") && t.contains("MATH 1400"))
        #expect(t.isRegisteredOnly("CIS 2400") && !t.isRegisteredOnly("MATH 1400"))
        #expect(t.drop("cis2400") == DegreeTakenDrop(code: "CIS 2400", registered: true))
    }

    @Test("a what-if audit's courses count beside the declared one")
    func whatIf() {
        let t = DegreeTaken(
            audits: [labeled("a", [course("CIS 1200")]), labeled("b", [course("PHIL 1000")])], history: [:], reviews: [:])
        #expect(t.contains("PHIL 1000") && t.contains("CIS 1200"))
    }

    @Test("a cross-listed course counts both ways through a review")
    func crossListed() {
        let r = review("NETS-1500", aliases: ["CIS-1500", "NETS-1500"])
        let one = taken([course("NETS 1500")], reviews: [r])
        #expect(one.contains("CIS 1500") && one.contains("NETS-1500"))
        let two = taken([course("CIS 1500")], reviews: [r])
        #expect(two.contains("NETS 1500"))
        #expect(!taken([course("NETS 1500")]).contains("CIS 1500"))
    }

    @Test("Penn's three-digit and four-digit numbers are one course, both ways, and nothing looser")
    func numbering() {
        #expect(taken([course("CIS 120")]).contains("CIS 1200"))
        #expect(taken([course("CIS 1200")]).contains("CIS 120"))
        #expect(!taken([course("CIS 121")]).contains("CIS 1200"))
        #expect(!taken([course("CIS 120")]).contains("MATH 1200"))
        #expect(!taken([course("CIS 1200")]).contains("CIS 12000"))
        #expect(!taken([course("CIS 120")]).contains("CIS 1201"))
        #expect(!taken([course("CIS 120A")]).contains("CIS 1200A"))
    }

    @Test("a renumbered code reaches its review aliases")
    func numberingAndAlias() {
        let r = review("NETS-1500", aliases: ["CIS-1500"])
        #expect(taken([course("CIS 150")], reviews: [r]).contains("NETS 1500"))
    }

    @Test("wildcards and empty codes are never taken")
    func wildcards() {
        let t = taken([course("MGMT @"), course("")])
        #expect(!t.contains("MGMT @") && !t.contains("") && !t.contains("MGMT 2010"))
    }

    @Test("empty reviews still give exact and numbering")
    func emptyReviews() {
        let t = DegreeTaken(audits: [labeled("d", [course("CIS 120")])], history: [:], reviews: [:])
        #expect(t.contains("CIS 120") && t.contains("CIS 1200"))
        #expect(!DegreeTaken.empty.contains("CIS 120"))
    }

    // MARK: Note

    @Test("the left-out line, singular, plural, registered and mixed")
    func note() {
        let a = DegreeTakenDrop(code: "CIS 1200", registered: false)
        let b = DegreeTakenDrop(code: "MATH 1400", registered: false)
        let r = DegreeTakenDrop(code: "CIS 2400", registered: true)
        #expect(DegreeAdvisor.leftOutNote([]) == nil)
        #expect(DegreeAdvisor.leftOutNote([a]) == "left out CIS 1200 · you've taken it")
        #expect(DegreeAdvisor.leftOutNote([a, b, a]) == "left out CIS 1200, MATH 1400 · you've taken them")
        #expect(DegreeAdvisor.leftOutNote([r]) == "left out CIS 2400 · you're registered")
        #expect(DegreeAdvisor.leftOutNote([a, r]) == "left out CIS 1200, CIS 2400 · already on your record")
    }

    // MARK: Suggestions

    @Test("the add sheet's list leaves out a cross-listed taken course")
    func suggestionsLeaveOut() {
        let rule = AuditRule(
            id: "r", label: "elective", ruleType: "Subset", percentComplete: nil, status: .open,
            needCourses: 1, needCredits: nil, appliedCount: nil, appliedCredits: nil, applied: [],
            advice: [AdviceCourse(code: "CIS 1500", title: "x", credits: 1), AdviceCourse(code: "CIS 3000", title: "y", credits: 1)],
            adviceText: nil, children: [])
        let entry = labeled("d", [course("NETS 1500")], rules: [rule])
        let plain = DegreeContribution.suggestions(plan: .empty, audits: [entry], history: [:])
        #expect(plain.contains { $0.course.code == "CIS 1500" })
        let withReview = DegreeContribution.suggestions(
            plan: .empty, audits: [entry], history: [:],
            reviews: ["NETS 1500": review("NETS-1500", aliases: ["CIS-1500"])])
        #expect(!withReview.contains { $0.course.code == "CIS 1500" })
        #expect(withReview.contains { $0.course.code == "CIS 3000" })
    }

    // MARK: The gates

    private func engineCourse(_ code: String) -> DegreeEngineCourse {
        DegreeEngineCourse(code: code, title: "t \(code)", credits: 1, countsToward: [], approval: "automatic")
    }

    private func schedule(_ codes: [String]) -> DegreeEnginePlan {
        DegreeEnginePlan(
            remainingCredits: 10, remainingCreditsWithoutOverlap: 12, scenarios: [], chosen: "",
            schedule: [DegreeEngineTerm(term: "202710", credits: 3, courses: codes.map(engineCourse))])
    }

    @Test("the engine's schedule drops taken, cross-listed and registered courses and reports them")
    func enginePlanGate() {
        let record = taken(
            [course("CIS 1200"), course("NETS 1500"), course("MATH 2400", inProgress: true)],
            reviews: [review("NETS-1500", aliases: ["CIS-1500"])])
        let existing = DegreePlan(terms: [PlannedTerm(termCode: "202630")])
        let out = DegreeAdvisor.applyEnginePlan(
            schedule(["CIS 1200", "CIS 1500", "MATH 2400", "CIS 3000"]), to: existing,
            currentTerm: "202630", taken: record)
        #expect(out.plan.terms.last?.courses.map(\.code) == ["CIS 3000"])
        #expect(out.leftOut.map(\.code) == ["CIS 1200", "CIS 1500", "MATH 2400"])
        #expect(out.leftOut.map(\.registered) == [false, false, true])
        #expect(out.skipped == 0)
    }

    @Test("a clean schedule is identical with and without the gate")
    func gateIsNoOpWhenClean() {
        let existing = DegreePlan(terms: [PlannedTerm(termCode: "202630")])
        let plan = schedule(["CIS 3000", "MATH 3000"])
        let record = taken([course("CIS 1200")])
        let a = DegreeAdvisor.applyEnginePlan(plan, to: existing, currentTerm: "202630", now: Date(timeIntervalSince1970: 0))
        let b = DegreeAdvisor.applyEnginePlan(
            plan, to: existing, currentTerm: "202630", now: Date(timeIntervalSince1970: 0), taken: record)
        #expect(a == b && b.leftOut.isEmpty)
    }

    @Test("a schedule the gate empties changes nothing")
    func gateEmpties() {
        let existing = DegreePlan(terms: [PlannedTerm(termCode: "202710", courses: [PlannedCourse(code: "KEEP 1000", title: nil, credits: 1)])])
        let out = DegreeAdvisor.applyEnginePlan(
            schedule(["CIS 1200"]), to: existing, currentTerm: "202630", taken: taken([course("CIS 1200")]))
        #expect(out.plan == existing && out.leftOut.count == 1)
    }

    @Test("the actions path drops an alias-taken add and does not count it as skipped")
    func actionsGate() {
        let terms = [DegreeAdvisorTerm(code: "202710", label: "spring 2027")]
        let brief = DegreeAdvisorBrief(
            context: "c", terms: terms,
            addable: ["CIS 1500": AdviceCourse(code: "CIS 1500", title: "T", credits: 1)])
        let record = taken([course("NETS 1500")], reviews: [review("NETS-1500", aliases: ["CIS-1500"])])
        let start = DegreePlan(terms: [PlannedTerm(termCode: "202710")])
        let act = DegreeAdvisorAction(op: .add, code: "CIS 1500", term: "202710", toTerm: nil)
        let out = DegreeAdvisor.apply([act], to: start, brief: brief, taken: record)
        #expect(out.plan == start && out.skipped == 0 && out.leftOut.map(\.code) == ["CIS 1500"])
        let open = DegreeAdvisor.apply([act], to: start, brief: brief)
        #expect(open.applied.count == 1)
    }

    @Test("a proposal made through the gate never holds a taken class as new")
    func proposalNeverNew() {
        let existing = DegreePlan(terms: [PlannedTerm(termCode: "202630")])
        let out = DegreeAdvisor.applyEnginePlan(
            schedule(["CIS 1200", "PHIL 1000"]), to: existing, currentTerm: "202630",
            taken: taken([course("CIS 1200")]))
        let proposal = DegreeProposal(program: "p", plan: out.plan, baseline: existing, audits: [])
        #expect(proposal.newCodes == ["PHIL 1000"])
    }

    // MARK: Wiring

    private func source(_ relative: String) throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return try String(contentsOf: url.appendingPathComponent(relative), encoding: .utf8)
    }

    @Test("every call that writes server output into a plan passes the taken record")
    func wiring() throws {
        let advisor = try source("Sources/LowHangingFruitUI/AppState+DegreeAdvisor.swift")
        #expect(advisor.contains("standIns: DegreePlanStandIn.standIns(from: auditsUsed), taken: takenRecord)"))
        #expect(advisor.contains("brief: currentBrief, taken: takenRecord)"))
        #expect(advisor.contains("DegreeAdvisor.leftOutNote(leftOut)"))
        let ui = try FileManager.default.contentsOfDirectory(
            atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Sources/LowHangingFruitUI").path)
        var calls = 0
        for name in ui where name.hasSuffix(".swift") {
            let text = try source("Sources/LowHangingFruitUI/\(name)")
            for marker in ["DegreeAdvisor.applyEnginePlan(", "DegreeAdvisor.apply("] {
                calls += text.components(separatedBy: marker).count - 1
            }
        }
        #expect(calls == 2, "a new path writing server output into a plan must pass `taken:` and be listed here")
    }

    @Test("the brief's addable list and document go through the gate (2026-12-13; was: exact codes only)")
    func requestUntouched() throws {
        let advisor = try source("Sources/LowHangingFruitKit/Degree/DegreeAdvisor.swift")
        #expect(advisor.contains("for course in entry.audit.courses { taken.insert(DegreePlanMath.normalizedCode(course.code)) }"))
        #expect(advisor.contains("taken gate: DegreeTaken? = nil"))
        #expect(advisor.contains("gate.contains(option.code)"))
    }
}
