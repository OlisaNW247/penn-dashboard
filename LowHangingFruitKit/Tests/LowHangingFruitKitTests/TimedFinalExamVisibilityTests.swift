import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

/// A timed found exam stays on the dashboard until it is over, not until it
/// starts (`AppState.isHiddenAnnouncementTask`). Pure: no state, a fixed
/// calendar.
@Suite("Timed final exam visibility")
struct TimedFinalExamVisibilityTests {
    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }
    private static func date(_ d: Int, _ h: Int, _ m: Int = 0, _ s: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m, second: s))!
    }

    private func finalRow(due: Date) -> Assignment {
        Assignment(
            source: .canvasAnnouncement, sourceID: "syllabus-77-final", kind: .event,
            course: "CHEM 101", title: "Final Exam", dueAt: due, url: nil, term: nil, submitted: false)
    }

    private func hidden(_ item: Assignment, due: Date?, end: Date? = nil, now: Date) -> Bool {
        AppState.isHiddenAnnouncementTask(
            item, dueAt: due, postedAt: nil, examEnd: end, now: now, calendar: Self.calendar)
    }

    @Test("with no end known, a timed exam stays three hours past its start")
    func defaultLength() {
        let start = Self.date(10, 9)
        let item = finalRow(due: start)
        #expect(!hidden(item, due: start, now: start.addingTimeInterval(-60)))
        #expect(!hidden(item, due: start, now: start.addingTimeInterval(1)))
        #expect(!hidden(item, due: start, now: start.addingTimeInterval(3 * 3600)))
        #expect(hidden(item, due: start, now: start.addingTimeInterval(3 * 3600 + 1)))
    }

    @Test("the registrar's end replaces the default")
    func registrarEnd() {
        let start = Self.date(10, 9)
        let end = Self.date(10, 11)
        let item = finalRow(due: start)
        #expect(!hidden(item, due: start, end: end, now: end))
        #expect(hidden(item, due: start, end: end, now: end.addingTimeInterval(1)))
        // An end that is not after the start is no end at all.
        #expect(!hidden(item, due: start, end: start, now: start.addingTimeInterval(3600)))
    }

    @Test("an all-day exam still goes at the end of its day")
    func allDay() {
        let moment = Self.date(10, 23, 59, 59)
        let item = finalRow(due: moment)
        #expect(!hidden(item, due: moment, now: moment))
        #expect(hidden(item, due: moment, now: moment.addingTimeInterval(1)))
    }

    @Test("a task that is not an exam goes the moment it passes")
    func notAnExam() {
        let due = Self.date(10, 9)
        let task = Assignment(
            source: .canvasAnnouncement, sourceID: "announcement-1-0", kind: .assignment,
            course: "CHEM 101", title: "Submit the lab form", dueAt: due, url: nil, term: nil, submitted: false)
        #expect(!task.isFoundExam)
        #expect(!hidden(task, due: due, now: due))
        #expect(hidden(task, due: due, now: due.addingTimeInterval(1)))
    }
}
