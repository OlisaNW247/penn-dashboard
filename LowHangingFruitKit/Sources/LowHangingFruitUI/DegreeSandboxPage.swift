import SwiftUI
import LowHangingFruitKit

/// The Sandbox (2026-12-12, Olisa chose option B of three layouts: "I want this
/// to be called Sandbox ... one page", after asking for "a hypotheticals page
/// ... you can see your past plans that you may not have put into action but
/// you still want saved ... in a very organized, clean, minimal manner. There's
/// also an option to browse majors and then see progress. I think all of that
/// should be combined into one page").
///
/// One page, a two-way switch, saved · browse. Saved is a list of cards, one
/// per plan the student kept without locking in (`DegreeSandboxEntry`); a tap
/// opens the proposal page for it. Browse is what "Try Another Major" was,
/// moved here unchanged in behaviour (`DegreeTryMajorPage` is gone): the
/// majors tried so far, each opening Penn's audit for it, and under them the
/// search over Penn's own catalogue (`DegreeWhatIfSearch`). Nothing about what
/// is read from Penn, or when, changed.
///
/// A tried major is a row: what it would be, Penn's figure for it in course
/// units, and how many requirements Penn shows still open. Nothing is
/// estimated: the audit is Penn's own what-if.
enum DegreeSandboxTab: String, CaseIterable, Identifiable {
    case saved, browse

    var id: String { rawValue }
    var label: String { rawValue }
}

/// One saved plan as the list draws it, built in `.task`, never in `body`.
/// 2026-12-12 (Olisa's declutter): a card is one line, the name and, on the
/// right, the finish term in the muted value style, or "out of date" or
/// "locked in" in its place; under the name a thin strip of bars, one per
/// future term. "saved 3 days ago" lives on the opened plan's page.
struct DegreeSandboxCardModel: Identifiable, Equatable {
    let id: UUID
    let name: String
    /// "fall 2027", "out of date" or "locked in"; empty when none is known.
    let trailing: String
    /// One fraction of full height per future term, at most 8.
    let bars: [Double]
}

struct DegreeSandboxPage: View {
    @EnvironmentObject var state: AppState

    @State private var picked: DegreeSandboxTab?
    /// The tried major being planned (its `DegreeSandbox.sourceKey`), the
    /// one muted failure line under a card, and the task that runs it.
    @State private var planningKey: String?
    @State private var failure: (key: String, message: String)?
    @State private var planTask: Task<Void, Never>?
    @State private var savedRoute: UUID?
    /// A program opened from browse: its percent and the two plan buttons.
    @State private var programRoute: DegreeProgramEntry?
    @State private var cards: [DegreeSandboxCardModel] = []
    /// Delete mode: each card shows a remove button (2026-12-12, Olisa:
    /// "there should be an option to delete plans in the sandbox").
    @State private var editing = false
    /// The card just deleted, for three seconds (`undoWindow`).
    @State private var deleted: Deleted?
    @State private var undoTask: Task<Void, Never>?

    private struct Deleted: Equatable {
        let id = UUID()
        let name: String
        let undo: DegreeSandboxUndo
    }
    static let undoWindow: Duration = .seconds(3)
    @State private var namingNew = false
    @State private var newName = ""
    @State private var createFailure: String?

    /// Saved when something is saved, else browse, until the student picks.
    private var tab: DegreeSandboxTab {
        picked ?? (DegreeSandbox.opensOnSaved(count: state.degreeSandboxPlans.count + tried.count) ? .saved : .browse)
    }

    /// The tried majors, newest first per degree, each labelled against the
    /// degree it was tried from.
    private var tried: [DegreeLabeledAudit] {
        let descriptions = state.degreeDescriptions
        var out: [DegreeLabeledAudit] = []
        var seen = Set<DegreeGoals>()
        func add(_ audits: [DegreeAudit], current: DegreeGoals?, degreeID: String) {
            for audit in audits where seen.insert(audit.goals).inserted {
                let headline = DegreeWhatIf.headline(current: current, target: audit.goals,
                                                     descriptions: descriptions)
                out.append(DegreeLabeledAudit(degreeID: degreeID, label: headline, audit: audit))
            }
        }
        add(state.degree.whatIfs, current: state.degree.current?.goals,
            degreeID: state.selectedStudentDegree?.id ?? "")
        for (id, shelf) in state.degree.shelved.sorted(by: { $0.key < $1.key }) {
            add(shelf.whatIfs, current: shelf.audit?.goals, degreeID: id)
        }
        // A tried major that has its own saved schedule is that card, not a second one.
        return Array(DegreeSandbox.unsavedTried(out, saved: state.degreeSandboxPlans).prefix(8))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SmoothFormHeader(title: DegreeHubRoute.sandbox.title,
                                     accent: .smoothGrape, spark: .smoothMarigold)
                        .id("top")
                    DegreeStatusLine()
                    SmoothSegmentPicker(selection: Binding(get: { tab }, set: { picked = $0 })) { $0.label }
                        .padding(.top, 10)
                    switch tab {
                    case .saved: savedTab
                    case .browse: browseTab(proxy)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .overlay(alignment: .bottom) { deletedNotice }
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task { state.loadDegreeSandboxIfNeeded(); rebuildCards() }
        .onChange(of: state.degreeSandboxPlans) { _, _ in rebuildCards() }
        .onChange(of: state.degreePlan) { _, _ in rebuildCards() }
        .onDisappear { planTask?.cancel(); planTask = nil; planningKey = nil; undoTask?.cancel(); deleted = nil }
        .navigationDestination(item: $savedRoute) { id in
            DegreeProposalPage(savedID: id)
        }
        .navigationDestination(item: $programRoute) { entry in
            DegreeProgramCheckPage(entry: entry)
        }
        // The program page hosts the sheet itself while it is up: two
        // presenters for one sign-in would both try to show it.
        .pathSignInSheet(enabled: programRoute == nil)
    }

    // MARK: saved

    /// Saved plans, then every major already tried (2026-12-12, Olisa: "the
    /// tried section ... seems to be what the sandbox should be. Move
    /// everything from the tried section ... into the sandbox"). A tried major
    /// is Penn's audit for it, kept on the phone since it was run; it sat
    /// under browse, where it read as a search history. Browse is now only
    /// the search.
    @ViewBuilder
    private var savedTab: some View {
        let rows = tried
        VStack(alignment: .leading, spacing: 10) {
            if cards.isEmpty && rows.isEmpty {
                Text("nothing saved yet")
                    .font(.lhfSans(14))
                    .foregroundStyle(Color.smoothMuted)
                    .padding(.top, 4)
            }
            ForEach(cards) { card in
                deletable(tap: { savedRoute = card.id },
                          remove: { delete(.saved(card.id), name: card.name) }) {
                    cardView(card)
                }
            }
            // By position: two majors tried from one degree share its id.
            ForEach(Array(rows.enumerated()), id: \.offset) { _, entry in
                let key = DegreeSandbox.sourceKey(goals: entry.audit.goals)
                deletable(tap: { if planningKey == nil { plan(entry, key: key) } },
                          remove: { delete(.tried(entry.audit.goals), name: entry.label) }) {
                    triedCard(entry)
                }
            }
            HStack(spacing: 0) {
                Menu {
                    Button("blank plan") { newName = ""; namingNew = true }
                    Button("browse majors") { picked = .browse }
                } label: {
                    Text("+ new")
                        .font(.lhfSans(13, weight: .semibold))
                        .foregroundStyle(Color.smoothMuted)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                Spacer()
                if !(cards.isEmpty && rows.isEmpty) {
                    Button(editing ? "done" : "edit") { editing.toggle() }
                        .font(.lhfSans(13, weight: .semibold))
                        .foregroundStyle(Color.smoothMuted)
                        .frame(minHeight: 44)
                        .buttonStyle(.plain)
                }
            }
            if let createFailure {
                Text(createFailure).font(.lhfSans(13)).foregroundStyle(Color.smoothMuted)
            }
        }
        .padding(.top, 14)
        .alert("name this plan", isPresented: $namingNew) {
            TextField("my plan", text: $newName)
            Button("create") { createBlank() }
            Button("cancel", role: .cancel) {}
        }
    }

    /// A card that opens on a tap, goes on a swipe and, in delete mode, has a
    /// remove button at its trailing edge. The tap belongs to the swipe
    /// wrapper, never to a `Button` inside it: a button under a simultaneous
    /// drag still fires when the finger lifts, which opened a plan at the end
    /// of a swipe (Olisa's phone, 2026-12-13: "which should never happen").
    private func deletable<Card: View>(
        tap: @escaping () -> Void, remove: @escaping () -> Void, @ViewBuilder card: () -> Card
    ) -> some View {
        HStack(spacing: 8) {
            DegreeSwipeToDelete(enabled: !editing, onTap: { if !editing { tap() } }, onDelete: remove, card: card())
            if editing {
                Button(action: remove) {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.smoothTomatoInk)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("delete")
            }
        }
    }

    /// Deletes at once and offers the way back for three seconds. No
    /// question first: the undo is the safety, as prev is for an assignment.
    private func delete(_ target: DegreeSandboxDeleteTarget, name: String) {
        guard let undo = state.deleteForUndo(target) else { return }
        let note = Deleted(name: DegreeSandbox.cardName(name), undo: undo)
        withAnimation(.easeOut(duration: 0.2)) { deleted = note }
        if state.degreeSandboxPlans.isEmpty && tried.isEmpty { editing = false }
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(for: Self.undoWindow)
            guard !Task.isCancelled, deleted?.id == note.id else { return }
            withAnimation(.easeIn(duration: 0.2)) { deleted = nil }
        }
    }

    private func undoDelete() {
        guard let note = deleted else { return }
        undoTask?.cancel()
        state.undoDegreeSandboxDelete(note.undo)
        withAnimation(.easeOut(duration: 0.2)) { deleted = nil }
    }

    @ViewBuilder
    private var deletedNotice: some View {
        if let note = deleted {
            HStack(spacing: 12) {
                Text("you just deleted \(note.name)")
                    .font(.lhfSans(14, weight: .medium))
                    .foregroundStyle(Color.smoothPaper)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button("undo") { undoDelete() }
                    .font(.lhfSans(14, weight: .bold))
                    .foregroundStyle(Color.smoothLemon)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.plain)
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .background(Color.smoothInk, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
        }
    }

    /// A blank plan is a copy of the student's own plan, opened at once so
    /// the pencil and the chat on its page are where it gets built.
    private func createBlank() {
        switch state.createDegreeSandboxPlan(name: newName) {
        case .saved(let id):
            createFailure = nil
            editing = false
            savedRoute = id
        case .failed(let message):
            createFailure = message
        }
    }

    private func cardView(_ card: DegreeSandboxCardModel) -> some View {
        DegreeSandboxCard(name: card.name, trailing: card.trailing)
    }

    private func quietButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lhfSans(13, weight: .semibold))
                .foregroundStyle(Color.smoothMuted)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rebuildCards() {
        let now = Date()
        let plan = state.degreePlan
        let fresh = state.degreeSandboxPlans.map { entry -> DegreeSandboxCardModel in
            let trailing: String
            if entry.status == .lockedIn { trailing = "locked in" }
            else if entry.isOutOfDate(current: plan) { trailing = "out of date" }
            else { trailing = entry.finishText ?? "" }
            return DegreeSandboxCardModel(
                id: entry.id, name: entry.name, trailing: trailing, bars: entry.termBars(now: now))
        }
        if fresh != cards { cards = fresh }
    }

    // MARK: browse

    private func browseTab(_ proxy: ScrollViewProxy) -> some View {
        // A major run from here lands under saved, so go there to show it.
        DegreeWhatIfSearch(onRan: {
            picked = .saved
            withAnimation { proxy.scrollTo("top", anchor: .top) }
        }, onOpen: { programRoute = $0 })
        .padding(.top, 18)
    }

    /// A tried major drawn as a saved card: what it would be, and Penn's
    /// figure for it where a finish term would sit. A tap opens a schedule
    /// (2026-12-12, Olisa: "When I click one of those solid-color plans, what
    /// should come up is a schedule of classes ... instead of a 'what's left'
    /// type screen"): the planner makes one, it is saved, and the saved plan's
    /// page opens. Penn's audit is one quiet link away from that page.
    private func triedCard(_ entry: DegreeLabeledAudit) -> some View {
        let key = DegreeSandbox.sourceKey(goals: entry.audit.goals)
        let busy = planningKey == key
        let figure = DegreeProgressMath.leftLine(for: entry.audit)
        let open = DegreeConversation.openRequirements(in: entry.audit)
        let openText = open == 1 ? "1 open" : "\(open) open"
        // One figure on the card; the open count is on the audit it opens.
        let trailing = busy ? "planning…" : (figure ?? openText)
        return VStack(alignment: .leading, spacing: 4) {
            cardView(DegreeSandboxCardModel(id: UUID(), name: entry.label, trailing: trailing, bars: []))
                .accessibilityLabel("\(entry.label), \(trailing)")
            if let failure, failure.key == key {
                Text(failure.message)
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
                    .padding(.horizontal, 6)
            }
        }
    }

    private func plan(_ entry: DegreeLabeledAudit, key: String) {
        guard planningKey == nil else { return }
        planningKey = key
        failure = nil
        planTask = Task {
            let result = await state.planTriedMajor(entry)
            planningKey = nil
            switch result {
            case .saved(let id): savedRoute = id
            case .failed(let message): failure = (key, message)
            }
        }
    }
}

/// One Sandbox card, used on the Sandbox page and for a plan the chat
/// proposes (2026-12-12, Olisa: "declutter each of the cards and make them
/// solid colors", and "when the AI presents a plan I want you to have an
/// identical card as well in the chat that you click on"). A solid pastel
/// fill chosen by the name, the cleaned name, and one quiet figure on the
/// right. No border, no bars, no second line. The ink is fixed dark: the
/// pastels are the same in light and dark mode, so a mode-following ink would
/// turn light on a light fill.
struct DegreeSandboxCard: View {
    let name: String
    let trailing: String

    static let fills: [Color] = [.smoothLemon, .smoothTeal, .smoothCobalt, .smoothGrape, .smoothMarigold, .smoothTomato]
    private static let ink = Color(hex: 0x1B1714)

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(DegreeSandbox.cardName(name))
                .font(.lhfSans(17, weight: .semibold))
                .foregroundStyle(Self.ink)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.degreeValue(14, weight: .medium))
                    .foregroundStyle(Self.ink.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(
            Self.fills[DegreeSandbox.cardColorIndex(name, count: Self.fills.count)].opacity(0.55),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A Sandbox card that can be swiped away, either direction, the way an
/// assignment card is (2026-12-13, Olisa: "you should be able to delete
/// hypothetical plans in the sandbox by swiping, similar to mechanism for
/// manually getting rid of assignments"). Same thresholds and the same
/// one-decision-per-drag axis rule as the dashboard (`CompletionSwipe`), and
/// attached with `.simultaneousGesture` for the same reason: the list must
/// keep its scroll.
///
/// The swipe deletes at once, as it clears an assignment at once; the page
/// then offers "undo" for three seconds, which stands in for prev. The tap is
/// this view's own (`onTap`), so the end of a swipe can never open the card.
struct DegreeSwipeToDelete<Card: View>: View {
    let enabled: Bool
    let onTap: () -> Void
    let onDelete: () -> Void
    let card: Card

    @State private var dragX: CGFloat = 0
    @State private var axis: CompletionSwipe.Axis = .undecided
    @State private var armed = false
    /// True from the moment a drag turns sideways until just after it ends:
    /// a tap reported in that stretch is the end of a swipe, not a tap.
    @State private var swiping = false

    static var threshold: CGFloat { 68 }
    static var maxDrag: CGFloat { 86 }

    var body: some View {
        card
            .offset(x: dragX)
            .background(alignment: dragX < 0 ? .trailing : .leading) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.smoothTomatoInk)
                    .padding(.horizontal, 22)
                    .opacity(min(abs(dragX) / Self.threshold, 1))
                    .scaleEffect(armed ? 1.15 : 1)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .onTapGesture { if !swiping { onTap() } }
            .simultaneousGesture(drag, including: enabled ? .all : .subviews)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "delete") { if enabled { onDelete() } }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .onChanged { value in
                if axis == .undecided {
                    axis = CompletionSwipe.axis(width: value.translation.width, height: value.translation.height)
                }
                guard axis == .horizontal else { return }
                swiping = true
                let next = min(max(-Self.maxDrag, value.translation.width), Self.maxDrag)
                let nextArmed = abs(next) >= Self.threshold
                if nextArmed && !armed { lhfHapticLight() }
                armed = nextArmed
                dragX = next
            }
            .onEnded { value in
                let wasHorizontal = axis == .horizontal
                axis = .undecided
                let accepted = wasHorizontal && CompletionSwipe.acceptsCompletion(
                    horizontal: value.translation.width,
                    vertical: value.translation.height,
                    predicted: value.predictedEndTranslation.width)
                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                    dragX = 0
                    armed = false
                }
                if accepted { onDelete() }
                if wasHorizontal {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        swiping = false
                    }
                }
            }
    }
}
