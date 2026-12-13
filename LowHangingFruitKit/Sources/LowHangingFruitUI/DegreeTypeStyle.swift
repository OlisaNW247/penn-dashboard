import SwiftUI
import LowHangingFruitKit

// Degree mode's type and colour, in one place so the pages cannot drift.
//
// 2026-12-11, Olisa, looking at the Alarm page (`SweeperView`): "the more like
// softer font is like bigger ... the fonts in the red on the alarm page are
// like more like robotic. Have that be the smaller fonts in the degree mode".
// So the soft sans (Satoshi through `lhfSans` / `lhfSerif`) carries every
// value, class code and title, and Space Mono is kept for the small labels
// and captions only. Each helper below copies the Alarm page's own call:
//   class row        `.lhfSans(15, weight: .semibold)`       -> degreeCode
//   big item title   `.lhfSerif(18)`                          -> unchanged `lhfSerif`
//   small label      `.lhfMono(10, weight: .semibold)` + `.tracking(0.8)` -> degreeLabel
//   small caption    `.lhfMono(11)`                           -> degreeCaption
//
// The second half is colour: a class code in a schedule is drawn in the ink of
// its Penn Course Review difficulty band, using only `...Ink` tokens and the
// muted ink (pastel accents are fills, never type). Colour never stands alone:
// the number is drawn beside the code and VoiceOver is given the band word.

extension Font {
    /// A class code in a row: the Alarm page's class-row call.
    static func degreeCode(_ size: CGFloat = 15) -> Font { .lhfSans(size, weight: .semibold) }
    /// A figure that is a value (a credit count, a difficulty number).
    static func degreeValue(_ size: CGFloat = 17, weight: Font.Weight = .semibold) -> Font {
        .lhfSans(size, weight: weight)
    }
}

extension View {
    /// The Alarm page's small section label: Space Mono semibold, tracked 0.8.
    func degreeLabel(_ size: CGFloat = 10) -> some View {
        font(.lhfMono(size, weight: .semibold)).tracking(0.8)
    }
    /// The Alarm page's small caption (its subtitle under a class): Space Mono regular.
    func degreeCaption(_ size: CGFloat = 11) -> some View {
        font(.lhfMono(size))
    }
}

extension DegreeDifficultyBand {
    /// Ink only, so light and dark both read: easy teal, moderate the
    /// yellow-olive, hard the amber, very hard tomato, unrated the muted ink.
    var ink: Color {
        switch self {
        case .unknown: return Color.smoothMuted
        case .easy: return Color.smoothTealInk
        case .moderate: return Color.smoothLemonInk
        case .hard: return Color.smoothMarigoldInk
        case .veryHard: return Color.smoothTomatoInk
        }
    }
}

extension AppState {
    /// One course's difficulty from the reviews the degree pages read, nil when
    /// unrated or when ratings are not showing.
    func degreeDifficulty(forCode code: String) -> Double? {
        guard degreeShowsDifficulty else { return nil }
        return DegreeTermSummary.difficulty(for: code, in: degreeReviewIndex)
    }

    /// The ink of a class code: its difficulty band when ratings are showing,
    /// plain ink otherwise (never the class's own accent here).
    func degreeCodeInk(forCode code: String) -> Color {
        degreeShowsDifficulty
            ? DegreeDifficultyBand.band(for: degreeDifficulty(forCode: code)).ink
            : Color.smoothInk
    }
}

/// A credit count: the figure as a soft-sans value, "cu" as the small mono unit.
struct DegreeCuFigure: View {
    let text: String
    var size: CGFloat = 17
    var tint: Color = .smoothInk
    var weight: Font.Weight = .semibold

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(text).font(.degreeValue(size, weight: weight))
            Text("cu").degreeCaption(max(9, size * 0.6))
        }
        .foregroundStyle(tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text) cu")
    }
}

/// The one line a term carries (2026-12-12, Olisa's declutter: "less
/// cluttered and a lot more minimalist"): "3 cu · 3.3", the figure after the
/// dot in its band's ink, no caption and no tilde. The credits go tomato when
/// the term is over Penn's limit. Either part is left out when unknown.
struct DegreeCuDifficultyLine: View {
    let summary: DegreeTermSummary
    let showsDifficulty: Bool
    var size: CGFloat = 15
    var creditsTint: Color = .smoothInk
    var weight: Font.Weight = .semibold

    var body: some View {
        let credits = summary.creditsText
        let figure = summary.difficultyFigure(showsDifficulty: showsDifficulty)
        HStack(spacing: 5) {
            if let credits {
                Text(credits).foregroundStyle(creditsTint)
            }
            if credits != nil, figure != nil {
                Text("·").foregroundStyle(Color.smoothMuted)
            }
            if let figure {
                Text(figure)
                    .foregroundStyle(DegreeDifficultyBand.band(for: summary.averageDifficulty).ink)
            }
        }
        .font(.degreeValue(size, weight: weight))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(summary, showsDifficulty: showsDifficulty))
    }

    /// "3 cu, average difficulty 3.3, very hard".
    static func label(_ summary: DegreeTermSummary, showsDifficulty: Bool) -> String {
        var parts: [String] = []
        if let credits = summary.creditsText { parts.append(credits) }
        if showsDifficulty {
            parts.append(summary.averageDifficulty.map {
                "average difficulty \(CourseReviewText.oneDecimal($0)), \(DegreeDifficultyBand.band(for: $0).word)"
            } ?? "average difficulty unknown")
        }
        return parts.joined(separator: ", ")
    }
}

/// The one rule for how a schedule row's state is drawn, so every place
/// agrees (2026-12-12, Olisa chose option B: "instead of 'registered' versus
/// 'planned' written out ... a more discreet visual way"): a class Penn holds
/// or recorded keeps the semibold code at full strength; a planned one is the
/// regular weight at about 0.6 opacity, keeping its difficulty colour. The
/// word is not printed; VoiceOver and the opened row still say it.
enum DegreeRowWeight {
    static let plannedOpacity: Double = 0.6

    static func opacity(planned: Bool) -> Double { planned ? plannedOpacity : 1 }
    static func valueWeight(planned: Bool) -> Font.Weight { planned ? .regular : .semibold }
}

extension Font {
    /// A class code in a row, lighter when the class is only planned.
    static func degreeCode(_ size: CGFloat = 15, planned: Bool) -> Font {
        .lhfSans(size, weight: planned ? .regular : .semibold)
    }
}
