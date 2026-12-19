import Foundation
import LowHangingFruitKit

/// What Smooth remembers about the student's calendar connection, in
/// `UserDefaults.lhf` under `calendarSyncStateV1`.
///
/// **No token, ever.** A Google token is a credential and lives only in the
/// Keychain (`GoogleCalendarTokenStore`); Apple has none. What is here is the
/// student's choice, which app is connected, the id of the calendar Smooth
/// made and the map from each event's key to the id and content hash Smooth
/// wrote, which is the whole of Smooth's authority over the calendar: it
/// speaks only about ids in `synced`.
struct CalendarSyncState: Codable, Equatable, Sendable {
    /// nil = not connected.
    var provider: CalendarProvider?
    var choice: CalendarSyncChoice = .off
    var calendarID: String?
    var synced: [String: SyncedCalendarEvent] = [:]
    /// Google revoked Smooth or Apple access was withdrawn. One quiet line on
    /// the Calendar page; no banner, no alert anywhere else.
    var needsReconnect: Bool = false

    init(provider: CalendarProvider? = nil, choice: CalendarSyncChoice = .off, calendarID: String? = nil,
         synced: [String: SyncedCalendarEvent] = [:], needsReconnect: Bool = false) {
        self.provider = provider
        self.choice = choice
        self.calendarID = calendarID
        self.synced = synced
        self.needsReconnect = needsReconnect
    }

    /// Field by field, so a field a later build adds (or an older one lacks)
    /// never costs the student their connection.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(CalendarProvider.self, forKey: .provider)
        choice = try c.decodeIfPresent(CalendarSyncChoice.self, forKey: .choice) ?? .off
        calendarID = try c.decodeIfPresent(String.self, forKey: .calendarID)
        synced = try c.decodeIfPresent([String: SyncedCalendarEvent].self, forKey: .synced) ?? [:]
        needsReconnect = try c.decodeIfPresent(Bool.self, forKey: .needsReconnect) ?? false
    }
}

enum CalendarSyncStateStore {
    static let key = "calendarSyncStateV1"

    /// A missing or unreadable blob is "not connected", never a crash.
    static func load(from defaults: UserDefaults) -> CalendarSyncState {
        guard let data = defaults.data(forKey: key),
              let state = try? JSONDecoder().decode(CalendarSyncState.self, from: data) else { return CalendarSyncState() }
        return state
    }

    static func save(_ state: CalendarSyncState, to defaults: UserDefaults) {
        if state == CalendarSyncState() {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: key)
        }
    }
}
