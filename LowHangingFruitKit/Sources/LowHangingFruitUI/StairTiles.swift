import SwiftUI
import LowHangingFruitKit
#if os(iOS)
import UIKit
#endif

// The one drawing of the stair's tiles, shared by the stairs on "What's Left",
// the moment and the credit sheet's band. Every tile is the same pure yellow
// (`smoothLemon`, the owner's call of 2026-11-28); what makes it read as tiled
// is the grout, which is nothing drawn at all: the paper ground shows through
// a small gap between tiles. A step the student has not reached is not filled
// but outlined, in a yellow dark enough to read on white paper (lemon on white
// is 1.5:1, so light mode uses `smoothLemonInk` at about half opacity; dark
// mode keeps `smoothLemon`). The ball is the student's place on the stair. The views are hidden from
// accessibility: the stairs are a button with its own label and the rest is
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
    static let grout: CGFloat = 1.2

    /// Draws one yellow tile in `rect`, leaving half the grout on each side.
    static func draw(in rect: CGRect, tint: Color = .smoothLemon, into ctx: inout GraphicsContext) {
        let r = rect.insetBy(dx: grout / 2, dy: grout / 2)
        guard r.width > 0.3, r.height > 0.3 else { return }
        ctx.fill(Path(roundedRect: r, cornerRadius: min(1, min(r.width, r.height) / 2)), with: .color(tint))
    }

    /// The outline of a step still ahead: the same lemon as the filled tiles,
    /// as in the mockup Olisa chose (2026-11-28). A darker olive outline was
    /// tried for contrast on white and read as a different, browner stair.
    static func outlineColor(dark: Bool) -> Color { .smoothLemon }


    /// One tile of a step still ahead: the same rectangle as a filled tile,
    /// outlined.
    static func strokeTile(_ rect: CGRect, dark: Bool, tint: Color? = nil, into ctx: inout GraphicsContext) {
        let r = rect.insetBy(dx: 1, dy: 1)
        guard r.width > 1, r.height > 1 else { return }
        ctx.stroke(Path(roundedRect: r, cornerRadius: min(1, min(r.width, r.height) / 2)),
                   with: .color(tint ?? outlineColor(dark: dark)), lineWidth: 1)
    }

    static func drawBall(center: CGPoint, diameter: CGFloat, into ctx: inout GraphicsContext) {
        let r = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        ctx.fill(Path(ellipseIn: r), with: .color(.smoothInk))
    }
}

/// The stairs ("What's Left") and the still band. The stairs have `position.total`
/// steps (8, all outlined, with no ball when there is no position): steps up to
/// the current one solid, the rest outlined, a ball on the current step.
struct StairTilesView: View {
    enum Layout {
        case progress(StairPosition?, ballDiameter: CGFloat)
        /// One row of tiles, for the credit sheet.
        case band
    }

    let layout: Layout
    /// The tiles' colour. Lemon everywhere but the degree page's foot, which
    /// takes the page's own sand (2026-12-13, Olisa: "set the color of the
    /// steps to match the rest of the page").
    var tint: Color = .smoothLemon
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
                // The mockup's own rule (`stairsSVG` in
                // docs/selaron-entry/degree-chat-mockups.html), which Olisa
                // picked from a screenshot: square tiles about stepW / 2.2
                // wide (5 to 12 pt), as many columns and rows as fit, so a
                // low step is one thin row and a tall one a few square rows.
                // Every step is tiles, filled up to the ball, outlined after.
                let tile = max(5, min(stepW / 2.2, 12))
                let unit = stairH / CGFloat(steps)
                for step in 0..<steps {
                    let h = unit * CGFloat(step + 1)
                    let columns = max(1, Int((stepW / tile).rounded()))
                    let rows = max(1, Int((h / tile).rounded()))
                    let colW = stepW / CGFloat(columns)
                    let rowH = h / CGFloat(rows)
                    for row in 0..<rows {
                        for col in 0..<columns {
                            let rect = CGRect(
                                x: CGFloat(step) * stepW + CGFloat(col) * colW,
                                y: size.height - CGFloat(row + 1) * rowH, width: colW, height: rowH)
                            if step < solid {
                                StairTileArt.draw(in: rect, tint: tint, into: &ctx)
                            } else {
                                StairTileArt.strokeTile(rect, dark: dark, tint: tint, into: &ctx)
                            }
                        }
                    }
                }
                if let position {
                    let top = size.height - unit * CGFloat(position.current)
                    StairTileArt.drawBall(
                        center: CGPoint(x: (CGFloat(position.current) - 0.5) * stepW, y: top - ball / 2 - 1),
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
        // inside the old foot's card.
        .accessibilityHidden(true)
    }
}
