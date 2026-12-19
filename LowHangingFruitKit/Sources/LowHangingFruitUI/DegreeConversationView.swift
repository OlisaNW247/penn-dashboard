import SwiftUI
import LowHangingFruitKit

// The degree conversation: the lower part of the degree tab (`DegreeHubPage`; it
// was "Ask", a page of its own, until 2026-12-11). Marco,
// 2026-12-09: "pretty much the same as the AI page, but specific to your
// classes". So it is drawn as the wizard page draws its chat
// (`AssistantView`): the paper ground, the student's words in an ink bubble on
// the right, smooth's answers as plain text beside a grape spine, the white
// rounded composer with the mic and the star as the send button, and on an
// empty chat a centred greeting. The wizard's views are private to its file,
// so the look is reproduced here rather than shared.
//
// What it does is unchanged from the conversation page of 2026-11-28: `send`,
// `retry`, undo, the what-if round trip (`activeAudits`), the plan card, the
// advisor's questions, the email disclosure, the conversation kept on the phone
// for the term. Edits the model proposes still land at once, each as a card
// with "keep" and "undo" (the latest card only).
//
// Gone with the redesign: the stair header (the stairs are on "What's Left"),
// the briefing bubbles that restated the header, the five reply chips (the
// plan and the advisor's questions are buttons on "Plan Classes"), the two
// identical staircases of a what-if answer (now one line each), and the
// Penn Course Review workload sums on a change card. Nothing heavy is
// computed in a `body`.

// 2026-12-11 (Olisa, the degree tab): the conversation no longer has a page of
// its own. It is the lower part of the degree tab, under the schedule: one
// scroll view holds whatever the host puts above it (`header`), then the empty
// state or the transcript, and the composer is pinned at the bottom. Nothing
// about what is sent, applied or kept changed; a reply planned against a
// what-if now comes back as a proposal (`DegreeProposal`) and is not applied
// until "lock this in" on its own page.

/// The chat's words. Not in `DegreeHubRoute` or a page, since the chat has no
/// page of its own any more. 2026-12-12 (Olisa's declutter: "less cluttered and
/// a lot more minimalist"): the empty chat has no mark and no headline; what
/// the headline said is the composer's placeholder.
enum DegreeAsk {
    static let placeholder = "talk through your degree"
}

private let degreeAskBottomAnchor = "degree-ask-bottom"

struct DegreeConversationView<Header: View>: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The declared audits (never a stand-in): what the chat reasons about.
    let audits: [DegreeLabeledAudit]
    let openAdvisorQuestions: () -> Void
    /// A tap on a proposal card: the host pushes the page.
    let openProposal: (UUID) -> Void
    /// What sits above the chat in the same scroll view (the schedule).
    let header: Header

    init(audits: [DegreeLabeledAudit], openAdvisorQuestions: @escaping () -> Void,
         openProposal: @escaping (UUID) -> Void, @ViewBuilder header: () -> Header) {
        self.audits = audits
        self.openAdvisorQuestions = openAdvisorQuestions
        self.openProposal = openProposal
        self.header = header()
    }

    @State private var draft = ""
    @State private var waiting = false
    @State private var stage: String?
    @State private var activeAudits: [DegreeLabeledAudit]?
    @FocusState private var composerFocused: Bool
#if os(iOS)
    @StateObject private var dictation = VoiceDictationController()
#endif

    private var messages: [DegreeAdvisorMessage] { state.degreeAdvisorMessages }

    private var plannerStage: String? {
        if case .running(let stage) = state.degreePlannerRun { return stage }
        return nil
    }

    private var busy: Bool { waiting || state.degreePlannerIsRunning }

    private var canSend: Bool {
        !busy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var latestChangeID: UUID? {
        messages.last(where: { !$0.changes.isEmpty && !$0.kept })?.id
    }

    private var latestPlanMessageID: UUID? {
        messages.last(where: { $0.planLines != nil })?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    chat
                    Color.clear.frame(height: 1).id(degreeAskBottomAnchor)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
#if os(iOS)
            .scrollDismissesKeyboard(.interactively)
#endif
            .onChange(of: messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(degreeAskBottomAnchor, anchor: .bottom) }
            }
            .onChange(of: waiting) { _, isWaiting in
                if isWaiting {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(degreeAskBottomAnchor, anchor: .bottom) }
                }
            }
        }
        .background(Color.v2Bg.ignoresSafeArea())
        // Without a backend the conversation cannot answer: no composer.
        .safeAreaInset(edge: .bottom) {
            // Paper behind the composer (2026-12-11): the schedule and the
            // chat share one scroll view now, so without it the starter
            // chips and the transcript showed through under the field.
            if state.degreeAdvisorAvailable {
                // Nothing above the field (2026-12-12, Olisa: "remove the
                // text right above the AI chatbot ... and a bunch of
                // suggestions of what to say. I want to remove all of that").
                // What is sent, and when, is in docs/PRIVACY.md, which never
                // promised a line here: nothing is sent until a message is.
                VStack(spacing: 6) {
                    // The stairs rest on the field (2026-12-13, Olisa: "put
                    // the steps on top of the chat at the bottom of the
                    // page"), until the conversation or the keyboard needs
                    // the room. Part of the inset, so the page scrolls clear
                    // of them and no class is ever under a step.
                    if messages.isEmpty && !waiting && !composerFocused {
                        DegreeHubStairs()
                            .padding(.horizontal, 20)
                    }
                    composer
                }
                .background(Color.smoothPaper.ignoresSafeArea(edges: .bottom))
            }
        }
        .task {
            state.loadDegreeConversationIfEmpty()
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-LHFProposalDemo") {
                state.installDegreeProposalDemo()
            }
#endif
            consumePendingPrompt()
        }
        .onChange(of: state.degreeAdvisorPendingPrompt) { _, _ in consumePendingPrompt() }
        .onChange(of: state.degreeAdvisorMessages.count) { _, _ in state.saveDegreeConversation() }
        .onChange(of: waiting) { _, isWaiting in if !isWaiting { state.saveDegreeConversation() } }
        .onDisappear {
            state.saveDegreeConversation()
#if os(iOS)
            dictation.stop()
#endif
        }
    }

    /// The empty state, or the transcript with its quiet "new chat".
    @ViewBuilder
    private var chat: some View {
        if messages.isEmpty && !busy {
            emptyState
        } else {
            transcript
        }
    }

    // MARK: Empty

    /// The empty chat draws nothing: the composer's placeholder is the invitation.
    private var emptyState: some View {
        Color.clear.frame(height: 160)
    }

    // MARK: Transcript


    private var transcript: some View {
        LazyVStack(alignment: .leading, spacing: 22) {
            if !messages.isEmpty {
                HStack {
                    Spacer()
                    Button { newChat() } label: {
                        Text("new chat")
                            .font(.lhfSans(13, weight: .semibold))
                            .foregroundStyle(Color.smoothGrapeInk)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .accessibilityLabel("new chat")
                }
            }
            ForEach(messages) { message in
                row(message).id(message.id)
            }
            if busy {
                waitingRow
            } else {
                whatIfChips
            }
        }
        .padding(.top, 18)
    }

    @ViewBuilder
    private func row(_ message: DegreeAdvisorMessage) -> some View {
        if message.isUser {
            HStack {
                Spacer(minLength: 44)
                Text(message.text)
                    .font(.lhfSans(15))
                    .foregroundStyle(Color.v2ToggleActiveTx)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 19, style: .continuous).fill(Color.v2Ink))
            }
        } else {
            answer(message)
        }
    }

    /// An answer: the grape spine, the text, then whatever the answer carries.
    private func answer(_ message: DegreeAdvisorMessage) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Capsule()
                .fill(Color.v2SpinePurple)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 12) {
                if let notice = message.notice {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11))
                        Text(notice).font(.lhfSans(13))
                    }
                    .foregroundStyle(Color.v2DateText)
                }
                Text(message.text)
                    .font(.lhfSans(17, weight: .regular))
                    .foregroundStyle(message.failed ? Color.v2DateText : Color.v2Ink)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !message.friendNames.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(message.friendNames, id: \.self) { FriendsNameChip(text: $0) }
                        }
                    }
                }
                if message.canRetry, !busy, messages.last?.id == message.id {
                    textButton("try again") { retry() }
                }
                if !message.goalChips.isEmpty { goalChipsRow(message) }
                if let comparison = message.whatIf { whatIfCard(comparison) }
                if let lines = message.planLines {
                    planCard(lines)
                    if message.id == latestPlanMessageID, let notes = state.degreePlan.advisor,
                       !notes.questions.isEmpty {
                        textButton(DegreeAdvisorQuestionsSheet.entryText(notes)) { openAdvisorQuestions() }
                    }
                }
                if !message.changes.isEmpty { changesCard(message) }
                if let proposal = message.proposal { proposalCard(message, proposal) }
                if !message.restoredLines.isEmpty { restoredCard(message.restoredLines) }
                if let email = message.email { emailDisclosure(email) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The wizard's three pulsing dots, with what the wait is: a Duo push to
    /// approve, a sign-in to finish, or the planner's stage.
    private var waitingRow: some View {
        HStack(alignment: .top, spacing: 13) {
            Capsule()
                .fill(Color.v2SpinePurple)
                .frame(width: 3, height: 22)
            HStack(spacing: 7) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Color.v2SpinePurple)
                        .frame(width: 6, height: 6)
                        .modifier(DegreeAskPulse(delay: Double(index) * 0.18, still: reduceMotion))
                }
                Group {
                    if state.degreeInteractiveSignIn {
                        Text(DegreeStatus.finishSigningIn.line(now: Date()) ?? "")
                            .font(.lhfSans(13, weight: .semibold))
                            .foregroundStyle(Color.v2Ink)
                    } else if state.degreeStatus == .waitingForDuo {
                        // The status, not the stage closure, carries the Duo
                        // wait, so a push already waiting from a tap elsewhere
                        // shows here too.
                        Text(DegreeStatus.waitingForDuo.line(now: Date()) ?? "")
                            .font(.lhfSans(13, weight: .semibold))
                            .foregroundStyle(Color.v2Ink)
                    } else {
                        Text(stage ?? plannerStage ?? "planning…")
                            .font(.lhfSans(13))
                            .foregroundStyle(Color.v2CourseCode)
                    }
                }
                .padding(.leading, 3)
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Chips

    private func chip(_ text: String, filled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.lhfSans(13, weight: filled ? .semibold : .regular))
                .foregroundStyle(Color.v2Ink)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(Capsule().fill(filled ? Color.smoothGrape.opacity(0.32) : Color.v2Ink.opacity(0.05)))
        }
        .buttonStyle(.plain)
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lhfSans(14, weight: .semibold))
                .foregroundStyle(Color.smoothGrapeInk)
                .frame(minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// After a what-if answer, its three replies: what carries over, keep
    /// exploring, and back to the student's own degree (which drops the
    /// what-if the chat is reasoning about).
    @ViewBuilder
    private var whatIfChips: some View {
        if messages.last?.whatIf != nil, activeAudits != nil, state.degreeAdvisorAvailable {
            DegreeFlowLayout(spacing: 8) {
                ForEach(DegreeConversation.whatIfReplies()) { reply in
                    chip(reply.label) { tap(reply) }
                }
            }
            .padding(.leading, 16)
        }
    }

    private func tap(_ reply: DegreeConversation.Reply) {
        switch reply.kind {
        case .send:
            send(reply.message)
        case .prefill:
            draft = reply.message
            composerFocused = true
        case .advisorQuestions:
            openAdvisorQuestions()
        case .clearWhatIf:
            activeAudits = nil
            appendLocal("back to your degree.")
        }
    }

    /// Goal chips on a goal question kept from an earlier build of the chat
    /// (the goal is set on "What's Left" now).
    private func goalChipsRow(_ message: DegreeAdvisorMessage) -> some View {
        DegreeFlowLayout(spacing: 8) {
            ForEach(message.goalChips, id: \.self) { code in
                chip(DegreePlanMath.termLabel(code), filled: code == state.degreeGoalTerm) {
                    chooseGoal(code, on: message.id)
                }
            }
        }
    }

    /// The student's word, kept at once and answered locally: no network.
    private func chooseGoal(_ code: String, on id: UUID) {
        guard state.setDegreeGoalTerm(code) else { return }
        if let index = state.degreeAdvisorMessages.firstIndex(where: { $0.id == id }) {
            state.degreeAdvisorMessages[index].goalChips = []
        }
        appendLocal(DegreeConversation.goalSetLine(code))
    }

    private func appendLocal(_ text: String) {
        var line = DegreeAdvisorMessage(
            id: UUID(), isUser: false, text: text, changes: [], planBefore: nil, undone: false, failed: false)
        line.isLocal = true
        state.degreeAdvisorMessages.append(line)
    }

    // MARK: Cards

    private func cardBackground<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) { content() }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.v2Divider, lineWidth: 1)
            }
    }

    /// The declared degree beside the what-if: how many requirements Penn's
    /// audit still shows open for each. Two lines; until 2026-12-09 two
    /// staircases that were identical by construction stood over them.
    private func whatIfCard(_ comparison: DegreeConversation.WhatIfComparison) -> some View {
        cardBackground {
            comparisonLine("yours · \(comparison.yoursLabel)", open: comparison.yoursOpen)
            comparisonLine("what if · \(comparison.whatIfLabel)", open: comparison.whatIfOpen)
        }
    }

    private func comparisonLine(_ caption: String, open: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(caption)
                .font(.lhfSans(13))
                .foregroundStyle(Color.v2Ink)
                .lineLimit(2)
            Spacer(minLength: 8)
            Text(open == 1 ? "1 open" : "\(open) open")
                .font(.lhfMono(12))
                .foregroundStyle(Color.v2DateText)
        }
    }

    private func planCard(_ lines: DegreeAdvisorPlanLines) -> some View {
        cardBackground {
            ForEach(Array(lines.scenarios.enumerated()), id: \.offset) { _, scenario in
                HStack(spacing: 6) {
                    if scenario.meetsTarget {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.smoothTealInk)
                            .accessibilityLabel("meets your target")
                    }
                    Text(scenario.text)
                        .font(.lhfSans(13, weight: scenario.isChosen ? .bold : .regular))
                        .foregroundStyle(Color.smoothInk)
                }
            }
            Text(lines.totals)
                .font(.lhfSans(13))
                .foregroundStyle(Color.smoothInk)
            ForEach(Array(lines.unfilled.enumerated()), id: \.offset) { _, line in
                Text(line).font(.lhfSans(12)).foregroundStyle(Color.smoothMuted)
            }
            ForEach(Array(lines.petitions.enumerated()), id: \.offset) { _, line in
                Text(line).font(.lhfSans(12)).foregroundStyle(Color.smoothMuted)
            }
        }
    }

    /// A plan made for a program the student has not declared, drawn as the
    /// Sandbox's own card (2026-12-12, Olisa: "an identical card as well in
    /// the chat that you click on"). Nothing is written to their plan: a tap
    /// opens the proposal's page, where "lock this in" is the only thing that
    /// commits it. A stale or undone proposal is the same card, faded, and
    /// does not open.
    @ViewBuilder
    private func proposalCard(_ message: DegreeAdvisorMessage, _ proposal: DegreeProposal) -> some View {
        switch message.proposalStatus {
        case .open:
            Button { openProposal(message.id) } label: {
                DegreeSandboxCard(name: proposal.program, trailing: proposal.finishText ?? "")
            }
            .buttonStyle(DegreePressStyle())
            .accessibilityHint("opens the proposed schedule")
        case .lockedIn:
            VStack(alignment: .leading, spacing: 2) {
                Button { openProposal(message.id) } label: {
                    DegreeSandboxCard(name: proposal.program, trailing: "locked in")
                }
                .buttonStyle(DegreePressStyle())
                textButton("undo") { state.undoDegreeProposal(messageID: message.id) }
            }
        case .stale:
            DegreeSandboxCard(name: proposal.program, trailing: "out of date").opacity(0.5)
        case .undone:
            DegreeSandboxCard(name: proposal.program, trailing: "undone").opacity(0.5)
        }
    }

    private func restoredCard(_ lines: [String]) -> some View {
        cardBackground {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.lhfSans(12)).foregroundStyle(Color.smoothMuted)
            }
        }
    }

    /// The edits that landed. "keep" folds the card to one line; "undo" (the
    /// latest card only, never once kept) puts the earlier plan back.
    @ViewBuilder
    private func changesCard(_ message: DegreeAdvisorMessage) -> some View {
        let summary = DegreeAdvisor.summary(message.changes)
        if message.undone {
            cardBackground {
                Text("undone").font(.lhfSans(13)).foregroundStyle(Color.v2DateText)
            }
        } else if message.kept {
            cardBackground {
                Text("kept · " + (summary.first ?? "plan updated"))
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.v2DateText)
                    .lineLimit(1)
            }
        } else {
            cardBackground {
                ForEach(Array(summary.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.lhfSans(13)).foregroundStyle(Color.v2Ink)
                }
                HStack(spacing: 16) {
                    textButton("keep") { keep(message) }
                    if message.id == latestChangeID, let before = message.planBefore {
                        textButton("undo") { undo(message, to: before) }
                    }
                }
            }
        }
    }

    private func emailDisclosure(_ email: String) -> some View {
        DisclosureGroup("advisor email") {
            VStack(alignment: .leading, spacing: 8) {
                Text(email)
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothInk)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { DegreeAdvisorView.copyToPasteboard(email) } label: {
                    Text("copy")
                        .font(.lhfSans(13, weight: .semibold))
                        .foregroundStyle(Color.smoothGrapeInk)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
        .font(.lhfSans(13))
        .foregroundStyle(Color.smoothInk)
    }

    // MARK: Composer

    /// The field, mic and send arrow are `DegreeComposerBar`, shared with the
    /// proposal page's "change this plan" (2026-12-12). A degree answer cannot
    /// be stopped half-way, so while one is coming the mic greys out.
    private var composer: some View {
#if os(iOS)
        DegreeComposerBar(placeholder: DegreeAsk.placeholder, draft: $draft, canSend: canSend, busy: busy,
                          focused: $composerFocused, dictation: dictation, onSend: { send(draft) })
#else
        DegreeComposerBar(placeholder: DegreeAsk.placeholder, draft: $draft, canSend: canSend, busy: busy,
                          focused: $composerFocused, onSend: { send(draft) })
#endif
    }

    /// A fresh chat: the kept conversation for the term is emptied, the plan
    /// is not touched, and a what-if the chat was reasoning about is dropped.
    private func newChat() {
        guard !busy else { return }
        activeAudits = nil
        draft = ""
        state.degreeAdvisorMessages = []
        state.saveDegreeConversation()
    }

    // MARK: Actions

    /// Takes a pending "update plan" prompt exactly once: cleared before it is sent.
    private func consumePendingPrompt() {
        guard let prompt = state.degreeAdvisorPendingPrompt else { return }
        state.degreeAdvisorPendingPrompt = nil
        send(prompt)
    }

    /// "try again" re-sends the question of the failed exchange: the failed
    /// reply goes, the student's own message stays and is not repeated.
    private func retry() {
        guard !busy, let last = messages.last, !last.isUser, last.canRetry,
              let asked = messages.last(where: { $0.isUser }) else { return }
        send(asked.text, retrying: true)
    }

    private func send(_ raw: String, retrying: Bool = false) {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !question.isEmpty else { return }
#if os(iOS)
        if dictation.isListening { dictation.stop() }
#endif
        if retrying, let last = messages.last, !last.isUser, last.failed {
            state.degreeAdvisorMessages.removeLast()
        }
        let earlier = retrying ? Array(messages.dropLast()) : messages
        let turns = AppState.degreeAdvisorTurns(from: earlier)
        if !retrying {
            state.degreeAdvisorMessages.append(DegreeAdvisorMessage(
                id: UUID(), isUser: true, text: question, changes: [], planBefore: nil,
                undone: false, failed: false))
        }
        draft = ""
        composerFocused = false
        waiting = true
        let sent = activeAudits ?? audits
        stage = "planning…"
        Task {
            // "who took cis 2400?" is answered here, from the friends snapshot,
            // with no model: no request is made to `degree-advisor`, and the
            // names are never in the document it is sent.
            if let friendsAnswer = await state.friendsAnswer(to: question) {
                var line = DegreeAdvisorMessage(
                    id: UUID(), isUser: false, text: friendsAnswer.text, changes: [], planBefore: nil,
                    undone: false, failed: false)
                line.isLocal = true
                line.friendNames = friendsAnswer.names
                state.degreeAdvisorMessages.append(line)
                stage = nil
                waiting = false
                return
            }
            // The model can only ask for a what-if audit from the list of
            // programs the phone holds. It used to load when the chat's page
            // opened; the chat is the degree tab now, so it loads when the
            // student asks, and returns at once when cached.
            if state.degree.programs.isEmpty, !state.isUsingFixtureData {
                _ = await state.loadDegreePrograms()
            }
            let reply = await state.askDegreeAdvisor(question: question, turns: turns, audits: sent,
                                                     onStage: { stage = $0 })
            if let used = reply.audits { activeAudits = used }
            stage = nil
            var message = DegreeAdvisorMessage(
                id: UUID(), isUser: false, text: reply.answer, changes: reply.changes,
                planBefore: reply.planBefore, undone: false, failed: reply.failed, notice: reply.notice,
                planLines: reply.plan.map { DegreeAdvisorView.planLines($0) }, email: reply.email,
                canRetry: reply.canRetry)
            message.proposal = reply.proposal
            if let used = reply.audits, !reply.failed {
                message.whatIf = DegreeConversation.comparison(declared: audits, used: used)
            }
            state.degreeAdvisorMessages.append(message)
            waiting = false
        }
    }

    private func keep(_ message: DegreeAdvisorMessage) {
        if let index = state.degreeAdvisorMessages.firstIndex(where: { $0.id == message.id }) {
            state.degreeAdvisorMessages[index].kept = true
        }
    }

    private func undo(_ message: DegreeAdvisorMessage, to plan: DegreePlan) {
        state.undoDegreeAdvisor(to: plan)
        if let index = state.degreeAdvisorMessages.firstIndex(where: { $0.id == message.id }) {
            state.degreeAdvisorMessages[index].undone = true
        }
    }
}

/// A dot that fades up and back on a loop, offset by `delay`, so a row of them
/// reads as a wave: the wizard's "Thinking…" dots. Still under Reduce Motion.
struct DegreeAskPulse: ViewModifier {
    var delay: Double
    var still: Bool
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .opacity(still ? 0.7 : (on ? 1 : 0.28))
            .animation(
                still ? nil : .easeInOut(duration: 0.55).repeatForever(autoreverses: true).delay(delay),
                value: on
            )
            .onAppear { on = true }
    }
}
