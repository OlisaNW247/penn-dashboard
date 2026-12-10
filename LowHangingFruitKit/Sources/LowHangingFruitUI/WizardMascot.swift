import SwiftUI

// MARK: – The wizard page's mascots
//
// 2026-12-08, Marco: "make the AI have an owl at the top and the page calls it
// 'Wizard' and it has goggles", from a screenshot of ChatGPT's agent page,
// where a pixel-art orange owl stands on a small pill carrying the agent's
// name. He chose pixel art. Later that day, after the first owl on his phone:
// "make the owl slightly cooler, like have it with a book in one of its hands
// and slightly larger like 30% and slightly higher pixels". Then he set the
// lineup: three mascots the student picks between, by tapping the pill.
//
// - **wiz**, the owl: aviator goggles, a cobalt wizard hat with a gold band,
//   and a grape spellbook held under its left wing.
// - **prof**, a white yak (from Marco's photo of one: "they're cool asf"):
//   black horns curving up, a long shaggy coat that hangs to the ground, a
//   dark muzzle, round gold spectacles, reading an open book.
// - **sage**, a frog: eyes closed in two calm arcs, sitting cross-legged on a
//   lily pad with its hands on its knees, a sage leaf sprouting from its head
//   (the herb, for the name), a lotus beside it.
//
// All three are our own drawings, not copies of ChatGPT's owl or of anyone's
// art: the reference only told us the posture (a small round character
// standing on its name) and how much detail its resolution allows.
//
// They are drawn in code from character maps rather than shipped as images,
// for three reasons. They stay crisp at every size and screen scale, because
// each pixel of the drawing is snapped to a whole number of device pixels and
// filled without antialiasing. They need no asset (and an asset in this
// package is easy to get wrong: a bare `Image("name")` resolves against the
// main bundle and silently draws nothing; see `bundledImage(_:ext:)`). And
// each drawing is data a test can read: every row the same width, every
// character a known colour.

/// The mascot on the ask page. A look and a name only: what the page answers,
/// and what it sends, is the same for all three.
enum WizardMascot: String, CaseIterable, Identifiable, Sendable {
    case wiz, prof, sage

    var id: String { rawValue }

    /// The name on the pill: lowercase, like the rest of Smooth's copy.
    var name: String { rawValue }

    var art: MascotArt {
        switch self {
        case .wiz: return .wiz
        case .prof: return .prof
        case .sage: return .sage
        }
    }

    /// One emoji that suits it, which the page's first greeting ends with
    /// (Marco, 2026-12-08: "just add some like design element to this ai
    /// page"). Display only; nothing the page sends carries it.
    var emoji: String {
        switch self {
        case .wiz: return "🪄"
        case .prof: return "📚"
        case .sage: return "🍃"
        }
    }

    /// Where the choice is kept: `UserDefaults.lhf`, a preference and not a
    /// credential, so it stays on this phone and is cheap to pick again.
    static let storageKey = "wizardMascotV1"

    /// The owl came first, and stays the default.
    static let `default`: WizardMascot = .wiz

    /// The stored choice, or the default for nothing stored or a value an
    /// older or newer build wrote that this one does not know.
    static func stored(_ raw: String?) -> WizardMascot {
        raw.flatMap(WizardMascot.init(rawValue:)) ?? .default
    }
}

/// A mascot as data: a character map and the colour each character stands
/// for. `.` is transparent. Each palette is the same in light and
/// after-sunset dark: a mascot is a character, not chrome, so it does not
/// change with the page. Where a Smooth token fits, it is used.
struct MascotArt: Sendable {
    let rows: [String]
    let palette: [Character: UInt32]
    /// The grid as runs of one colour, each drawn as one rectangle: fewer
    /// fills than cells, and two neighbours of one colour can never show a
    /// seam between them.
    let runs: [Run]

    init(rows: [String], palette: [Character: UInt32]) {
        self.rows = rows
        self.palette = palette
        var out: [Run] = []
        for (r, line) in rows.enumerated() {
            let cells = Array(line)
            var c = 0
            while c < cells.count {
                let key = cells[c]
                var end = c + 1
                while end < cells.count, cells[end] == key { end += 1 }
                if key != "." { out.append(Run(row: r, column: c, length: end - c, key: key)) }
                c = end
            }
        }
        self.runs = out
    }

    /// One horizontal run of same-coloured pixels.
    struct Run: Equatable, Sendable {
        let row: Int
        let column: Int
        let length: Int
        let key: Character
    }

    /// Every mascot is 32 by 32: up from the first owl's 24 (Marco,
    /// 2026-12-08: "slightly higher pixels"), and one grid for all three so
    /// they stand at the same size on the page.
    static let width = 32
    static let height = 32

    /// The side of one pixel of the drawing, in points, for a requested
    /// height: rounded to a whole number of device pixels (at least one), so
    /// every edge lands on the screen's own pixel grid. At 3x the badge's
    /// 73pt request is 7 device pixels a pixel and 74.7pt tall; at 2x it is
    /// 5, and 80pt tall.
    static func cellSize(forHeight requested: CGFloat, scale: CGFloat) -> CGFloat {
        let s = max(scale, 1)
        let devicePixels = max(1, (requested / CGFloat(height) * s).rounded())
        return devicePixels / s
    }

    /// The idle bob, in pixels of the drawing: -1 is one up, 0 at rest.
    /// Stepped rather than smooth, because a sprite that slides by fractions
    /// of its own pixels stops looking like a sprite. It only ever lifts: the
    /// mascot stands on its name tag (`WizardBadge`), and a step down would
    /// sink its feet into the tag. Over `bobPeriod` seconds it rests, hops
    /// one pixel up for a third of the time, and lands. It carries on
    /// Marco's ask of 2026-11-11 that something on this page hover while it
    /// waits (the shape cluster the mascot replaced), under the same
    /// conditions.
    static func bob(at t: TimeInterval) -> Int {
        sin(2 * Double.pi * t / bobPeriod) > 0.5 ? -1 : 0
    }

    static let bobPeriod: TimeInterval = 3.2

    // MARK: wiz

    /// The owl, lit from the upper left. Its face is one goggle cup drawn
    /// twice rather than mirrored, so both lenses catch the light on the same
    /// side, as real glass would; the hat sits low, so the brim's shadowed
    /// underside is the goggles' top edge. Below the hat the silhouette is
    /// symmetric; the hat leans right, its tip flopped over.
    static let wiz = MascotArt(
        rows: [
            "....................OOOO........",
            "..................OOKHJJO.......",
            ".................OKHHHJOJO......",
            "................OKHHHHJO.OO.....",
            "...............OKHHyHHJO........",
            "..............OKHHyyyHJO........",
            ".............OKHHHHyHHJO........",
            "............OKHHHHHHHHJO........",
            "...........OyyyyyyyyyyYO........",
            ".....OOOOOOKKHHHHHHHHHHJOOOOO...",
            "..OOKKKHHHHHHHHHHHHHHHHHHHJJJOO.",
            ".OJJJJJJJJJJJJJJJJJJJJJJJJJJJJJO",
            "..OhooOwmmmmmOossoOwmmmmmOossO..",
            "..OooOmwqLLLLnOooOmwqLLLLnOosO..",
            ".OGGGOmqLLLLLnOmmOmqLLLLLnOgggO.",
            ".OgggOmLLwpLLnOnnOmLLwpLLnOgggO.",
            ".OoooOmLLppLlnOOOOmLLppLlnOossO.",
            ".OoooOnLLLLllnOyYOnLLLLllnOossO.",
            "OsooooOnnnnnnOOyYOOnnnnnnOooossO",
            "OsoooooOOOOOOooOOooOOOOOOoooossO",
            "OssdoooooooocooccococooooooodssO",
            "OssssdoccccccccccOOOOOOOOcodsssO",
            "OsdssdofccccccccOBBBzBBBOdsssssO",
            "OssdsdofccccccccOBBzwzBOdsssdssO",
            ".OsdsdofccccccccOBBBzBBOdssdssO.",
            ".OsddofcccccccccObbbbbbOdsdsssO.",
            "..OddofcccccccccOeeeeeeOddsssO..",
            "...OdofccccccccccOOOOOOOdsssO...",
            "....OoffccccccccccccffOdddOO....",
            ".....OsffOyOyOffffOYOYOffsO.....",
            "......OOOOyOyOOOOOOYOYOOOO......",
            "..........OOO......OOO..........",
        ],
        palette: [
            "O": 0x3A1E10, // outline: a dark brown, so the edge stays warm
            "d": 0xA8461A, // deep orange: the wings' inner edges, feather lines
            "s": 0xD0641F, // shade: the wings and the side turned from the light
            "o": 0xF28A30, // body: orange, between tomato and marigold
            "h": 0xF7A844, // highlight: smoothMarigold
            "c": 0xFBE8C6, // chest
            "f": 0xE8BE86, // the chest's shadow under the wing and at its foot
            "y": 0xF5D353, // beak, toes, the hat's band and star: smoothLemon
            "Y": 0xD9A62A, // their shadow
            "g": 0x8A4F1C, // the goggles' leather strap
            "G": 0xAD6E36, // the strap where the light catches it
            "m": 0xD3DAE6, // steel rim, lit
            "n": 0x929DB7, // steel rim, in shadow, which makes the rims read as cups
            "L": 0x76D4C9, // lens glass: smoothTealInk's after-sunset teal
            "l": 0x3E9E97, // the glass's far curve, deeper
            "q": 0xC4F3EC, // the glint's paler tail across the glass
            "w": 0xFFFFFF, // glints: on the rim, on the glass, in each pupil
            "p": 0x1B1714, // pupils: smoothInk
            "K": 0x4A6FD0, // hat, lit: cobalt
            "H": 0x2F4FA8, // hat
            "J": 0x1F3577, // hat in shadow, and the brim's underside
            "B": 0x7044A6, // the book's cover: smoothGrapeInk, ask's own colour
            "b": 0x4A2D78, // the cover's lower edge, in shadow
            "e": 0xF4ECDB, // the page edge under the cover
            "z": 0xF5D353, // the star on the cover: smoothLemon
        ]
    )

    // MARK: prof

    /// The yak. Horns, ears and coat mirror; the light and the book's lines
    /// differ side to side. The outline is a warm near-black so the white
    /// coat holds its edge on Smooth's white paper.
    static let prof = MascotArt(
        rows: [
            "...O........................O...",
            "..OkO......................OKO..",
            ".OkKO......................OKKO.",
            ".OkKO......OOOOOOOOOO......OKKO.",
            ".OkKO....OOwWWWWWWWWWOO....OKKO.",
            ".OkKKO..OwwWWVWWWWVWWWWO..OKKKO.",
            ".OkKKKOOOwwWWVWWWWVWWWWOOOKKKKO.",
            "..OKKKKKKOwWWVWWWWVWWWOKKKKKKO..",
            "...OOOOjjOWWVWWVVWWVWWOjjOOOO...",
            "..OVVWWOOVWVVWVWVVWVVWVOOWWVVO..",
            ".OVwWWWVOWzzzWVWWVWzzzWOVWWWWVO.",
            ".OUVVVVOWzqWWzWWWWzqWWzWOVVVVUO.",
            "..OOOOOWWzWpWzzzzzzWpWzWWOOOOO..",
            "....OwWWWzWpWzWWWWzWpWzWWWWO....",
            "...OwWWWWWzzzWWWWWWzzzWWWWWWO...",
            "..OwWWWWWWWWOOOOOOOOWWWWWWWWWO..",
            ".OwWWVWWWWWOmmmmmmmmOWWWWWVWWWO.",
            ".OwWWVWWWWWOMNMMMMNMOWWWWWVWWWO.",
            "OVwWWVWWWWWOMMMMMMMMOWWWWWVWWWVO",
            "OVWWVWWVWWWWOMMOOMMOWWWWVWWVWWVO",
            "OVWWVWWVWWWWWOOWWOOWWWWWVWWVWWVO",
            "OVWVWWWVWWOOOOOWWOOOOOWWVWWWVWVO",
            "OUVVWWVWWOeeeeeOOeeeeeOWWVWWVVUO",
            "OUVVWWVWWOeEEEeOOeEEEeOWWVWWVVUO",
            "OUVWWVWWVOeeeeeOOeeeeeOVWWVWWVUO",
            "OUVWWVWOhOeEEeeOOeEEEeOhOWVWWVUO",
            "OUUVWVWhhOeeeeeOOeeeeeOhhWVWVUUO",
            "OUUVVWVWVORRRRRRRRRRRROVWVWVVUUO",
            "OUUVVVWVVWOOOOOOOOOOOOWVVWVVVUUO",
            ".OUUOVVOVVOVVOVVVVOVVOVVOVVOUUO.",
            "..OO.OO.OO.hhOOOOOOhh.OO.OO.OO..",
            "...........OOO....OOO...........",
        ],
        palette: [
            "O": 0x2E2826, // outline
            "W": 0xF7F4EE, // coat
            "V": 0xDDD6C9, // coat locks, in shade
            "U": 0xB8AE9E, // the coat's deepest shade, low and at the sides
            "w": 0xFFFFFF, // coat where the light catches it
            "K": 0x2B2624, // horns
            "k": 0x6A615A, // the horns' lit edge
            "j": 0xA79C8F, // the horns' pale base
            "M": 0x5E5550, // muzzle
            "m": 0x80766E, // the muzzle's top, in the light
            "N": 0x231F1D, // nostrils
            "p": 0x1B1714, // eyes: smoothInk
            "z": 0xF5D353, // spectacles: smoothLemon gold
            "q": 0xDDF2EF, // the spectacles' glint
            "e": 0xF4ECDB, // pages
            "E": 0xB8AE9E, // lines of text on the pages
            "R": 0xD9573A, // the book's cover, under the pages: tomato
            "h": 0x3B332F, // hooves
        ]
    )

    // MARK: sage

    /// The frog. Symmetric but for the lotus beside it, on the lily pad's
    /// right; the light falls from the upper left.
    static let sage = MascotArt(
        rows: [
            "............OO....OO............",
            "...........OSSO..OSSO...........",
            "............OSSOOSSO............",
            "...OOOOOO.....OSSO.....OOOOOO...",
            "..OhhGGGGO....OSSO....OGGGGGGO..",
            ".OhGGGGGGGO.OOOOOOOO.OGGGGGGGGO.",
            ".OGGGGGGGGOOhhhGGGGGOOGGGGGGGGO.",
            ".OGGGGGGGGOGhhGGGGGGGOGGGGGGGGO.",
            ".OGOGGGGOGOGGGGGGGGGGOGOGGGGOGO.",
            ".OGgOOOOgGOGGGGGGGGGGOGgOOOOgGO.",
            "OGOgggggOOGGGGGGGGGGGGOOgggggOGO",
            "OGGOOOOOGGGGGGGGGGGGGGGGOOOOOGGO",
            "OGGGrrrGGGGGGGGGGGGGGGGGGrrrGGGO",
            "OGGGGGGGOGGGGGGGGGGGGGGOGGGGGGGO",
            ".OgGGGGGGOOOOOOOOOOOOOOGGGGGGgO.",
            ".OggGGGGGGGGGGGGGGGGGGGGGGGGggO.",
            "..OdgGGGGccccccccccccccGGGGgdO..",
            ".OgdgGGccccccccccccccccccGGgdgO.",
            ".OgdggGccccccccccccccccccGggdgO.",
            "OggdggGccccccccccccccccccGggdggO",
            "OggdggGccccccccccccccccccGggdggO",
            "OggdggGfccccccccccccccccfGggdggO",
            "OggdgggGfccccccccccccccfGgggdggO",
            "OgOhGhOGGfffccccccccfffGGOGGGOgO",
            "OGOOOOOGGGGGffffffffGGGGGOOOOOGO",
            "OGGgggGGGGGGOOOOOOOOGGGGGGgggGGO",
            "OgGGggggGGGOhGhGGGGGOGGGgggOrOgO",
            ".OOOOOOOOOOOOOOOOOOOOOOOOOrwrOO.",
            "OqqPPPPPPPPPPPPPPPPPPPPPOrrOrrOO",
            "OPPPPPPPPPPPPPPPPPPPPPPPPOOOOOPO",
            ".OQQPPPPPPPPPPPOOPPPPPPPPPPPQQO.",
            "..OOOOOOOOOOOO....OOOOOOOOOOOO..",
        ],
        palette: [
            "O": 0x1E3A26, // outline: a deep green
            "G": 0x5DBB63, // skin
            "g": 0x3F9450, // skin in shade
            "d": 0x2C6E3D, // the arms' and legs' inner edges
            "h": 0x95DC8C, // skin in the light
            "c": 0xE6F3BB, // belly
            "f": 0xC6DE8E, // the belly's shadow
            "r": 0xF29BAA, // cheeks and the lotus
            "w": 0xFFFFFF, // the lotus's heart
            "S": 0xA9C79F, // the sage leaf: the herb's grey green
            "P": 0x2E8B6B, // lily pad
            "Q": 0x1F6B52, // the pad's underside
            "q": 0x52B58D, // the pad's rim in the light
        ]
    )
}

/// A mascot, drawn crisp at about `height` points.
struct MascotSprite: View {
    var art: MascotArt
    /// Requested height; the drawn height is the nearest whole number of
    /// device pixels per pixel of the drawing (`MascotArt.cellSize`).
    var height: CGFloat = WizardBadge.mascotHeight
    /// The stepped idle bob. Driven by a `TimelineView` local to this view,
    /// so only the mascot redraws, and only while it is true.
    var hovers: Bool = false
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let cell = MascotArt.cellSize(forHeight: height, scale: displayScale)
        Group {
            if hovers {
                TimelineView(.animation(minimumInterval: 1.0 / 8, paused: false)) { context in
                    sprite(cell: cell)
                        .offset(y: CGFloat(MascotArt.bob(at: context.date.timeIntervalSinceReferenceDate)) * cell)
                }
            } else {
                sprite(cell: cell)
            }
        }
        .frame(width: cell * CGFloat(MascotArt.width), height: cell * CGFloat(MascotArt.height))
        .accessibilityHidden(true)
    }

    private func sprite(cell: CGFloat) -> some View {
        Canvas { context, _ in
            // Antialiasing off: each run is a whole number of device pixels,
            // and with it on a run whose origin lands between pixels (the
            // badge is centred, so it can) would get a soft edge.
            let style = FillStyle(antialiased: false)
            for run in art.runs {
                guard let hex = art.palette[run.key] else { continue }
                let rect = CGRect(x: CGFloat(run.column) * cell, y: CGFloat(run.row) * cell,
                                  width: CGFloat(run.length) * cell, height: cell)
                context.fill(Path(rect), with: .color(Color(hex: hex)), style: style)
            }
        }
        .frame(width: cell * CGFloat(MascotArt.width), height: cell * CGFloat(MascotArt.height))
    }
}

/// The mascot standing on its name tag, like a little stage: the top of the
/// ask page (2026-12-08). It began as ChatGPT's agent page has it, the
/// mascot's feet overlapping the top of a small pill; Marco then had each
/// mascot stand on top of its tag rather than in it, so the lowest row of the
/// drawing (feet, hooves, lily pad: every mascot reaches its grid's bottom
/// row) rests exactly on the tag's top edge, and the bob only ever lifts it
/// off the tag, never sinks it in (`MascotArt.bob`).
///
/// The whole badge is one button: a tap opens a small menu of the three
/// mascots under it (Marco: the student picks between them). The menu is a
/// popover kept as a popover on the phone too, so it opens under the pill
/// rather than as a sheet, and a tap anywhere else closes it.
struct WizardBadge: View {
    @Binding var mascot: WizardMascot
    var hovers: Bool = false
    @State private var choosing = false

    /// The page's own name, which the pill no longer shows (it shows the
    /// mascot's): kept for the menu's VoiceOver hint.
    static let pageName = "wizard"

    /// The mascot's requested height: 30% over the first owl's 56pt, at
    /// Marco's word (2026-12-08). `MascotArt.cellSize` snaps it to whole
    /// device pixels, 74.7pt on a 3x phone.
    static let mascotHeight: CGFloat = 73

    var body: some View {
        Button { choosing = true } label: {
            VStack(spacing: 0) {
                MascotSprite(art: mascot.art, height: Self.mascotHeight, hovers: hovers)
                // The name alone (2026-12-09, Marco: "remove the downward
                // drop-down arrow… that should just appear when you click on
                // it"). The menu is the only sign of choice; the tag stays a
                // button and VoiceOver's hint still says what it does.
                Text(mascot.name)
                    .font(.lhfSans(15, weight: .semibold))
                .foregroundStyle(Color.v2Ink)
                .padding(.horizontal, 16)
                .frame(height: 34)
                .background(Capsule().fill(Color.v2Ink.opacity(0.06)))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(mascot.name)
        .accessibilityHint("Choose the \(Self.pageName)'s mascot")
        .popover(isPresented: $choosing, arrowEdge: .top) {
            WizardMascotPicker(selection: mascot) { picked in
                mascot = picked
                choosing = false
            }
            .presentationCompactAdaptation(.popover)
            .presentationBackground(Color.v2Bg)
        }
    }
}

/// The menu under the pill: the three mascots, small, each with its name,
/// the chosen one ticked. Nothing else: Marco wants as little text on a
/// screen as works.
struct WizardMascotPicker: View {
    var selection: WizardMascot
    var onPick: (WizardMascot) -> Void

    var body: some View {
        VStack(spacing: 2) {
            ForEach(WizardMascot.allCases) { option in
                Button { onPick(option) } label: {
                    HStack(spacing: 12) {
                        MascotSprite(art: option.art, height: 40)
                        Text(option.name)
                            .font(.lhfSans(16, weight: .semibold))
                            .foregroundStyle(Color.v2Ink)
                        Spacer(minLength: 16)
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.v2Ink)
                            .opacity(option == selection ? 1 : 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.v2Ink.opacity(option == selection ? 0.06 : 0))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(option == selection ? .isSelected : [])
            }
        }
        .padding(8)
        .frame(width: 200)
    }
}

#if DEBUG
#Preview("mascots") {
    VStack(spacing: 24) {
        HStack(spacing: 28) {
            ForEach(WizardMascot.allCases) { m in WizardBadge(mascot: .constant(m)) }
        }
        WizardMascotPicker(selection: .prof) { _ in }
    }
    .padding(40)
}
#endif
