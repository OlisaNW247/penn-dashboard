import Foundation
import UserNotifications
import LowHangingFruitKit

// Growth pieces of friends: who joined, and who could be invited. Everything
// here is a no-op while `friendsAvailable` is false.

extension AppState {
    // MARK: "maya joined"

    private var friendsAnnounced: [String] {
        friendsDefaults.stringArray(forKey: FriendsJoined.announcedKey) ?? []
    }

    /// Called by the pass just before it publishes: finds friends the last
    /// snapshot lacked, remembers them as announced (so a later pass, a
    /// relaunch or a leave-and-return never says it twice), and queues the
    /// dashboard line and the local notification. Nothing on a first fill.
    @discardableResult
    func recordFriendsJoined(previous: FriendsSnapshot, current: FriendsSnapshot) -> Bool {
        guard friendsAvailable else { return false }
        let joined = FriendsJoined.newFriends(previous: previous, current: current,
                                              announced: Set(friendsAnnounced))
        guard let notice = FriendsJoined.notice(for: joined, in: current) else { return false }
        friendsDefaults.set(FriendsJoined.remembered(friendsAnnounced, adding: joined.map(\.id)),
                            forKey: FriendsJoined.announcedKey)
        friendsJoinedNotice = notice
        friendsJoinedToNotify.append(notice)
        return true
    }

    /// Posts the queued joins as local notifications when the app is not in
    /// front. Same rules as the Duo notice: reminders on, permission already
    /// given, never a prompt. The queue is emptied either way: a join that
    /// could not be posted is still on the dashboard line.
    func postFriendsJoinedNoticesIfDue(scheduler: NotificationScheduler, appActive: Bool) async {
        let queued = friendsJoinedToNotify
        friendsJoinedToNotify = []
        guard friendsAvailable, !friendsUsesFixtures, FriendsJoined.shouldNotify(appActive: appActive),
              !queued.isEmpty else { return }
        for notice in queued { await scheduler.postFriendsJoinedNotification(notice) }
    }

    func dismissFriendsJoinedNotice() { friendsJoinedNotice = nil }

    // MARK: Not on Smooth yet

    /// Reads the address book (only when the student already allowed it) and
    /// works out who to offer an invite to. The cards are dropped after this;
    /// the names live in `friendsInvitable` for this run and nowhere else.
    func friendsLoadInvitable() async {
        guard friendsAvailable else { return }
        if friendsUsesFixtures {
            if friendsInvitable.isEmpty { friendsInvitable = SampleData.friendsInvitable() }
            return
        }
        guard friendsContacts.authorization == .authorized,
              let cards = try? await friendsContacts.readContacts() else { return }
        friendsInvitable = FriendsNotOnSmooth.make(
            cards: cards, friends: friends.friends.map(\.person), candidates: friends.candidates,
            answeredFor: Set(friends.questions.map(\.savedName)).union(friendsConfirmedSavedNames))
    }

    /// The composer said it sent: the row reads "invited" until the app quits.
    func friendsMarkInvited(_ id: String) {
        friendsInvited.insert(id)
        friendsStartFastMatching()
    }

    /// Someone may be about to join because of this student (they just set
    /// up, or just sent an invite): upload contacts on the faster spacing for
    /// a few days, since the server cannot remember a number that is not yet
    /// a student's and only a fresh upload finds the friend once they join.
    func friendsStartFastMatching(now: Date = Date()) {
        friendsDefaults.set(now.addingTimeInterval(FriendsPassRules.fastMatchWindow).timeIntervalSince1970,
                            forKey: Self.friendsFastMatchUntilKey)
    }

    /// What a class invite or a chat line carries, in one place so the three
    /// buttons agree: the link the student sends and their first name.
    func friendsInviteLink(code: String?) -> URL {
        FriendsInvite.shareURL(code: code, firstName: friendsSetup.firstName)
    }
}
