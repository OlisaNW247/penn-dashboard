import SwiftUI
import LowHangingFruitKit

// The moment: yellow steps rise one at a time from the bottom-left to the
// top-right (outlined), a ball appears on the first and hops up them to the
// step the student is on, each step filling solid as the ball lands, the goal
// term fades in above the top step, and then the whole overlay (paper ground
// and stair) fades to the page, which has been laid out and visible underneath
// from the first frame. It plays in two places since 2026-12-09: once as
// degree mode's intro, over the hub, when the first audit lands
// (`DegreeIntro`); and as Jorge Selarón's easter egg, on a tap on the stairs on
// "What's Left" (`DegreeStairsEasterEgg`). The timing is the Kit's (`StairMomentPlan`);
// this view only draws it. It can never be the only way to see the road: any tap
// ends it, and a watchdog ends it after `StairMomentPlan.watchdog` whatever the
// timeline says, so a stalled animation cannot leave a cover over the screen.
// With no position (no history yet) it is eight outlined steps and no ball.

struct StairMomentOverlay: View {
    let variant: StairMomentVariant
    let position: StairPosition?
    let onFinish: () -> Void

    @State private var start = Date()
    @State private var finished = false
    @Environment(\.colorScheme) private var scheme

    /// About how big a tile is, in points; the grid is fitted to the stair so
    /// tiles come out near-square rather than exactly this.
    private static let tile: CGFloat = 13

    var body: some View {
        Group {
            if !finished {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince(start)
                    let frame = StairMomentPlan.frame(at: t, variant: variant, current: position?.current ?? 1)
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
        let steps = max(1, position?.total ?? 8)
        let width = size.width * 0.8
        let left = (size.width - width) / 2
        let baseline = size.height - 120
        let stepW = width / CGFloat(steps)
        let cols = max(1, Int((stepW / Self.tile).rounded()))
        let tileW = stepW / CGFloat(cols)
        let maxHeight = size.height * 0.45
        let dark = scheme == .dark
        // Steps the ball has landed on are solid; the rest stay outlined.
        let solid = position == nil ? 0 : f.solidSteps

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
            // Steps ahead are tiles too, outlined: one stroked rectangle per
            // step read as an empty box on the phone (2026-11-28).
            let rows = max(1, Int((full / Self.tile).rounded()))
            let tileH = full / CGFloat(rows)
            for row in 0..<rows {
                // The column grows from the baseline: every tile's height and
                // distance from the baseline scale together (scaleY, bottom anchored).
                let h = tileH * CGFloat(progress)
                let y = baseline - CGFloat(row + 1) * h
                for col in 0..<cols {
                    let x = left + CGFloat(step) * stepW + CGFloat(col) * tileW
                    let tile = CGRect(x: x, y: y, width: tileW, height: h)
                    if step < solid {
                        StairTileArt.draw(in: tile, into: &c)
                    } else {
                        StairTileArt.strokeTile(tile, dark: dark, into: &c)
                    }
                }
            }
        }

        guard let position else { return }
        let top = baseline - maxHeight  // top of the last step
        if f.goal > 0 {
            let label = c.resolve(
                Text("⚑ \(DegreePlanMath.termLabel(position.goalTermCode))")
                    .font(.lhfMono(13)).foregroundColor(.smoothInk))
            let x = left + (CGFloat(position.total) - 0.5) * stepW
            var layer = c
            layer.opacity = f.goal
            layer.draw(label, at: CGPoint(x: x, y: top - 18), anchor: .center)
        }
        guard f.ballVisible else { return }
        let diameter: CGFloat = 14
        let place = CGFloat(f.ballStep)
        let columnTop = baseline - maxHeight * place / CGFloat(steps)
        // A small arc between landings, up 10 pt at the middle of a hop.
        let lift = CGFloat(sin(f.hop * .pi)) * 10
        let center = CGPoint(x: left + (place - 0.5) * stepW, y: columnTop - diameter / 2 - lift)
        StairTileArt.drawBall(center: center, diameter: diameter, into: &c)
        if f.goal > 0 {
            let here = c.resolve(Text("you are here").font(.lhfMono(10)).foregroundColor(.smoothMuted))
            let width = here.measure(in: CGSize(width: 200, height: 30)).width
            // Above and to the left, over the lower steps; kept on screen.
            let x = max(12, center.x + 6 - width)
            var layer = c
            layer.opacity = f.goal
            layer.draw(here, at: CGPoint(x: x, y: center.y - 20), anchor: .leading)
        }
    }
}
