import Foundation

// The foot of the stairs: the small tiled strip under the dashboard's list
// that opens degree mode, and the moment it opens with (yellow steps rise one
// by one, a ball climbs them to the step the student is on, then the overlay
// fades to the road). Where the ball stands is `StairPosition`. Everything here is pure: timings, which
// variant to play, where the foot may show and what its words are, and the
// tile layout. The views only draw what these functions say, so one test can
// pin the rules without a screen. The layout has no randomness on purpose: the
// stair must be the same stair every time it is drawn, or the overlay and the
// foot's strip would not match. Since the 2026-11-28 revision every tile is the
// same pure yellow (the owner's call), so a tile carries only its place.

public enum StairMomentVariant: Sendable, Equatable { case full, short, crossFade, none }

/// One instant of the moment. `rise` is the stair's linear progress through its
/// rising phase (0...1; each step eases itself, see `stepRise`). `ballStep` is
/// the ball's continuous place (1...current, fractional mid-hop, already
/// eased per hop) and `hop` the raw 0..1 progress inside the current hop, which
/// the view turns into the small arc. `goal` is the goal label's opacity and
/// `fade` the whole overlay's (1 while the stair stands, 0 once the road shows).
public struct StairMomentFrame: Sendable, Equatable {
    public let rise: Double
    public let ballVisible: Bool
    public let ballStep: Double
    public let hop: Double
    public let goal: Double
    public let fade: Double
    public let finished: Bool

    /// How many steps are solid yellow now: the ones the ball has landed on.
    /// The rest stay outlined, as in the foot.
    public var solidSteps: Int { ballVisible ? Int((ballStep + 1e-9).rounded(.down)) : 0 }
}

public enum StairMomentPlan {
    // The first moment of each term is slow on purpose, at the owner's word
    // ("simpler and longer", then "have the ball climb step by step"); the tap
    // and the watchdog mean it can never block the road. The numbers are one
    // timeline per variant: rise, climb (one hop per step), hold, fade.
    public static let fullRise = 1.3
    public static let fullHop = 0.48
    public static let fullHold = 0.8
    public static let fullFade = 0.6
    public static let fullCap = 5.5
    public static let shortRise = 0.25
    public static let shortHop = 0.24
    public static let shortHold = 0.45
    public static let shortFade = 0.45
    public static let shortCap = 2.8
    public static let crossFadeDuration = 0.18
    /// The watchdog is the longest moment's length plus this.
    public static let watchdogMargin = 0.8
    /// How long the goal label takes to fade in once the ball has landed.
    public static let goalFade = 0.25
    public static let columnsPerStep = 3
    /// How long one step takes to rise, as a share of the rising phase. The
    /// starts are spread evenly so the last step finishes with the phase.
    static let stepShare = 0.4

    /// VoiceOver gets no overlay (the push is the announcement), Reduce Motion
    /// a short cross-fade, and the long moment is spent once per term so it
    /// stays a small event and not a toll.
    public static func variant(
        voiceOver: Bool, reduceMotion: Bool, lastFullTermKey: String?, now: Date, calendar: Calendar
    ) -> StairMomentVariant {
        if voiceOver { return .none }
        if reduceMotion { return .crossFade }
        return lastFullTermKey == termKey(for: now, calendar: calendar) ? .short : .full
    }

    /// "2026-spring" (Jan-May), "2026-summer" (Jun-Jul), "2026-fall" (Aug-Dec).
    public static func termKey(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 0
        let month = parts.month ?? 1
        let season = month <= 5 ? "spring" : (month <= 7 ? "summer" : "fall")
        return "\(year)-\(season)"
    }

    private struct Timing {
        let rise: Double
        let hop: Double
        let hold: Double
        let fade: Double
        let hops: Int
        var climbEnd: Double { rise + hop * Double(hops) }
        var fadeStart: Double { climbEnd + hold }
        var duration: Double { fadeStart + fade }
    }

    /// A long climb shortens each hop so the whole moment fits its cap.
    private static func timing(_ variant: StairMomentVariant, current: Int) -> Timing? {
        let hops = max(0, current - 1)
        func make(_ rise: Double, _ hop: Double, _ hold: Double, _ fade: Double, _ cap: Double) -> Timing {
            let room = cap - rise - hold - fade
            let each = hops > 0 ? min(hop, max(0, room) / Double(hops)) : hop
            return Timing(rise: rise, hop: each, hold: hold, fade: fade, hops: hops)
        }
        switch variant {
        case .full: return make(fullRise, fullHop, fullHold, fullFade, fullCap)
        case .short: return make(shortRise, shortHop, shortHold, shortFade, shortCap)
        case .crossFade, .none: return nil
        }
    }

    public static func duration(variant: StairMomentVariant, current: Int) -> Double {
        switch variant {
        case .full, .short: return timing(variant, current: current)?.duration ?? 0
        case .crossFade: return crossFadeDuration
        case .none: return 0
        }
    }

    /// The longest any moment can run; the overlay's watchdog is this plus a margin.
    public static let longestDuration = fullCap
    public static var watchdog: Double { longestDuration + watchdogMargin }

    static func ease(_ x: Double) -> Double {
        let c = min(1, max(0, x))
        return c < 0.5 ? 4 * c * c * c : 1 - pow(-2 * c + 2, 3) / 2
    }

    static func easeOutCubic(_ x: Double) -> Double {
        let c = min(1, max(0, x))
        return 1 - pow(1 - c, 3)
    }

    /// Linear progress of a span running from `start` to `end` seconds.
    private static func linear(_ t: Double, _ start: Double, _ end: Double) -> Double {
        guard end > start else { return t >= end ? 1 : 0 }
        return min(1, max(0, (t - start) / (end - start)))
    }

    public static func frame(at t: Double, variant: StairMomentVariant, current: Int) -> StairMomentFrame {
        let current = max(1, current)
        switch variant {
        case .none:
            return StairMomentFrame(
                rise: 1, ballVisible: false, ballStep: 1, hop: 0, goal: 0, fade: 0, finished: true)
        case .crossFade:
            return StairMomentFrame(
                rise: 0, ballVisible: false, ballStep: 1, hop: 0, goal: 0,
                fade: 1 - ease(linear(t, 0, crossFadeDuration)), finished: t >= crossFadeDuration)
        case .full, .short:
            guard let tm = timing(variant, current: current) else {
                return StairMomentFrame(
                    rise: 1, ballVisible: false, ballStep: 1, hop: 0, goal: 0, fade: 0, finished: true)
            }
            let visible = t >= tm.rise
            var ballStep = 1.0
            var hop = 0.0
            if visible, tm.hops > 0 {
                let k = tm.hop > 0 ? min(Double(tm.hops), (t - tm.rise) / tm.hop) : Double(tm.hops)
                if k >= Double(tm.hops) {
                    ballStep = Double(current)
                } else {
                    let whole = k.rounded(.down)
                    let part = k - whole
                    ballStep = 1 + whole + ease(part)
                    hop = part
                }
            }
            return StairMomentFrame(
                rise: linear(t, 0, tm.rise),
                ballVisible: visible,
                ballStep: ballStep,
                hop: hop,
                goal: linear(t, tm.climbEnd, tm.climbEnd + goalFade),
                fade: 1 - ease(linear(t, tm.fadeStart, tm.duration)),
                finished: t >= tm.duration)
        }
    }

    /// How far step `step` of `stepCount` has risen (0...1, ease-out cubic) when
    /// the rising phase is at `rise` (0...1). Step 0 starts at rise 0, the last
    /// step reaches 1 exactly at rise 1, and starts are evenly spaced between.
    public static func stepRise(step: Int, stepCount: Int, rise: Double) -> Double {
        guard stepCount > 0 else { return 1 }
        let span = 1 - stepShare
        let start = stepCount > 1 ? Double(step) / Double(stepCount - 1) * span : 0
        return easeOutCubic((rise - start) / stepShare)
    }
}

/// One tile of the stair. Every tile is the same yellow, so a tile is only
/// where it stands: `rows` is the height of its step in tiles.
public struct StairTile: Sendable, Equatable {
    public let step: Int
    public let row: Int
    public let column: Int
    public let rows: Int
}

extension StairMomentPlan {
    /// Tiles for `stepCount` steps; step i has (i + 1) * rowsPerStep rows.
    public static func tiles(stepCount: Int, rowsPerStep: Int = 4) -> [StairTile] {
        guard stepCount > 0, rowsPerStep > 0 else { return [] }
        var out: [StairTile] = []
        for step in 0..<stepCount {
            let rows = (step + 1) * rowsPerStep
            for row in 0..<rows {
                for column in 0..<columnsPerStep {
                    out.append(StairTile(step: step, row: row, column: column, rows: rows))
                }
            }
        }
        return out
    }
}

public enum StairFootPlacement: Sendable, Equatable { case none, underList, quietUnderCelebration }

public enum StairFoot {
    public enum Tab: Sendable { case todo, all, prev }
    public enum Status: Sendable { case loading, error, caughtUp }

    public static func placement(
        featureAvailable: Bool, tab: Tab, sectionsEmpty: Bool, status: Status,
        awaitingCanvasCheck: Bool
    ) -> StairFootPlacement {
        guard featureAvailable, tab != .prev else { return .none }
        if !sectionsEmpty { return .underList }
        if status == .caughtUp && !awaitingCanvasCheck { return .quietUnderCelebration }
        return .none
    }

    // The words are a position and a goal, never a forecast: an earlier build
    // quoted the planner's finish term, which was often absent or wrong.

    /// "⚑ spring 2028"; the goal alone, as the quiet form prints it.
    static func goalText(_ position: StairPosition) -> String {
        "⚑ \(DegreePlanMath.termLabel(position.goalTermCode))"
    }

    /// The card's second line: "step 5 of 8 · ⚑ spring 2028". Nil with no position.
    public static func cardLine(_ position: StairPosition?) -> String? {
        guard let position else { return nil }
        return "step \(position.current) of \(position.total) · \(goalText(position))"
    }

    /// The quiet form's line under the stairs: "⚑ spring 2028 ↑", else "degree ↑".
    public static func quietLine(_ position: StairPosition?) -> String {
        guard let position else { return "degree ↑" }
        return "\(goalText(position)) ↑"
    }

    public static func accessibilityLabel(_ position: StairPosition?) -> String {
        guard let position else { return "degree" }
        return "degree, step \(position.current) of \(position.total), goal "
            + DegreePlanMath.termLabel(position.goalTermCode)
    }
}
