import SwiftUI

/// One thing the more tab opens. The raw order of the cases is the grid's
/// order, and `settings` is last because it is not a tile at all: it is the
/// gear at the top right, which calls the same `open` closure so
/// `ContentView.openMoreTile(_:)` routes every page of this tab in one place.
///
/// Until 2026-12-08 (evening) the grid had a "profile" tile and an
/// "ambassador" tile. Marco split Profile into "classes" and "reminders" and
/// moved everything else, ambassador mode included, behind the gear, the way
/// ChatGPT's grid page keeps its settings. A calendar tile is decided and
/// arrives at merge (2026-12-09); the grid below is laid out for five.
enum MoreTile: Hashable, CaseIterable {
    case sweeper, degree, classes, reminders, calendar, settings

    /// The whole of the tile's copy, capitalised. The app writes its labels
    /// in lower case everywhere else; this page is the one exception, by the
    /// owner's word on 2026-12-09 ("I would capitalize each one"), because
    /// these are names of places, set large, like ChatGPT's grid.
    var title: String {
        switch self {
        case .sweeper: "Sweeper"
        case .degree: "Degree"
        case .classes: "Classes"
        case .reminders: "Reminders"
        case .calendar: "Calendar"
        case .settings: "Settings"
        }
    }

    /// What a tile draws: one of Apple's colour emoji, large, on a neutral
    /// tile, the way ChatGPT's grid page sets a full-colour icon on a plain
    /// tile (2026-12-09, Marco: "higher level emojis", then, of the first
    /// set, "the current emojis are pretty bad"). Each was picked from a
    /// contact sheet of four candidates per tile rendered at tile size, light
    /// and dark. The siren beat the broom, the alarm clock and sparkles for
    /// the Sweeper: it is the loud one, and red as the owner wants the
    /// Sweeper; the broom is a thin diagonal that leaves the tile empty, and
    /// he threw out a broom in November. The backpack beat books, a pencil
    /// and a memo for classes (it has the others' weight and says student).
    /// The cap beat a scroll, a columned building and a graduate; the bell
    /// beat a service bell, the alarm clock and a megaphone (home's
    /// announcements button is a megaphone). The calendar, when its tile
    /// lands, is the spiral pad, because the other two print "JUL 17", a
    /// date that is wrong on every day but one. The gear has none: it is
    /// drawn from `symbol` like the header button it mirrors.
    ///
    /// Two other treatments lost to emoji: SF Symbols in palette colours on
    /// accent gradients (still the symbol set he had called basic, only
    /// tinted), and pixel-art icons drawn like the wizard's owl (at 16
    /// pixels they read rough next to real type).
    var emoji: String {
        switch self {
        case .sweeper: "🚨"
        case .degree: "🎓"
        case .classes: "🎒"
        case .reminders: "🔔"
        case .calendar: "🗓️"
        case .settings: ""
        }
    }

    /// The SF Symbol for each page. Only the gear draws one now; the tiles'
    /// names are kept because they are this enum's record of what each page
    /// is (the header buttons these tiles replaced drew them, and the tests
    /// pin the Sweeper's alarm).
    var symbol: String {
        switch self {
        case .sweeper: "alarm.fill"
        case .degree: "stairs"
        case .classes: "books.vertical.fill"
        case .reminders: "bell.fill"
        case .calendar: "calendar"
        case .settings: "gearshape"
        }
    }

    /// Tomato for the Sweeper (the owner insisted it stays red), the stairs'
    /// own yellow for degree (`StairTiles.outlineColor`), teal for classes as
    /// the profile tile it replaces was (and the class list's own section
    /// is), cobalt for reminders as the notifications section is. Since the
    /// tiles went neutral (2026-12-09) the accent is the wash a tile takes
    /// while it is pressed. The gear is the palette's neutral, `smoothMuted`:
    /// it sits exactly where the marigold megaphone sits on the home tab, so
    /// an accent there would read as the megaphone changing its glyph, and
    /// ChatGPT's gear is a plain grey control too.
    var accent: Color {
        switch self {
        case .sweeper: .smoothTomato
        case .degree: .smoothLemon
        case .classes: .smoothTeal
        case .reminders: .smoothCobalt
        case .calendar: CalendarPage.accent
        case .settings: .smoothMuted
        }
    }

    /// The accent's ink partner, since the pastel accents are fills and
    /// never text or glyphs (`RedesignTokens`). The gear's glyph is ink, as
    /// every header button's is.
    var accentInk: Color {
        switch self {
        case .sweeper: .smoothTomatoInk
        case .degree: .smoothLemonInk
        case .classes: .smoothTealInk
        case .reminders: .smoothCobaltInk
        case .calendar: .smoothGrapeInk
        case .settings: .smoothInk
        }
    }

    var accessibilityLabel: String { self == .sweeper ? "Smooth Sweeper" : title }
}

/// How the tiles break into rows and how tall a row is, as pure rules
/// (2026-12-09, Marco: "the more page just feels pretty empty ... just
/// occupy the space better"). Tiles go in pairs; a tile left over spans the
/// width, so the grid never ends on a hole. Four tiles are one wide, a pair,
/// one wide, so four and five both make three rows and fill the page the
/// same way; the rows then share the height between the gear and the tab
/// bar, within a floor and a ceiling.
enum MoreGridLayout {
    /// How many tiles each row holds, top to bottom.
    static func rowSizes(count: Int) -> [Int] {
        switch count {
        case ..<1: return []
        case 3: return [1, 2]
        case 4: return [1, 2, 1]
        default:
            let pairs = Array(repeating: 2, count: count / 2)
            return count.isMultiple(of: 2) ? pairs : pairs + [1]
        }
    }

    /// The items cut into those rows, in order.
    static func rows<Item>(_ items: [Item]) -> [[Item]] {
        var rest = items[...]
        return rowSizes(count: items.count).map { size in
            let row = Array(rest.prefix(size))
            rest = rest.dropFirst(size)
            return row
        }
    }

    /// The height a row is drawn at: the room left for the grid, shared by
    /// the rows after the gaps, in whole points. Never under `minRow`, so a
    /// small phone scrolls rather than squashing a tile below its emoji, and
    /// never over `maxRow`, so a tall phone or a short grid centres a grid of
    /// sensible tiles instead of stretching them into columns. On a 402x874
    /// phone, three rows come to 195pt each: 720pt of page, less the gear's
    /// band (86pt) and the 16pt above the tab bar, less two gaps.
    static func rowHeight(room: CGFloat, rows: Int) -> CGFloat {
        guard rows > 0 else { return minRow }
        let share = ((room - gap * CGFloat(rows - 1)) / CGFloat(rows)).rounded(.down)
        return min(max(share, minRow), maxRow)
    }

    /// Between rows and between the two tiles of a row. Here rather than on
    /// the view so these rules stay free of the main actor.
    static let gap: CGFloat = 16
    static let minRow: CGFloat = 140
    static let maxRow: CGFloat = 220
}

/// The more tab (2026-12-08): rows of big tiles filling the page under a
/// settings gear at the top right, in the manner of ChatGPT's grid. No page
/// title. Stateless, so `ContentView` builds it on demand.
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
        // The calendar (2026-12-09, Marco: "a tile on the more page") is
        // `CalendarPage`, pushed like classes and reminders.
        result += [.classes, .reminders, .calendar]
        return result
    }

    /// The header's metrics (`ContentView.dashboardPage`: 18pt above a row
    /// as tall as its megaphone, 20pt from the edges). The gear sits in the
    /// top-right slot the three tabs share from 2026-12-09, so the jump
    /// between tabs is smaller: 18pt from the top and 36pt from the right
    /// edge (the 20pt edge and 16pt more), centred over home's filter and +
    /// buttons, where the megaphone and the wizard's history button sit.
    private static let headerTop: CGFloat = 18
    private static let headerRow: CGFloat = ContentView.headerButtonSize
    private static let edge: CGFloat = 20
    private static let topRightInset: CGFloat = ContentView.topRightInset
    private static let gearShape = RoundedRectangle(cornerRadius: ContentView.headerButtonSize * 0.32,
                                                    style: .continuous)

    /// The grid starts 16pt under the gear's row and stops 16pt above the tab
    /// bar; between them the rows share the height (`MoreGridLayout`).
    static let gridTop: CGFloat = headerTop + headerRow + 16
    static let gridBottom: CGFloat = 16

    /// The tiles' measures. Until 2026-12-09 a tile was 118pt tall with 14pt
    /// between tiles, ChatGPT's size for a page of seven, and four of them
    /// were a small block in the middle of an empty page. Now the rows fill
    /// the page, 16pt apart, and everything in a tile sits 20pt in from its
    /// edges.
    static let tileGap: CGFloat = MoreGridLayout.gap
    static let tileInset: CGFloat = 20
    static let tileRadius: CGFloat = 30
    /// Large enough to hold the tile's lower half on its own, the way an
    /// app's icon holds a widget: at 52pt, the first try, and at 64pt in the
    /// full-height rows, the emoji sat in the corner of an empty tile.
    static let emojiSize: CGFloat = 76
    /// The name: Satoshi, a size up from the first grid's 20pt medium, so
    /// the capitalised word reads as the tile's title.
    static let titleSize: CGFloat = 22

    var body: some View {
        GeometryReader { page in
            let rowHeight = MoreGridLayout.rowHeight(
                room: page.size.height - Self.gridTop - Self.gridBottom,
                rows: MoreGridLayout.rowSizes(count: tiles.count).count)
            ScrollView {
                grid(rowHeight: rowHeight)
                    .padding(.horizontal, Self.edge)
                    .padding(.top, Self.gridTop)
                    .padding(.bottom, Self.gridBottom)
                    // At least the page's height, so a grid held at the row
                    // ceiling sits centred in the room; one held at the floor
                    // (a small phone) scrolls.
                    .frame(maxWidth: .infinity, minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .overlay(alignment: .topTrailing) { gearButton }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.smoothPaper)
    }

    /// The tiles in their rows, at `rowHeight`.
    func grid(rowHeight: CGFloat) -> some View {
        MoreGridRows(items: tiles) { tile in
            Button { open(tile) } label: {
                MoreTileFace(title: tile.title, emoji: tile.emoji, height: rowHeight)
                    .overlay(alignment: .topTrailing) {
                        if tile == .sweeper && sweeperUnseen { Self.unseenDot }
                    }
            }
            .buttonStyle(MoreTileStyle(accent: tile.accent))
            .accessibilityLabel(tile.accessibilityLabel)
        }
    }

    /// The Sweeper's "new" dot: dark red with a paper ring, at the tile's
    /// top right, clear of the emoji at the bottom.
    static var unseenDot: some View {
        Circle()
            .fill(Color.smoothTomatoInk)
            .frame(width: 11, height: 11)
            .overlay { Circle().stroke(Color.smoothPaper, lineWidth: 2) }
            .padding(tileInset)
            .accessibilityHidden(true)
    }

    /// The gear (2026-12-08), drawn the way `ContentView.headerButton` draws
    /// the megaphone: a squircle the megaphone's size with an 18% fill and,
    /// like it since the same night, no outline. Its glyph is the megaphone's
    /// size too (`headerGlyphSize`, 22pt; it was 17pt, sized for the old
    /// 42pt button). Only this tab has it.
    var gearButton: some View {
        Button { open(.settings) } label: {
            Image(systemName: MoreTile.settings.symbol)
                .font(.system(size: ContentView.headerGlyphSize, weight: .semibold))
                .foregroundStyle(MoreTile.settings.accentInk)
                .frame(width: ContentView.headerButtonSize, height: ContentView.headerButtonSize)
                .background(Self.gearShape.fill(MoreTile.settings.accent.opacity(0.18)))
                // No outline, like the megaphone it mirrors (2026-12-08).
                .contentShape(Self.gearShape.inset(by: -1))
        }
        .buttonStyle(MoreTilePressStyle())
        .accessibilityLabel(MoreTile.settings.accessibilityLabel)
        .frame(height: Self.headerRow)
        .padding(.top, Self.headerTop)
        .padding(.trailing, Self.topRightInset)
    }
}

/// The rows themselves, for any items: `MoreGridView` passes its tiles, and
/// an offscreen render can pass a page of five before the fifth tile exists.
/// Each row is an `HStack` of equal tiles, so a row of one spans the width.
struct MoreGridRows<Item: Hashable, Cell: View>: View {
    let items: [Item]
    @ViewBuilder let cell: (Item) -> Cell

    var body: some View {
        VStack(spacing: MoreGridView.tileGap) {
            ForEach(Array(MoreGridLayout.rows(items).enumerated()), id: \.offset) { _, row in
                HStack(spacing: MoreGridView.tileGap) {
                    ForEach(row, id: \.self) { item in cell(item) }
                }
            }
        }
    }
}

/// One tile's face: the name at the top left, the emoji at the bottom
/// right. The emoji sits opposite the name so a square tile reads corner to
/// corner and a wide one is not a word and an icon at its left end with
/// nothing after them. The ground is drawn by `MoreTileStyle`, which knows
/// when the tile is pressed. The emoji is hidden from VoiceOver: the
/// button's label is the tile's name, never "police car light".
struct MoreTileFace: View {
    let title: String
    let emoji: String
    let height: CGFloat

    var body: some View {
        Text(title)
            .font(.lhfSans(MoreGridView.titleSize, weight: .semibold))
            .foregroundStyle(Color.smoothInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(MoreGridView.tileInset)
            // At least the row's height; a taller title (Dynamic Type) is
            // free to grow the tile. The emoji is placed against this frame.
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) {
                Text(emoji)
                    .font(.system(size: MoreGridView.emojiSize))
                    .padding(MoreGridView.tileInset - 4)
                    .accessibilityHidden(true)
            }
            .contentShape(RoundedRectangle(cornerRadius: MoreGridView.tileRadius, style: .continuous))
    }
}

/// A tile's ground and its press. One neutral ground for every tile, so the
/// colour is the emoji's (ChatGPT's grid page, the reference): in light the
/// home switch's cream track (`SmoothSegmentStyle.track`, `smoothSurface` at
/// 0.42), in after-sunset dark the surface itself, whole, because at 0.42 it
/// barely lifts off the night page. Pressed, the tile takes its own accent at
/// 18%, the wash the header squircles wore, and shrinks a little.
///
/// No outline: since 2026-12-08 the megaphone and the gear have none, and
/// the 48% accent stroke the tiles wore until then is what made them read
/// as four coloured buttons rather than one page.
struct MoreTileStyle: ButtonStyle {
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    static func ground(dark: Bool) -> Color {
        dark ? Color.smoothSurface : Color.smoothSurface.opacity(0.42)
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: MoreGridView.tileRadius, style: .continuous)
        configuration.label
            .background {
                shape.fill(Self.ground(dark: colorScheme == .dark))
                shape.fill(accent.opacity(configuration.isPressed ? 0.18 : 0))
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct MoreTilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
