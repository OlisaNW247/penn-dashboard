import SwiftUI
import LowHangingFruitKit

/// The screen for a plan the chat proposed against a program the student has
/// not declared (2026-12-11, Olisa: "when it proposes a new major to you, [a]
/// nice way ... to look at the new full schedule in a new screen ... 'Lock this
/// in,' or something if that's what you want to end up doing").
///
/// The full schedule is the hub's own grid, fed the proposed plan; a term opens
/// its classes the same flat way, with a quiet dot on the ones the student's
/// plan does not have. Nothing here writes to the plan until "lock this in",
/// which `AppState.lockInDegreeProposal` refuses when the plan changed since
/// the proposal. It does not declare a major at Penn, and the page says so.
/// The proposal is held on the chat message, in memory, so the page reads it
/// by message id; a new chat or a relaunch takes it away.
struct DegreeProposalPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    /// Where the proposal lives: a chat message (in memory) or a Sandbox entry
    /// (2026-12-12, Olisa's "Sandbox": a saved plan opens this same page, with
    /// "delete" added and "save to sandbox" turned into "saved").
    enum Source: Hashable {
        case message(UUID)
        case saved(UUID)
    }

    let source: Source

    /// The Sandbox entry a chat proposal became when the student first edited
    /// it (2026-12-12): from then on the page reads and edits that entry.
    @State private var savedOverride: UUID?

    init(messageID: UUID) { source = .message(messageID) }
    init(savedID: UUID) { source = .saved(savedID) }

    /// `source`, or the saved entry a message's proposal turned into on its
    /// first edit.
    private var effectiveSource: Source {
        if case .message = source, let savedOverride { return .saved(savedOverride) }
        return source
    }

    private var sourceID: UUID {
        switch effectiveSource {
        case .message(let id), .saved(let id): return id
        }
    }

    private var isSaved: Bool { if case .saved = effectiveSource { return true } else { return false } }

    /// The proposal and its status, read from wherever it lives. A saved
    /// plan's status follows the live plan (out of date shows as stale).
    private var held: (proposal: DegreeProposal, status: DegreeProposalStatus)? {
        switch effectiveSource {
        case .message(let id): return state.degreeProposal(forMessage: id)
        case .saved(let id):
            guard let entry = state.degreeSandboxPlan(id: id) else { return nil }
            return (entry.proposal, entry.pageStatus(current: state.degreePlan))
        }
    }

    @State private var confirmDelete = false
    @State private var saveLine: String?
    /// "saved 3 days ago" for a saved plan, built in `rebuild`, never in `body`.
    @State private var savedCaption: String?

    /// Built in `.task`, never in `body`.
    @State private var summaries: [DegreeTermSummary] = []
    @State private var openedTerm: DegreeTermRoute?
    /// The editing sheet's term (2026-12-12). Set only through `beginEdit`,
    /// which has already put the proposal in the Sandbox.
    @State private var editRoute: DegreeTermRoute?

    // The page's own chat (this visit only, never `degreeAdvisorMessages`).
    @State private var lines: [DegreeProposalChatLine] = []
    @State private var draft = ""
    @State private var waiting = false
    @State private var stage: String?
    @FocusState private var composerFocused: Bool
#if os(iOS)
    @StateObject private var dictation = VoiceDictationController()
#endif

    private static let chatBottom = "proposal-chat-bottom"

    private var canEdit: Bool { held?.status == .open }

    private var canSend: Bool {
        !waiting && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let held {
                    content(held.proposal, held.status)
                } else {
                    Text("this proposal is gone. ask again.")
                        .font(.lhfSans(14))
                        .foregroundStyle(Color.smoothMuted)
                        .padding(20)
                }
                Color.clear.frame(height: 1).id(Self.chatBottom)
            }
#if os(iOS)
            .scrollDismissesKeyboard(.interactively)
#endif
            .onChange(of: lines.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.chatBottom, anchor: .bottom) }
            }
            .onChange(of: waiting) { _, isWaiting in
                if isWaiting {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.chatBottom, anchor: .bottom) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            // No editing, no chat, for a plan that is locked in or out of date;
            // and none where the planner cannot answer (`degreeAdvisorAvailable`
            // is true in the demo, as for the degree chat).
            if canEdit, state.degreeAdvisorAvailable {
                composer.background(Color.smoothPaper.ignoresSafeArea(edges: .bottom))
            }
        }
        .onChange(of: held?.proposal.plan) { _, _ in rebuild() }
        .background(Color.smoothPaper.ignoresSafeArea())
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task(id: sourceID) { rebuild() }
        .toolbar {
            if isSaved {
                ToolbarItem(placement: .primaryAction) {
                    Button("delete") { confirmDelete = true }
                        .accessibilityLabel("delete this saved plan")
                }
            }
        }
        .confirmationDialog("delete this plan?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("delete", role: .destructive) {
                state.deleteDegreeSandboxPlan(id: sourceID)
                dismiss()
            }
            Button("cancel", role: .cancel) {}
        }
        .sheet(item: $openedTerm) { route in
            termSheet(route.termCode)
        }
        .sheet(item: $editRoute) { route in
            editSheet(route.termCode)
        }
#if os(iOS)
        .onDisappear { dictation.stop() }
#endif
    }

    @ViewBuilder
    private func content(_ proposal: DegreeProposal, _ status: DegreeProposalStatus) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(proposal.program)
                    .font(.lhfSerif(32))
                    .foregroundStyle(Color.smoothInk)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                Text(status == .lockedIn ? "your plan now" : "proposed · not your plan")
                    .degreeLabel(11)
                    .foregroundStyle(Color.smoothGrapeInk)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.smoothGrape.opacity(0.22), in: Capsule())
                if let finish = proposal.finishText {
                    Text("finishes \(finish)")
                        .font(.lhfSans(14))
                        .foregroundStyle(Color.smoothMuted)
                }
                // Moved here from the saved card (2026-12-12, Olisa's declutter).
                if let savedCaption {
                    Text(savedCaption)
                        .degreeCaption(11)
                        .foregroundStyle(Color.smoothMuted)
                }
            }
            DegreeFullSchedule(summaries: summaries, showsDifficulty: state.degreeShowsDifficulty,
                               open: { open($0) })
            if status == .open {
                HStack {
                    Spacer(minLength: 8)
                    DegreeEditButton { beginEdit(nil) }
                        .disabled(waiting)
                        .opacity(waiting ? 0.4 : 1)
                }
            }
            DegreeProposalChatSection(
                lines: lines, waiting: waiting, stage: stage, latestUndoableID: latestUndoableID,
                canRetry: lines.last?.failed == true,
                undo: { undo($0) }, retry: { retry() })
            actions(status)
            requirementsLink
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 32)
    }

    @ViewBuilder
    private func actions(_ status: DegreeProposalStatus) -> some View {
        switch status {
        case .open:
            // 2026-12-12 (Olisa's declutter): "lock this in" is the only solid
            // button; under it one row of two quiet links, then the footnote.
            VStack(spacing: 4) {
                Button {
                    let result: DegreeLockResult
                    switch effectiveSource {
                    case .message(let id): result = state.lockInDegreeProposal(messageID: id)
                    case .saved(let id): result = state.lockInDegreeSandboxPlan(id: id)
                    }
                    if result == .locked { dismiss() }
                } label: {
                    Text("lock this in")
                        .font(.lhfSans(16, weight: .semibold))
                        .foregroundStyle(Color.v2ToggleActiveTx)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.smoothInk, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(DegreePressStyle())
                .accessibilityLabel("lock this in, make this schedule your plan")
                HStack {
                    saveButton
                    Spacer(minLength: 8)
                    Button { dismiss() } label: {
                        Text("not now")
                            .font(.lhfSans(14, weight: .semibold))
                            .foregroundStyle(Color.smoothMuted)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("not now, keep your plan")
                }
                if let saveLine {
                    Text(saveLine)
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("this changes your plan in smooth, not your major at penn")
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .stale:
            Text("your plan changed since · ask again")
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothInk)
        case .lockedIn:
            Text("locked in")
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothInk)
        case .undone:
            Text("undone")
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothMuted)
        }
    }

    /// Penn's audit for the tried major this saved schedule was made for
    /// (2026-12-12): one quiet link, only when the entry kept that audit.
    @ViewBuilder
    private var requirementsLink: some View {
        if case .saved(let id) = effectiveSource, let entry = state.degreeSandboxPlan(id: id),
           let key = entry.sourceKey,
           let audit = entry.audits.first(where: { DegreeSandbox.sourceKey(goals: $0.audit.goals) == key }) {
            NavigationLink {
                DegreeAuditPage(entry: audit.labeled)
            } label: {
                Text("see requirements")
                    .font(.lhfSans(13, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// The left quiet link: keeps the proposal in the Sandbox without locking
    /// it in. For a saved plan it reads "saved" and is inert; a full sandbox
    /// says so in one line (`saveLine`, drawn under the row).
    @ViewBuilder
    private var saveButton: some View {
        let alreadySaved = isSaved || (held.map { DegreeSandbox.entry(matching: $0.proposal, in: state.degreeSandboxPlans) != nil } ?? false)
        Button {
            if case .message(let id) = effectiveSource {
                switch state.saveDegreeProposalToSandbox(messageID: id) {
                case .full: saveLine = DegreeSandbox.fullLine
                default: saveLine = nil
                }
            }
        } label: {
            Text(alreadySaved ? "saved" : "save to sandbox")
                .font(.lhfSans(14, weight: .semibold))
                .foregroundStyle(alreadySaved ? Color.smoothMuted : Color.smoothInk)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(alreadySaved)
        .accessibilityLabel(alreadySaved ? "saved in the sandbox" : "save to sandbox, keep this plan without locking it in")
    }

    private func termSheet(_ termCode: String) -> some View {
        let held = self.held
        let summary = summaries.first { $0.termCode == termCode }
            ?? DegreeTermSummary(termCode: termCode, kind: .future, rows: [])
        return NavigationStack {
            ScrollView {
                DegreeTermBlock(summary: summary, showsDifficulty: state.degreeShowsDifficulty,
                                newCodes: held?.proposal.newCodes ?? [])
                    .padding(20)
            }
            .background(Color.smoothPaper.ignoresSafeArea())
            .navigationTitle("")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("close") { openedTerm = nil }
                }
            }
        }
        .lhfSheetTheme()
    }

    // MARK: Editing

    /// The term sheet when the plan can be edited, the read-only one when it
    /// cannot (locked in, or out of date).
    private func open(_ termCode: String) {
        if canEdit { beginEdit(termCode) } else { openedTerm = DegreeTermRoute(termCode: termCode) }
    }

    /// Puts a chat proposal in the Sandbox (once) and opens the editing sheet.
    /// A full Sandbox says so in the page's own line and nothing is edited.
    private func beginEdit(_ termCode: String?) {
        guard entryForEditing() != nil else { return }
        let first = termCode
            ?? summaries.first(where: { $0.kind == .future })?.termCode
            ?? DegreePlanMath.firstPlanTermCode(now: Date())
        editRoute = DegreeTermRoute(termCode: first)
    }

    /// The Sandbox entry editing works on; saves a message's proposal first.
    private func entryForEditing() -> UUID? {
        if case .saved(let id) = effectiveSource { return id }
        guard case .message(let messageID) = source else { return nil }
        let found = state.degreeSandboxEntryForEditing(messageID: messageID)
        if let id = found.id {
            savedOverride = id
            saveLine = nil
            return id
        }
        if found.result == .full { saveLine = DegreeSandbox.fullLine }
        return nil
    }

    private func editSheet(_ termCode: String) -> some View {
        let id = sourceID
        let entry = state.degreeSandboxPlan(id: id)
        let editing = DegreePlanEditing(
            plan: { state.degreeSandboxPlan(id: id)?.plan ?? DegreePlan() },
            write: { state.updateDegreeSandboxPlan(id: id, plan: $0) },
            audits: entry?.audits.map(\.labeled) ?? [])
        return DegreeSemesterSheet(termCode: termCode, editing: true, proposalEdit: editing)
            .environmentObject(state)
    }

    // MARK: Chat

    private var composer: some View {
#if os(iOS)
        DegreeComposerBar(placeholder: "change this plan", draft: $draft, canSend: canSend, busy: waiting,
                          focused: $composerFocused, dictation: dictation, onSend: { send(draft) })
#else
        DegreeComposerBar(placeholder: "change this plan", draft: $draft, canSend: canSend, busy: waiting,
                          focused: $composerFocused, onSend: { send(draft) })
#endif
    }

    private var latestUndoableID: UUID? {
        lines.last(where: { $0.planBefore != nil && !$0.undone })?.id
    }

    private func send(_ raw: String, retrying: Bool = false) {
        let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !waiting, !question.isEmpty, canEdit else { return }
#if os(iOS)
        if dictation.isListening { dictation.stop() }
#endif
        guard let id = entryForEditing() else { return }
        if retrying, lines.last?.failed == true { lines.removeLast() }
        let turns = Array(lines.filter { !$0.failed }.suffix(6)).map {
            DegreeAdvisorTurn(role: $0.isUser ? "user" : "assistant", content: $0.text)
        }
        if !retrying { lines.append(DegreeProposalChatLine(isUser: true, text: question)) }
        draft = ""
        composerFocused = false
        waiting = true
        stage = "planning…"
        Task {
            let result = await state.askAboutProposedPlan(entryID: id, question: question, turns: turns,
                                                          onStage: { stage = $0 })
            stage = nil
            lines.append(DegreeProposalChatLine(
                isUser: false, text: result.answer, summary: result.summary,
                planBefore: result.planBefore, failed: result.failed))
            waiting = false
        }
    }

    /// "try again" asks the failed exchange's question once more.
    private func retry() {
        guard !waiting, lines.last?.failed == true,
              let asked = lines.last(where: { $0.isUser }) else { return }
        send(asked.text, retrying: true)
    }

    /// Puts the entry's plan back to what it was before that reply.
    private func undo(_ line: DegreeProposalChatLine) {
        guard let before = line.planBefore, let index = lines.firstIndex(where: { $0.id == line.id }) else { return }
        state.updateDegreeSandboxPlan(id: sourceID, plan: before)
        lines[index].undone = true
    }

    private func rebuild() {
        guard let held else { return }
        summaries = state.degreeProposalSummaries(held.proposal)
        if case .saved(let id) = effectiveSource, let entry = state.degreeSandboxPlan(id: id) {
            savedCaption = entry.savedCaption(now: Date())
        } else {
            savedCaption = nil
        }
    }
}
