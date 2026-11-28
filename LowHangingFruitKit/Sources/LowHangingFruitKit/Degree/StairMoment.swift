import Foundation

// The foot of the stairs: the small tiled strip under the dashboard's list
// that opens degree mode, and the moment (a stair of tiles that turns and lies
// down as the road) it opens with. Everything here is pure: timings, which
// variant to play, where the foot may show and what its words are, and the
// tile layout. The views only draw what these functions say, so one test can
// pin the rules without a screen. The layout uses a fixed integer hash and no
// RNG on purpose: the stair must be the same stair every time it is drawn, or
// the overlay and the foot's strip would not match.

public enum StairMomentVariant: Sendable, Equatable { case full, short, crossFade, none }

public struct StairMomentFrame: Sendable, Equatable {
    public let assemble: Double
    public let turn: Double
    public let lie: Double
    public let road: Double
    public let tiles: Double
    public let finished: Bool
}

public enum StairMomentPlan {
    public static let fullDuration = 0.68
    public static let shortDuration = 0.32
    public static let crossFadeDuration = 0.18
    public static let watchdog = 0.8
    public static let columnsPerStep = 3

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

    /// Progress of a phase running from `start` to `end` seconds, eased.
    private static func phase(_ t: Double, _ start: Double, _ end: Double) -> Double {
        guard end > start else { return t >= end ? 1 : 0 }
        return ease((t - start) / (end - start))
    }

    public static func frame(at t: Double, variant: StairMomentVariant) -> StairMomentFrame {
        switch variant {
        case .none:
            return StairMomentFrame(assemble: 1, turn: 1, lie: 1, road: 1, tiles: 0, finished: true)
        case .crossFade:
            let r = phase(t, 0, 0.18)
            return StairMomentFrame(
                assemble: 0, turn: 0, lie: 0, road: r, tiles: 0, finished: t >= crossFadeDuration)
        case .full:
            return StairMomentFrame(
                assemble: phase(t, 0, 0.30), turn: phase(t, 0.30, 0.47), lie: phase(t, 0.43, 0.64),
                road: phase(t, 0.50, 0.68), tiles: 1 - phase(t, 0.56, 0.68),
                finished: t >= fullDuration)
        case .short:
            return StairMomentFrame(
                assemble: 1, turn: phase(t, 0, 0.14), lie: phase(t, 0.10, 0.26),
                road: phase(t, 0.14, 0.30), tiles: 1 - phase(t, 0.22, 0.32),
                finished: t >= shortDuration)
        }
    }
}

public struct StairTile: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case side, field, teal, cobalt, motif(Int), state }
    public let step: Int
    public let row: Int
    public let column: Int
    public let rows: Int
    public let kind: Kind
}

extension StairMomentPlan {
    /// A fixed integer mix of (step, row, column); no RNG, no platform hash.
    public static func mix(_ step: Int, _ row: Int, _ column: Int) -> Int {
        var h: UInt32 = 2166136261
        for v in [step, row, column, 7] {
            h = (h ^ UInt32(truncatingIfNeeded: v &+ 1)) &* 16777619
            h ^= h >> 13
        }
        return Int(h % 1000)
    }

    /// Tiles for `stepCount` steps; step i has (i + 1) * rowsPerStep rows.
    /// Yellow leads: the side band is red, the field lemon, with a few teal and
    /// cobalt tiles and eight geometric motifs.
    public static func tiles(stepCount: Int, rowsPerStep: Int = 4) -> [StairTile] {
        guard stepCount > 0, rowsPerStep > 0 else { return [] }
        var out: [StairTile] = []
        for step in 0..<stepCount {
            let rows = (step + 1) * rowsPerStep
            for row in 0..<rows {
                for column in 0..<columnsPerStep {
                    let h = mix(step, row, column)
                    let kind: StairTile.Kind
                    if column == 0 {
                        kind = h < 100 ? .field : .side
                    } else if row == 0 && column == 1 {
                        kind = .state
                    } else if row == 0 {
                        kind = .field
                    } else if h < 800 {
                        kind = .field
                    } else if h < 840 {
                        kind = .teal
                    } else if h < 880 {
                        kind = .cobalt
                    } else {
                        kind = .motif((h - 880) % 8)
                    }
                    out.append(StairTile(step: step, row: row, column: column, rows: rows, kind: kind))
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
