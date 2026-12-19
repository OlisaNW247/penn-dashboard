import Foundation
import LowHangingFruitKit

/// Why a calendar write did not happen, in the only terms the pass acts on.
enum CalendarBackendError: Error, Equatable {
    /// The student withdrew access (Apple) or no usable login is left.
    case accessDenied
    /// Google said the token is revoked or dead for good: sign in again.
    case revoked
    /// The "Smooth" calendar is gone (the student deleted it).
    case calendarGone
    /// The one event is gone (the student deleted it).
    case eventGone
    /// Anything that may work next time: offline, rate limited, a 5xx.
    case transient
}

/// A calendar Smooth writes into. Implementations touch **only** the Smooth
/// calendar and only events whose ids Smooth stored: nothing here lists,
/// reads or changes another calendar or another event.
protocol CalendarBackend: Sendable {
    /// Returns the Smooth calendar's id: `existingID` when it still exists,
    /// else a newly created one (`created` true, so every stored event id is
    /// meaningless and the caller starts its map again).
    func ensureCalendar(existingID: String?) async throws -> (id: String, created: Bool)
    func create(_ draft: CalendarEventDraft, calendarID: String) async throws -> String
    /// Returns the event's id afterwards (EventKit may have to recreate a
    /// repeating event to change it).
    func update(eventID: String, draft: CalendarEventDraft, calendarID: String) async throws -> String
    /// An event that is already gone counts as success.
    func delete(eventID: String, calendarID: String) async throws
    /// A calendar that is already gone counts as success.
    func removeCalendar(id: String) async throws
    /// Forgets the login behind this backend (Google: revoke and delete the
    /// token). A no-op for Apple, whose access is the system's to manage.
    func signOut() async
}

extension CalendarBackend {
    func signOut() async {}
}
