import SwiftUI
import LowHangingFruitKit
#if os(iOS) && canImport(MessageUI)
import MessageUI
#endif

/// "invite friends · n not on smooth": the phone's contacts whose numbers are
/// not a friend or a waiting candidate, searchable, each with an "invite"
/// that opens Messages to that number with the invite text. The list lives in
/// memory (`AppState.friendsInvitable`); names are never sent or saved.
/// Pushed from `FriendsPage`, reachable only while `friendsAvailable`.
struct FriendsInvitePage: View {
    @EnvironmentObject var state: AppState

    @State private var query = ""
    @State private var rows: [FriendsInviteContact] = []
    @State private var composing: FriendsInviteContact?
    @State private var canText = false

    /// What `rows` is made from; a change reruns the filter task, so `body`
    /// never filters.
    private struct RowsInput: Hashable {
        let query: String
        let all: [FriendsInviteContact]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SmoothFormHeader(title: FriendsCopy.inviteTitle, accent: .smoothCobalt, spark: .smoothMarigold)
                    .padding(.bottom, 8)
                if rows.isEmpty {
                    Text(FriendsCopy.inviteNoContacts)
                        .font(.lhfSans(14))
                        .foregroundStyle(Color.smoothMuted)
                        .padding(.vertical, 12)
                }
                ForEach(rows) { contact in row(contact) }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .tint(Color.smoothCobalt)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $query, prompt: FriendsCopy.searchContacts)
        .lhfSheetTheme()
        .onAppear {
            #if os(iOS) && canImport(MessageUI)
            canText = MFMessageComposeViewController.canSendText()
            #endif
        }
        .task { await state.friendsLoadInvitable() }
        .task(id: RowsInput(query: query, all: state.friendsInvitable)) {
            let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
            rows = needle.isEmpty
                ? state.friendsInvitable
                : state.friendsInvitable.filter { $0.name.lowercased().contains(needle) }
        }
        #if os(iOS) && canImport(MessageUI)
        .sheet(item: $composing) { contact in
            FriendsMessageComposer(number: contact.number, body: inviteText) { sent in
                if sent { state.friendsMarkInvited(contact.id) }
                composing = nil
            }
            .ignoresSafeArea()
        }
        #endif
    }

    private var inviteText: String {
        FriendsInvite.generalMessage(link: state.friendsInviteLink(code: nil))
    }

    private func row(_ contact: FriendsInviteContact) -> some View {
        FriendsRowShell(pad: 12) {
            Text(contact.name.lowercased())
                .font(.lhfSans(16, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .lineLimit(1)
        } trailing: {
            if state.friendsInvited.contains(contact.id) {
                Text(FriendsCopy.invited)
                    .font(.lhfSans(14))
                    .foregroundStyle(Color.smoothMuted)
            } else if state.friendsUsesFixtures {
                // Demo: nothing is sent, the row only says so.
                inviteLabel.onTapGesture { state.friendsMarkInvited(contact.id) }
            } else if canText {
                Button { composing = contact } label: { inviteLabel }.buttonStyle(.plain)
            } else {
                ShareLink(item: inviteText) { inviteLabel }
            }
        }
    }

    private var inviteLabel: some View {
        Text(FriendsCopy.invite)
            .font(.lhfSans(14, weight: .bold))
            .foregroundStyle(Color.smoothCobaltInk)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(Color.smoothCobalt.opacity(0.30), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

#if os(iOS) && canImport(MessageUI)
/// The system Messages composer, addressed to one number with the text filled
/// in. The student sends it; `onFinish(true)` is called only when the system
/// says it was sent.
struct FriendsMessageComposer: UIViewControllerRepresentable {
    let number: String
    let body: String
    let onFinish: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = [number]
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: @MainActor (Bool) -> Void
        init(onFinish: @escaping @MainActor (Bool) -> Void) { self.onFinish = onFinish }

        // The system calls this on the main thread; the hop only makes that
        // explicit to the compiler, since the closure touches app state.
        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) {
            let sent = result == .sent
            let finish = onFinish
            Task { @MainActor in finish(sent) }
        }
    }
}
#endif
