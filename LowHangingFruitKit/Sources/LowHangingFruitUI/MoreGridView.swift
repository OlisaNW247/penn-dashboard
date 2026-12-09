import SwiftUI

/// One thing the more tab opens. The raw order of the cases is the grid's
/// order, and `settings` is last because it is not a tile at all: it is the
/// gear at the top right, which calls the same `open` closure so
/// `ContentView.openMoreTile(_:)` routes every page of this tab in one place.
///
/// Until 2026-12-08 (evening) the grid had a "profile" tile and an
/// "ambassador" tile. Marco split Profile into "classes" and "reminders" and
/// moved everything else, ambassador mode included, behind the gear, the way
/// ChatGPT's grid page keeps its settings.
enum MoreTile: Hashable, CaseIterable {
    case sweeper, degree, classes, reminders, settings

    /// Lowercase and the whole of the tile's copy: the owner wants the least
    /// possible text on screen, so there are no captions.
    var title: String {
        switch self {
        case .sweeper: "sweeper"
        case .degree: "degree"
        case .classes: "classes"
        case .reminders: "reminders"
        case .settings: "settings"
        }
    }

    var symbol: String {
        switch self {
        case .sweeper: "alarm.fill"
        case .degree: "stairs"
        case .classes: "books.vertical.fill"
        case .reminders: "bell.fill"
        case .settings: "gearshape"
        }
    }

    /// Tomato for the Sweeper (the owner insisted it stays red), the stairs'
    /// own yellow for degree (`StairTiles.outlineColor`), teal for classes as
    /// the profile tile it replaces was (and the class list's own section
    /// is), cobalt for reminders as the notifications section is. The gear is
    /// the palette's neutral, `smoothMuted`: it sits exactly where the
    /// marigold megaphone sits on the home tab, so an accent there would read
    /// as the megaphone changing its glyph, and ChatGPT's gear is a plain
    /// grey control too.
    var accent: Color {
        switch self {
        case .sweeper: .smoothTomato
        case .degree: .smoothLemon
        case .classes: .smoothTeal
        case .reminders: .smoothCobalt
        case .settings: .smoothMuted
        }
    }

    /// The glyph's colour: the accent's ink partner, since the pastel accents
    /// are fills and never text or glyphs (`RedesignTokens`). The gear's
    /// glyph is ink, as every header button's is.
    var accentInk: Color {
        switch self {
        case .sweeper: .smoothTomatoInk
        case .degree: .smoothLemonInk
        case .classes: .smoothTealInk
        case .reminders: .smoothCobaltInk
        case .settings: .smoothInk
        }
    }

    var accessibilityLabel: String { self == .sweeper ? "Smooth Sweeper" : title }
}

/// The more tab (2026-12-08): a two-column grid of big tiles centred on the
/// page, and a settings gear at the top right, in the manner of ChatGPT's.
/// No page title. Stateless, so `ContentView` builds it on demand.
struct MoreGridView: View {
    let tiles: [MoreTile]
    /// The Sweeper's "new" dot, which leaves once its page has been opened.
    var sweeperUnseen = false
    let open: (MoreTile) -> Void

    /// Sweeper, degree (only where the degree feature is available), classes
    /// and reminders, in that order. A pure function so the rule is testable
    /// without rendering.
    ///
    /// `ambassadorSignedIn` is ignored since the ambassador tile went behind
    /// the gear (2026-12-08). It stays in the signature on purpose: the call
    /// in `ContentView.tabPages` passes it, and that expression is left
    /// byte-identical while other work on that view is in flight.
    static func tiles(degreeAvailable: Bool, ambassadorSignedIn: Bool) -> [MoreTile] {
        var result: [MoreTile] = [.sweeper]
        if degreeAvailable { result.append(.degree) }
        result += [.classes, .reminders]
        return result
    }

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    /// The header's metrics (`ContentView.dashboardPage`: 18pt above a title
    /// row as tall as its megaphone, 20pt from the edges), so the gear on this tab lands exactly
    /// where the megaphone sits on home, and the grid keeps the same height
    /// clear above and below it.
    private static let headerTop: CGFloat = 18
    private static let headerRow: CGFloat = ContentView.headerButtonSize
    private static let edge: CGFloat = 20
    private static let gearShape = RoundedRectangle(cornerRadius: ContentView.headerButtonSize * 0.32,
                                                    style: .continuous)

    var body: some View {
        GeometryReader { page in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(tiles, id: \.self) { tile in
                        Button { open(tile) } label: { tileView(tile) }
                            .buttonStyle(MoreTilePressStyle())
                            .accessibilityLabel(tile.accessibilityLabel)
                    }
                }
                .padding(.horizontal, Self.edge)
                // The header's height above and below, so the grid is centred
                // on the page exactly and, if it ever grows past the screen,
                // still starts clear of the gear.
                .padding(.vertical, Self.headerTop + Self.headerRow)
                // Centred, not hung from the top (Marco, 2026-12-08: "Center
                // everything in the last page"). At least the page's height,
                // so a short grid sits in the middle; a longer one scrolls.
                .frame(maxWidth: .infinity, minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .overlay(alignment: .topTrailing) { gearButton }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.smoothPaper)
    }

    /// The gear (2026-12-08), drawn the way `ContentView.headerButton` draws
    /// the megaphone: a 42pt squircle with an 18% fill and a 48% stroke at
    /// 1.25pt, touched at 44pt. Only this tab has it.
    private var gearButton: some View {
        Button { open(.settings) } label: {
            Image(systemName: MoreTile.settings.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(MoreTile.settings.accentInk)
                .frame(width: ContentView.headerButtonSize, height: ContentView.headerButtonSize)
                .background(Self.gearShape.fill(MoreTile.settings.accent.opacity(0.18)))
                .overlay { Self.gearShape.stroke(MoreTile.settings.accent.opacity(0.48), lineWidth: 1.25) }
                .contentShape(Self.gearShape.inset(by: -1))
        }
        .buttonStyle(MoreTilePressStyle())
        .accessibilityLabel(MoreTile.settings.accessibilityLabel)
        .frame(height: Self.headerRow)
        .padding(.top, Self.headerTop)
        .padding(.trailing, Self.edge)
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
