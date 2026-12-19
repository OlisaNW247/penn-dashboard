import Foundation
import LowHangingFruitKit

// What the friends screens need beyond the actions in `AppState+Friends`:
// small reads and one wrapper, so a view never builds a list or talks to the
// network from `body`.

extension AppState {
    /// The setup rows (class sheet C1) show until every step is done.
    var friendsNeedsSetup: Bool { friendsSetup.nextStep != .done }

    /// Where a boop to this person stands, from the snapshot.
    func friendsBoopState(of id: String) -> FriendsBoopState {
        friends.friend(id: id)?.boop ?? .canSend
    }

    /// One tap on a boop button. Returns the one short line to show when it
    /// failed, nil when it went. A light haptic on send (iOS only).
    func friendsSendBoop(to id: String, emoji: String = "👋") async -> String? {
        let result = await boop(id, emoji: emoji)
        if let error = result.error { return FriendsCopy.message(for: error) }
        lhfHapticLight()
        return nil
    }

    /// Class-sheet rows for a code: who is in it now and who took it. One
    /// `took` call; the people in it now come from the snapshot or, for a
    /// planned class, from `took`'s `taking`.
    func friendsClassSheetData(code: String) async -> FriendsClassData {
        let tookCourse = await friendsWhoTook(codes: [code]).first
        var here = await friendsInCourse(code: code)
        if here.isEmpty, let taking = tookCourse?.taking { here = taking }
        let name = friends.friends(in: code).lazy.flatMap(\.shared)
            .first { FriendsCourseCode.normalize($0.code) == FriendsCourseCode.normalize(code) }?.name
        return FriendsClassData(here: here, took: tookCourse?.took ?? [], name: name)
    }

    /// The context the cards, filter and degree rows read.
    func friendsUIContext(index: FriendsCardIndex, open: @escaping (FriendsSheetTarget) -> Void) -> FriendsUIContext {
        FriendsUIContext(
            isOn: friendsAvailable,
            index: index,
            openClass: { code, mode in open(.classSheet(code: code, mode: mode)) },
            openFriend: { open(.friend(id: $0)) },
            loadTook: { [weak self] codes in await self?.friendsWhoTook(codes: codes) ?? [] })
    }
}

/// What the class sheet draws, loaded once in its `.task`.
struct FriendsClassData: Equatable {
    var here: [FriendsPerson] = []
    var took: [FriendsTook] = []
    var name: String?
}
