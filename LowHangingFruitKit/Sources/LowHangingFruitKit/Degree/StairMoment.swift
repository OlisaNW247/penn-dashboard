import Foundation

// The foot of the stairs: the small tiled strip under the dashboard's list
// that opens degree mode, and the moment (yellow steps that rise one by one,
// then fade to the road) it opens with. Everything here is pure: timings, which
// variant to play, where the foot may show and what its words are, and the
// tile layout. The views only draw what these functions say, so one test can
// pin the rules without a screen. The layout has no randomness on purpose: the
// stair must be the same stair every time it is drawn, or the overlay and the
// foot's strip would not match. Since the 2026-11-28 revision every tile is the
// same pure yellow (the owner's call), so a tile carries only its place.

public enum StairMomentVariant: Sendable, Equatable { case full, short, crossFade, none }

/// One instant of the moment. `rise` is the stair's linear progress through its
/// rising phase (0...1; each step eases itself, see `stepRise`), `fade` is the
/// whole overlay's opacity (1 while the stair stands, 0 once the road shows).
public struct StairMomentFrame: Sendable, Equatable {
    public let rise: Double
    public let fade: Double
    public let finished: Bool
}

public enum StairMomentPlan {
    // 1.4 s is longer than the research's 600-800 ms ceiling, at the owner's
    // word ("simpler and longer"); the tap and the watchdog mean it can never
    // block the road.
    public static let fullDuration = 1.4
    public static let fullRiseEnd = 0.95
    public static let shortDuration = 0.7
    public static let shortRiseEnd = 0.42
    public static let crossFadeDuration = 0.18
    public static let watchdog = 1.8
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

    public static func duration(of variant: StairMomentVariant) -> Double {
        switch variant {
        case .full: return fullDuration
        case .short: return shortDuration
        case .crossFade: return crossFadeDuration
        case .none: return 0
        }
    }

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

    public static func frame(at t: Double, variant: StairMomentVariant) -> StairMomentFrame {
        switch variant {
        case .none:
            return StairMomentFrame(rise: 1, fade: 0, finished: true)
        case .crossFade:
            return StairMomentFrame(
                rise: 0, fade: 1 - ease(linear(t, 0, crossFadeDuration)), finished: t >= crossFadeDuration)
        case .full:
            return StairMomentFrame(
                rise: linear(t, 0, fullRiseEnd),
                fade: 1 - ease(linear(t, fullRiseEnd, fullDuration)),
                finished: t >= fullDuration)
        case .short:
            return StairMomentFrame(
                rise: linear(t, 0, shortRiseEnd),
                fade: 1 - ease(linear(t, shortRiseEnd, shortDuration)),
                finished: t >= shortDuration)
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

    public static func line(_ headline: DegreeRoadHeadline?) -> String? {
        guard let headline, case .finish(let term, _, let checked) = headline else { return nil }
        let label = DegreePlanMath.termLabel(term)
        return checked ? "would finish \(label)" : "your plan ends \(label)"
    }

    public static func trailing(_ headline: DegreeRoadHeadline?) -> String {
        if let headline, case .finish(_, let n, _) = headline {
            // semestersText says "5 semesters to go"; the foot has room for the
            // count only, so the trailing words are cut off.
            let text = DegreeRoad.semestersText(n)
            let short = text.hasSuffix(" to go") ? String(text.dropLast(6)) : text
            return "\(short) ↑"
        }
        return "degree ↑"
    }

    public static func quietLine(_ headline: DegreeRoadHeadline?) -> String {
        if let headline, case .finish(let term, _, _) = headline {
            return "\(DegreePlanMath.termLabel(term)) ↑"
        }
        return "degree ↑"
    }
}
