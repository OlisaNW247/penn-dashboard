import Foundation

/// What Smooth remembers about one event it wrote: the calendar's own id,
/// the hash of what was written (so an unchanged draft costs nothing) and
/// the last day it occupies (so a passed exam can be kept).
public struct SyncedCalendarEvent: Codable, Sendable, Hashable {
    public var eventID: String
    public var contentHash: String
    public var lastDay: String

    public init(eventID: String, contentHash: String, lastDay: String) {
        self.eventID = eventID
        self.contentHash = contentHash
        self.lastDay = lastDay
    }
}

public struct CalendarSyncPlan: Sendable, Equatable {
    public struct Update: Sendable, Equatable {
        public var eventID: String
        public var draft: CalendarEventDraft
        public init(eventID: String, draft: CalendarEventDraft) {
            self.eventID = eventID
            self.draft = draft
        }
    }

    public struct Delete: Sendable, Equatable {
        public var key: String
        public var eventID: String
        public init(key: String, eventID: String) {
            self.key = key
            self.eventID = eventID
        }
    }

    public var creates: [CalendarEventDraft]
    public var updates: [Update]
    public var deletes: [Delete]

    public init(creates: [CalendarEventDraft] = [], updates: [Update] = [], deletes: [Delete] = []) {
        self.creates = creates
        self.updates = updates
        self.deletes = deletes
    }

    public var isEmpty: Bool { creates.isEmpty && updates.isEmpty && deletes.isEmpty }
}

/// Diffs the events Smooth wants against the events it wrote. It only ever
/// speaks about ids in `synced`, so it can never touch an event the student
/// made themselves.
public enum CalendarSyncPlanner {
    public static func plan(desired: [CalendarEventDraft], synced: [String: SyncedCalendarEvent], today: String) -> CalendarSyncPlan {
        // First wins on a repeated key; never `uniqueKeysWithValues`, which traps.
        var wanted: [String: CalendarEventDraft] = [:]
        for draft in desired where wanted[draft.key] == nil { wanted[draft.key] = draft }

        var plan = CalendarSyncPlan()
        for key in wanted.keys.sorted() {
            guard let draft = wanted[key] else { continue }
            if let existing = synced[key] {
                if existing.contentHash != draft.contentHash {
                    plan.updates.append(.init(eventID: existing.eventID, draft: draft))
                }
            } else {
                plan.creates.append(draft)
            }
        }
        for key in synced.keys.sorted() where wanted[key] == nil {
            guard let existing = synced[key] else { continue }
            // A passed exam stays on the calendar: the dashboard stops listing
            // it, and that must never delete the student's record of it.
            if key.hasPrefix("exam:"), existing.lastDay < today { continue }
            plan.deletes.append(.init(key: key, eventID: existing.eventID))
        }
        return plan
    }

    public static func applying(
        _ plan: CalendarSyncPlan, createdIDs: [String: String], failedKeys: Set<String>,
        updatedIDs: [String: String] = [:], to synced: [String: SyncedCalendarEvent]
    ) -> [String: SyncedCalendarEvent] {
        var result = synced
        for draft in plan.creates where !failedKeys.contains(draft.key) {
            guard let id = createdIDs[draft.key] else { continue }
            result[draft.key] = SyncedCalendarEvent(eventID: id, contentHash: draft.contentHash, lastDay: draft.lastDay)
        }
        for update in plan.updates where !failedKeys.contains(update.draft.key) {
            result[update.draft.key] = SyncedCalendarEvent(
                // EventKit may have to recreate a repeating event to change it,
                // which gives it a new id; the new one is what must be stored.
                eventID: updatedIDs[update.draft.key] ?? update.eventID, contentHash: update.draft.contentHash, lastDay: update.draft.lastDay
            )
        }
        for delete in plan.deletes where !failedKeys.contains(delete.key) {
            result.removeValue(forKey: delete.key)
        }
        return result
    }
}
