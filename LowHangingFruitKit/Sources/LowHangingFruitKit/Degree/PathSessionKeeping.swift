import Foundation

/// When to keep Path@Penn's session warm (2026-12-12). Pure: no clock, no
/// store. The page's token lives 24 hours in the page; the app keeps it in
/// the web view's own cookie store (`PathScripts.keepToken`) and pings Penn's
/// keepalive so a student who opens Degree finds it signed in. A sign-in is
/// only ever started here under live Duo trust and a usable saved PennKey,
/// so it can never be an unasked push.
public enum PathSessionKeeping {
    public static let keepAliveSpacing: TimeInterval = 30 * 60
    public static let warmSpacing: TimeInterval = 30 * 60
    public static let renewAfter: TimeInterval = 20 * 3600
    public static let tokenLifetime: TimeInterval = 23 * 3600

    public enum Action: Equatable, Sendable {
        case none, keepAlive, signIn, renew
    }

    public static func action(
        now: Date,
        tokenObtainedAt: Date?,
        lastKeepAlive: Date?,
        lastWarmAttempt: Date?,
        duoTrustLive: Bool,
        autoLoginUsable: Bool,
        serviceDownUntil: Date?
    ) -> Action {
        if let down = serviceDownUntil, down > now { return .none }
        let mayWarm = duoTrustLive && autoLoginUsable
            && (lastWarmAttempt.map { now.timeIntervalSince($0) >= warmSpacing } ?? true)
        guard let obtained = tokenObtainedAt,
              now.timeIntervalSince(obtained) < tokenLifetime
        else { return mayWarm ? .signIn : .none }
        if now.timeIntervalSince(obtained) >= renewAfter, mayWarm { return .renew }
        if let last = lastKeepAlive, now.timeIntervalSince(last) < keepAliveSpacing { return .none }
        return .keepAlive
    }
}
