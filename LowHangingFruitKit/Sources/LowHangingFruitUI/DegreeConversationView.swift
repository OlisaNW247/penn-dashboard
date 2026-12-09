import SwiftUI
import LowHangingFruitKit

// The degree conversation: "Ask" on the degree hub (`DegreeAskPage`). Marco,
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

struct DegreeConversationView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The declared audits (never a stand-in): what the chat reasons about.
    let audits: [DegreeLabeledAudit]
    let openAdvisorQuestions: () -> Void

    @State private var draft = ""
    @State private var waiting = false
    @State private var stage: String?
    @State private var activeAudits: [DegreeLabeledAudit]?
    @FocusState private var composerFocused: Bool
#if os(iOS)
    @StateObject private var dictation = VoiceDictationController()
    @State private var draftBeforeListening = ""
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
        ZStack {
            Color.v2Bg.ignoresSafeArea()
            if messages.isEmpty && !busy {
                emptyState
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { composerFocused = false }
            } else {
                transcript
            }
        }
        // Without a backend the conversation cannot answer: no composer.
        .safeAreaInset(edge: .bottom) {
            if state.degreeAdvisorAvailable { composer }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !messages.isEmpty {
                    Button { newChat() } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.v2Ink)
                    }
                    .disabled(busy)
                    .accessibilityLabel("new chat")
                }
            }
        }
        .task {
            state.loadDegreeConversationIfEmpty()
            consumePendingPrompt()
            // The model can only ask for a what-if audit from the list of
            // programs the phone holds, which is otherwise loaded only by "Try
            // Another Major"; it returns at once when cached.
            if state.degree.programs.isEmpty {
                _ = await state.loadDegreePrograms()
            }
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

    // MARK: Empty

    /// The wizard's empty chat: a greeting in the middle. The line under it is
    /// the one the privacy policy promises the chat says before anything is
    /// sent (`docs/PRIVACY.md` → Degree progress → Plan with AI).
    private var emptyState: some View {
        VStack(spacing: 14) {
            Text(DegreeAskPage.greeting)
                .font(.lhfSans(32, weight: .regular))
                .foregroundStyle(Color.v2Ink)
                .multilineTextAlignment(.center)
            Text("sends your audit and plan to smooth's server to answer. nothing is stored.")
                .font(.lhfSans(13))
                .foregroundStyle(Color.v2DateText)
                .multilineTextAlignment(.center)
        }
        .padding(.bottom, 24)
    }

    // MARK: Transcript

    private static let bottomAnchor = "degree-ask-bottom"

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(messages) { message in
                        row(message).id(message.id)
                    }
                    if busy {
                        waitingRow
                    } else {
                        whatIfChips
                    }
                    Color.clear.frame(height: 1).id(Self.bottomAnchor)
                }
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
#if os(iOS)
            .scrollDismissesKeyboard(.interactively)
#endif
            .onAppear { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom) }
            .onChange(of: messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom) }
            }
            .onChange(of: waiting) { _, isWaiting in
                if isWaiting {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom) }
                }
            }
        }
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

    /// The wizard's composer: a white rounded field with the mic inside it and
    /// the star beside it as the send button, over a soft fade. Dictation is
    /// the wizard's: words stream into the field and nothing sends by itself;
    /// with no on-device recognition the mic is not drawn at all. A degree
    /// answer cannot be stopped half-way, so while one is coming the star
    /// greys out instead of turning into a stop button.
    private var composer: some View {
        HStack(spacing: 11) {
            HStack(spacing: 8) {
                TextField(DegreeAskPage.placeholder, text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.lhfSans(16, weight: .regular))
                    .foregroundStyle(Color.v2Ink)
                    .lineLimit(1...4)
                    .focused($composerFocused)
                    .submitLabel(.send)
                    .onSubmit { send(draft) }
                    .padding(.vertical, 12)
#if os(iOS)
                micButton
#endif
            }
            .padding(.leading, 17)
            .padding(.trailing, composerTrailingInset)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.v2Card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.v2Divider, lineWidth: 1)
                    )
            )
#if os(iOS)
            .onChange(of: dictation.transcript) { _, text in
                draft = VoiceDictationRules.merged(draft: draftBeforeListening, transcript: text)
            }
            .onChange(of: dictation.isListening) { _, on in if on { draftBeforeListening = draft } }
            .onChange(of: composerFocused) { _, focused in if focused && dictation.isListening { dictation.stop() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { dictation.stop() } }
#endif
            Button { send(draft) } label: {
                SmoothStarMark(size: 46)
                    .grayscale(canSend ? 0 : 0.35)
                    .opacity(canSend ? 1 : 0.72)
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("send")
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(
            LinearGradient(
                colors: [Color.v2Bg.opacity(0), Color.v2Bg.opacity(0.92), Color.v2Bg],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    private var composerTrailingInset: CGFloat {
#if os(iOS)
        return dictation.availability == .hidden ? 17 : 6
#else
        return 17
#endif
    }

#if os(iOS)
    @ViewBuilder
    private var micButton: some View {
        if dictation.availability != .hidden {
            Button {
                if !dictation.isListening { composerFocused = false }
                dictation.toggle()
            } label: {
                Image(systemName: dictation.isListening ? "waveform" : "mic")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(dictation.isListening ? Color.smoothTomato : Color.v2DateText)
                    .symbolEffect(.variableColor.iterative, isActive: dictation.isListening)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityLabel(dictation.isListening ? "stop listening" : "dictate")
        }
    }
#endif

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
            let reply = await state.askDegreeAdvisor(question: question, turns: turns, audits: sent,
                                                     onStage: { stage = $0 })
            if let used = reply.audits { activeAudits = used }
            stage = nil
            var message = DegreeAdvisorMessage(
                id: UUID(), isUser: false, text: reply.answer, changes: reply.changes,
                planBefore: reply.planBefore, undone: false, failed: reply.failed, notice: reply.notice,
                planLines: reply.plan.map { DegreeAdvisorView.planLines($0) }, email: reply.email,
                canRetry: reply.canRetry)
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
