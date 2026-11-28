import Foundation
import Testing
@testable import LowHangingFruitKit

/// What the tree and the on-device answerer say about a final exam:
/// all-day entries are days, not 11:59 pm deadlines; "when is my final"
/// answers with finals; an exam question admits posts about the exam; and
/// "finals week" finds a post that never says "final exam".
@Suite("Finals in ask")
struct FinalsAskTests {

    private static let ny = TimeZone(identifier: "America/New_York")!
    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = ny
        return c
    }
    private static func date(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0, _ s: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: min, second: s))!
    }

    // MARK: 5a. the context document

    @Test("an all-day item renders as its local day with (all day); a real 11:59 pm deadline keeps its time")
    func contextDocumentAllDay() {
        let work = [
            AssistantContextDocument.WorkFacts(
                course: "CHEM 101", title: "Final Exam", due: Self.date(12, 15, 23, 59, 59),
                isCompleted: false, nothingToSubmit: true, source: "announcement"),
            AssistantContextDocument.WorkFacts(
                course: "CHEM 101", title: "Problem set 9", due: Self.date(12, 15, 23, 59, 0),
                isCompleted: false, nothingToSubmit: false, source: "canvas"),
        ]
        let text = AssistantContextDocument.build(courses: [], work: work, announcements: [], timeZone: Self.ny)
        #expect(text.contains("CHEM 101 | Final Exam | due 2026-12-15 (all day) | nothing to submit | announcement"))
        #expect(text.contains("due 2026-12-15T23:59:00-05:00"))
        #expect(!text.contains("23:59:59"))
        let again = AssistantContextDocument.build(courses: [], work: work.reversed(), announcements: [], timeZone: Self.ny)
        #expect(text == again)
    }

    // MARK: 5b. on-device answers

    private func answer(_ question: String, items: [WorkItem]) -> AssistantAnswer {
        let context = AskKnowledgeContext(
            now: Self.date(11, 28, 12), calendar: Self.calendar, items: items, knowledge: CourseKnowledgeBase())
        return ClassQuestionAnswerer(context: context).answer(question)
    }

    private func exam(_ id: String, _ course: String, _ title: String, due: Date) -> WorkItem {
        WorkItem(id: id, course: course, title: title, kind: .event, dueAt: due, url: nil, isCompleted: false)
    }

    @Test("workKind reads a question about the final alone as .final")
    func workKind() {
        #expect(QuestionParser.workKind(in: "when is my final") == .final)
        #expect(QuestionParser.workKind(in: "when are finals") == .final)
        #expect(QuestionParser.workKind(in: "when is the cis final exam") == .final)
        #expect(QuestionParser.workKind(in: "when is my midterm") == .exam)
        #expect(QuestionParser.workKind(in: "when is the midterm and the final") == .exam)
        #expect(QuestionParser.workKind(in: "when is the final project due") == .exam)
    }

    @Test("when is my final prefers finals over an earlier midterm, and an all-day final is not at 11:59 PM")
    func finalBeatsMidterm() {
        let items = [
            exam("m", "CHEM 101", "Midterm 2", due: Self.date(12, 2, 19, 0)),
            exam("f", "CHEM 101", "Final Exam", due: Self.date(12, 15, 23, 59, 59)),
        ]
        let text = answer("when is my final", items: items).text
        #expect(text.contains("Final Exam"))
        #expect(!text.contains("Midterm"))
        #expect(text.contains("(all day)"))
        #expect(!text.contains("11:59"))
    }

    @Test("a final is scoped to the named course")
    func finalScopedToCourse() {
        let items = [
            exam("a", "CHEM 101", "Final Exam", due: Self.date(12, 10, 9)),
            exam("b", "PHYS 151", "Final Exam", due: Self.date(12, 12, 9)),
        ]
        let text = answer("when is my phys 151 final", items: items).text
        #expect(text.contains("PHYS 151"))
        #expect(!text.contains("CHEM 101"))
    }

    @Test("a midterm question still answers the soonest exam of any kind")
    func midtermQuestionUnchanged() {
        let items = [
            exam("m", "CHEM 101", "Midterm 2", due: Self.date(12, 2, 19, 0)),
            exam("f", "CHEM 101", "Final Exam", due: Self.date(12, 15, 23, 59, 59)),
        ]
        #expect(answer("when is my midterm", items: items).text.contains("Midterm 2"))
    }

    // MARK: 5c. the policy door

    private func hit(_ id: String, kind: CourseDocument.Kind, text: String) -> SearchHit {
        let doc = CourseDocument(
            courseID: "1", course: "CHEM 101", kind: kind, sourceID: id, title: id, url: nil, text: text)
        return SearchHit(passage: Passage(documentID: doc.id, ordinal: 0, text: text), document: doc, score: 1)
    }

    @Test("an exam question admits a post that speaks of the exam without a policy word")
    func examQuestionAdmitsExamPosts() {
        let post = hit("p", kind: .ed, text: "Our test on the 15th has a new room: DRLB A1.")
        let syllabus = hit("s", kind: .syllabus, text: "Grading policy.")
        #expect(post.document.text.lowercased().contains("test"))
        let withExam = AskExcerptBudget.policySelection([post, syllabus], limit: 8, question: "where is the final")
        #expect(withExam.contains { $0.document.sourceID == "p" })
        let without = AskExcerptBudget.policySelection([post, syllabus], limit: 8, question: "what is the zoom link")
        #expect(!without.contains { $0.document.sourceID == "p" })
        let noQuestion = AskExcerptBudget.policySelection([post, syllabus], limit: 8)
        #expect(!noQuestion.contains { $0.document.sourceID == "p" })
    }

    // MARK: 5d. expansion

    @Test("finals week reaches the final-exam words, and a midterm question does not reach finals")
    func expansion() {
        let finals = QueryExpansion.weightedTerms(for: "when is finals week").map(\.term)
        for word in TextTokenizer.tokens("final examination") { #expect(finals.contains(word)) }
        let midterm = QueryExpansion.weightedTerms(for: "when is the midterm").map(\.term)
        #expect(!midterm.contains("final"))
        let exam = QueryExpansion.weightedTerms(for: "exam").map(\.term)
        #expect(!exam.contains("final"))
    }
}
