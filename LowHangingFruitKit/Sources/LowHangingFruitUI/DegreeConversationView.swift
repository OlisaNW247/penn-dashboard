import SwiftUI
import LowHangingFruitKit

// The degree page as a conversation (`docs/selaron-entry/CONVERSATION_PAGE_SPEC.md`).
// The stair header on top, the conversation under it (smooth speaks first,
// from the phone: the briefing is written locally and costs no request), the
// chips for what to say next, and the composer docked at the bottom.
//
// The machinery of the old "plan with ai" sheet moved here: `send`, `retry`,
// undo, the what-if round trip (`activeAudits`), the plan card, the email
// disclosure. Its one design rule survives and is the spec's one deliberate
// exception to "plans as cards you accept": edits the model proposes still land
// at once, because a confirmation on every edit undoes the ask that it add
// courses for you. Each edit lands as a card with "keep" (folds it) and
// "undo" (the sheet's undo, latest card only).
//
// Nothing here computes anything heavy in a `body`: the position, the road,
// the briefing and the chips are made in `.task(id:)` and stored.

// MARK: Stair header

/// The stairs with the ball, the goal, and the degree's name. Every part is a
/// button with an answer: a step asks about that semester, the goal opens the
/// "when do you want to finish?" chips, the name opens what's left. Nothing
/// animates (Reduce Motion or not): the moment is the dashboard's entry, and
/// this is the page the student lives on.
struct DegreeStairHeader: View {
    let position: StairPosition?
    let degreeName: String
    let onStep: (Int) -> Void
    let onGoal: () -> Void
    let onDegree: () -> Void

    static let stairSize = CGSize(width: 120, height: 48)

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            StairTilesView(layout: .progress(position, ballDiameter: 11))
                .frame(width: Self.stairSize.width, height: Self.stairSize.height)
                .overlay { stepTargets }
            VStack(alignment: .leading, spacing: 3) {
                if let position {
                    Button(action: onGoal) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("step \(position.current) of \(position.total) · goal")
                                .font(.lhfMono(10.5))
                                .foregroundStyle(Color.smoothMuted)
                            Text(DegreePlanMath.termLabel(position.goalTermCode))
                                .font(.lhfSerif(30))
                                .foregroundStyle(Color.smoothInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        "goal, \(DegreePlanMath.termLabel(position.goalTermCode)). change it")
                    nameButton
                } else {
                    nameButton
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var nameButton: some View {
        Button(action: onDegree) {
            Text(degreeName)
                .font(.lhfSans(13))
                .foregroundStyle(Color.smoothMuted)
                .lineLimit(1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(degreeName). what's left")
    }

    /// One invisible button per step, as wide as the step is drawn.
    @ViewBuilder
    private var stepTargets: some View {
        if let position {
            HStack(spacing: 0) {
                ForEach(1...max(1, position.total), id: \.self) { step in
                    Button { onStep(step) } label: {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label(forStep: step, in: position))
                }
            }
        }
    }

    private func label(forStep step: Int, in position: StairPosition) -> String {
        let term = DegreeConversation.termCode(ofStep: step, in: position)
            .map { DegreePlanMath.termLabel($0) } ?? "step \(step)"
        return step == position.current ? "\(term), you are here" : term
    }
}

// MARK: The conversation

/// What the conversation page shows besides the messages, computed once per
/// change of its inputs and kept.
struct DegreeConversationKey: Equatable {
    let plan: DegreePlan
    let history: [String: [String]]
    let goal: String?
    let auditCount: Int
    let lastQuestion: String?
}

struct DegreeConversationView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.scenePhase) private var scenePhase

    /// The declared audits (never a stand-in): what the chat reasons about.
    let audits: [DegreeLabeledAudit]
    let degreeName: String
    let openWhatsLeft: () -> Void
    let openAdvisorQuestions: () -> Void

    @State private var draft = ""
    @State private var waiting = false
    @State private var stage: String?
    @State private var activeAudits: [DegreeLabeledAudit]?
    @State private var lastQuestion: String?
    @State private var position: StairPosition?
    @State private var briefing: DegreeConversation.Briefing?
    @State private var replies: [DegreeConversation.Reply] = []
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

    private var key: DegreeConversationKey {
        DegreeConversationKey(
            plan: state.degreePlan, history: state.degree.history, goal: state.degreeGoalTerm,
            auditCount: state.degreeAudits.count, lastQuestion: lastQuestion)
    }

    var body: some View {
        VStack(spacing: 0) {
            DegreeStairHeader(
                position: position, degreeName: degreeName,
                onStep: { step in
                    if let position, let question = DegreeConversation.stepQuestion(step: step, position: position) {
                        send(question)
                    }
                },
                onGoal: askGoal, onDegree: openWhatsLeft)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
            conversation
            // Without a backend the conversation cannot answer: no composer and
            // no chips that would send, as the old sparkle button was not drawn.
            if state.degreeAdvisorAvailable { composer }
        }
        .task(id: key) { rebuild() }
        .task {
            lastQuestion = state.loadDegreeConversationIfEmpty()
            consumePendingPrompt()
            // The model can only ask for a what-if audit from the list of
            // programs the phone holds, which is otherwise loaded only by the
            // what-if sheet; it returns at once when cached.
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

    // MARK: Built once per change

    /// The position, the briefing and the chips, from what the screen already
    /// knows; no request, no ledger read in a `body`.
    private func rebuild() {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let now = Date()
        let road = state.degreeRoad
        let stairs = state.degreeStairPosition(now: now, calendar: calendar)
        let registration = DegreeConversation.registrationTerm(now: now, calendar: calendar)
        let open = state.degreePlan.advisor.map { notes in
            notes.questions.filter { notes.answers[$0.id] == nil }.count
        } ?? 0
        position = stairs
        briefing = DegreeConversation.briefing(
            position: stairs, road: road, openAdvisorQuestions: open,
            lastQuestion: lastQuestion, registrationTerm: registration)
        replies = DegreeConversation.replies(
            position: stairs, road: road, openAdvisorQuestions: open,
            registrationTerm: registration, planTheRestPrompt: AppState.degreePlanTheRestPrompt)
    }

    // MARK: Messages

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let briefing { briefingView(briefing) }
                    ForEach(messages) { message in
                        row(message).id(message.id)
                    }
                    if busy {
                        waitingRow.id("waiting")
                    } else {
                        chipsRow.id("chips")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await state.refreshDegreeAudit(force: true, userInitiated: true) }
            .onChange(of: messages.count) { _, _ in
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: last.isUser ? .bottom : .top) }
                }
            }
            .onChange(of: waiting) { _, isWaiting in
                if isWaiting { withAnimation { proxy.scrollTo("waiting", anchor: .bottom) } }
            }
        }
    }

    private func smoothBubble<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.smoothGrape.opacity(0.16),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func briefingView(_ briefing: DegreeConversation.Briefing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let last = briefing.lastTime {
                smoothBubble {
                    Text(last.line)
                        .font(.lhfSans(14))
                        .lineSpacing(3)
                        .foregroundStyle(Color.smoothInk)
                    chip(DegreeConversation.Briefing.pickItUp, filled: true) { send(last.question) }
                }
            }
            smoothBubble {
                Text(([briefing.lead] + briefing.extras).joined(separator: " "))
                    .font(.lhfSans(14))
                    .lineSpacing(3)
                    .foregroundStyle(Color.smoothInk)
            }
            // Said before the first question, as the sheet's empty state did:
            // what a question carries, and that nothing is stored.
            if !messages.contains(where: { $0.isUser }) {
                Text("sends your audit and plan to smooth's server to answer. nothing is stored.")
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
    }

    @ViewBuilder
    private func row(_ message: DegreeAdvisorMessage) -> some View {
        if message.isUser {
            HStack {
                Spacer(minLength: 40)
                Text(message.text)
                    .font(.lhfSans(14))
                    .foregroundStyle(Color.smoothPaper)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.smoothInk, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        } else {
            smoothBubble {
                if let notice = message.notice {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11))
                        Text(notice).font(.lhfSans(12))
                    }
                    .foregroundStyle(Color.smoothMuted)
                }
                Text(message.text)
                    .font(.lhfSans(14))
                    .lineSpacing(3)
                    .foregroundStyle(message.failed ? Color.smoothMuted : Color.smoothInk)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if message.canRetry, !busy, messages.last?.id == message.id {
                    Button { retry() } label: {
                        Text("try again")
                            .font(.lhfSans(13, weight: .semibold))
                            .foregroundStyle(Color.smoothGrapeInk)
                    }
                    .buttonStyle(.plain)
                }
                if !message.goalChips.isEmpty { goalChipsRow(message) }
                if let comparison = message.whatIf { whatIfCard(comparison) }
                if let lines = message.planLines {
                    planCard(lines)
                    if message.id == latestPlanMessageID, let notes = state.degreePlan.advisor,
                       !notes.questions.isEmpty {
                        Button { openAdvisorQuestions() } label: {
                            Text(DegreeAdvisorQuestionsSheet.entryText(notes))
                                .font(.lhfSans(13, weight: .semibold))
                                .foregroundStyle(Color.smoothGrapeInk)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if !message.changes.isEmpty { changesCard(message) }
                if !message.restoredLines.isEmpty { restoredCard(message.restoredLines) }
                if let email = message.email { emailDisclosure(email) }
            }
        }
    }

    private var waitingRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            // The status, not the stage closure, carries the Duo wait, so a push
            // already waiting from a tap elsewhere shows here too.
            if state.degreeInteractiveSignIn {
                Text(DegreeStatus.finishSigningIn.line(now: Date()) ?? "")
                    .font(.lhfSans(12, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
            } else if state.degreeStatus == .waitingForDuo {
                Text(DegreeStatus.waitingForDuo.line(now: Date()) ?? "")
                    .font(.lhfSans(12, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
            } else if let stage = stage ?? plannerStage {
                Text(stage)
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
    }

    // MARK: Chips

    private func chip(_ text: String, filled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.lhfSans(13, weight: filled ? .semibold : .regular))
                .foregroundStyle(Color.smoothInk)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(filled ? Color.smoothGrape : Color.smoothSurface.opacity(0.58), in: Capsule())
                .overlay { Capsule().stroke(Color.smoothRule.opacity(0.72), lineWidth: filled ? 0 : 1.25) }
        }
        .buttonStyle(.plain)
    }

    /// The chips under the latest smooth message. While the goal question is
    /// open its own chips are the only thing to answer; after a what-if the
    /// card's three take the place of the general ones.
    @ViewBuilder
    private var chipsRow: some View {
        let goalOpen = messages.last.map { !$0.goalChips.isEmpty } ?? false
        if !goalOpen, state.degreeAdvisorAvailable {
            let showing = (messages.last?.whatIf != nil && activeAudits != nil)
                ? DegreeConversation.whatIfReplies() : replies
            DegreeFlowLayout(spacing: 8) {
                ForEach(showing) { reply in
                    chip(reply.label) { tap(reply) }
                }
            }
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

    // MARK: The goal

    private func askGoal() {
        guard let position, !busy else { return }
        if let last = messages.last, !last.goalChips.isEmpty { return }
        var line = DegreeAdvisorMessage(
            id: UUID(), isUser: false, text: DegreeConversation.goalQuestion, changes: [],
            planBefore: nil, undone: false, failed: false)
        line.isLocal = true
        line.goalChips = DegreeConversation.goalChips(goalTermCode: position.goalTermCode)
        state.degreeAdvisorMessages.append(line)
    }

    private func goalChipsRow(_ message: DegreeAdvisorMessage) -> some View {
        DegreeFlowLayout(spacing: 8) {
            ForEach(message.goalChips, id: \.self) { code in
                chip(DegreePlanMath.termLabel(code), filled: code == position?.goalTermCode) {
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
            .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.smoothRule.opacity(0.72), lineWidth: 1)
            }
    }

    /// Two staircases, the declared degree beside the what-if, under the same
    /// goal; under each, how many requirements Penn's audit still shows open.
    private func whatIfCard(_ comparison: DegreeConversation.WhatIfComparison) -> some View {
        HStack(alignment: .top, spacing: 10) {
            whatIfSide(caption: "yours · \(comparison.yoursLabel)", open: comparison.yoursOpen)
            whatIfSide(caption: "what if · \(comparison.whatIfLabel)", open: comparison.whatIfOpen)
        }
    }

    private func whatIfSide(caption: String, open: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption)
                .font(.lhfMono(10, weight: .semibold))
                .foregroundStyle(Color.smoothMuted)
                .lineLimit(2)
            StairTilesView(layout: .progress(position, ballDiameter: 6))
                .frame(height: 34)
            Text(open == 1 ? "1 requirement open" : "\(open) requirements open")
                .font(.lhfSans(12))
                .foregroundStyle(Color.smoothInk)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.smoothRule.opacity(0.72), lineWidth: 1)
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
                Text("undone").font(.lhfSans(13)).foregroundStyle(Color.smoothMuted)
            }
        } else if message.kept {
            cardBackground {
                Text("kept · " + (summary.first ?? "plan updated"))
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
                    .lineLimit(1)
            }
        } else {
            cardBackground {
                ForEach(Array(summary.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.lhfSans(13)).foregroundStyle(Color.smoothInk)
                }
                // Penn Course Review's work, added up for each semester this
                // edit touched: the same "≈ work N" line the whole plan's road
                // shows, so the student sees what the change weighs before
                // keeping it. Muted and never a verdict; absent when no rating
                // is known.
                ForEach(Self.workLines(for: message.changes, byTerm: state.courseReviewWorkLinesByTerm),
                        id: \.self) { line in
                    Text(line).font(.lhfMono(11)).foregroundStyle(Color.smoothMuted)
                }
                HStack(spacing: 16) {
                    Button { keep(message) } label: {
                        Text("keep")
                            .font(.lhfSans(13, weight: .semibold))
                            .foregroundStyle(Color.smoothGrapeInk)
                    }
                    .buttonStyle(.plain)
                    if message.id == latestChangeID, let before = message.planBefore {
                        Button { undo(message, to: before) } label: {
                            Text("undo")
                                .font(.lhfSans(13, weight: .semibold))
                                .foregroundStyle(Color.smoothGrapeInk)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// "fall 2027 · ≈ work 12.4" for each semester the changes land in, in the
    /// order they first appear. A change names its term by label, the work
    /// lines are keyed by term code, so the code is found by its label. Pure.
    nonisolated static func workLines(for changes: [DegreeAdvisorChange], byTerm: [String: String]) -> [String] {
        guard !byTerm.isEmpty else { return [] }
        var codeByLabel: [String: String] = [:]
        for code in byTerm.keys { codeByLabel[DegreePlanMath.termLabel(code)] = code }
        var seen = Set<String>()
        var lines: [String] = []
        for change in changes {
            let label = change.toTermLabel ?? change.termLabel
            guard seen.insert(label).inserted, let code = codeByLabel[label], let work = byTerm[code] else { continue }
            lines.append("\(label) · \(work)")
        }
        return lines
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

    /// Docked over the bottom safe area. Dictation is the ask screen's: words
    /// stream into the field and nothing sends by itself; with no on-device
    /// recognition the mic is not drawn at all.
    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .center, spacing: 0) {
                TextField("ask about your degree…", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.lhfSans(14))
                    .textFieldStyle(.plain)
                    .focused($composerFocused)
                    .submitLabel(.send)
                    .onSubmit { send(draft) }
                    .padding(.vertical, 10)
#if os(iOS)
                    .textInputAutocapitalization(.never)
#endif
#if os(iOS)
                micButton
#endif
            }
            .padding(.leading, 14)
#if os(iOS)
            .padding(.trailing, dictation.availability == .hidden ? 14 : 4)
#else
            .padding(.trailing, 14)
#endif
            .background(Color.smoothSurface.opacity(0.58),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.smoothRule.opacity(0.72), lineWidth: 1.25)
            }
#if os(iOS)
            .onChange(of: dictation.transcript) { _, text in
                draft = VoiceDictationRules.merged(draft: draftBeforeListening, transcript: text)
            }
            .onChange(of: dictation.isListening) { _, on in if on { draftBeforeListening = draft } }
            .onChange(of: composerFocused) { _, focused in if focused && dictation.isListening { dictation.stop() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { dictation.stop() } }
#endif
            Button { send(draft) } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                    .frame(width: 40, height: 40)
                    .background(canSend ? Color.smoothGrape : Color.smoothSurface, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityLabel("send")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(Color.smoothPaper.ignoresSafeArea(edges: .bottom))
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
                    .foregroundStyle(dictation.isListening ? Color.smoothTomato : Color.smoothMuted)
                    .symbolEffect(.variableColor.iterative, isActive: dictation.isListening)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityLabel(dictation.isListening ? "stop listening" : "dictate")
        }
    }
#endif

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
