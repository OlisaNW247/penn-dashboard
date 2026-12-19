#if canImport(EventKit)
import EventKit
import Foundation
import LowHangingFruitKit

/// Apple Calendar through EventKit, on this phone.
///
/// **One calendar, named "Smooth", and nothing else.** Smooth creates it,
/// writes into it and removes it; every other calendar and every event in
/// one is out of bounds. The rule is enforced at each call and not by
/// convention: an event fetched by a stored id is touched only when its
/// calendar is the Smooth calendar, so even a recycled or wrong id can never
/// change or delete an event of the student's own. No method here enumerates
/// events outside the Smooth calendar (the one predicate query, for removing
/// a skipped class day, lists the Smooth calendar alone).
///
/// **Full access, not write-only.** iOS 17 offers write-only access, which
/// can add events but cannot read or change even the ones Smooth added, so a
/// moved exam could never be updated and a dropped one never deleted. Full
/// access is what the usage string asks for; Smooth reads only its own.
///
/// An actor because `EKEventStore` is not `Sendable` and its use belongs on
/// one executor. A single shared store: EventKit objects fetched from one
/// store must be saved through it.
actor EventKitCalendarBackend: CalendarBackend {
    static let shared = EventKitCalendarBackend()
    static let calendarTitle = "Smooth"

    private let store = EKEventStore()

    /// The system prompt, once; true on full access. Uses the
    /// completion-handler form: the async form would pass this actor's
    /// non-`Sendable` store into a nonisolated async call.
    func requestAccess() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            store.requestFullAccessToEvents { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: CalendarBackend

    func ensureCalendar(existingID: String?) async throws -> (id: String, created: Bool) {
        try requireAccess()
        if let existingID, store.calendar(withIdentifier: existingID) != nil {
            return (existingID, false)
        }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = Self.calendarTitle
        guard let source = preferredSource() else { throw CalendarBackendError.transient }
        calendar.source = source
        do {
            try store.saveCalendar(calendar, commit: true)
        } catch {
            throw CalendarBackendError.transient
        }
        return (calendar.calendarIdentifier, true)
    }

    func create(_ draft: CalendarEventDraft, calendarID: String) async throws -> String {
        try requireAccess()
        let calendar = try smoothCalendar(calendarID)
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        configure(event, from: draft)
        do {
            try store.save(event, span: draft.recurrence != nil ? .futureEvents : .thisEvent, commit: true)
        } catch {
            throw CalendarBackendError.transient
        }
        guard let id = event.eventIdentifier else { throw CalendarBackendError.transient }
        if let recurrence = draft.recurrence {
            for day in recurrence.skippedDays {
                try removeOccurrence(on: day, ofEventID: id, in: calendar, zone: zone(of: draft))
            }
        }
        return id
    }

    func update(eventID: String, draft: CalendarEventDraft, calendarID: String) async throws -> String {
        try requireAccess()
        let calendar = try smoothCalendar(calendarID)
        guard let event = store.event(withIdentifier: eventID),
              event.calendar?.calendarIdentifier == calendar.calendarIdentifier
        else { throw CalendarBackendError.eventGone }

        // A repeating event is removed and written again: changing a series'
        // times, end date or skipped days in place leaves detached
        // occurrences behind, and the new id is what the map must hold.
        if event.hasRecurrenceRules || draft.recurrence != nil {
            do {
                try store.remove(event, span: .futureEvents, commit: true)
            } catch {
                throw CalendarBackendError.transient
            }
            return try await create(draft, calendarID: calendarID)
        }
        configure(event, from: draft)
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            throw CalendarBackendError.transient
        }
        return event.eventIdentifier ?? eventID
    }

    func delete(eventID: String, calendarID: String) async throws {
        try requireAccess()
        // Only an event that is really in the Smooth calendar. A missing
        // event, or one the id now points at elsewhere, is left alone and
        // counts as done.
        guard let event = store.event(withIdentifier: eventID),
              event.calendar?.calendarIdentifier == calendarID else { return }
        do {
            try store.remove(event, span: event.hasRecurrenceRules ? .futureEvents : .thisEvent, commit: true)
        } catch {
            throw CalendarBackendError.transient
        }
    }

    func removeCalendar(id: String) async throws {
        try requireAccess()
        // Only a calendar still called "Smooth": a calendar that was renamed
        // or an id that now means something else is not ours to remove.
        guard let calendar = store.calendar(withIdentifier: id),
              calendar.title == Self.calendarTitle else { return }
        do {
            try store.removeCalendar(calendar, commit: true)
        } catch {
            throw CalendarBackendError.transient
        }
    }

    // MARK: Internals

    private func requireAccess() throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw CalendarBackendError.accessDenied
        }
    }

    private func smoothCalendar(_ id: String) throws -> EKCalendar {
        guard let calendar = store.calendar(withIdentifier: id) else { throw CalendarBackendError.calendarGone }
        return calendar
    }

    /// iCloud first, so the calendar follows the student to their other
    /// devices; else the phone's local source; else whatever their default
    /// calendar lives in. Sources are listed, never their events.
    private func preferredSource() -> EKSource? {
        store.sources.first { $0.sourceType == .calDAV && $0.title == "iCloud" }
            ?? store.sources.first { $0.sourceType == .local }
            ?? store.defaultCalendarForNewEvents?.source
    }

    private func zone(of draft: CalendarEventDraft) -> TimeZone {
        TimeZone(identifier: draft.timeZoneID) ?? .current
    }

    /// Writes the draft's fields onto `event`. No alarm is added: the
    /// student's own calendar defaults apply, and Smooth's reminders are the
    /// reminders page's business.
    private func configure(_ event: EKEvent, from draft: CalendarEventDraft) {
        let zone = zone(of: draft)
        event.title = draft.title
        event.location = draft.location
        switch draft.timing {
        case .allDay(let day):
            let start = CalendarDay.startOfDay(day, in: zone) ?? Date()
            event.isAllDay = true
            event.timeZone = nil
            event.startDate = start
            event.endDate = start
        case .timed(let start, let end):
            event.isAllDay = false
            event.timeZone = zone
            event.startDate = start
            event.endDate = end
        }
        event.recurrenceRules = nil
        if let recurrence = draft.recurrence, let last = CalendarDay.adding(days: 1, to: recurrence.lastDay),
           let midnight = CalendarDay.startOfDay(last, in: zone) {
            // Through the end of the last class day, in the draft's zone.
            let rule = EKRecurrenceRule(
                recurrenceWith: .weekly, interval: 1,
                end: EKRecurrenceEnd(end: midnight.addingTimeInterval(-1)))
            event.recurrenceRules = [rule]
        }
    }

    /// Removes one day's occurrence of a repeating event (a break or a
    /// holiday). The query is restricted to the Smooth calendar and one day.
    private func removeOccurrence(on day: String, ofEventID id: String, in calendar: EKCalendar, zone: TimeZone) throws {
        guard let start = CalendarDay.startOfDay(day, in: zone),
              let nextDay = CalendarDay.adding(days: 1, to: day),
              let end = CalendarDay.startOfDay(nextDay, in: zone) else { return }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: [calendar])
        for occurrence in store.events(matching: predicate)
        where occurrence.eventIdentifier == id && occurrence.calendar?.calendarIdentifier == calendar.calendarIdentifier {
            do {
                try store.remove(occurrence, span: .thisEvent, commit: true)
            } catch {
                throw CalendarBackendError.transient
            }
        }
    }
}
#endif
