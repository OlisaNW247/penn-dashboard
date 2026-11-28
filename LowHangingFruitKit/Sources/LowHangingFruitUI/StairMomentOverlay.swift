import SwiftUI
import LowHangingFruitKit

// The moment: tiles assemble into a stair, the stair turns a quarter turn and
// lies down into the road's rows, and the overlay fades to the road, which has
// been laid out and visible underneath from the first frame. The timing and the
// tile layout are the Kit's (`StairMomentPlan`); this view only draws them. It
// can never be the only way to see the road: any tap ends it, and a watchdog
// ends it after `StairMomentPlan.watchdog` whatever the timeline says, so a
// stalled animation cannot leave a cover over the student's screen.

struct StairMomentOverlay: View {
    let variant: StairMomentVariant
    let looks: [StairLook]
    /// The road's row rectangles by step index, in this overlay's own space.
    let rects: [Int: CGRect]
    let onFinish: () -> Void

    @State private var start = Date()
    @State private var finished = false
    @State private var tiles: [StairTile] = []

    private static let tile: CGFloat = 10

    var body: some View {
        Group {
            if !finished {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince(start)
                    let frame = StairMomentPlan.frame(at: t, variant: variant)
                    content(frame)
                        .onChange(of: frame.finished) { _, done in if done { end() } }
                }
                .contentShape(Rectangle())
                .onTapGesture { end() }
            }
        }
        .allowsHitTesting(!finished)
        .task {
            tiles = StairMomentPlan.tiles(stepCount: max(1, looks.count))
            try? await Task.sleep(nanoseconds: UInt64(StairMomentPlan.watchdog * 1_000_000_000))
            end()
        }
    }

    private func end() {
        guard !finished else { return }
        finished = true
        onFinish()
    }

    @ViewBuilder
    private func content(_ f: StairMomentFrame) -> some View {
        if variant == .crossFade {
            Color.smoothPaper.ignoresSafeArea().opacity(1 - f.road)
        } else {
            ZStack {
                Color.smoothPaper.ignoresSafeArea().opacity(f.tiles * (1 - 0.6 * f.lie))
                GeometryReader { geo in
                    Canvas { ctx, size in draw(f, size: size, into: &ctx) }
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                .opacity(f.tiles)
            }
        }
    }

    private func easeOutBack(_ x: Double) -> Double {
        let c1 = 1.70158, c3 = c1 + 1
        let p = min(1, max(0, x)) - 1
        return 1 + c3 * p * p * p + c1 * p * p
    }

    private func draw(_ f: StairMomentFrame, size: CGSize, into ctx: inout GraphicsContext) {
        let steps = max(1, looks.count)
        let base = size.height - 100
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        let origin = CGPoint(x: size.width / 2, y: size.height - 60)
        let theta = Double.pi / 2 * f.turn
        let groupScale: Double = variant == .full ? 0.18 + 0.82 * min(1, f.assemble * 300 / 220) : 1
        let maxRaw = Double((steps - 1) * 28 + (steps * 4 - 1) * 7 + 30)
        let delayScale = min(1, 190 / maxRaw)
        let ms = f.assemble * 300
        let tileSize = Double(Self.tile)

        for tile in tiles {
            let raw = Double(tile.step * 28 + tile.row * 7) + (tile.kind == .state ? 30 : 0)
            let pop = easeOutBack((ms - raw * delayScale) / 110)
            guard pop > 0.001 else { continue }

            // Where the tile stands in the stair, then scaled about the foot.
            var x = 46 + Double(tile.step) * Double(StairMomentPlan.columnsPerStep) * tileSize
                + Double(tile.column) * tileSize + tileSize / 2
            var y = Double(base) - Double(tile.rows) * tileSize + Double(tile.row) * tileSize + tileSize / 2
            x = origin.x + (x - origin.x) * groupScale
            y = origin.y + (y - origin.y) * groupScale
            // The quarter turn about the view's centre (clockwise on screen).
            let dx = x - centre.x, dy = y - centre.y
            let rx = centre.x + dx * cos(theta) - dy * sin(theta)
            let ry = centre.y + dx * sin(theta) + dy * cos(theta)

            let target = targetRect(step: tile.step, size: size)
            var pos = CGPoint(x: rx, y: ry)
            var w = tileSize * groupScale * pop, h = w
            var corner = 2.0
            if f.lie > 0 {
                let tx: Double, ty: Double, tw: Double, th: Double
                if tile.kind == .state {
                    tx = target.minX + 14; ty = target.midY; tw = 15; th = 15
                    corner = 2 + (7.5 - 2) * f.lie
                } else {
                    let u = (Double(tile.row) + 0.5) / Double(tile.rows)
                    let v = (Double(tile.column) + 0.5) / Double(StairMomentPlan.columnsPerStep)
                    tx = target.minX + u * target.width; ty = target.minY + v * target.height
                    tw = max(2, target.width / Double(tile.rows) - 0.5)
                    th = max(2, target.height / Double(StairMomentPlan.columnsPerStep) - 0.5)
                }
                pos = CGPoint(x: rx + (tx - rx) * f.lie, y: ry + (ty - ry) * f.lie)
                w += (tw - w) * f.lie
                h += (th - h) * f.lie
            }
            let rect = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
            let look = looks[tile.step % looks.count]
            let psi = theta * (1 - f.lie)
            // A square looks the same at a quarter turn, so only the
            // in-between angles pay for a rotated context.
            let quarter = abs(psi) < 0.01 || abs(psi - Double.pi / 2) < 0.01
            var c = ctx
            c.translateBy(x: pos.x, y: pos.y)
            if !quarter { c.rotate(by: .radians(psi)) }
            StairTileArt.draw(kind: tile.kind, look: look, in: rect, corner: corner, into: &c)
        }
    }

    /// The road row a step lies down into. A step whose row was not reported
    /// (scrolled away, or the road has fewer rows) lies below the last known
    /// row, evenly spaced; with none known, a column of rows from the top.
    private func targetRect(step: Int, size: CGSize) -> CGRect {
        if let r = rects[step] { return r }
        if let last = rects.keys.filter({ $0 < step }).max(), let r = rects[last] {
            return r.offsetBy(dx: 0, dy: CGFloat(step - last) * (r.height + 12))
        }
        return CGRect(x: 20, y: 120 + CGFloat(step) * 52, width: size.width - 40, height: 40)
    }
}
