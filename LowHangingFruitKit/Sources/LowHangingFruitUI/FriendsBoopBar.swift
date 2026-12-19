import SwiftUI
import LowHangingFruitKit

/// The dark bar above the tab bar (mock C5) for the newest pending boop:
/// "maya booped you 👋 · CIS 1210" and "boop back". Swiping down or the x puts
/// it away and marks the boop seen; "boop back" sends the same emoji.
struct FriendsBoopBar: View {
    let boop: FriendsBoop
    let name: String
    let code: String?
    let onBoopBack: () -> Void
    let onDismiss: () -> Void

    @State private var drag: CGFloat = 0

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(FriendsCopy.boopedYou(name: name, emoji: boop.emoji))
                    .font(.lhfSans(16, weight: .semibold))
                    .foregroundStyle(Color.smoothPaper)
                    .lineLimit(1)
                if let code {
                    Text(code)
                        .font(.lhfMono(11))
                        .foregroundStyle(Color.smoothPaper.opacity(0.7))
                }
            }
            Spacer(minLength: 6)
            Button(action: onBoopBack) {
                Text(FriendsCopy.boopBack)
                    .font(.lhfSans(14, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Color.smoothLemon, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.smoothPaper.opacity(0.8))
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(FriendsCopy.dismiss)
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
        .background(Color.smoothInk, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .offset(y: drag)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { drag = max(0, $0.translation.height) }
                .onEnded { value in
                    if value.translation.height > 30 { onDismiss() }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { drag = 0 }
                })
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: FriendsCopy.dismiss, onDismiss)
        .accessibilityAction(named: FriendsCopy.boopBack, onBoopBack)
    }
}
