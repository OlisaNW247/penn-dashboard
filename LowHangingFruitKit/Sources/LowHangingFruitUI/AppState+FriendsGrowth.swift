import Foundation
import LowHangingFruitKit

// Growth pieces of friends that need the app's state: the registration
// prompt's dismissal, the term digest and the widget's "friends today" count.
// The rules themselves are pure and live in the Kit (`FriendsGrowth.swift`).

extension AppState {
    /// `-LHFFriendsRegDemo`: pretends it is inside the registration window.
    var friendsRegDemoArgument: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-LHFFriendsRegDemo")
        #else
        return false
        #endif
    }

    /// `-LHFFriendsDigestDemo`: shows the term digest on the sample friends.
    var friendsDigestDemoArgument: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-LHFFriendsDigestDemo")
        #else
        return false
        #endif
    }

    /// The date the registration prompt judges: now, or Oct 25 of this year
    /// for the demo argument.
    func friendsRegistrationNow(_ now: Date = Date()) -> Date {
        guard friendsRegDemoArgument else { return now }
        let year = Calendar.current.component(.year, from: now)
        return Calendar.current.date(from: DateComponents(year: year, month: 10, day: 25, hour: 12)) ?? now
    }

    /// The window the student put the prompt away for; read in a `.task`.
    var friendsRegistrationDismissed: String? {
        friendsDefaults.string(forKey: FriendsRegistrationPrompt.dismissedKey)
    }

    func dismissFriendsRegistrationPrompt(window: String) {
        // The demo never writes, so the line comes back on the next launch.
        guard !friendsRegDemoArgument else { return }
        friendsDefaults.set(window, forKey: FriendsRegistrationPrompt.dismissedKey)
    }

    /// The prompt's data for the degree tab: who took the classes the student
    /// is planning, from the one `took` call, made from a `.task`. Nothing is
    /// asked outside the window or before setup is done. The demo adds the two
    /// classes the sample friends took, so it shows whatever the sample plan is.
    func friendsRegistrationLoad(plannedCodes: [String], now: Date)
        async -> (state: FriendsRegistrationPrompt.State, top: String?) {
        guard friendsAvailable else { return (.hidden, nil) }
        let setup = friendsSetup.isActive
        var count = 0
        var top: String?
        if setup, FriendsRegistrationPrompt.windowID(now: now) != nil {
            let codes = friendsRegDemoArgument ? plannedCodes + ["CIS 1200", "CIS 1210"] : plannedCodes
            let summary = FriendsRegistrationPrompt.summary(of: await friendsWhoTook(codes: codes))
            (count, top) = (summary.count, summary.topCode)
        }
        let state = FriendsRegistrationPrompt.state(
            now: now, setup: setup, tookCount: count, dismissed: friendsRegistrationDismissed)
        return (state, top)
    }

    // MARK: Term digest

    /// Called by the pass just before it publishes. At most one line per pass
    /// ("maya joined" wins, and a join still on screen holds the digest back),
    /// once per term, in the first 21 days of it. In app only: no notification.
    func recordFriendsTermDigest(snapshot: FriendsSnapshot, now: Date, joinedThisPass: Bool) {
        guard friendsAvailable, !friendsUsesFixtures else { return }
        let n = FriendsTermDigest.friendsInClasses(snapshot)
        guard let term = FriendsTermDigest.shouldShow(
            now: now, friendsInClasses: n,
            shownTerm: friendsDefaults.string(forKey: FriendsTermDigest.shownKey),
            joinedThisPass: joinedThisPass, joinedShowing: friendsJoinedNotice != nil) else { return }
        friendsDefaults.set(term, forKey: FriendsTermDigest.shownKey)
        friendsDigestNotice = FriendsCopy.termDigest(n)
    }

    func dismissFriendsDigestNotice() { friendsDigestNotice = nil }

    // MARK: Widget

    /// Distinct friends in classes with work due today, for the widget's quiet
    /// line. Nil when friends is unavailable or the student's switch is off, so
    /// the widget shows nothing; zero is a real answer. Counts only.
    func widgetFriendsToday(now: Date, calendar: Calendar = .current) -> Int? {
        guard friendsAvailable, !friendsUsesFixtures, friendsSetup.isActive else { return nil }
        let codes = Set((assignments + assessments + laterAssignments)
            .filter { !isFactCancelled($0) }
            .compactMap { assignment -> String? in
                guard let due = effectiveDueDate(for: assignment),
                      calendar.isDate(due, inSameDayAs: now) else { return nil }
                return assignment.course
            })
        return FriendsToday.count(friends: friends.friends, codes: codes)
    }
}
