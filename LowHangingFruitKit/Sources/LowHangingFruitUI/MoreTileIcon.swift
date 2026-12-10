import SwiftUI

/// The small icon under each more-tab tile's name (2026-12-09, Marco: "can
/// you find a better set of emojis, like how chat gpt has some smoother
/// ones"). ChatGPT's grid icons are not emoji: they are flat, rounded,
/// two-tone shapes (a folder in two blues, two sticky notes overlapping), with
/// no 3D shading, so these are drawn the same way.
///
/// Two sets were rendered on the full page, light and dark: (a) Apple's SF
/// Symbols knocked out of a soft blob in the tile's colour (a circle, a seal,
/// a squircle), the way ChatGPT draws "Scheduled" and "Finance"; and (b) these
/// shapes. (b) won. At 30pt a knocked-out symbol shrinks to a 14pt mark inside
/// a badge, which reads as an app icon or a warning sticker; these read as the
/// object itself, in one colour and its tint, as ChatGPT's do.
///
/// Every icon is drawn on a 24-unit grid with three paints only: the tile's
/// ink partner for the main shape (`accentInk`: deep in light mode, a light
/// tint after sunset, and legible on the pale lemon wash where the lemon
/// itself is not), the accent itself for the secondary parts, and the paper
/// colour for cut-outs, so a cut-out is a hole into the page in both modes.
/// No gradients, no shadows, no strokes thinner than 2 units.
struct MoreTileIcon: View {
    let tile: MoreTile
    var size: CGFloat = MoreGridView.iconSize

    var body: some View {
        let strong = tile.accentInk
        let soft = tile.accent
        let paper = Color.smoothPaper
        Canvas { context, canvasSize in
            let unit = canvasSize.width / 24
            for part in MoreTileIcon.parts(for: tile, unit: unit) {
                let paint: Color = switch part.paint {
                case .strong: strong
                case .soft: soft
                case .paper: paper
                }
                if let width = part.lineWidth {
                    context.stroke(part.path, with: .color(paint),
                                   style: StrokeStyle(lineWidth: width * unit, lineCap: .round, lineJoin: .round))
                } else {
                    context.fill(part.path, with: .color(paint))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    enum Paint { case strong, soft, paper }

    /// One layer of an icon, back to front. A nil `lineWidth` fills the path.
    struct Part {
        let paint: Paint
        let path: Path
        var lineWidth: CGFloat? = nil
    }

    /// The layers of a tile's icon, for a canvas `unit` points per grid unit.
    /// The gear is not drawn here: it is an SF Symbol in the header.
    nonisolated static func parts(for tile: MoreTile, unit u: CGFloat) -> [Part] {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: (x - r) * u, y: (y - r) * u, width: 2 * r * u, height: 2 * r * u))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x * u, y: y * u, width: w * u, height: h * u),
                 cornerRadius: r * u, style: .continuous)
        }
        /// A box turned by `degrees` around the grid point (`cx`, `cy`).
        func turned(_ path: Path, _ degrees: CGFloat, around cx: CGFloat, _ cy: CGFloat) -> Path {
            let radians = degrees * .pi / 180
            let transform = CGAffineTransform(translationX: -cx * u, y: -cy * u)
                .concatenating(CGAffineTransform(rotationAngle: radians))
                .concatenating(CGAffineTransform(translationX: cx * u, y: cy * u))
            return path.applying(transform)
        }

        switch tile {
        case .sweeper:
            // An alarm clock: a round face with two tilted bells and two feet.
            var feet = Path()
            feet.move(to: point(7.6, 19.2)); feet.addLine(to: point(5.8, 21.6))
            feet.move(to: point(16.4, 19.2)); feet.addLine(to: point(18.2, 21.6))
            var hands = Path()
            hands.move(to: point(12, 9.4)); hands.addLine(to: point(12, 13.4)); hands.addLine(to: point(15, 13.4))
            return [
                Part(paint: .soft, path: turned(box(1.6, 3.4, 7.6, 4.2, 2.1), -40, around: 5.4, 5.5)),
                Part(paint: .soft, path: turned(box(14.8, 3.4, 7.6, 4.2, 2.1), 40, around: 18.6, 5.5)),
                Part(paint: .strong, path: feet, lineWidth: 2.2),
                Part(paint: .strong, path: circle(12, 13.4, 8.4)),
                Part(paint: .paper, path: hands, lineWidth: 2.2),
            ]

        case .degree:
            // A mortarboard: the board, the cap under it, a tassel.
            var cap = Path()
            cap.move(to: point(6, 10.4)); cap.addLine(to: point(18, 10.4)); cap.addLine(to: point(18, 16.4))
            cap.addQuadCurve(to: point(6, 16.4), control: point(12, 20.6)); cap.closeSubpath()
            var board = Path()
            board.move(to: point(12, 3.4)); board.addLine(to: point(23, 8.8))
            board.addLine(to: point(12, 14.2)); board.addLine(to: point(1, 8.8)); board.closeSubpath()
            var cord = Path()
            cord.move(to: point(12, 8.8)); cord.addLine(to: point(20.2, 11.6)); cord.addLine(to: point(20.2, 17))
            return [
                Part(paint: .soft, path: cap),
                Part(paint: .strong, path: board),
                Part(paint: .soft, path: cord, lineWidth: 1.8),
                Part(paint: .soft, path: circle(20.2, 18.4, 2)),
            ]

        case .classes:
            // Three books on a shelf, the right one leaning.
            return [
                Part(paint: .soft, path: box(2.5, 5.5, 6, 16, 1.8)),
                Part(paint: .strong, path: box(9.2, 2.5, 6.6, 19, 1.8)),
                Part(paint: .paper, path: box(10.7, 6.2, 3.6, 2.2, 1.1)),
                Part(paint: .paper, path: box(10.7, 15.4, 3.6, 2.2, 1.1)),
                Part(paint: .soft, path: turned(box(16.2, 8.3, 5, 13.2, 1.8), 12, around: 16.2, 21.5)),
            ]

        case .reminders:
            // A bell with a fresh-notification dot.
            var bell = Path()
            bell.move(to: point(4.6, 18.2))
            bell.addCurve(to: point(6.6, 11), control1: point(6.4, 16.6), control2: point(6.6, 14.6))
            bell.addCurve(to: point(12, 4.6), control1: point(6.6, 7.2), control2: point(8.8, 4.6))
            bell.addCurve(to: point(17.4, 11), control1: point(15.2, 4.6), control2: point(17.4, 7.2))
            bell.addCurve(to: point(19.4, 18.2), control1: point(17.4, 14.6), control2: point(17.6, 16.6))
            bell.addQuadCurve(to: point(4.6, 18.2), control: point(12, 19.4))
            bell.closeSubpath()
            return [
                Part(paint: .strong, path: circle(12, 19.8, 2.2)),
                Part(paint: .strong, path: bell),
                Part(paint: .strong, path: circle(12, 3.8, 1.6)),
                Part(paint: .soft, path: circle(18.8, 5.6, 3.4)),
            ]

        case .calendar:
            // A calendar page: the binding, two rings, one day marked.
            let topBand = Path(roundedRect: CGRect(x: 2.5 * u, y: 4.5 * u, width: 19 * u, height: 6.2 * u),
                               cornerRadii: RectangleCornerRadii(topLeading: 3.6 * u, bottomLeading: 0,
                                                                 bottomTrailing: 0, topTrailing: 3.6 * u),
                               style: .continuous)
            return [
                Part(paint: .soft, path: box(2.5, 4.5, 19, 17.5, 3.6)),
                Part(paint: .strong, path: topBand),
                Part(paint: .strong, path: box(6.4, 2.2, 2.4, 4.8, 1.2)),
                Part(paint: .strong, path: box(15.2, 2.2, 2.4, 4.8, 1.2)),
                Part(paint: .strong, path: box(13.4, 13.4, 4.8, 4.8, 1.4)),
            ]

        case .settings:
            return []
        }
    }
}
