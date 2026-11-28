import SwiftUI
import LowHangingFruitKit
#if os(iOS)
import UIKit
#endif

// The one drawing of the stair's tiles, shared by the foot under the list, the
// still Reduce Motion band and the credit sheet's band. Every tile is the same
// pure yellow (`smoothLemon`, the owner's call of 2026-11-28); what makes it
// read as tiled is the grout, which is nothing drawn at all: the paper ground
// shows through a small gap between tiles. The views are hidden from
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
}

/// The foot's strip and the still band.
struct StairTilesView: View {
    enum Layout {
        /// A low stair of `steps` steps.
        case strip(steps: Int)
        /// One row of tiles, for Reduce Motion and the credit sheet.
        case band
    }

    let layout: Layout

    var body: some View {
        Canvas { ctx, size in
            switch layout {
            case .strip(let steps):
                guard steps > 0 else { return }
                let tiles = StairMomentPlan.tiles(stepCount: steps, rowsPerStep: 1)
                let stepW = size.width / CGFloat(steps)
                let colW = stepW / CGFloat(StairMomentPlan.columnsPerStep)
                let rowH = size.height / CGFloat(steps)
                for tile in tiles {
                    let x = CGFloat(tile.step) * stepW + CGFloat(tile.column) * colW
                    let y = size.height - CGFloat(tile.rows) * rowH + CGFloat(tile.row) * rowH
                    StairTileArt.draw(in: CGRect(x: x, y: y, width: colW, height: rowH), into: &ctx)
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
        .background(Color.smoothPaper)
        .accessibilityHidden(true)
    }
}

/// Defaults keys of the stair moment. A display preference: not synced and not
/// cleared on disconnect.
enum StairMomentKeys {
    static let fullTerm = "stairMomentFullTermV1"
}
