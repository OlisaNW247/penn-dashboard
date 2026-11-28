import SwiftUI
import LowHangingFruitKit

// The moment: yellow steps rise one at a time from the bottom-left to the
// top-right, then the whole overlay (paper ground and stair) fades to the road,
// which has been laid out and visible underneath from the first frame. The
// timing is the Kit's (`StairMomentPlan`); this view only draws it. It can never
// be the only way to see the road: any tap ends it, and a watchdog ends it after
// `StairMomentPlan.watchdog` whatever the timeline says, so a stalled animation
// cannot leave a cover over the student's screen.

struct StairMomentOverlay: View {
    let variant: StairMomentVariant
    let stepCount: Int
    let onFinish: () -> Void

    @State private var start = Date()
    @State private var finished = false

    /// About how big a tile is, in points; the grid is fitted to the stair so
    /// tiles come out near-square rather than exactly this.
    private static let tile: CGFloat = 13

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
            Color.smoothPaper.ignoresSafeArea().opacity(f.fade)
        } else {
            ZStack {
                Color.smoothPaper.ignoresSafeArea()
                GeometryReader { geo in
                    Canvas { ctx, size in draw(f, size: size, into: &ctx) }
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .opacity(f.fade)
        }
    }

    private func draw(_ f: StairMomentFrame, size: CGSize, into ctx: inout GraphicsContext) {
        let steps = max(1, stepCount)
        let width = size.width * 0.8
        let left = (size.width - width) / 2
        let baseline = size.height - 120
        let stepW = width / CGFloat(steps)
        let cols = max(1, Int((stepW / Self.tile).rounded()))
        let tileW = stepW / CGFloat(cols)
        let maxHeight = size.height * 0.45

        // The fade phase also lifts the stair a little and shrinks it, about the
        // foot of its middle, so it leaves rather than just dimming.
        let gone = 1 - f.fade
        var c = ctx
        let pivot = CGPoint(x: size.width / 2, y: baseline)
        c.translateBy(x: pivot.x, y: pivot.y - 24 * gone)
        c.scaleBy(x: 1 - 0.04 * gone, y: 1 - 0.04 * gone)
        c.translateBy(x: -pivot.x, y: -pivot.y)

        for step in 0..<steps {
            let progress = StairMomentPlan.stepRise(step: step, stepCount: steps, rise: f.rise)
            guard progress > 0.001 else { continue }
            let full = maxHeight * CGFloat(step + 1) / CGFloat(steps)
            let rows = max(1, Int((full / Self.tile).rounded()))
            let tileH = full / CGFloat(rows)
            for row in 0..<rows {
                // The column grows from the baseline: every tile's height and
                // distance from the baseline scale together (scaleY, bottom anchored).
                let h = tileH * CGFloat(progress)
                let y = baseline - CGFloat(row + 1) * h
                for col in 0..<cols {
                    let x = left + CGFloat(step) * stepW + CGFloat(col) * tileW
                    StairTileArt.draw(in: CGRect(x: x, y: y, width: tileW, height: h), into: &c)
                }
            }
        }
    }
}
