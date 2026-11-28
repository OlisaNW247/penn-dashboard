import SwiftUI
import LowHangingFruitKit
#if os(iOS)
import UIKit
#endif

// The one drawing of the stair's tiles, shared by the foot under the list, the
// moment's overlay and the still band. A tile's kind (from the Kit's pure
// layout) decides its colour; nothing here is figurative, and every motif is a
// plain geometric mark drawn in code so there is no artwork to license. The
// views are hidden from accessibility: the foot is a button with its own label
// and the rest is decoration.

/// What a state tile (the one tile of a step that says where the student
/// stands) looks like, in the road's own colours.
enum StairLook: Equatable {
    case done, now, registered, planned, finish

    var colour: Color {
        switch self {
        case .done: return .smoothTeal
        case .now, .registered: return .smoothMarigold
        case .planned: return .smoothCobalt
        case .finish: return .smoothInk
        }
    }

    /// Now and registered carry the road's ink edge so they read on a lemon field.
    var hasEdge: Bool { self == .now || self == .registered }

    /// The foot's strip: done, now, registered, planned, planned, finish.
    static let stripDefault: [StairLook] = [.done, .now, .registered, .planned, .planned, .finish]

    /// One look per `.done` / `.term` stop of the road, in road order, which is
    /// the order the stair's steps lie down in.
    static func looks(for road: DegreeRoad) -> [StairLook] {
        road.stops.compactMap { stop -> StairLook? in
            switch stop.kind {
            case .done: return .done
            case .term(_, let state, _, _, _, let isFinish):
                if isFinish { return .finish }
                switch state {
                case .now: return .now
                case .registered: return .registered
                case .planned, .empty: return .planned
                }
            case .advisor: return nil
            }
        }
    }
}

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
    static func fill(for kind: StairTile.Kind, look: StairLook) -> Color {
        switch kind {
        case .side: return .smoothTomatoInk
        case .field: return .smoothLemon
        case .teal: return .smoothTeal
        case .cobalt: return .smoothCobalt
        case .state: return look.colour
        case .motif(let i):
            switch i % 3 {
            case 0: return .smoothLemon
            case 1: return .smoothTeal
            default: return .smoothCobalt
            }
        }
    }

    private static func ink(forMotif i: Int) -> Color {
        switch i % 3 {
        case 0: return .smoothLemonInk
        case 1: return .smoothTealInk
        default: return .smoothCobaltInk
        }
    }

    /// Draws one tile centred in `rect`. `corner` is the radius.
    static func draw(
        kind: StairTile.Kind, look: StairLook, in rect: CGRect, corner: CGFloat,
        into ctx: inout GraphicsContext
    ) {
        guard rect.width > 0.3, rect.height > 0.3 else { return }
        let shape = Path(roundedRect: rect, cornerRadius: min(corner, min(rect.width, rect.height) / 2))
        ctx.fill(shape, with: .color(fill(for: kind, look: look)))
        if case .state = kind, look.hasEdge {
            ctx.stroke(shape, with: .color(.smoothInk), lineWidth: 1.2)
        } else if min(rect.width, rect.height) >= 4 {
            ctx.stroke(shape, with: .color(.smoothRule), lineWidth: 0.5)
        }
        if case .motif(let i) = kind, min(rect.width, rect.height) >= 5 {
            drawMotif(i, in: rect.insetBy(dx: rect.width * 0.2, dy: rect.height * 0.2), into: &ctx)
        }
    }

    /// Eight original marks: dot, rhombus, five-point star, four petals, a
    /// three-step stair, double chevron, ring with a dot, split square.
    private static func drawMotif(_ index: Int, in r: CGRect, into ctx: inout GraphicsContext) {
        let colour = GraphicsContext.Shading.color(ink(forMotif: index))
        let c = CGPoint(x: r.midX, y: r.midY)
        let s = min(r.width, r.height)
        switch index % 8 {
        case 0:
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - s * 0.3, y: c.y - s * 0.3, width: s * 0.6, height: s * 0.6)), with: colour)
        case 1:
            var p = Path()
            p.move(to: CGPoint(x: c.x, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: c.y))
            p.addLine(to: CGPoint(x: c.x, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: c.y))
            p.closeSubpath()
            ctx.fill(p, with: colour)
        case 2:
            var p = Path()
            for k in 0..<10 {
                let radius = k % 2 == 0 ? s / 2 : s / 4.2
                let angle = -Double.pi / 2 + Double(k) * Double.pi / 5
                let pt = CGPoint(x: c.x + radius * cos(angle), y: c.y + radius * sin(angle))
                if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
            ctx.fill(p, with: colour)
        case 3:
            let d = s * 0.42
            for (dx, dy) in [(-1.0, 0.0), (1.0, 0.0), (0.0, -1.0), (0.0, 1.0)] {
                let o = CGPoint(x: c.x + dx * s * 0.2, y: c.y + dy * s * 0.2)
                ctx.fill(Path(ellipseIn: CGRect(x: o.x - d / 2, y: o.y - d / 2, width: d, height: d)), with: colour)
            }
        case 4:
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY - s / 3))
            p.addLine(to: CGPoint(x: c.x - s / 6, y: r.maxY - s / 3)); p.addLine(to: CGPoint(x: c.x - s / 6, y: r.maxY - 2 * s / 3))
            p.addLine(to: CGPoint(x: r.maxX - s / 3, y: r.maxY - 2 * s / 3)); p.addLine(to: CGPoint(x: r.maxX - s / 3, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
            ctx.fill(p, with: colour)
        case 5:
            for off in [-0.22, 0.22] {
                var p = Path()
                p.move(to: CGPoint(x: r.minX, y: c.y + s * (off + 0.2)))
                p.addLine(to: CGPoint(x: c.x, y: c.y + s * (off - 0.2)))
                p.addLine(to: CGPoint(x: r.maxX, y: c.y + s * (off + 0.2)))
                ctx.stroke(p, with: colour, lineWidth: max(1, s * 0.14))
            }
        case 6:
            ctx.stroke(Path(ellipseIn: r), with: colour, lineWidth: max(1, s * 0.12))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - s * 0.12, y: c.y - s * 0.12, width: s * 0.24, height: s * 0.24)), with: colour)
        default:
            ctx.fill(Path(CGRect(x: r.minX, y: r.minY, width: r.width / 2, height: r.height)), with: colour)
            ctx.stroke(Path(r), with: colour, lineWidth: max(1, s * 0.1))
        }
    }
}

/// The foot's strip and the still band.
struct StairTilesView: View {
    enum Layout {
        /// A low stair of `steps` steps, state tiles left to right in `looks`.
        case strip(steps: Int, looks: [StairLook])
        /// One row of tiles, lemon-led, for Reduce Motion.
        case band
    }

    let layout: Layout

    var body: some View {
        Canvas { ctx, size in
            switch layout {
            case .strip(let steps, let looks):
                guard steps > 0, !looks.isEmpty else { return }
                let tiles = StairMomentPlan.tiles(stepCount: steps, rowsPerStep: 1)
                let stepW = size.width / CGFloat(steps)
                let colW = stepW / CGFloat(StairMomentPlan.columnsPerStep)
                let rowH = size.height / CGFloat(steps)
                for tile in tiles {
                    let x = CGFloat(tile.step) * stepW + CGFloat(tile.column) * colW
                    let y = size.height - CGFloat(tile.rows) * rowH + CGFloat(tile.row) * rowH
                    StairTileArt.draw(
                        kind: tile.kind, look: looks[tile.step % looks.count],
                        in: CGRect(x: x, y: y, width: colW, height: rowH).insetBy(dx: 0.25, dy: 0.25),
                        corner: 1.5, into: &ctx)
                }
            case .band:
                let side: CGFloat = 6
                let count = Int((size.width / side).rounded(.up))
                for i in 0..<count {
                    let h = StairMomentPlan.mix(i, 0, 0)
                    let kind: StairTile.Kind = h < 700 ? .field : (h < 800 ? .side : (h < 900 ? .teal : .cobalt))
                    StairTileArt.draw(
                        kind: kind, look: .done,
                        in: CGRect(x: CGFloat(i) * side, y: 0, width: side, height: size.height),
                        corner: 1, into: &ctx)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Defaults keys of the stair moment. A display preference: not synced and not
/// cleared on disconnect.
enum StairMomentKeys {
    static let fullTerm = "stairMomentFullTermV1"
}
