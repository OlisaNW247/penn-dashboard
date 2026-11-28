import SwiftUI
import LowHangingFruitKit

// The foot of the stairs: the one way into degree mode from the dashboard. A
// small stair (solid to the step the student is on, a ball there, outlined
// beyond) under the list (a card, in todo and all) or, once the list is
// empty and the celebration is showing, a quiet strip and one line under it.
// Whether it shows and what it says are the Kit's rules (`StairFoot`); this
// view only draws them. The tap hands the moment to the degree screen through
// `AppState.pendingStairEntry` and pushes without an animation, because the
// overlay is the transition; under VoiceOver it is an ordinary push.

struct DegreeStairFootView: View {
    let placement: StairFootPlacement
    let position: StairPosition?
    /// The term whose registration is near, when it is: the card's line then
    /// reads "plan spring 2027 ↑" in place of the step line. The quiet form
    /// under "go enjoy life" is unchanged.
    var registrationTerm: String? = nil
    let open: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var quietShown = false

    var body: some View {
        switch placement {
        case .none:
            EmptyView()
        case .underList:
            Button(action: open) { card }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isButton)
        case .quietUnderCelebration:
            Button(action: open) { quiet }
                .buttonStyle(.plain)
                .opacity(quietShown ? 1 : 0)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isButton)
                // Fades up after the celebration has had its moment: shown at
                // once under Reduce Motion, 0.8 s late otherwise.
                .task {
                    if reduceMotion { quietShown = true; return }
                    try? await Task.sleep(nanoseconds: 800_000_000)
                    withAnimation(.easeOut(duration: 0.3)) { quietShown = true }
                }
        }
    }

    private var label: String { StairFoot.accessibilityLabel(position) }

    /// Stairs on the left, the words beside them, a chevron: a position and a
    /// goal, never a forecast (see `StairFoot`).
    private var card: some View {
        HStack(spacing: 12) {
            StairTilesView(layout: .progress(position, ballDiameter: 6))
                .frame(width: 120, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("degree")
                    .font(.lhfSans(13, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                if let line = registrationTerm.map({ DegreeConversation.footNudge($0) }) ?? StairFoot.cardLine(position) {
                    Text(line)
                        .font(.lhfMono(10.5))
                        .foregroundStyle(Color.smoothMuted)
                }
            }
            Spacer(minLength: 8)
            Text("›")
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothMuted)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color.smoothSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var quiet: some View {
        VStack(spacing: 6) {
            StairTilesView(layout: .progress(position, ballDiameter: 6))
                .frame(width: 140, height: 30)
            Text(StairFoot.quietLine(position))
                .font(.lhfMono(10))
                .foregroundStyle(Color.smoothMuted)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
}

/// What the degree screen's credit line opens. Plain words, one public link.
struct SelaronCreditSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StairTilesView(layout: .band)
                .frame(height: 12)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            Text("inspired by the escadaria selarón in rio de janeiro, made by jorge selarón (1947–2013) with tiles from visitors around the world.")
                .font(.lhfSans(15))
                .foregroundStyle(Color.smoothInk)
            Text("not affiliated with his estate or the city.")
                .font(.lhfSans(13))
                .foregroundStyle(Color.smoothMuted)
            Link("escadaria selarón ↗", destination: URL(string: "https://pt.wikipedia.org/wiki/Escadaria_Selar%C3%B3n")!)
                .font(.lhfSans(14, weight: .semibold))
                .foregroundStyle(Color.smoothTealInk)
            Spacer(minLength: 0)
            Button("close") { dismiss() }
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothMuted)
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .background(Color.smoothPaper.ignoresSafeArea())
    }
}
