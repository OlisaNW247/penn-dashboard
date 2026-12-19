import CryptoKit
import Foundation

/// One event Smooth wants on the student's calendar, independent of which
/// calendar (Apple or Google) it is written to.
///
/// `key` is the event's identity across passes and is deliberately not part
/// of `contentHash`: the hash answers "did anything the student sees change",
/// the key answers "which event is this". A moved exam keeps its key and
/// changes its hash, which is what turns it into an update, not a duplicate.
public struct CalendarEventDraft: Sendable, Hashable, Codable {
    public enum Timing: Sendable, Hashable, Codable {
        /// A local day, "yyyy-MM-dd".
        case allDay(day: String)
        case timed(start: Date, end: Date)
    }

    public struct WeeklyRecurrence: Sendable, Hashable, Codable {
        /// Inclusive, "yyyy-MM-dd".
        public let lastDay: String
        /// Sorted "yyyy-MM-dd" days with no meeting (breaks, holidays).
        public let skippedDays: [String]

        public init(lastDay: String, skippedDays: [String]) {
            self.lastDay = lastDay
            self.skippedDays = skippedDays
        }
    }

    public let key: String
    public let title: String
    public let location: String?
    public let timing: Timing
    public let recurrence: WeeklyRecurrence?
    public let timeZoneID: String

    public init(
        key: String, title: String, location: String?, timing: Timing,
        recurrence: WeeklyRecurrence?, timeZoneID: String
    ) {
        self.key = key
        self.title = title
        self.location = location
        self.timing = timing
        self.recurrence = recurrence
        self.timeZoneID = timeZoneID
    }

    /// SHA-256 hex over a canonical string of every field except `key`.
    /// Dates are integer seconds since 1970 so the string is the same on
    /// every launch and machine (a `Date` description is not).
    public var contentHash: String {
        var lines = ["title=\(title)", "location=\(location ?? "")", "zone=\(timeZoneID)"]
        switch timing {
        case .allDay(let day): lines.append("allDay=\(day)")
        case .timed(let start, let end):
            lines.append("timed=\(Int(start.timeIntervalSince1970.rounded()))-\(Int(end.timeIntervalSince1970.rounded()))")
        }
        if let recurrence {
            lines.append("weekly=until \(recurrence.lastDay) skip \(recurrence.skippedDays.joined(separator: ","))")
        } else {
            lines.append("weekly=none")
        }
        let digest = SHA256.hash(data: Data(lines.joined(separator: "\n").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// The last local day this event occupies.
    public var lastDay: String {
        if let recurrence { return recurrence.lastDay }
        switch timing {
        case .allDay(let day): return day
        case .timed(_, let end):
            return CalendarDay.string(for: end, in: TimeZone(identifier: timeZoneID) ?? .current)
        }
    }
}
