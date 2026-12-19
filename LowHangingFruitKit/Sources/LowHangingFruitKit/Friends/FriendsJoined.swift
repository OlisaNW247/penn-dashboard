import Foundation

/// "maya joined": a confirmed friend the last pass did not have.
public struct FriendsJoinedNotice: Hashable, Sendable, Identifiable {
    /// The first new friend's id, whose sheet a tap opens.
    public let id: String
    public let text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

public enum FriendsJoined {
    public static let announcedKey = "friendsJoinedAnnouncedV1"
    public static let announcedCap = 500
    public static let identifierPrefix = "friends:joined:"

    public static func isJoinedIdentifier(_ identifier: String) -> Bool { identifier.hasPrefix(identifierPrefix) }

    /// Friends in `current` that `previous` did not hold and that were not
    /// announced before. Nothing on the first-ever fill (`previous` with no
    /// `updatedAt`), so a new install does not announce its whole list.
    public static func newFriends(previous: FriendsSnapshot, current: FriendsSnapshot,
                                  announced: Set<String>) -> [FriendsFriend] {
        guard previous.updatedAt != nil else { return [] }
        let had = Set(previous.friends.map(\.id))
        return current.friends.filter { !had.contains($0.id) && !announced.contains($0.id) }
    }

    /// "maya joined · in 2 of your classes", or just "maya joined" with no
    /// shared class; two or more names are joined with "and".
    public static func notice(for friends: [FriendsFriend], in snapshot: FriendsSnapshot) -> FriendsJoinedNotice? {
        guard let first = friends.first else { return nil }
        let names = friends.prefix(3).map { snapshot.shortName(of: $0.person) }
        var text = "\(FriendsNames.list(names)) joined"
        if friends.count == 1 {
            let classes = Set(first.shared.compactMap { FriendsCourseCode.normalize($0.code) }).count
            if classes > 0 { text += " \u{00B7} in \(classes) of your classes" }
        }
        return FriendsJoinedNotice(id: first.id, text: text)
    }

    /// The previous ids plus the new ones, oldest dropped past the cap.
    public static func remembered(_ existing: [String], adding ids: [String]) -> [String] {
        var out = existing.filter { !ids.contains($0) } + ids
        if out.count > announcedCap { out.removeFirst(out.count - announcedCap) }
        return out
    }

    /// A local notification only when the app is not in front: in front, the
    /// dashboard line already says it.
    public static func shouldNotify(appActive: Bool) -> Bool { !appActive }
}
