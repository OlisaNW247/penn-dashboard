import Foundation

/// The Calendar page's semester strip (2026-12-19, Olisa: "highlight
/// especially busy weeks for students in terms of exams way ahead of time").
/// One block per week of the term, shaded by how many exams fall in it.
///
/// Pure: days are `yyyy-MM-dd` strings (`CalendarDay`), so nothing here reads
/// a clock or a time zone. The caller turns each exam's moment into the
/// student's local day first.
///
/// What counts: 2 exams in a Monday-to-Sunday week is `busy`, 3 or more is
/// `heavy`. The thresholds are a first guess stated to Olisa, not a finding.
public enum ExamWeeks {
    public struct Exam: Sendable, Hashable {
        public let course: String
        public let title: String
        public let day: String

        public init(course: String, title: String, day: String) {
            self.course = course
            self.title = title
            self.day = day
        }
    }

    public enum Level: Int, Sendable, Comparable {
        case none, one, busy, heavy
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Week: Sendable, Hashable, Identifiable {
        /// The week's Monday.
        public let startDay: String
        public let exams: [Exam]
        public let isPast: Bool
        public let isCurrent: Bool

        public var id: String { startDay }
        public var level: Level { ExamWeeks.level(count: exams.count) }

        /// "feb 22 – 28", or "feb 29 – mar 6" across a month.
        public var rangeLabel: String {
            guard let end = CalendarDay.adding(days: 6, to: startDay),
                  let a = CalendarDay.parts(startDay), let b = CalendarDay.parts(end) else { return startDay }
            let first = "\(ExamWeeks.month(a.month)) \(a.day)"
            return a.month == b.month ? "\(first) – \(b.day)" : "\(first) – \(ExamWeeks.month(b.month)) \(b.day)"
        }

        /// "3 exams", "1 exam", "no exams".
        public var countLabel: String {
            switch exams.count {
            case 0: return "no exams"
            case 1: return "1 exam"
            default: return "\(exams.count) exams"
            }
        }
    }

    public struct Strip: Sendable, Hashable {
        /// "spring 2027", or "next 16 weeks" with no term table entry.
        public let title: String
        public let weeks: [Week]

        public var heavyAhead: Int { weeks.filter { !$0.isPast && $0.level == .heavy }.count }
        public var busyAhead: Int { weeks.filter { !$0.isPast && $0.level == .busy }.count }

        /// The one line under the title.
        public var summary: String {
            if heavyAhead > 0 { return heavyAhead == 1 ? "1 heavy week ahead" : "\(heavyAhead) heavy weeks ahead" }
            if busyAhead > 0 { return busyAhead == 1 ? "1 busy week ahead" : "\(busyAhead) busy weeks ahead" }
            return weeks.contains { !$0.isPast && !$0.exams.isEmpty } ? "no heavy weeks ahead" : "no exams found yet"
        }

        /// The week to open on: the first heavy one ahead, else the first
        /// busy one, else the first with any exam, else none.
        public var suggestedWeekID: String? {
            let ahead = weeks.filter { !$0.isPast }
            return (ahead.first { $0.level == .heavy } ?? ahead.first { $0.level == .busy } ?? ahead.first { !$0.exams.isEmpty })?.id
        }
    }

    public static func level(count: Int) -> Level {
        switch count {
        case ..<1: return .none
        case 1: return .one
        case 2: return .busy
        default: return .heavy
        }
    }

    /// Final exams sit after the last class day, so a term's strip runs this
    /// many days past it, and the term stays the one shown until then.
    public static let finalsDays = 10
    /// The strip's length when no term is known (another school, or a year
    /// the table has no entry for).
    public static let fallbackWeeks = 16
    /// A term table entry with a typo in its year must not draw 500 blocks.
    public static let maxWeeks = 30

    /// The term the strip shows: the first one whose finals have not ended.
    public static func term(in table: [CalendarEventBuilder.TermDates], today: String) -> CalendarEventBuilder.TermDates? {
        table.sorted { $0.firstClassDay < $1.firstClassDay }.first {
            guard let end = CalendarDay.adding(days: finalsDays, to: $0.lastClassDay) else { return false }
            return today <= end
        }
    }

    public static func strip(exams: [Exam], term: CalendarEventBuilder.TermDates?, today: String) -> Strip {
        let thisMonday = monday(of: today) ?? today
        let first: String
        let count: Int
        let title: String
        if let term, let start = monday(of: term.firstClassDay),
           let end = CalendarDay.adding(days: finalsDays, to: term.lastClassDay), let last = monday(of: end),
           let span = daysBetween(start, last) {
            first = start
            count = min(span / 7 + 1, maxWeeks)
            title = termName(term) ?? "this term"
        } else {
            first = thisMonday
            count = fallbackWeeks
            title = "next \(fallbackWeeks) weeks"
        }
        var byWeek: [String: [Exam]] = [:]
        for exam in exams {
            guard isRealDay(exam.day), let week = monday(of: exam.day) else { continue }
            byWeek[week, default: []].append(exam)
        }
        var weeks: [Week] = []
        for index in 0..<max(count, 0) {
            guard let start = CalendarDay.adding(days: index * 7, to: first) else { continue }
            let inWeek = (byWeek[start] ?? []).sorted { ($0.day, $0.course, $0.title) < ($1.day, $1.course, $1.title) }
            weeks.append(Week(startDay: start, exams: inWeek, isPast: start < thisMonday, isCurrent: start == thisMonday))
        }
        return Strip(title: title, weeks: weeks)
    }

    /// The month to print under each week: its name under the first week
    /// and under each week that starts a new month, nothing under the rest.
    public static func monthLabels(_ weeks: [Week]) -> [String] {
        var previous: Int?
        return weeks.map { week in
            guard let p = CalendarDay.parts(week.startDay) else { return "" }
            defer { previous = p.month }
            return p.month == previous ? "" : month(p.month)
        }
    }

    /// The weeks split into runs that share a month (by the week's Monday),
    /// in order, each with its month's name: what the strip draws as one
    /// group under one label. A term that spans a year end starts a new
    /// group at every month change, so december and the next december never
    /// merge.
    public struct MonthGroup: Sendable, Hashable, Identifiable {
        public let label: String
        public let weeks: [Week]
        public var id: String { weeks.first?.id ?? label }
    }

    public static func monthGroups(_ weeks: [Week]) -> [MonthGroup] {
        let labels = monthLabels(weeks)
        var groups: [MonthGroup] = []
        var current: [Week] = []
        var label = ""
        for (index, week) in weeks.enumerated() {
            if !labels[index].isEmpty, !current.isEmpty {
                groups.append(MonthGroup(label: label, weeks: current))
                current = []
            }
            if current.isEmpty { label = labels[index] }
            current.append(week)
        }
        if !current.isEmpty { groups.append(MonthGroup(label: label, weeks: current)) }
        return groups
    }

    /// "tue 23": the day column of the tapped week's list, where the month
    /// is already in the heading above it.
    public static func shortDayLabel(_ day: String) -> String {
        guard let p = CalendarDay.parts(day), let weekday = CalendarDay.weekday(of: day) else { return day }
        return "\(weekdays[(weekday - 1) % 7]) \(p.day)"
    }

    /// "mon feb 22".
    public static func dayLabel(_ day: String) -> String {
        guard let p = CalendarDay.parts(day), let weekday = CalendarDay.weekday(of: day) else { return day }
        return "\(weekdays[(weekday - 1) % 7]) \(month(p.month)) \(p.day)"
    }

    /// "202710" -> "spring 2027".
    public static func termName(_ term: CalendarEventBuilder.TermDates) -> String? {
        guard let code = term.termCode, code.count == 6 else { return nil }
        let season: String
        switch code.suffix(2) {
        case "10": season = "spring"
        case "20": season = "summer"
        case "30": season = "fall"
        default: return nil
        }
        return "\(season) \(code.prefix(4))"
    }

    static func monday(of day: String) -> String? {
        guard let weekday = CalendarDay.weekday(of: day) else { return nil }
        return CalendarDay.adding(days: -((weekday + 5) % 7), to: day)
    }

    /// "2027-02-30" parses as three numbers but is no day; `Calendar` would
    /// roll it into March and put the exam in a week it is not in.
    static func isRealDay(_ day: String) -> Bool {
        guard let p = CalendarDay.parts(day), (1...12).contains(p.month), p.day >= 1 else { return false }
        return CalendarDay.adding(days: 0, to: day) == CalendarDay.format(year: p.year, month: p.month, day: p.day)
            && CalendarDay.format(year: p.year, month: p.month, day: p.day) == day
    }

    static func month(_ number: Int) -> String {
        (1...12).contains(number) ? months[number - 1] : ""
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let weekdays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]

    private static func daysBetween(_ a: String, _ b: String) -> Int? {
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        guard let start = CalendarDay.startOfDay(a, in: utc), let end = CalendarDay.startOfDay(b, in: utc), end >= start else { return nil }
        return Int((end.timeIntervalSince(start) / 86_400).rounded())
    }
}
