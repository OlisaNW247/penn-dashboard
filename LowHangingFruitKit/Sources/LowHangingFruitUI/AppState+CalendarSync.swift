import Foundation
import LowHangingFruitKit

// MARK: – Calendar sync, phone side
//
// What this file does: keeps a calendar named "Smooth" (in Apple Calendar or
// Google Calendar, the student's choice) in step with the exams on the
// dashboard and, where the term's dates are known, the student's own class
// meetings. It runs after each foreground refresh (`ContentView.
// settleAfterFetch`), from the phone, with the student's own access.
//
// The rules, each one earned by what the alternative would cost the student:
//  - Smooth touches only events whose ids it stored, in the calendar it
//    created. It never reads, lists or changes anything else
//    (`CalendarSyncPlanner` speaks only about ids in the map).
//  - A passed exam is kept: the dashboard stops listing it, and that must
//    not erase the student's record of it (the planner's rule).
//  - Never in preview or demo: fixture data must not write to a real calendar.
//  - Never from a background wake: this file is not named in
//    `BackgroundRefresh.swift`, and a test scans for that.
//  - Nothing goes to Smooth's backend.
//  - A revoked grant or withdrawn access is not an error to shout about: one
//    quiet line on the Calendar page (`needsReconnect`), and the pass stops.

extension AppState {

    // MARK: Availability

    /// Pure, so the gate is testable without flipping a compile-time flag.
    nonisolated static func calendarSyncAvailability(flag: Bool, fixture: Bool) -> Bool {
        flag && !fixture
    }

    /// Whether calendar sync exists for this install at all: the flag and
    /// real (not fixture) data. Exams work at any school; classes are a
    /// separate question (`calendarClassesAvailable`).
    var calendarSyncAvailable: Bool {
        Self.calendarSyncAvailability(flag: FeatureFlags.calendarSync, fixture: isUsingFixtureData)
    }

    private var calendarIsPenn: Bool {
        calendarIsPennForTesting ?? (canvasInstallation.id == CanvasInstallation.penn.id)
    }

    /// the "classes" switch is offered only on a Penn install, where the
    /// registrar's meetings are known, and only while a term's dates are
    /// known (`PennTermDates`).
    func calendarClassesAvailable(now: Date) -> Bool {
        calendarIsPenn && calendarTermProvider(now) != nil
    }

    var calendarClassesAvailable: Bool { calendarClassesAvailable(now: Date()) }

    // MARK: State

    func setCalendarSync(_ state: CalendarSyncState) {
        guard state != calendarSync else { return }
        calendarSync = state
        CalendarSyncStateStore.save(state, to: calendarSyncDefaults)
    }

    func setCalendarChoice(_ choice: CalendarSyncChoice) {
        var state = calendarSync
        guard state.provider != nil, state.choice != choice else { return }
        state.choice = choice
        setCalendarSync(state)
    }

    // MARK: Desired events

    /// The events Smooth wants on the calendar, from the dashboard's own
    /// list. Pure, so the parity with the cards is a test and not a hope.
    ///
    /// An exam is a card the dashboard draws as one (`ExamDetection.isExam`
    /// with the item's style override), unfinished and not cancelled by a
    /// fact, with a date. The caller passes `vm.items`, which is already
    /// deduplicated and in the dashboard's precedence order, so there is one
    /// draft per exam card by construction. The date is the card's own
    /// (`DashItem.due`, the student's edit included); a Registrar final also
    /// carries its end and room from the sitting the card snapshotted.
    nonisolated static func calendarDesiredDrafts(
        items: [DashItem], choice: CalendarSyncChoice, classesAvailable: Bool,
        classInputs: [CalendarEventBuilder.ClassInput], term: CalendarEventBuilder.TermDates?,
        now: Date, timeZone: TimeZone, classTimeZone: TimeZone
    ) -> [CalendarEventDraft] {
        let effective = choice.effective(classesAvailable: classesAvailable)
        var drafts: [CalendarEventDraft] = []
        if effective.includesExams {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            var exams: [CalendarEventBuilder.ExamInput] = []
            for item in items where !item.isCompleted && !item.isFactCancelled {
                guard let due = item.due,
                      ExamDetection.isExam(title: item.assignment.title, override: item.examStyleOverride)
                else { continue }
                let sitting = item.registrarFinal
                exams.append(.init(
                    sourceID: item.id, course: item.assignment.course, title: item.assignment.title,
                    start: due, isAllDay: AllDayDueMoment.isEndOfDay(due, calendar: calendar),
                    end: sitting.flatMap { RegistrarFinals.end(of: $0) },
                    // "room depends on your section" is the card's honest
                    // words, but not a place to write into a calendar.
                    room: (sitting?.section.isEmpty ?? true) ? nil : item.roomText))
            }
            drafts += CalendarEventBuilder.examDrafts(exams, now: now, timeZone: timeZone)
        }
        if effective.includesClasses, let term {
            drafts += CalendarEventBuilder.classDrafts(classInputs, term: term, timeZone: classTimeZone)
        }
        return drafts
    }

    /// The student's own meetings, class by class. With no known section a
    /// class contributes nothing (`CalendarEventBuilder.ownMeetings`).
    /// Only sites of the term being written (`courseIDsForClasses`).
    func calendarClassInputs(term: CalendarEventBuilder.TermDates?, now: Date) -> [CalendarEventBuilder.ClassInput] {
        guard let term else { return [] }
        let zone = TimeZone(identifier: "America/New_York") ?? .current
        let ids = CalendarEventBuilder.courseIDsForClasses(
            sites: canvasCourseSummaries().map { (courseID: $0.courseID, name: $0.name) },
            term: term, today: CalendarDay.string(for: now, in: zone))
        return WeeklyScheduleLine.entries(knowledge: courseKnowledge, courseIDs: ids).map {
            .init(code: $0.code, meetings: CalendarEventBuilder.ownMeetings($0.meetings, ownSections: $0.studentSections))
        }
    }

    // MARK: Connecting

    /// Asks for access (Apple) or signs in (Google). On success the app is
    /// connected with the default choice, exams, and the caller then runs a
    /// pass. A refusal changes nothing: the page just stays as it was.
    /// Reconnecting the same app after a revoke keeps the student's choice
    /// and the event map, so nothing is written twice.
    @discardableResult
    func connectCalendar(_ provider: CalendarProvider) async -> Bool {
        guard calendarSyncAvailable else { return false }
        let current = calendarSync
        let reconnecting = current.provider == provider && current.needsReconnect
        guard current.provider == nil || reconnecting else { return false }
        if provider == .google, !GoogleCalendarConfig.isReady { return false }
        guard await calendarConnector(provider) else { return false }

        // The student may have connected something else while a sheet was up.
        let live = calendarSync
        guard live.provider == nil || (live.provider == provider && live.needsReconnect) else { return false }
        if reconnecting {
            var state = live
            state.needsReconnect = false
            setCalendarSync(state)
        } else {
            setCalendarSync(CalendarSyncState(provider: provider, choice: CalendarSyncChoice.defaultWhenConnecting))
        }
        return true
    }

    /// Forgets the connection. With `removingEvents` the "Smooth" calendar
    /// goes too (best-effort); without it the calendar and its events stay,
    /// ownerless, for the student to keep or delete. The state is reset
    /// first so a pass still in flight drops its result instead of writing
    /// the map back.
    func disconnectCalendar(removingEvents: Bool) async {
        guard !isUsingFixtureData else { return }
        let old = calendarSync
        setCalendarSync(CalendarSyncState())
        lastGoogleCalendarCheckAt = nil
        if let provider = old.provider, let backend = calendarBackendFactory(provider) {
            if removingEvents, let id = old.calendarID {
                try? await backend.removeCalendar(id: id)
            }
            await backend.signOut()
        }
        calendarTokenDelete()
    }

    // MARK: The pass

    /// One sync of the calendar with the dashboard. Foreground only (its one
    /// caller is `ContentView.settleAfterFetch`), one at a time: a call that
    /// arrives mid-pass leaves the latest items and a flag, and the running
    /// pass goes round once more when it finishes.
    func calendarSyncPass(items: [DashItem], now: Date = Date()) async {
        guard calendarSyncAvailable, calendarSync.provider != nil, !calendarSync.needsReconnect else { return }
        calendarSyncLatestItems = items
        if isCalendarSyncRunning {
            calendarSyncRunAgain = true
            return
        }
        isCalendarSyncRunning = true
        defer { isCalendarSyncRunning = false }
        var next: [DashItem]? = items
        while let current = next {
            next = nil
            await runCalendarSyncOnce(items: current, now: now)
            if calendarSyncRunAgain {
                calendarSyncRunAgain = false
                next = calendarSyncLatestItems
            }
        }
    }

    private func runCalendarSyncOnce(items: [DashItem], now: Date) async {
        // The one retry a vanished calendar earns.
        for attempt in 0..<2 {
            guard calendarSyncAvailable, let provider = calendarSync.provider, !calendarSync.needsReconnect,
                  let backend = calendarBackendFactory(provider) else { return }
            var state = calendarSync
            let classesAvailable = calendarClassesAvailable(now: now)
            let term = calendarTermProvider(now)
            let effective = state.choice.effective(classesAvailable: classesAvailable)
            let desired = Self.calendarDesiredDrafts(
                items: items, choice: state.choice, classesAvailable: classesAvailable,
                classInputs: effective.includesClasses ? calendarClassInputs(term: term, now: now) : [], term: term,
                now: now, timeZone: .current,
                classTimeZone: TimeZone(identifier: "America/New_York") ?? .current)
            let today = CalendarDay.string(for: now, in: .current)
            var plan = CalendarSyncPlanner.plan(desired: desired, synced: state.synced, today: today)

            if plan.isEmpty {
                // Nothing to write. Still make sure the calendar is there, so
                // a student who deleted it gets it back: Apple's check is a
                // local call, Google's a request, so at most one an hour. With
                // nothing wanted there is nothing to put back.
                guard state.calendarID != nil, !desired.isEmpty else { return }
                if provider == .google {
                    if let last = lastGoogleCalendarCheckAt, now >= last, now.timeIntervalSince(last) < 3600 { return }
                    lastGoogleCalendarCheckAt = now
                }
            }

            do {
                let ensured = try await backend.ensureCalendar(existingID: state.calendarID)
                if ensured.created || ensured.id != state.calendarID {
                    // A new calendar: every stored event id points at nothing.
                    state.synced = [:]
                    plan = CalendarSyncPlanner.plan(desired: desired, synced: [:], today: today)
                }
                state.calendarID = ensured.id
                commitCalendarProgress(provider: provider, calendarID: state.calendarID, synced: state.synced)
                if plan.isEmpty { return }

                let result = await executeCalendarPlan(plan, backend: backend, calendarID: ensured.id)
                let merged = CalendarSyncPlanner.applying(
                    plan, createdIDs: result.created, failedKeys: result.failed,
                    updatedIDs: result.updated, to: state.synced)
                commitCalendarProgress(provider: provider, calendarID: ensured.id, synced: merged)
                switch result.fatal {
                case nil, .transient?, .eventGone?: return
                case .revoked?, .accessDenied?:
                    markCalendarNeedsReconnect(provider: provider)
                    return
                case .calendarGone?:
                    commitCalendarProgress(provider: provider, calendarID: nil, synced: [:])
                    if attempt == 0 { continue }
                    return
                }
            } catch let error as CalendarBackendError {
                switch error {
                case .revoked, .accessDenied:
                    markCalendarNeedsReconnect(provider: provider)
                    return
                case .calendarGone:
                    commitCalendarProgress(provider: provider, calendarID: nil, synced: [:])
                    if attempt == 0 { continue }
                    return
                case .eventGone, .transient:
                    return
                }
            } catch {
                return
            }
        }
    }

    private struct CalendarPlanResult {
        var created: [String: String] = [:]
        var updated: [String: String] = [:]
        var failed: Set<String> = []
        var fatal: CalendarBackendError?
    }

    /// Deletes, then updates, then creates. A failure stops the run (the
    /// network is probably down, or the access is gone) and leaves everything
    /// not yet done for the next pass: a key not finished is a failed key, so
    /// `CalendarSyncPlanner.applying` records only what really happened.
    private func executeCalendarPlan(
        _ plan: CalendarSyncPlan, backend: CalendarBackend, calendarID: String
    ) async -> CalendarPlanResult {
        var result = CalendarPlanResult()
        var done = Set<String>()
        let allKeys = Set(plan.deletes.map(\.key) + plan.updates.map(\.draft.key) + plan.creates.map(\.key))

        do {
            for delete in plan.deletes {
                do {
                    try await backend.delete(eventID: delete.eventID, calendarID: calendarID)
                } catch let error as CalendarBackendError where error == .eventGone {}
                done.insert(delete.key)
            }
            for update in plan.updates {
                do {
                    let id = try await backend.update(eventID: update.eventID, draft: update.draft, calendarID: calendarID)
                    result.updated[update.draft.key] = id
                } catch let error as CalendarBackendError where error == .eventGone {
                    // The student deleted that one event: write it again.
                    result.updated[update.draft.key] = try await backend.create(update.draft, calendarID: calendarID)
                }
                done.insert(update.draft.key)
            }
            for draft in plan.creates {
                result.created[draft.key] = try await backend.create(draft, calendarID: calendarID)
                done.insert(draft.key)
            }
        } catch let error as CalendarBackendError {
            result.fatal = error
        } catch {
            result.fatal = .transient
        }
        result.failed = allKeys.subtracting(done)
        return result
    }

    /// Writes the pass's progress onto the live state, only while the same
    /// app is still connected: a disconnect that happened mid-pass must not
    /// be undone by it. Only the fields the pass owns are touched, so a
    /// choice changed meanwhile survives.
    private func commitCalendarProgress(provider: CalendarProvider, calendarID: String?, synced: [String: SyncedCalendarEvent]) {
        var live = calendarSync
        guard live.provider == provider else { return }
        live.calendarID = calendarID
        live.synced = synced
        setCalendarSync(live)
    }

    private func markCalendarNeedsReconnect(provider: CalendarProvider) {
        var live = calendarSync
        guard live.provider == provider else { return }
        live.needsReconnect = true
        setCalendarSync(live)
    }

    // MARK: Live backends

    nonisolated static func liveCalendarBackend(for provider: CalendarProvider) -> CalendarBackend? {
        switch provider {
        case .apple:
            #if canImport(EventKit)
            return EventKitCalendarBackend.shared
            #else
            return nil
            #endif
        case .google:
            return GoogleCalendarConfig.isReady ? GoogleCalendarBackend() : nil
        }
    }

    static func liveCalendarConnect(_ provider: CalendarProvider) async -> Bool {
        switch provider {
        case .apple:
            #if canImport(EventKit)
            return await EventKitCalendarBackend.shared.requestAccess()
            #else
            return false
            #endif
        case .google:
            return await GoogleCalendarSignIn.run() == .connected
        }
    }
}

/// Every word the Calendar page and the onboarding block show, in one place
/// so a test can pin them. Lowercase, the fewest words that work.
enum CalendarSyncCopy {
    static let pageTitle = "Calendar"
    static let menuRow = "Calendar"
    static let prompt = "add your exams to your calendar?"
    static let apple = "apple calendar"
    static let google = "google calendar"
    static let choiceHeader = "show on calendar"
    static let examsToggle = "exams"
    static let classesToggle = "classes"
    static let disconnect = "disconnect"
    static let reconnectLine = "reconnect to keep your calendar updated"
    static let reconnect = "reconnect"
    static let removeTitle = "remove smooth's events from your calendar?"
    static let remove = "remove"
    static let keep = "keep"
    static let cancel = "cancel"
    /// Appended to the Canvas disconnect confirmation while a calendar is
    /// connected, so the one existing alert covers it.
    static let canvasDisconnectAddition = "also removes smooth's calendar."

    static func name(of provider: CalendarProvider) -> String {
        provider == .apple ? apple : google
    }

    /// Everything a student reads, lowercased by the title rows' own rule
    /// ("Calendar" is the page's title in the same capital the other pages use).
    static var all: [String] {
        [prompt, apple, google, choiceHeader, examsToggle, classesToggle, disconnect, reconnectLine, reconnect, removeTitle, remove,
         keep, cancel, canvasDisconnectAddition] + CalendarSyncChoice.allCases.map(\.label)
    }
}
