import SwiftUI
import LowHangingFruitKit

/// A friend, organised by class (mock C4): name, year and a boop button, the
/// classes you share now, the ones they took that you are planning, then block
/// and report. Block and report each sit behind one confirmation.
struct FriendSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.friendsUI) private var friendsUI
    @Environment(\.dismiss) private var dismiss

    let id: String

    @State private var detail: FriendsDetail?
    @State private var emojiOpen = false
    @State private var reason: FriendsReportReason?
    @State private var confirmingBlock = false
    @State private var confirmingReport = false
    @State private var line: String?

    private var friend: FriendsFriend? { state.friends.friend(id: id) }
    private var first: String { detail?.firstName ?? friend?.firstName ?? "" }
    private var last: String { detail?.lastName ?? friend?.lastName ?? "" }
    private var fullName: String { "\(first) \(last)".lowercased() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                head
                if emojiOpen {
                    FriendsEmojiRow { emoji in
                        emojiOpen = false
                        Task { line = await state.friendsSendBoop(to: id, emoji: emoji) }
                    }
                    .padding(.top, 8)
                }
                if let shared = nowClasses, !shared.isEmpty {
                    FriendsSectionLabel(text: FriendsCopy.withYouNow)
                    ForEach(shared, id: \.code) { item in classRow(item.code, trailing: "now", mode: .here) }
                }
                if let planned = detail?.tookYours, !planned.isEmpty {
                    FriendsSectionLabel(text: FriendsCopy.tookWhatYouPlan)
                    ForEach(planned, id: \.code) { item in
                        classRow(item.code, trailing: item.term.lowercased(), mode: .tookIt, sameProfessor: item.sameProfessor)
                    }
                }
                safety
                if let line {
                    Text(line)
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothTomatoInk)
                        .padding(.top, 10)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .lhfSheetTheme()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await state.friendsRefreshTaps() }
        .task(id: id) { detail = await state.friendDetail(id: id) }
        .confirmationDialog(FriendsCopy.blockTitle(fullName), isPresented: $confirmingBlock, titleVisibility: .visible) {
            Button(FriendsCopy.block, role: .destructive) {
                Task { await finish { await state.block(id) } }
            }
            Button(FriendsCopy.cancel, role: .cancel) {}
        }
        .confirmationDialog(FriendsCopy.reportConfirmTitle(fullName), isPresented: $confirmingReport,
                            titleVisibility: .visible) {
            Button(FriendsCopy.reportAndBlock, role: .destructive) {
                guard let reason else { return }
                Task { await finish { await state.report(id, reason: reason) } }
            }
            Button(FriendsCopy.cancel, role: .cancel) {}
        }
    }

    private var nowClasses: [FriendsSharedClass]? { detail?.sharedNow ?? friend?.shared }

    private var head: some View {
        HStack(spacing: 12) {
            FriendAvatarView(id: id, version: detail?.avatar ?? friend?.avatar, first: first, last: last, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(fullName)
                    .font(.lhfSans(24, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(FriendsCopy.pennYear(detail?.classYear ?? friend?.classYear))
                    .font(.lhfMono(12))
                    .foregroundStyle(Color.smoothMuted)
            }
            Spacer(minLength: 8)
            FriendsBoopButton(
                state: friend?.boop ?? detail?.boop ?? .canSend,
                onTap: { Task { line = await state.friendsSendBoop(to: id) } },
                onLongPress: { emojiOpen.toggle() },
                name: first.lowercased())
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(FriendsCopy.close)
        }
        .padding(.top, 6)
    }

    private func classRow(_ code: String, trailing: String, mode: FriendsClassMode,
                          sameProfessor: Bool = false) -> some View {
        Button { friendsUI.openClass(code, mode) } label: {
            FriendsRowShell(pad: 11) {
                HStack(spacing: 12) {
                    Circle().fill(courseAccent(for: code)).frame(width: 9, height: 9)
                    Text(code)
                        .font(.lhfSans(16, weight: .bold))
                        .foregroundStyle(Color.smoothInk)
                }
            } trailing: {
                HStack(spacing: 6) {
                    FriendsTookTrailing(term: trailing, sameProfessor: sameProfessor)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color.smoothMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Block and report

    private var safety: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(FriendsCopy.reportName(first))
                .font(.lhfSans(15, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .padding(.vertical, 11)
            FlowReasons(selected: $reason)
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 16)
        .background(Color.smoothSurface.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.top, 18)
        .modifier(SafetyButtons(
            canReport: reason != nil,
            block: { confirmingBlock = true },
            report: { confirmingReport = true }))
    }

    private func finish(_ action: () async -> FriendsResult) async {
        let result = await action()
        if let error = result.error {
            line = FriendsCopy.message(for: error)
        } else {
            dismiss()
        }
    }
}

/// The four reasons as small chips; at most one is chosen.
private struct FlowReasons: View {
    @Binding var selected: FriendsReportReason?

    var body: some View {
        // Two per line is enough for four short labels.
        let all = FriendsReportReason.allCases
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(stride(from: 0, to: all.count, by: 2)), id: \.self) { start in
                HStack(spacing: 8) {
                    ForEach(all[start..<min(start + 2, all.count)], id: \.self) { reason in chip(reason) }
                }
            }
        }
    }

    private func chip(_ reason: FriendsReportReason) -> some View {
        let on = selected == reason
        return Button { selected = on ? nil : reason } label: {
            Text(FriendsCopy.reasonLabel(reason))
                .font(.lhfSans(13, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Color.smoothPaper, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(on ? Color.smoothTomato : Color.smoothRule, lineWidth: 1.5)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// "block" and "report and block", under the report box.
private struct SafetyButtons: ViewModifier {
    let canReport: Bool
    let block: () -> Void
    let report: () -> Void

    func body(content: Content) -> some View {
        VStack(spacing: 12) {
            content
            HStack(spacing: 10) {
                button(FriendsCopy.block, fill: Color.smoothSurface, ink: Color.smoothInk, action: block)
                button(FriendsCopy.reportAndBlock, fill: Color.smoothTomatoInk, ink: Color.smoothPaper, action: report)
                    .disabled(!canReport)
                    .opacity(canReport ? 1 : 0.45)
            }
        }
    }

    private func button(_ title: String, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lhfSans(15, weight: .bold))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(fill, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
