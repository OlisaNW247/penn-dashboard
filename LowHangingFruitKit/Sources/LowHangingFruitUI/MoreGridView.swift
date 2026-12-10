import SwiftUI

/// One thing the more tab opens. The raw order of the cases is the grid's
/// order, and `settings` is last because it is not a tile at all: it is the
/// gear at the top right, which calls the same `open` closure so
/// `ContentView.openMoreTile(_:)` routes every page of this tab in one place.
///
/// Until 2026-12-08 (evening) the grid had a "profile" tile and an
/// "ambassador" tile. Marco split Profile into "classes" and "reminders" and
/// moved everything else, ambassador mode included, behind the gear, the way
/// ChatGPT's grid page keeps its settings. The calendar tile came on
/// 2026-12-09.
enum MoreTile: Hashable, CaseIterable {
    case sweeper, degree, classes, reminders, calendar, settings

    /// The whole of the tile's copy, capitalised. The app writes its labels
    /// in lower case everywhere else; this page is the one exception, by the
    /// owner's word on 2026-12-09 ("I would capitalize each one"), because
    /// these are names of places, like ChatGPT's grid.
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

    /// What a tile draws under its name: one of Apple's colour emoji, small,
    /// at the left, the way ChatGPT's grid sets a small full-colour icon under
    /// each name (2026-12-09, Marco: "use subtler emojis: make them smaller
    /// and put them on the left"). Each was picked from a contact sheet of
    /// four candidates per tile rendered at tile size, light and dark. The
    /// siren beat the broom, the alarm clock and sparkles for the Sweeper: it
    /// is the loud one, and red as the owner wants the Sweeper; the broom is
    /// a thin diagonal, and he threw out a broom in November. The backpack
    /// beat books, a pencil and a memo for classes. The cap beat a scroll, a
    /// columned building and a graduate; the bell beat a service bell, the
    /// alarm clock and a megaphone (home's announcements button is a
    /// megaphone). The calendar is the spiral pad, because the other two
    /// calendar emoji print "JUL 17", a date that is wrong on every day but
    /// one. The gear has none: it is drawn from `symbol` like the header
    /// button it mirrors.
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

    /// Each tile's colour, washed over its whole ground (2026-12-09, Marco:
    /// "add colors to the different ones"). Tomato for the Sweeper (the owner
    /// insisted it stays red), the stairs' own yellow for degree
    /// (`StairTiles.outlineColor`), teal for classes as the class list's own
    /// section is, cobalt for reminders as the notifications section is, and
    /// the calendar page's grape. Five accents, one each, so the page reads
    /// as a set. The gear is the palette's neutral, `smoothMuted`: it sits
    /// exactly where the marigold megaphone sits on the home tab, so an
    /// accent there would read as the megaphone changing its glyph, and
    /// ChatGPT's gear is a plain grey control too.
    var accent: Color {
        switch self {
        case .sweeper: .smoothTomato
        case .degree: .smoothLemon
        case .classes: .smoothTeal
        case .reminders: .smoothCobalt
        // `CalendarPage.accent`, named directly because that one is the
        // main actor's and this property is not.
        case .calendar: .smoothGrape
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

/// The more tab, its third look (2026-12-09). Marco, of the second, which
/// filled the page with tall cards and one full-width tile under 76pt emoji:
/// "looks horrible", then, from ChatGPT's grid: "base it off this, make all
/// the same size", "make them all squarish, not like these watch
/// rectangles", "use subtler emojis", "add colors", and a title, "Dashboard",
/// with the squiggle home's wordmark has.
///
/// So: "Dashboard" at the top left in home's wordmark with its squiggle,
/// level with the gear in the top-right spot every tab shares; under them a
/// two-column grid of equal tiles, ChatGPT's proportions, each washed in its
/// own colour, the name at the top left and a small emoji under it at the
/// left. An odd last tile sits alone in the left column, as ChatGPT's
/// "Sites" does. Stateless, so `ContentView` builds it on demand.
struct MoreGridView: View {
    let tiles: [MoreTile]
    /// The Sweeper's "new" dot, which leaves once its page has been opened.
    var sweeperUnseen = false
    let open: (MoreTile) -> Void

    /// Sweeper, degree (only where the degree feature is available), classes,
    /// reminders and the calendar, in that order. A pure function so the rule
    /// is testable without rendering.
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
    /// top-right spot the three tabs share, so the jump between tabs is
    /// smaller: 18pt from the top and `ContentView.topRightInset` (36pt) from
    /// the right edge, where the megaphone and the wizard's history button
    /// sit. The title shares the gear's row, so the two are level.
    private static let headerTop: CGFloat = 18
    private static let headerRow: CGFloat = ContentView.headerButtonSize
    private static let edge: CGFloat = 20
    private static let topRightInset: CGFloat = ContentView.topRightInset
    private static let gearShape = RoundedRectangle(cornerRadius: ContentView.headerButtonSize * 0.32,
                                                    style: .continuous)

    /// "Dashboard" in home's wordmark at home's largest title size
    /// (`ContentView.dashboardTitlePointSizes` starts at 29).
    static let titlePointSize: CGFloat = 29
    /// The space between the header row and the first row of tiles.
    static let gridTop: CGFloat = 22

    /// The tiles' measures, taken from ChatGPT's grid on the same 402pt
    /// phone (Marco's screenshot of 2026-12-09: tiles about 172 by 117pt, 17pt
    /// apart, the name 20pt in, a small icon at the bottom left). A tile is
    /// 124pt tall, so on a 402pt phone it is 173 by 124, 1.4 times as wide
    /// as tall: squarish, never the tall card of the second look. The height
    /// is a minimum, so a large Dynamic Type name grows the tile.
    static let tileHeight: CGFloat = 124
    static let tileGap: CGFloat = 16
    static let tileInset: CGFloat = 18
    static let tileRadius: CGFloat = 26
    /// Small, like ChatGPT's icons: a mark under the name, not the tile's
    /// subject (it was 76pt in the second look).
    static let emojiSize: CGFloat = 30
    /// Satoshi semibold, the size of ChatGPT's tile names.
    static let titleSize: CGFloat = 19

    static let columns = [GridItem(.flexible(), spacing: tileGap), GridItem(.flexible(), spacing: tileGap)]

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                grid
                    .padding(.horizontal, Self.edge)
                    .padding(.top, Self.gridTop)
                    .padding(.bottom, Self.edge)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.smoothPaper)
    }

    /// "Dashboard" and the gear, in one row as tall as the gear, so the
    /// title's centre and the gear's are one line.
    var header: some View {
        HStack(alignment: .center, spacing: 12) {
            // Home's own wordmark view, so the word has the same squiggle and
            // it ripples, shines and backflips on a tap just as "Smooth" does.
            SmoothWordmark(pointSize: Self.titlePointSize, text: "Dashboard")
                .foregroundStyle(Color.smoothInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            gearButton
        }
        .frame(height: Self.headerRow)
        .padding(.top, Self.headerTop)
        .padding(.leading, Self.edge)
        .padding(.trailing, Self.topRightInset)
    }

    /// The tiles: two equal columns, every tile the same size.
    var grid: some View {
        LazyVGrid(columns: Self.columns, spacing: Self.tileGap) {
            ForEach(tiles, id: \.self) { tile in
                Button { open(tile) } label: {
                    MoreTileFace(title: tile.title, emoji: tile.emoji)
                        .overlay(alignment: .topTrailing) {
                            if tile == .sweeper && sweeperUnseen { Self.unseenDot }
                        }
                }
                .buttonStyle(MoreTileStyle(accent: tile.accent))
                .accessibilityLabel(tile.accessibilityLabel)
            }
        }
    }

    /// The Sweeper's "new" dot: dark red with a paper ring, at the tile's
    /// top right, level with the name.
    static var unseenDot: some View {
        Circle()
            .fill(Color.smoothTomatoInk)
            .frame(width: 10, height: 10)
            .overlay { Circle().stroke(Color.smoothPaper, lineWidth: 2) }
            .padding(tileInset + 2)
            .accessibilityHidden(true)
    }

    /// The gear (2026-12-08), drawn the way `ContentView.headerButton` draws
    /// the megaphone: a squircle the megaphone's size with an 18% fill and,
    /// like it since the same night, no outline. Its glyph is the megaphone's
    /// size too (`headerGlyphSize`). Placed by `header`, at the shared spot.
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
    }
}

/// One tile's face: the name at the top left and the emoji under it at the
/// bottom left, as ChatGPT lays out its tiles. The ground is drawn by
/// `MoreTileStyle`, which knows when the tile is pressed. The emoji is hidden
/// from VoiceOver: the button's label is the tile's name, never "police car
/// light".
struct MoreTileFace: View {
    let title: String
    let emoji: String

    var body: some View {
        Text(title)
            .font(.lhfSans(MoreGridView.titleSize, weight: .semibold))
            .foregroundStyle(Color.smoothInk)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(MoreGridView.tileInset)
            // At least the tile's height; a taller name (Dynamic Type) is free
            // to grow it. The emoji is placed against this frame.
            .frame(maxWidth: .infinity, minHeight: MoreGridView.tileHeight, alignment: .topLeading)
            .overlay(alignment: .bottomLeading) {
                Text(emoji)
                    .font(.system(size: MoreGridView.emojiSize))
                    .padding(MoreGridView.tileInset - 2)
                    .accessibilityHidden(true)
            }
            .contentShape(RoundedRectangle(cornerRadius: MoreGridView.tileRadius, style: .continuous))
    }
}

/// A tile's ground and its press: a soft wash of the tile's own accent over
/// the paper (2026-12-09, "add colors to the different ones"). 20% in light,
/// where the pastels are strong against white; 26% after sunset, where the
/// same wash over the night paper is otherwise too faint to tell five
/// colours apart. The name stays in ink (cream after sunset) on every wash,
/// which all five clear comfortably; the emoji carries the rest of the
/// colour. Pressed, the wash deepens and the tile shrinks a little.
///
/// No outline: since 2026-12-08 the megaphone and the gear have none.
struct MoreTileStyle: ButtonStyle {
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    static func wash(dark: Bool, pressed: Bool) -> Double {
        (dark ? 0.26 : 0.20) + (pressed ? 0.12 : 0)
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: MoreGridView.tileRadius, style: .continuous)
        configuration.label
            .background {
                shape.fill(accent.opacity(Self.wash(dark: colorScheme == .dark, pressed: configuration.isPressed)))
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
