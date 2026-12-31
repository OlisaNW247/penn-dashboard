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

@Suite("CalendarSync exam weeks, hostile input")
struct CalendarSyncExamWeeksHostileTests {
    private let spring = CalendarEventBuilder.TermDates(
        firstClassDay: "2027-01-20", lastClassDay: "2027-05-04", skippedDays: [], termCode: "202710")

    @Test("days that are not days are dropped, never bucketed or crashed on",
          arguments: ["", "garbage", "2027-13-01", "2027-02-30", "2027-00-10", "2027-02-00", "27-2-3", "2027/02/22",
                      "2027-02-22T10:00:00Z", "-2027-02-22", "99999999999999999999-01-01", "2027-02-2２"])
    func badDays(day: String) {
        let strip = ExamWeeks.strip(exams: [.init(course: "X 1", title: "Exam", day: day)], term: spring, today: "2027-02-01")
        #expect(strip.weeks.flatMap(\.exams).isEmpty)
        #expect(strip.weeks.count == 17)
        #expect(strip.summary == "no exams found yet")
    }

    @Test("a nonsense today still draws the term, with nothing marked current")
    func badToday() {
        let strip = ExamWeeks.strip(exams: [], term: spring, today: "not a day")
        #expect(strip.weeks.count == 17)
        #expect(strip.weeks.filter(\.isCurrent).isEmpty)
        let fallback = ExamWeeks.strip(exams: [], term: nil, today: "not a day")
        #expect(fallback.weeks.isEmpty || fallback.weeks.count == 16)
    }

    @Test("a term table entry with bad or reversed dates falls back, and a huge one is capped")
    func badTerms() {
        let reversed = CalendarEventBuilder.TermDates(firstClassDay: "2027-05-04", lastClassDay: "2027-01-20", skippedDays: [], termCode: "202710")
        #expect(ExamWeeks.strip(exams: [], term: reversed, today: "2027-02-01").weeks.count == 16)
        let junk = CalendarEventBuilder.TermDates(firstClassDay: "soon", lastClassDay: "later", skippedDays: [], termCode: nil)
        #expect(ExamWeeks.strip(exams: [], term: junk, today: "2027-02-01").title == "next 16 weeks")
        let decade = CalendarEventBuilder.TermDates(firstClassDay: "2027-01-20", lastClassDay: "2037-05-04", skippedDays: [], termCode: "202710")
        #expect(ExamWeeks.strip(exams: [], term: decade, today: "2027-02-01").weeks.count == ExamWeeks.maxWeeks)
        let noCode = CalendarEventBuilder.TermDates(firstClassDay: "2027-01-20", lastClassDay: "2027-05-04", skippedDays: [], termCode: "20271")
        #expect(ExamWeeks.strip(exams: [], term: noCode, today: "2027-02-01").title == "this term")
    }

    @Test("a thousand exams in one week is one heavy week, in a stable order")
    func flood() {
        let exams = (0..<1000).map { ExamWeeks.Exam(course: "C \($0 % 7)", title: "Exam \($0)", day: "2027-02-2\(2 + $0 % 5)") }
        let a = ExamWeeks.strip(exams: exams, term: spring, today: "2027-02-01")
        let b = ExamWeeks.strip(exams: exams.reversed(), term: spring, today: "2027-02-01")
        #expect(a == b)
        #expect(a.heavyAhead == 1)
        #expect(a.weeks.first { $0.startDay == "2027-02-22" }?.exams.count == 1000)
    }

    @Test("every week is a Monday, seven days after the one before, across the clock change")
    func mondays() {
        let strip = ExamWeeks.strip(exams: [], term: spring, today: "2027-03-14")
        for (a, b) in zip(strip.weeks, strip.weeks.dropFirst()) {
            #expect(CalendarDay.weekday(of: a.startDay) == 2)
            #expect(CalendarDay.adding(days: 7, to: a.startDay) == b.startDay)
        }
        #expect(strip.weeks.filter(\.isCurrent).map(\.startDay) == ["2027-03-08"])
    }

    @Test("today on a Sunday belongs to the week that began the Monday before; on a Monday, to its own")
    func weekEdges() {
        #expect(ExamWeeks.strip(exams: [], term: spring, today: "2027-02-28").weeks.first(where: \.isCurrent)?.startDay == "2027-02-22")
        #expect(ExamWeeks.strip(exams: [], term: spring, today: "2027-03-01").weeks.first(where: \.isCurrent)?.startDay == "2027-03-01")
    }

    @Test("month labels: one under the first week and under each week that starts a new month")
    func months() {
        let strip = ExamWeeks.strip(exams: [], term: spring, today: "2027-02-01")
        let labels = ExamWeeks.monthLabels(strip.weeks)
        #expect(labels.count == strip.weeks.count)
        #expect(labels.filter { !$0.isEmpty } == ["jan", "feb", "mar", "apr", "may"])
        #expect(labels.first == "jan")
        // Across a year end, as another school's sixteen weeks do.
        let winter = ExamWeeks.strip(exams: [], term: nil, today: "2026-12-31")
        #expect(ExamWeeks.monthLabels(winter.weeks).filter { !$0.isEmpty } == ["dec", "jan", "feb", "mar", "apr"])
    }

    @Test("month groups: every week once, in order, one group per month run, and the short day label")
    func monthGroups() {
        let strip = ExamWeeks.strip(exams: [], term: spring, today: "2027-02-01")
        let groups = ExamWeeks.monthGroups(strip.weeks)
        #expect(groups.map(\.label) == ["jan", "feb", "mar", "apr", "may"])
        #expect(groups.flatMap(\.weeks) == strip.weeks)
        #expect(groups.allSatisfy { !$0.weeks.isEmpty })
        #expect(Set(groups.map(\.id)).count == groups.count)
        let winter = ExamWeeks.strip(exams: [], term: nil, today: "2026-12-31")
        #expect(ExamWeeks.monthGroups(winter.weeks).map(\.label) == ["dec", "jan", "feb", "mar", "apr"])
        #expect(ExamWeeks.monthGroups([]).isEmpty)
        #expect(ExamWeeks.shortDayLabel("2027-03-23") == "tue 23")
        #expect(ExamWeeks.shortDayLabel("nonsense") == "nonsense")
    }

    @Test("an exam outside the strip's weeks is not drawn and not counted")
    func outside() {
        let exams = [ExamWeeks.Exam(course: "A 1", title: "Exam", day: "2027-01-17"),
                     ExamWeeks.Exam(course: "B 1", title: "Exam", day: "2027-05-17")]
        let strip = ExamWeeks.strip(exams: exams, term: spring, today: "2027-02-01")
        #expect(strip.weeks.flatMap(\.exams).isEmpty)
    }

    @Test("the summary never counts a week twice and matches the weeks drawn")
    func summaryParity() {
        for seed in 0..<200 {
            var exams: [ExamWeeks.Exam] = []
            for n in 0..<(seed % 23) {
                let offset = (seed * 31 + n * 17) % 130
                exams.append(.init(course: "C \(n % 4)", title: "Exam", day: CalendarDay.adding(days: offset, to: "2027-01-10") ?? ""))
            }
            let today = CalendarDay.adding(days: (seed * 7) % 140, to: "2027-01-01") ?? "2027-01-01"
            let strip = ExamWeeks.strip(exams: exams, term: spring, today: today)
            #expect(strip.weeks.filter(\.isCurrent).count <= 1)
            #expect(strip.heavyAhead == strip.weeks.filter { !$0.isPast && $0.exams.count >= 3 }.count)
            #expect(strip.busyAhead == strip.weeks.filter { !$0.isPast && $0.exams.count == 2 }.count)
            if let id = strip.suggestedWeekID {
                #expect(strip.weeks.contains { $0.id == id && !$0.isPast && !$0.exams.isEmpty })
            }
        }
    }
}
