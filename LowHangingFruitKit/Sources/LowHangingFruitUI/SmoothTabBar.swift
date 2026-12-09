import SwiftUI

/// The three pages of the bottom bar: the dashboard, the ask chat, and the
/// grid of everything else.
///
/// Added 2026-12-08 at the owner's request, copying the ChatGPT iPhone app's
/// layout (a three-button bar, a chat page, and a "more" grid of big tiles).
/// The app always opens on `.home`; nothing persists the choice.
enum SmoothTab: Hashable, CaseIterable {
    case home, ask, more

    /// Lowercase, as the rest of the app speaks, and read aloud by VoiceOver.
    var label: String {
        switch self {
        case .home: "home"
        case .ask: "ask"
        case .more: "more"
        }
    }

    /// `more` and `home` fill when selected; `sparkles` has no filled twin.
    func symbol(selected: Bool) -> String {
        switch self {
        case .home: selected ? "house.fill" : "house"
        case .ask: "sparkles"
        case .more: selected ? "circle.grid.2x2.fill" : "circle.grid.2x2"
        }
    }
}

/// The bar itself. Measured from ChatGPT on a 402pt-wide phone: three items
/// about 86pt apart, the group centred, the selected one in a roughly 66x42pt
/// pill that slides between them. The pill wears the todo/all/prev switch's
/// selected-segment fill (`SmoothSegmentPicker`) so the two controls match.
///
/// Opaque paper, no divider and no shadow: the page above ends at its top
/// edge (`ContentView` attaches it as a bottom safe-area inset).
struct SmoothTabBar: View {
    @Binding var selection: SmoothTab
    @Namespace private var pill

    static let itemWidth: CGFloat = 86
    static let pillSize = CGSize(width: 66, height: 42)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SmoothTab.allCases, id: \.self) { tab in
                let isSelected = tab == selection
                Button { select(tab) } label: {
                    Image(systemName: tab.symbol(selected: isSelected))
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(isSelected ? Color.smoothInk : Color.smoothMuted)
                        .frame(width: Self.itemWidth, height: Self.pillSize.height)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.smoothRule.opacity(0.72))
                                    .frame(width: Self.pillSize.width, height: Self.pillSize.height)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: selection)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.smoothPaper)
        #if os(iOS)
        .sensoryFeedback(.selection, trigger: selection)
        #endif
    }

    private func select(_ tab: SmoothTab) {
        guard tab != selection else { return }
        // Not wrapped in an animation block: that would crossfade every page in `ContentView`.
        // The spring sits on the bar's own HStack, so only the pill slides.
        selection = tab
    }
}
