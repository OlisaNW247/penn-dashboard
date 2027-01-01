import SwiftUI
import LowHangingFruitKit
#if canImport(PhotosUI)
import PhotosUI
#endif

/// Menu → Friends (mock C6), and the degree tab's friends button: the student's
/// own picture and name, then the people (each current class that has friends,
/// then all friends, each with a tap button), then the settings: the switch,
/// per-class toggles drawn like the Alarm page's class rows, the classes you
/// took, blocked, leave. Pushed on the dashboard's stack as
/// `DashRoute.friends` or on the degree tab's, reachable only while
/// `friendsAvailable`. There is no row for adding by link: nothing builds it.
struct FriendsPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.friendsUI) private var friendsUI
    @Environment(\.dismiss) private var dismiss

    @State private var blocked: [FriendsPerson] = []
    @State private var past: [PastCourse] = []
    @State private var pastOpen = false
    @State private var blockedOpen = false
    @State private var confirmingLeave = false
    @State private var line: String?
    /// The friends of each current class, worked out in `.task` from the
    /// snapshot, never in `body`.
    @State private var groups: [FriendsClassGroup] = []
#if canImport(PhotosUI)
    @State private var pickerItem: PhotosPickerItem?
#endif
    @State private var savingPhoto = false
#if os(iOS)
    /// The photo just picked, waiting in the crop sheet.
    @State private var cropping: PickedPhoto?
#endif

    /// What `groups` is made from; a change reruns the task.
    private struct GroupInput: Hashable {
        let snapshot: FriendsSnapshot
        let courses: [String]
    }

    var body: some View {
        let setup = state.friendsSetup
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SmoothFormHeader(title: FriendsCopy.title, accent: .smoothCobalt, spark: .smoothMarigold)
                    .padding(.bottom, 4)

                profileHeader(setup)
                    .padding(.top, 10)

                if let line {
                    Text(line)
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothTomatoInk)
                        .padding(.top, 8)
                }

                if !state.friends.questions.isEmpty {
                    section(FriendsCopy.isThisThem)
                    ForEach(state.friends.questions.prefix(FriendsNameQuestion.shownCap)) { questionRow($0) }
                }

                if !groups.isEmpty {
                    section(FriendsCopy.inYourClasses)
                    ForEach(groups) { group in
                        classGroupHeader(group)
                        ForEach(group.friends) { friend in friendRow(friend) }
                    }
                }

                section(FriendsCopy.friendsHeader)
                if state.friends.friends.isEmpty {
                    Text(FriendsCopy.noFriends)
                        .font(.lhfSans(14))
                        .foregroundStyle(Color.smoothMuted)
                        .padding(.vertical, 8)
                } else {
                    ForEach(state.friends.friends) { friend in friendRow(friend) }
                }

                if state.friendsAvailable, !state.friendsInvitable.isEmpty {
                    NavigationLink { FriendsInvitePage() } label: {
                        FriendsRowShell(pad: 14) {
                            Text(FriendsCopy.inviteFriends(count: state.friendsInvitable.count))
                                .font(.lhfSans(16, weight: .semibold))
                                .foregroundStyle(Color.smoothInk)
                        } trailing: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.smoothMuted)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }

                if state.friendsAvailable, !state.visibleCourseCodes().isEmpty {
                    // The picture for stories and group chats: class codes only.
                    FriendsScheduleShareButton(
                        termCode: DegreePlanMath.termCode(of: Term(date: Date())),
                        codes: state.visibleCourseCodes()) {
                        FriendsRowShell(pad: 14) {
                            Text(FriendsCopy.shareSchedule)
                                .font(.lhfSans(16, weight: .semibold))
                                .foregroundStyle(Color.smoothInk)
                        } trailing: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.smoothCobaltInk)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }

                section(FriendsCopy.settingsHeader)
                switchCard(setup)

                let courses = state.visibleCourseCodes()
                if !courses.isEmpty {
                    section(FriendsCopy.classesHeader)
                    ForEach(courses, id: \.self) { classRow($0, setup: setup) }
                }

                disclosureRow(FriendsCopy.classesYouTook, count: FriendsCopy.shown(past.count), open: $pastOpen)
                if pastOpen {
                    ForEach(past, id: \.self) { course in
                        HStack {
                            Text(course.code).font(.lhfSans(15, weight: .semibold)).foregroundStyle(Color.smoothInk)
                            Spacer()
                            Text(course.term.lowercased()).font(.lhfMono(12)).foregroundStyle(Color.smoothMuted)
                        }
                        .padding(.vertical, 8)
                    }
                }

                disclosureRow(FriendsCopy.blockedHeader, count: "\(blocked.count)", open: $blockedOpen)
                    .padding(.top, 8)
                if blockedOpen {
                    ForEach(blocked) { person in
                        HStack {
                            Text("\(person.firstName) \(person.lastName)".lowercased())
                                .font(.lhfSans(15, weight: .semibold))
                                .foregroundStyle(Color.smoothInk)
                            Spacer()
                            Button(FriendsCopy.unblock) { Task { await unblock(person.id) } }
                                .font(.lhfSans(14, weight: .bold))
                                .foregroundStyle(Color.smoothCobaltInk)
                                .buttonStyle(.plain)
                        }
                        .padding(.vertical, 8)
                    }
                }

                Button { confirmingLeave = true } label: {
                    Text(FriendsCopy.leaveFriends)
                        .font(.lhfSans(16, weight: .semibold))
                        .foregroundStyle(Color.smoothTomatoInk)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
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
        .lhfSheetTheme()
        .task {
            await state.friendsRefreshTaps()
            blocked = await state.friendsBlocked()
            await state.friendsLoadInvitable()
            past = await state.friendsAllPastCourses()
        }
        .task(id: GroupInput(snapshot: state.friends, courses: state.visibleCourseCodes())) {
            groups = FriendsClassGroup.make(snapshot: state.friends, courses: state.visibleCourseCodes())
        }
        .confirmationDialog(FriendsCopy.leaveConfirmTitle, isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button(FriendsCopy.leaveConfirmButton, role: .destructive) {
                Task {
                    let result = await state.leaveFriends()
                    if let error = result.error { line = FriendsCopy.message(for: error) } else { dismiss() }
                }
            }
            Button(FriendsCopy.cancel, role: .cancel) {}
        }
    }

    // MARK: The student

    /// Their own picture (64 pt) and name. The picture is a `PhotosPicker`;
    /// the menu beside the name offers "remove photo" once one is set.
    private func profileHeader(_ setup: FriendsSetup) -> some View {
        let name = [setup.firstName, setup.lastName].compactMap { $0 }.joined(separator: " ").lowercased()
        return HStack(spacing: 14) {
#if canImport(PhotosUI)
            PhotosPicker(selection: $pickerItem, matching: .images) {
                FriendAvatarView(id: AppState.ownAvatarID, version: setup.avatar,
                                 first: setup.firstName ?? "", last: setup.lastName ?? "", size: 64)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.smoothPaper)
                            .frame(width: 22, height: 22)
                            .background(Color.smoothInk, in: Circle())
                            .offset(x: 4, y: 4)
                    }
            }
            .buttonStyle(.plain)
            .disabled(savingPhoto)
            .accessibilityLabel(FriendsCopy.profilePhoto)
#if os(iOS)
            .sheet(item: $cropping) { photo in
                FriendAvatarCropSheet(data: photo.data) { crop in
                    Task { await uploadCropped(photo, crop: crop) }
                }
            }
#endif
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task { await savePhoto(item) }
            }
#else
            FriendAvatarView(id: AppState.ownAvatarID, version: setup.avatar,
                             first: setup.firstName ?? "", last: setup.lastName ?? "", size: 64)
#endif
            Text(name)
                .font(.lhfSans(22, weight: .bold))
                .foregroundStyle(Color.smoothInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            if setup.avatar != nil {
                Menu {
                    Button(FriendsCopy.removePhoto, role: .destructive) { Task { await removePhoto() } }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.smoothMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(FriendsCopy.profilePhoto)
            }
        }
    }

#if canImport(PhotosUI)
    private func savePhoto(_ item: PhotosPickerItem) async {
        savingPhoto = true
        defer { savingPhoto = false; pickerItem = nil }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            line = FriendsCopy.couldntSavePhoto
            return
        }
#if os(iOS)
        // The student places the photo before anything is sent.
        cropping = PickedPhoto(data: data)
#else
        line = (await state.friendsSetAvatar(data)).error == nil ? nil : FriendsCopy.couldntSavePhoto
#endif
    }
#endif

#if os(iOS)
    private func uploadCropped(_ photo: PickedPhoto, crop: FriendAvatarCrop) async {
        line = (await state.friendsSetAvatar(photo.data, crop: crop)).error == nil ? nil : FriendsCopy.couldntSavePhoto
    }
#endif

    private func removePhoto() async {
        line = (await state.friendsRemoveAvatar()).error == nil ? nil : FriendsCopy.couldntSavePhoto
    }

    // MARK: People

    /// A current class: its dot and code, opening the class sheet.
    private func classGroupHeader(_ group: FriendsClassGroup) -> some View {
        Button { friendsUI.openClass(group.code, .here) } label: {
            FriendsRowShell(pad: 10) {
                HStack(spacing: 12) {
                    Circle().fill(courseAccent(for: group.code)).frame(width: 9, height: 9)
                    Text(group.code)
                        .font(.lhfSans(16, weight: .bold))
                        .foregroundStyle(Color.smoothInk)
                }
            } trailing: {
                HStack(spacing: 6) {
                    Text("\(group.friends.count)").font(.lhfMono(12))
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color.smoothMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func friendRow(_ friend: FriendsFriend) -> some View {
        FriendsTapRow(friend: friend, line: $line)
    }

    private func questionRow(_ question: FriendsNameQuestion) -> some View {
        FriendsRowShell(pad: 9) {
            Text(FriendsCopy.nameQuestion(saved: question.savedName, first: question.firstName,
                                          last: question.lastName))
                .font(.lhfSans(16, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .lineLimit(2)
        } trailing: {
            HStack(spacing: 8) {
                answerButton(FriendsCopy.yes, question, yes: true)
                answerButton(FriendsCopy.no, question, yes: false)
            }
        }
    }

    private func answerButton(_ title: String, _ question: FriendsNameQuestion, yes: Bool) -> some View {
        Button {
            Task {
                line = (await state.friendsAnswerNameQuestion(question.id, yes: yes))
                    .error.map(FriendsCopy.message(for:))
            }
        } label: {
            Text(title)
                .font(.lhfSans(14, weight: .bold))
                .foregroundStyle(yes ? Color.smoothCobaltInk : Color.smoothMuted)
                .padding(.horizontal, 13)
                .frame(height: 34)
                .background(yes ? Color.smoothCobalt.opacity(0.30) : Color.smoothSurface.opacity(0.5),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(question.savedName)")
    }

    private func section(_ title: String) -> some View {
        SmoothSectionHeader(title, accent: .smoothCobaltInk)
            .padding(.top, 24)
            .padding(.bottom, 10)
    }

    private func switchCard(_ setup: FriendsSetup) -> some View {
        let name = [setup.firstName, setup.lastName.flatMap { $0.first.map { "\($0)." } }]
            .compactMap { $0 }.joined(separator: " ")
        return HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(FriendsCopy.showMeToContacts)
                    .font(.lhfSans(17, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                Text(lockedHint ?? FriendsCopy.switchSubtitle(name: name.isEmpty ? nil : name, year: nil))
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothCobaltInk)
            }
            Spacer(minLength: 8)
            Toggle(FriendsCopy.visibleSwitch, isOn: Binding(
                get: { state.friendsSetup.visible },
                set: { on in Task {
                    line = (await state.friendsSetVisible(on)).error.map(FriendsCopy.message(for:))
                } }))
                .labelsHidden()
                .tint(Color.smoothCobalt)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color.smoothCobalt.opacity(0.30), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// "n friends are in your classes" while the switch is off and the server
    /// sent counts.
    private var lockedHint: String? {
        let n = state.friends.lockedPeople
        return !state.friendsSetup.visible && n > 0 ? FriendsCopy.lockedPeople(n) : nil
    }

    private func classRow(_ course: String, setup: FriendsSetup) -> some View {
        let key = FriendsCourseCode.normalize(course)
        let shown = !setup.hiddenCourses.contains { FriendsCourseCode.normalize($0) == key }
        return HStack(spacing: 12) {
            Circle().fill(shown ? courseAccent(for: course) : Color.smoothRule).frame(width: 10, height: 10)
            Text(state.courseDisplayName(course))
                .font(.lhfSans(15, weight: shown ? .semibold : .medium))
                .foregroundStyle(shown ? Color.smoothInk : Color.smoothMuted)
                .lineLimit(1)
            Spacer(minLength: 0)
            Toggle(state.courseDisplayName(course), isOn: Binding(
                get: { shown },
                set: { on in Task {
                    line = (await state.friendsSetHidden(code: course, hidden: !on)).error.map(FriendsCopy.message(for:))
                } }))
                .labelsHidden()
                .tint(Color.smoothCobalt)
        }
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.smoothRule.opacity(0.35)).frame(height: 1) }
    }

    private func disclosureRow(_ title: String, count: String, open: Binding<Bool>) -> some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { open.wrappedValue.toggle() } } label: {
            FriendsRowShell(pad: 14) {
                Text(title).font(.lhfSans(16, weight: .semibold)).foregroundStyle(Color.smoothInk)
            } trailing: {
                HStack(spacing: 6) {
                    Text(count).font(.lhfSans(14))
                    Image(systemName: open.wrappedValue ? "chevron.down" : "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Color.smoothMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open.wrappedValue ? "shown" : "folded")
    }

    private func unblock(_ id: String) async {
        let result = await state.friendsUnblock(id)
        if let error = result.error {
            line = FriendsCopy.message(for: error)
        } else {
            blocked.removeAll { $0.id == id }
            await state.friendsPass(force: true)
        }
    }
}


/// One person: avatar and name (opens their sheet) and the tap button, with the
/// same states and the same long-press emoji row as the class sheet. Each row
/// keeps its own emoji state, so the same friend under two classes opens
/// their own row only.
private struct FriendsTapRow: View {
    @EnvironmentObject var state: AppState
    @Environment(\.friendsUI) private var friendsUI

    let friend: FriendsFriend
    @Binding var line: String?
    @State private var emojiOpen = false

    var body: some View {
        VStack(spacing: 0) {
            FriendsRowShell(pad: 9) {
                Button { friendsUI.openFriend(friend.id) } label: {
                    HStack(spacing: 12) {
                        FriendAvatarView(id: friend.id, version: friend.avatar, first: friend.firstName,
                                         last: friend.lastName, size: 36)
                        Text("\(friend.firstName) \(friend.lastName)".lowercased())
                            .font(.lhfSans(16, weight: .semibold))
                            .foregroundStyle(Color.smoothInk)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } trailing: {
                FriendsBoopButton(
                    state: friend.boop,
                    onTap: { send("👋") },
                    onLongPress: { emojiOpen.toggle() },
                    name: friend.firstName.lowercased())
            }
            if emojiOpen {
                FriendsEmojiRow { send($0) }
            }
        }
    }

    private func send(_ emoji: String) {
        emojiOpen = false
        Task { line = await state.friendsSendBoop(to: friend.id, emoji: emoji) }
    }
}
