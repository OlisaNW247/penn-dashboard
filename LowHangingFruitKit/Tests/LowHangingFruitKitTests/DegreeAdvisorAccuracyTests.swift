import Foundation
import Testing
@testable import LowHangingFruitKit

// 2026-12-13: the advisor recommended classes already taken and tagged pointer
// rows as requirements. Invented students only.

@Suite("Degree advisor accuracy")
struct DegreeAdvisorAccuracyTests {
    private let now = Date(timeIntervalSince1970: 1_794_600_000)
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? .current
        return c
    }

    private func advice(_ code: String) -> AdviceCourse { AdviceCourse(code: code, title: "T", credits: 1) }
    private func took(_ code: String) -> AuditCourse {
        AuditCourse(code: code, title: "t", credits: 1, termCode: nil, isInProgress: false, isTransfer: false)
    }
    private func rule(_ id: String, label: String? = nil, _ status: RuleStatus = .open,
                      advice: [AdviceCourse] = []) -> AuditRule {
        AuditRule(id: id, label: label ?? "rule \(id)", ruleType: "Subset", percentComplete: nil, status: status,
                  needCourses: 1, needCredits: nil, appliedCount: nil, appliedCredits: nil,
                  applied: [], advice: advice, adviceText: nil, children: [])
    }
    private func audit(_ rules: [AuditRule], courses: [AuditCourse] = [], blockTitle: String = "Major") -> DegreeAudit {
        DegreeAudit(
            goals: DegreeGoals(), isWhatIf: false, percentComplete: 40, degreeLabel: nil, catalogYearLabel: nil,
            blocks: [AuditBlock(id: "B", type: "MAJOR", value: "B", title: blockTitle, percentComplete: nil, rules: rules)],
            courses: courses, fetchedAt: Date(timeIntervalSince1970: 0))
    }
    private func labeled(_ id: String, _ a: DegreeAudit) -> DegreeLabeledAudit {
        DegreeLabeledAudit(degreeID: id, label: "Deg \(id)", audit: a)
    }
    private func brief(_ audits: [DegreeLabeledAudit], history: [String: [String]] = [:],
                        gate: DegreeTaken? = nil) -> DegreeAdvisorBrief {
        DegreeAdvisor.brief(audits: audits, plan: .empty, history: history, now: now, calendar: calendar, taken: gate)
    }

    @Test("addable and the document leave out a renumbered taken course")
    func renumbered() {
        let a = labeled("d", audit([rule("r", advice: [advice("CIS 1200"), advice("CIS 2400")])],
                                   courses: [took("CIS 120")]))
        let b = brief([a])
        #expect(b.addable["CIS 1200"] == nil)
        #expect(b.addable["CIS 2400"] != nil)
        #expect(!b.context.contains("CIS 1200"))
        #expect(b.context.contains("CIS 2400"))
        // WORTH too.
        let worth = b.context.components(separatedBy: "WORTH").last ?? ""
        #expect(!worth.contains("CIS 1200"))
    }

    @Test("a cross-listed alias counts when aliases are supplied")
    func alias() {
        let a = labeled("d", audit([rule("r", advice: [advice("CIS 1500"), advice("CIS 2400")])],
                                   courses: [took("NETS 1500")]))
        let plain = brief([a])
        #expect(plain.addable["CIS 1500"] != nil)
        let review = CourseReview(code: "NETS 1500", requested: "NETS 1500", aliases: ["CIS 1500"])
        let gate = DegreeTaken(audits: [a], history: [:], reviews: ["NETS 1500": review])
        let b = brief([a], gate: gate)
        #expect(b.addable["CIS 1500"] == nil)
        #expect(!b.context.contains("CIS 1500"))
    }

    @Test("a what-if stand-in does not hide what the declared audit shows as taken")
    func standIn() {
        let declared = labeled("d", audit([], courses: [took("MATH 2400")]))
        let whatIf = labeled("d", audit([rule("r", advice: [advice("MATH 2400"), advice("STAT 4300")])]))
        let gate = DegreeTaken(audits: [whatIf] + [declared], history: [:], reviews: [:])
        let b = brief([whatIf], gate: gate)
        #expect(b.addable["MATH 2400"] == nil)
        #expect(b.addable["STAT 4300"] != nil)
        let naive = brief([whatIf])
        #expect(naive.addable["MATH 2400"] != nil)
        // WORTH excludes it with the gate.
        let worth = b.context.components(separatedBy: "WORTH").last ?? ""
        #expect(!worth.contains("MATH 2400"))
    }

    @Test("a pick of a taken alias is refused")
    func pickRefused() {
        let wordRule = rule("w", label: "Humanities", advice: [advice("HIST @")])
        let a = labeled("d", audit([wordRule], courses: [took("HIST 150")]))
        let b = brief([a])
        let tag = b.requirements.keys.first ?? "R1"
        let term = b.terms[0].code
        let act = DegreeAdvisorAction(op: .add, code: "HIST 1500", term: term, toTerm: nil, requirement: tag)
        let gate = DegreeTaken(audits: [a], history: [:], reviews: [:])
        let refused = DegreeAdvisor.apply([act], to: .empty, brief: b, taken: gate)
        #expect(refused.plan.terms.allSatisfy { $0.courses.isEmpty })
        let other = DegreeAdvisorAction(op: .add, code: "HIST 1600", term: term, toTerm: nil, requirement: tag)
        let ok = DegreeAdvisor.apply([other], to: .empty, brief: b, taken: gate)
        #expect(ok.applied.count == 1)
    }

    @Test("pointer rules versus real requirements")
    func pointerTable() {
        let pointers = [
            "Major Requirements - See Major in Computer Science",
            "General Electives - See separate block",
            "Business Fundamentals - See separate block",
            "Concentration Requirement(s) - See Concentration in Accounting (ACCT)",
            "courses", " Courses ",
        ]
        for label in pointers { #expect(DegreeAdvisor.isPointerRule(label: label), "\(label)") }
        let real = ["Engineering Ethics - See Appendix 1", "Writing Seminar", "Free Electives", "Humanities"]
        for label in real { #expect(!DegreeAdvisor.isPointerRule(label: label), "\(label)") }
        #expect(DegreeAdvisor.isPointerRule(label: "Anything", blockTitle: "Elective Coursework"))
        #expect(DegreeAdvisor.isPointerRule(label: "x", blockTitle: "Fallthrough Courses"))
        #expect(!DegreeAdvisor.isPointerRule(label: "x", blockTitle: "Major"))
    }

    @Test("pointer rules get no tag and are not in requirements or STILL NEEDED")
    func pointersUntagged() {
        let rules = [
            rule("p", label: "General Electives - See separate block"),
            rule("e", label: "Engineering Ethics - See Appendix 1"),
            rule("c", label: "courses"),
        ]
        let b = brief([labeled("d", audit(rules))])
        #expect(b.requirements.count == 1)
        #expect(b.requirements.values.first?.label == "Engineering Ethics - See Appendix 1")
        let needed = b.context.components(separatedBy: "STILL NEEDED").last?.components(separatedBy: "WORTH").first ?? ""
        #expect(!needed.contains("separate block"))
        #expect(needed.contains("Engineering Ethics"))
        #expect(!b.context.contains("] General Electives"))
    }

    @Test("empty history with applied courses says so")
    func emptyHistory() {
        let a = labeled("d", audit([rule("r")], courses: [took("CIS 1100")]))
        #expect(brief([a]).context.contains("not available (the app could not read the term-by-term record)"))
        #expect(!brief([a], history: ["202510": ["CIS 1100"]]).context.contains("not available (the app"))
        #expect(!brief([labeled("d", audit([rule("r")]))]).context.contains("not available (the app"))
    }
}
