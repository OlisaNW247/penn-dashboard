import Testing
import Foundation
import LowHangingFruitKit
@testable import LowHangingFruitUI

/// The calendar's day arithmetic (`CalendarDays`, 2026-12-08). Every test
/// pins its own calendar (Gregorian, New York, Sunday first, a fixed locale)
/// rather than reading the machine's, so a run on a Mac set to another zone
/// or to Monday-first weeks tests the same thing.
@Suite("Calendar days")
struct CalendarDaysTests {
    static func newYork(firstWeekday: Int = 1) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        cal.locale = Locale(identifier: "en_US_POSIX")
        cal.firstWeekday = firstWeekday
        return cal
    }

    static func instant(_ iso: String) -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)!
    }

    static func item(_ id: String, _ course: String, due: Date?, done: Bool = false) -> DashItem {
        DashItem(assignment: Assignment(source: .canvas, sourceID: id, kind: .assignment,
                                        course: course, title: id, dueAt: due, url: nil),
                 dueOverride: nil, isCompleted: done, completedAt: nil)
    }

    // MARK: Grouping by local day

    @Test("an instant is filed under the student's local day, not UTC's")
    func localDay() {
        let cal = Self.newYork()
        // 10:30 pm in New York is already the 9th in UTC.
        let lateEvening = Self.instant("2026-12-09T03:30:00Z")
        #expect(CalendarDay(lateEvening, calendar: cal) == CalendarDay(year: 2026, month: 12, day: 8))
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        #expect(CalendarDay(lateEvening, calendar: utc) == CalendarDay(year: 2026, month: 12, day: 9))
    }

    @Test("grouping keeps each day's items in the order given and files 11:59 pm on its own day")
    func groupingOrder() {
        let cal = Self.newYork()
        let items = [
            Self.item("b", "CIS 1210", due: Self.instant("2026-12-08T15:00:00Z")),   // 10 am
            Self.item("a", "ECON 1", due: Self.instant("2026-12-09T04:59:00Z")),     // 11:59 pm on the 8th
            Self.item("c", "CIS 1210", due: Self.instant("2026-12-09T15:00:00Z")),   // the 9th
        ]
        let grouped = CalendarDays.group(items, calendar: cal) { $0.due }
        let eighth = CalendarDay(year: 2026, month: 12, day: 8)
        #expect(grouped.items(on: eighth).map(\.id) == [items[0].id, items[1].id])
        #expect(grouped.items(on: CalendarDay(year: 2026, month: 12, day: 9)).map(\.id) == [items[2].id])
        #expect(grouped.days == [eighth, CalendarDay(year: 2026, month: 12, day: 9)])
        #expect(grouped.undated.isEmpty)
    }

    @Test("an edited due date moves the item to the edited day")
    func dueOverrideMovesTheItem() {
        let cal = Self.newYork()
        var item = Self.item("x", "MEAM 1010", due: Self.instant("2026-12-10T17:00:00Z"))
        item.dueOverride = Self.instant("2026-12-12T17:00:00Z")
        let grouped = CalendarDays.group([item], calendar: cal) { $0.due }
        #expect(grouped.items(on: CalendarDay(year: 2026, month: 12, day: 10)).isEmpty)
        #expect(grouped.items(on: CalendarDay(year: 2026, month: 12, day: 12)).count == 1)
    }

    // MARK: Overdue and undated

    @Test("overdue items stay on the past day they were due, and that day reads as overdue")
    func overdueStaysOnItsDay() {
        let cal = Self.newYork()
        let today = CalendarDay(year: 2026, month: 12, day: 8)
        let late = Self.item("late", "FNAR 3230", due: Self.instant("2026-12-04T22:00:00Z"))
        let grouped = CalendarDays.group([late], calendar: cal) { $0.due }
        let fourth = CalendarDay(year: 2026, month: 12, day: 4)
        #expect(grouped.items(on: fourth).count == 1)
        #expect(CalendarDays.isOverdue(fourth, today: today, openCount: 1))
        #expect(!CalendarDays.isOverdue(fourth, today: today, openCount: 0))
        #expect(!CalendarDays.isOverdue(today, today: today, openCount: 3))
        #expect(!CalendarDays.isOverdue(today.adding(days: 1, calendar: cal), today: today, openCount: 1))
    }

    @Test("an item with no due date goes to undated, never to a day")
    func undated() {
        let cal = Self.newYork()
        let items = [
            Self.item("nodate", "PHYS 0150", due: nil),
            Self.item("dated", "PHYS 0150", due: Self.instant("2026-12-08T15:00:00Z")),
            Self.item("nodate-done", "PHYS 0150", due: nil, done: true),
        ]
        let grouped = CalendarDays.group(items, calendar: cal) { $0.due }
        #expect(grouped.undated.map(\.id) == [items[0].id, items[2].id])
        #expect(grouped.byDay.values.flatMap { $0 }.map(\.id) == [items[1].id])
    }

    @Test("the class filter narrows the calendar exactly as it narrows the timeline")
    func classFilter() {
        let items = [Self.item("a", "CIS 1210", due: nil), Self.item("b", "ECON 1", due: nil)]
        #expect(CalendarMonthView.visibleItems(items, classFilter: nil).count == 2)
        #expect(CalendarMonthView.visibleItems(items, classFilter: "ECON 1").map(\.assignment.course) == ["ECON 1"])
        #expect(CalendarMonthView.visibleItems(items, classFilter: "MATH 1400").isEmpty)
    }

    // MARK: Completed items

    @Test("finished items stay on their due day and are drawn as rings after the open dots")
    func completedItems() {
        let cal = Self.newYork()
        let items = [
            Self.item("done1", "PSYC 1", due: Self.instant("2026-12-08T14:00:00Z"), done: true),
            Self.item("open", "ECON 1", due: Self.instant("2026-12-08T20:30:00Z")),
            Self.item("done2", "CIS 1210", due: Self.instant("2026-12-08T16:00:00Z"), done: true),
        ]
        let day = CalendarDays.group(items, calendar: cal) { $0.due }
            .items(on: CalendarDay(year: 2026, month: 12, day: 8))
        #expect(day.count == 3)
        let open = day.filter { !$0.isCompleted }.map(\.assignment.course)
        let marks = CalendarDays.marks(open: open, doneCount: day.filter(\.isCompleted).count)
        #expect(marks.marks == [.open(course: "ECON 1"), .done, .done])
        #expect(!marks.overflow)
    }

    @Test("a busy day shows three marks and a plus, open work first")
    func marksOverflow() {
        let full = CalendarDays.marks(open: ["A", "B"], doneCount: 3)
        #expect(full.marks == [.open(course: "A"), .open(course: "B"), .done])
        #expect(full.overflow)
        let exact = CalendarDays.marks(open: ["A", "B", "C"], doneCount: 0)
        #expect(exact.marks.count == 3)
        #expect(!exact.overflow)
        #expect(CalendarDays.marks(open: [], doneCount: 0).marks.isEmpty)
    }

    // MARK: Month boundaries

    @Test("11:59 pm on the last of the month stays in that month")
    func lastMinuteOfTheMonth() {
        let cal = Self.newYork()
        // 04:59 UTC on December 1st is 11:59 pm on November 30th in New York.
        let item = Self.item("nov", "CIS 1210", due: Self.instant("2026-12-01T04:59:00Z"))
        let grouped = CalendarDays.group([item], calendar: cal) { $0.due }
        let thirtieth = CalendarDay(year: 2026, month: 11, day: 30)
        #expect(grouped.days == [thirtieth])
        let december = CalendarDays.monthGrid(containing: CalendarDay(year: 2026, month: 12, day: 8), calendar: cal)
        #expect(!december.days.contains(thirtieth))
        #expect(CalendarDays.monthGrid(containing: thirtieth, calendar: cal).days.last == thirtieth)
    }

    @Test("december 2026 starts on a tuesday: two blanks, five weeks, 31 days")
    func decemberGrid() {
        let grid = CalendarDays.monthGrid(containing: CalendarDay(year: 2026, month: 12, day: 20), calendar: Self.newYork())
        #expect(grid.month == CalendarDay(year: 2026, month: 12, day: 1))
        #expect(grid.weeks.count == 5)
        #expect(grid.weeks.allSatisfy { $0.count == 7 })
        #expect(grid.weeks[0][0] == nil && grid.weeks[0][1] == nil)
        #expect(grid.weeks[0][2] == CalendarDay(year: 2026, month: 12, day: 1))
        #expect(grid.days.count == 31)
        #expect(grid.weeks[4].compactMap { $0 }.last == CalendarDay(year: 2026, month: 12, day: 31))
    }

    @Test("february 2026 starts on the first weekday and fills exactly four weeks")
    func februaryGrid() {
        let grid = CalendarDays.monthGrid(containing: CalendarDay(year: 2026, month: 2, day: 1), calendar: Self.newYork())
        #expect(grid.weeks.count == 4)
        #expect(grid.weeks.allSatisfy { week in week.allSatisfy { $0 != nil } })
        // With Monday-first weeks the same month needs a sixth blank column on the left.
        let monday = CalendarDays.monthGrid(containing: CalendarDay(year: 2026, month: 2, day: 1),
                                            calendar: Self.newYork(firstWeekday: 2))
        #expect(monday.weeks.count == 5)
        #expect(monday.weeks[0].prefix(6).allSatisfy { $0 == nil })
        #expect(monday.weeks[0][6] == CalendarDay(year: 2026, month: 2, day: 1))
    }

    @Test("paging months lands on the 1st, across short months and years")
    func pagingMonths() {
        let cal = Self.newYork()
        let jan31 = CalendarDay(year: 2027, month: 1, day: 31)
        #expect(CalendarDays.month(1, from: jan31, calendar: cal) == CalendarDay(year: 2027, month: 2, day: 1))
        #expect(CalendarDays.month(-1, from: jan31, calendar: cal) == CalendarDay(year: 2026, month: 12, day: 1))
        #expect(CalendarDays.month(1, from: CalendarDay(year: 2026, month: 12, day: 8), calendar: cal)
                == CalendarDay(year: 2027, month: 1, day: 1))
        #expect(CalendarDays.month(0, from: jan31, calendar: cal) == CalendarDay(year: 2027, month: 1, day: 1))
    }

    // MARK: Daylight saving

    @Test("spring forward: a 23-hour day still holds its own midnight-ish and late items")
    func springForward() {
        let cal = Self.newYork()
        let eighth = CalendarDay(year: 2026, month: 3, day: 8)
        let items = [
            Self.item("early", "CIS 1210", due: Self.instant("2026-03-08T05:30:00Z")),  // 00:30 EST
            Self.item("late", "CIS 1210", due: Self.instant("2026-03-09T03:30:00Z")),   // 23:30 EDT
        ]
        let grouped = CalendarDays.group(items, calendar: cal) { $0.due }
        #expect(grouped.days == [eighth])
        #expect(grouped.items(on: eighth).count == 2)
        let start8 = eighth.start(in: cal)!, start9 = eighth.adding(days: 1, calendar: cal).start(in: cal)!
        #expect(start9.timeIntervalSince(start8) == 23 * 3_600)
        #expect(CalendarDay(year: 2026, month: 3, day: 7).adding(days: 1, calendar: cal) == eighth)
        #expect(eighth.adding(days: 1, calendar: cal) == CalendarDay(year: 2026, month: 3, day: 9))
    }

    @Test("fall back: both 1:30 ams of a 25-hour day are the same day")
    func fallBack() {
        let cal = Self.newYork()
        let first = CalendarDay(year: 2026, month: 11, day: 1)
        let items = [
            Self.item("edt", "ECON 1", due: Self.instant("2026-11-01T05:30:00Z")),  // 1:30 EDT
            Self.item("est", "ECON 1", due: Self.instant("2026-11-01T06:30:00Z")),  // 1:30 EST
        ]
        let grouped = CalendarDays.group(items, calendar: cal) { $0.due }
        #expect(grouped.days == [first])
        let length = first.adding(days: 1, calendar: cal).start(in: cal)!.timeIntervalSince(first.start(in: cal)!)
        #expect(length == 25 * 3_600)
        // The month the clocks change in is laid out by date, not by hours.
        let march = CalendarDays.monthGrid(containing: CalendarDay(year: 2026, month: 3, day: 8), calendar: cal)
        #expect(march.weeks.count == 5)
        #expect(march.weeks[0][0] == CalendarDay(year: 2026, month: 3, day: 1))
        #expect(march.days.count == 31)
    }

    @Test("a day whose midnight does not exist still has a start, on that day")
    func midnightGap() {
        var santiago = Calendar(identifier: .gregorian)
        santiago.timeZone = TimeZone(identifier: "America/Santiago")!
        // Chile moves its clocks at midnight; on the change day 00:00 may be skipped.
        for day in 1...14 {
            let d = CalendarDay(year: 2026, month: 9, day: day)
            let start = d.start(in: santiago)
            #expect(start != nil)
            if let start { #expect(CalendarDay(start, calendar: santiago) == d) }
        }
    }

    // MARK: Selection and headings

    @Test("the default day: today in today's month, else the first day with work, else the 1st")
    func defaultSelection() {
        let today = CalendarDay(year: 2026, month: 12, day: 8)
        let busy: Set = [CalendarDay(year: 2027, month: 1, day: 14), CalendarDay(year: 2027, month: 1, day: 6),
                         CalendarDay(year: 2026, month: 12, day: 20)]
        #expect(CalendarDays.defaultSelection(in: today.firstOfMonth, today: today, daysWithItems: busy) == today)
        #expect(CalendarDays.defaultSelection(in: CalendarDay(year: 2027, month: 1, day: 1), today: today,
                                              daysWithItems: busy) == CalendarDay(year: 2027, month: 1, day: 6))
        #expect(CalendarDays.defaultSelection(in: CalendarDay(year: 2027, month: 2, day: 1), today: today,
                                              daysWithItems: busy) == CalendarDay(year: 2027, month: 2, day: 1))
    }

    @Test("column heads are one lower-case letter, starting on the calendar's first weekday")
    func weekdayInitials() {
        #expect(CalendarDays.weekdayInitials(calendar: Self.newYork()) == ["s", "m", "t", "w", "t", "f", "s"])
        #expect(CalendarDays.weekdayInitials(calendar: Self.newYork(firstWeekday: 2)) == ["m", "t", "w", "t", "f", "s", "s"])
    }

    @Test("days compare by date and print as ISO")
    func dayOrdering() {
        let a = CalendarDay(year: 2026, month: 12, day: 31), b = CalendarDay(year: 2027, month: 1, day: 1)
        #expect(a < b)
        #expect(CalendarDay(year: 2026, month: 2, day: 1) < CalendarDay(year: 2026, month: 11, day: 30))
        #expect(a.description == "2026-12-31")
        #expect(a.firstOfMonth == CalendarDay(year: 2026, month: 12, day: 1))
        #expect(a.isInSameMonth(as: CalendarDay(year: 2026, month: 12, day: 1)))
        #expect(!a.isInSameMonth(as: b))
    }
}
