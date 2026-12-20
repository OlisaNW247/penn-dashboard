import Foundation

// The four growth pieces of friends that are plain rules: the registration
// prompt, the shareable schedule card, the widget's "friends today" line and
// the start-of-term digest. Nothing here reads a store, a clock or the
// network, so each edge can be tested with a fixed date.

// MARK: - Registration season prompt

/// One line on the degree tab while Penn's advance registration is near.
///
/// The windows are the same approximation `DegreeConversation.registrationTerm`
/// uses (Oct 20 to Nov 20 and Mar 20 to Apr 20, both ends inclusive), kept here
/// as month-day numbers so the two can be compared by a test. A wrong guess
/// costs one dismissible line, never a notification.
public enum FriendsRegistrationPrompt {
    public static let dismissedKey = "friendsRegistrationPromptDismissedV1"

    public enum State: Equatable, Sendable {
        case hidden
        /// "n friends took classes you're planning".
        case friends(count: Int, window: String)
        /// "see who took your classes", for a student who has not set up.
        case setup(window: String)

        public var window: String? {
            switch self {
            case .hidden: return nil
            case .friends(_, let window), .setup(let window): return window
            }
        }
    }

    /// "2026-fall-reg" for the Oct 20 to Nov 20 window, "2027-spring-reg" for
    /// Mar 20 to Apr 20; nil outside both. The id names the season the student
    /// is in when registering, so a dismissal lasts exactly one window.
    public static func windowID(now: Date, calendar: Calendar = .current) -> String? {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        let monthDay = month * 100 + day
        if monthDay >= 1020 && monthDay <= 1120 { return "\(year)-fall-reg" }
        if monthDay >= 320 && monthDay <= 420 { return "\(year)-spring-reg" }
        return nil
    }

    /// `setup` is whether friends is set up and showing the student;
    /// `tookCount` how many distinct friends took classes they are planning;
    /// `dismissed` the window id the student already put away.
    public static func state(now: Date, calendar: Calendar = .current, setup: Bool, tookCount: Int,
                             dismissed: String?) -> State {
        guard let window = windowID(now: now, calendar: calendar), dismissed != window else { return .hidden }
        if !setup { return .setup(window: window) }
        return tookCount > 0 ? .friends(count: tookCount, window: window) : .hidden
    }

    /// Distinct friends across the planned classes' "took it" lists, and the
    /// class with the most of them (ties: the first listed), which a tap opens.
    public static func summary(of courses: [FriendsTookCourse]) -> (count: Int, topCode: String?) {
        var people = Set<String>()
        var top: (code: String, n: Int)?
        for course in courses {
            let ids = Set(course.took.map(\.id))
            people.formUnion(ids)
            if !ids.isEmpty, ids.count > (top?.n ?? 0) { top = (course.code, ids.count) }
        }
        return (people.count, top?.code)
    }
}

// MARK: - Shareable schedule card

/// What the story-size card shows: the term and the class codes, nothing else.
/// No names, times, rooms or difficulty figures, because the picture leaves the
/// phone into group chats and stories.
public struct FriendsScheduleCard: Equatable, Sendable {
    public static let maxCodes = 8
    /// 9:16, rendered at 360 x 640 points and scale 3.
    public static let pixelSize = (width: 1080, height: 1920)

    /// "spring 2027".
    public let termLabel: String
    /// Normal-form codes ("CIS 1210"), sorted, without duplicates, at most 8.
    public let codes: [String]

    /// `term` is a term code (as `DegreePlanMath` writes them). Codes that do
    /// not fit the server's shape, and the classes the student chose not to
    /// show (`hidden`, any spelling), are left out; the rest are sorted before
    /// the cap so which ones survive does not depend on the order given.
    public static func model(term: String, codes: [String], hidden: [String] = []) -> FriendsScheduleCard {
        let skip = Set(hidden.compactMap(FriendsCourseCode.normalize))
        let kept = Set(codes.compactMap(FriendsCourseCode.normalize)).subtracting(skip)
        let sorted = kept.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return FriendsScheduleCard(termLabel: DegreePlanMath.termLabel(term), codes: Array(sorted.prefix(maxCodes)))
    }

    public var isEmpty: Bool { codes.isEmpty }
}

// MARK: - Widget line

public enum FriendsToday {
    /// Distinct friends who share at least one of `codes` (any spelling).
    public static func count(friends: [FriendsFriend], codes: Set<String>) -> Int {
        let keys = Set(codes.compactMap(FriendsCourseCode.normalize))
        guard !keys.isEmpty else { return 0 }
        return friends.filter { friend in
            friend.shared.contains { FriendsCourseCode.normalize($0.code).map(keys.contains) ?? false }
        }.count
    }

    /// The widget's quiet line, nil for nothing to say.
    public static func line(_ n: Int?) -> String? {
        guard let n, n > 0 else { return nil }
        return "\(n) \(n == 1 ? "friend" : "friends") in today's classes"
    }
}

// MARK: - Start-of-term digest

public enum FriendsTermDigest {
    public static let shownKey = "friendsTermDigestShownV1"
    /// Days a term's digest stays possible, counted from its first day.
    public static let windowDays = 21

    /// "2026-fall" from Aug 25 and "2027-spring" from Jan 12, through the 21st
    /// day (so Aug 25 to Sep 14 and Jan 12 to Feb 1); nil otherwise.
    public static func termID(now: Date, calendar: Calendar = .current) -> String? {
        let parts = calendar.dateComponents([.year], from: now)
        guard let year = parts.year else { return nil }
        let today = calendar.startOfDay(for: now)
        for (month, day, name) in [(1, 12, "spring"), (8, 25, "fall")] {
            guard let start = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                  let end = calendar.date(byAdding: .day, value: windowDays, to: start) else { continue }
            if today >= start && today < end { return "\(year)-\(name)" }
        }
        return nil
    }

    /// Whether this pass shows the line. `joinedThisPass` and `joinedShowing`
    /// keep it out of the way of "maya joined", which always goes first.
    public static func shouldShow(now: Date, calendar: Calendar = .current, friendsInClasses: Int,
                                  shownTerm: String?, joinedThisPass: Bool, joinedShowing: Bool) -> String? {
        guard friendsInClasses > 0, !joinedThisPass, !joinedShowing,
              let term = termID(now: now, calendar: calendar), shownTerm != term else { return nil }
        return term
    }

    /// Friends with at least one shared class right now.
    public static func friendsInClasses(_ snapshot: FriendsSnapshot) -> Int {
        snapshot.friends.filter { !$0.shared.isEmpty }.count
    }

}
