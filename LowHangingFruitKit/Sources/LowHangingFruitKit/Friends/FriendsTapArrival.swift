import Foundation

/// Which pending tap gets the "peek" arrival animation, and the constants that
/// shape it. Pure: no store, no clock, so the rule and the timings are pinned
/// by tests and the view only reads them.
public enum FriendsTapArrival {
    public static let announcedKey = "friendsTapAnnouncedV1"
    public static let announcedCap = 200

    /// A tap has no id of its own on the wire, so the sender plus the second
    /// it was sent identifies it: the same friend tapping again later is a
    /// new arrival and plays again.
    public static func id(of tap: FriendsBoop) -> String {
        "\(tap.from)|\(Int(tap.at?.timeIntervalSince1970 ?? 0))"
    }

    /// The newest pending tap that was not announced yet, or nil. Only this
    /// one plays when several arrive together; the caller marks every pending
    /// tap announced, so the older ones simply show the bar as before.
    public static func next(pending: [FriendsBoop], announced: Set<String>) -> FriendsBoop? {
        pending
            .filter { !announced.contains(id(of: $0)) }
            .max { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) }
    }

    /// The remembered ids after adding some, oldest dropped past the cap, so
    /// the list in defaults cannot grow without bound.
    public static func remembered(_ existing: [String], adding ids: [String]) -> [String] {
        var out = existing.filter { !ids.contains($0) } + ids
        if out.count > announcedCap { out.removeFirst(out.count - announcedCap) }
        return out
    }
}

/// The peek's timing in one place (seconds, points, degrees), from the
/// owner's chosen web mock.
public enum FriendsTapPeekTiming {
    public static let slideIn = 0.45
    public static let waveStart = 0.45
    public static let waveDuration = 0.35
    public static let waveCount = 3
    public static let waveAngle = 28.0
    public static let tilt = -8.0
    public static let slideOutStart = 1.45
    public static let slideOut = 0.35
    /// When the held-back bar springs in.
    public static let barAt = 1.55
    public static let leanDelay = 0.1
    public static let leanDuration = 0.5
    public static let leanPoints = 5.0
    public static let avatarSize = 56.0
    /// Where on the screen's height the pair appears.
    public static let heightFraction = 0.36
    /// DEBUG replay delay after launch.
    public static let demoDelay = 1.5
}
