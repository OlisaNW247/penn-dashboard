import Foundation

/// Which colour word a class's Penn Course Review difficulty gets in degree
/// mode (Olisa, 2026-12-11: "colors should have meaning ... based off
/// difficulty"). Pure, so the cut points can be tested and read in one place.
///
/// The thresholds are this app's own cut points, chosen on 2026-12-11 against
/// Penn Course Review's 0 to 4 difficulty scale; they are not Penn's and
/// Penn Course Review calls no course "hard". Penn's figure is shown beside the
/// colour every time, so the colour is never the only signal.
///
///   under 2.0          easy
///   2.0 up to 2.75     moderate
///   2.75 up to 3.25    hard
///   3.25 and over      very hard
///   no figure          unknown
public enum DegreeDifficultyBand: String, Sendable, Equatable, CaseIterable {
    case unknown, easy, moderate, hard, veryHard

    public static let easyBelow = 2.0
    public static let moderateBelow = 2.75
    public static let hardBelow = 3.25

    public static func band(for difficulty: Double?) -> DegreeDifficultyBand {
        guard let value = difficulty, value.isFinite else { return .unknown }
        if value < easyBelow { return .easy }
        if value < moderateBelow { return .moderate }
        if value < hardBelow { return .hard }
        return .veryHard
    }

    /// The word the colour stands for, for the key and for VoiceOver.
    public var word: String {
        switch self {
        case .unknown: return "unrated"
        case .easy: return "easy"
        case .moderate: return "moderate"
        case .hard: return "hard"
        case .veryHard: return "very hard"
        }
    }

    /// The four rated bands in the order the key prints them.
    public static let keyOrder: [DegreeDifficultyBand] = [.easy, .moderate, .hard, .veryHard]
}
