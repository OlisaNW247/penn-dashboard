#if DEBUG
import Foundation
import LowHangingFruitKit

/// Stored data for looking at the exam-weeks strip without a Canvas session
/// (2026-12-31, Olisa: "find a way to internally test this feature").
///
/// `-LHFDemoData -LHFExamWeeksHarness <scenario>` opens the real Calendar
/// page with one of these strips in place of the one computed from the
/// dashboard. Each scenario fixes its own "today", so a screenshot taken in
/// December can show a week in February as this week. Every course and exam
/// here is invented. Nothing is persisted and no calendar is touched.
enum ExamWeeksHarness {
    static let argument = "-LHFExamWeeksHarness"
    static let darkArgument = "-LHFExamWeeksDark"

    static let scenarios = ["empty", "typical", "finals", "crowded", "late", "otherschool", "everyweek"]

    static func strip(arguments: [String]) -> ExamWeeks.Strip? {
        guard let index = arguments.firstIndex(of: argument) else { return nil }
        let name = arguments.indices.contains(index + 1) ? arguments[index + 1] : "typical"
        return strip(named: name) ?? strip(named: "typical")
    }

    static func strip(named name: String) -> ExamWeeks.Strip? {
        let spring = PennTermDates.terms.first { $0.termCode == "202710" }
        let fall = PennTermDates.terms.first { $0.termCode == "202630" }
        func exam(_ course: String, _ title: String, _ day: String) -> ExamWeeks.Exam {
            .init(course: course, title: title, day: day)
        }
        let typical = [
            exam("CIS 2400", "Midterm 1", "2027-02-22"), exam("MATH 2400", "Exam 2", "2027-02-24"),
            exam("ACCT 1010", "Midterm", "2027-02-25"), exam("LGST 1010", "Quiz 1", "2027-02-10"),
            exam("ACCT 1010", "Midterm 2", "2027-03-23"), exam("LGST 1010", "Midterm", "2027-03-25"),
            exam("CIS 2400", "Midterm 2", "2027-04-05"), exam("MATH 2400", "Exam 3", "2027-04-07"),
            exam("LGST 1010", "Quiz 2", "2027-04-08"), exam("CIS 2400", "Final Exam", "2027-05-10"),
            exam("MATH 2400", "Final Exam", "2027-05-12"),
        ]
        switch name {
        case "empty":
            return ExamWeeks.strip(exams: [], term: spring, today: "2026-12-31")
        case "typical":
            return ExamWeeks.strip(exams: typical, term: spring, today: "2027-02-03")
        case "late":
            return ExamWeeks.strip(exams: typical, term: spring, today: "2027-04-28")
        case "finals":
            return ExamWeeks.strip(exams: [
                exam("PHYS 0151", "Midterm 1", "2026-10-06"), exam("CIS 1600", "Midterm 1", "2026-10-08"),
                exam("PHYS 0151", "Midterm 2", "2026-11-10"),
                exam("CIS 1600", "Final Exam", "2026-12-10"), exam("PHYS 0151", "Final Exam", "2026-12-11"),
                exam("ECON 0100", "Final Exam", "2026-12-14"), exam("WRIT 0020", "Final Portfolio Exam", "2026-12-15"),
            ], term: fall, today: "2026-12-01")
        case "crowded":
            return ExamWeeks.strip(exams: [
                exam("CIS 2400", "Midterm 1", "2027-02-22"), exam("MATH 2400", "Exam 2", "2027-02-22"),
                exam("ACCT 1010", "Midterm Examination: Chapters 1 through 9, bring a calculator", "2027-02-23"),
                exam("Operations, Information and Decisions 1010", "Midterm", "2027-02-24"),
                exam("LGST 1010", "Midterm", "2027-02-25"), exam("STAT 4310", "Exam 1", "2027-02-26"),
                exam("FNCE 1000", "Quiz 3", "2027-02-28"),
            ], term: spring, today: "2027-02-22")
        case "otherschool":
            return ExamWeeks.strip(exams: [
                exam("BIO 101", "Exam 1", "2027-01-12"), exam("CHEM 110", "Exam 1", "2027-01-14"),
                exam("BIO 101", "Exam 2", "2027-02-16"),
            ], term: nil, today: "2026-12-31")
        case "everyweek":
            // Stress: an exam count that climbs through every level, in
            // every week of the term.
            let base = ExamWeeks.strip(exams: [], term: spring, today: "2027-01-20")
            var exams: [ExamWeeks.Exam] = []
            for (index, week) in base.weeks.enumerated() {
                for n in 0..<(index % 5) {
                    exams.append(exam("TEST \(1000 + n)", "Exam \(index + 1)", CalendarDay.adding(days: n, to: week.startDay) ?? week.startDay))
                }
            }
            return ExamWeeks.strip(exams: exams, term: spring, today: "2027-01-20")
        default:
            return nil
        }
    }
}
#endif
