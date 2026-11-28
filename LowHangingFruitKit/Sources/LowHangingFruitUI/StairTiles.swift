import SwiftUI
import LowHangingFruitKit
#if os(iOS)
import UIKit
#endif

// The one drawing of the stair's tiles, shared by the foot under the list, the
// moment and the credit sheet's band. Every tile is the same pure yellow
// (`smoothLemon`, the owner's call of 2026-11-28); what makes it read as tiled
// is the grout, which is nothing drawn at all: the paper ground shows through
// a small gap between tiles. A step the student has not reached is not filled
// but outlined, in a yellow dark enough to read on white paper (lemon on white
// is 1.5:1, so light mode uses `smoothLemonInk` at about half opacity; dark
// mode keeps `smoothLemon`). The ball is the student's place on the stair. The views are hidden from
// accessibility: the foot is a button with its own label and the rest is
// decoration.

enum StairVoiceOver {
    static var isRunning: Bool {
#if os(iOS)
        return UIAccessibility.isVoiceOverRunning
#else
        return false
#endif
    }
}

enum StairTileArt {
    /// The gap between tiles, in points: the grout.
    static let grout: CGFloat = 1.5

    /// Draws one yellow tile in `rect`, leaving half the grout on each side.
    static func draw(in rect: CGRect, into ctx: inout GraphicsContext) {
        let r = rect.insetBy(dx: grout / 2, dy: grout / 2)
        guard r.width > 0.3, r.height > 0.3 else { return }
        ctx.fill(Path(roundedRect: r, cornerRadius: min(1.5, min(r.width, r.height) / 2)), with: .color(.smoothLemon))
    }

    /// The outline of a step still ahead.
    static func outlineColor(dark: Bool) -> Color {
        dark ? .smoothLemon : Color.smoothLemonInk.opacity(0.55)
    }


    /// One tile of a step still ahead: the same rectangle as a filled tile,
    /// outlined.
    static func strokeTile(_ rect: CGRect, dark: Bool, into ctx: inout GraphicsContext) {
        let r = rect.insetBy(dx: grout / 2 + 0.5, dy: grout / 2 + 0.5)
        guard r.width > 1, r.height > 1 else { return }
        ctx.stroke(Path(roundedRect: r, cornerRadius: min(1.5, min(r.width, r.height) / 2)),
                   with: .color(outlineColor(dark: dark)), lineWidth: 1)
    }

    static func drawBall(center: CGPoint, diameter: CGFloat, into ctx: inout GraphicsContext) {
        let r = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        ctx.fill(Path(ellipseIn: r), with: .color(.smoothInk))
    }
}

/// The foot's stairs and the still band. The stairs have `position.total`
/// steps (8, all outlined, with no ball when there is no position): steps up to
/// the current one solid, the rest outlined, a ball on the current step.
struct StairTilesView: View {
    enum Layout {
        case progress(StairPosition?, ballDiameter: CGFloat)
        /// One row of tiles, for the credit sheet.
        case band
    }

    let layout: Layout
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        Canvas { ctx, size in
            switch layout {
            case .progress(let position, let ball):
                let steps = position?.total ?? 8
                let solid = position?.current ?? 0
                // Headroom for the ball, so it sits on the tallest step it can be on.
                let headroom = position == nil ? 0 : ball + 1
                let stairH = max(1, size.height - headroom)
                let stepW = size.width / CGFloat(steps)
                // Two columns of near-square tiles per step. Three columns at
                // this size made 3.5 pt slivers that read as dots on the phone
                // (Olisa's screenshot of 2026-11-28), and a step ahead stroked
                // as one rectangle read as an empty box towering over the
                // tiled ones; every step is tiles, filled or outlined.
                let columns = 2
                let colW = stepW / CGFloat(columns)
                let unit = stairH / CGFloat(steps)
                for step in 0..<steps {
                    let h = unit * CGFloat(step + 1)
                    let rows = max(1, Int((h / colW).rounded()))
                    let rowH = h / CGFloat(rows)
                    for row in 0..<rows {
                        for col in 0..<columns {
                            let tile = CGRect(
                                x: CGFloat(step) * stepW + CGFloat(col) * colW,
                                y: size.height - CGFloat(row + 1) * rowH, width: colW, height: rowH)
                            if step < solid {
                                StairTileArt.draw(in: tile, into: &ctx)
                            } else {
                                StairTileArt.strokeTile(tile, dark: dark, into: &ctx)
                            }
                        }
                    }
                }
                if let position {
                    let top = size.height - unit * CGFloat(position.current)
                    StairTileArt.drawBall(
                        center: CGPoint(x: (CGFloat(position.current) - 0.5) * stepW, y: top - ball / 2),
                        diameter: ball, into: &ctx)
                }
            case .band:
                let side = max(4, size.height)
                let count = Int((size.width / side).rounded(.up))
                for i in 0..<count {
                    StairTileArt.draw(
                        in: CGRect(x: CGFloat(i) * side, y: 0, width: side, height: size.height), into: &ctx)
                }
            }
        }
        // No background of its own: the grout is whatever the stairs sit on
        // (the card's surface, the page). A paper background drew a white box
        // inside the foot's card.
        .accessibilityHidden(true)
    }
}

/// Defaults keys of the stair moment. A display preference: not synced and not
/// cleared on disconnect.
enum StairMomentKeys {
    static let fullTerm = "stairMomentFullTermV1"
}
