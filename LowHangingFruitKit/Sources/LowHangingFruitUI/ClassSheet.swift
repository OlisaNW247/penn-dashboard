import SwiftUI
import LowHangingFruitKit

/// The class sheet (mock C2), and before setup is done the same sheet with the
/// three setup rows (mock C1). Opened by tapping a class code on a card, a row
/// in the degree schedule or from a friend's sheet. Data loads in `.task`,
/// never in `body`; everything here is behind `friendsAvailable` at the
/// presenting end (`ContentView`).
struct ClassSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.friendsUI) private var friendsUI
    @Environment(\.dismiss) private var dismiss

    let code: String
    let mode: FriendsClassMode

    @State private var data = FriendsClassData()
    @State private var loaded = false
    /// Drawn once per sheet, so the invite words rotate between sheets and
    /// hold still while this one is open.
    @State private var invitePick = Int.random(in: 0..<1000)
    @State private var emojiFor: String?
    @State private var line: String?

    // Setup (C1)
    @State private var email = ""
    @State private var codeSent = false
    @State private var digits = ""
    @State private var phone = ""
    @State private var first = ""
    @State private var last = ""
    @State private var askName = false
    @State private var busy = false
    /// Whether the student had no number saved when the sheet opened: that is
    /// a profile being set up now, whose last-step switch starts ON. Nothing
    /// is made visible until "done".
    @State private var startedWithoutNumber: Bool?
    /// The switch as the student left it; nil until they touch it.
    @State private var wantsVisible: Bool?

    /// The setup fields, so each step hands the keyboard to the next.
    private enum Field: Hashable { case email, code, number }
    @FocusState private var focus: Field?
    @State private var pendingFocus: Field?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                head
                if state.friendsNeedsSetup {
                    if lockedHere { lockedBody } else { setup }
                } else {
                    classBody
                }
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
        // Setup does not fit the half sheet on a standard iPhone: the switch
        // and "done" were cut off on an iPhone 17 in the two-phone run. The
        // locked view is short and opened full height there too, so it is
        // left out.
        .presentationDetents(Self.fullHeight(needsSetup: state.friendsNeedsSetup, showsLocked: lockedHere)
                             ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            if startedWithoutNumber == nil { startedWithoutNumber = !state.friendsSetup.hasPhone }
        }
        .task { await state.friendsRefreshTaps() }
        // After the render that shows the next field, or there is nothing
        // to take focus yet.
        .onChange(of: pendingFocus) { _, field in
            guard let field else { return }
            focus = field
            pendingFocus = nil
        }
        .task(id: code) {
            data = await state.friendsClassSheetData(code: code)
            loaded = true
        }
    }

    /// Full height only for the setup steps, which do not fit half.
    nonisolated static func fullHeight(needsSetup: Bool, showsLocked: Bool) -> Bool {
        needsSetup && !showsLocked
    }

    /// The class's name under its code. When nothing knows a name the
    /// fallback used to be the code again in lowercase, which the two-phone
    /// run showed as "CIS 1210" over "cis 1210"; a short plain title stands in.
    private var sheetTitle: String {
        let name = (data.name ?? state.courseDisplayName(code)).lowercased()
        let same = name.filter { !$0.isWhitespace } == code.lowercased().filter { !$0.isWhitespace }
        return same ? FriendsCopy.classSheetFallbackTitle : name
    }

    // MARK: Invites

    private var inviteCode: String { FriendsCourseCode.normalize(code) ?? code.uppercased() }

    private var inviteText: String {
        FriendsInvite.message(
            code: inviteCode, friends: max(data.here.count, state.friends.classCount(for: code)),
            pick: invitePick, link: state.friendsInviteLink(code: inviteCode))
    }

    private var chatText: String {
        FriendsInvite.classChatMessage(
            code: inviteCode, friends: max(data.here.count, state.friends.classCount(for: code)),
            pick: invitePick, link: state.friendsInviteLink(code: inviteCode))
    }

    /// The big button of an empty class.
    private var inviteButton: some View {
        ShareLink(item: inviteText) {
            Text(FriendsCopy.inviteSomeone(in: inviteCode))
                .font(.lhfSans(16, weight: .bold))
                .foregroundStyle(Color.smoothPaper)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Color.smoothInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        // A share sheet reports nothing back, so opening it is the signal
        // that an invite may be going out.
        .simultaneousGesture(TapGesture().onEnded { state.friendsStartFastMatching() })
        .padding(.top, 12)
    }

    private func shareRow(_ title: String, text: String) -> some View {
        ShareLink(item: text) {
            FriendsRowShell(pad: 14, border: false) {
                Text(title)
                    .font(.lhfSans(16, weight: .semibold))
                    .foregroundStyle(Color.smoothCobaltInk)
            } trailing: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.smoothCobaltInk)
            }
            .contentShape(Rectangle())
        }
    }

    // MARK: Locked (the switch is off, the server sent counts)

    private var lockedHere: Bool {
        state.friendsSetup.isSwitchedOff && state.friends.lockedCount(for: code) > 0
    }

    private var lockedBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color.smoothCobaltInk)
            Text(FriendsCopy.friendsInClass(state.friends.lockedCount(for: code)))
                .font(.lhfSans(20, weight: .bold))
                .foregroundStyle(Color.smoothInk)
            Button {
                Task {
                    await run { await state.friendsSetVisible(true) } onOK: {}
                    data = await state.friendsClassSheetData(code: code)
                }
            } label: {
                Text(FriendsCopy.turnOnToSee)
                    .font(.lhfSans(16, weight: .bold))
                    .foregroundStyle(Color.smoothPaper)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.smoothInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(busy)
        }
        .padding(.top, 18)
    }

    // MARK: Head

    private var head: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(code.uppercased())
                    .font(.lhfMono(12, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(courseAccentInk(for: code))
                Text(sheetTitle)
                    .font(.lhfSans(26, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(FriendsCopy.close)
        }
    }

    // MARK: The class

    @ViewBuilder
    private var classBody: some View {
        if mode == .tookIt {
            tookSection
            hereSection
        } else {
            hereSection
            tookSection
        }
        if loaded, data.here.isEmpty {
            Text(FriendsCopy.noFriendsHere)
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothMuted)
                .padding(.top, 18)
            inviteButton
        }
        if loaded {
            if !data.here.isEmpty { shareRow(FriendsCopy.invite, text: inviteText) }
            shareRow(FriendsCopy.shareToClassChat, text: chatText)
        }
        FriendsRowShell(pad: 16, border: false) {
            Text(FriendsCopy.showMeInThisClass)
                .font(.lhfSans(16, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
        } trailing: {
            Toggle(FriendsCopy.showMeInThisClass, isOn: Binding(
                get: { !hidden },
                set: { on in Task { await setShown(on) } }))
                .labelsHidden()
                .tint(Color.smoothCobalt)
        }
        .padding(.top, 6)
    }

    private var hidden: Bool {
        let key = FriendsCourseCode.normalize(code)
        return state.friendsSetup.hiddenCourses.contains { FriendsCourseCode.normalize($0) == key }
    }

    @ViewBuilder
    private var hereSection: some View {
        if !data.here.isEmpty {
            FriendsSectionLabel(text: FriendsCopy.hereNowCount(data.here.count))
            ForEach(data.here) { person in
                VStack(spacing: 0) {
                    FriendsRowShell(pad: 9) {
                        personLabel(person.id, first: person.firstName, last: person.lastName, avatar: person.avatar)
                    } trailing: {
                        FriendsBoopButton(
                            state: state.friendsBoopState(of: person.id),
                            onTap: { send(person.id, emoji: "👋") },
                            onLongPress: { emojiFor = emojiFor == person.id ? nil : person.id },
                            name: person.firstName.lowercased())
                    }
                    if emojiFor == person.id {
                        FriendsEmojiRow { emoji in send(person.id, emoji: emoji) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var tookSection: some View {
        if !data.took.isEmpty {
            FriendsSectionLabel(text: FriendsCopy.tookCount(data.took.count))
            ForEach(data.took) { person in
                FriendsRowShell(pad: 9) {
                    personLabel(person.id, first: person.firstName, last: person.lastName, avatar: person.avatar)
                } trailing: {
                    FriendsTookTrailing(term: person.term, sameProfessor: person.sameProfessor)
                }
            }
        }
    }

    private func personLabel(_ id: String, first: String, last: String, avatar: Int?) -> some View {
        Button { friendsUI.openFriend(id) } label: {
            HStack(spacing: 12) {
                FriendAvatarView(id: id, version: avatar, first: first, last: last, size: 38)
                Text("\(first) \(last)".lowercased())
                    .font(.lhfSans(16, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func send(_ id: String, emoji: String) {
        emojiFor = nil
        Task { line = await state.friendsSendBoop(to: id, emoji: emoji) }
    }

    private func setShown(_ on: Bool) async {
        if let error = (await state.friendsSetHidden(code: code, hidden: !on)).error {
            line = FriendsCopy.message(for: error)
        }
    }

    // MARK: Setup (C1)

    private var setup: some View {
        let setupState = state.friendsSetup
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(FriendsCopy.seeWhosInThisClass)
                    .font(.lhfSans(20, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                Text(FriendsCopy.fromYourContacts)
                    .font(.lhfSans(14))
                    .foregroundStyle(Color.smoothCobaltInk)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.smoothCobalt.opacity(0.30), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.top, 18)

            emailStep(setupState)
            numberStep(setupState)
            contactsStep(setupState)

            FriendsRowShell(pad: 16, border: false) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(FriendsCopy.showMeToContacts)
                        .font(.lhfSans(16, weight: .semibold))
                        .foregroundStyle(Color.smoothInk)
                    Text(FriendsCopy.contactsCanSee)
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothMuted)
                }
            } trailing: {
                // On by default for a profile being set up; nothing is sent
                // until "done", so nobody is visible before they finish.
                Toggle(FriendsCopy.visibleSwitch, isOn: Binding(
                    get: { switchValue },
                    set: { wantsVisible = $0 }))
                    .labelsHidden()
                    .tint(Color.smoothCobalt)
            }

            Button { Task { await finishSetup() } } label: {
                Text(FriendsCopy.done)
                    .font(.lhfSans(16, weight: .bold))
                    .foregroundStyle(Color.smoothPaper)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Color.smoothInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
    }

    private var switchValue: Bool {
        wantsVisible ?? FriendsSetup.switchDefault(
            startedWithoutNumber: startedWithoutNumber ?? false, serverVisible: state.friendsSetup.visible)
    }

    /// "done": sends the switch once, only when it differs from the server's
    /// and the profile can take it, then closes.
    private func finishSetup() async {
        let setup = state.friendsSetup
        if let want = FriendsSetup.doneAction(
            want: switchValue, serverVisible: setup.visible, verified: setup.verified, hasPhone: setup.hasPhone) {
            busy = true
            let result = await state.friendsSetVisible(want)
            busy = false
            if let error = result.error {
                line = FriendsCopy.message(for: error)
                return
            }
        }
        dismiss()
    }

    private func stepRow<Trailing: View>(_ title: String, done: Bool,
                                         @ViewBuilder trailing: @escaping () -> Trailing) -> some View {
        FriendsRowShell(pad: 13) {
            HStack(spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(done ? Color.smoothTealInk : Color.smoothRule)
                Text(title)
                    .font(.lhfSans(16, weight: .semibold))
                    .foregroundStyle(done ? Color.smoothMuted : Color.smoothInk)
            }
        } trailing: { trailing() }
    }

    private func field(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.lhfSans(16))
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(Color.smoothSurface.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            #endif
    }

    private func smallButton(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lhfSans(14, weight: .bold))
                .foregroundStyle(Color.smoothCobaltInk)
                .padding(.horizontal, 13)
                .frame(height: 34)
                .background(Color.smoothCobalt.opacity(0.30), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled || busy)
        .opacity(enabled ? 1 : 0.5)
    }

    @ViewBuilder
    private func emailStep(_ s: FriendsSetup) -> some View {
        stepRow(FriendsCopy.pennEmail, done: s.verified) {
            if s.verified {
                Text(s.email ?? "")
                    .font(.lhfSans(14))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
        if !s.verified {
            VStack(alignment: .leading, spacing: 8) {
                field(FriendsCopy.emailPlaceholder, text: $email)
                    .focused($focus, equals: .email)
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    #endif
                if codeSent {
                    field(FriendsCopy.codePlaceholder, text: $digits)
                        .focused($focus, equals: .code)
                        #if os(iOS)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numberPad)
                        #endif
                    HStack {
                        Text(FriendsCopy.codeSent)
                            .font(.lhfMono(11))
                            .foregroundStyle(Color.smoothMuted)
                        Spacer()
                        smallButton(FriendsCopy.checkCode, enabled: digits.count >= 6) {
                            Task {
                                await run { await state.friendsCheckCode(email: email, code: digits) }
                                    onOK: { pendingFocus = .number }
                            }
                        }
                    }
                } else {
                    HStack {
                        Spacer()
                        smallButton(FriendsCopy.sendCode, enabled: email.contains("@")) {
                            Task {
                                await run { await state.friendsSendCode(email: email) } onOK: {
                                    codeSent = true
                                    pendingFocus = .code
                                }
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func numberStep(_ s: FriendsSetup) -> some View {
        stepRow(FriendsCopy.yourNumber, done: s.hasPhone) {
            if s.hasPhone {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).opacity(0)
            }
        }
        if s.verified, !s.hasPhone {
            VStack(alignment: .leading, spacing: 8) {
                if askName {
                    HStack(spacing: 8) {
                        field(FriendsCopy.firstNamePlaceholder, text: $first)
                        field(FriendsCopy.lastNamePlaceholder, text: $last)
                    }
                }
                field(FriendsCopy.numberPlaceholder, text: $phone)
                    .focused($focus, equals: .number)
                    #if os(iOS)
                    .keyboardType(.phonePad)
                    #endif
                HStack {
                    Spacer()
                    smallButton(FriendsCopy.save, enabled: !phone.isEmpty) {
                        Task {
                            let result = await state.friendsSaveProfile(
                                phone: phone, firstName: askName ? first : nil, lastName: askName ? last : nil)
                            if result.error == .needsName, !askName {
                                // Canvas gave no name: ask for it, starting from the one typed in onboarding.
                                let suggested = state.friendsSuggestedName
                                first = suggested.first
                                last = suggested.last
                                askName = true
                            }
                            line = result.error.map(FriendsCopy.message(for:))
                        }
                    }
                }
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func contactsStep(_ s: FriendsSetup) -> some View {
        stepRow(FriendsCopy.contacts, done: s.contactsAllowed) {
            if !s.contactsAllowed {
                smallButton(FriendsCopy.allow) {
                    Task {
                        busy = true
                        let allowed = await state.friendsAllowContacts()
                        busy = false
                        line = allowed ? nil : FriendsCopy.message(for: .contactsDenied)
                    }
                }
            }
        }
    }

    /// Runs one setup action, shows its one short line, and clears it on success.
    private func run(_ action: () async -> FriendsResult, onOK: () -> Void = {}) async {
        busy = true
        let result = await action()
        busy = false
        if let error = result.error {
            line = FriendsCopy.message(for: error)
        } else {
            line = nil
            onOK()
        }
    }
}
