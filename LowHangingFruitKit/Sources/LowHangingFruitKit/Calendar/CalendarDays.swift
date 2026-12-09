import Foundation

/// One day on the student's wall calendar: a year, a month and a day of the
/// month, with no time and no time zone.
///
/// Why not a `Date` at midnight: a `Date` is an instant, and the same instant
/// is two different days on either side of a time zone line. Keyed by
/// instants, a calendar built in New York and read after a flight to
/// California would file an 11:59 pm deadline under the next day, and a
/// selected day held in view state would point at the wrong cell. The three
/// numbers are what the grid draws and what a student means by "the 9th",
/// so they are the key; a `Calendar` turns them into instants only at the
/// edges (`init(_:calendar:)`, `start(in:)`).
///
/// The wrong version, kept here because it is tempting: adding 86,400 seconds
/// to step from one day to the next. Twice a year in most of the US a day is
/// 23 or 25 hours long, and the step lands on the wrong day or the same day
/// twice. Nothing in this file adds seconds to move between days.
public struct CalendarDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on, in `calendar`'s own time zone.
    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// The first day of this day's month.
    public var firstOfMonth: CalendarDay { CalendarDay(year: year, month: month, day: 1) }

    /// Whether `other` is in the same month of the same year.
    public func isInSameMonth(as other: CalendarDay) -> Bool {
        year == other.year && month == other.month
    }

    /// The first instant of this day in `calendar`'s time zone. Built from
    /// noon and then wound back to the start of the day, because in a few
    /// zones the clocks change at midnight and the day has no 00:00 at all;
    /// noon always exists.
    public func start(in calendar: Calendar) -> Date? {
        guard let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
            return nil
        }
        return calendar.startOfDay(for: noon)
    }

    /// The day `count` days after this one (before it, when negative),
    /// stepped by the calendar, never by seconds.
    public func adding(days count: Int, calendar: Calendar) -> CalendarDay {
        guard let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              let moved = calendar.date(byAdding: .day, value: count, to: noon) else { return self }
        return CalendarDay(moved, calendar: calendar)
    }

    public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}

/// The calendar view's arithmetic, kept out of SwiftUI so it can be tested
/// without a view and so the screen's `body` only draws (2026-12-08, the
/// first calendar draft, `CalendarPage.swift`).
///
/// It knows nothing about assignments: grouping takes any item and a closure
/// that gives its due date, so the dashboard's `DashItem` (a UI type) stays
/// out of the Kit, and the rules here are the same for any list of dated
/// things.
public enum CalendarDays {

    // MARK: Grouping

    /// Items filed under the local day they are due, plus the ones with no
    /// date. Each day keeps its items in the order they were given: sorting
    /// is the caller's, because the dashboard already has an order it wants
    /// (`DashItem.isOrderedByDueDate`) and a second one here could disagree
    /// with it.
    public struct Grouped<Item> {
        public var byDay: [CalendarDay: [Item]]
        public var undated: [Item]

        public init(byDay: [CalendarDay: [Item]] = [:], undated: [Item] = []) {
            self.byDay = byDay
            self.undated = undated
        }

        /// What is due on `day`, empty when nothing is.
        public func items(on day: CalendarDay) -> [Item] { byDay[day] ?? [] }

        /// Every day that holds at least one item, earliest first.
        public var days: [CalendarDay] { byDay.keys.sorted() }
    }

    /// Files each item under the day `due` falls on in `calendar` (whose time
    /// zone is the student's, `Calendar.current` in the app). An item due at
    /// 11:59 pm stays on its own day; an item with no due date goes to
    /// `undated`. Overdue and finished items are filed like any other: on a
    /// calendar a past deadline still happened on its day.
    public static func group<Item>(_ items: [Item], calendar: Calendar, due: (Item) -> Date?) -> Grouped<Item> {
        var result = Grouped<Item>()
        for item in items {
            guard let date = due(item) else {
                result.undated.append(item)
                continue
            }
            result.byDay[CalendarDay(date, calendar: calendar), default: []].append(item)
        }
        return result
    }

    // MARK: The month grid

    /// One month laid out in weeks, as the grid draws it: each week has
    /// exactly seven cells, starting on `calendar.firstWeekday` (Sunday in
    /// the US, Monday in most of Europe), and a cell outside the month is
    /// nil. Four to six weeks, whatever the month needs, so a February that
    /// starts on the first weekday is four rows and nothing is padded.
    public struct MonthGrid: Equatable, Sendable {
        /// The first day of the month this grid draws.
        public let month: CalendarDay
        public let weeks: [[CalendarDay?]]

        /// The month's days in order, without the blanks.
        public var days: [CalendarDay] { weeks.flatMap { $0.compactMap { $0 } } }
    }

    public static func monthGrid(containing day: CalendarDay, calendar: Calendar) -> MonthGrid {
        let first = day.firstOfMonth
        guard let firstNoon = calendar.date(from: DateComponents(year: first.year, month: first.month, day: 1, hour: 12)),
              let length = calendar.range(of: .day, in: .month, for: firstNoon)?.count else {
            return MonthGrid(month: first, weeks: [])
        }
        let weekday = calendar.component(.weekday, from: firstNoon)
        let leading = (weekday - calendar.firstWeekday + 7) % 7

        var cells: [CalendarDay?] = Array(repeating: nil, count: leading)
        cells += (1...length).map { CalendarDay(year: first.year, month: first.month, day: $0) }
        while cells.count % 7 != 0 { cells.append(nil) }

        let weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
        return MonthGrid(month: first, weeks: weeks)
    }

    /// The first day of the month `count` months from `day`'s (back, when
    /// negative). Always the 1st, so moving from January 31 lands on
    /// February 1 and not on a February 31 the calendar would have to round.
    public static func month(_ count: Int, from day: CalendarDay, calendar: Calendar) -> CalendarDay {
        let first = day.firstOfMonth
        guard let noon = calendar.date(from: DateComponents(year: first.year, month: first.month, day: 1, hour: 12)),
              let moved = calendar.date(byAdding: .month, value: count, to: noon) else { return first }
        return CalendarDay(moved, calendar: calendar).firstOfMonth
    }

    /// The column heads, one letter each, lower case, starting on the
    /// calendar's first weekday: "s m t w t f s" in the US.
    public static func weekdayInitials(calendar: Calendar) -> [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        guard symbols.count == 7 else { return ["s", "m", "t", "w", "t", "f", "s"] }
        let start = max(0, min(6, calendar.firstWeekday - 1))
        return (Array(symbols[start...]) + Array(symbols[..<start])).map { $0.lowercased() }
    }

    // MARK: Which day is picked

    /// The day to select when the grid shows `month`: today when today is in
    /// it, otherwise the month's first day that has work on it, otherwise
    /// the 1st. So paging to next month lands on something to read instead
    /// of an empty "nothing due".
    public static func defaultSelection(in month: CalendarDay, today: CalendarDay,
                                        daysWithItems: Set<CalendarDay>) -> CalendarDay {
        if today.isInSameMonth(as: month) { return today }
        if let first = daysWithItems.filter({ $0.isInSameMonth(as: month) }).min() { return first }
        return month.firstOfMonth
    }

    // MARK: Marks in a cell

    /// One mark under a day's number: an open item drawn in its class's
    /// colour, or a finished one drawn as a plain ring. The class is carried
    /// as its key and turned into a colour by the view (`courseAccent(for:)`),
    /// which is a UI concern.
    public enum Mark: Equatable, Sendable {
        case open(course: String)
        case done
    }

    /// A day's marks, open work first (in the order given), then finished
    /// work, at most `limit`; `overflow` says more were left out, which the
    /// cell draws as a small "+". The limit is the cell's width, not a
    /// judgement: three dots and a plus fit a 50pt cell.
    public static func marks(open: [String], doneCount: Int, limit: Int = 3) -> (marks: [Mark], overflow: Bool) {
        let all = open.map { Mark.open(course: $0) } + Array(repeating: Mark.done, count: max(0, doneCount))
        let cap = max(0, limit)
        return (Array(all.prefix(cap)), all.count > cap)
    }

    /// A past day that still holds unfinished work: its number is drawn in
    /// the overdue colour, the calendar's one word-free way of saying "late".
    /// Today is never one, even after an item's time today has passed: today
    /// has its own mark and the todo tab already counts the hours.
    public static func isOverdue(_ day: CalendarDay, today: CalendarDay, openCount: Int) -> Bool {
        day < today && openCount > 0
    }
}

extension CalendarDays.Grouped: Sendable where Item: Sendable {}
extension CalendarDays.Grouped: Equatable where Item: Equatable {}
