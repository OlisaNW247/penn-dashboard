import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// MARK: Fixtures

/// A calendar backend that remembers what it was asked. A class with a lock
/// because the `@Sendable` protocol needs it to be shared across awaits.
final class FakeCalendarBackend: CalendarBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var _ops: [String] = []
    private var _events: [String: CalendarEventDraft] = [:]
    private var counter = 0
    private var failures: [(op: String, error: CalendarBackendError)] = []
    var calendarExists = true
    var calendarSerial = 1
    var delayNanos: UInt64 = 0
    private var active = 0
    private var _maxActive = 0

    var ops: [String] { lock.withLock { _ops } }
    var mutations: [String] { ops.filter { !$0.hasPrefix("ensure") } }
    var maxActive: Int { lock.withLock { _maxActive } }
    var eventCount: Int { lock.withLock { _events.count } }
    func failNext(_ op: String, _ error: CalendarBackendError) { lock.withLock { failures.append((op, error)) } }
    func deleteEventBehindTheBack(_ id: String) { lock.withLock { _ = _events.removeValue(forKey: id) } }
    func calendarDeletedByStudent() { lock.withLock { calendarExists = false; _events = [:] } }
    func eventDraft(_ id: String) -> CalendarEventDraft? { lock.withLock { _events[id] } }

    private func record(_ op: String) throws {
        try lock.withLock {
            _ops.append(op)
            if let i = failures.firstIndex(where: { op.hasPrefix($0.op) }) {
                throw failures.remove(at: i).error
            }
        }
    }

    private func enter() { lock.withLock { active += 1; _maxActive = max(_maxActive, active) } }
    private func leave() { lock.withLock { active -= 1 } }

    func ensureCalendar(existingID: String?) async throws -> (id: String, created: Bool) {
        try record("ensure")
        return lock.withLock {
            if let existingID, calendarExists { return (existingID, false) }
            calendarExists = true
            calendarSerial += 1
            return ("cal\(calendarSerial)", true)
        }
    }

    func create(_ draft: CalendarEventDraft, calendarID: String) async throws -> String {
        enter(); defer { leave() }
        if delayNanos > 0 { try? await Task.sleep(nanoseconds: delayNanos) }
        try record("create:\(draft.key)")
        return lock.withLock {
            counter += 1
            let id = "ev\(counter)"
            _events[id] = draft
            return id
        }
    }

    func update(eventID: String, draft: CalendarEventDraft, calendarID: String) async throws -> String {
        enter(); defer { leave() }
        try record("update:\(eventID)")
        return try lock.withLock {
            guard _events[eventID] != nil else { throw CalendarBackendError.eventGone }
            _events[eventID] = draft
            return eventID
        }
    }

    func delete(eventID: String, calendarID: String) async throws {
        try record("delete:\(eventID)")
        lock.withLock { _ = _events.removeValue(forKey: eventID) }
    }

    func removeCalendar(id: String) async throws { try record("removeCalendar:\(id)") }
    func signOut() async { lock.withLock { _ops.append("signOut") } }
}

enum CalendarSyncFixtures {
    static func local(_ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ s: Int = 0, year: Int = 2026) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: m, day: d, hour: h, minute: min, second: s))!
    }

    static let now = local(12, 1, 12)

    static func item(_ id: String, course: String = "CIS 2400", title: String = "Final Exam",
                     due: Date?, done: Bool = false, override: Date? = nil,
                     source: Assignment.Source = .canvas, sitting: RegistrarFinalSitting? = nil) -> DashItem {
        var item = DashItem(
            assignment: Assignment(source: source, sourceID: id, kind: .assignment, course: course,
                                   title: title, dueAt: due, url: nil),
            dueOverride: override, isCompleted: done, completedAt: nil)
        item.registrarFinal = sitting
        return item
    }

    static func meeting(_ section: String = "CIS-2400-001", weekday: Int = 2) -> ClassMeeting {
        ClassMeeting(sectionID: section, activity: "LEC", weekday: weekday, startMinutes: 615, endMinutes: 704, room: "AGH 106")
    }

    static let term = CalendarEventBuilder.TermDates(firstClassDay: "2027-01-12", lastClassDay: "2027-04-28", skippedDays: [])
}

@MainActor
struct CalendarSyncRig {
    let state: AppState
    let backend = FakeCalendarBackend()
    let defaults: UserDefaults
    let suite: String
    let tokenDeletes = DeleteCounter()

    final class DeleteCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var n = 0
        var count: Int { lock.withLock { n } }
        func bump() { lock.withLock { n += 1 } }
    }

    init(provider: CalendarProvider? = .apple, choice: CalendarSyncChoice = .exams, fixture: Bool = false,
         penn: Bool = false, term: CalendarEventBuilder.TermDates? = nil) throws {
        suite = "CalendarSyncRig.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(fixture)
        state.calendarSyncDefaults = defaults
        state.calendarIsPennForTesting = penn
        state.calendarTermProvider = { _ in term }
        let backend = self.backend
        state.calendarBackendFactory = { _ in backend }
        let deletes = tokenDeletes
        state.calendarTokenDelete = { deletes.bump() }
        state.setCalendarSync(CalendarSyncState(provider: provider, choice: choice))
    }

    func cleanUp() { defaults.removePersistentDomain(forName: suite) }

    func pass(_ items: [DashItem]) async {
        await state.calendarSyncPass(items: items, now: CalendarSyncFixtures.now)
    }
}

// MARK: Desired drafts

@Suite("CalendarSync desired drafts")
struct CalendarSyncDraftsTests {
    typealias F = CalendarSyncFixtures

    private func drafts(_ items: [DashItem], choice: CalendarSyncChoice = .exams, classesAvailable: Bool = false,
                        inputs: [CalendarEventBuilder.ClassInput] = [], term: CalendarEventBuilder.TermDates? = nil) -> [CalendarEventDraft] {
        AppState.calendarDesiredDrafts(
            items: items, choice: choice, classesAvailable: classesAvailable, classInputs: inputs, term: term,
            now: F.now, timeZone: .current, classTimeZone: TimeZone(identifier: "America/New_York")!)
    }

    @Test("N exam cards in, N drafts out; a homework card makes none")
    func parity() {
        let items = [
            F.item("a", course: "CIS 2400", title: "Final Exam", due: F.local(12, 15, 9)),
            F.item("b", course: "MATH 1400", title: "Midterm 2", due: F.local(12, 10, 18)),
            F.item("c", course: "PHYS 0151", title: "Final Exam", due: F.local(12, 18, 13)),
            F.item("d", course: "CIS 2400", title: "Problem Set 7", due: F.local(12, 5, 23, 59)),
        ]
        let out = drafts(items)
        #expect(out.count == 3)
        #expect(out.allSatisfy { $0.key.hasPrefix("exam:") })
    }

    @Test("a finished exam makes no draft")
    func finished() {
        #expect(drafts([F.item("a", due: F.local(12, 15, 9), done: true)]).isEmpty)
    }

    @Test("an exam with no date makes no draft")
    func undated() {
        #expect(drafts([F.item("a", due: nil)]).isEmpty)
    }

    @Test("an end-of-day exam is all-day")
    func allDay() throws {
        let out = drafts([F.item("a", due: F.local(12, 15, 23, 59, 59))])
        let d = try #require(out.first)
        #expect(d.timing == .allDay(day: "2026-12-15"))
        let timed = try #require(drafts([F.item("b", due: F.local(12, 15, 9))]).first)
        if case .timed = timed.timing {} else { Issue.record("expected timed") }
    }

    @Test("a student's edited date is what the draft uses")
    func edited() throws {
        let item = F.item("a", due: F.local(12, 15, 9), override: F.local(12, 17, 14))
        let d = try #require(drafts([item]).first)
        guard case .timed(let start, _) = d.timing else { Issue.record("timed"); return }
        #expect(start == F.local(12, 17, 14))
    }

    @Test("a registrar final carries its end and its rooms")
    func registrar() throws {
        let sitting = RegistrarFinalSitting(section: "001", day: "2026-12-15", startMinutes: 540, endMinutes: 660, rooms: ["CHEM 102"])
        // The registrar's own zone, whatever the machine's.
        let start = try #require(RegistrarFinals.start(of: sitting))
        let item = F.item("a", due: start, sitting: sitting)
        let d = try #require(drafts([item]).first)
        #expect(d.location == "CHEM 102")
        guard case .timed(_, let end) = d.timing else { Issue.record("timed"); return }
        #expect(end == RegistrarFinals.end(of: sitting))
        #expect(end.timeIntervalSince(start) == 7200)
    }

    @Test("a sitting with no section writes no room")
    func sectionless() throws {
        let sitting = RegistrarFinalSitting(section: "", day: "2026-12-15", startMinutes: 540, endMinutes: 660, rooms: ["CHEM 102"])
        let d = try #require(drafts([F.item("a", due: F.local(12, 15, 9), sitting: sitting)]).first)
        #expect(d.location == nil)
    }

    @Test("a syllabus final is an exam whatever its title")
    func foundExam() {
        let item = F.item("syllabus-1-final", title: "Final", due: F.local(12, 15, 9), source: .canvasAnnouncement)
        #expect(item.isFoundExam == item.examStyleOverride ?? false)
        #expect(drafts([item]).count == 1)
    }

    @Test("off makes nothing; classes appear only when chosen, available and a term is known")
    func classes() {
        let exam = F.item("a", due: F.local(12, 15, 9))
        let own = CalendarEventBuilder.ownMeetings([F.meeting()], ownSections: ["001"])
        let inputs = [CalendarEventBuilder.ClassInput(code: "CIS 2400", meetings: own)]
        #expect(drafts([exam], choice: .off, classesAvailable: true, inputs: inputs, term: F.term).isEmpty)
        #expect(drafts([exam], choice: .exams, classesAvailable: true, inputs: inputs, term: F.term).count == 1)
        #expect(drafts([exam], choice: .classesAndExams, classesAvailable: false, inputs: inputs, term: F.term).count == 1)
        #expect(drafts([exam], choice: .classesAndExams, classesAvailable: true, inputs: inputs, term: nil).count == 1)
        let both = drafts([exam], choice: .classesAndExams, classesAvailable: true, inputs: inputs, term: F.term)
        #expect(both.count == 2)
        #expect(both.contains { $0.key.hasPrefix("class:") })
    }

    @Test("exams and classes are independent switches")
    func independent() {
        let exam = F.item("a", due: F.local(12, 15, 9))
        let own = CalendarEventBuilder.ownMeetings([F.meeting()], ownSections: ["001"])
        let inputs = [CalendarEventBuilder.ClassInput(code: "CIS 2400", meetings: own)]
        let onlyClasses = drafts([exam], choice: .classes, classesAvailable: true, inputs: inputs, term: F.term)
        #expect(!onlyClasses.isEmpty && onlyClasses.allSatisfy { $0.key.hasPrefix("class:") })
        let onlyExams = drafts([exam], choice: .exams, classesAvailable: true, inputs: inputs, term: F.term)
        #expect(onlyExams.count == 1 && onlyExams.allSatisfy { $0.key.hasPrefix("exam:") })
        let both = drafts([exam], choice: .classesAndExams, classesAvailable: true, inputs: inputs, term: F.term)
        #expect(both.contains { $0.key.hasPrefix("class:") } && both.contains { $0.key.hasPrefix("exam:") })
    }

    @Test("with no own section no class event is written")
    func noOwnSection() {
        let none = CalendarEventBuilder.ownMeetings([F.meeting()], ownSections: [])
        let out = drafts([], choice: .classesAndExams, classesAvailable: true,
                         inputs: [.init(code: "CIS 2400", meetings: none)], term: F.term)
        #expect(out.isEmpty)
    }
}

// MARK: Availability

@MainActor
@Suite("CalendarSync availability", .serialized)
struct CalendarSyncAvailabilityTests {
    @Test("preview and demo data never reach the backend, and the flag gates")
    func fixtureAndFlag() async throws {
        #expect(AppState.calendarSyncAvailability(flag: false, fixture: false) == false)
        #expect(AppState.calendarSyncAvailability(flag: true, fixture: true) == false)
        #expect(AppState.calendarSyncAvailability(flag: true, fixture: false))

        let r = try CalendarSyncRig(fixture: true)
        defer { r.cleanUp() }
        #expect(r.state.calendarSyncAvailable == false)
        await r.pass([CalendarSyncFixtures.item("a", due: CalendarSyncFixtures.local(12, 15, 9))])
        #expect(r.backend.ops.isEmpty)
        #expect(await r.state.connectCalendar(.apple) == false)
        await r.state.disconnectCalendar(removingEvents: true)
        #expect(r.backend.ops.isEmpty)
    }

    @Test("classes + exams is offered only at Penn with a term; otherwise off and exams")
    func classesOffer() throws {
        let other = try CalendarSyncRig(penn: false, term: CalendarSyncFixtures.term)
        defer { other.cleanUp() }
        #expect(other.state.calendarClassesAvailable == false)
        #expect(CalendarSyncChoice.options(classesAvailable: other.state.calendarClassesAvailable) == [.off, .exams])

        let pennNoTerm = try CalendarSyncRig(penn: true, term: nil)
        defer { pennNoTerm.cleanUp() }
        #expect(pennNoTerm.state.calendarClassesAvailable == false)

        let penn = try CalendarSyncRig(penn: true, term: CalendarSyncFixtures.term)
        defer { penn.cleanUp() }
        #expect(penn.state.calendarClassesAvailable)
        #expect(CalendarSyncChoice.options(classesAvailable: penn.state.calendarClassesAvailable).count == 4)
    }

    @Test("the shipped term table is Penn's published calendar")
    func tableShipped() {
        #expect(PennTermDates.terms.count == 3)
        #expect(PennTermDates.terms.allSatisfy { $0.termCode != nil })
    }
}

// MARK: The pass

@MainActor
@Suite("CalendarSync pass", .serialized)
struct CalendarSyncPassTests {
    typealias F = CalendarSyncFixtures

    private func exam(_ id: String = "a", day: Int = 15, hour: Int = 9, course: String = "CIS 2400") -> DashItem {
        F.item(id, course: course, due: F.local(12, day, hour))
    }

    @Test("the first pass creates; the second does nothing at all")
    func idempotent() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        #expect(r.backend.mutations.filter { $0.hasPrefix("create") }.count == 2)
        #expect(r.state.calendarSync.synced.count == 2)
        #expect(r.state.calendarSync.calendarID != nil)
        let before = r.backend.mutations
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        #expect(r.backend.mutations == before)
    }

    @Test("a moved exam is one update and no create")
    func moved() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a")])
        let id = try #require(r.state.calendarSync.synced.values.first?.eventID)
        await r.pass([exam("a", day: 16)])
        #expect(r.backend.mutations.suffix(1) == ["update:\(id)"])
        #expect(r.backend.mutations.filter { $0.hasPrefix("create") }.count == 1)
        #expect(r.state.calendarSync.synced.count == 1)
    }

    @Test("an exam dropped from the dashboard is deleted")
    func dropped() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        await r.pass([exam("a")])
        #expect(r.backend.mutations.filter { $0.hasPrefix("delete") }.count == 1)
        #expect(r.state.calendarSync.synced.count == 1)
    }

    @Test("a passed exam stays on the calendar")
    func passed() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a", day: 3)])
        let later = F.local(12, 20, 12)
        await r.state.calendarSyncPass(items: [], now: later)
        #expect(r.backend.mutations.filter { $0.hasPrefix("delete") }.isEmpty)
        #expect(r.state.calendarSync.synced.count == 1)
    }

    @Test("off removes what is ahead and keeps the connection")
    func off() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a")])
        r.state.setCalendarChoice(.off)
        await r.pass([exam("a")])
        #expect(r.backend.mutations.filter { $0.hasPrefix("delete") }.count == 1)
        #expect(r.state.calendarSync.synced.isEmpty)
        #expect(r.state.calendarSync.provider == .apple)
        #expect(r.state.calendarSync.choice == .off)
    }

    @Test("switching from classes + exams to classes alone deletes the exam events ahead")
    func classesOnly() async throws {
        let r = try CalendarSyncRig(choice: .classesAndExams, penn: true, term: CalendarSyncFixtures.term)
        defer { r.cleanUp() }
        await r.pass([exam("a")])
        #expect(r.state.calendarSync.synced.count == 1)
        r.state.setCalendarChoice(.classes)
        await r.pass([exam("a")])
        #expect(r.backend.mutations.filter { $0.hasPrefix("delete") }.count == 1)
        #expect(r.state.calendarSync.synced.isEmpty)
        #expect(r.state.calendarSync.choice == .classes)
    }

    @Test("a calendar the student deleted is recreated once, with every event")
    func calendarDeleted() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        let firstCalendar = r.state.calendarSync.calendarID
        r.backend.calendarDeletedByStudent()
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        #expect(r.state.calendarSync.calendarID != firstCalendar)
        #expect(r.state.calendarSync.synced.count == 2)
        #expect(r.backend.mutations.filter { $0.hasPrefix("create") }.count == 4)
        #expect(r.backend.eventCount == 2)
        let again = r.backend.mutations
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        #expect(r.backend.mutations == again)
    }

    @Test("an idle pass still notices a deleted calendar")
    func idleCheck() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a")])
        r.backend.calendarDeletedByStudent()
        await r.pass([exam("a")])
        #expect(r.state.calendarSync.synced.count == 1)
        #expect(r.backend.eventCount == 1)
    }

    @Test("revoked: needs reconnect, no crash, and later passes do nothing")
    func revoked() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        r.backend.failNext("ensure", .revoked)
        await r.pass([exam("a")])
        #expect(r.state.calendarSync.needsReconnect)
        let ops = r.backend.ops
        await r.pass([exam("a")])
        #expect(r.backend.ops == ops)
        #expect(r.state.calendarSync.provider == .apple)
    }

    @Test("access withdrawn mid-pass is quiet too")
    func accessDenied() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        r.backend.failNext("create", .accessDenied)
        await r.pass([exam("a")])
        #expect(r.state.calendarSync.needsReconnect)
        #expect(r.state.calendarSync.synced.isEmpty)
    }

    @Test("an update whose event the student deleted is written again")
    func eventGone() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([exam("a")])
        let id = try #require(r.state.calendarSync.synced.values.first?.eventID)
        r.backend.deleteEventBehindTheBack(id)
        await r.pass([exam("a", day: 16)])
        let stored = try #require(r.state.calendarSync.synced.values.first?.eventID)
        #expect(stored != id)
        #expect(r.backend.eventDraft(stored) != nil)
    }

    @Test("a transient failure leaves the rest for the next pass")
    func transient() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        r.backend.failNext("create", .transient)
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        #expect(r.state.calendarSync.synced.isEmpty)
        #expect(r.state.calendarSync.needsReconnect == false)
        await r.pass([exam("a"), exam("b", course: "MATH 1400")])
        #expect(r.state.calendarSync.synced.count == 2)
    }

    @Test("a vanished calendar mid-pass is retried once")
    func calendarGoneMidPass() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        r.backend.failNext("create", .calendarGone)
        await r.pass([exam("a")])
        #expect(r.state.calendarSync.synced.count == 1)
    }

    @Test("two overlapping calls never interleave")
    func overlapping() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        r.backend.delayNanos = 30_000_000
        let items = [exam("a"), exam("b", course: "MATH 1400")]
        async let first: Void = r.pass(items)
        async let second: Void = r.pass(items + [exam("c", course: "PHYS 0151")])
        _ = await (first, second)
        #expect(r.backend.maxActive == 1)
        #expect(r.state.calendarSync.synced.count == 3)
        #expect(r.state.isCalendarSyncRunning == false)
    }

    @Test("not connected: nothing is touched")
    func notConnected() async throws {
        let r = try CalendarSyncRig(provider: nil)
        defer { r.cleanUp() }
        await r.pass([exam("a")])
        #expect(r.backend.ops.isEmpty)
    }
}

// MARK: Connect and disconnect

@MainActor
@Suite("CalendarSync connect and disconnect", .serialized)
struct CalendarSyncConnectionTests {
    typealias F = CalendarSyncFixtures

    @Test("a refused permission changes nothing")
    func refused() async throws {
        let r = try CalendarSyncRig(provider: nil, choice: .off)
        defer { r.cleanUp() }
        r.state.calendarConnector = { _ in false }
        #expect(await r.state.connectCalendar(.apple) == false)
        #expect(r.state.calendarSync == CalendarSyncState())
    }

    // Until Google was switched on (2026-12-19) this also pinned that a
    // Google connect was refused behind the placeholder id; the wiring suite
    // now pins that a placeholder id is unusable.
    @Test("connecting turns on exams, and a second app is refused while one is connected")
    func connects() async throws {
        let r = try CalendarSyncRig(provider: nil)
        defer { r.cleanUp() }
        r.state.calendarConnector = { _ in true }
        #expect(await r.state.connectCalendar(.apple))
        #expect(r.state.calendarSync.provider == .apple)
        #expect(r.state.calendarSync.choice == .exams)
        #expect(await r.state.connectCalendar(.google) == false)
        #expect(r.state.calendarSync.provider == .apple)
    }

    @Test("connecting Google turns on exams too")
    func connectsGoogle() async throws {
        let r = try CalendarSyncRig(provider: nil)
        defer { r.cleanUp() }
        r.state.calendarConnector = { _ in true }
        #expect(await r.state.connectCalendar(.google))
        #expect(r.state.calendarSync.provider == .google)
        #expect(r.state.calendarSync.choice == .exams)
    }

    @Test("reconnecting keeps the choice and the event map")
    func reconnect() async throws {
        let r = try CalendarSyncRig(choice: .exams)
        defer { r.cleanUp() }
        await r.pass([F.item("a", due: F.local(12, 15, 9))])
        r.backend.failNext("ensure", .revoked)
        await r.pass([F.item("a", due: F.local(12, 16, 9))])
        #expect(r.state.calendarSync.needsReconnect)
        r.state.calendarConnector = { _ in true }
        #expect(await r.state.connectCalendar(.apple))
        #expect(r.state.calendarSync.needsReconnect == false)
        #expect(r.state.calendarSync.synced.count == 1)
    }

    @Test("disconnect removing events calls removeCalendar once with the stored id and resets")
    func disconnectRemoving() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([F.item("a", due: F.local(12, 15, 9))])
        let id = try #require(r.state.calendarSync.calendarID)
        await r.state.disconnectCalendar(removingEvents: true)
        #expect(r.backend.ops.filter { $0.hasPrefix("removeCalendar") } == ["removeCalendar:\(id)"])
        #expect(r.state.calendarSync == CalendarSyncState())
        #expect(r.tokenDeletes.count == 1)
        #expect(r.defaults.data(forKey: CalendarSyncStateStore.key) == nil)
    }

    @Test("disconnect keeping events does not remove the calendar")
    func disconnectKeeping() async throws {
        let r = try CalendarSyncRig()
        defer { r.cleanUp() }
        await r.pass([F.item("a", due: F.local(12, 15, 9))])
        await r.state.disconnectCalendar(removingEvents: false)
        #expect(r.backend.ops.filter { $0.hasPrefix("removeCalendar") }.isEmpty)
        #expect(r.state.calendarSync.provider == nil)
        #expect(r.tokenDeletes.count == 1)
    }
}

// MARK: The stored state and the token

@Suite("CalendarSync store and token", .serialized)
struct CalendarSyncStoreTests {
    @Test("state round-trips through defaults and a bad blob reads as the default")
    func stateRoundTrip() {
        let suite = "CalendarSyncStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let state = CalendarSyncState(
            provider: .google, choice: .exams, calendarID: "cal",
            synced: ["exam:x": SyncedCalendarEvent(eventID: "e", contentHash: "h", lastDay: "2026-12-15")], needsReconnect: true)
        CalendarSyncStateStore.save(state, to: defaults)
        #expect(CalendarSyncStateStore.load(from: defaults) == state)
        defaults.set(Data("not json".utf8), forKey: CalendarSyncStateStore.key)
        #expect(CalendarSyncStateStore.load(from: defaults) == CalendarSyncState())
        defaults.set(Data(#"{"provider":"apple"}"#.utf8), forKey: CalendarSyncStateStore.key)
        #expect(CalendarSyncStateStore.load(from: defaults).provider == .apple)
    }

    @Test("the token codec round-trips and refuses an empty token")
    func tokenCodec() throws {
        let token = GoogleCalendarToken(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try #require(GoogleCalendarTokenStore.encode(token))
        #expect(GoogleCalendarTokenStore.decode(data) == token)
        let empty = try #require(GoogleCalendarTokenStore.encode(.init(accessToken: "", refreshToken: "r", expiresAt: .distantFuture)))
        #expect(GoogleCalendarTokenStore.decode(empty) == nil)
        #expect(GoogleCalendarTokenStore.decode(Data("junk".utf8)) == nil)
    }

    @Test("the Keychain store is inert under the test runner")
    func inert() {
        let token = GoogleCalendarToken(accessToken: "a", refreshToken: "r", expiresAt: .distantFuture)
        #expect(GoogleCalendarTokenStore.save(token) == false)
        #expect(GoogleCalendarTokenStore.load() == nil)
        GoogleCalendarTokenStore.delete()
    }
}
