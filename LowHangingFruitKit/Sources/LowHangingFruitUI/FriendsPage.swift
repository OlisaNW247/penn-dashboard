import SwiftUI
import LowHangingFruitKit

/// Menu → Friends (mock C6): the switch, per-class toggles drawn like the
/// Alarm page's class rows, the classes you took, friends, blocked, leave.
/// Pushed on the dashboard's stack as `DashRoute.friends`, reachable only
/// while `friendsAvailable`. There is no row for adding by link: nothing builds it.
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

    var body: some View {
        let setup = state.friendsSetup
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SmoothFormHeader(title: FriendsCopy.title, accent: .smoothCobalt, spark: .smoothMarigold)
                    .padding(.bottom, 4)

                switchCard(setup)
                    .padding(.top, 10)

                if let line {
                    Text(line)
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothTomatoInk)
                        .padding(.top, 8)
                }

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

                section(FriendsCopy.friendsHeader)
                if state.friends.friends.isEmpty {
                    Text(FriendsCopy.noFriends)
                        .font(.lhfSans(14))
                        .foregroundStyle(Color.smoothMuted)
                        .padding(.vertical, 8)
                } else {
                    ForEach(state.friends.friends) { friend in
                        Button { friendsUI.openFriend(friend.id) } label: {
                            FriendsRowShell(pad: 10) {
                                HStack(spacing: 12) {
                                    FriendsFace(first: friend.firstName, last: friend.lastName, size: 36)
                                    Text("\(friend.firstName) \(friend.lastName)".lowercased())
                                        .font(.lhfSans(16, weight: .semibold))
                                        .foregroundStyle(Color.smoothInk)
                                }
                            } trailing: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.smoothMuted)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
            blocked = await state.friendsBlocked()
            past = await state.friendsAllPastCourses()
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
                Text(FriendsCopy.switchSubtitle(name: name.isEmpty ? nil : name, year: nil))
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
