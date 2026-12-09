import SwiftUI

// MARK: – The wizard's owl
//
// 2026-12-08, Marco: "make the AI have an owl at the top and the page calls it
// 'Wizard' and it has goggles", from a screenshot of ChatGPT's agent page,
// where a pixel-art orange owl stands on a small pill carrying the agent's
// name. He chose pixel art. This owl is our own drawing, not a copy of that
// one: theirs wears thin glasses, ours wears aviator goggles (steel cups, teal
// glass, a leather strap running to the sides of its head), and it has ear
// tufts, folded wings and a chevron belly.
//
// It is drawn in code from a character map rather than shipped as an image,
// for three reasons. It stays crisp at every size and screen scale, because
// each owl pixel is snapped to a whole number of device pixels and filled
// without antialiasing. It needs no asset (and an asset in this package is
// easy to get wrong: a bare `Image("name")` resolves against the main bundle
// and silently draws nothing; see `bundledImage(_:ext:)`). And the drawing is
// data a test can read: every row the same width, every character a known
// colour, the silhouette symmetric.

/// The owl as data: a character map and the colour each character stands for.
enum WizardOwlArt {
    /// 24 by 24 owl pixels; `.` is transparent. Drawn as a left half and
    /// mirrored, then lit from the upper left: the glint sits in the top-left
    /// of each lens and the marigold highlight on the left of the crown only,
    /// so the two halves differ in light and nowhere else.
    static let rows: [String] = [
        "..O..................O..",
        "..OO................OO..",
        "..OoO..............OoO..",
        "..OooOOOOO....OOOOOooO..",
        ".OoohhhoooOOOOooooooooO.",
        ".OoooooooossssooooooooO.",
        ".OoooOOOOoossooOOOOoooO.",
        "OoooOmmmmOooooOmmmmOoooO",
        "OooOmmwLmmOooOmmwLmmOooO",
        "OggOmwLLLmOnnOmwLLLmOggO",
        "OggOmLppLmOnnOmLppLmOggO",
        "OggOnLppLnOooOnLppLnOggO",
        "OoooOnnnnOoyyoOnnnnOoooO",
        "OooooOOOOoOyyOoOOOOooooO",
        "OsooooooooOYYOoooooooosO",
        "OssOoooccccOOccccoooOssO",
        "OsssOooccccccccccooOsssO",
        ".OssOoccccfccfccccoOssO.",
        ".OssOccccccffccccccOssO.",
        "..OsOcfccfccccfccfcOsO..",
        "...OOccffccccccffccOO...",
        "....OOccccccccccccOO....",
        ".....OyYyOOOOOOyYyO.....",
        "......OOO......OOO......",
    ]

    /// The same colours in light and after-sunset dark: the owl is a
    /// character, not chrome, so it does not change with the page. Where a
    /// Smooth token fits, it is used (marigold, lemon, the dark teal ink,
    /// ink); the orange itself sits between tomato and marigold, because
    /// Marco asked for an orange owl and neither token reads as one alone.
    static let palette: [Character: UInt32] = [
        "O": 0x3A1E10, // outline: a dark brown, so the edge stays warm
        "o": 0xF28A30, // body: orange
        "s": 0xD0641F, // shade: the folded wings and the brow
        "h": 0xF7A844, // crown highlight: smoothMarigold
        "c": 0xFBE8C6, // belly
        "f": 0xE8BE86, // belly feathers, three chevrons
        "y": 0xF5D353, // beak and toes: smoothLemon
        "Y": 0xD9A62A, // the beak's and toes' shadow
        "g": 0x8A4F1C, // the goggles' leather strap
        "m": 0xD3DAE6, // steel rim, lit
        "n": 0x929DB7, // steel rim, in shadow, which makes the rims read as cups
        "L": 0x76D4C9, // lens glass: smoothTealInk's after-sunset teal
        "p": 0x1B1714, // pupils: smoothInk
        "w": 0xFFFFFF, // glint on the glass
    ]

    static let width = 24
    static let height = 24

    /// One horizontal run of same-coloured owl pixels, drawn as one rectangle.
    struct Run: Equatable {
        let row: Int
        let column: Int
        let length: Int
        let key: Character
    }

    /// The grid as runs, so a frame fills 231 rectangles rather than 452
    /// single cells, and two neighbours of one colour can never show a seam
    /// between them.
    static let runs: [Run] = {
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
        return out
    }()

    /// The side of one owl pixel, in points, for a requested owl height:
    /// rounded to a whole number of device pixels (at least one), so every
    /// edge lands on the screen's own pixel grid. At 3x a 56pt owl is 7
    /// device pixels per owl pixel and exactly 56pt tall; at 2x it is 5, and
    /// 60pt tall.
    static func cellSize(forHeight requested: CGFloat, scale: CGFloat) -> CGFloat {
        let s = max(scale, 1)
        let devicePixels = max(1, (requested / CGFloat(height) * s).rounded())
        return devicePixels / s
    }

    /// The idle bob, in owl pixels: -1 is one pixel up, 1 one pixel down.
    /// Stepped rather than smooth, because a sprite that slides by fractions
    /// of its own pixels stops looking like a sprite; it rests, rises one
    /// pixel, rests, sinks one, over `bobPeriod` seconds. It carries on
    /// Marco's ask of 2026-11-11 that something on this page hover while it
    /// waits (the shape cluster the owl replaces), under the same conditions.
    static func bob(at t: TimeInterval) -> Int {
        let s = sin(2 * Double.pi * t / bobPeriod)
        if s > 0.5 { return -1 }
        if s < -0.5 { return 1 }
        return 0
    }

    static let bobPeriod: TimeInterval = 3.2
}

/// The owl, drawn crisp at about `height` points.
struct WizardOwl: View {
    /// Requested height; the drawn height is the nearest whole number of
    /// device pixels per owl pixel (`WizardOwlArt.cellSize`).
    var height: CGFloat = 56
    /// The stepped idle bob. Driven by a `TimelineView` local to this view,
    /// so only the owl redraws, and only while it is true.
    var hovers: Bool = false
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let cell = WizardOwlArt.cellSize(forHeight: height, scale: displayScale)
        Group {
            if hovers {
                TimelineView(.animation(minimumInterval: 1.0 / 8, paused: false)) { context in
                    sprite(cell: cell)
                        .offset(y: CGFloat(WizardOwlArt.bob(at: context.date.timeIntervalSinceReferenceDate)) * cell)
                }
            } else {
                sprite(cell: cell)
            }
        }
        .frame(width: cell * CGFloat(WizardOwlArt.width), height: cell * CGFloat(WizardOwlArt.height))
        .accessibilityHidden(true)
    }

    private func sprite(cell: CGFloat) -> some View {
        Canvas { context, _ in
            // Antialiasing off: each run is a whole number of device pixels,
            // and with it on a run whose origin lands between pixels (the
            // badge is centred, so it can) would get a soft edge.
            let style = FillStyle(antialiased: false)
            for run in WizardOwlArt.runs {
                guard let hex = WizardOwlArt.palette[run.key] else { continue }
                let rect = CGRect(x: CGFloat(run.column) * cell, y: CGFloat(run.row) * cell,
                                  width: CGFloat(run.length) * cell, height: cell)
                context.fill(Path(rect), with: .color(Color(hex: hex)), style: style)
            }
        }
        .frame(width: cell * CGFloat(WizardOwlArt.width), height: cell * CGFloat(WizardOwlArt.height))
    }
}

/// The owl standing on its name: the top of the ask page (2026-12-08), after
/// ChatGPT's agent page, where the mascot overlaps the top of a small pill.
/// The owl is drawn in front (`zIndex`), so its feet sit over the pill's top
/// edge; the overlap is shallower than the pill's padding, so it never
/// covers the word.
struct WizardBadge: View {
    var hovers: Bool = false

    /// The page's name. Lowercase, like the rest of Smooth's copy.
    static let name = "wizard"

    var body: some View {
        VStack(spacing: -9) {
            WizardOwl(height: 56, hovers: hovers)
                .zIndex(1)
            Text(Self.name)
                .font(.lhfSans(15, weight: .semibold))
                .foregroundStyle(Color.v2Ink)
                .padding(.horizontal, 18)
                .frame(height: 34)
                .background(Capsule().fill(Color.v2Ink.opacity(0.06)))
                .accessibilityAddTraits(.isHeader)
        }
    }
}

#if DEBUG
#Preview("wizard badge") {
    HStack(spacing: 40) {
        WizardBadge()
        WizardBadge().environment(\.colorScheme, .dark)
            .padding(24).background(Color(hex: 0x0B1020))
    }
    .padding(40)
}
#endif
