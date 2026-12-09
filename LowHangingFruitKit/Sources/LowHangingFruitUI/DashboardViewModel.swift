import SwiftUI
import Combine
import LowHangingFruitKit

// MARK: – DashItem
//
// A presentation wrapper around `Assignment`. It adds purely-UI state the
// model doesn't carry — a local due-date override and a completion timestamp
// (completion time isn't stored by AppState, so it's only known for items
// completed during this session or supplied by DEBUG sample data).

struct DashItem: Identifiable, Equatable {
    let assignment: Assignment
    var dueOverride: Date?
    var isCompleted: Bool
    var completedAt: Date?
    /// Whether Canvas expects no online submission for this item
    /// (`AppState.requiresNoSubmission`), snapshotted at `reload` time so the
    /// card view can render the "nothing to submit" caveat without holding a
    /// reference to `AppState` — see this file's own note on why `DashItem`
    /// stays a pure presentation wrapper. Defaults `false` so every existing
    /// construction site (`SampleData`, tests) keeps compiling and previews
    /// render exactly as before unless a fixture opts a specific item in.
    var requiresNoSubmission: Bool = false
    /// Canvas says the no-submission work is handed in on paper
    /// (`AppState.submitsOnPaper`): the one case "in class" is true for a
    /// Canvas assignment. Snapshotted at `reload` like the field above.
    var submitsOnPaper: Bool = false
    /// Canvas says the only submission type is an external tool
    /// (`AppState.isExternalTool`): nothing can confirm it, so the Sweeper
    /// buzzes for it rather than ringing an alarm. Snapshotted at `reload`.
    var isExternalTool: Bool = false
    /// What the opened card offers to take away (`OwnTaskRemoval`): "delete" on
    /// the student's own one-off task, "stop repeating" on an occurrence of a
    /// recurring one, nil for everything else. Snapshotted at `reload` time for
    /// the same reason as `requiresNoSubmission`: the card holds no `AppState`,
    /// and preview or demo data must not offer it. Nil by default, so sample
    /// data and every existing construction site offer nothing.
    var removal: OwnTaskRemoval? = nil
    /// What facts from the server did to this card (`FactItemDisplay`):
    /// cancelled, moved, changed. Snapshotted at `reload` time like the fields
    /// above. Nil for sample data and for every card no fact touched.
    var fact: FactItemDisplay? = nil
    /// False when Canvas alone keeps this completed item done
    /// (`AppState.completionIsLockedByCanvas`), so prev offers no swipe back.
    /// Defaulted so every other construction site is untouched.
    var canMarkActive: Bool = true
    /// An agent's open draft for this item (`AppState.agentDraftDisplay`):
    /// the "drafted by claude" chip and the opened card's preview and button.
    /// Snapshotted at reload like `fact`. Nil for sample data and every card
    /// with no draft.
    var agentDraft: AgentDraftDisplay? = nil
    /// The agent whose draft the student sent from the phone, on a completed
    /// card (`AppState.agentSubmittedNamesByItemID`): prev says "submitted by
    /// you · drafted by claude". Nil everywhere else.
    var agentSubmittedBy: String? = nil
    /// The Registrar's sitting behind a final-exam card
    /// (`AppState.registrarSitting`), snapshotted at reload: it makes the
    /// opened card say "from registrar" and show the room. Nil for every
    /// other card.
    var registrarFinal: RegistrarFinalSitting? = nil

    /// "CHEM 102 or CHEM 109" for a registrar final, nil otherwise.
    var roomText: String? { registrarFinal.flatMap { RegistrarFinals.roomsText($0) } }

    /// A fact cancelled it: off todo and reminders, still listed in all.
    var isFactCancelled: Bool { fact?.cancelled == true }

    var id: String { assignment.id }
    var due: Date? { dueOverride ?? assignment.dueAt }

    /// Chronological order with a stable arbitrary tie-break. Feed refreshes
    /// are free to return equal-time rows in any order; the assignment id is
    /// not a priority signal, but it keeps those cards from swapping places.
    static func isOrderedByDueDate(_ lhs: DashItem, _ rhs: DashItem) -> Bool {
        switch (lhs.due, rhs.due) {
        case let (lhsDate?, rhsDate?) where lhsDate != rhsDate:
            return lhsDate < rhsDate
        case (nil, .some):
            return false
        case (.some, nil):
            return true
        default:
            return lhs.id < rhs.id
        }
    }

    /// Whether the card should state "nothing to submit" — the single display
    /// predicate the caveat now uses, covering both Canvas's own
    /// no-submission assignments AND readings/events, which the owner's
    /// device pass found were showing the same fact through two different
    /// vocabularies (a small book icon for `.event` items, the caveat text
    /// for `requiresNoSubmission` ones). A reading or calendar event never
    /// takes a submission by definition, so `.event` is folded in here rather
    /// than the book icon staying as a second marker for the same idea.
    /// `.event` covers both an opted-in calendar reading/event (docs/
    /// READINGS_COURSES_PLAN.md Phase 3.9) and a Modules-imported reading —
    /// `importModuleReadings` builds those rows with `kind: .event` too (see
    /// `ModuleReadingImportTests`), so this predicate catches both sources
    /// without needing to know which one produced a given item.
    ///
    /// `requiresNoSubmission` itself deliberately keeps its narrower,
    /// Canvas-only meaning rather than being widened to match: it's what the
    /// per-class "assignments with nothing to submit" reminder toggle gates
    /// on, and a reading's reminders are already governed by the separate
    /// "readings and check-ins" toggle. Broadening the stored field would
    /// make an `.event` item answer to both toggles at once — this computed
    /// property is what lets the *display* be unified while the two
    /// reminder-toggle scopes stay exactly as they were.
    var showsNothingToSubmit: Bool { requiresNoSubmission || assignment.kind == .event }

    /// The word under the due value for a card with nothing to submit
    /// (`NothingToSubmitLabel.text`), nil for every other card.
    var nothingToSubmitLabel: String? {
        guard showsNothingToSubmit else { return nil }
        return NothingToSubmitLabel.text(
            isEvent: assignment.kind == .event, submitsOnPaper: submitsOnPaper, title: assignment.title)
    }

    /// True for a task the Announcement Watcher extracted from an
    /// announcement's text rather than one Canvas lists as an assignment.
    /// Surfaced as a small caveat on the card because these are the app's
    /// reading of a professor's prose, not a Canvas record: they can be
    /// wrong, and the student deserves to know which items to double-check
    /// before trusting the due date. Same register as "nothing to submit".
    var isFromAnnouncement: Bool { assignment.source == .canvasAnnouncement }

    /// An exam the app found, from the syllabus or from an announcement
    /// (`Assignment.isFoundExam`). The card is drawn as an exam whatever its
    /// title says (`examStyleOverride`), it shows for every visible class, and
    /// it never gets the loud 10-minute alert.
    var isFoundExam: Bool { assignment.isFoundExam }

    /// What to hand `AssignmentCardView.isExamOverride`: `true` for a found
    /// exam, so it renders as one whatever its title is, and nil otherwise,
    /// which leaves every other card to its title as before. Never `false`: a
    /// feed item that merely reads as an exam keeps its style, and this is not
    /// the place to take it away.
    var examStyleOverride: Bool? { isFoundExam ? true : nil }

    /// The one-line status under the title, or nil: only the fact words
    /// ("cancelled", "moved", "changed"), joined on one line. Those are
    /// status, so they stay on the collapsed card. Where the card came from
    /// is provenance and lives in `sourceText`, shown only once the card is
    /// opened (moved there 2026-11-06 at the owner's call, to keep collapsed
    /// cards one height). "Nothing to submit" is not here either: the card
    /// shows it as "in class" under the due value (`showsNothingToSubmit`).
    ///
    /// An agent's draft adds "drafted by claude" here too, on the collapsed
    /// card (v11 plan, "The card": a provenance chip). It is provenance, which
    /// otherwise lives in the opened card, but it is also the one thing the
    /// student has to act on, and a chip only on the opened card would be
    /// found by nobody. It is a word on the same line, so the card stays one
    /// height.
    var caveatText: String? {
        let parts = [factCaveatText, agentChipText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }

    /// The fact words alone ("cancelled · moved"), drawn in the card's
    /// secondary colour.
    var factCaveatText: String? {
        let words = fact?.caveatWords ?? []
        return words.isEmpty ? nil : words.joined(separator: " \u{00B7} ")
    }

    /// The agent's chip, drawn in grape, the agent's colour (2026-11-11):
    /// "drafted by claude" on an open draft, "submitted by you · drafted by
    /// claude" in prev once the student sent it.
    var agentChipText: String? {
        if let draft = agentDraft { return AgentConnectionCopy.draftedBy(draft.agentName) }
        if isCompleted, let name = agentSubmittedBy { return AgentConnectionCopy.submittedByYou(name) }
        return nil
    }

    /// Where a task came from, for the opened card only. A task found in an
    /// Ed post says "from ed": it did not come from an announcement on
    /// Canvas, and the card's link opens Ed. An exam out of the syllabus says
    /// "from syllabus" for the same reason: it is no announcement's. Kept off
    /// the collapsed card so every collapsed card is one height (2026-11-06).
    var sourceText: String? {
        guard isFromAnnouncement else { return nil }
        if registrarFinal != nil { return "from registrar" }
        switch assignment.announcementOrigin {
        case .ed: return "from ed"
        case .syllabus: return "from syllabus"
        case .canvas, .none: return "from announcements"
        }
    }

    func state(now: Date = Date()) -> DueState { DueState(due: due, now: now) }
}

// MARK: – Toggle tabs

enum DashFilter: String, CaseIterable, Identifiable {
    case thisWeek = "todo"
    case all      = "all"
    case done     = "done"
    var id: String { rawValue }

    /// What the dashboard's view menu says. "prev" rather than "done":
    /// beside "todo" and "all" it reads as the third place in time, and
    /// "done" alone read like a button that would mark something done.
    var label: String {
        switch self {
        case .thisWeek: return "todo"
        case .all:      return "all"
        case .done:     return "prev"
        }
    }
}

// MARK: – Section model

struct DashSection: Identifiable {
    let id: String
    let label: String
    let labelColor: Color
    var items: [DashItem]
    /// Optional per-item trailing day label (used by the Done view: "Mon").
    var dayLabel: ((DashItem) -> String?)? = nil
}

// MARK: – DashboardViewModel
//
// Single source of truth for the redesigned UI. Seeded from AppState's
// published, already-grouped arrays (or from SampleData in DEBUG when there's
// no real data yet). It NEVER reaches into the scrapers/sync and only writes
// back to AppState through its existing public API (markCompleted/markActive).

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published private(set) var items: [DashItem] = []

    private weak var appState: AppState?
    private(set) var usingSampleData = false
    private var cancellable: AnyCancellable?

    /// Wire up to the environment AppState once and load. Re-pulls whenever
    /// AppState republishes (e.g. a sync lands), preserving session-local
    /// completion/override edits where ids still match.
    func bind(to state: AppState) {
        guard appState == nil else { return }
        appState = state
        // A preview may have pre-seeded sample data; don't clobber it with the
        // (empty) real store.
        if usingSampleData { return }
        reload()
        // No `receive(on: RunLoop.main)` here any more: `AppState` is
        // main-actor, so its publishes already arrive on the main actor, and
        // the deferral that hop used to provide is now the main-actor task in
        // `scheduleReloadFromRealData`. A run-loop hop also cannot be
        // observed from a swift-testing main-actor test (a nested
        // `RunLoop.main.run` never drains main-actor tasks), which is how the
        // first version of `DashboardReloadCoalescingTests` saw zero reloads
        // against a view model that worked on the phone.
        cancellable = state.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.scheduleReloadFromRealData() }
            }
    }

    /// True from the first publish of a burst until the one reload that
    /// answers it runs.
    private var reloadPending = false
    /// How many reloads the publish path has actually run. Only a test reads
    /// it, to pin that a burst of publishes is one reload.
    private(set) var publishedReloadCount = 0

    /// One reload per burst of `AppState` publishes, not one per publish. A
    /// rebuild assigns around eight `@Published` properties, each of which
    /// fires `objectWillChange`, and every delivery used to rebuild every
    /// `DashItem` and republish `items`, which re-evaluates the dashboard's
    /// `body` that many times for one change (2026-10-20, the lag after the
    /// merge). `objectWillChange` fires *before* the property is set, but the
    /// sink only enqueues a main-actor task, and the reload runs in a task
    /// enqueued after that, so by then the whole synchronous burst has landed
    /// and the single reload reads the finished state. The flag is cleared before
    /// the reload runs, so a publish that arrives after it (during it, or on
    /// the next turn) is not swallowed: it schedules the next reload. The
    /// wrong version clears the flag after reloading, which drops exactly that
    /// publish and leaves the dashboard one change behind.
    private func scheduleReloadFromRealData() {
        guard !reloadPending else { return }
        reloadPending = true
        Task { @MainActor [weak self] in self?.runScheduledReload() }
    }

    private func runScheduledReload() {
        reloadPending = false
        publishedReloadCount += 1
        reloadFromRealDataIfNeeded()
    }

    private func reloadFromRealDataIfNeeded() {
        guard !usingSampleData else { return }
        reload(preservingEdits: true)
    }

    /// Populate from bundled fixtures. Used by SwiftUI previews and by the in-app
    /// Preview mode (reviewer demo). Real usage reads scraped data via `reload()`.
    func loadSampleData() {
        usingSampleData = true
        items = SampleData.items()
    }

    #if DEBUG
    /// The agent screenshot seam (AppState+AgentDemo.swift): lays the demo's
    /// draft chips and prev's "submitted by you" onto the sample cards.
    func applyDemoAgentState(drafts: [String: AgentDraftDisplay], submittedBy: [String: String]) {
        for i in items.indices {
            if let draft = drafts[items[i].id] { items[i].agentDraft = draft }
            if let name = submittedBy[items[i].id] { items[i].agentSubmittedBy = name }
        }
    }
    #endif

    func reload(preservingEdits: Bool = false) {
        guard let state = appState else { return }

        usingSampleData = false
        let priorByID = preservingEdits
            ? Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            : [:]

        var built: [DashItem] = []

        // The student's edited due dates live on `AppState` (persisted, and read
        // by the widget and ask as well), so they come from there on every
        // rebuild, including the first one after a relaunch. `prior` is only a
        // fallback for an edit `AppState` declines to keep (fixture data), so a
        // session-local edit in preview still survives a republish. It cannot
        // resurrect a cleared edit: `setDue` clears the item's own copy in the
        // same call that clears `AppState`'s.
        //
        // Active pool: everything AppState surfaces as incomplete.
        let active = state.assignments + state.laterAssignments + state.assessments
        let isFixture = state.isUsingFixtureData
        for a in active {
            let prior = priorByID[a.assignmentID]
            built.append(DashItem(assignment: a,
                                  dueOverride: state.editedDueDate(for: a) ?? prior?.dueOverride,
                                  isCompleted: false,
                                  completedAt: nil,
                                  requiresNoSubmission: state.requiresNoSubmission(a),
                                  submitsOnPaper: state.submitsOnPaper(a),
                                  isExternalTool: state.isExternalTool(a),
                                  removal: OwnTaskRemoval.offered(for: a, isUsingFixtureData: isFixture),
                                  fact: state.factDisplay[a.id],
                                  agentDraft: state.agentDraftDisplay(forItemID: a.id),
                                  registrarFinal: state.registrarSitting(
                                      for: a, dueAt: state.editedDueDate(for: a) ?? prior?.dueOverride ?? a.dueAt)))
        }

        // Completed pool: reconstruct from the source feeds, since the grouped
        // arrays exclude completed items. Completion time comes from AppState's
        // persisted map (so completed work survives relaunch); a prior session
        // timestamp is the fallback for the current run.
        //
        // This reads the DEDUPLICATED coursework, not the raw Canvas and
        // Gradescope arrays. Completing a cross-posted item marks *both*
        // underlying ids complete (`markCompleted` follows `linkedID`), so
        // pulling from the raw feeds put the Canvas copy and the Gradescope copy
        // in Done as two separate cards — one tap, two entries.
        let pool = state.mergedCoursework + state.manualAssignments.map { $0.asAssignment() }
        let agentSubmitted = state.agentSubmittedNamesByItemID()
        var seen = Set(active.map { $0.id })
        // Respect the class picker here too, so a hidden course's completed work
        // doesn't linger on the Done tab after the user turned the course off.
        for a in pool where state.isCompleted(a) && !seen.contains(a.id) && state.isCourseSelected(a.course) {
            seen.insert(a.id)
            built.append(DashItem(assignment: a,
                                  dueOverride: state.editedDueDate(for: a) ?? priorByID[a.id]?.dueOverride,
                                  isCompleted: true,
                                  completedAt: state.completedAt(a) ?? priorByID[a.id]?.completedAt,
                                  requiresNoSubmission: state.requiresNoSubmission(a),
                                  submitsOnPaper: state.submitsOnPaper(a),
                                  isExternalTool: state.isExternalTool(a),
                                  canMarkActive: !state.completionIsLockedByCanvas(a),
                                  agentSubmittedBy: agentSubmitted[a.id]))
        }

        items = built
    }

    // MARK: Mutations

    func complete(_ item: DashItem) {
        guard let i = index(of: item) else { return }
        items[i].isCompleted = true
        items[i].completedAt = Date()
        if !usingSampleData { appState?.markCompleted(item.assignment) }
    }

    /// The write half of completing a card, for the swipe to make before its
    /// exit animation: the completion reaches the ledger now (`AppState
    /// .commitCompletion`) and nothing on screen changes, so the card is still
    /// here to animate away. `complete` follows when the animation ends and
    /// finds the write already made. Sample data writes nothing, as for
    /// `complete`.
    func commitCompletion(_ item: DashItem) {
        guard !usingSampleData, index(of: item) != nil else { return }
        appState?.commitCompletion(item.assignment)
    }

    func uncomplete(_ item: DashItem) {
        guard let i = index(of: item) else { return }
        items[i].isCompleted = false
        items[i].completedAt = nil
        if !usingSampleData { appState?.markActive(item.assignment) }
    }

    /// Sets (or, with `nil`, resets) the student's edited due date for a card.
    /// The card is updated at once so the sheet and the sections reflect it in
    /// the same turn; `AppState` keeps the edit (persisted, and visible to the
    /// widget, reminders and ask) and the next `reload` reads it back from
    /// there. Sample data is the exception, as for `complete`: nothing is
    /// written, the edit lives on the card for the session.
    ///
    /// Saving the date a card already has is not an edit: it leaves the card
    /// unedited, which is also what `AppState` stores (nothing) and so what the
    /// card will read after a relaunch.
    func setDue(_ item: DashItem, to date: Date?) {
        guard let i = index(of: item) else { return }
        let edit = (date == items[i].assignment.dueAt) ? nil : date
        items[i].dueOverride = edit
        if !usingSampleData { appState?.setDueDateEdit(edit, for: items[i].assignment) }
    }

    /// Takes the student's own task off the dashboard: deletes a one-off, or
    /// ends a recurring task so nothing more is generated from it. What the card
    /// offered (`item.removal`) decides which; an item that offered nothing, and
    /// anything in sample data, is left alone.
    ///
    /// The card leaves in the same turn rather than on `AppState`'s republish,
    /// which the sink in `bind` delivers on a later run-loop turn: the caller
    /// reschedules reminders from `items` straight after this returns, and they
    /// must not be planned for work that is gone. `AppState` is the record; its
    /// next `reload` confirms what is left. Only unfinished occurrences leave
    /// here, so nothing completed is dropped from view by ending its rule.
    func removeOwnTask(_ item: DashItem) {
        guard !usingSampleData, let state = appState, let removal = item.removal else { return }
        switch removal {
        case .deleteTask(let id):
            state.removeManualAssignment(id: id)
            items.removeAll { $0.id == item.id }
        case .stopRepeating(let taskID):
            state.removeRecurringTask(id: taskID)
            items.removeAll { candidate in
                !candidate.isCompleted
                    && RecurringTask.occurrenceTaskID(fromSourceID: candidate.assignment.sourceID) == taskID
            }
        }
    }

    /// Takes back every fact applied to a card. `AppState` records the verdict
    /// on the facts and rebuilds; the next `reload` reads the card back as it
    /// was. Sample data has no facts, so nothing happens there.
    func undoFacts(_ item: DashItem) {
        guard !usingSampleData, let state = appState, let ids = item.fact?.factIDs, !ids.isEmpty else { return }
        state.rejectFacts(ids)
    }

    private func index(of item: DashItem) -> Int? {
        items.firstIndex { $0.id == item.id }
    }

    // MARK: Derived — active sections

    private var activeItems: [DashItem] { items.filter { !$0.isCompleted } }

    /// "Todo" = overdue (pinned on top) + everything due in the next 48 hours.
    /// Keeping overdue work here prevents unfinished work from disappearing
    /// entirely, while the forward-looking window stays deliberately tight.
    func todoSections(now: Date = Date()) -> [DashSection] {
        timelineSections(
            now: now,
            includeOverdue: true,
            includeLater: false,
            upcomingHorizon: 2 * 86_400,
            // A cancelled item leaves todo and nowhere else: all still lists it
            // with its caveat, and the ledger row is untouched.
            excludingCancelled: true
        )
    }

    /// "All" = strictly future work through the end of the current term (the pool
    /// is already term-capped). Overdue items live only on the This-week tab.
    func allSections(now: Date = Date()) -> [DashSection] {
        timelineSections(
            now: now,
            includeOverdue: false,
            includeLater: true,
            upcomingHorizon: 7 * 86_400,
            // A cancelled item that has gone past its date is in no other
            // view: todo leaves cancelled out, all leaves overdue out, and
            // prev is completed work only. Without this its card, and the
            // `undo` on it, became unreachable the moment the date passed,
            // so a wrong cancel could no longer be taken back. Listed under
            // its own "cancelled" header, still tagged on the card. The wrong
            // fix is letting `all` show every overdue item: overdue work
            // belongs in todo and that would list it twice.
            keepingPastCancelled: true
        )
    }

    private func timelineSections(
        now: Date,
        includeOverdue: Bool,
        includeLater: Bool,
        upcomingHorizon: TimeInterval,
        excludingCancelled: Bool = false,
        keepingPastCancelled: Bool = false
    ) -> [DashSection] {
        var overdue: [DashItem] = []
        var pastCancelled: [DashItem] = []
        var today: [DashItem] = []
        var rest: [DashItem] = []
        var later: [DashItem] = []

        // Section thresholds are independent of the per-card color tiers:
        // overdue / today (<24h) / rest of week (1–7d) / later (8d+).
        for item in activeItems where !(excludingCancelled && item.isFactCancelled) {
            guard let due = item.due else {
                if includeLater { later.append(item) }   // undated → "later" only
                continue
            }
            let s = due.timeIntervalSince(now)
            if s < 0 {
                if includeOverdue { overdue.append(item) }
                else if keepingPastCancelled && item.isFactCancelled { pastCancelled.append(item) }
            } else if s < 86_400 {
                today.append(item)
            } else if s <= upcomingHorizon {
                rest.append(item)
            } else {
                later.append(item)
            }
        }

        // Overdue: most-overdue first. Everything else: soonest first.
        overdue.sort(by: DashItem.isOrderedByDueDate)
        today.sort(by: DashItem.isOrderedByDueDate)
        rest.sort(by: DashItem.isOrderedByDueDate)
        later.sort(by: DashItem.isOrderedByDueDate)
        pastCancelled.sort(by: DashItem.isOrderedByDueDate)

        var sections: [DashSection] = []
        if includeOverdue && !overdue.isEmpty {
            sections.append(.init(id: "overdue", label: "overdue",
                                  labelColor: .v2SpineRed, items: overdue))
        }
        if !today.isEmpty {
            sections.append(.init(id: "today", label: "today",
                                  labelColor: .v2SectionMuted, items: today))
        }
        if !rest.isEmpty {
            sections.append(.init(id: "rest", label: includeLater ? "this week" : "next two days",
                                  labelColor: .v2SectionMuted, items: rest))
        }
        if includeLater && !later.isEmpty {
            sections.append(.init(id: "later", label: "later",
                                  labelColor: .v2SectionMuted, items: later))
        }
        if !pastCancelled.isEmpty {
            sections.append(.init(id: "cancelled", label: "cancelled",
                                  labelColor: .v2SectionMuted, items: pastCancelled))
        }
        return sections
    }

    // MARK: Derived — done sections

    /// Done tab: everything finished this week up top, then (on scroll) everything
    /// finished earlier this semester. Placement uses the persisted completion
    /// time, falling back to the due date for items completed before timestamps
    /// were tracked — so completed work is never dropped.
    func doneSections(now: Date = Date()) -> [DashSection] {
        let completed = items.filter { $0.isCompleted }
        let cal = Calendar.current
        let semesterStart = Term(date: now).startDate()

        func placed(_ item: DashItem) -> Date? { item.completedAt ?? item.due }
        let newestFirst: (DashItem, DashItem) -> Bool = { lhs, rhs in
            let lhsDate = placed(lhs) ?? .distantPast
            let rhsDate = placed(rhs) ?? .distantPast
            return lhsDate == rhsDate ? lhs.id < rhs.id : lhsDate > rhsDate
        }

        let thisWeek = completed
            .filter { placed($0).map { isSameWeek($0, now, cal) } ?? false }
            .sorted(by: newestFirst)

        let thisWeekIDs = Set(thisWeek.map(\.id))
        let semester = completed
            .filter { !thisWeekIDs.contains($0.id) }
            // Keep the current term (plus any item whose date we can't place, so
            // it still shows) and drop older leftovers.
            .filter { item in placed(item).map { $0 >= semesterStart } ?? true }
            .sorted(by: newestFirst)

        // Weekday for this week ("Mon"); month/day for older items ("Apr 3").
        let weekdayLabel: (DashItem) -> String? = { item in
            placed(item).map { Self.string($0, "EEE") }
        }
        let dateLabel: (DashItem) -> String? = { item in
            placed(item).map { Self.string($0, "MMM d") }
        }

        var sections: [DashSection] = []
        if !thisWeek.isEmpty {
            sections.append(.init(id: "doneWeek", label: "this week",
                                  labelColor: .v2SectionMuted, items: thisWeek,
                                  dayLabel: weekdayLabel))
        }
        if !semester.isEmpty {
            sections.append(.init(id: "doneSemester", label: "earlier this semester",
                                  labelColor: .v2SectionMuted, items: semester,
                                  dayLabel: dateLabel))
        }
        return sections
    }

    /// Keyed by format string rather than one cache per caller, since this is
    /// called with a handful of distinct patterns ("EEE", "MMM d", ...).
    /// `DashboardViewModel` is `@MainActor`, so static members are too — this
    /// dictionary is only ever touched from one thread, same reasoning as
    /// `ContentView`'s cached header formatters.
    private static var formatterCache: [String: DateFormatter] = [:]

    private static func string(_ date: Date, _ format: String) -> String {
        let f: DateFormatter
        if let cached = formatterCache[format] {
            f = cached
        } else {
            f = DateFormatter()
            f.dateFormat = format
            formatterCache[format] = f
        }
        f.timeZone = .current
        return f.string(from: date)
    }

    // MARK: Derived — weekly progress ring

    /// (completed this week, total this week). Overdue items are excluded from
    /// "this week" — the ring reflects the planned weekly load, not arrears.
    func weeklyProgress(now: Date = Date()) -> (done: Int, total: Int) {
        let cal = Calendar.current
        let weekEnd = now.addingTimeInterval(7 * 86_400)

        // Only items with a real completion timestamp in this week count. (Don't
        // fall back to `now`: source-`submitted` items — e.g. Gradescope — carry
        // no timestamp and would otherwise inflate the ring to the whole term's
        // submitted work, every week.)
        let doneThisWeek = items.filter {
            guard $0.isCompleted, let completedAt = $0.completedAt else { return false }
            return isSameWeek(completedAt, now, cal)
        }.count

        let dueThisWeek = items.filter {
            guard !$0.isCompleted, !$0.isFactCancelled, let d = $0.due else { return false }
            return d >= now && d <= weekEnd
        }.count

        return (doneThisWeek, doneThisWeek + dueThisWeek)
    }

    // MARK: Date helpers

    private func isSameWeek(_ a: Date, _ b: Date, _ cal: Calendar) -> Bool {
        cal.isDate(a, equalTo: b, toGranularity: .weekOfYear)
    }
}

private extension Assignment {
    var assignmentID: String { id }
}
