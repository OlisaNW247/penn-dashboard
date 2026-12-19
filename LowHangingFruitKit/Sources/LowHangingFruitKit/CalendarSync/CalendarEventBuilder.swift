import Foundation

/// Turns the app's exams and the registrar's weekly meetings into
/// `CalendarEventDraft`s. Pure: the zone and "now" are parameters.
public enum CalendarEventBuilder {

    // MARK: - Exams

    public struct ExamInput: Sendable, Hashable {
        public let sourceID: String
        public let course: String
        public let title: String
        public let start: Date
        public let isAllDay: Bool
        public let end: Date?
        public let room: String?

        public init(sourceID: String, course: String, title: String, start: Date, isAllDay: Bool, end: Date? = nil, room: String? = nil) {
            self.sourceID = sourceID
            self.course = course
            self.title = title
            self.start = start
            self.isAllDay = isAllDay
            self.end = end
            self.room = room
        }
    }

    /// Exams from today on, one draft per sitting.
    ///
    /// The key is the course plus the exam's identity (`ExamIdentity.sourceKey`,
    /// the same key the syllabus rows use), not the row's id or date: the same
    /// sitting found first in the syllabus and later announced with a new date
    /// is one calendar event that moves, never two. Only a title that names no
    /// exam falls back to the row's own `sourceID`.
    public static func examDrafts(_ exams: [ExamInput], now: Date, timeZone: TimeZone) -> [CalendarEventDraft] {
        let today = CalendarDay.string(for: now, in: timeZone)
        var best: [String: ExamInput] = [:]
        for exam in exams {
            guard CalendarDay.string(for: exam.start, in: timeZone) >= today else { continue }
            let key = examKey(exam)
            if let current = best[key], !isPreferred(exam, over: current) { continue }
            best[key] = exam
        }
        return best.keys.sorted().compactMap { key in
            best[key].map { draft(for: $0, key: key, timeZone: timeZone) }
        }
    }

    static func examKey(_ exam: ExamInput) -> String {
        let course = ExamDetection.normalizedCourse(exam.course)
        let identity = ExamDetection.examIdentity(title: exam.title, course: exam.course)?.sourceKey ?? "id-" + exam.sourceID
        return "exam:\(course):\(identity)"
    }

    private static func isPreferred(_ a: ExamInput, over b: ExamInput) -> Bool {
        if (a.end != nil) != (b.end != nil) { return a.end != nil }
        let aRoom = !(a.room?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let bRoom = !(b.room?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if aRoom != bRoom { return aRoom }
        return a.start < b.start
    }

    private static func draft(for exam: ExamInput, key: String, timeZone: TimeZone) -> CalendarEventDraft {
        let course = exam.course.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = strippingCourse(course, from: exam.title).lowercased()
        let title = name.isEmpty ? "\(course) · exam" : "\(course) · \(name)"
        let room = exam.room?.trimmingCharacters(in: .whitespacesAndNewlines)
        let timing: CalendarEventDraft.Timing
        if exam.isAllDay {
            timing = .allDay(day: CalendarDay.string(for: exam.start, in: timeZone))
        } else {
            let end = (exam.end.map { $0 > exam.start } ?? false) ? exam.end! : exam.start.addingTimeInterval(3600)
            timing = .timed(start: exam.start, end: end)
        }
        return CalendarEventDraft(
            key: key, title: title, location: (room?.isEmpty ?? true) ? nil : room,
            timing: timing, recurrence: nil, timeZoneID: timeZone.identifier
        )
    }

    /// Drops a leading course code ("CIS 2400: Final" -> "Final"), matched
    /// ignoring case and spacing, with any ":", "-", "–" or "·" after it.
    static func strippingCourse(_ course: String, from title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = Array(course.lowercased().filter { !$0.isWhitespace })
        guard !wanted.isEmpty else { return trimmed }
        var index = trimmed.startIndex
        var matched = 0
        while matched < wanted.count, index < trimmed.endIndex {
            let ch = trimmed[index]
            if ch.isWhitespace { index = trimmed.index(after: index); continue }
            guard Character(ch.lowercased()) == wanted[matched] else { return trimmed }
            matched += 1
            index = trimmed.index(after: index)
        }
        guard matched == wanted.count else { return trimmed }
        // "CIS 24001" is not "CIS 2400" followed by a title.
        if index < trimmed.endIndex, trimmed[index].isLetter || trimmed[index].isNumber { return trimmed }
        let separators: Set<Character> = [":", "-", "–", "—", "·"]
        var rest = trimmed[index...]
        while let first = rest.first, first.isWhitespace || separators.contains(first) { rest = rest.dropFirst() }
        return String(rest).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Classes

    public struct TermDates: Sendable, Hashable, Codable {
        public let firstClassDay: String
        public let lastClassDay: String
        public let skippedDays: [String]
        /// The registrar term this is ("202710"), so a class can be matched
        /// to the term it belongs to. Nil for a table entry that does not say.
        public let termCode: String?

        public init(firstClassDay: String, lastClassDay: String, skippedDays: [String], termCode: String? = nil) {
            self.firstClassDay = firstClassDay
            self.lastClassDay = lastClassDay
            self.skippedDays = skippedDays
            self.termCode = termCode
        }

        private enum CodingKeys: String, CodingKey { case firstClassDay, lastClassDay, skippedDays, termCode }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            firstClassDay = try c.decode(String.self, forKey: .firstClassDay)
            lastClassDay = try c.decode(String.self, forKey: .lastClassDay)
            skippedDays = try c.decode([String].self, forKey: .skippedDays)
            termCode = try? c.decodeIfPresent(String.self, forKey: .termCode)
        }
    }

    public struct ClassInput: Sendable, Hashable {
        public let code: String
        public let meetings: [ClassMeeting]

        public init(code: String, meetings: [ClassMeeting]) {
            self.code = code
            self.meetings = meetings
        }
    }

    /// Only the student's own sections. With no known section nothing is
    /// returned: writing every section of a course onto someone's calendar
    /// would be worse than writing none.
    public static func ownMeetings(_ meetings: [ClassMeeting], ownSections: Set<String>) -> [ClassMeeting] {
        let own = Set(ownSections.map { $0.uppercased() })
        guard !own.isEmpty else { return [] }
        return meetings.filter { own.contains(WeeklyScheduleLine.sectionToken($0.sectionID)) }
    }

    /// Which Canvas sites may contribute class events for `term`.
    ///
    /// The registrar sections on the phone come from the server for whatever
    /// semester it considers current by date, while a student's Canvas sites
    /// may still be last term's; writing last term's sections as next term's
    /// weekly events would be wrong. So a site whose own name carries a term
    /// code counts only when it is this term's. A site whose name carries
    /// none (or a term with no code of its own) counts only while `today` is
    /// inside the term, when the server's by-date semester is this term;
    /// before the first class day it is not safe to assume.
    public static func courseIDsForClasses(
        sites: [(courseID: String, name: String)], term: TermDates, today: String
    ) -> Set<String> {
        let wanted = term.termCode.flatMap { Term(code: $0) }
        let inTerm = term.firstClassDay <= today && today <= term.lastClassDay
        var ids = Set<String>()
        for site in sites {
            if let wanted, let siteTerm = CourseCode.parse(site.name).term {
                if siteTerm == wanted { ids.insert(site.courseID) }
            } else if inTerm {
                ids.insert(site.courseID)
            }
        }
        return ids
    }

    public static func classDrafts(_ classes: [ClassInput], term: TermDates, timeZone: TimeZone) -> [CalendarEventDraft] {
        guard CalendarDay.parts(term.firstClassDay) != nil, CalendarDay.parts(term.lastClassDay) != nil else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var drafts: [String: CalendarEventDraft] = [:]
        for input in classes {
            for meeting in input.meetings {
                guard (1...7).contains(meeting.weekday), meeting.startMinutes >= 0,
                      meeting.endMinutes > meeting.startMinutes else { continue }
                let key = "class:\(meeting.sectionID.uppercased()):\(meeting.weekday):\(meeting.startMinutes)"
                guard drafts[key] == nil else { continue }
                guard let firstWeekday = CalendarDay.weekday(of: term.firstClassDay) else { continue }
                let offset = (meeting.weekday - firstWeekday + 7) % 7
                guard let first = CalendarDay.adding(days: offset, to: term.firstClassDay),
                      first <= term.lastClassDay,
                      let p = CalendarDay.parts(first),
                      let start = calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: meeting.startMinutes / 60, minute: meeting.startMinutes % 60)),
                      let end = calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: meeting.endMinutes / 60, minute: meeting.endMinutes % 60))
                else { continue }
                let skipped = Set(term.skippedDays.filter {
                    CalendarDay.weekday(of: $0) == meeting.weekday && $0 >= first && $0 <= term.lastClassDay
                }).sorted()
                let word = WeeklyScheduleLine.activityWords[meeting.activity.uppercased()] ?? meeting.activity.lowercased()
                let room = meeting.room?.trimmingCharacters(in: .whitespacesAndNewlines)
                drafts[key] = CalendarEventDraft(
                    key: key,
                    title: "\(input.code.trimmingCharacters(in: .whitespacesAndNewlines)) · \(word)",
                    location: (room?.isEmpty ?? true) ? nil : room,
                    timing: .timed(start: start, end: end),
                    recurrence: .init(lastDay: term.lastClassDay, skippedDays: skipped),
                    timeZoneID: timeZone.identifier
                )
            }
        }
        return drafts.keys.sorted().compactMap { drafts[$0] }
    }
}
