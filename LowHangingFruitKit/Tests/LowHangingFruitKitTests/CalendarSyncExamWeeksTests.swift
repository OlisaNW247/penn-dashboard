import Foundation
import Testing
@testable import LowHangingFruitKit

@Suite("CalendarSync exam weeks")
struct CalendarSyncExamWeeksTests {
    private let spring = CalendarEventBuilder.TermDates(
        firstClassDay: "2027-01-20", lastClassDay: "2027-05-04", skippedDays: [], termCode: "202710")

    private func exam(_ course: String, _ day: String) -> ExamWeeks.Exam {
        .init(course: course, title: "Midterm 1", day: day)
    }

    @Test("two exams is busy, three or more is heavy")
    func levels() {
        #expect(ExamWeeks.level(count: 0) == .none)
        #expect(ExamWeeks.level(count: 1) == .one)
        #expect(ExamWeeks.level(count: 2) == .busy)
        #expect(ExamWeeks.level(count: 3) == .heavy)
        #expect(ExamWeeks.level(count: 7) == .heavy)
    }

    @Test("a term's strip runs from its first week through finals, in Monday weeks")
    func termWeeks() {
        let strip = ExamWeeks.strip(exams: [], term: spring, today: "2026-12-19")
        #expect(strip.title == "spring 2027")
        #expect(strip.weeks.first?.startDay == "2027-01-18")
        // May 4 plus ten days is May 14, whose Monday is May 10.
        #expect(strip.weeks.last?.startDay == "2027-05-10")
        #expect(strip.weeks.count == 17)
        #expect(strip.weeks.allSatisfy { !$0.isPast && !$0.isCurrent })
        #expect(strip.summary == "no exams found yet")
        #expect(strip.suggestedWeekID == nil)
    }

    @Test("exams land in their own week, Sunday with the Monday before it")
    func buckets() {
        let exams = [exam("CIS 2400", "2027-02-22"), exam("MATH 2400", "2027-02-24"),
                     exam("ACCT 1010", "2027-02-28"), exam("LGST 1010", "2027-03-01"),
                     exam("OUT 1000", "2028-01-01")]
        let strip = ExamWeeks.strip(exams: exams, term: spring, today: "2027-02-01")
        let heavy = strip.weeks.first { $0.startDay == "2027-02-22" }
        #expect(heavy?.exams.map(\.course) == ["CIS 2400", "MATH 2400", "ACCT 1010"])
        #expect(heavy?.level == .heavy)
        #expect(heavy?.rangeLabel == "feb 22 – 28")
        #expect(heavy?.countLabel == "3 exams")
        #expect(strip.weeks.first { $0.startDay == "2027-03-01" }?.level == .one)
        #expect(strip.weeks.flatMap(\.exams).count == 4)
        #expect(strip.summary == "1 heavy week ahead")
        #expect(strip.suggestedWeekID == "2027-02-22")
        #expect(strip.weeks.first { $0.isCurrent }?.startDay == "2027-02-01")
        #expect(strip.weeks.first?.isPast == true)
    }

    @Test("a heavy week behind you is not counted as ahead")
    func pastHeavy() {
        let exams = [exam("A 1", "2027-02-22"), exam("B 1", "2027-02-23"), exam("C 1", "2027-02-24"),
                     exam("D 1", "2027-04-05"), exam("E 1", "2027-04-06")]
        let strip = ExamWeeks.strip(exams: exams, term: spring, today: "2027-03-15")
        #expect(strip.heavyAhead == 0)
        #expect(strip.summary == "1 busy week ahead")
        #expect(strip.suggestedWeekID == "2027-04-05")
    }

    @Test("the term shown is the first whose finals have not ended")
    func termChoice() {
        #expect(ExamWeeks.term(in: PennTermDates.terms, today: "2026-12-17")?.termCode == "202630")
        #expect(ExamWeeks.term(in: PennTermDates.terms, today: "2026-12-19")?.termCode == "202710")
        #expect(ExamWeeks.term(in: PennTermDates.terms, today: "2027-05-14")?.termCode == "202710")
        #expect(ExamWeeks.term(in: PennTermDates.terms, today: "2027-05-15")?.termCode == "202730")
        #expect(ExamWeeks.term(in: PennTermDates.terms, today: "2030-01-01") == nil)
    }

    @Test("with no term the strip is the next sixteen weeks from this Monday")
    func fallback() {
        let strip = ExamWeeks.strip(exams: [exam("X 1", "2026-12-21")], term: nil, today: "2026-12-19")
        #expect(strip.title == "next 16 weeks")
        #expect(strip.weeks.count == 16)
        #expect(strip.weeks.first?.startDay == "2026-12-14")
        #expect(strip.weeks.first?.isCurrent == true)
        #expect(strip.weeks[1].exams.count == 1)
        #expect(strip.summary == "no heavy weeks ahead")
    }

    @Test("labels")
    func labels() {
        #expect(ExamWeeks.dayLabel("2027-02-22") == "mon feb 22")
        #expect(ExamWeeks.dayLabel("2027-02-28") == "sun feb 28")
        let week = ExamWeeks.Week(startDay: "2027-03-29", exams: [], isPast: false, isCurrent: false)
        #expect(week.rangeLabel == "mar 29 – apr 4")
        #expect(week.countLabel == "no exams")
        #expect(ExamWeeks.termName(.init(firstClassDay: "2026-08-25", lastClassDay: "2026-12-07", skippedDays: [], termCode: "202630")) == "fall 2026")
    }
}
