import Foundation
import LowHangingFruitKit

// Which friend taps already had their arrival animation. Kept apart from the
// other friends files so the one stored pair it needs is easy to find.

extension AppState {
    /// The ids announced so far. On disk for a real install; in demo and
    /// fixture mode memory only, so each demo launch plays the peek once.
    var friendsTapAnnouncedIDs: Set<String> {
        if friendsUsesFixtures { return friendsTapAnnouncedMemory }
        return Set(friendsDefaults.stringArray(forKey: FriendsTapArrival.announcedKey) ?? [])
    }

    func noteFriendsTapAnnounced(_ ids: [String]) {
        if friendsUsesFixtures {
            friendsTapAnnouncedMemory.formUnion(ids)
            return
        }
        let existing = friendsDefaults.stringArray(forKey: FriendsTapArrival.announcedKey) ?? []
        friendsDefaults.set(FriendsTapArrival.remembered(existing, adding: ids),
                            forKey: FriendsTapArrival.announcedKey)
    }

    /// Whether the dark bar for this tap may show: only after the tap was
    /// announced (the peek has started or was skipped) and not while held.
    func friendsTapBarMayShow(_ tap: FriendsBoop) -> Bool {
        let id = FriendsTapArrival.id(of: tap)
        return friendsTapAnnouncedIDs.contains(id) && friendsTapHeldID != id
    }
}
