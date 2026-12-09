import SwiftUI

/// One tile of the more tab. The raw order of the cases is the order they are
/// shown in.
enum MoreTile: Hashable, CaseIterable {
    case sweeper, degree, profile, ambassador

    /// Lowercase and the whole of the tile's copy: the owner wants the least
    /// possible text on screen, so there are no captions.
    var title: String {
        switch self {
        case .sweeper: "sweeper"
        case .degree: "degree"
        case .profile: "profile"
        case .ambassador: "ambassador"
        }
    }

    var symbol: String {
        switch self {
        case .sweeper: "alarm.fill"
        case .degree: "stairs"
        case .profile: "person.crop.circle.fill"
        case .ambassador: ContentView.ambassadorBadgeSymbol
        }
    }

    /// Tomato for the Sweeper (the owner insisted it stays red), the stairs'
    /// own yellow for degree (`StairTiles.outlineColor`), teal for profile as
    /// its header button was, marigold for the ambassador medal.
    var accent: Color {
        switch self {
        case .sweeper: .smoothTomato
        case .degree: .smoothLemon
        case .profile: .smoothTeal
        case .ambassador: .smoothMarigold
        }
    }

    /// The glyph's colour: the accent's ink partner, since the pastel accents
    /// are fills and never text or glyphs (`RedesignTokens`).
    var accentInk: Color {
        switch self {
        case .sweeper: .smoothTomatoInk
        case .degree: .smoothLemonInk
        case .profile: .smoothTealInk
        case .ambassador: .smoothMarigoldInk
        }
    }

    var accessibilityLabel: String { self == .sweeper ? "Smooth Sweeper" : title }
}

/// The more tab (2026-12-08): a two-column grid of big tiles in the manner of
/// ChatGPT's. No page title. Stateless, so `ContentView` builds it on demand.
struct MoreGridView: View {
    let tiles: [MoreTile]
    /// The Sweeper's "new" dot, which leaves once its page has been opened.
    var sweeperUnseen = false
    let open: (MoreTile) -> Void

    /// Sweeper, degree (only where the degree feature is available), profile,
    /// and ambassador (only for a signed-in ambassador), in that order. A pure
    /// function so the rule is testable without rendering.
    static func tiles(degreeAvailable: Bool, ambassadorSignedIn: Bool) -> [MoreTile] {
        var result: [MoreTile] = [.sweeper]
        if degreeAvailable { result.append(.degree) }
        result.append(.profile)
        if ambassadorSignedIn { result.append(.ambassador) }
        return result
    }

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(tiles, id: \.self) { tile in
                    Button { open(tile) } label: { tileView(tile) }
                        .buttonStyle(MoreTilePressStyle())
                        .accessibilityLabel(tile.accessibilityLabel)
                }
            }
            .padding(.horizontal, 20)
            // About the dashboard header's height (18 above its 48pt title).
            .padding(.top, 18 + 48)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.smoothPaper)
    }

    private func tileView(_ tile: MoreTile) -> some View {
        // Drawn as `ContentView.headerButton` drew the squircles these tiles
        // replace: an 18% fill, a 48% stroke at 1.25pt, ink type and an
        // ink-partner glyph.
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(tile.accent.opacity(0.18))
            .overlay {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .stroke(tile.accent.opacity(0.48), lineWidth: 1.25)
            }
            .frame(height: 118)
            .overlay(alignment: .topLeading) {
                Text(tile.title)
                    .font(.lhfSans(19, weight: .medium))
                    .foregroundStyle(Color.smoothInk)
                    .padding(20)
            }
            .overlay(alignment: .bottomLeading) {
                Image(systemName: tile.symbol)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(tile.accentInk)
                    .padding(20)
            }
            .overlay(alignment: .topTrailing) {
                if tile == .sweeper && sweeperUnseen {
                    Circle()
                        .fill(Color.smoothTomatoInk)
                        .frame(width: 11, height: 11)
                        .overlay { Circle().stroke(Color.smoothPaper, lineWidth: 2) }
                        .padding(18)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    }
}

private struct MoreTilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
