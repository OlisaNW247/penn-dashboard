import SwiftUI
import LowHangingFruitKit

/// The pages the hub's quiet links push (`DegreeProgressView`'s
/// `navigationDestination`). Marco's names, as he wrote them (2026-12-09), are
/// the pages' titles. Until 2026-12-11 these were four tiles with "Ask"; Olisa
/// took the tiles off ("remove all of those") and the chat moved onto the hub,
/// so "Ask" is not a route any more.
enum DegreeHubRoute: String, Hashable, Identifiable, CaseIterable {
    case plan, whatsLeft, sandbox

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plan: return "Plan Classes"
        case .whatsLeft: return "What's Left"
        case .sandbox: return "Sandbox"
        }
    }
}

/// What a proposal card pushes: the page for one chat message's proposal.
struct DegreeProposalRoute: Hashable, Identifiable {
    let messageID: UUID
    var id: UUID { messageID }
}

/// Degree mode after the first audit. 2026-12-11 (Olisa, replacing the hub of
/// 2026-12-09): the schedule on top, the chat under it filling the rest, no
/// tiles. Top to bottom, in one scroll view the chat owns
/// (`DegreeConversationView`):
///
/// 1. "Schedule" as the page title, and at the top right the sandbox button
///    in place of the shape cluster (2026-12-12, Olisa: "the sandbox button
///    should be on the top right of the degree page"), no term name: the
///    switch says which term.
/// 2. The status line, only while Penn is being read or needs the student.
/// 3. A three-way switch, current sem · next sem · full schedule, opening on
///    current sem: the term flat on the paper (name, cu, mean difficulty,
///    the classes between hairline rules) or a grid of small neutral term
///    blocks that each push the single-term page.
/// 4. Under the schedule, only a small pencil on the right (an edit sheet for
///    the term shown). The text link row for what's left is gone: since 2026-12-12
///    (Olisa's declutter) "what's left" is a small icon button in the header,
///    left of the sandbox button.
/// 5. The chat: starter chips on an empty chat, the transcript after, the
///    composer pinned at the bottom.
///
/// The old "what's left" card is gone from here (its page stays, behind the
/// link). No forecast, no step count, no percent the app made up. Pull to
/// refresh reads Penn again (the student's own ask).
struct DegreeHubPage: View {
    @EnvironmentObject var state: AppState
    let open: (DegreeHubRoute) -> Void
    /// A full-schedule block's tap: opens that semester's page.
    let openTerm: (String) -> Void
    /// The pencil: the edit sheet for a term code.
    let openEdit: (String) -> Void
    let openAdvisorQuestions: () -> Void
    let openProposal: (UUID) -> Void
    /// The friends button's push, only drawn while `friendsAvailable`.
    let openFriends: () -> Void

    /// Opens on current sem each time the tab is opened (Olisa, 2026-12-11);
    /// plain state, not remembered.
    @State private var view: DegreeHubView = .currentSem
    /// The three views' blocks, built in `.task` and on change, never in `body`.
    @State private var board = DegreeTermBoard.empty
    /// The registration-season line (friends growth), worked out in `.task`
    /// from the one `took` call; never in `body`.
    @Environment(\.friendsUI) private var friendsUI
    @State private var regPrompt = FriendsRegistrationPrompt.State.hidden
    @State private var regTop: String?

    private struct RegInput: Hashable {
        let codes: [String]
        let available: Bool
        let active: Bool
    }

    var body: some View {
        DegreeConversationView(
            audits: state.degreeOwnAudits,
            openAdvisorQuestions: openAdvisorQuestions,
            openProposal: openProposal
        ) {
            VStack(alignment: .leading, spacing: 0) {
                header
                DegreeStatusLine()
                    .padding(.top, 2)
                SmoothSegmentPicker(selection: $view) { $0.label }
                    .padding(.top, 12)
                registrationPrompt
                selected
                    .padding(.top, 14)
                CourseReviewSignInLine(codes: { state.courseReviewCodesOnTheRoad() })
                editRow
                    .padding(.top, 2)
            }
        }
        .task { reloadBoard(); state.loadDegreeSandboxIfNeeded() }
        .task(id: RegInput(codes: board.next.rows.map(\.code), available: state.friendsAvailable,
                           active: state.friendsSetup.isActive)) {
            let loaded = await state.friendsRegistrationLoad(
                plannedCodes: board.next.rows.map(\.code), now: state.friendsRegistrationNow())
            regPrompt = loaded.state
            regTop = loaded.top
        }
        .onChange(of: state.degreePlan) { _, _ in reloadBoard() }
        .onChange(of: state.degree.history) { _, _ in reloadBoard() }
        .onChange(of: state.courseReviews) { _, _ in reloadBoard() }
        .onChange(of: state.degree.current?.fetchedAt) { _, _ in reloadBoard() }
        .refreshable { await state.refreshDegreeAudit(force: true, userInitiated: true) }
        .background(Color.smoothPaper.ignoresSafeArea())
    }

    /// The title and, top right, the Sandbox button: a 40pt squircle in a soft
    /// grape wash with an ink flask (a sandbox is where you try things), a dot
    /// when something is saved. Only this page drops the shape cluster; every
    /// other page keeps `SmoothFormHeader`.
    private var header: some View {
        HStack(spacing: 16) {
            Text(DegreeHubPage.title)
                .font(.lhfSerif(32))
                .foregroundStyle(Color.smoothInk)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            // "what's left" as an icon (2026-12-12, Olisa's declutter): the
            // same 40pt squircle family as the sandbox button, neutral fill.
            // Each sits in a 44pt tap frame, so 4pt between the frames keeps
            // the squircles 8pt apart.
            HStack(spacing: 4) {
                if state.friendsAvailable { friendsButton }
                Button { open(.whatsLeft) } label: {
                    Image(systemName: "checklist")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.smoothInk)
                        .frame(width: 40, height: 40)
                        .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color.smoothRule, lineWidth: 1) }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("what's left")
                sandboxButton
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 6)
    }

    /// Friends in each class and their settings (2026-12-19, Olisa: "a button
    /// for this in the top right of degree mode"): the same 40pt squircle, in
    /// a cobalt wash because friends are cobalt everywhere.
    private var friendsButton: some View {
        Button(action: openFriends) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .frame(width: 40, height: 40)
                .background(Color.smoothCobalt.opacity(0.30),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(FriendsCopy.title)
    }

    private var sandboxButton: some View {
        Group {
            Button { open(.sandbox) } label: {
                Image(systemName: "flask")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                    .frame(width: 40, height: 40)
                    .background(Color.smoothGrape.opacity(0.22),
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if !state.degreeSandboxPlans.isEmpty || !state.degree.whatIfs.isEmpty {
                            Circle().fill(Color.smoothGrapeInk).frame(width: 8, height: 8).offset(x: 2, y: -2)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("sandbox")
        }
    }

    /// One cobalt line above the term list while registration is near
    /// (friends growth): friends who took what the student is planning, or, with
    /// friends not set up, the way in. The x puts it away for this window only.
    @ViewBuilder
    private var registrationPrompt: some View {
        if let window = regPrompt.window {
            let text: String = {
                if case .friends(let count, _) = regPrompt { return FriendsCopy.registrationFriends(count) }
                return FriendsCopy.seeWhoTookYourClasses
            }()
            HStack(spacing: 8) {
                Button {
                    if case .friends = regPrompt, let regTop { friendsUI.openClass(regTop, .tookIt) } else { openFriends() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "person.2.fill").font(.system(size: 12, weight: .semibold))
                        Text(text).font(.lhfSans(13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    state.dismissFriendsRegistrationPrompt(window: window)
                    regPrompt = .hidden
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(FriendsCopy.dismiss)
            }
            .foregroundStyle(Color.smoothCobaltInk)
            .padding(.leading, 12)
            .padding(.trailing, 2)
            .background(Color.smoothCobalt.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.top, 12)
        }
    }

    /// The page title (Olisa, 2026-12-11: "instead of Fall 2026 just say Schedule").
    static let title = "Schedule"

    @ViewBuilder
    private var selected: some View {
        let shows = state.degreeShowsDifficulty
        switch view {
        case .currentSem:
            DegreeTermBlock(summary: board.current, showsDifficulty: shows, sharesSchedule: true)
        case .nextSem:
            DegreeTermBlock(summary: board.next, showsDifficulty: shows)
        case .fullSchedule:
            DegreeFullSchedule(summaries: board.all, showsDifficulty: shows, open: openTerm)
        }
    }

    /// The term the pencil edits: the one shown, and the current one on the
    /// full schedule. Empty until the board has loaded.
    private var editTermCode: String {
        switch view {
        case .nextSem: return board.next.termCode
        case .currentSem, .fullSchedule: return board.current.termCode
        }
    }

    /// The pencil, alone, right under the schedule.
    private var editRow: some View {
        HStack {
            Spacer(minLength: 8)
            DegreeEditButton { openEdit(editTermCode) }
                .disabled(editTermCode.isEmpty)
                .opacity(editTermCode.isEmpty ? 0.4 : 1)
        }
    }

    private func reloadBoard() {
        let fresh = state.degreeTermBoard()
        if fresh != board { board = fresh }
    }
}
