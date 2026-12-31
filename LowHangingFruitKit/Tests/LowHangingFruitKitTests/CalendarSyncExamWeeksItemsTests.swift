import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

@Suite("CalendarSync exam weeks from dashboard items")
struct CalendarSyncExamWeeksItemsTests {
    private typealias F = CalendarSyncFixtures

    @Test("only dated exam cards count; finished ones still do, and an edited date wins")
    func picks() {
        let items = [
            F.item("a", course: "CIS 2400", title: "Midterm 1", due: F.local(2, 22, 10, year: 2027)),
            F.item("b", course: "CIS 2400", title: "Problem Set 4", due: F.local(2, 23, 10, year: 2027)),
            F.item("c", course: "MATH 2400", title: "Final Exam", due: nil),
            F.item("d", course: "ACCT 1010", title: "Midterm", due: F.local(2, 24, 10, year: 2027), done: true),
            F.item("e", course: "LGST 1010", title: "Exam 2", due: F.local(2, 25, 10, year: 2027), override: F.local(3, 4, 10, year: 2027)),
        ]
        let exams = AppState.examWeekExams(items: items, timeZone: .current)
        #expect(exams.map(\.course).sorted() == ["ACCT 1010", "CIS 2400", "LGST 1010"])
        #expect(exams.first { $0.course == "LGST 1010" }?.day == "2027-03-04")
    }

    @Test("an exam at 11:59 pm stays on its own local day, whatever the zone")
    func lateNight() {
        let zone = TimeZone(identifier: "America/New_York")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let due = calendar.date(from: DateComponents(year: 2027, month: 2, day: 28, hour: 23, minute: 59, second: 59))!
        let items = [F.item("a", title: "Midterm 1", due: due)]
        #expect(AppState.examWeekExams(items: items, timeZone: zone).first?.day == "2027-02-28")
        let strip = AppState.examWeekStrip(items: items, isPenn: true, now: calendar.date(from: DateComponents(year: 2027, month: 2, day: 1))!, timeZone: zone)
        #expect(strip.weeks.first { !$0.exams.isEmpty }?.startDay == "2027-02-22")
    }

    @Test("another school gets sixteen weeks, Penn its term; neither needs any exam")
    func schools() {
        let now = F.local(12, 31, 12)
        #expect(AppState.examWeekStrip(items: [], isPenn: false, now: now, timeZone: .current).title == "next 16 weeks")
        #expect(AppState.examWeekStrip(items: [], isPenn: true, now: now, timeZone: .current).title == "spring 2027")
    }

    @Test("every stored harness scenario builds a strip, and an unknown name falls back")
    func harness() {
        for name in ExamWeeksHarness.scenarios {
            let strip = ExamWeeksHarness.strip(named: name)
            #expect(strip != nil, "\(name)")
            #expect((strip?.weeks.count ?? 0) > 0, "\(name)")
        }
        #expect(ExamWeeksHarness.strip(arguments: ["-LHFExamWeeksHarness", "nope"]) == ExamWeeksHarness.strip(named: "typical"))
        #expect(ExamWeeksHarness.strip(arguments: ["-LHFDemoData"]) == nil)
    }
}
