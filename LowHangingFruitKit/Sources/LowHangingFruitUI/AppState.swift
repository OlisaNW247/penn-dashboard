import Combine
import Foundation
import SwiftUI
import WebKit
import LowHangingFruitKit
import os
#if canImport(WidgetKit)
import WidgetKit
#endif

/// The app's Light/Dark appearance setting (Settings → Appearance). Default
/// is `.light`, matching the original fixed warm-greige palette exactly, so
/// existing users see zero visual change until they opt in.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .light: return "light"
        case .dark:  return "dark"
        }
    }

    var colorScheme: ColorScheme {
        switch self {
        case .light: return .light
        case .dark:  return .dark
        }
    }
}

/// Per-course tally of `canvasItems` kinds, for the diagnostics-only feed
/// histogram (`AppState.courseIntelDiagnosticLines`). Counts and kinds only —
/// never a title, so it stays inside the same privacy budget as the rest of
/// the diagnostics report.
private struct CourseFeedKindTally {
    var assignment = 0
    var quiz = 0
    var event = 0
    var other = 0
    var undated = 0
}

@MainActor
final class AppState: ObservableObject {
    enum OnboardingDestination: Equatable {
        case full
        case canvas
        case gradescope
    }

    @Published var canvasItems: [Assignment] = []
    @Published var gradescopeItems: [Assignment] = []
    /// Readings imported from a probed (silent) course's Modules page via
    /// `CanvasModulesClient`. Import is now automatic for any course whose
    /// probe finds readings — the one-ask consent popup this used to wait on
    /// was removed 2026-08-27 (docs/decisions.md); only an explicit
    /// `.exclude` decision (Settings' "Courses & content" toggle) stops it,
    /// via `shouldAutoImportReadings(for:)`. Kept separate
    /// from `canvasItems` because these never came through the ICS feed —
    /// `refreshCourseIntel` is what fills it, ledger-backed through
    /// `AssignmentStore.upsert` (not `reconcile`): reconcile partitions by
    /// source and retires every row the fetch did not mention, which would
    /// retire the structured sources' rows (`AppState+StructuredSources`) each
    /// time a different fetch ran. Read-only outside this file, except through
    /// `replaceModuleReadingItems`; `rebuildDashboardItems` folds it into the
    /// Canvas pool it filters.
    @Published private(set) var moduleReadingItems: [Assignment] = []

    /// The one write door for the structured-sources extension, which cannot
    /// reach the `private(set)` setter from another file.
    func replaceModuleReadingItems(_ items: [Assignment]) {
        moduleReadingItems = items
    }
    /// Assignments `syncAnnouncements()` extracted from Canvas course
    /// announcement text (`.canvasAnnouncement` ledger rows), read back the
    /// same way `moduleReadingItems` is: a snapshot from the ledger, not a
    /// live view, refreshed after each announcement sync's `upsert`. Kept
    /// separate from `canvasItems` for the identical reason `moduleReadingItems`
    /// is — these never came through the ICS feed either — and folded into
    /// `canvasPool` in `rebuildDashboardItems` alongside it so an
    /// announcement-derived task actually reaches the dashboard buckets
    /// instead of sitting in the ledger unseen.
    @Published private(set) var announcementItems: [Assignment] = []
    /// Every currently relevant extracted announcement mention (Canvas, Ed
    /// and the syllabus's exams), including dashboard candidates and copies
    /// suppressed by structured coursework. Unfinished and in a class that is
    /// still selected, but not yet narrowed to what is still ahead: the
    /// megaphone sheet reads `announcementFoundItems(now:)`, which drops what
    /// is hidden by the dashboard's rule (`isHiddenAnnouncementTask`) and
    /// collapses second copies.
    @Published private(set) var announcementPageItems: [Assignment] = []
    /// The ids of the finds in `announcementItems` whose real Canvas twin is
    /// finished (`announcementFindsWithFinishedTwin`), as of the last rebuild.
    /// The page leaves these finds out, and the sheet's announcements list
    /// reads the set to tell a post whose every find is done from one with
    /// work still open (`announcementFindStates`) without matching titles a
    /// second time. Not `@Published`: it changes only inside a rebuild, which
    /// also reassigns `announcementPageItems`.
    var announcementFindsWithFinishedTwinIDs: Set<String> = []
    /// The relevance judgment of each post that has one, keyed by
    /// `AnnouncementReadState.key(for:)` (`AppState+AnnouncementLog.swift`
    /// writes it; the sheet's list reads it). A mirror of
    /// `AnnouncementRelevanceStore`, so a read does not decode JSON.
    @Published var announcementRelevance: [String: AnnouncementRelevance] = [:]
    /// The announcement log as stored: every Canvas announcement logged in
    /// the last 60 days (plus the Ed rows) for a class that is still
    /// selected, newest first. Plain announcements, not extracted tasks; the
    /// finds above are the tasks. The megaphone sheet lists all of it since
    /// 2026-11-07 (`announcementSheetRecords(now:)`), sorted into todo and
    /// prev by `announcementSheetSplit`. Backed by `AnnouncementLogStore` and
    /// maintained by `AppState+AnnouncementLog.swift`, whose methods write
    /// these, so (like `courseKnowledge`) they are internal rather than
    /// `private(set)`: `private` is file-scoped.
    @Published var announcementRecordsOnPage: [AnnouncementRecord] = []
    /// Ids the student has already seen in the megaphone sheet (finds and
    /// records both; see `AnnouncementReadState`). Mirrors the persisted set.
    @Published var announcementSeenIDs: Set<String> = []
    /// The megaphone's badge, stored. It used to be computed on every read,
    /// and the dashboard's `body` reads it two to four times per evaluation
    /// (and `body` re-evaluates on every `objectWillChange`): each read ran
    /// the found list (a ledger fetch for post dates, the exam and duplicate
    /// checks, an all-pairs pass that parses a course code per pair) and the
    /// sheet's record list, so a single rebuild's burst of publishes did that
    /// work dozens of times on the main thread (2026-10-20, the lag after the
    /// merge). It is now recomputed only where an input moves
    /// (`refreshAnnouncementBadge`, called at the end of a rebuild, after the
    /// Ed and page lists change, after the seen set is written, and from the
    /// dashboard's periodic refresh so the 7-day window and "not past yet"
    /// advance while the app sits open). `announcementBadgeCount(now:)` stays
    /// the pure computation. The wrong version is a cache keyed on a clock
    /// read in `body`, which still computes once per publish.
    /// Internal rather than `private(set)`, like its neighbours: `private` is
    /// file-scoped and the writer lives in `AppState+AnnouncementLog.swift`.
    /// Read `unreadAnnouncementCount`; write only through `refreshAnnouncementBadge`.
    @Published var announcementBadge: Int = 0
    /// Every stored record, before the class-selection filter.
    var announcementLogRecords: [AnnouncementRecord] = []
    /// Ed Discussion announcements and pinned posts, derived from
    /// `courseKnowledge` and merged into the list at display time. Never
    /// written to the log file. Kept current by `announcementKnowledgeSubscription`.
    var edAnnouncementRecords: [AnnouncementRecord] = []
    /// Watches `courseKnowledge` so the list follows a knowledge sync without
    /// the sync knowing the list exists (`AppState+AnnouncementLog.swift`).
    var announcementKnowledgeSubscription: AnyCancellable?
    /// The announcement log's file and read state. Nil under the test runner
    /// unless a test opted in with `enableAnnouncementLogForTesting`: an
    /// `AppState` that is nil here records nothing, so it can neither touch
    /// the real Application Support file nor write the seen-ids key that
    /// every concurrently running suite shares. Same shape as
    /// `signupBacklogStore`.
    var announcementLog: AnnouncementLogContext? =
        SharedDefaults.isTestRunner ? nil : AnnouncementLogContext.live()
    /// Per-instance test seams for `syncAnnouncements()`, memory-only: a
    /// stand-in for the Canvas fetch, and a stand-in for the extractor choice
    /// (which would otherwise be the heuristic, or the backend). Both nil in
    /// the shipping app.
    var announcementFetchForTesting: AnnouncementFetch?
    var announcementExtractorForTesting: (@MainActor (CanvasAnnouncement) -> any AnnouncementAssignmentExtractor)?
    /// Tasks found in announcements whose wording reads as information rather
    /// than something to do ("grades posted"), kept off the dashboard and
    /// listed only in the megaphone. These remain ledger-backed through
    /// `announcementItems`; this is only the current, de-duplicated view.
    /// (Preparation tasks used to land here too; since 2026-10-18 they are
    /// cards like any other task, see `announcementDashboardPlacement`.)
    @Published private(set) var announcementFinds: [Assignment] = []
    /// The live run of the Ed task pass (`AppState+EdAnnouncementTasks.swift`)
    /// and whether the course knowledge changed again while it ran. Stored
    /// here because an extension cannot add stored properties.
    var edTaskPassTask: Task<Void, Never>?
    var edTaskPassNeedsRerun = false
    /// How many calls made only for a relevance judgment (an Ed staff post, a
    /// judgment backfill) this install may still send to an extractor today
    /// (`RelevanceReadBudget`: a UTC-day cap, because the quota is shared with
    /// ask). Persisted in `UserDefaults.lhf` in the app, memory-only under the
    /// test runner; a test that wants to see the stored form assigns a budget
    /// over a scratch suite.
    var relevanceReadBudget = RelevanceReadBudget(defaults: SharedDefaults.isTestRunner ? nil : .lhf)
    /// Whether this install has ever seen the server return a relevance
    /// judgment, and the backfill's memory of posts it has asked about
    /// (`AppState+RelevanceBackfill.swift`). Same shape as the budget: the
    /// preferences tier in the app, memory-only under the test runner, a
    /// scratch suite for a test that wants the stored form.
    var serverJudgesRelevance = ServerJudgesRelevance(defaults: SharedDefaults.isTestRunner ? nil : .lhf)
    var relevanceBackfillLedger = RelevanceBackfillLedger(defaults: SharedDefaults.isTestRunner ? nil : .lhf)
    /// Watches `courseKnowledge` for new Ed posts to read tasks from. Separate
    /// from `announcementKnowledgeSubscription`, which only refreshes the
    /// megaphone's list.
    var edTaskKnowledgeSubscription: AnyCancellable?
    /// The same three for the syllabus-exam pass
    /// (`AppState+SyllabusExams.swift`). Its own, not the Ed ones: that pass is
    /// switched by `FeatureFlags.edDiscussion` and this one must not be.
    var syllabusExamPassTask: Task<Void, Never>?
    var syllabusExamPassNeedsRerun = false
    var syllabusExamKnowledgeSubscription: AnyCancellable?
    /// Test seam: runs on the main actor after the syllabus pass has read the
    /// material and before it looks the classes up again to decide what to
    /// write, which is the one moment "Canvas was disconnected during the read"
    /// can be staged. Nil in the shipping app.
    var syllabusExamComputedHookForTesting: (@MainActor () -> Void)?
    /// Canvas ∪ Gradescope with cross-posted pairs collapsed — the same pool the
    /// incomplete buckets below are filtered out of, but kept whole so callers
    /// that need completed work (the Done tab) see one item per assignment
    /// instead of the two raw feed entries a merge hid.
    @Published private(set) var mergedCoursework: [Assignment] = []
    @Published var assignments: [Assignment] = []
    @Published var laterAssignments: [Assignment] = []
    /// Overdue Canvas items `rebuildDashboardItems` is deliberately withholding
    /// from `assignments`/`laterAssignments`/`assessments` because their
    /// course has never — not this launch, not on this device, ever — had a
    /// submission answer from Canvas. See `isCanvasSubmissionVerified` for the
    /// full rule and `docs/persistence-explained.md`-adjacent reasoning on
    /// `rebuildDashboardItems` for why a first-launch dashboard would
    /// otherwise be a page of guessed debts.
    @Published private(set) var awaitingCanvasCheck: [Assignment] = []
    @Published var assessments: [Assignment] = []
    @Published var recurringTasks: [RecurringTask] = []
    @Published private(set) var manualAssignments: [ManualAssignment] = []
    @Published var canvasRequirementSuggestions: [CanvasRequirementSuggestion] = []
    @Published var isLoading = false
    @Published var isCanvasDiscoveryLoading = false
    @Published var isGradescopeLoading = false
    @Published var error: String?
    @Published var syncNotice: String?
    @Published var lastSync: Date?
    @Published var lastGradescopeSync: Date?

    @Published private(set) var canvasICSURL: String
    /// The Canvas installation every cookie-authenticated request and link is
    /// rooted at. Existing installs migrate to Penn; new users choose this on
    /// the first setup screen before any login WebView is created.
    @Published private(set) var canvasInstallation: CanvasInstallation
    @Published private(set) var hasChosenCanvasInstallation: Bool
    /// Everything the user has ticked off. **Derived, not persisted** — this is
    /// a read model rebuilt from the ledger's rows (`AssignmentStore
    /// .completionRecord()`) after every mutation and at launch. It used to be
    /// written to UserDefaults *as well as* onto the ledger, which meant two
    /// records of the same fact that could disagree; the ledger is now the only
    /// one, and it's the one that survives a reinstall.
    @Published private(set) var completedAssignmentIDs: Set<String> = []
    /// When each completed item was marked done, for the ids where that's known.
    /// Derived from the ledger alongside `completedAssignmentIDs`.
    ///
    /// An id can be completed with no entry here: completions carried over from
    /// builds that predate timestamps know *that* but not *when*. The Done view
    /// falls back to the due date to place those, and the weekly ring skips
    /// them — so the absence is load-bearing, not a gap to paper over.
    @Published private(set) var completionDates: [String: Date] = [:]
    /// Which ledger ids each dashboard card stands in for, `[survivor id:
    /// hidden ids]`, as the most recent `rebuildDashboardItems` found them in
    /// its collapse passes (`carryCompletion` records every pair it is shown,
    /// ticked or not). `markActive` clears the whole set so an un-tick is not
    /// undone by the next rebuild carrying a hidden twin's old completion back
    /// onto the card. Derived, rebuilt from nothing on every rebuild, never
    /// persisted. See `CompletionTwins`.
    private var completionTwins: [String: Set<String>] = [:]
    /// The carries `carryCompletion` has already made (`CompletionTwins
    /// .carryKey`), so one tick on a hidden twin lands on its card once. In
    /// memory only: the twin's own completion is cleared in the ledger by
    /// `markActive`, so after a relaunch there is nothing left to carry, and a
    /// persisted record would only have to be pruned.
    private var carriedCompletions: Set<String> = []

    /// Re-plans reminders and alarms from what the dashboard now shows.
    /// `ContentView` wires it (next to `NotificationScheduler.liveItems`),
    /// because the scheduler and the dashboard's items belong to the view
    /// layer and `AppState` stays free of notification plumbing. Nil while no
    /// dashboard is mounted, which is also when there is nothing to re-plan
    /// from. `disconnectCanvas` runs it (`replanRemindersAfterDisconnect`).
    var reminderReplanner: (@MainActor () async -> Void)?

    /// Takes back the reminders, buzzes and Sweeper alarm of work a source has
    /// just confirmed submitted, at the moment of observation rather than at
    /// the next full re-plan. Wired where `reminderReplanner` is (`ContentView`
    /// and `LHFBackgroundRefresh.run()`), for the same reason: the scheduler
    /// and the dashboard's items belong to the view layer. It receives ids
    /// that may be ledger ids, a twin's `linkedID` or Canvas assignment ids;
    /// `SubmissionObservation.cancellations` matches all three. Nil while no
    /// dashboard is mounted. Never completes anything.
    var submissionCanceller: (@MainActor (Set<String>, WakeSource) async -> Void)?

    /// The one door the three observation points use (the grades fetch, the
    /// structured sources and Gradescope, plus the last-hour poll). The
    /// callers are synchronous, so the cancel is fired in a main-actor `Task`:
    /// the cancel is a few removals and an AlarmKit call that must not hold up
    /// a sync, and its ordering against a re-plan is the scheduler's
    /// serializer's job, not the caller's. Empty sets and fixture data do
    /// nothing.
    func noteSubmittedIDs(_ ids: Set<String>, source: WakeSource) {
        guard !ids.isEmpty, !isUsingFixtureData, let canceller = submissionCanceller else { return }
        Task { @MainActor in await canceller(ids, source) }
    }
    private var pendingReminderReplan: Task<Void, Never>?

    /// Assignments whose completion `commitCompletion` has already written to
    /// the ledger, waiting for the swipe's exit animation to finish and
    /// `markCompleted` to run. Not published: nothing on screen changes at the
    /// commit, and a publish would reload the dashboard and take the card off
    /// the list before its animation.
    private var committedCompletionIDs: Set<String> = []
    /// Canvas assignment ids the grades fetch reports as submitted (see
    /// `AssignmentSubmissionInfo.indicatesSubmitted`). DERIVED state, recomputed
    /// from grade snapshots on every refresh, so a Canvas correction (a
    /// retracted submission) self-heals on the next sync instead of sticking.
    /// It is seeded at init from the ledger (`store.submittedCanvasAssignmentIDs()`,
    /// which reads each row's `canvasSubmitted` flag) and `applySubmissionState`
    /// writes that flag back on every refresh, so it survives a relaunch until
    /// the next successful refresh overwrites it. Consulted by `isCompleted` to
    /// auto-file submitted work under Done.
    @Published private(set) var submittedCanvasAssignmentIDs: Set<String> = []

    /// Row id (`Assignment.id`) → Canvas assignment id, for rows whose own
    /// `Assignment.canvasAssignmentID` can't be derived structurally (a
    /// `.canvasModules` row whose module item carried no `/assignments/<id>`
    /// url) but that `SubmissionMatcher.fallbackCanvasAssignmentIDs` could
    /// still resolve by title/due-date against Grade Watcher's own listing of
    /// the course's assignments. In-memory only — there is nowhere durable
    /// for it to live that would outlast a relaunch usefully, since a
    /// relaunch re-fetches grades anyway — and **merged, not replaced**, on
    /// every `updateSubmissionState()`, into whatever the previous refresh
    /// resolved: `SubmissionMatcher` only ever answers
    /// for courses THIS refresh actually fetched grades for
    /// (`gradeItemsByCourse`), so a course a partial or deselected refresh
    /// didn't reach would otherwise have its last-known resolution wiped out
    /// from under `isCompleted`, bouncing an already-recognized module
    /// reading back onto the dashboard as unsubmitted. `isCompleted` reads
    /// this after `Assignment.canvasAssignmentID` finds nothing of its own.
    private(set) var resolvedCanvasAssignmentIDs: [String: String] = [:]

    /// Canvas assignment ids Grade Watcher has told us require no online
    /// submission (`GradeItem.requiresNoSubmission` — `submission_types` of
    /// on_paper/none/not_graded), cached across refreshes and **persisted
    /// directly in `UserDefaults.lhf`** under `noSubmissionCanvasAssignmentIDsKey`
    /// — unlike `submittedCanvasAssignmentIDs` just above, whose durability
    /// comes from the SwiftData ledger (`store.submittedCanvasAssignmentIDs()`,
    /// `applySubmissionState`) rather than a raw defaults key of its own. Grade
    /// snapshots themselves stay in-memory-only, refreshed live on every sync;
    /// this cache exists because "does this assignment even take a
    /// submission" is a much slower-moving fact than "was it actually turned
    /// in" (a professor changing submission type mid-semester is rare, a
    /// submission's status changes constantly), and the dashboard card's
    /// caveat needs to render correctly on the very first frame of a cold
    /// launch, before any grade refresh has run — an unpersisted cache would
    /// show the caveat on nothing until Grade Watcher finished its first
    /// fetch of the session. `UserDefaults.lhf` rather than the ledger
    /// because this is a re-derivable observation cache, not the student's
    /// own record of anything (see `docs/decisions.md`'s 2026-08-27 entry).
    ///
    /// Updated self-healingly by `updateSubmissionState` via
    /// `Self.updatedNoSubmissionIDs`: every item a refresh actually observes
    /// either enters or leaves the set depending on its current
    /// `requiresNoSubmission`, and ids from a course this refresh never
    /// touched are left exactly as they were — the same "merge, don't
    /// replace" reasoning `submittedCanvasAssignmentIDs` uses for courses a
    /// partial refresh didn't cover. Read through `requiresNoSubmission(_:)`.
    @Published private(set) var noSubmissionCanvasAssignmentIDs: Set<String> = []

    /// The subset of `noSubmissionCanvasAssignmentIDs` Canvas says is handed
    /// in on paper (`GradeItem.submitsOnPaper`), persisted beside it under
    /// `onPaperCanvasAssignmentIDsKey` and updated by the same per-item rule.
    /// It decides one word only: a no-submission card says "in class" when
    /// its id is here and "off canvas" otherwise (`NothingToSubmitLabel`).
    /// Reminders, the Sweeper and auto-filing still read the wider set, so a
    /// student who submits Project 2 on a git server keeps every rule that
    /// "nothing to submit on Canvas" already had. A separate set rather than
    /// a map of submission types, so the existing key and its readers stay
    /// byte for byte; until the first grade refresh after the update the set
    /// is empty and such a card reads "off canvas" (or "in class" when its
    /// title names a quiz or exam), which the launch refresh corrects.
    @Published private(set) var onPaperCanvasAssignmentIDs: Set<String> = []

    /// Canvas assignments whose only submission type is an external tool
    /// (`GradeItem.isExternalToolOnly`), persisted under
    /// `externalToolCanvasAssignmentIDsKey` and updated by the same per-item
    /// rule as the sets above. The Sweeper reads it: such work can never be
    /// confirmed submitted, so it gets the three buzzes, not an alarm.
    @Published private(set) var externalToolCanvasAssignmentIDs: Set<String> = []

    /// Canvas assignment ids Grade Watcher has seen launch McGraw Hill
    /// Connect or ALEKS (`GradeItem.externalToolHost`, recognised by
    /// `McGrawHillTool`), cached and persisted exactly as
    /// `noSubmissionCanvasAssignmentIDs` just above is, for the same reason:
    /// the enrichment pass (`McGrawHillEnricher`) matches McGraw Hill items
    /// only to these rows, so a Connect "Homework 3" can never mark an
    /// unrelated Canvas "Homework 3" done. Updated per item by
    /// `Self.updatedMcGrawHillToolIDs`; cleared with the Canvas session.
    /// Device-local, never mirrored to iCloud, never sent anywhere.
    @Published private(set) var mcgrawHillToolCanvasAssignmentIDs: Set<String> = []

    /// Settings → "ai assist". Default
    /// **true**, absent-key-means-on, same idiom as
    /// on: it runs under LHF's own
    /// OpenRouter key (`BackendAnnouncementExtractor`, `PROTOCOL.md`'s
    /// `extract-announcement`), costs a fraction of a cent per call, and is
    /// the more accurate of the two backends at telling a real deadline
    /// apart from an informational post — exactly the class of mistake this
    /// feature's original bug was. `HeuristicAnnouncementExtractor
    /// .mightContainTask` is the spend control that keeps this from being
    /// a per-announcement bill regardless: it's a cheap, deliberately
    /// generous on-device gate (any student-directed verb OR any deadline
    /// cue, anywhere in the text) run before this toggle is even consulted,
    /// so the model only ever sees announcements that could plausibly carry
    /// a task. Only shows in Settings at all when `BackendServices.client`
    /// is configured, since there's nowhere for the request to go otherwise
    /// — with no backend, or with this off, the free on-device heuristic
    /// backend (`HeuristicAnnouncementExtractor`) runs instead, exactly as
    /// it always has.
    /// Legacy compatibility preference. Announcement syncing intentionally no
    /// longer consults this value: all announcements are collected for the
    /// announcements page, while each course's dashboard promotion is
    /// controlled by `CoursePreferences.announcementAssignmentsOnDashboard`.
    @Published private(set) var announcementWatcherEnabled: Bool
    @Published private(set) var announcementAIEnabled: Bool
    /// Announcement ids `syncAnnouncements()` has already run through an
    /// extractor, successfully or with zero results — never re-parsed. This
    /// is a one-way ratchet by design: on the heuristic path a re-parse would
    /// just be wasted work, but on the AI path a re-parse is a re-bill, and
    /// this set doesn't know at read time which backend produced (or will
    /// produce) the result, so it has to be conservative for the more
    /// expensive case. Seeded here at init, like
    /// `noSubmissionCanvasAssignmentIDs` above, rather than left at `= []`,
    /// so a relaunch doesn't forget every announcement already seen and
    /// re-extract (and, on the AI path, re-bill) the student's whole
    /// announcement history on the next sync.
    @Published private(set) var processedAnnouncementIDs: Set<String> = []

    /// Ledger ids a semester rollover has filed away. **Derived, not
    /// persisted** — rebuilt from the ledger's rows exactly as
    /// `completedAssignmentIDs` is, because the rows are the record and a second
    /// copy is a second thing that can disagree with it.
    ///
    /// This is what keeps archived work off the dashboard. It is deliberately
    /// *not* applied to `mergedCoursework`, which is what the Done tab reads —
    /// archiving is not deletion, and finished work from an archived semester
    /// stays in the student's own history.
    @Published private(set) var archivedAssignmentIDs: Set<String> = []

    /// Terms holding at least one archived row, newest first. Feeds
    /// `withinTermCap`'s past bound, so a leftover from an archived semester
    /// that never made it onto a row — a recurring occurrence, say — is caught
    /// by its term or its due date instead.
    @Published private(set) var archivedTerms: [Term] = []

    /// The rollover the app is currently prepared to offer, or nil when there is
    /// no term boundary to ask about — which is the state for eleven months of
    /// the year, and the reason `ProfileSemesterSection` can sit at the top of
    /// Profile without costing anything.
    @Published private(set) var rolloverOffer: SemesterRollover.Offer?

    /// The sign-up backlog's persisted decision and switch (see
    /// `SignupBacklog`). Nil under the test runner unless a test constructed
    /// this `AppState` with `signupBacklogDefaults:` (a scratch suite): an
    /// `AppState` that is nil here takes no decision and hides nothing, which is
    /// what keeps every existing suite's expectations (they feed 45-to-90-day-old
    /// fixtures into a fresh ledger) and the shared-defaults domain untouched.
    /// Assigned once, in `init`, before anything reads it.
    private var signupBacklogStore: SignupBacklogStore? =
        SharedDefaults.isTestRunner ? nil : SignupBacklogStore(defaults: .lhf)

    /// Test-only stand-in for the two persisted flags the first-launch clause
    /// reads (`hasCompletedOnboarding`, `isPreviewMode`), so a test can be "a
    /// phone that had finished onboarding when this build installed" or "a phone
    /// in preview mode" without writing either flag to the shared domain. Nil in
    /// production, where the real properties are read. See
    /// `recordSignupBacklogForExistingInstallIfNeeded`.
    private var signupBacklogPersistedFlagsOverride: (complete: Bool, inPreview: Bool)?

    /// Set for the life of this process when the launch-time check for an
    /// existing install could not read the ledger (`AssignmentStore.holdsFeedRows`
    /// answered nil). While set, placement 2 takes no decision either.
    ///
    /// The check stays undecided on a failed read, which is right, but
    /// "undecided" is also exactly what placement 2 reads as "a student who has
    /// not synced yet" and records a sign-up for when their first feed items
    /// arrive. A ledger that was only briefly unreadable (protected data not yet
    /// available, a locked store) would then be taken for a new student the
    /// moment it could be read again, and everything of theirs older than a week
    /// hidden. In memory only: the next launch asks the question again against
    /// a ledger it can read, and decides properly.
    private var signupBacklogDecisionDeferred = false

    /// How many otherwise-visible unfinished items the sign-up rule withholds
    /// from the dashboard (or would, while `signupBacklogRevealed`). Zero for an
    /// existing install and for anyone before their first sync. Drives the
    /// quiet line at the foot of the prev tab; recomputed on every rebuild.
    @Published private(set) var signupBacklogHiddenCount = 0

    /// The student's "show older assignments from before you joined" switch.
    /// Mirrors `SignupBacklogStore.isRevealed`, which is its persisted copy.
    @Published private(set) var signupBacklogRevealed = false

    /// The due dates the student has edited by hand, `[assignment id: Date]`:
    /// the one place an edit lives, so the dashboard card, reminders, the widget
    /// snapshot and the on-device ask pool all read the same date (the document
    /// ask sends to the backend deliberately does not; see
    /// `assistantContextDocument()`). Written only
    /// through `setDueDateEdit` and `pruneDueDateEdits` (`AppState+DueDateEdits
    /// .swift`, where the rules are); internal rather than `private(set)`
    /// because `private` is file-scoped and those live in that extension.
    ///
    /// Every change is pushed to the ledger (`AssignmentStore.editedDueDates`),
    /// because the aging rule has to know which rows the student moved ahead
    /// (hardening plan B3). `init` also pushes the loaded copy by name, before
    /// the ledger is first read, so that ordering does not rest on whether a
    /// property observer fires inside an initializer.
    @Published var dueDateEdits: [String: Date] = [:] {
        didSet { assignmentStore?.editedDueDates = dueDateEdits }
    }

    /// The edits' persisted copy (`DueDateEditStore`). Nil under the test runner
    /// unless a test constructed this `AppState` with `dueDateEditsDefaults:` (a
    /// scratch suite): an `AppState` that is nil here reads nothing and writes
    /// nothing, keeps its edits in memory only, and so can neither pick up
    /// another suite's edits nor leak its own into every concurrently running
    /// `AppState.init`. Same shape as `signupBacklogStore`.
    var dueDateEditStore: DueDateEditStore? =
        SharedDefaults.isTestRunner ? nil : DueDateEditStore(defaults: .lhf)

    // What Canvas's structured endpoints told us (`AppState+StructuredSources.swift`).
    // Stored here because an extension cannot hold stored properties. All three
    // are sets/maps of LEDGER ids, persisted in `structuredDefaults` (nil under
    // the test runner unless a test hands it a scratch suite, the same shape as
    // `dueDateEditStore`, so no concurrently running suite's `AppState.init`
    // can read another suite's seed).
    /// Rows Canvas says are done (planner tick, module requirement). Additive:
    /// nothing in here is ever removed by a later run.
    var structuredCompletedItemIDs: Set<String> = []
    /// Ids in `structuredCompletedItemIDs` the student has marked active
    /// again. `isCompleted` ignores a structured completion for these, so an
    /// un-tick lasts; the entry leaves when the student completes the item
    /// themselves or when Canvas stops reporting it done
    /// (`AppState+StructuredSources`). Persisted as `structuredCompletionOverridesV1`.
    var structuredCompletionOverrides: Set<String> = []
    /// Rows the student dismissed in Canvas's Planner. Hidden from todo and all,
    /// never deleted from the ledger.
    var structuredDismissedItemIDs: Set<String> = []
    /// `all_dates` section overrides, ledger id to the date Canvas says applies
    /// to this student. Read under the student's own edit, never over it.
    var structuredDueOverrides: [String: Date] = [:]
    var structuredDefaults: UserDefaults? = SharedDefaults.isTestRunner ? nil : .lhf
    /// Test seams: a canned fetch result and the course list to read it with.
    var structuredSourcesRunForTesting: CanvasStructuredSourcesClient.RunResult?
    var structuredSourcesCoursesForTesting: [CourseSummary]?
    /// Test seam for the last-hour planner read (`fetchPlannerWindowForPoll`).
    /// Where the Sweeper's counts are kept (`SweeperCounts`); a test points it
    /// at a scratch suite so it never writes the shared defaults domain.
    var sweeperCountsDefaults: UserDefaults = .lhf
    var plannerWindowFetchForTesting: (@Sendable (Date, Date) async -> PlannerWindowResult)?
    /// The server wake's memory (`AppState+SweeperWake.swift`): the device
    /// token (also in `UserDefaults.lhf`, so a cold launch has it), the hash of
    /// the last list the server was sent and when. Memory only, so a relaunch
    /// sends once, which is what a server that lost the row needs.
    var sweeperWakeToken: String?
    var isSweeperWakeRunning = false
    var lastSweeperWakePlanHash: String?
    var lastSweeperWakeSentAt: Date?
    /// Where the wake's flags live; a test points it at a scratch suite.
    var sweeperWakeDefaults: UserDefaults = .lhf
    /// Test seam for the two `sweeper-wake` calls.
    var sweeperWakeTransportForTesting: SweeperWakeTransport?
    /// Test seam: stands in for `canUseSweeperWake`'s install facts.
    var sweeperWakeAvailabilityForTesting: Bool?
    /// What the latest planner window read said, for the poller's back-off
    /// (rate limit, the bucket's remaining requests). Memory only.
    var lastPlannerWindowResult: PlannerWindowResult?

    // Facts the server read out of pooled course posts (`AppState+AppliedFacts.swift`).
    // Stored here because an extension cannot hold stored properties. Nil under
    // the test runner unless a test hands in its own (in-memory) store and
    // scratch defaults, the same shape as `dueDateEditStore`, so no concurrently
    // running suite's `AppState.init` opens a store or reads another suite's cursor.
    /// The phone's copy of the facts, with the student's verdict on each.
    var appliedFactStore: AppliedFactStore? =
        SharedDefaults.isTestRunner ? nil : AppliedFactStore.makeDefault() {
        didSet { appliedFactsCache = nil; factsLastEffects = nil }
    }

    // Degree progress (`AppState+Degree.swift`); stored here because an
    // extension cannot hold stored properties. The store is a scratch
    // directory under the test runner so a test's `clearDegreeData()` can
    // never delete a developer's real `degree-audit.json`.
    @Published var degree: DegreeSnapshot = .empty
    @Published var degreeStatus: DegreeStatus = .idle
    var degreeStore: DegreeAuditStore = SharedDefaults.isTestRunner
        ? DegreeAuditStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("degree-\(UUID().uuidString)", isDirectory: true))
        : .default()
    /// The student's own sample course load ("Plan Classes"). Their own work,
    /// not Penn's, so it has a file and a loaded flag of its own; the scratch
    /// directory under the test runner is distinct from the audit's for the
    /// same reason as above.
    @Published var degreePlan: DegreePlan = .empty {
        // The road's "≈ work" lines follow the plan; computed here, when it
        // changes, never inside a view's body.
        didSet { refreshCourseReviewWorkLines() }
    }
    var degreePlanStore: DegreePlanStore = SharedDefaults.isTestRunner
        ? DegreePlanStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("degree-plan-\(UUID().uuidString)", isDirectory: true))
        : .default()
    var degreePlanLoaded = false
    /// Saved Sandbox plans (2026-12-12, Olisa's "Sandbox"): their own file
    /// beside the plan, scratch under the test runner. Loaded once, never in
    /// a view's body; with fixture data they live in memory only.
    var degreeSandboxStore: DegreeSandboxStore = SharedDefaults.isTestRunner
        ? DegreeSandboxStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("degree-sandbox-\(UUID().uuidString)", isDirectory: true))
        : .default()
    @Published var degreeSandboxPlans: [DegreeSandboxEntry] = []
    var degreeSandboxLoaded = false
    /// Audits read for a look from browse, by goals, for this run of the app
    /// only. A look is not a try: these are never in `degree.whatIfs`, so
    /// they never show as Sandbox cards (`AppState+DegreeSandbox.swift`).
    var degreePeekAudits: [DegreeGoals: DegreeAudit] = [:]
    /// The degree conversation kept for the term (`degree-conversation.json`):
    /// its own file beside the plan, scratch under the test runner.
    var degreeConversationStore: DegreeConversationStore = SharedDefaults.isTestRunner
        ? DegreeConversationStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("degree-conversation-\(UUID().uuidString)", isDirectory: true))
        : .default()
    /// The student's own goal term (`degreeGoalTermV1`), published so the
    /// dashboard's foot redraws when the conversation moves the goal.
    @Published var degreeGoalTerm: String? = DegreeGoalStore.load(UserDefaults.lhf)
    // MARK: Friends (`AppState+Friends`, `docs/friends-ui/BUILD_SPEC_C.md`)
    /// Friends the student has confirmed, candidates waiting for a name check
    /// and unseen boops. Names and class codes only; kept in a file of its own
    /// (`friendsCache`) so a card shows its count before the first request.
    @Published var friends: FriendsSnapshot = .empty
    /// Where setup stands (verified, a number held, contacts allowed, visible).
    @Published var friendsSetup: FriendsSetup = .empty
    var friendsCache: FriendsCache = .default()
    var friendsCacheLoaded = false
    /// "is this them?" answers: how many have landed (a pass compares it so a
    /// list fetched before an answer is not published over it), and the ids
    /// with a call out, so a double tap sends one decision.
    var friendsAnswerCount = 0
    var friendsAnsweringQuestions: Set<String> = []
    /// Friends' pictures (`AppState+FriendsAvatar`), files of their own.
    var friendAvatarCache: FriendAvatarCache = .default()
    /// One fetch per person at a time, so ten rows make one request.
    var friendAvatarFetches: [String: Task<Data?, Never>] = [:]
    /// Pictures the server had nothing for, as "id-version", so a screen that
    /// redraws does not ask again until the version moves.
    var friendAvatarMisses: Set<String> = []
    /// The student's own picture in preview and demo mode: kept in memory,
    /// never sent (`friendsSetAvatar`).
    var friendsDemoAvatar: Data?
    /// Tests give a fake; production builds the live client from the app's one
    /// backend client when it is asked for.
    var friendsAPIOverride: (any FriendsAPI)?
    var friendsContacts: any ContactsReading = SystemContactsReader()
    /// Tests give a fake Canvas; production reads with the student's session.
    var friendsCanvasOverride: (any FriendsCanvasReading)?
    /// Where the pass keeps its small facts (last full upload, last past-class
    /// signature, "ever used"). Tests give a scratch suite.
    var friendsDefaults: UserDefaults = .lhf
    var isFriendsPassRunning = false
    var lastFriendsPassAt: Date?
    /// When `list` was last asked, by a pass or a light tap refresh.
    var lastFriendsListAt: Date?
    /// When a `nudge` last forced a pass from the light refresh.
    var lastFriendsNudgePassAt: Date?
    var friendsAvatarUploading = false
    /// The "see who's in your classes" line was put away, or setup began.
    @Published var friendsIntroDismissed = false
    /// Bumped by a leave or a Canvas disconnect: a pass in flight drops its
    /// results when the number it captured is no longer current.
    var friendsGeneration = 0
    /// Test seam: replaces `friendsAvailable` outright (the flag is a compile-time
    /// false, so a pass could otherwise never be driven from a test).
    var friendsAvailableOverrideForTesting: Bool?
    /// Contacts who are not on Smooth, for the invite list. Memory only: names
    /// are read from the address book for this and never saved or sent.
    @Published var friendsInvitable: [FriendsInviteContact] = []
    /// Who was invited this session (the Messages composer said sent).
    @Published var friendsInvited: Set<String> = []
    /// "maya joined", shown once on the dashboard until dismissed or opened.
    @Published var friendsJoinedNotice: FriendsJoinedNotice?
    /// Joins found by a pass that still wait for a local notification.
    var friendsJoinedToNotify: [FriendsJoinedNotice] = []
    /// Taps announced this run in demo and fixture mode (never written to disk).
    var friendsTapAnnouncedMemory: Set<String> = []
    /// The tap whose peek is playing: its dark bar waits for the pair to leave.
    @Published var friendsTapHeldID: String?
    /// "n friends are in your classes this term", once per term, in app only.
    @Published var friendsDigestNotice: String?
    /// Penn Course Review's course-level numbers (`AppState+CourseReviews`),
    /// keyed by catalog code ("CIS 1200") through `CourseReviewIndex`. Public
    /// numbers with no student in them, kept in a file of their own.
    @Published var courseReviews: [String: CourseReview] = [:]
    var courseReviewStore: CourseReviewStore = SharedDefaults.isTestRunner
        ? CourseReviewStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("course-reviews-\(UUID().uuidString)", isDirectory: true))
        : .default()
    var courseReviewsLoaded = false
    /// The reviews behind `courseReviews`, as stored.
    var courseReviewList: [CourseReview] = []
    /// The one run in flight, and when the last automatic one started.
    var courseReviewsTask: Task<Void, Never>?
    var courseReviewsAutomaticAt: Date?
    /// Bumped by `clearCourseReviews()`: a run in flight drops its results when
    /// the number it captured is no longer current.
    var courseReviewsGeneration = 0
    let pcrPortal = PCRPortal()
    /// An automatic run could not sign in to Penn Course Review (it stopped at
    /// Penn's form or was blocked): the two sheets then offer one tappable line
    /// that is the student's own ask.
    @Published var courseReviewsNeedSignIn = false
    /// The road's "≈ work N" lines by term code, refreshed when the reviews or
    /// the plan change.
    @Published var courseReviewWorkLinesByTerm: [String: String] = [:]
    /// Memory only: when the portal was last asked for each code (read, unknown
    /// or answered with an error status); a code is not asked again for six hours.
    var courseReviewTriedAt: [String: Date] = [:]
    /// Memory only: the UTC day on which Smooth's server answered 429 to an
    /// upload; no reading for the rest of that day.
    var courseReviewStoppedDay: String?
    /// A message the chat should send as soon as it is open, set by the
    /// "ask your advisor" sheet's "update plan" when it is opened from the
    /// table. One prompt at most; the chat clears it where it takes it.
    @Published var degreeAdvisorPendingPrompt: String?
    /// The planner's run as the road draws it, kept here so it goes on when the
    /// advisor sheet or the whole degree screen is closed.
    @Published var degreePlannerRun: DegreePlannerRun = .idle
    /// The advisor chat's lines, owned by the state so a background run and the
    /// chat read and write one conversation.
    @Published var degreeAdvisorMessages: [DegreeAdvisorMessage] = []
    /// Whether the degree screen shows both degrees together (a dual-degree
    /// student's "overall" scope). Kept in `UserDefaults.lhf`
    /// (`degreeOverallScopeV1`) so the screen reopens where it was.
    @Published var degreeShowsOverall: Bool = false
    /// When the combined view last asked for the other degrees' audits, so
    /// opening it again within ten minutes cannot start a read loop.
    var degreeEnsureAttemptedAt: Date?
    /// The one hidden WebView on Penn's advising page (`PathPortal`).
    let degreePortal = PathPortal()
    /// Penn's sign-in service answered 5xx; background warm-ups wait until
    /// this passes (memory only; a student's own tap still tries).
    var pathServiceDownUntil: Date?
    /// Keep-the-session bookkeeping (`keepPathSessionIfDue`), memory only.
    var pathLastKeepAlive: Date?
    var pathLastWarmAttempt: Date?
    var pathKeepTask: Task<Void, Never>?
    var degreeRefreshTask: Task<Void, Never>?
    /// The outcome of the last real portal sign-in, and the portal's reason for
    /// not typing the PennKey in it (read by the chat's failure line).
    var lastPathSignIn: PathPortal.SignIn?
    var lastPathFillSkip: PathPortal.FillSkip?
    /// Set only while the chat's what-if read runs: a sign-in in it that ended
    /// without a session stops any further sign-in in the same ask.
    var degreeAskActive = false
    var degreeAskSignInFailed = false
    /// The PennKey has been typed during this chat ask (see `signInToPath`).
    var degreeAskSubmitted = false
    /// The last portal attempt ended because the student closed the sign-in
    /// sheet (read by the chat's failure line).
    var lastPathEndedByStudent = false
    /// True while the popup is shown to the student to finish by hand; the
    /// degree screens present `PathSignInSheet` from it.
    @Published var degreeInteractiveSignIn = false
    /// How many `signInToPath` calls are awaiting the portal right now.
    var degreeSignInsAwaiting = 0
    /// The chat sets this for its read to hear "signing in to path@penn…".
    var degreeStageSink: ((String) -> Void)?
    /// The status the Duo hook replaced with `.waitingForDuo`, restored once
    /// the sign-in call returns.
    var degreeStatusBeforeDuo: DegreeStatus?
    /// The degree sign-in is on Duo's page right now. The Duo line and the
    /// buzz wait a few seconds on this, so a remembered device (Duo hands the
    /// sign-in straight back, no push) never shows or buzzes either.
    var degreeDuoWaiting = false
    /// Bumped by `clearDegreeData()`. A read in flight captured the number it
    /// started under and stops writing (tokens, file, snapshot, status) once it
    /// changes, so a disconnect cannot be undone by a read that finishes after.
    var degreeGeneration: Int = 0
    /// Holds the facts cursor (`factsCursorV1`).
    var factsDefaults: UserDefaults? = SharedDefaults.isTestRunner ? nil : .lhf
    /// The stored facts as snapshots, read once and dropped whenever the store
    /// changes, so a rebuild (which runs often) does not fetch every time.
    var appliedFactsCache: [AppliedFact]?
    /// The last evaluation, minus its clock, so an unchanged verdict is not
    /// written back to the store on every rebuild.
    var factsLastEffects: FactEffects?
    /// What each ledger row shows because of facts (by `Assignment.id`).
    var factDisplay: [String: FactItemDisplay] = [:]
    /// Fact-created ledger rows kept off the dashboard: undone, withdrawn, now
    /// covered by Canvas, or the whole feature switched off. Never deleted.
    var factHiddenRowIDs: Set<String> = []
    /// The megaphone's "what changed" and "needs a look" groups.
    var factChangeGroups: [FactChangeGroup] = []
    var factReviewRows: [FactReviewRow] = []
    /// True while the rebuild is re-running itself after writing new-task rows,
    /// so it can only do that once.
    var isRebuildingForFactRows = false

    // Device sync (`AppState+DeviceSync.swift`). An extension cannot hold
    // stored properties, so the state it needs lives here.

    /// When the student last changed each synced thing, and this install's id
    /// in the sync. Nil under the test runner unless a test injects one, for
    /// the reason `dueDateEditStore` gives: a test's tap must not write into
    /// the defaults every other suite reads.
    var syncChangeLog: SyncChangeLog? =
        SharedDefaults.isTestRunner ? nil : SyncChangeLog(defaults: .lhf)

    /// While a remote plan is being applied, the tap hooks (`markCompleted`,
    /// `setDueDateEdit`, the manual and recurring add/remove) must not stamp
    /// "now" on what another device decided, or phone and laptop would take
    /// turns winning. See `RemoteApplyGate`.
    let remoteApplyGate = RemoteApplyGate()

    /// True when the Keychain holds the pairing key. Published so Profile's
    /// "laptop" row appears and disappears with it; refreshed by
    /// `refreshPairedLaptop()`, not read per frame (a Keychain query).
    @Published var hasPairedLaptop = false

    /// A sync pass is in flight / the last one's start. Neither is published:
    /// nothing on screen shows them.
    var isDeviceSyncRunning = false
    var lastDeviceSyncAt: Date?

    // MARK: Agent connection (AppState+AgentConnection.swift)

    /// True when the server lists at least one connected agent. Set by
    /// `refreshAgentConnections()`; nothing reads the network per frame.
    @Published var hasAgentConnections = false
    /// The student's opt-in to the snapshot upload.
    @Published var agentConnectionEnabled: Bool = UserDefaults.lhf.bool(forKey: SharedDefaults.agentConnectionEnabledKey)
    var lastAgentSnapshotAt: Date?
    var isAgentSnapshotRunning = false
    /// The student's open drafts (AppState+AgentDrafts.swift), newest first.
    /// Seeded from the content-free cache so a relaunch draws the card chips
    /// before the first poll; the poll replaces it whole. With the kill
    /// switch off the cache is left unread (a build that had the feature may
    /// have written one), so no chip can outlive the switch.
    @Published var agentDrafts: [AgentDraft] = FeatureFlags.agentConnection ? AgentDraftCache.load(from: .lhf) : []
    var lastAgentDraftsAt: Date?
    var isAgentDraftsRunning = false
    /// "Claude drafted …" notices the last drafts pass found, drained by
    /// `ContentView` the way turned-in notices are.
    var pendingAgentDraftNotices: [(title: String, body: String)] = []
    /// What Canvas takes for each Canvas assignment id, as the last
    /// structured-sources run read it off the assignments list. Memory only;
    /// the review sheet reads it before asking Canvas itself.
    var canvasSubmissionRulesByAssignmentID: [String: CanvasSubmissionRules] = [:]
    /// What Canvas takes for each open draft, read once per draft when its
    /// review sheet first opens (`agentDraftAcceptance`). Memory only.
    var agentDraftAcceptanceByDraftID: [String: CanvasAcceptance] = [:]
    /// Tests stand in for `CanvasSubmissionClient.fetchRules` here.
    var agentRulesFetchForTesting: (@Sendable (_ courseID: String, _ assignmentID: String) async -> CanvasSubmissionClient.RulesResult)?
    /// The dashboard's one-line "connected to claude", set when a connection
    /// appears that the phone had not seen. Memory only.
    @Published var agentConnectionBanner: String?
    #if DEBUG
    /// The screenshot seam (`-LHFDemoAgentState`, `-LHFDraftReviewHarness`,
    /// AppState+AgentDemo.swift). Nil in every real run; compiled out of
    /// Release.
    var debugAgentDemo: AgentDemoState?
    #endif
    /// Never-twice records for Canvas submissions of drafts.
    lazy var agentSubmitAttempts: AgentSubmitAttemptStore = AgentSubmitAttemptStore.makeDefault()

    /// Grade changes detected by the last refresh and not yet announced. The
    /// view layer drains this (it owns the `NotificationScheduler`), so the
    /// store stays free of notification plumbing.
    @Published var pendingGradeChanges: [AssignmentStore.ScoreChange] = []

    /// Posts "Turned in ✓" confirmations detected in `updateSubmissionState`.
    /// Everywhere else in this file, notification delivery is left to the view
    /// layer (see `pendingGradeChanges` above) because it already owns a
    /// `NotificationScheduler`. `AppState` has no reference to that
    /// view-owned instance and no path to reach it — plumbing one through
    /// would mean threading it into every initializer used by previews and
    /// tests, none of which build a view tree. A private instance here is the
    /// smallest change that still delivers the notification: it carries no
    /// state that must match the app's — `isEnabled` is read fresh from
    /// `UserDefaults.lhf` at init (same source the view-owned instance reads),
    /// and authorization is re-checked live against `UNUserNotificationCenter`
    /// on every call — so a second instance behaves identically to the app's.
    /// "Turned in ✓" confirmations found by the last submission-state
    /// refresh, waiting for the UI layer to post them — same shape and same
    /// reasoning as `pendingGradeChanges` above: `ContentView` owns the one
    /// `NotificationScheduler`, so this store publishes what to say and
    /// stays free of notification plumbing itself.
    @Published var pendingTurnedInNotices: [(title: String, body: String)] = []

    /// Courses whose grades have been fetched at least once, so the very first
    /// fetch can establish a baseline silently instead of announcing a whole
    /// term of existing scores. See `notifiableGradeChanges`.
    private var gradeBaselinedCourses: Set<String> = []

    /// Per-process memory of which course + Canvas-structure-hash
    /// combinations `requestSharedCategoryMappingsIfNeeded` has already
    /// asked the server about this launch — including one that hit a
    /// transport/HTTP error and was "answered" only by giving up. This
    /// keeps a network hiccup from being retried every single refresh cycle
    /// within one process. Deliberately NOT persisted: a genuine server
    /// answer (including an explicit null mapping) is already remembered
    /// forever by `GradeWatcherStore.setSharedMapping`, so this set only
    /// ever needs to cover the in-process "we tried and it failed, don't
    /// hammer it again this run" case — a relaunch, or the Canvas structure
    /// itself changing (which changes the hash), naturally clears it.
    private var sharedMappingRequestedHashes: Set<String> = []

    /// When this `AppState` came up, for the first-launch submission hold's
    /// safety valve (`isCanvasSubmissionVerified`'s `holdWindow`). Captured
    /// once at `init` time rather than read live from `Date()` each rebuild —
    /// the hold is a window from launch, not a recurring one, so this must
    /// not move.
    private let launchedAt = Date()
    /// Guards the one-shot delayed rebuild that releases the first-launch
    /// hold if no grade refresh ever finishes (an expired session, a course
    /// nobody selected, Grade Watcher failing outright). Without this, every
    /// `rebuildDashboardItems` call while items are held would schedule its
    /// own five-minute timer, and they'd all fire.
    private var holdReleaseScheduled = false
    /// Everything the student has decided about each of their classes: which
    /// are shown, which are deleted, custom names, resolved Canvas ids, and —
    /// from v4 on — per-course notification settings, recurring-item opt-in and
    /// semester archival.
    ///
    /// **This replaced four `UserDefaults` maps that used to live directly on
    /// `AppState`.** Each of them cost this type a stored property, a load line,
    /// a persist method and a key constant, and every new per-course setting
    /// cost another set of all four — on the one file every parallel workstream
    /// needs to touch. The four names those maps had are still exposed below as
    /// forwarding accessors, so no existing call site changed; they now read
    /// through here instead of holding a second copy.
    ///
    /// Add per-course state to `CoursePreferences`, not to `AppState`.
    let coursePreferences: CoursePreferencesStore
    @Published private(set) var isCanvasDiscoveryConnected: Bool
    @Published private(set) var isGradescopeConnected: Bool
    /// The saved verdict that Gradescope's server stopped recognising this
    /// phone: a login-form response on two runs at least an hour apart, with
    /// no accepted fetch between (`GradescopeReauthRule`). Independent of
    /// `isGradescopeConnected`, which this never touches: the rows, the
    /// cookies and the syncing all carry on, and the dashboard shows one
    /// reconnect line (`needsGradescopeConnection`).
    @Published private(set) var gradescopeNeedsReauth: Bool
    /// The rule's full state, held in memory and written through, so each run
    /// advances this instance's own copy instead of re-reading the shared
    /// defaults (a read-modify-write there is exactly what another suite's
    /// `AppState` could race in tests; see the `canvasSessionConfirmedDeadV1`
    /// trap in CLAUDE.md). One `AppState` lives per process; a cold background
    /// launch builds a new one that loads what this one saved.
    private var gradescopeReauthState: GradescopeReauthRule.State
    @Published private(set) var hasCompletedOnboarding: Bool
    @Published private(set) var onboardingDestination: OnboardingDestination = .full
    /// True while a single-service reconnect (Canvas or Gradescope) is open as
    /// a cover over the dashboard (`ContentView`), as opposed to the whole app
    /// having been sent back to onboarding. It is set only by
    /// `restartOnboarding(for:)`, and only when `reconnectsInCover` says the
    /// cover is the right shape. Three things clear it: `completeOnboarding()`,
    /// `dismissReconnect()`, and the other branch of `restartOnboarding(for:)`
    /// itself (the whole walk, preview exit, a first run), which sets it false
    /// because that path replaces the root and leaves no cover to be open.
    ///
    /// Deliberately never true over a first-run root (`needsOnboarding`) or in
    /// preview mode. `OnboardingView` hides its "preview with sample data" door
    /// while this is true, because a signed-in student reconnecting should not
    /// be one stray tap from sample data over their own dashboard; over a
    /// first-run root that would hide the one door App Review can get in by.
    @Published private(set) var isReconnecting = false
    /// Whether the first-run mission panes (`IntroView`) have been shown.
    /// Deliberately *separate* from `hasCompletedOnboarding`: the Settings
    /// reconnect buttons call `restartOnboarding()`, which clears that flag to
    /// send the user back to the connect checklist. Sharing one flag would
    /// replay the whole product pitch at someone who only wanted to reconnect
    /// Canvas.
    @Published private(set) var hasSeenIntro: Bool
    @Published private(set) var isPreviewMode: Bool
    @Published private(set) var userName: String

    /// Course materials synced for `ask` — syllabus prose, announcement
    /// bodies, assignment descriptions, modules, pages. A re-fetchable cache,
    /// not a tier: see `CourseKnowledgeStore`. Methods live in
    /// `AppState+CourseKnowledge.swift`.
    @Published var courseKnowledge: CourseKnowledgeBase
    @Published var isCourseKnowledgeSyncing = false
    /// The course-material sync in flight, held here so a view's task
    /// being cancelled cannot cancel it (`refreshCourseKnowledge`). Nil when
    /// none is running.
    var pendingCourseKnowledgeSync: Task<Void, Never>?
    /// Distinguishes one held sync from the next, as
    /// `silentRenewalGeneration` does for the renewer.
    var courseKnowledgeSyncGeneration = 0
    @Published var courseKnowledgeNotice: String?
    /// One line for Settings → accounts → "ed discussion": what the last Ed
    /// sync did ("connected: CIS 2400", "no classes use ed discussion", ...).
    /// `nil` until a sync has run this launch. Not `private(set)` because the
    /// sync that writes it lives in `AppState+CourseKnowledge.swift`, and
    /// `private` is file-scoped (the same reason `courseKnowledgeNotice`
    /// above is not). Set only by `mergeEdDiscussion`, cleared on Canvas
    /// disconnect.
    @Published var edDiscussionStatus: String?
    /// Lazily created and reused so the launcher's in-flight and
    /// 30-minute throttle state persist across syncs (a fresh coordinator per
    /// sync would forget it and relaunch every five minutes). Internal
    /// rather than `private` for the same file-scope reason as above.
    lazy var edDiscussionCoordinator = EdDiscussionCoordinator()
    /// The most recent `refreshCourseKnowledge()` run's diagnostic trace,
    /// this launch only (never persisted) — see `CourseKnowledgeSyncTrace`
    /// and `AppState.courseKnowledgeSyncDiagnosticLines` in
    /// `AppState+CourseKnowledge.swift`. Not `@Published`: nothing renders
    /// live off it, it's only read on demand when Settings → Diagnostics
    /// builds its report. Deliberately not `private(set)` like the flags
    /// above it — unlike those, this is written from
    /// `AppState+CourseKnowledge.swift`, a different file, and `private`
    /// access control in Swift is scoped per file, not per type, so
    /// `private(set)` here would make `refreshCourseKnowledge()` unable to
    /// record anything.
    var lastCourseKnowledgeSyncTrace: CourseKnowledgeSyncTrace?
    /// The most recent run a guard turned away ("not stale", "no cookies",
    /// "already syncing"), kept apart from `lastCourseKnowledgeSyncTrace` on
    /// purpose: the refresh loop calls `refreshCourseKnowledge` every few
    /// minutes and nearly every call is a "not stale" skip, so recording
    /// skips into the same slot would overwrite the one real run's trace
    /// within minutes of it finishing — the exact run a diagnostics report
    /// is asked for.
    var lastCourseKnowledgeSyncSkip: CourseKnowledgeSyncTrace?
    /// Light/Dark appearance, applied app-wide via `.preferredColorScheme` at
    /// the root. Persisted like every other user preference here.
    @Published private(set) var appearanceMode: AppearanceMode
    // MARK: Per-course state — forwarding accessors
    //
    // These four names are what the rest of the app has always called this
    // state, and they keep working unchanged. They are computed, not stored:
    // `coursePreferences` holds the single canonical record and these derive
    // from it, so there is no second copy to fall out of step. Views still
    // update because `AppState` republishes the store's `willChange` as its own
    // `objectWillChange` (see `init`).

    /// Courses the user has switched OFF (no dashboard items, no notifications).
    /// Read as the *hidden* set so the default — empty — means every course is
    /// shown, and any newly-discovered course shows up automatically.
    var hiddenCourseKeys: Set<String> { coursePreferences.hiddenCourseKeys }

    /// Courses the user deleted from the classes list. Deletion is a superset of
    /// hiding: a deleted course is excluded everywhere a hidden course is
    /// (dashboard, notifications, Grade Watcher) AND is also removed from the
    /// classes list itself — unlike a merely-hidden course, which still shows
    /// there with its toggle off. There's no server-side course to delete (it's
    /// synced from Canvas), so this is purely a local filter the user can undo.
    var deletedCourseKeys: Set<String> { coursePreferences.deletedCourseKeys }

    /// User-chosen display names, keyed by the canonical course code the rest of
    /// the app identifies a class by. Renaming is deliberately cosmetic: hiding,
    /// deletion, notifications and grades all still key on the code, so a
    /// renamed class keeps working and a re-sync can't undo the rename.
    var courseNameOverrides: [String: String] { coursePreferences.courseNameOverrides }

    /// Course code -> Canvas numeric course id, remembered once resolved. Ids
    /// only ever arrive attached to an ICS item's URL, so a course whose current
    /// feed entries carry no usable URL would otherwise be invisible to Grade
    /// Watcher even while selected. Caching keeps a selected class fetchable.
    var canvasCourseIDsByCode: [String: String] { coursePreferences.canvasCourseIDsByCode }

    /// Per-course answer to whether a class's opted-in content (calendar
    /// `.event` items, Modules-imported readings) shows on the dashboard,
    /// keyed by `CourseProfileReport.courseKey`. Default is INCLUDE — a
    /// course with no entry here shows its content already; only an
    /// explicit `.exclude`, set via Settings' "Courses & content" toggle,
    /// hides it (see `courseContentIncluded`/`includesAsOptedInContent`).
    /// This used to default to exclude until a one-ask popup was answered;
    /// the popup was removed 2026-08-27 (docs/decisions.md) because the
    /// data is the student's own and the ask was pure friction. Deliberately
    /// never consulted by Grade Watcher / course-selection paths (see
    /// docs/READINGS_COURSES_PLAN.md's "Hard requirement — Grade Watcher
    /// independence").
    @Published private(set) var courseContentDecisions: [String: CourseContentDecision]
    /// The authenticated course list from the last successful
    /// `refreshCourseIntel`, persisted (id -> name) so SILENT detection
    /// survives a launch with no live Canvas session — a course with zero
    /// feed items is otherwise invisible to LHF at all (see `CourseProfile
    /// .unknownSilent` vs `.silent`).
    private var enrolledCanvasCourses: [CanvasCourseDiscoveryParser.Course]
    /// The student's own registrar section number per Canvas site id, read
    /// from the site's sections on Canvas (`CanvasOwnSections`) for a site
    /// whose name carries none ("ACCT 1010 (Hail) - Fall 2026"). Used by
    /// `canvasCourseSummaries` only when the name has no number of its own.
    /// Persisted so a launch before the next read still knows it; cleared on
    /// disconnect with the rest of the enrolled-course state.
    private var canvasOwnSectionByCourseID: [String: String]
    /// Per-course probe results from this launch's `refreshCourseIntel`
    /// runs. In-memory only: a probe surviving relaunch could misreport a
    /// course as `.silent` (probed, found nothing) when it's really
    /// `.unknownSilent` (no session to probe with) this launch.
    private var courseProbes: [String: CourseProbeResult] = [:]
    /// The last computed profile for every course seen — feed- or
    /// enrollment-derived. Recomputed by `recomputeCourseProfiles()`.
    private var courseProfileReports: [CourseProfileReport] = []

    /// Canvas grade snapshots for the selected courses (Settings → Grade
    /// Watcher). Its own `ObservableObject` so CP4's view can observe it
    /// directly; `refreshGradeWatcher` is the only thing that drives it here.
    let gradeWatcher: GradeWatcherStore

    /// Durable assignment ledger. A sync reconciles into it instead of replacing
    /// the in-memory arrays wholesale, so previously-seen assignments (and
    /// completed work) survive a rolling Canvas feed and flaky fetches. Optional
    /// so that if the SwiftData store can't be created the app degrades to its
    /// old non-persistent behavior rather than crashing. In unit tests there's no
    /// App Group entitlement, so each `AppState()` gets its own fresh in-memory
    /// store — no disk, no cross-test leakage.
    let assignmentStore: AssignmentStore?

    /// Durable home for observed grade history, alongside the assignment
    /// ledger in the same App Group container.
    let gradeHistoryStore: GradeHistoryStore?

    /// Settings → "Sync between my devices" (docs/LAPTOP_INTEGRATION_PLAN.md
    /// Tier 2). Default off: existing users see zero change until they opt
    /// in. Toggling this republishes immediately via `setCloudSyncEnabled`,
    /// but see `cloudSyncEnabledAtLaunch` for why neither `assignmentStore`
    /// nor `cloudPrefsMirror` reconfigure themselves until the next launch.
    @Published private(set) var cloudSyncEnabled: Bool

    /// `cloudSyncEnabled` as read from `UserDefaults.lhf` at the top of this
    /// launch's `init` — i.e. what `assignmentStore` was actually built with
    /// (`AssignmentStore.makeDefault(syncEnabled:)`) and what
    /// `cloudPrefsMirror` was actually constructed with. Swapping a live
    /// SwiftData `ModelContainer`, or restarting the iCloud key-value
    /// observer, out from under a running app is not worth the risk, so a
    /// toggle flipped mid-session is deliberately queued rather than applied
    /// live. Settings compares the live `cloudSyncEnabled` against this `let`
    /// to tell the user their change is queued instead of implying it
    /// already took effect.
    let cloudSyncEnabledAtLaunch: Bool

    /// Mirrors a small allowlist of preference keys (course-content
    /// decisions, deleted/hidden courses, renames) through the user's own
    /// iCloud key-value store when sync is enabled. Inert under
    /// `SharedDefaults.isTestRunner` or when sync is off — see
    /// `CloudPrefsMirror`'s own doc comment for the conflict semantics and
    /// exactly which keys it touches.
    let cloudPrefsMirror: CloudPrefsMirror

    private static let userNameKey = "userName"
    // The four per-course keys that used to be listed here — `hiddenCourseKeys`,
    // `deletedCourseKeys`, `courseNameOverrides`, `canvasCourseIDsByCode` — now
    // belong to `CoursePreferencesStore`, which is the only thing that writes
    // them. `SharedDefaults` still declares the three the widget reads.
    private static let recurringTasksKey = "recurringTasks"
    private static let manualAssignmentsKey = "manualAssignments"

    /// The defaults domain holding those two blobs: the student's own recurring
    /// tasks, and their one-off tasks while the ledger is not the durable copy.
    /// Always `UserDefaults.lhf` in the app. A test passes `ownTasksDefaults:` to
    /// `init` for a scratch suite, because removing a task is a write to one of
    /// these blobs, and a write to the shared domain is read back by the
    /// `AppState.init` of every suite running alongside (the shared-`UserDefaults`
    /// trap in CLAUDE.md). Unlike `dueDateEditStore` it is not nil under the test
    /// runner when nothing is passed: existing tests rely on these blobs
    /// round-tripping through the shared domain, and this seam changes nothing
    /// for them.
    private var ownTasksDefaults: UserDefaults = .lhf
    private static let canvasDiscoveryConnectedKey = "canvasDiscoveryConnected"
    private static let gradescopeConnectedKey = "gradescopeConnected"
    private static let onboardingCompletedKey = "hasCompletedOnboarding"
    private static let introSeenKey = "hasSeenIntro"
    private static let previewModeKey = "isPreviewMode"
    private static let appearanceModeKey = "appearanceMode"
    private static let gradeBaselinedCoursesKey = "gradeBaselinedCourses"
    /// Backs `noSubmissionCanvasAssignmentIDs`. Device-local and never
    /// mirrored to iCloud (`CloudPrefsMirror.mirroredKeys` does not list it):
    /// it is a re-derivable cache of what Grade Watcher has observed on this
    /// device, not a student preference, so there is nothing here worth
    /// syncing and no harm in two devices disagreeing about it for a while.
    private static let noSubmissionCanvasAssignmentIDsKey = "noSubmissionCanvasAssignmentIDsV1"
    /// Backs `onPaperCanvasAssignmentIDs`. Device-local, never mirrored, for
    /// the reasons the key just above gives.
    private static let onPaperCanvasAssignmentIDsKey = "onPaperCanvasAssignmentIDsV1"
    /// Backs `externalToolCanvasAssignmentIDs`. Device-local, as the two above.
    private static let externalToolCanvasAssignmentIDsKey = "externalToolCanvasAssignmentIDsV1"
    /// Backs `mcgrawHillToolCanvasAssignmentIDs`. Device-local, never
    /// mirrored, for `noSubmissionCanvasAssignmentIDsKey`'s reasons.
    private static let mcgrawHillToolCanvasAssignmentIDsKey = "mcgrawHillToolCanvasAssignmentIDsV1"
    private static let announcementWatcherEnabledKey = "announcementWatcherEnabledV1"
    /// Backs `announcementAIEnabled`. Default-**on** now — see that
    /// property's doc comment — so, like `announcementWatcherEnabledKey`
    /// just above, this is read with `object(forKey:) as? Bool ?? true`,
    /// never plain `UserDefaults.bool(forKey:)` (which can't tell "never
    /// set" from "explicitly set to false" and would silently flip this
    /// off for every existing install the moment the default changed).
    private static let announcementAIEnabledKey = "announcementAIEnabledV1"
    /// Backs `processedAnnouncementIDs`. Device-local and, like
    /// `noSubmissionCanvasAssignmentIDsKey` just above, never mirrored to
    /// iCloud — it's a re-derivable "have we looked at this yet" cache, not
    /// the student's own record of anything, so there's nothing here worth
    /// syncing.
    private static let processedAnnouncementIDsKey = "processedAnnouncementIDsV1"
    /// Backs the per-announcement failed-extraction counter
    /// (`[String: Int]`, announcement id -> failed attempts). Device-local
    /// like `processedAnnouncementIDsKey`, and cleared with it. See
    /// `syncAnnouncements` for the rules that read it.
    static let announcementExtractionAttemptsKey = "announcementExtractionAttemptsV1"
    /// Backs the run-level extraction back-off: a `Double`
    /// (`timeIntervalSince1970`) before which `syncAnnouncements` sends
    /// nothing to the extractor. Cleared with the processed set.
    static let announcementExtractionBackoffUntilKey = "announcementExtractionBackoffUntilV1"
    /// A failing announcement is given up on (marked processed, no find) at
    /// this many failed extractions. A quota refusal never counts.
    static let announcementExtractionMaxAttempts = 3
    /// How long a run in which every backend extraction failed keeps the next
    /// runs from calling the extractor at all.
    static let announcementExtractionBackoff: TimeInterval = 60 * 60
    /// Version-gates `repairAnnouncementExtractionIfNeeded()`, the one-time
    /// sweep run from `init` that cleans up after the extractor rewrite that
    /// added `HeuristicAnnouncementExtractor.isLikelyInformational` /
    /// `.mightContainTask` and `ExtractedTaskKind` — see that method's doc
    /// comment for what it does and why. Same shape as
    /// `LegacyStateMigration.versionKey`/`currentVersion` (a plain int,
    /// bumped when a new repair step is added), kept local to `AppState`
    /// rather than folded into `LegacyStateMigration` because this repair is
    /// specific to one feature's on-disk mistakes, not a general
    /// storage-shape migration.
    private static let announcementExtractionVersionKey = "announcementExtractionVersionV1"
    private static let announcementExtractionVersion = 2
    /// Version-gates `repairModuleReadingURLsIfNeeded()` — the one-time sweep
    /// that re-imports a course's Modules readings so already-persisted
    /// `.canvasModules` rows pick up the `/assignments/<id>` url
    /// `moduleReadingAssignment` started setting. A "silent" course (no feed
    /// presence) self-heals for free on the very next launch — its probe gate
    /// (`courseProbes`) is an in-memory dict that starts empty every launch,
    /// so it gets re-probed, and so re-imported, automatically — but a course
    /// that already has Canvas feed items is never probed at all
    /// (`refreshCourseIntel`'s `toProbe` filter excludes anything
    /// `feedCourseKeys` already covers), so its module rows can ONLY have
    /// gotten here through the one-off Settings toggle path
    /// (`importReadingsIfNeeded`) and would sit with a nil url forever
    /// without this. Same shape as `announcementExtractionVersionKey` above.
    private static let moduleReadingURLVersionKey = "moduleReadingURLVersionV1"
    private static let moduleReadingURLVersion = 1
    /// The term code of the most recent rollover the student waved away. A
    /// preference by every test in `docs/persistence-explained.md` §3 — losing
    /// it costs one re-offered card, nothing more — so it stays in defaults
    /// rather than going near the ledger.
    private static let rolloverDismissedTermKey = "rolloverDismissedTerm"
    private static let enrolledCanvasCoursesKey = "enrolledCanvasCoursesV1"
    private static let canvasOwnSectionsKey = "canvasOwnSectionByCourseIDV1"
    /// docs/LAPTOP_INTEGRATION_PLAN.md Tier 2 — read directly by
    /// `CloudSyncToggleTests`'s own hardcoded copy of this string (the same
    /// convention `CourseContentDecisionStoreTests` uses for
    /// `CourseContentDecisionStore`'s key), not by `CloudPrefsMirror`, which
    /// never mirrors this key itself (sync's own on/off state is
    /// necessarily per-device, not something to sync).
    private static let cloudSyncEnabledKey = "cloudSyncEnabledV1"
    /// Backs `canvasSessionConfirmedDead` — see that property's doc comment.
    /// Deliberately absent from `CloudPrefsMirror`'s allowlist, same
    /// reasoning as `cloudSyncEnabledKey` above: this is per-device session
    /// state, not a preference that makes sense synced to another device.
    private static let canvasSessionConfirmedDeadKey = "canvasSessionConfirmedDeadV1"
    private static let canvasInstallationKey = "canvasInstallationV1"
    private static let canvasInstallationChosenKey = "canvasInstallationChosenV1"

    /// Backs `stayLoggedInEnabled` — the "stay signed in" auto-login toggle
    /// (Settings → account). Off by default, same "explicit opt-in, not a
    /// silent default flip" posture as every other credential-adjacent
    /// switch in this file. Device-local: whether THIS device is allowed to
    /// hold a copy of the student's PennKey password says nothing about any
    /// other device, so this is deliberately absent from
    /// `CloudPrefsMirror`'s allowlist, same reasoning as
    /// `canvasSessionConfirmedDeadKey` above.
    private static let stayLoggedInEnabledKey = "stayLoggedInEnabledV1"
    /// Backs `autoLoginDisabledReason` — `nil` (absent key) means "no known
    /// problem." Persisted (not just in-memory) so a rejected password
    /// doesn't quietly start looking fine again after a relaunch; the
    /// student has to either re-enter it (`enableStayLoggedIn` clears this)
    /// or turn the feature off.
    private static let autoLoginDisabledReasonKey = "autoLoginDisabledReasonV1"
    /// Backs `autoLoginAwaitingDuo` — latched true the moment a silent
    /// renewal's PennKey submission is ACCEPTED but the chain lands on Duo
    /// instead of Canvas (`CanvasSessionRenewer.Outcome.needsDuo`): the
    /// password is right, only a human tapping through Duo can finish the
    /// job. Persisted (not just in-memory), same reasoning as
    /// `autoLoginDisabledReasonKey` above — without this surviving a
    /// relaunch, every `canvasSessionExpired` recompute in a fresh process
    /// would silently retry the same background Duo push it already knows
    /// needs a human, rather than waiting for one.
    private static let autoLoginAwaitingDuoKey = "autoLoginAwaitingDuoV1"
    /// When `autoLoginAwaitingDuo` was last latched. Absent on a latch set by
    /// an older build, which reads as "old enough" for the foreground retry.
    private static let autoLoginAwaitingDuoSinceKey = "autoLoginAwaitingDuoSinceV1"
    /// When the last forced Duo-trust renewal was started (`renewDuoTrustIfDue`).
    static let duoTrustRenewalAttemptAtKey = "duoTrustRenewalAttemptAtV1"
    /// When a foreground attempt last submitted the saved password and did
    /// not end `.renewed`; the next foreground submission waits an hour
    /// (`CanvasSessionRenewer.failedSubmissionSpacing`), across relaunches.
    private static let lastFailedCredentialSubmissionAtKey = "lastFailedCredentialSubmissionAtV1"
    /// Backs `lastSilentRenewalSummary` -- the secret-free "outcome · time ·
    /// context" line for Profile's sign-in health row. Per-device state, so
    /// absent from `CloudPrefsMirror`'s allowlist like the keys above.
    private static let lastSilentRenewalSummaryKey = "lastSilentRenewalSummaryV1"
    /// Backs `lastSilentRenewalAttemptAt` (seconds since 1970) -- when the
    /// last REAL silent renewal finished. Persisted because the renewer's own
    /// cooldown lives in memory and resets with every process, while the
    /// retry policy (`shouldRetrySilentRenewal`) has to hold across launches.
    private static let lastSilentRenewalAttemptAtKey = "lastSilentRenewalAttemptAtV1"
    /// Backs `lastSilentRenewalAttemptOutcome`: the outcome kind of that same
    /// real attempt. Separate from the summary string on purpose, so the
    /// display line can never be what the retry policy reads.
    private static let lastSilentRenewalAttemptOutcomeKey = "lastSilentRenewalAttemptOutcomeV1"
    /// The BACKGROUND twin of `lastSilentRenewalAttemptAtKey`: when a
    /// background wake last made a real attempt. `lastSilentRenewalAttemptAtKey`
    /// stays the FOREGROUND slot (existing installs' values keep their
    /// meaning). Only a timestamp is kept: no background outcome feeds any
    /// policy, and the summary line already names the last one.
    private static let lastBackgroundSilentRenewalAttemptAtKey = "lastBackgroundSilentRenewalAttemptAtV1"
    /// Backs `silentRenewalConsecutiveLandings` -- how many foreground
    /// renewals in a row ended on the login form, which is what it takes
    /// (two) before `.landedOnLoginPage` is believed to mean "dead".
    private static let silentRenewalConsecutiveLandingsKey = "silentRenewalConsecutiveLandingsV1"
    /// Backs the renewer's credential-submission clock (seconds since 1970).
    /// The renewer's 6-hour `autoLoginCooldown` used to live only in memory,
    /// and every background wake builds a fresh `AppState` and renewer, so
    /// each wake would have resubmitted the password and pushed Duo.
    private static let lastCredentialSubmissionAtKey = "lastCredentialSubmissionAtV1"
    /// Backs `backgroundDuoStandDown`: Duo has asked (`.needsDuo`, either
    /// context) and no human has acted since, so background wakes must not
    /// offer the stored password again. Persisted because every wake builds a
    /// fresh `AppState`, and kept apart from `lastSilentRenewalAttemptOutcome`
    /// because the next GET-only `.landedOnLoginPage` overwrites that.
    private static let backgroundDuoStandDownKey = "backgroundDuoStandDownV1"
    /// Backs `hasOfferedStayLoggedIn` — whether the one-time "want Smooth to
    /// remember your PennKey password?" offer has already been shown once,
    /// right after a successful interactive Canvas login. **Since 2026-10-23
    /// nothing shows that offer and nothing sets this key**: the login saves
    /// the PennKey itself (`PennKeyLoginCapture`, `enableStayLoggedIn`). The
    /// key stays because an install that took the old offer still carries it,
    /// and `canvasLoginEverCaptured`'s legacy inference reads it. Never re-offered automatically
    /// after that, on purpose: a sheet a student already dismissed once
    /// (either "not now" or by turning the feature on) reappearing on every
    /// future login would be exactly the kind of repeat interruption this
    /// "once, then Settings is the way back" design exists to avoid.
    private static let hasOfferedStayLoggedInKey = "hasOfferedStayLoggedInV1"
    /// Backs `canvasLoginEverCaptured` -- "this install has captured a Canvas
    /// login cookie session at least once". Three states on purpose: absent
    /// (a build that predates the flag, resolved once at `init` from what the
    /// phone already holds), `true`, and an explicit `false` written by
    /// `disconnectCanvas()`. The explicit `false` is what stops the legacy
    /// evidence from resurrecting the flag after a disconnect:
    /// `hasOfferedStayLoggedIn` is deliberately never reset, so with the key
    /// merely removed, a disconnected student who then pasted a calendar link
    /// would read as "logged in before" again and get a refresh banner for a
    /// session they never had. Per-device state, so absent from
    /// `CloudPrefsMirror`'s allowlist like the renewal keys above.
    private static let canvasLoginCapturedKey = "canvasLoginCapturedV1"

    /// `assignmentStore` is injectable so tests can supply a specific in-memory
    /// or temp-file store (and drive it across simulated launches). The default
    /// nil resolves to `AssignmentStore.makeDefault()` — persistent in the real
    /// app, fresh in-memory in unit tests.
    ///
    /// `signupBacklogDefaults` is a test-only way to back the sign-up backlog
    /// with a scratch `UserDefaults` suite, so a test can drive the real
    /// decision (including the one `init` takes) without touching shared state.
    /// Production passes nothing and gets `UserDefaults.lhf`; under the test
    /// runner, passing nothing means no decision and nothing hidden (see
    /// `signupBacklogStore`). The shared domain is refused outright.
    /// `persistedFlagsForSignupBacklog` is the matching test-only stand-in for
    /// the persisted onboarding and preview flags; a test that supplies a
    /// scratch suite should always supply it too, because the real flags live in
    /// the shared domain, where another suite may be writing them.
    ///
    /// `dueDateEditsDefaults` is the same kind of seam for the student's edited
    /// due dates (`dueDateEditStore`): production passes nothing and gets
    /// `UserDefaults.lhf`; under the test runner, passing nothing means the edits
    /// are kept in memory only and never read from or written to a defaults
    /// domain. The shared domain is refused outright.
    ///
    /// `ownTasksDefaults` is the same kind of seam for the student's own tasks
    /// (`ownTasksDefaults`, the property): a scratch suite to read and write the
    /// recurring-task blob, and the one-off blob while the ledger is not the
    /// durable copy. Production passes nothing and gets `UserDefaults.lhf`. The
    /// shared domain is refused outright.
    init(
        assignmentStore: AssignmentStore? = nil,
        gradeHistoryStore: GradeHistoryStore? = nil,
        signupBacklogDefaults: UserDefaults? = nil,
        persistedFlagsForSignupBacklog: (complete: Bool, inPreview: Bool)? = nil,
        dueDateEditsDefaults: UserDefaults? = nil,
        ownTasksDefaults: UserDefaults? = nil
    ) {
        // Keychain-backed (docs/CANVAS_LOGIN_HARDENING.md item 3c) — the feed
        // URL is itself a bearer credential, since Canvas embeds a per-user
        // token directly in it. `ICSFeedURLStore.load()` transparently migrates
        // a pre-existing UserDefaults value in and deletes the original.
        let loadedCanvasICSURL = ICSFeedURLStore.load()
        self.canvasICSURL = loadedCanvasICSURL
        if let data = UserDefaults.lhf.data(forKey: Self.canvasInstallationKey),
           let saved = try? JSONDecoder().decode(CanvasInstallation.self, from: data) {
            self.canvasInstallation = saved
        } else {
            // Migration for every build that predated school selection: Penn
            // was the only possible Canvas origin, so preserving it is exact.
            self.canvasInstallation = .penn
        }
        self.hasChosenCanvasInstallation = UserDefaults.lhf.bool(forKey: Self.canvasInstallationChosenKey)
            || !loadedCanvasICSURL.isEmpty
            || !SessionCookieStore.load(service: .canvas).isEmpty
        self.isCanvasDiscoveryConnected = UserDefaults.lhf.bool(forKey: Self.canvasDiscoveryConnectedKey)
        self.isGradescopeConnected = UserDefaults.lhf.bool(forKey: Self.gradescopeConnectedKey)
        let loadedGradescopeReauth = GradescopeReauthStore.load()
        self.gradescopeReauthState = loadedGradescopeReauth
        self.gradescopeNeedsReauth = loadedGradescopeReauth.needsReauth
        self.hasCompletedOnboarding = UserDefaults.lhf.bool(forKey: Self.onboardingCompletedKey)
        self.hasSeenIntro = UserDefaults.lhf.bool(forKey: Self.introSeenKey)
        self.isPreviewMode = UserDefaults.lhf.bool(forKey: Self.previewModeKey)
        self.userName = UserDefaults.lhf.string(forKey: Self.userNameKey) ?? ""
        // Test runners must not read the dev Mac's real app-support store, for
        // the same reason `SharedDefaults.isTestRunner` guards the ledger.
        self.courseKnowledge = SharedDefaults.isTestRunner ? .empty : CourseKnowledgeStore.default().load()
        self.appearanceMode = AppearanceMode(
            rawValue: UserDefaults.lhf.string(forKey: Self.appearanceModeKey) ?? ""
        ) ?? .light
        self.gradeBaselinedCourses = Set(
            UserDefaults.lhf.stringArray(forKey: Self.gradeBaselinedCoursesKey) ?? []
        )
        // See `canvasSessionConfirmedDead`'s doc comment: this is the sticky
        // half of `canvasSessionExpired`, so it has to survive a relaunch the
        // same way every other UserDefaults.lhf-backed flag above does —
        // otherwise a confirmed-dead session would read as fine again on the
        // very next cold launch, before anything re-confirms it either way.
        self.canvasSessionConfirmedDead = UserDefaults.lhf.bool(forKey: Self.canvasSessionConfirmedDeadKey)
        // The other input to the "login is gone" rule -- see
        // `canvasLoginEverCaptured`. A build that predates the flag has no
        // stored value, so it is inferred ONCE from what this phone already
        // holds, and only a `true` is written back (below): a `false` could
        // be a wrong answer, e.g. a Keychain read refused because a
        // background wake ran before the first unlock, and would then be
        // permanent. Skipped under the test runner, whose Keychain and
        // defaults are shared by every suite in the process.
        let storedLoginCaptured = UserDefaults.lhf.object(forKey: Self.canvasLoginCapturedKey) as? Bool
        let resolvedLoginCaptured = Self.resolveCanvasLoginEverCaptured(stored: storedLoginCaptured) {
            guard !SharedDefaults.isTestRunner else { return false }
            return PennKeyCredentialStore.hasCredentials
                || UserDefaults.lhf.bool(forKey: Self.hasOfferedStayLoggedInKey)
                || SessionCookieStore.hasSavedCookies(service: .canvas)
        }
        self.canvasLoginEverCaptured = resolvedLoginCaptured
        if storedLoginCaptured == nil, resolvedLoginCaptured, !SharedDefaults.isTestRunner {
            UserDefaults.lhf.set(true, forKey: Self.canvasLoginCapturedKey)
        }
        // "Stay signed in" — off by default, and only ever true after the
        // student explicitly turned it on through `PennKeyCredentialsSheet`.
        self.stayLoggedInEnabled = UserDefaults.lhf.bool(forKey: Self.stayLoggedInEnabledKey)
        self.autoLoginDisabledReason = UserDefaults.lhf.string(forKey: Self.autoLoginDisabledReasonKey)
        self.autoLoginAwaitingDuo = UserDefaults.lhf.bool(forKey: Self.autoLoginAwaitingDuoKey)
        self.autoLoginAwaitingDuoSince = (UserDefaults.lhf.object(forKey: Self.autoLoginAwaitingDuoSinceKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        self.lastSilentRenewalSummary = UserDefaults.lhf.string(forKey: Self.lastSilentRenewalSummaryKey)
        self.lastAnnouncementSyncSummary = UserDefaults.lhf.string(forKey: Self.lastAnnouncementSyncSummaryKey)
        self.lastCourseKnowledgeSyncSummary = UserDefaults.lhf.string(forKey: Self.lastCourseKnowledgeSyncSummaryKey)
        self.lastEdTaskSyncSummary = UserDefaults.lhf.string(forKey: Self.lastEdTaskSyncSummaryKey)
        self.lastSilentRenewalAttemptAt = (UserDefaults.lhf.object(forKey: Self.lastSilentRenewalAttemptAtKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        self.lastSilentRenewalAttemptOutcome = UserDefaults.lhf.string(forKey: Self.lastSilentRenewalAttemptOutcomeKey)
            .flatMap { RenewalOutcomeKind(rawValue: $0) }
        self.lastBackgroundSilentRenewalAttemptAt = (UserDefaults.lhf.object(forKey: Self.lastBackgroundSilentRenewalAttemptAtKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        self.silentRenewalConsecutiveLandings = UserDefaults.lhf.integer(forKey: Self.silentRenewalConsecutiveLandingsKey)
        self.backgroundDuoStandDown = UserDefaults.lhf.bool(forKey: Self.backgroundDuoStandDownKey)
        self.hasOfferedStayLoggedIn = UserDefaults.lhf.bool(forKey: Self.hasOfferedStayLoggedInKey)
        // Seeded here (not left at its `= []` default) so the dashboard's
        // "nothing to submit" caveat is correct on the very first frame of a
        // cold launch, before any grade refresh has had a chance to run.
        self.noSubmissionCanvasAssignmentIDs = Set(
            UserDefaults.lhf.stringArray(forKey: Self.noSubmissionCanvasAssignmentIDsKey) ?? []
        )
        self.onPaperCanvasAssignmentIDs = Set(
            UserDefaults.lhf.stringArray(forKey: Self.onPaperCanvasAssignmentIDsKey) ?? []
        )
        self.externalToolCanvasAssignmentIDs = Set(
            UserDefaults.lhf.stringArray(forKey: Self.externalToolCanvasAssignmentIDsKey) ?? []

        )
        // Seeded for the same first-frame reason: the Sweeper is planned
        // before any grade refresh has run.
        self.mcgrawHillToolCanvasAssignmentIDs = Set(
            UserDefaults.lhf.stringArray(forKey: Self.mcgrawHillToolCanvasAssignmentIDsKey) ?? []
        )
        // Both default to true (absent-key-means-on, per each property's doc
        // comment) but MUST be read back from UserDefaults.lhf rather than
        // forced, because docs/PRIVACY.md tells students they can turn "ai
        // assist" (and the watcher itself) off in Settings — that promise is
        // only true if a stored `false` survives the next launch. The wrong
        // fix, tried once already (49441ac), is forcing both to `true` and
        // writing that back to defaults on every init to simplify the
        // Settings screen: it silently re-enables the setting for anyone who
        // had turned it off, and for "ai assist" specifically that means a
        // student's Canvas announcement text starts going to the backend and
        // OpenRouter again without their consent surviving a relaunch.
        self.announcementWatcherEnabled = UserDefaults.lhf.object(forKey: Self.announcementWatcherEnabledKey) as? Bool ?? true
        self.announcementAIEnabled = UserDefaults.lhf.object(forKey: Self.announcementAIEnabledKey) as? Bool ?? true
        self.processedAnnouncementIDs = Set(
            UserDefaults.lhf.stringArray(forKey: Self.processedAnnouncementIDsKey) ?? []
        )
        self.courseContentDecisions = CourseContentDecisionStore.load()
        self.enrolledCanvasCourses = Self.loadStringMap(Self.enrolledCanvasCoursesKey)
            .map { CanvasCourseDiscoveryParser.Course(id: $0.key, name: $0.value) }
        self.canvasOwnSectionByCourseID = Self.loadStringMap(Self.canvasOwnSectionsKey)
        let tasksDefaults = ownTasksDefaults ?? UserDefaults.lhf
        precondition(
            ownTasksDefaults == nil || tasksDefaults !== UserDefaults.lhf,
            "ownTasksDefaults needs a scratch UserDefaults suite, not the shared domain"
        )
        self.ownTasksDefaults = tasksDefaults
        self.recurringTasks = Self.loadRecurringTasks(from: tasksDefaults)
        self.manualAssignments = Self.loadManualAssignments(from: tasksDefaults)

        // Read once, at the top of this launch, and handed to both the
        // ledger's own opt-in CloudKit mirroring and this launch's
        // `CloudPrefsMirror` — see `cloudSyncEnabledAtLaunch`'s doc comment
        // for why a toggle flipped mid-session doesn't reconfigure either
        // one until the next launch reads this again.
        let syncEnabledAtLaunch = UserDefaults.lhf.bool(forKey: Self.cloudSyncEnabledKey)
        self.cloudSyncEnabled = syncEnabledAtLaunch
        self.cloudSyncEnabledAtLaunch = syncEnabledAtLaunch
        self.cloudPrefsMirror = CloudPrefsMirror(enabled: syncEnabledAtLaunch)

        // Seed the in-memory pools from the durable ledger so the class list and
        // dashboard are populated on the very first frame — before any network
        // sync returns — instead of starting empty every launch.
        let store = assignmentStore ?? AssignmentStore.makeDefault(syncEnabled: syncEnabledAtLaunch)
        self.assignmentStore = store
        let historyStore = gradeHistoryStore ?? GradeHistoryStore.makeDefault()
        self.gradeHistoryStore = historyStore

        // Move completion state and observed grade history off the old
        // UserDefaults blobs and onto the ledger, and fold the four per-course
        // maps into `CoursePreferences`, before anything reads any of them.
        // One-time (version-gated) and idempotent — see `LegacyStateMigration`.
        LegacyStateMigration.runIfNeeded(
            assignmentStore: store,
            gradeHistoryStore: historyStore
        )
        // Both constructed after the migration so they read migrated state
        // rather than an empty store. Ordering is load-bearing for
        // `coursePreferences` in particular: constructing it first would load an
        // empty map, and its next save would then write that emptiness over the
        // four legacy keys the migration had not yet read.
        self.coursePreferences = CoursePreferencesStore()
        self.gradeWatcher = GradeWatcherStore(historyStore: historyStore)

        // Republish the store's changes as our own. `hiddenCourseKeys` and the
        // three names beside it used to be `@Published` properties here; they
        // are computed forwarding accessors now, and a computed property
        // publishes nothing. Without this relay, hiding or renaming a class
        // would update the store and leave every view observing `AppState`
        // showing the old value until something unrelated redrew it.
        coursePreferences.willChange = { [weak self] in self?.objectWillChange.send() }

        // Cloud push on every genuine preference change (docs/
        // LAPTOP_INTEGRATION_PLAN.md Tier 2). The store persists synchronously
        // in `commit`, so by the time this fires the blob under
        // `CoursePreferencesStore.storageKey` — the value the mirror copies —
        // is already the new state. Guarded per-call on `cloudSyncEnabled`
        // rather than baked in at construction so flipping the toggle takes
        // effect for pushes immediately, matching `setCourseContentDecision`.
        coursePreferences.didChange = { [weak self] in
            guard let self, self.cloudSyncEnabled else { return }
            self.cloudPrefsMirror.push(key: CoursePreferencesStore.storageKey)
        }

        // Runs before `store.currentAssignments()` seeds `canvasItems`/
        // `gradescopeItems`/`moduleReadingItems` below — those arrays are a
        // snapshot taken once, not a live view of the ledger, so normalizing
        // the ledger *after* they were seeded would leave this launch's
        // dashboard reading stale raw course names until the next sync. Every
        // stored property already has a value by this point, so the instance
        // call is legal.
        normalizeStoredCourseNames()

        // The saved degree audit, read back so the Profile row and the degree
        // page have the last read from the first frame instead of `.empty`
        // until a network read lands. Network-free; every stored property has
        // a value here, so the instance call is legal.
        if FeatureFlags.degreeProgress { loadDegreeSnapshotAtLaunch() }

        // The sign-up backlog: classify an existing install now, while the
        // ledger is exactly as the previous launch left it. Before the
        // announcement-extraction repair below purges rows, before the pools are
        // seeded, and above all before the first `rebuildDashboardItems()`
        // anywhere in this launch, because that rebuild reads an undecided
        // install holding feed items as a first sign-up. See `SignupBacklog`.
        if let signupBacklogDefaults {
            precondition(
                signupBacklogDefaults !== UserDefaults.lhf,
                "signupBacklogDefaults needs a scratch UserDefaults suite, not the shared domain"
            )
            signupBacklogStore = SignupBacklogStore(defaults: signupBacklogDefaults)
        }
        signupBacklogPersistedFlagsOverride = persistedFlagsForSignupBacklog
        recordSignupBacklogForExistingInstallIfNeeded()

        // The student's edited due dates, read back before the ledger is first
        // read: `currentAssignments()` just below hides a row the aging rule
        // calls gone and overdue, and the rule has to know about an edit that
        // moves the date ahead (`AssignmentStore.editedDueDates`), or a
        // launch would seed `canvasItems` without that row and the first
        // rebuild's `pruneDueDateEdits` would then forget the edit as well.
        // Also before the first rebuild, which publishes the widget snapshot
        // (it carries them) and may prune them: a prune against an empty
        // in-memory copy would write that emptiness over what the last launch
        // saved.
        if let dueDateEditsDefaults {
            precondition(
                dueDateEditsDefaults !== UserDefaults.lhf,
                "dueDateEditsDefaults needs a scratch UserDefaults suite, not the shared domain"
            )
            dueDateEditStore = DueDateEditStore(defaults: dueDateEditsDefaults)
        }
        // Before the edits are read: moves ticks and edited dates on recurring
        // occurrences to the zone-independent ids this build mints, once
        // (`RecurringOccurrenceRekey`). A no-op on a phone in Eastern time.
        // It sits here rather than later in init because B3 moved this read
        // ahead of the ledger's first read, and the re-key has to precede it.
        RecurringOccurrenceRekey.runIfNeeded(assignmentStore: store, dueDateEditStore: dueDateEditStore)
        dueDateEdits = dueDateEditStore?.load() ?? [:]
        store?.editedDueDates = dueDateEdits

        if let store {
            // Completion is read back out of the ledger rather than out of its
            // own UserDefaults copy: one record of the fact, and the one that
            // survives a reinstall.
            //
            // `nil` is a ledger that could not be read, not a student who has
            // finished nothing. Nothing is overwritten by taking it as empty
            // here, because these sets start empty, and the first rebuild that
            // can read the ledger fills them (`reloadCompletionFromLedger`,
            // which keeps what it has on a failed read).
            let completion = store.completionRecord() ?? .empty
            self.completedAssignmentIDs = completion.ids
            self.completionDates = completion.dates

            let persisted = store.currentAssignments()
            self.canvasItems = persisted.filter { $0.source == .canvas }
            self.gradescopeItems = persisted.filter { $0.source == .gradescope }
            // Module-imported readings (docs/READINGS_COURSES_PLAN.md) survive
            // a relaunch the same way canvasItems/gradescopeItems do — read
            // back out of the same `currentAssignments()` snapshot rather than
            // a second ledger query, so the dashboard has last session's
            // opted-in readings from the first frame, before any refresh runs.
            self.moduleReadingItems = persisted.filter { $0.source == .canvasModules }
            // Announcement-extracted tasks survive a relaunch the same way —
            // read back out of the same snapshot rather than a second ledger
            // query, so last session's extracted tasks are on the dashboard
            // from the first frame, before `syncAnnouncements()` has had a
            // chance to run again this launch.
            self.announcementItems = Self.announcementRowsToShow(
                persisted.filter { $0.source == .canvasAnnouncement },
                gone: store.goneFromFeedIDs(source: .canvasAnnouncement),
                completed: completion.ids
            )
            // One-time repair for the extractor rewrite that added
            // `HeuristicAnnouncementExtractor.isLikelyInformational` /
            // `.mightContainTask` and `ExtractedTaskKind` — see
            // `repairAnnouncementExtractionIfNeeded`'s doc comment. Placed
            // right after the line above (not before) so it is free to
            // overwrite `announcementItems` with the purge's own result
            // rather than racing whichever assignment happened to run last.
            repairAnnouncementExtractionIfNeeded(store: store)
            // Same one-time-repair shape as just above, for the `.canvasModules`
            // url fix — see `repairModuleReadingURLsIfNeeded`'s doc comment.
            // Reads `moduleReadingItems` as just seeded above, so it has to
            // run after that assignment, same as the announcement repair.
            repairModuleReadingURLsIfNeeded()
            // Submission state used to be blank until the first successful grade
            // refresh landed — so auto-filed work sat back on the active list on
            // every cold launch, and stayed there forever if the Canvas session
            // had lapsed. Seed it from the ledger instead; a live refresh still
            // overwrites this with Canvas's current truth.
            self.submittedCanvasAssignmentIDs = store.submittedCanvasAssignmentIDs()

            // Manual work moves onto the ledger, with the UserDefaults blob read
            // once as a migration source and then dropped — the same shape as
            // `ICSFeedURLStore`. Guarded on `isPersistent` because dropping the
            // blob while the ledger is the in-memory fallback would destroy the
            // user's own assignments on the next launch, which is the precise
            // opposite of the point.
            //
            // The blob is released only after the save that holds its contents
            // has landed. `upsert` used to swallow a failed save, and this line
            // then removed the only durable copy of the student's own tasks on
            // the strength of rows that were still in memory: a full disk, or
            // protected data not yet available, and the next launch started
            // with none of them (hardening plan 2026-10-25, B5: DAT-07). On a
            // failed save the blob stays, and so does the list read from it;
            // the next launch tries again.
            if store.isPersistent {
                let migrated = self.manualAssignments.isEmpty
                    || store.upsert(self.manualAssignments.map { $0.asAssignment() }).saved
                if migrated {
                    self.ownTasksDefaults.removeObject(forKey: Self.manualAssignmentsKey)
                    self.manualAssignments = store
                        .assignments(source: .manual)
                        .compactMap(ManualAssignment.init)
                }
            }
        }

        // Outside the block on purpose: a no-op without a store, and calling
        // instance methods mid-init is only legal once every stored property is
        // initialized. `LegacyStateMigration.runIfNeeded` has already folded any
        // pre-ledger completions onto rows by this point, so this one derivation
        // sees the complete picture.
        reloadCompletionFromLedger()
        loadStructuredState()

        // Wired here rather than at `cloudPrefsMirror`'s own construction
        // above: forming a closure that captures `self` isn't legal until
        // every stored property above has an initial value — true as early
        // as `normalizeStoredCourseNames()`'s call site above, and still
        // true here.
        //
        // `CloudPrefsMirror` calls this closure from a plain, non-isolated
        // context (its `NSUbiquitousKeyValueStore.didChangeExternally`
        // observer, registered with `queue: .main` but not statically
        // MainActor-isolated) — so the actual call into this `@MainActor`
        // type's `reloadMirroredPreferences()` is wrapped in `Task
        // { @MainActor in ... }` here, the standard bridge for re-entering
        // an actor from a callback-based system API, rather than calling it
        // directly and relying on `queue: .main` alone.
        cloudPrefsMirror.onExternalChange = { [weak self] _ in
            Task { @MainActor in
                self?.reloadMirroredPreferences()
            }
        }

        // The "show older assignments" switch is read back before the first
        // rebuild so that rebuild already honours it. Reads only; whether this
        // is an existing install was settled above, before any rebuild.
        signupBacklogRevealed = signupBacklogStore?.isRevealed ?? false

        // The announcement log is read back before the first rebuild, which
        // is what filters it by class selection, so the megaphone is right on
        // the first frame.
        loadAnnouncementLog()

        // Tasks found in Ed posts (`AppState+EdAnnouncementTasks.swift`): read
        // once now, for any post already on the phone from an earlier sync,
        // and again whenever the course material changes. Not under the test
        // runner, where nothing may start work on its own: an `AppState` there
        // gets the knowledge a test hands it, and a test calls the pass itself.
        if !SharedDefaults.isTestRunner {
            observeKnowledgeForEdTasks()
            scheduleEdAnnouncementTaskPass()
        }

        // Exams named in a class's syllabus (`AppState+SyllabusExams.swift`),
        // on the same terms: once now for the material already on the phone,
        // and again whenever it changes. Beside the Ed hook and not inside it,
        // because the Ed pass is behind `FeatureFlags.edDiscussion` and exams
        // are not an Ed feature.
        if !SharedDefaults.isTestRunner {
            observeKnowledgeForSyllabusExams()
            scheduleSyllabusExamPass()
        }

        // (The student's edited due dates were read back above, before the
        // ledger's first read; see there.)
        rebuildDashboardItems()

        // Backfill for anyone who onboarded before the intro existed: they have
        // `hasCompletedOnboarding` but no `hasSeenIntro`, so without this the
        // first Settings reconnect (`restartOnboarding()`) would drop them into
        // a first-run pitch they've long since outgrown. Reads the *persisted*
        // onboarding flag, so it has to run before the preview and demo seams
        // below force that flag true.
        if hasCompletedOnboarding && !hasSeenIntro {
            hasSeenIntro = true
            UserDefaults.lhf.set(true, forKey: Self.introSeenKey)
        }

        // Preview (demo) mode persists across launches so an App Store reviewer
        // who relaunches still lands on the populated sample dashboard.
        if isPreviewMode {
            hasCompletedOnboarding = true
            hasSeenIntro = true
            if userName.isEmpty { userName = "there" }
            loadPreviewData()
        }

        #if DEBUG
        // Screenshot/preview seam: launch with `-LHFDemoData` to skip onboarding
        // and show a fully-populated dashboard. DEBUG-only; never in release.
        if ProcessInfo.processInfo.arguments.contains("-LHFDemoData") {
            hasCompletedOnboarding = true
            hasSeenIntro = true
            userName = "Marco"
        }
        // Design/iteration seam: show the complete first-run flow without
        // deleting a developer's real Canvas session, preferences, or ledger.
        // In-memory only, DEBUG-only, and intentionally takes precedence over
        // any persisted onboarding/intro flags for this launch.
        if ProcessInfo.processInfo.arguments.contains("-LHFOnboardingHarness") {
            hasCompletedOnboarding = false
            hasSeenIntro = false
            userName = ""
        }
        // Full first-run review without destroying the developer's saved
        // connections. These overrides are in-memory for this process only;
        // the next ordinary launch reads the real Canvas feed and Gradescope
        // flag from their stores again. Login panes still begin with their
        // normal clean WebView session, which is the review equivalent of
        // refreshing browser cookies without erasing app data.
        if ProcessInfo.processInfo.arguments.contains("-LHFFullOnboardingReview") {
            hasCompletedOnboarding = false
            hasSeenIntro = ProcessInfo.processInfo.arguments.contains("-LHFSkipIntro")
            onboardingDestination = .full
            userName = ""
            canvasICSURL = ""
            isCanvasDiscoveryConnected = false
            isGradescopeConnected = false
        }
        // Focused Gradescope review seam: opens that connection page directly
        // without replaying the intro or Canvas setup. State is in-memory for
        // this launch; the pane clears its isolated web session before loading.
        if ProcessInfo.processInfo.arguments.contains("-LHFGradescopeOnboardingHarness") {
            hasCompletedOnboarding = false
            hasSeenIntro = true
            onboardingDestination = .gradescope
            isGradescopeConnected = false
        }
        #endif

        #if DEBUG
        // `-LHFSessionDiagnostics`: snapshot the saved session BEFORE the
        // aging below or the expiry check after it can change what it shows.
        DebugSessionDiagnostics.recordIfRequested()
        // `-LHFAgeCanvasSession`: rewrites every persisted Canvas cookie's
        // `capturedAt` to 25 hours ago before the check below ever runs, so a
        // debug launch can exercise the real 24h renewal trigger
        // deterministically instead of waiting a real day for a session to
        // age past `SessionCookieStore`'s own staleness bound. No-op under
        // `swift test` — see `ageCanvasSessionForTesting`'s own guard.
        if ProcessInfo.processInfo.arguments.contains("-LHFAgeCanvasSession") {
            SessionCookieStore.ageCanvasSessionForTesting()
            // The flag means "run the renewal now, whatever the clock says".
            // The renewer's one-hour cooldown is now seeded from the
            // persisted last-attempt time (so relaunches no longer bypass
            // it), which would silently turn this flag into a no-op on any
            // device that attempted a renewal in the last hour. Forgetting
            // that time restores the old behavior for device verification.
            UserDefaults.lhf.removeObject(forKey: Self.lastSilentRenewalAttemptAtKey)
            lastSilentRenewalAttemptAt = nil
            UserDefaults.lhf.removeObject(forKey: Self.lastBackgroundSilentRenewalAttemptAtKey)
            lastBackgroundSilentRenewalAttemptAt = nil
        }
        // `-LHFRenewDuoTrustNow`: treats Duo's trust as about to lapse for
        // this launch (infinite horizon) and forgets the last forced
        // renewal, so the owner can watch a forced re-authentication on a
        // phone whose trust is weeks away. The rule's other guards (live
        // session, no Duo wait, password not rejected, spacing of the
        // password itself) still apply.
        if ProcessInfo.processInfo.arguments.contains("-LHFRenewDuoTrustNow") {
            debugRenewDuoTrustNow = true
            UserDefaults.lhf.removeObject(forKey: Self.duoTrustRenewalAttemptAtKey)
        }
        // `-LHFSubmitSpike <courseID> <assignmentID>`: Phase 0 diagnostic for
        // docs/AGENT_CONNECTION_RESEARCH_2026-11-08.md §8 items 1-2. Submits a
        // one-word text entry through URLSession with the saved cookies and
        // reports what Canvas said. Lines carry no cookie, token or query
        // string; they go to the console and to `debugSubmitSpikeLogV1`.
        if let flag = ProcessInfo.processInfo.arguments.firstIndex(of: "-LHFSubmitSpike") {
            let args = ProcessInfo.processInfo.arguments
            let ids = args.dropFirst(flag + 1).prefix(2).map { String($0) }
            if ids.count == 2, ids.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) {
                let host = canvasInstallation.host
                let base = canvasInstallation.baseURL
                Task.detached {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    let cookies = await AutoSyncCoordinator.canvasCookies(forHost: host)
                    let runner = CanvasSubmitSpikeRunner(session: .shared, baseURL: base, cookies: cookies)
                    await runner.run(courseID: ids[0], assignmentID: ids[1]) { line in
                        print(line)
                        Self.appendSubmitSpikeLog(line)
                    }
                }
            } else {
                print("LHF-SUBMIT abort: usage -LHFSubmitSpike <courseID> <assignmentID>")
            }
        }
        // `-LHFForgetDuoTrust`: stages a genuine PennKey + Duo re-login for
        // this launch. It deletes Duo's cookies (the remembered-device trust)
        // AND the live Canvas session cookies from the hidden login store
        // (the Keychain copy is untouched, so `-LHFAgeCanvasSession` still
        // ages it), and skips the pre-expiry and keepalive probes for this
        // process (`debugSkipSessionProbe`), so the aged clock goes straight
        // to a renewal that must submit the password and wait on a Duo push.
        // Without the session cookie deletion the hidden WebView's own live
        // `canvas_session` would redirect to the dashboard without touching
        // PennKey. Combine with `-LHFAgeCanvasSession`. Counts only; never a
        // cookie name, value or URL.
        if ProcessInfo.processInfo.arguments.contains("-LHFForgetDuoTrust") {
            debugSkipSessionProbe = true
            let canvasHost = canvasInstallation.host
            forgetDuoTrustTask = Task { @MainActor in
                let store = LoginDataStores.canvas.httpCookieStore
                let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
                    store.getAllCookies { continuation.resume(returning: $0) }
                }
                let duo = cookies.filter { Self.isDuoCookieDomain($0.domain) }
                for cookie in duo {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        store.delete(cookie) { continuation.resume() }
                    }
                }
                let sessions = cookies.filter {
                    CanvasSessionRenewer.isCanvasSessionCookie($0, canvasHost: canvasHost)
                }
                for cookie in sessions {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        store.delete(cookie) { continuation.resume() }
                    }
                }
                DebugRenewalLog.record(
                    "forgot duo trust: removed \(duo.count) duo cookies, \(sessions.count) canvas session cookies"
                )
            }
        }
        #endif

        if Self.shouldMigrateSharedRenewalSlot(
            foregroundAt: self.lastSilentRenewalAttemptAt,
            summary: self.lastSilentRenewalSummary,
            backgroundAt: self.lastBackgroundSilentRenewalAttemptAt
        ) {
            self.lastBackgroundSilentRenewalAttemptAt = self.lastSilentRenewalAttemptAt
            self.lastSilentRenewalAttemptAt = nil
            self.lastSilentRenewalAttemptOutcome = nil
            if let at = self.lastBackgroundSilentRenewalAttemptAt, !SharedDefaults.isTestRunner {
                UserDefaults.lhf.set(at.timeIntervalSince1970, forKey: Self.lastBackgroundSilentRenewalAttemptAtKey)
                UserDefaults.lhf.removeObject(forKey: Self.lastSilentRenewalAttemptAtKey)
                UserDefaults.lhf.removeObject(forKey: Self.lastSilentRenewalAttemptOutcomeKey)
            }
        }

        refreshCanvasSessionExpiredState()
        hasFinishedInit = true

        // Seeds Grade Watcher's automatic-exclusion set and shared-syllabus
        // profiles from whatever `courseKnowledge` survived from the
        // previous session (loaded above, before `gradeWatcher` even
        // existed), so a pass/fail lab reads as excluded and a pooled
        // syllabus weighting is offered from the very first frame — before
        // this launch's own `refreshCourseKnowledge()` has had a chance to
        // run. Placed at the very end of `init`: it reads `canvasItems`,
        // `enrolledCanvasCourses`, and `coursePreferences`, all of which are
        // only fully seeded by the blocks above.
        pushGradeWatcherFacts()

        // Starts the on-device sentence embedding's background load (if it
        // hasn't already started elsewhere) well before `ask` is ever
        // opened, rather than the student's first question being what
        // triggers a download that can take minutes — see
        // `SentenceEmbeddingProvider`'s doc comment. Guarded the same way
        // the ledger/shared-defaults choke points are: an unsandboxed
        // `swift test` run has no business kicking off a background asset
        // fetch, and `SentenceEmbeddingProviderTests` exercises this type
        // directly with an injected loader instead.
        if !SharedDefaults.isTestRunner {
            SentenceEmbeddingProvider.shared.warmUp()
        }
    }

    /// One-time-per-launch (but idempotent, and safe to re-run every launch)
    /// sweep that rewrites every stored course string — ledger rows,
    /// hidden/deleted sets, renames, and content decisions — through
    /// `CourseCode.parse`. Canvas descriptors like
    /// "BAN_CIS-2400-001 202630" used to fail to parse and get stored
    /// verbatim, both as ledger rows and as the preference keys below; a
    /// parser fix producing a clean code for them going forward does
    /// nothing for data already on disk, so the same course would
    /// otherwise go on appearing under both its raw registrar string and
    /// its clean code forever. Cheap at a student's few hundred rows, and
    /// re-running self-heals raw names that arrive later from an
    /// unmigrated device via sync.
    ///
    /// Called once from `init`, right after every stored property has an
    /// initial value and — crucially — before `store.currentAssignments()`
    /// seeds `canvasItems`/`gradescopeItems`/`moduleReadingItems` for this
    /// launch, so the ledger sweep below lands before anything reads it.
    /// See the call site's comment for why that ordering matters.
    private func normalizeStoredCourseNames() {
        let norm = { (name: String) -> String in CourseCode.parse(name).code }

        assignmentStore?.normalizeCourseNames(norm)

        // Re-keys hidden/deleted/renames/ids in one pass — every record now
        // lives in the `coursePreferences` blob, so this is the whole of what
        // the four per-map normalizations used to do. Variants of the same
        // course merge onto one record (collision rules in
        // `normalizeCourseKeys`), and a genuine change persists, refreshes the
        // widget's legacy projection, and pushes to the cloud mirror via
        // `didChange` — all wired before this runs in `init`.
        coursePreferences.normalizeCourseKeys(norm)

        // Collision rule: keep the decision with the most recent
        // `decidedAt` — the freshest choice (set via the Settings toggle)
        // is the one that should survive.
        var normalizedDecisions: [String: CourseContentDecision] = [:]
        for (oldKey, decision) in courseContentDecisions {
            let newKey = norm(oldKey)
            if let existing = normalizedDecisions[newKey], existing.decidedAt >= decision.decidedAt {
                continue
            }
            normalizedDecisions[newKey] = decision
        }
        if normalizedDecisions != courseContentDecisions {
            courseContentDecisions = normalizedDecisions
            CourseContentDecisionStore.save(courseContentDecisions)
            // `cloudPrefsMirror` is already constructed by the time `init`
            // calls this method, so the push IS possible here — same
            // "push at the point the local write happens" pattern as
            // `setCourseContentDecision` below, just running once at launch
            // instead of on a user action.
            if cloudSyncEnabled { cloudPrefsMirror.push(key: "courseContentDecisionsV1") }
        }
    }

    /// One-time repair for the Announcement Watcher extractor rewrite that
    /// added `ExtractedTaskKind`, `HeuristicAnnouncementExtractor
    /// .isLikelyInformational`, and `.mightContainTask`. The extractor this
    /// replaces had no notion of "informational, not a task" — it filed
    /// sentences like "the slides discussed today have been posted" as a
    /// graded assignment due 11:59 PM, which then showed up OVERDUE the
    /// moment midnight passed. Those wrong rows are already on disk, under
    /// `.canvasAnnouncement`, and the new extractor can only stop making
    /// that mistake going *forward* — it has no way to reach back and
    /// re-judge a row it never produced. So this sweeps them away instead,
    /// via `AssignmentStore.purgeIncomplete(source:)`, and lets the very
    /// next `syncAnnouncements()` re-derive `.canvasAnnouncement` from
    /// scratch with the corrected extractor.
    ///
    /// **Why `purgeIncomplete`, not `purge`.** A row the student had already
    /// ticked off is done work, not a live false positive sitting on the
    /// dashboard — deleting it out from under a completed checkbox would be
    /// exactly the "nothing the student did is ever lost" violation
    /// `AssignmentStore`'s header exists to rule out, for the sake of
    /// cleaning up rows that were never shown as done in the first place.
    ///
    /// `processedAnnouncementIDs` is cleared alongside the purge and for the
    /// same reason: every announcement this ratchet has already marked
    /// "seen" was seen by the OLD extractor, so leaving it in place would
    /// permanently hide those announcements from ever being re-parsed by the
    /// new one — the purge would remove the wrong rows, and nothing would
    /// ever put corrected ones back. Re-processing a whole announcement
    /// history once is the intended one-time cost here, not a bug; it's the
    /// same trade `LegacyStateMigration` and `normalizeStoredCourseNames()`
    /// make for their own one-time sweeps.
    ///
    /// Not folded into `LegacyStateMigration`: that type's version number is
    /// shared across unrelated migration steps (ledger completions, the
    /// per-course preference fold), and bumping it here would force every
    /// install through steps that have nothing to do with this repair. A
    /// second, feature-scoped version key keeps the two independent, the
    /// same reason `announcementExtractionVersionKey`'s own doc comment
    /// gives for not sharing `LegacyStateMigration.versionKey`.
    ///
    /// No `rebuildDashboardItems()` call here: `init` already calls it
    /// unconditionally once every stored property (including
    /// `announcementItems`, updated above this call) has its final value,
    /// so a second call here would just be redundant work on every cold
    /// launch, not a correctness requirement.
    ///
    /// Gated on the stored version the same way `LegacyStateMigration` gates
    /// its steps: only bumped once `store` was actually available to purge,
    /// so a launch where the ledger failed to open leaves the version
    /// unclaimed and gets a real second attempt on a later, working launch,
    /// rather than silently skipping the repair forever.
    private func repairAnnouncementExtractionIfNeeded(store: AssignmentStore) {
        let defaults = UserDefaults.lhf
        let storedVersion = defaults.integer(forKey: Self.announcementExtractionVersionKey)
        guard storedVersion < Self.announcementExtractionVersion else { return }

        let purged = store.purgeIncomplete(source: .canvasAnnouncement)
        if purged > 0 {
            reloadAnnouncementItems(from: store)
        }
        processedAnnouncementIDs = []
        defaults.removeObject(forKey: Self.processedAnnouncementIDsKey)
        defaults.removeObject(forKey: Self.announcementExtractionAttemptsKey)
        defaults.removeObject(forKey: Self.announcementExtractionBackoffUntilKey)
        // Everything is about to be read again, so no post is waiting out a
        // failed read any longer.
        defaults.removeObject(forKey: Self.edTaskRetryAfterKey)

        defaults.set(Self.announcementExtractionVersion, forKey: Self.announcementExtractionVersionKey)
    }

    /// One-time repair for the `.canvasModules` url fix: every row upserted
    /// before `moduleReadingAssignment` started setting `url` has `url: nil`
    /// on the ledger forever unless something re-fetches that course's
    /// Modules page. `moduleReadingURLVersionKey`'s own doc comment lays out
    /// why that isn't automatic for every course — briefly, a course with
    /// Canvas feed presence is never re-probed, so this fires the same
    /// fire-and-forget re-import `importReadingsIfNeeded` already uses for
    /// the Settings-toggle path, once, for every course with at least one
    /// url-less `.canvasModules` row.
    ///
    /// Deliberately not gated on the re-fetch actually succeeding — unlike
    /// `repairAnnouncementExtractionIfNeeded`'s synchronous ledger purge,
    /// `importReadingsIfNeeded` is fire-and-forget (no cookies, an
    /// unresolvable course id, or a lapsed session all no-op silently), and
    /// there is no synchronous result here to gate the version bump on. A
    /// launch where the re-fetch didn't actually happen is not worse off
    /// than before this repair existed: `SubmissionMatcher`'s title/due-date
    /// fallback still joins the row to its submission either way (see
    /// `resolvedCanvasAssignmentIDs`), so this is a nice-to-have — a more
    /// exact, structural join instead of a heuristic one — not a
    /// correctness fix that must land before the version is claimed.
    private func repairModuleReadingURLsIfNeeded() {
        let defaults = UserDefaults.lhf
        let storedVersion = defaults.integer(forKey: Self.moduleReadingURLVersionKey)
        guard storedVersion < Self.moduleReadingURLVersion else { return }

        let coursesNeedingRefetch = Set(moduleReadingItems.filter { $0.url == nil }.map(\.course))
        for courseKey in coursesNeedingRefetch {
            importReadingsIfNeeded(for: courseKey)
        }

        defaults.set(Self.moduleReadingURLVersion, forKey: Self.moduleReadingURLVersionKey)
    }

    /// First-run onboarding is required until both core data sources are connected.
    var needsOnboarding: Bool { !hasCompletedOnboarding }

    /// True until the mission panes have been shown once. Only ever consulted
    /// alongside `needsOnboarding` (see `RootView`), so a returning user can't
    /// be sent back through the pitch.
    var needsIntro: Bool { !hasSeenIntro }

    /// Marks the mission panes as shown — whether the user read all three or
    /// skipped them. Never cleared by `restartOnboarding()`.
    func completeIntro() {
        hasSeenIntro = true
        UserDefaults.lhf.set(true, forKey: Self.introSeenKey)
    }

    /// Per-instance test seam for `isUsingFixtureData`, memory-only. A test
    /// that wants fixture-data behaviour must NOT `enterPreviewMode()`: that
    /// persists `isPreviewMode` through `UserDefaults.lhf`, which every other
    /// suite's `AppState.init` reads, so a concurrently running suite would
    /// silently switch to fixture data for the length of the test (the
    /// shared-defaults trap in CLAUDE.md). Same shape as
    /// `cookieSessionExpiredOverrideForTesting`.
    private var fixtureDataOverrideForTesting: Bool?

    func forceFixtureDataForTesting(_ value: Bool?) {
        fixtureDataOverrideForTesting = value
    }

    /// True when the store is showing bundled fixtures rather than a real
    /// account: the reviewer-facing preview, or the DEBUG screenshot seam.
    /// Both need the same treatment everywhere the app would otherwise reach
    /// for the network or for Canvas-derived identifiers.
    var isUsingFixtureData: Bool {
        if let fixtureDataOverrideForTesting { return fixtureDataOverrideForTesting }
        if isPreviewMode { return true }
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-LHFDemoData")
        #else
        return false
        #endif
    }

    // MARK: Sign-up backlog
    //
    // The rule and its persistence live in the Kit (`SignupBacklog`,
    // `SignupBacklogStore`); this is only the wiring. The decision is taken in
    // two places, both beside the sync and neither inside it (`sync()` and
    // `syncGradescope` are the co-developer's and are deliberately untouched):
    //
    //  1. `init`, before the first rebuild: an install whose ledger already
    //     holds feed rows is an existing install, and is recorded as "never
    //     hide anything" (`recordSignupBacklogForExistingInstallIfNeeded`).
    //  2. `rebuildDashboardItems`, before its filter runs: the first rebuild
    //     that finds feed items on an install that is still undecided is the
    //     sign-up moment (`recordSignupBacklogAtFirstFeedIfNeeded`). For a new
    //     student that is the rebuild `sync()` makes straight after its first
    //     reconcile, with no suspension point in between.
    //
    // Then the one filter that applies it, and the student's way back to the
    // withheld work.

    /// Ids of the bundled sample rows (preview mode, the DEBUG demo). Never
    /// evidence that this install has seen a real feed.
    private static let sampleDataIDs: Set<String> = Set(SampleData.items().map(\.assignment.id))

    /// The rule as decided, whatever the "show" switch says; nil when nothing
    /// is ever hidden: before the first feed items, on an existing install, in
    /// preview or demo mode, and in any test that did not opt in.
    private var decidedSignupBacklog: SignupBacklog? {
        guard !isUsingFixtureData else { return nil }
        return signupBacklogStore?.decidedBacklog
    }

    /// Placement 1: called from `init` before the first
    /// `rebuildDashboardItems()`, while the ledger is exactly as the previous
    /// launch left it. An existing install must see no change at all, so it is
    /// recorded as "never hide". Two things prove an install is existing, and
    /// either is enough:
    ///
    ///  - **The ledger already holds feed rows.** An empty ledger proves
    ///    nothing: that may be a student who has not synced yet, who stays
    ///    undecided and is decided later by placement 2.
    ///  - **It is the first launch of a build with this feature, and onboarding
    ///    was already complete, outside preview mode.** This catches the
    ///    existing install whose ledger is empty (the store fell back to memory,
    ///    every row aged out, the feed was empty). It must be the first launch
    ///    and only the first: onboarding does not wait for the first sync to
    ///    succeed (`connectCanvas` returns once the feed URL is captured and
    ///    `sync()` swallows its errors), so a new student can finish onboarding
    ///    with an empty ledger when the connect-time and hand-off syncs both
    ///    fail, and then relaunch. On that later launch `hasCompletedOnboarding`
    ///    is true, and read every time it would classify them as existing with
    ///    their whole backlog still to arrive. A fresh install's first launch has
    ///    onboarding incomplete (it only completes on the last step, after the
    ///    Canvas sync), so it can never match, and the marker (written here,
    ///    whatever the outcome) switches the clause off for every launch after.
    ///
    /// Preview mode is excluded because `enterPreviewMode` marks onboarding
    /// complete too: a student who previews first is a new student.
    ///
    /// Deliberately not gated on `isUsingFixtureData`, unlike placement 2. The
    /// ledger never holds preview or demo rows (and `holdsFeedRows` ignores the
    /// sample ids in case one ever leaks), so rows here are real, and a real
    /// student whose phone happens to be in persisted preview mode when this
    /// build installs is still an existing install if their ledger says so.
    /// This path can only ever record "never hide", the safe direction.
    func recordSignupBacklogForExistingInstallIfNeeded() {
        guard let backlogStore = signupBacklogStore else { return }
        let firstLaunch = backlogStore.claimFirstLaunch()
        let onboardingComplete = signupBacklogPersistedFlagsOverride?.complete ?? hasCompletedOnboarding
        let inPreview = signupBacklogPersistedFlagsOverride?.inPreview ?? isPreviewMode
        // A ledger that cannot be read answers neither yes nor no. `false`
        // would be "no feed rows, so a new student", and that conclusion is
        // not the failure's to draw; the decision is left for a launch that can
        // read, and `signupBacklogDecisionDeferred` keeps placement 2 from
        // taking it in the meantime. Evaluated lazily, as before: the scan runs
        // only on the launches that need it.
        var ledgerUnreadable = false
        func ledgerHoldsFeedRows() -> Bool {
            guard let store = assignmentStore else { return false }
            guard let holds = store.holdsFeedRows(ignoring: Self.sampleDataIDs) else {
                ledgerUnreadable = true
                return false
            }
            return holds
        }
        backlogStore.recordExistingInstallIfUndecided(
            preDatesFeature: firstLaunch && onboardingComplete && !inPreview,
            ledgerHoldsFeedRows: ledgerHoldsFeedRows()
        )
        if ledgerUnreadable { signupBacklogDecisionDeferred = true }
    }

    /// Placement 2: called from `rebuildDashboardItems()` just before its
    /// filter, so the cutoff it records is applied in that same rebuild. Acts
    /// only on an install that is still undecided after `init`'s check, when
    /// this is not preview or demo mode, and when at least one real feed pool
    /// has something in it. By then `init` has already classified every install
    /// whose ledger held rows, so non-empty pools on an undecided install can
    /// only be items that arrived since launch: a first sign-up.
    private func recordSignupBacklogAtFirstFeedIfNeeded(now: Date) {
        guard !isUsingFixtureData,
              !signupBacklogDecisionDeferred,
              let backlogStore = signupBacklogStore,
              backlogStore.decision == .undecided,
              !(canvasItems.isEmpty && gradescopeItems.isEmpty
                && moduleReadingItems.isEmpty && announcementItems.isEmpty)
        else { return }
        backlogStore.recordSignupIfUndecided(at: now)
    }

    /// "show" / "hide" on the prev tab's backlog line.
    func setSignupBacklogRevealed(_ revealed: Bool) {
        guard let backlogStore = signupBacklogStore, revealed != signupBacklogRevealed else { return }
        backlogStore.isRevealed = revealed
        signupBacklogRevealed = revealed
        rebuildDashboardItems()
    }

    /// `pool` without the work the dashboard is withholding, for readers that
    /// build their own pool from the raw arrays (the assistant) and would
    /// otherwise answer "what's overdue" with the very items the dashboard hid.
    func droppingSignupBacklog(_ pool: [Assignment]) -> [Assignment] {
        guard !signupBacklogRevealed, let backlog = decidedSignupBacklog else { return pool }
        return pool.filter { !backlog.hides($0, isFinished: isCompleted($0)) }
    }

    /// `announcementItems` without the finds the dashboard keeps off itself
    /// (`isHiddenAnnouncementTask`), for readers that build their own pool from
    /// the raw arrays (the assistant, both paths) and would otherwise answer
    /// "what's overdue" with work the dashboard no longer shows (2026-10-19).
    /// A completed find is kept so ask still knows it was done; only an
    /// unfinished one the rule hides goes. Display and answering only: the
    /// ledger rows are untouched.
    ///
    /// The rule is asked of the feed date (`dueAt`), not the student's edit
    /// (`effectiveDueDate(for:)`), on purpose: the context document keeps the
    /// feed date because `docs/PRIVACY.md` promises due-date edits never leave
    /// the phone, and whether a card is in the document must not betray one.
    /// The cost is that a task the student moved into the future is hidden
    /// from ask once its feed date passes, as before the merge.
    ///
    /// The effect on the server path's context document is that it changes once
    /// when a find expires, exactly as it would if the row had been edited. It
    /// does not make the document read a clock (the byte-stability trap): the
    /// clock is read here, in assembly, and the document builder is unchanged.
    func announcementItemsStillOpen(now: Date = Date()) -> [Assignment] {
        let postDates = announcementPostDates(for: announcementItems)
        return announcementItems.filter { item in
            // A task a fact created that was undone or withdrawn is not open.
            if factHiddenRowIDs.contains(item.id) { return false }
            return isCompleted(item) || !Self.isHiddenAnnouncementTask(
                item, dueAt: item.dueAt, postedAt: postDates.postedAt(for: item),
                firstSeenAt: postDates.firstSeenAt(for: item),
                examEnd: registrarExamEnd(for: item, dueAt: item.dueAt), now: now
            )
        }
    }

    /// Test seam: `rebuildDashboardItems()` is private, and the sign-up
    /// decision and filter are part of it. A test that has reconciled a feed
    /// through the instance's store and put the result in `canvasItems` calls
    /// this in place of the rest of `sync()` (which rebuilds right after its
    /// reconcile). `now` is the moment the rebuild runs, and so the sign-up
    /// moment if this is the one that decides.
    func rebuildDashboardItemsForTesting(now: Date = Date()) {
        rebuildDashboardItems(now: now)
    }

    /// True once the Canvas calendar feed has been captured automatically.
    var isCanvasConnected: Bool { !canvasICSURL.isEmpty }

    /// True when there's an actual Canvas login session for Grade Watcher's
    /// cookie-authenticated REST calls to use. Deliberately NOT
    /// `isCanvasConnected` (`!canvasICSURL.isEmpty`): that's true for BOTH
    /// Canvas connection paths — the in-app institutional login, which captures the
    /// cookie session Grade Watcher needs, AND a manually pasted calendar feed
    /// link (docs/CANVAS_LOGIN_HARDENING.md item 3b), which carries no cookies
    /// at all — so it can't tell the one path Grade Watcher can work on apart
    /// from the one where every fetch would fail.
    ///
    /// Fixture/preview mode short-circuits to true because Grade Watcher runs
    /// entirely off bundled sample data there, never the network, and preview
    /// is the only way through the app for someone who can't pass school SSO —
    /// notably an App Store reviewer (see `isUsingFixtureData`).
    ///
    /// `canvasSessionExpired` also counts as available — the same
    /// cookies-or-expired test `DiagnosticsReport.canvasConnectPath` uses.
    /// An expired session means a cookie login DID happen at some point, and
    /// Grade Watcher's own "Reconnect Canvas" affordance is where that gets
    /// fixed; treating expiry as unavailable would hide the one screen that
    /// can recover it.
    var canUseGradeWatcher: Bool {
        if isUsingFixtureData { return true }
        return hasCanvasCredentials || canvasSessionExpired
    }

    /// True when there's SOME Canvas credential this app could actually
    /// authenticate a REST call with: a usable personal access token (see
    /// `canvasAccessTokenOnFile`/`CanvasAccessTokenStore`) OR a persisted
    /// cookie session. Before the access token existed, every one of this
    /// property's callers (`canUseGradeWatcher` above,
    /// `AutoSyncCoordinator.refreshCanvasGrades`, `GradeWatcherView`'s
    /// refresh, `DiagnosticsReport`) hand-rolled its own
    /// `!SessionCookieStore.load(service: .canvas).isEmpty` check; a token
    /// that authenticates a fetch with an EMPTY cookie array (the case a
    /// cookie-only-aged-out, still-tokened session is in) would have made
    /// every one of those checks wrong on its own, and five copies of the
    /// same fix is how they drift apart later. Deliberately says nothing
    /// about fixture/preview mode — every caller that cares already
    /// special-cases `isUsingFixtureData` itself (see `canUseGradeWatcher`
    /// immediately above), so this stays a pure "is there a credential"
    /// question.
    var hasCanvasCredentials: Bool {
        canvasAccessTokenBearer != nil || !SessionCookieStore.load(service: .canvas).isEmpty
    }

    /// The Canvas access token this instance should currently treat as on
    /// file: the test seam (`forceCanvasAccessTokenForTesting`) when a test
    /// has set one, otherwise whatever `CanvasAccessTokenStore` actually has
    /// persisted in the real, process-wide Keychain item. Never filtered by
    /// usability here — that's each caller's own job with its own `now`, so
    /// this stays a plain, time-independent accessor.
    private var canvasAccessTokenOnFile: CanvasAccessToken? {
        if let forcedCanvasAccessTokenForTesting { return forcedCanvasAccessTokenForTesting }
        return FeatureFlags.canvasAccessTokenValue { CanvasAccessTokenStore.load() }
    }

    /// The bearer secret to hand a Canvas client's `accessToken:` parameter
    /// — `canvasAccessTokenOnFile`'s token when it's still usable as of now,
    /// `nil` otherwise, in which case every client falls straight back to
    /// cookies exactly as it did before this feature existed (see
    /// `CanvasAuth.apply` in the Kit). Every Canvas client this file
    /// constructs is threaded through this ONE property rather than each
    /// call site reaching for `CanvasAccessTokenStore.bearer()` directly, so
    /// the test seam above actually reaches this instance's real Canvas
    /// fetches, not only the credential-presence checks above.
    var canvasAccessTokenBearer: String? {
        let now = Date()
        guard let token = canvasAccessTokenOnFile, CanvasAccessTokenPolicy.isUsable(token, now: now) else { return nil }
        return token.token
    }

    /// One privacy-safe line describing the Canvas access token on file —
    /// `DiagnosticsReport`'s only window into this feature. Never the
    /// secret itself (`CanvasAccessTokenStore`'s own doc comment: not even
    /// at debug level) — only whether a usable one exists and, when it does
    /// and carries a real expiry, how many days are left on it.
    var canvasAccessTokenDiagnosticDescription: String {
        let now = Date()
        guard let token = canvasAccessTokenOnFile, CanvasAccessTokenPolicy.isUsable(token, now: now) else {
            return "absent"
        }
        guard let expiresAt = token.expiresAt else {
            // Canvas allows a null expiration for some account types
            // (`CanvasAccessTokenPolicy.isUsable`'s doc comment) — there is
            // no day count to report, but the token is very much present.
            return "present (no expiry)"
        }
        let daysLeft = max(0, Int(expiresAt.timeIntervalSince(now) / 86_400))
        return "present, \(daysLeft) days left"
    }

    /// Test seam mirroring `forceCanvasSessionConfirmedDeadForTesting()`
    /// below exactly — see that property's doc comment for the
    /// shared-`UserDefaults` leak (there) this avoids the Keychain
    /// equivalent of (here): `nil` is the default and means "read
    /// `CanvasAccessTokenStore`'s real, process-wide Keychain item as
    /// normal"; production code never calls the setter below, so this is
    /// inert outside tests.
    private var forcedCanvasAccessTokenForTesting: CanvasAccessToken?

    /// Test seam: makes `hasCanvasCredentials`, `canvasAccessTokenBearer`,
    /// and `canvasSessionExpired`'s recompute behave as though `token` (or,
    /// passed `nil`, "no token at all") were the persisted Canvas access
    /// token — WITHOUT writing the real, process-wide Keychain item
    /// `CanvasAccessTokenStore` owns. A real write here would repeat
    /// exactly the bug `forceCanvasSessionConfirmedDeadForTesting()`'s doc
    /// comment records for `UserDefaults.lhf` (CLAUDE.md's "Seeding a
    /// persisted flag..." trap): Swift Testing runs suites concurrently by
    /// default, so every OTHER `AppState` instance any concurrently-running
    /// suite constructs in the same process would read the same real
    /// Keychain item this test just wrote. A memory-only seam on this one
    /// instance cannot leak across suites the way a real Keychain write
    /// would.
    func forceCanvasAccessTokenForTesting(_ token: CanvasAccessToken?) {
        forcedCanvasAccessTokenForTesting = token
    }

    /// Test seam mirroring `forcedCanvasAccessTokenForTesting` above exactly,
    /// for the OTHER half of `refreshCanvasSessionExpiredState()`'s
    /// Keychain-derived input: `SessionCookieStore.isExpired(service: .canvas)`.
    /// `nil` is the default ("read the real, process-wide Keychain item as
    /// normal"); production code never calls the setter below, so this is
    /// inert outside tests.
    private var cookieSessionExpiredOverrideForTesting: Bool?

    /// Test seam: makes `canvasSessionExpired`'s recompute behave as though
    /// `value` (or, passed `nil`, "read the real Keychain state") were
    /// `SessionCookieStore.isExpired(service: .canvas)`'s answer — WITHOUT
    /// writing the real, process-wide `SessionCookieStore` Keychain item.
    ///
    /// A real write here (`SessionCookieStore.save`/`.merge(_:service: .canvas)`
    /// with a stale/fresh cookie, then `.clear()` on cleanup) is exactly the
    /// bug `forceCanvasSessionConfirmedDeadForTesting()`'s doc comment
    /// records for `UserDefaults.lhf` (CLAUDE.md's "Seeding a persisted flag
    /// through `UserDefaults.lhf` in a test is not hermetic even with
    /// backup-and-restore" trap, the `FirstLaunchHoldDashboardTests`
    /// incident) — except worse, because Swift Testing's `.serialized` on
    /// ONE suite only protects that suite's own tests from racing each
    /// other; it does nothing to stop a DIFFERENT, unserialized suite from
    /// writing the same shared Keychain item concurrently. That is exactly
    /// what happened on Olisa's Mac, 2026-09-21:
    /// `CanvasTokenWiringTests.swift` — itself `.serialized`, but for its
    /// OWN tests, and with no reason to think of itself as touching this
    /// item at all, since it exists to test access-token wiring — called
    /// `SessionCookieStore.save([staleCookie], service: .canvas)` to set up
    /// its own fixture, and every `AppState.init` in the
    /// CONCURRENTLY-RUNNING, ALSO-`.serialized` `SessionCookieStoreTests`
    /// suite that happened to construct inside that write's window read a
    /// cookie session that looked expired, failing "a calendar-link-only
    /// install … cannot use Grade Watcher" nondeterministically — every run
    /// in the full suite, passing alone every time. Two suites can each be
    /// internally `.serialized` and still race each other freely; that
    /// attribute only ever protects a suite from its own tests, never from
    /// a completely different suite it has no way to even know exists. A
    /// memory-only seam on one instance cannot leak across suites the way a
    /// real Keychain write — cleaned up or not — already proved it can.
    func forceCanvasCookieSessionExpiredForTesting(_ value: Bool?) {
        cookieSessionExpiredOverrideForTesting = value
    }

    /// True when Gradescope was connected and its server has stopped
    /// recognising this phone, so the dashboard should say so with one
    /// reconnect line (`ContentView`). Gradescope's own "half your work"
    /// state, "never connected", is deliberately NOT this: Gradescope is
    /// optional (onboarding lets a student skip it), and a line that nagged
    /// every student who skipped it would be a banner for a choice, not a
    /// fault. Until 2026-10-27 this was `!isUsingFixtureData &&
    /// !isGradescopeConnected` and nothing read it; giving it its first reader
    /// with that meaning would have put "reconnect gradescope" on every
    /// Canvas-only install.
    ///
    /// Needs `isGradescopeConnected` too: an explicit disconnect resets the
    /// verdict (`setGradescopeConnected`), and the Profile row already says
    /// "not connected" for a student who never connected.
    ///
    /// Explicitly excludes `isUsingFixtureData`: preview mode is the ONE path
    /// through this app for someone who cannot pass Penn SSO, notably an App
    /// Store reviewer, and it renders entirely off bundled fixtures. A
    /// reviewer must never be shown a reconnect nag for a service the demo
    /// never had.
    var needsGradescopeConnection: Bool {
        !isUsingFixtureData && isGradescopeConnected && gradescopeNeedsReauth
    }

    /// True when Canvas is connected only by a pasted calendar feed link
    /// (docs/CANVAS_LOGIN_HARDENING.md item 3b) — a real connection for the
    /// dashboard's timeline, but one with no cookie session behind it, so
    /// automatic submission tracking, Canvas Scan and Grade Watcher are all
    /// silently unavailable. `canUseGradeWatcher` already draws exactly this
    /// line (see its doc comment): true for a cookie session OR fixture/
    /// preview mode, false for a link-only connection. So this needs no
    /// separate preview guard of its own — a reviewer in preview mode has
    /// `canUseGradeWatcher == true`, which alone makes this `false` without
    /// re-deriving `isUsingFixtureData` a second time. Duplicating the guard
    /// here would not be wrong, just redundant, and redundant guards are how
    /// two copies of the same rule quietly drift apart later.
    var canvasIsLinkOnly: Bool {
        isCanvasConnected && !canUseGradeWatcher
    }

    /// True when the Canvas login *session* (the cookie-authed one, used for
    /// automatic submission detection and Canvas Scan — see
    /// `AutoSyncCoordinator.refreshCanvasGrades`) has gone stale and needs a
    /// fresh login. Deliberately DISTINCT from `isCanvasConnected`
    /// (`!canvasICSURL.isEmpty`): the two are orthogonal, since the ICS
    /// calendar feed keeps working on its own token long after the cookie
    /// session that originally captured it has expired, and a user who
    /// pasted their feed link manually (docs/CANVAS_LOGIN_HARDENING.md item
    /// 3b) never had a cookie session to expire in the first place — that
    /// user must never see a reconnect nag. Refreshed from
    /// `SessionCookieStore`'s Keychain state, not from any single failed
    /// fetch, so it can't get stuck true after a successful reconnect or
    /// stuck false for a feed-only user (docs/CANVAS_LOGIN_HARDENING.md item 3d).
    ///
    /// As of the sticky-dead-state fix below, this is no longer PURELY
    /// Keychain-derived: `refreshCanvasSessionExpiredState()` ORs in
    /// `canvasSessionConfirmedDead` too. That's necessary, not a
    /// contradiction of the paragraph above — see that property's doc
    /// comment for the failure mode this closes (a session dead server-side
    /// but still Keychain-fresh, which used to produce no banner and no
    /// recovery path at all) and for exactly how the "can't get stuck true"
    /// guarantee is preserved despite the flag being sticky.
    @Published private(set) var canvasSessionExpired = false

    /// Sticky, persisted "the Canvas session has been CONFIRMED dead
    /// server-side" signal — the second input to `canvasSessionExpired`,
    /// alongside the purely Keychain-derived staleness check above.
    ///
    /// The bug this exists to close (confirmed on a real device): a Canvas
    /// session can die server-side while at least one persisted Keychain
    /// cookie still looks fresh by `SessionCookieStore.isExpired`'s
    /// client-side clock check. When that happens, the grades fetch 401s on
    /// every launch, `GradeWatcherStore.isSessionExpired` flips true in
    /// memory, a silent renewal is attempted and fails at the SSO wall
    /// (`CanvasSessionRenewer.Outcome.timedOut` /
    /// `.landedOnLoginPage`) — but none of that ever reached
    /// `canvasSessionExpired`, so the reconnect banner never showed and
    /// automatic submission detection died silently with no recovery path.
    /// `canvasSessionConfirmedDead` is the durable record of that server-side
    /// proof, set from a failed silent-renewal attempt (a real network round
    /// trip against Penn's IdP, not a guess) rather than from the Keychain's
    /// own clock-based heuristic.
    ///
    /// Persisted through `UserDefaults.lhf` (`canvasSessionConfirmedDeadKey`)
    /// so a relaunch doesn't lose the proof and go back to showing nothing —
    /// but deliberately NOT mirrored through `cloudPrefsMirror`, since a dead
    /// session on this device says nothing about the session on another one.
    ///
    /// Being sticky is exactly why `canvasSessionExpired`'s own doc comment
    /// can still promise it "can't get stuck true after a successful
    /// reconnect": this flag is cleared — via `setCanvasSessionConfirmedDead`
    /// — on every path that re-proves the session is alive or moot: a
    /// `.renewed` silent-renewal outcome, a Grade Watcher refresh that
    /// actually advanced `lastRefreshed` (a real course fetch that could only
    /// have succeeded with a live session), `disconnectCanvas()` (nothing to
    /// reconnect once signed out), and a fresh interactive login capturing
    /// new cookies (`noteCanvasLoginSessionCaptured()`). `.notAttempted` and
    /// `.abortedByLoginPane` outcomes prove nothing either way and leave it
    /// unchanged — see `confirmedDeadAfterRenewal(current:outcome:)`.
    private var canvasSessionConfirmedDead: Bool

    /// Single write path for `canvasSessionConfirmedDead` — every mutation
    /// goes through here so the persisted copy in `UserDefaults.lhf` can
    /// never drift from the in-memory value.
    private func setCanvasSessionConfirmedDead(_ value: Bool) {
        canvasSessionConfirmedDead = value
        guard persistsConfirmedDeadFlag else { return }
        UserDefaults.lhf.set(value, forKey: Self.canvasSessionConfirmedDeadKey)
    }

    /// Normally true. `noteRenewalOutcomeForTesting` flips it off for the
    /// duration of one call so a test-driven `.needsDuo` (which marks the
    /// session dead) never reaches the shared defaults domain. Persisting it
    /// there is exactly the trap CLAUDE.md records under
    /// `FirstLaunchHoldDashboardTests`: every `AppState.init` in every suite
    /// running ALONGSIDE reads a dead session, and restoring the key on the
    /// way out protects only the suites that run AFTER. On Olisa's Mac
    /// (2026-09-21) that showed up as `SessionCookieStoreTests`' calendar-
    /// link-only case failing in a full run and passing alone.
    private var persistsConfirmedDeadFlag = true

    /// Test seam: flips the in-memory `canvasSessionConfirmedDead` WITHOUT
    /// the persisted copy, so a test can make `canvasSessionExpired` (and
    /// with it `canUseGradeWatcher`) read true for one `AppState` instance
    /// only. `FirstLaunchHoldDashboardTests` used to seed the persisted flag
    /// through `UserDefaults.lhf` instead, which looked hermetic -- it backed
    /// the key up and restored it -- and was not: `UserDefaults.lhf` is
    /// process-wide under `swift test`, suites run in parallel, and every
    /// `AppState.init` in any other suite that landed inside that window
    /// read a confirmed-dead Canvas session, engaged the first-launch hold,
    /// and hid its fixtures' overdue items. Ten assertions in four unrelated
    /// suites (dedup, Done tab, ledger scenarios, the cookie store) failed
    /// at once on 2026-09-10 with no grade code in their stacks; two green
    /// runs before that were scheduling luck. A memory-only seam cannot leak
    /// across suites. Deliberately not a parameter on `init`: production
    /// callers have no business choosing this, and the one write path above
    /// stays the only one that persists.
    func forceCanvasSessionConfirmedDeadForTesting() {
        canvasSessionConfirmedDead = true
    }

    // MARK: - The Canvas login is gone (cookies removed after a login)

    /// True once this install has captured a Canvas login cookie session at
    /// least once, and until the student disconnects Canvas. It is the one
    /// fact `SessionCookieStore.isExpired` cannot supply: that check reads
    /// `false` both for "never had a session" (a pasted calendar link, a
    /// fresh install) and for "had one and the whole item was deleted", so on
    /// its own it cannot tell a student who has nothing to refresh from one
    /// whose login vanished.
    ///
    /// **The bug this closes.** `GradeWatcherView.performRefresh` removes the
    /// whole Canvas cookie item when a fetch comes back session-expired (and
    /// the DEBUG "simulate canvas logout" does the same). Nothing was left for
    /// `isExpired` to call stale, so `canvasSessionExpired` went to `false`:
    /// no "needs a refresh" banner, no renew-on-open (the saved PennKey
    /// password never used), and every cookie-gated fetch quietly stopped
    /// while the cookieless calendar feed kept the dashboard looking alive.
    /// On Marco's phone that lasted from 2026-10-10 to 2026-10-18:
    /// `edTabCheckedAtByCanvasCourseV1` frozen at Oct 10 and no renewal-log
    /// entry after it.
    ///
    /// Set when a login or a renewal has just saved cookies
    /// (`noteCanvasLoginSessionCaptured()`, a `.renewed` outcome), cleared by
    /// `disconnectCanvas()`. Persisted under `canvasLoginCapturedKey`; see
    /// that key for the legacy resolution at `init`.
    private(set) var canvasLoginEverCaptured: Bool

    /// Single write path for `canvasLoginEverCaptured`. The persisted write is
    /// skipped under the test runner: `UserDefaults.lhf` is process-wide
    /// there, and a `true` written by one suite would make every
    /// concurrently constructed `AppState` in another suite read "logged in
    /// before", which is exactly the shared-defaults leak CLAUDE.md records
    /// for `canvasSessionConfirmedDead` (the `FirstLaunchHoldDashboardTests`
    /// incident). In tests the in-memory value is still real, so a test sees
    /// the transitions on its own instance.
    private func setCanvasLoginEverCaptured(_ value: Bool) {
        canvasLoginEverCaptured = value
        guard !SharedDefaults.isTestRunner else { return }
        UserDefaults.lhf.set(value, forKey: Self.canvasLoginCapturedKey)
    }

    /// Pure resolution of `canvasLoginEverCaptured` at `init`: a stored value
    /// wins, whichever way it points. With none (a build that predates the
    /// flag), the phone's own evidence decides, lazily so that a stored value
    /// never costs a Keychain read: `init` passes "a PennKey password is
    /// saved, or the stay-signed-in offer was already shown, or Canvas cookies
    /// are saved". The first two are only ever true after an interactive
    /// Canvas login at Penn; the third covers an install that never got the
    /// offer. A pasted-link install has none of the three, so it stays
    /// `false`. `nonisolated` for the reason `tokenIsHealthyEnoughToSkipExpiryCheck`
    /// gives.
    nonisolated static func resolveCanvasLoginEverCaptured(stored: Bool?, legacyEvidence: () -> Bool) -> Bool {
        if let stored { return stored }
        return legacyEvidence()
    }

    /// Pure decision behind the third input to `canvasSessionExpired`: the
    /// Canvas login is missing. All four must hold:
    /// - Canvas is connected (a feed URL is saved);
    /// - this is not preview or fixture data, which has no session to lose
    ///   and must never show a reviewer a refresh banner;
    /// - the install has captured a login before (`canvasLoginEverCaptured`),
    ///   which is what excludes a pasted-calendar-link-only install and a
    ///   fresh install, neither of which ever had a session; and
    /// - no Canvas cookies are saved at all. Saved-but-stale is
    ///   `SessionCookieStore.isExpired`'s case and already raises the banner.
    ///
    /// The wrong fix is making `isExpired` return `true` for "nothing saved":
    /// it would show the refresh banner on the pasted-link and fresh installs
    /// above, whose only difference from a lost login is this flag.
    nonisolated static func isCanvasLoginMissing(
        isCanvasConnected: Bool,
        isUsingFixtureData: Bool,
        everCaptured: Bool,
        hasSavedCookies: Bool
    ) -> Bool {
        isCanvasConnected && !isUsingFixtureData && everCaptured && !hasSavedCookies
    }

    /// Per-instance stand-in for the two process-wide reads the rule makes
    /// (`canvasICSURL`, the Keychain cookie item). `nil` is the default and
    /// means "read the real ones".
    private var canvasLoginMissingInputsOverrideForTesting: (isCanvasConnected: Bool, hasSavedCookies: Bool)?

    /// The rule above with this instance's real inputs. The cheap in-memory
    /// guards run first so the common case (no login captured yet, or preview
    /// data) never reads the Keychain. Under the test runner with no
    /// override the answer is `false` without reading anything: the feed URL
    /// and the cookie item are shared by every suite in the process, and one
    /// suite's save or clear must not be able to turn another suite's
    /// `AppState` into an expired one (the same reasoning as
    /// `forceCanvasCookieSessionExpiredForTesting`).
    private var canvasLoginIsMissing: Bool {
        guard canvasLoginEverCaptured, !isUsingFixtureData else { return false }
        let connected: Bool
        let hasCookies: Bool
        if let canvasLoginMissingInputsOverrideForTesting {
            connected = canvasLoginMissingInputsOverrideForTesting.isCanvasConnected
            hasCookies = canvasLoginMissingInputsOverrideForTesting.hasSavedCookies
        } else if SharedDefaults.isTestRunner {
            return false
        } else {
            connected = isCanvasConnected
            hasCookies = SessionCookieStore.hasSavedCookies(service: .canvas)
        }
        return Self.isCanvasLoginMissing(
            isCanvasConnected: connected,
            isUsingFixtureData: isUsingFixtureData,
            everCaptured: canvasLoginEverCaptured,
            hasSavedCookies: hasCookies
        )
    }

    /// Test seam: pins `canvasLoginIsMissing`'s two process-wide inputs for this
    /// instance only, with no write to the shared Keychain or defaults. Pass
    /// `nil` to go back to the real reads. Pair it with
    /// `forceCanvasCookieSessionExpiredForTesting(false)` so the aged-cookie
    /// half of the recompute is pinned too and the test sees only this rule.
    func forceCanvasLoginMissingInputsForTesting(isCanvasConnected: Bool, hasSavedCookies: Bool) {
        canvasLoginMissingInputsOverrideForTesting = (isCanvasConnected, hasSavedCookies)
    }

    /// Test seam: sets `canvasLoginEverCaptured` through the same resolution
    /// `init` uses, in memory only, as though the persisted value were
    /// `stored` and the phone's legacy evidence were `legacyEvidence`.
    func forceCanvasLoginHistoryForTesting(stored: Bool?, legacyEvidence: Bool) {
        canvasLoginEverCaptured = Self.resolveCanvasLoginEverCaptured(stored: stored) { legacyEvidence }
    }

    // MARK: - Stay signed in (PennKey auto-login)

    /// Settings → "stay signed in". Off by default (Penn blocks Canvas
    /// access tokens for students, and the owner's decision to store a
    /// PennKey password at all — CLAUDE.md's "stay signed in" entry — is
    /// deliberately opt-in, never a default flip). True only after the
    /// student has typed their PennKey username and password into
    /// `PennKeyCredentialsSheet` and tapped save (`enableStayLoggedIn`).
    @Published private(set) var stayLoggedInEnabled: Bool

    /// `nil` when nothing is known to be wrong. Set by `noteAutoLoginRejected()`
    /// after a single failed auto-login attempt (a fill-and-submit that
    /// landed back on the login form instead of Duo/Canvas) — the whole
    /// point of stopping after exactly one failure, rather than retrying, is
    /// that PennKey/Duo accounts lock out after a small number of
    /// consecutive wrong passwords, and a background loop must never be the
    /// thing that locks a student out of their own PennKey. Cleared ONLY by
    /// `enableStayLoggedIn()` — the student re-entering the password is the
    /// one and only signal this is allowed to trust that the old failure no
    /// longer applies. Deliberately NOT cleared by a `.renewed` outcome
    /// elsewhere in the app: a plain cookie-only renewal (still-live IdP
    /// session cookies, no credential submission at all) succeeding proves
    /// nothing about whether the STORED PASSWORD is actually correct, and
    /// clearing this on that evidence would silently re-arm auto-login to
    /// resubmit the same still-wrong password on some later expiry — exactly
    /// the repeated-wrong-password shape this flag exists to prevent. (An
    /// earlier draft of this feature had a `noteAutoLoginSucceeded()` that
    /// cleared this on every `.renewed` outcome; removed for that reason.)
    @Published private(set) var autoLoginDisabledReason: String?

    /// Latched true the moment a renewal's PennKey submission is ACCEPTED
    /// but the chain lands on Duo instead of Canvas
    /// (`CanvasSessionRenewer.Outcome.needsDuo`) — the password is right,
    /// only a human tapping through Duo can finish signing in. Distinct from
    /// `autoLoginDisabledReason`: that flag means "the password itself is
    /// wrong, stop trying it"; this one means "the password is fine, but the
    /// SILENT path can't get past Duo, so stop trying it silently" — the
    /// student can still finish the job themselves through the visible login
    /// pane, which is exactly what `canAutoLogin` (as opposed to
    /// `canAutoLoginSilently`) staying true while this is set is for.
    /// Cleared by `noteCanvasLoginSessionCaptured()` (a real login, through
    /// Duo or otherwise, just completed), `enableStayLoggedIn()` and
    /// `disableStayLoggedIn()` (both already reset every other auto-login
    /// flag for the same reasons their own doc comments give).
    @Published private(set) var autoLoginAwaitingDuo: Bool

    /// When the Duo latch was set (nil when unset or from an older build).
    private(set) var autoLoginAwaitingDuoSince: Date?

    /// True once this process has started a foreground renewal. A latched
    /// Duo wait allows one push-capable foreground try per cold open, so
    /// this starts false and is never reset.
    private var madeForegroundRenewalThisProcess = false

    /// Set for the length of one attempt that the Duo-retry rule allowed to
    /// offer the saved password although the latch is set.
    private var duoRetryGrantedForThisAttempt = false
    /// Whether the one-time post-login "want Smooth to remember your
    /// PennKey password?" offer has already been shown. That offer is gone
    /// since 2026-10-23 (see `hasOfferedStayLoggedInKey`); the value is only
    /// read, as legacy evidence of an earlier login.
    @Published private(set) var hasOfferedStayLoggedIn: Bool

    /// True only when auto-login actually has something usable to do:
    /// the toggle is on, a credential pair is actually on file (the toggle
    /// being on with nothing in the Keychain is a state that should never
    /// happen in practice, but this is the one place that treats it exactly
    /// like "off" rather than trusting the toggle blindly), and no prior
    /// attempt has been confirmed rejected. This is the ONE check the
    /// VISIBLE login pane uses (`LoginNavigationObserver`'s auto-fill) —
    /// deliberately NOT gated on `autoLoginAwaitingDuo`, because a student
    /// looking at the visible pane already tapped the reconnect banner
    /// themselves, so filling the form and letting Duo push right there is
    /// exactly what they asked for. The SILENT background path
    /// (`CanvasSessionRenewer`) must NOT make that same judgment call
    /// unattended — see `canAutoLoginSilently` below, which is what it
    /// actually reads.
    var canAutoLogin: Bool {
        stayLoggedInEnabled && PennKeyCredentialStore.hasCredentials && autoLoginDisabledReason == nil
    }

    /// The stricter check `CanvasSessionRenewer`'s SILENT, unattended path
    /// reads instead of `canAutoLogin` — everything `canAutoLogin` already
    /// requires, PLUS no pending `autoLoginAwaitingDuo` latch. Without this
    /// split, a `.needsDuo` outcome (password accepted, Duo asked, nobody
    /// was there to answer it) would leave `canAutoLogin` alone — it isn't a
    /// rejection — and the renewer's own `autoLoginCooldown` (six hours)
    /// would then resubmit the exact same still-correct password on its next
    /// silent attempt, pushing a fresh Duo prompt to the student's phone
    /// with nobody around to have asked for it, over and over, until they
    /// happen to notice and act. `autoLoginAwaitingDuo` breaks that loop by
    /// making the SILENT path stand down the moment Duo enters the picture,
    /// while leaving the VISIBLE path (`canAutoLogin`, reconnect banner →
    /// login pane) fully armed — the student tapping that banner is exactly
    /// the human Duo was waiting for.
    var canAutoLoginSilently: Bool {
        canAutoLogin && !autoLoginAwaitingDuo
    }

    /// `DiagnosticsReport`'s one line for this feature — "off", "on", "on
    /// (disabled: <reason>)", or "on (awaiting duo)". Never the username,
    /// never the password, never anything read from `PennKeyCredentialStore`
    /// beyond the fact that it does or doesn't have something on file
    /// (folded into `canAutoLogin`, not surfaced separately here since it
    /// adds nothing a support conversation would act on). A rejection takes
    /// priority over an awaiting-Duo latch when (hypothetically) both were
    /// somehow set, since a wrong password is the more actionable of the two
    /// facts to lead with.
    var stayLoggedInDiagnosticDescription: String {
        guard stayLoggedInEnabled else { return "off" }
        if let reason = autoLoginDisabledReason { return "on (disabled: \(reason))" }
        if autoLoginAwaitingDuo { return "on (awaiting duo)" }
        return "on"
    }

    /// Save the credential from a verified Canvas login (or explicit password repair).
    /// Never enable automatic login unless Keychain confirms the write succeeded.
    @discardableResult
    func enableStayLoggedIn(username: String, password: String) -> Bool {
        guard !username.isEmpty, !password.isEmpty else { return false }
        let saved = credentialSaveForTesting?(username, password)
            ?? PennKeyCredentialStore.save(username: username, password: password)
        guard saved else {
            // A Keychain write that failed is not a rejected password
            // (2026-11-05 review, item 17). It used to go through
            // `setAutoLoginDisabledReason`, which the status line and
            // Profile read as "penn rejected the password": the student was
            // told their password changed and renewal was switched off for
            // good, over a storage hiccup. It now has its own flag and its
            // own short status line (`credentialSaveFailed`); nothing about
            // renewal is disabled, and the "save pennkey" row in Profile is
            // the retry path. The wrong fix is reusing the disabled-reason
            // string with different wording: every reader of that field
            // treats "non-nil" as "rejected".
            credentialSaveFailed = true
            return false
        }
        credentialSaveFailed = false
        stayLoggedInEnabled = true
        if persistsConfirmedDeadFlag {
            UserDefaults.lhf.set(true, forKey: Self.stayLoggedInEnabledKey)
            setAutoLoginDisabledReason(nil)
            setAutoLoginAwaitingDuo(false)
        } else {
            // A state under test (`disablePersistenceForTesting`) keeps this
            // in memory: a `true` written to the shared domain is read by
            // every `AppState.init` running alongside (CLAUDE.md, the
            // shared-`UserDefaults` trap).
            autoLoginDisabledReason = nil
            autoLoginAwaitingDuo = false
            autoLoginAwaitingDuoSince = nil
        }
        // A newly saved (or corrected) password is a new credential: the
        // six-hour clock was measuring the old one. The renewer is rebuilt
        // so its in-memory copy of that clock goes too.
        if persistsConfirmedDeadFlag {
            UserDefaults.lhf.removeObject(forKey: Self.lastCredentialSubmissionAtKey)
        }
        // The 60-minute failed-submission wait was also measuring the OLD
        // password (item 12). Left set, a Duo timeout blocked a corrected
        // password for up to an hour ("within credential spacing").
        clearFailedSubmissionClock()
        // A saved password is something silent renewal can finally fill.
        silentRenewalCannotProceed = false; credentiallessLandings = 0
        // And a freshly saved password is a human acting, so it lifts the
        // background's Duo stand-down too. Left set, the new password would
        // stay blocked in the background until a manual login.
        clearBackgroundDuoStandDown()
        // An attempt still running was started with the old credential; its
        // verdict (a `.passwordRejected` for the OLD password) must not
        // disable the new one, so it is aborted and its result ignored.
        retireCanvasSessionRenewer()
        return true
    }

    /// Set when `enableStayLoggedIn` could not write the Keychain. In
    /// memory only: it describes this launch's failed save, not a fact about
    /// the account. Cleared by the next successful save and by disconnect.
    @Published private(set) var credentialSaveFailed = false

    /// Per-instance seam for the Keychain write, so a test can fail it.
    var credentialSaveForTesting: ((_ username: String, _ password: String) -> Bool)?

    /// Bumped whenever the Canvas account the renewer was working for stops
    /// being the current one (disconnect, school switch, a replaced
    /// password). `performSilentCanvasRenewal` compares it after its await
    /// and drops the result of an attempt from an earlier generation.
    private(set) var canvasAccountGeneration = 0

    /// Pure rule behind that comparison.
    nonisolated static func renewalResultIsStale(startedGeneration: Int, currentGeneration: Int) -> Bool {
        startedGeneration != currentGeneration
    }

    /// Aborts the running silent attempt, drops the renewer and moves to a
    /// new account generation (2026-11-05 review, item 14). Dropping the
    /// renewer alone, which is what disconnect and school switch used to do,
    /// leaves its attempt running: it landed, merged its cookies into the
    /// Keychain and set `canvasLoginEverCaptured`, resurrecting the account
    /// the student had just removed. The abort stops the attempt's
    /// continuations (`CanvasSessionRenewer.attemptIsNotAborted`) and the
    /// generation makes `performSilentCanvasRenewal` ignore whatever it
    /// still returns.
    private func retireCanvasSessionRenewer() {
        canvasSessionRenewer?.abort()
        canvasSessionRenewer = nil
        canvasAccountGeneration += 1
    }

    /// Test seams for the two halves of that.
    func installSessionRenewerForTesting(_ renewer: CanvasSessionRenewer?) {
        canvasSessionRenewer = renewer
    }

    func retireCanvasSessionRenewerForTesting() {
        retireCanvasSessionRenewer()
    }

    /// Test seam for the history reset that disconnect runs; the rest of
    /// `disconnectCanvas` touches the Keychain and cannot run under a test.
    func resetSilentRenewalHistoryForTesting() {
        resetSilentRenewalHistory()
    }

    /// Per-process state (item 15): a silent attempt with nothing to fill
    /// the login form with has landed on the login page. Nothing more can be
    /// done silently, so no further silent attempt runs until the next
    /// launch or an interactive login (or a saved password). Before this the
    /// session was retried every 90 seconds forever, each time landing on the
    /// same login page, with nothing on screen. The status line shows its
    /// "sign in to canvas" row in this state. Deliberately not persisted: a
    /// relaunch is a free retry, which is also the owner's rule that the
    /// app, not the student, fixes things when it can.
    @Published private(set) var silentRenewalCannotProceed = false

    /// Consecutive positive, credential-less foreground landings; in memory.
    /// Reset by a renewal, an interactive login, a saved password, disconnect.
    private(set) var credentiallessLandings = 0
    nonisolated static let credentiallessLandingsToLatch = 3

    /// Test seam for `CanvasSessionRenewer.lastLandingWasPositive`.
    var landingWasPositiveForTesting: Bool?

    /// Whether a silent attempt has a credential it may fill: Penn only
    /// (the sheet that saves it asks for a PennKey), and a saved password.
    private var silentRenewalHasCredential: Bool {
        canvasInstallation.id == CanvasInstallation.penn.id
            && PennKeyCredentialStore.hasCredentials
            && stayLoggedInEnabled
    }

    /// Test seam: pins `silentRenewalHasCredential` for this instance.
    var silentRenewalHasCredentialForTesting: Bool?

    private var hasCredentialForSilentRenewal: Bool {
        silentRenewalHasCredentialForTesting ?? silentRenewalHasCredential
    }

    /// Settings → "stay signed in", turned off — and the one path
    /// `disconnectCanvas()` also calls (see that method's own comment on
    /// why): the password goes with the login the moment either the student
    /// turns the toggle off directly, or says "forget my Canvas" wholesale.
    /// Clears the Keychain FIRST, then the flags, so a crash or termination
    /// mid-call can never leave the toggle reading false while the password
    /// is still sitting in the Keychain — the more dangerous of the two
    /// possible inconsistent states. Also clears `autoLoginAwaitingDuo`:
    /// there is no silent path left to stand down once the feature itself is
    /// off.
    func disableStayLoggedIn() {
        PennKeyCredentialStore.clear()
        credentialSaveFailed = false
        stayLoggedInEnabled = false
        UserDefaults.lhf.set(false, forKey: Self.stayLoggedInEnabledKey)
        setAutoLoginAwaitingDuo(false)
        setAutoLoginDisabledReason(nil)
    }

    /// Called by the one failed auto-login attempt this feature ever allows
    /// (`LoginNavigationObserver`'s `.rejected` outcome,
    /// `CanvasSessionRenewer`'s `.passwordRejected` outcome) — see
    /// `autoLoginDisabledReason`'s doc comment for why this disables further
    /// attempts rather than retrying. Deliberately does NOT clear
    /// `PennKeyCredentialStore` — the stored username is what pre-fills
    /// `PennKeyCredentialsSheet`'s "update password" flow, so the student
    /// only has to retype the password, not both fields.
    func noteAutoLoginRejected() {
        setAutoLoginDisabledReason("your stored PennKey password didn't work")
    }

    /// Single write path for `autoLoginDisabledReason`, mirroring
    /// `setCanvasSessionConfirmedDead`'s "one place, never drifts from the
    /// persisted copy" shape.
    private func setAutoLoginDisabledReason(_ reason: String?) {
        autoLoginDisabledReason = reason
        if let reason {
            UserDefaults.lhf.set(reason, forKey: Self.autoLoginDisabledReasonKey)
        } else {
            UserDefaults.lhf.removeObject(forKey: Self.autoLoginDisabledReasonKey)
        }
    }

    /// Single write path for `autoLoginAwaitingDuo`, same "one place, never
    /// drifts from the persisted copy" shape as `setAutoLoginDisabledReason`
    /// above.
    private func setAutoLoginAwaitingDuo(_ value: Bool, at now: Date = Date()) {
        autoLoginAwaitingDuo = value
        autoLoginAwaitingDuoSince = value ? now : nil
        UserDefaults.lhf.set(value, forKey: Self.autoLoginAwaitingDuoKey)
        if value {
            UserDefaults.lhf.set(now.timeIntervalSince1970, forKey: Self.autoLoginAwaitingDuoSinceKey)
        } else {
            UserDefaults.lhf.removeObject(forKey: Self.autoLoginAwaitingDuoSinceKey)
            // The wait is over: the "sign in" notice for it (DuoWaitNotice)
            // is stale, and the next latch is a new one that may post again.
            DuoWaitNotice.latchCleared()
        }
    }

    /// Pure rule: may a FOREGROUND retry offer the saved password (and so
    /// push Duo) although `autoLoginAwaitingDuo` is latched? One missed push
    /// must not end silent recovery forever, and must not become a push per
    /// refresh either: yes when the latch is over 60 minutes old (or has no
    /// date), or when this process has not yet made a foreground attempt
    /// (one try per cold open). The background never; it keeps its hard no.
    /// The 60-minute wait after a failed submission is separate and wins
    /// (`CanvasSessionRenewer.credentialSubmissionAllowed`).
    nonisolated static func awaitingDuoRetryAllowed(
        latchedAt: Date?,
        now: Date,
        madeForegroundAttemptThisProcess: Bool
    ) -> Bool {
        if !madeForegroundAttemptThisProcess { return true }
        guard let latchedAt else { return true }
        return now.timeIntervalSince(latchedAt) >= 60 * 60
    }

    /// Marks the one-time post-login offer as shown. No production caller
    /// since 2026-10-23, when the offer was replaced by automatic saving
    /// after a verified login; kept (and still tested) so the legacy flag
    /// can be written — see `hasOfferedStayLoggedInKey`'s doc comment.
    func noteStayLoggedInOffered() {
        hasOfferedStayLoggedIn = true
        UserDefaults.lhf.set(true, forKey: Self.hasOfferedStayLoggedInKey)
    }

    // MARK: - Silent renewal: context, history, retry

    /// Where a silent renewal is running from. A foreground renewal has the
    /// student's phone awake, the app on screen and Duo's page at full
    /// speed; a background one (`LHFBackgroundRefresh.run()`) has a ~30 s
    /// budget, a throttled WebView and nobody to answer Duo. Evidence from a
    /// background attempt is therefore weaker, and the rule is that it can
    /// REPAIR a session (`.renewed`) but never CONDEMN one: see
    /// `confirmedDeadAfterRenewal`. A context rather than a block, because
    /// refusing to renew in the background at all would throw away the one
    /// outcome that is always good news.
    enum RenewalContext: String, Sendable {
        case foreground
        case background
    }

    /// `CanvasSessionRenewer.Outcome` without its payload, so it can be
    /// stored, parsed back out of the summary string, and passed to pure
    /// policy functions without dragging the renewer's type along. The raw
    /// values are the enum case names and appear verbatim in
    /// `lastSilentRenewalSummary`.
    enum RenewalOutcomeKind: String, Sendable, Equatable {
        case renewed
        case needsDuo
        case timedOut
        case landedOnLoginPage
        case passwordRejected
        case notAttempted
        case abortedByLoginPane
    }

    /// Set to `.background` by `LHFBackgroundRefresh.run()` immediately after
    /// it builds its own `AppState`, and nowhere else. Every other `AppState`
    /// is a foreground one.
    var renewalContext: RenewalContext = .foreground

    /// "<outcome> · <yyyy-MM-dd HH:mm> · <foreground|background>" for the last
    /// silent renewal that actually ran (`.notAttempted` is not recorded: a
    /// cooldown no-op says nothing about sign-in health and would overwrite
    /// the real answer on the next redundant bounce). Never a URL, a cookie
    /// name or a credential. Persisted; cleared on Canvas disconnect.
    @Published private(set) var lastSilentRenewalSummary: String?

    /// Backs `lastAnnouncementSyncSummary`. Per-device state like the
    /// renewal summary's key, so it is absent from `CloudPrefsMirror`.
    private static let lastAnnouncementSyncSummaryKey = "lastAnnouncementSyncSummaryV1"

    /// "<yyyy-MM-dd HH:mm> · <what the last `syncAnnouncements` did>", written
    /// at every exit of that method so a run that stopped early says where
    /// (found 2026-10-19: a phone with no Ed finds and nothing on the device
    /// said whether the fetch, a guard or the extractor was the reason).
    /// Counts and words only; never a title, id, body or URL. Persisted so a
    /// background wake's answer survives to be read off the App Group plist;
    /// shown only in the DEBUG "sign-in diagnostics" disclosure.
    @Published private(set) var lastAnnouncementSyncSummary: String?

    /// Backs `lastEdTaskSyncSummary`. Per-device state, like the others.
    static let lastEdTaskSyncSummaryKey = "lastEdTaskSyncSummaryV1"

    /// "<yyyy-MM-dd HH:mm> · <what the last `syncEdAnnouncementTasks` did>",
    /// the Ed pass's counterpart of `lastAnnouncementSyncSummary` (eligible,
    /// finds, errors, processed, first error kind). Counts and words only.
    /// Written from `AppState+EdAnnouncementTasks.swift`, so not
    /// `private(set)` (`private` is file-scoped); shown only in the DEBUG
    /// "sign-in diagnostics" disclosure.
    @Published var lastEdTaskSyncSummary: String?

    /// Backs `lastCourseKnowledgeSyncSummary`, which is written from
    /// `AppState+CourseKnowledge.swift` and so is not `private(set)`
    /// (`private` is file-scoped); its key lives in that file. The same
    /// rules as `lastAnnouncementSyncSummary`.
    @Published var lastCourseKnowledgeSyncSummary: String?

    /// When the last real (network-touching) FOREGROUND silent renewal
    /// finished, for the retry policy and the foreground renewer's cooldown.
    /// Not set by `.notAttempted` or `.abortedByLoginPane`, and never by a
    /// background wake: a background attempt is the weaker one (short
    /// budget, no latching), and sharing this slot let one that merely ran
    /// out of time deny the student's own open an attempt for an hour
    /// (2026-11-01, docs/SIGNOUT_2026-11-01.md).
    private(set) var lastSilentRenewalAttemptAt: Date?
    /// The outcome of that same last FOREGROUND attempt. Only the foreground
    /// policy (`shouldRetrySilentRenewal`) reads it, so a background outcome
    /// must not land here.
    @Published private(set) var lastSilentRenewalAttemptOutcome: RenewalOutcomeKind?
    /// When the last real BACKGROUND attempt finished; seeds and mirrors the
    /// renewer's background cooldown slot (`CanvasSessionRenewer.lastBackgroundAttemptAt`).
    /// Read by no foreground policy.
    private(set) var lastBackgroundSilentRenewalAttemptAt: Date?
    /// Consecutive foreground `.landedOnLoginPage` outcomes; see
    /// `silentRenewalConsecutiveLandingsKey`.
    private(set) var silentRenewalConsecutiveLandings: Int

    /// Set on any `.needsDuo` (either context), cleared by `.renewed`,
    /// `noteCanvasLoginSessionCaptured()` and `enableStayLoggedIn(...)`, and
    /// by nothing else. This is deliberately its own flag rather than a read
    /// of `lastSilentRenewalAttemptOutcome`: that outcome is overwritten by
    /// the next GET-only `.landedOnLoginPage`, after which, six hours on, the
    /// background would resubmit the password and push Duo to the phone
    /// again, indefinitely. Persisted (`backgroundDuoStandDownKey`).
    private(set) var backgroundDuoStandDown: Bool

    /// The renewal currently running (or queued), if any. Every production
    /// trigger goes through `startSilentCanvasRenewal()`, which stores the
    /// task here so a caller that must not outlive it (the background wake)
    /// can `awaitPendingSilentRenewal()`. Nil when idle.
    private(set) var pendingSilentRenewal: Task<Void, Never>?

    /// True from `startSilentCanvasRenewal()` until that task finishes. The
    /// dashboard hides the "needs a refresh" banner while it is true: the
    /// 24-hour cookie rule flips `canvasSessionExpired` before the renewal it
    /// starts has finished, so a saved-password student would otherwise see
    /// the banner flash for the seconds a good renewal takes, and a tap on it
    /// aborts that renewal and opens the login pane. `canvasSessionExpired`
    /// itself is NOT delayed: the retry policy and Grade Watcher read it as
    /// the truth about the cookie.
    @Published private(set) var isSilentRenewalInFlight = false

    #if DEBUG
    /// `-LHFForgetDuoTrust`'s deletion, awaited by `performSilentCanvasRenewal`
    /// so the renewer never builds its WebView before the cookies are gone.
    private var forgetDuoTrustTask: Task<Void, Never>?

    /// `-LHFForgetDuoTrust`: no session probe (pre-expiry or keepalive) for
    /// this process, so the aged clock goes straight to the renewal.
    private var debugSkipSessionProbe = false
    /// `-LHFRenewDuoTrustNow` (DEBUG launch argument): see `init`.
    private var debugRenewDuoTrustNow = false
    private var loggedProbeSkip = false

    /// `-LHFSubmitSpike`'s trail, kept like `debugRenewalLogV1` so it can be
    /// read off the phone's App Group plist afterwards (last 50 lines).
    nonisolated private static func appendSubmitSpikeLog(_ line: String) {
        guard !SharedDefaults.isTestRunner else { return }
        let key = "debugSubmitSpikeLogV1"
        var entries = UserDefaults.lhf.stringArray(forKey: key) ?? []
        entries.append(line)
        if entries.count > 50 { entries.removeFirst(entries.count - 50) }
        UserDefaults.lhf.set(entries, forKey: key)
    }

    private func noteProbeSkipped() {
        guard !loggedProbeSkip else { return }
        loggedProbeSkip = true
        DebugRenewalLog.record("probe skipped (-LHFForgetDuoTrust)")
    }
    #endif

    /// When the renewal now in flight started; nil when idle. The status
    /// line shows "slow connection" only after 3 seconds of it.
    @Published private(set) var silentRenewalStartedAt: Date?

    /// True while the renewal in flight is a forced Duo-trust renewal
    /// (`renewDuoTrustIfDue`): one that runs over a live session on purpose.
    /// The status line must not call that "slow connection · reconnecting"
    /// (test pass of 2026-11-22: the weekly forced sign-in takes 6 to 27 s and
    /// would have shown the line over a working session every week).
    private(set) var silentRenewalIsForced = false

    /// True while the in-flight foreground renewal has sent a Duo push and
    /// is waiting for the student to approve it. Cleared when the attempt
    /// ends.
    @Published private(set) var duoPushSent = false

    /// Distinguishes one `startSilentCanvasRenewal()` task from the next, so
    /// an older task finishing can never clear the reference to a newer one.
    private(set) var silentRenewalGeneration = 0

    /// Starts one silent renewal and remembers it. Replaces the bare
    /// `Task { await attemptSilentCanvasRenewal() }` fire-and-forget calls,
    /// which nothing could await: the background wake finished (and told iOS
    /// so) before its own renewal had, so the renewal ran in a process about
    /// to be suspended. A no-op while one is already pending, which is what
    /// the renewer's in-flight guard would have made it anyway; skipping it
    /// here keeps the stored task and the in-flight flag describing the real
    /// attempt rather than a redundant instant `.notAttempted`.
    func startSilentCanvasRenewal(cooldown: TimeInterval? = nil, forceReauthentication: Bool = false) {
        guard pendingSilentRenewal == nil else { return }
        // Nothing left to try silently (item 15); see the property.
        guard !silentRenewalCannotProceed else { return }
        silentRenewalGeneration += 1
        let generation = silentRenewalGeneration
        isSilentRenewalInFlight = true
        silentRenewalStartedAt = Date()
        silentRenewalIsForced = forceReauthentication
        pendingSilentRenewal = Task { @MainActor [weak self] in
            _ = await self?.performSilentCanvasRenewal(cooldown: cooldown, forceReauthentication: forceReauthentication)
            self?.finishSilentCanvasRenewal(generation: generation)
        }
    }

    private func finishSilentCanvasRenewal(generation: Int) {
        guard generation == silentRenewalGeneration else { return }
        pendingSilentRenewal = nil
        isSilentRenewalInFlight = false
        silentRenewalStartedAt = nil
        silentRenewalIsForced = false
        duoPushSent = false
    }

    /// Waits for the renewal `startSilentCanvasRenewal()` started, if any.
    /// Call it AFTER everything that can itself start one (a Grade Watcher
    /// 401 does). Cancelling the caller does not cancel the stored task;
    /// `abortSilentRenewal()` is what makes it return early.
    func awaitPendingSilentRenewal() async {
        await pendingSilentRenewal?.value
    }

    /// Tears down an in-flight renewal attempt, for a background wake that
    /// iOS is cutting off. The attempt returns `.abortedByLoginPane` (the
    /// name is a login-pane leftover; it records nothing and changes no
    /// state, see `confirmedDeadAfterRenewal`), which is what lets the
    /// awaiting `run()` unwind instead of sitting out the full timeout.
    func abortSilentRenewal() {
        canvasSessionRenewer?.abort()
    }

    private func clearBackgroundDuoStandDown() {
        backgroundDuoStandDown = false
        UserDefaults.lhf.removeObject(forKey: Self.backgroundDuoStandDownKey)
    }

    /// Pure rule: may a BACKGROUND renewal be offered the stored password?
    /// No once Duo has asked (`duoStandDown`, from any context): only a
    /// human clears that (`noteCanvasLoginSessionCaptured()`,
    /// `enableStayLoggedIn(...)`, or a `.renewed`). No within
    /// `CanvasSessionRenewer.autoLoginCooldown` of the last submission,
    /// across launches. When this says no, the background attempt rides the
    /// IdP session GET-only, which keeps the Canvas cookie fresh while that
    /// session lives and pushes nothing to the phone.
    nonisolated static func backgroundMayUseCredentials(
        duoStandDown: Bool,
        lastCredentialSubmissionAt: Date?,
        now: Date
    ) -> Bool {
        if duoStandDown { return false }
        if let lastCredentialSubmissionAt,
           now.timeIntervalSince(lastCredentialSubmissionAt) < CanvasSessionRenewer.autoLoginCooldown {
            return false
        }
        return true
    }

    /// Whether a PennKey password is on file, for Profile's sign-in health
    /// line. The Keychain read happens on each access and never exposes the
    /// value to the caller.
    var isPennKeyPasswordSaved: Bool { PennKeyCredentialStore.hasCredentials }

    /// Pure maps between `Outcome` and its payload-free kind.
    nonisolated static func renewalOutcomeKind(_ outcome: CanvasSessionRenewer.Outcome) -> RenewalOutcomeKind {
        switch outcome {
        case .renewed: return .renewed
        case .needsDuo: return .needsDuo
        case .timedOut: return .timedOut
        case .landedOnLoginPage: return .landedOnLoginPage
        case .passwordRejected: return .passwordRejected
        case .notAttempted: return .notAttempted
        case .abortedByLoginPane: return .abortedByLoginPane
        }
    }

    /// One-time upgrade from 3.4.0, which wrote background attempts into the
    /// single shared slot (`lastSilentRenewalAttemptAtV1`). If the foreground
    /// timestamp exists, the last summary names a background run, and the
    /// new background key is absent, that timestamp is a background attempt:
    /// it moves to the background slot so it cannot deny the student's own
    /// open an attempt for an hour (2026-11-01). A genuine foreground attempt
    /// has a summary ending "foreground", so it is never moved. Idempotent:
    /// once the background key exists the rule is false.
    nonisolated static func shouldMigrateSharedRenewalSlot(
        foregroundAt: Date?,
        summary: String?,
        backgroundAt: Date?
    ) -> Bool {
        guard foregroundAt != nil, backgroundAt == nil, let summary else { return false }
        return summary.hasSuffix("background")
    }

    /// The summary line. Built only from the enum case name, a date and the
    /// context, so no URL, cookie or credential can reach it by construction.
    /// The date uses a pinned POSIX locale so the string is stable; `timeZone`
    /// is a parameter only so tests can fix it.
    nonisolated static func renewalSummary(
        kind: RenewalOutcomeKind,
        at date: Date,
        context: RenewalContext,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return "\(kind.rawValue) \u{00B7} \(formatter.string(from: date)) \u{00B7} \(context.rawValue)"
    }

    /// The time prefix of the two sync summaries, in `renewalSummary`'s exact
    /// format (pinned POSIX locale, "yyyy-MM-dd HH:mm").
    nonisolated static func diagnosticStamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    /// An error reduced to its kind, for a persisted summary: a status code
    /// or a type name, never `localizedDescription` (which for Canvas's own
    /// errors carries a URL path).
    nonisolated static func errorKindForSummary(_ error: Error) -> String {
        if let canvas = error as? CanvasAnnouncementsClient.Error {
            switch canvas {
            case .sessionExpired: return "sessionExpired"
            case let .http(status, _): return "http \(status)"
            case .notHTTP: return "notHTTP"
            case .invalidURL: return "invalidURL"
            case .decodingFailed: return "decodingFailed"
            }
        }
        if let backend = error as? BackendError {
            switch backend {
            case .notConfigured: return "notConfigured"
            case .unauthorized: return "unauthorized"
            case let .http(status): return "http \(status)"
            case .quotaExceeded: return "quota"
            case .transport: return "transport"
            case .decoding: return "decoding"
            }
        }
        if let url = error as? URLError { return "URLError \(url.code.rawValue)" }
        return String(describing: type(of: error))
    }

    /// `errorKindForSummary`, plus for a backend decoding failure the detail
    /// `BackendClient.describe` recorded (function name, coding path, decoder
    /// message, byte count; never a body), scrubbed of anything URL-shaped
    /// and capped at 200 characters. `decodingDetail` is a parameter because
    /// `BackendDiagnostics` is main-actor isolated and this stays nonisolated
    /// and pure for tests.
    nonisolated static func extractorErrorKindForSummary(_ error: Error, decodingDetail: String?) -> String {
        let kind = errorKindForSummary(error)
        guard case BackendError.decoding? = error as? BackendError,
              let decodingDetail, !decodingDetail.isEmpty else { return kind }
        return kind + " (" + String(scrubbedForSummary(decodingDetail, limit: 200).prefix(200)) + ")"
    }

    /// Drops anything URL-shaped (a token holding "://" or "?") from a line
    /// that is about to be persisted, and caps its length. Defence in depth
    /// for text that was written elsewhere (the Ed coordinator's status line).
    nonisolated static func scrubbedForSummary(_ text: String, limit: Int = 120) -> String {
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map { word -> String in
            (word.contains("://") || word.contains("?" as Character)) ? "<url>" : String(word)
        }
        let joined = words.joined(separator: " ")
        return joined.count > limit ? String(joined.prefix(limit)) + "..." : joined
    }

    /// Reads the outcome back out of a summary line (the text before the
    /// first " · "); `nil` for anything unrecognised.
    nonisolated static func renewalOutcomeKind(fromSummary summary: String) -> RenewalOutcomeKind? {
        guard let first = summary.components(separatedBy: " \u{00B7} ").first else { return nil }
        return RenewalOutcomeKind(rawValue: first)
    }

    /// Plain lowercase words for a student-facing line. The raw case names
    /// ("landedOnLoginPage") stay in the persisted summary because the retry
    /// policy parses them; this is only what Profile shows. No default branch
    /// on purpose: a new outcome kind should fail to compile here rather than
    /// show a student an empty phrase.
    nonisolated static func plainRenewalDescription(kind: RenewalOutcomeKind) -> String {
        switch kind {
        case .renewed: return "signed in silently"
        case .needsDuo: return "stopped at duo"
        case .timedOut: return "timed out"
        case .landedOnLoginPage: return "landed on the login page"
        case .passwordRejected: return "password rejected"
        case .notAttempted: return "not attempted"
        case .abortedByLoginPane: return "stopped for a manual login"
        }
    }

    /// Pure policy behind `retrySilentRenewalIfDue()`: should a foreground
    /// refresh start another silent renewal now?
    ///
    /// - `expired`: the caller passes `canvasSessionExpired`, i.e. the cookie
    ///   rule, the confirmed-dead latch or a missing login. Every expired
    ///   state retries (2026-11-02): under the owner's rule the app fixes a
    ///   dead session silently on every open, so the old requirement for a
    ///   latched verdict or a landing is gone.
    /// - Awaiting Duo is a no unless `duoRetryAllowed` (`awaitingDuoRetryAllowed`:
    ///   latch over 60 minutes old, or the first foreground try of this
    ///   process). The background never passes it.
    /// - A disabled reason (a rejected password) is a hard no: a rejected
    ///   password is never retried.
    /// - Otherwise the last foreground attempt must be at least `spacing`
    ///   ago (`CanvasSessionRenewer.foregroundSpacing`). No attempt on record
    ///   means due. A last attempt in the future (clock change) is not due,
    ///   so a bad clock cannot make this fire on every refresh.
    nonisolated static func shouldRetrySilentRenewal(
        expired: Bool,
        awaitingDuo: Bool,
        disabledReason: String?,
        lastAttemptAt: Date?,
        now: Date,
        spacing: TimeInterval = CanvasSessionRenewer.foregroundSpacing,
        duoRetryAllowed: Bool = false
    ) -> Bool {
        guard expired else { return false }
        guard !awaitingDuo || duoRetryAllowed, disabledReason == nil else { return false }
        guard let lastAttemptAt else { return true }
        return now.timeIntervalSince(lastAttemptAt) >= spacing
    }

    /// Called from the foreground refresh (`ContentView.refresh()`, which
    /// runs on launch, on activation and on the existing 5-minute loop, so
    /// there is no new timer). Starts one silent renewal when the policy says
    /// one is due. Before this, renewal fired only on the false-to-true edge
    /// of `canvasSessionExpired`, so a single bad outcome stayed latched until
    /// a manual login (docs/SIGNOUT_INVESTIGATION.md, H3). The renewer's own
    /// in-flight and login-pane guards still apply.
    func retrySilentRenewalIfDue(now: Date = Date()) {
        guard renewalContext == .foreground, !isUsingFixtureData, !isCanvasLoginPaneActive else { return }
        guard Self.shouldRetrySilentRenewal(
            expired: canvasSessionExpired,
            awaitingDuo: autoLoginAwaitingDuo,
            disabledReason: autoLoginDisabledReason,
            lastAttemptAt: lastSilentRenewalAttemptAt,
            now: now,
            duoRetryAllowed: Self.awaitingDuoRetryAllowed(
                latchedAt: autoLoginAwaitingDuoSince,
                now: now,
                madeForegroundAttemptThisProcess: madeForegroundRenewalThisProcess
            )
        ) else { return }
        startSilentCanvasRenewal()
    }

    /// Pure rule: should the foreground start a FORCED sign-in now, to get
    /// Duo's remembered-device trust renewed before it lapses?
    ///
    /// Why. Duo's trust is a cookie in the hidden login store and lasts 30
    /// days from the last pass through Duo. The keepalive keeps Canvas's own
    /// session alive for a daily user, so Duo is never visited and the trust
    /// silently runs out. The first time that student then leaves for over a
    /// day, the silent sign-in types the saved PennKey, reaches Duo, finds no
    /// trust, Duo sends a push nobody approves, and the app latches "duo
    /// needs you" (the owner's phone, 2026-11-21). Passing through Duo while
    /// the student is at the phone and the trust is still good renews it
    /// without a push.
    ///
    /// Only inside `horizon` before the trust ends, and only when it has not
    /// ended: with the trust already gone a forced sign-in would send a push
    /// for nothing, and the ordinary path (`retrySilentRenewalIfDue`) handles
    /// that case. The session must be working (a broken one is the ordinary
    /// path's job), no Duo wait, no rejected password, no attempt in flight,
    /// no login pane. Attempts are `spacing` apart and the password's own
    /// foreground spacing applies, so this can never type the password
    /// more than the renewer already would.
    ///
    /// The wrong fixes: renewing whenever trust is missing or old (pushes a
    /// phone that was fine); a renewal without `force_login` (Canvas lands on
    /// the dashboard and Duo is never reached, so nothing is renewed); and
    /// a retry on every refresh (the password would be typed hourly).
    nonisolated static func shouldRenewDuoTrust(
        trustExpiry: Date?,
        now: Date,
        sessionExpired: Bool,
        awaitingDuo: Bool,
        disabledReason: String?,
        lastTrustRenewalAttemptAt: Date?,
        lastCredentialSubmissionAt: Date?,
        lastFailedCredentialSubmissionAt: Date? = nil,
        renewalInFlight: Bool,
        loginPaneActive: Bool,
        isPenn: Bool,
        canAutoLoginSilently: Bool = true,
        horizon: TimeInterval = 5 * 24 * 3600,
        spacing: TimeInterval = 7 * 24 * 3600,
        credentialSpacing: TimeInterval = CanvasSessionRenewer.foregroundCredentialSpacing,
        failedSpacing: TimeInterval = CanvasSessionRenewer.failedSubmissionSpacing
    ) -> Bool {
        guard isPenn, canAutoLoginSilently else { return false }
        guard let trustExpiry, trustExpiry > now, trustExpiry.timeIntervalSince(now) <= horizon else { return false }
        guard !sessionExpired, !awaitingDuo, disabledReason == nil else { return false }
        guard !renewalInFlight, !loginPaneActive else { return false }
        if let last = lastTrustRenewalAttemptAt {
            let age = now.timeIntervalSince(last)
            guard age >= 0, age >= spacing else { return false }
        }
        if let last = lastCredentialSubmissionAt, now.timeIntervalSince(last) < credentialSpacing { return false }
        // A password that just failed waits out the renewer's own hour.
        if let last = lastFailedCredentialSubmissionAt, now.timeIntervalSince(last) < failedSpacing { return false }
        return true
    }

    /// Foreground only, from `ContentView.refresh()` right after
    /// `retrySilentRenewalIfDue`. Starts one hidden, forced sign-in when
    /// `shouldRenewDuoTrust` says so (see it for why). Same attempt as any
    /// silent renewal otherwise: same credential closure, budget and
    /// outcome handling.
    func renewDuoTrustIfDue(now: Date = Date()) {
        #if DEBUG
        DebugRenewalLog.record("duo trust check: entered ctx=\(renewalContext.rawValue) fixture=\(isUsingFixtureData) jar=\(hasRefreshedDuoSummary)")
        #endif
        guard renewalContext == .foreground, !isUsingFixtureData else { return }
        // The first pass of a launch runs before the Duo jar has been read,
        // so `duoTrustExpiry` is nil and the rule would wait for the next
        // five-minute pass, which a student who opens the app for two
        // minutes never reaches (seen 2026-11-21: the test launch went to
        // the background after one minute with nothing attempted). Read the
        // jar first, then ask again; `refreshDuoRememberSummary` always sets
        // the flag, so this recurses exactly once.
        guard hasRefreshedDuoSummary else {
            #if DEBUG
            DebugRenewalLog.record("duo trust check: reading jar")
            #endif
            Task { @MainActor [weak self] in
                await self?.refreshDuoRememberSummary()
                #if DEBUG
                DebugRenewalLog.record("duo trust check: jar read")
                #endif
                self?.renewDuoTrustIfDue(now: Date())
            }
            return
        }
        var horizon = 5.0 * 24 * 3600
        #if DEBUG
        if debugRenewDuoTrustNow { horizon = .infinity }
        #endif
        let lastAttempt = (UserDefaults.lhf.object(forKey: Self.duoTrustRenewalAttemptAtKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        let lastSubmission = Self.persistedCredentialSubmissionAt()
        let isPenn = canvasInstallation.id == CanvasInstallation.penn.id
        let silently = canAutoLoginSilently
        #if DEBUG
        // Which guard said no, in words (2026-11-21: the first phone test
        // refused silently and nothing on the device said why). Counts and
        // fixed words only.
        let refusal: String? = {
            guard isPenn else { return "not-penn" }
            guard let expiry = duoTrustExpiry else { return "no-trust-cookie" }
            let days = Int(expiry.timeIntervalSince(now) / 86_400)
            if expiry.timeIntervalSince(now) > horizon { return "far \(days)d" }
            if canvasSessionExpired { return "session-expired" }
            if autoLoginAwaitingDuo { return "awaiting-duo" }
            if autoLoginDisabledReason != nil { return "password-disabled" }
            if !silently { return "cannot-auto-login" }
            if isSilentRenewalInFlight { return "in-flight" }
            if isCanvasLoginPaneActive { return "login-pane" }
            if let lastAttempt, now.timeIntervalSince(lastAttempt) < 7 * 24 * 3600 { return "attempt-spacing" }
            if let lastSubmission, now.timeIntervalSince(lastSubmission) < CanvasSessionRenewer.foregroundCredentialSpacing { return "credential-spacing" }
            if let failed = failedCredentialSubmissionAt, now.timeIntervalSince(failed) < CanvasSessionRenewer.failedSubmissionSpacing { return "failed-spacing" }
            if pendingSilentRenewal != nil { return "pending" }
            if silentRenewalCannotProceed { return "cannot-proceed" }
            return nil
        }()
        DebugRenewalLog.record("duo trust check: \(refusal ?? "start") (trust \(duoTrustExpiry.map { "\(Int($0.timeIntervalSince(now) / 86_400))d" } ?? "none"))")
        #endif
        guard Self.shouldRenewDuoTrust(
            trustExpiry: duoTrustExpiry,
            now: now,
            sessionExpired: canvasSessionExpired,
            awaitingDuo: autoLoginAwaitingDuo,
            disabledReason: autoLoginDisabledReason,
            lastTrustRenewalAttemptAt: lastAttempt,
            lastCredentialSubmissionAt: lastSubmission,
            lastFailedCredentialSubmissionAt: failedCredentialSubmissionAt,
            renewalInFlight: isSilentRenewalInFlight,
            loginPaneActive: isCanvasLoginPaneActive,
            isPenn: isPenn,
            canAutoLoginSilently: silently,
            horizon: horizon
        ) else { return }
        guard pendingSilentRenewal == nil, !silentRenewalCannotProceed else { return }
        let before = duoTrustExpiry
        startSilentCanvasRenewal(forceReauthentication: true)
        #if DEBUG
        Task { @MainActor [weak self] in
            await self?.awaitPendingSilentRenewal()
            await self?.refreshDuoRememberSummary()
            let extended = (self?.duoTrustExpiry).map { after in before.map { after > $0 } ?? true } ?? false
            DebugRenewalLog.record("duo trust renewal: \(extended ? "extended" : "unchanged")")
        }
        #endif
    }

    /// Records one outcome in the summary, the retry bookkeeping and the
    /// consecutive-landing count, then persists them. The writes honour
    /// `persistsConfirmedDeadFlag` so `noteRenewalOutcomeForTesting` stays out
    /// of the shared defaults domain, for the reason given there.
    private func recordSilentRenewal(kind: RenewalOutcomeKind, context: RenewalContext, at now: Date, forcedWithoutLatch: Bool = false) {
        // A forced Duo-trust attempt that reached Duo or the login page
        // writes its summary and nothing else: the landing streak, the
        // stand-down and the last-outcome slot are read by rules about the
        // ordinary sign-in and must not hear about it.
        if forcedWithoutLatch {
            lastSilentRenewalSummary = Self.renewalSummary(kind: kind, at: now, context: context)
            if persistsConfirmedDeadFlag, let summary = lastSilentRenewalSummary {
                UserDefaults.lhf.set(summary, forKey: Self.lastSilentRenewalSummaryKey)
            }
            return
        }
        // Landing count first. Only a foreground landing counts toward the
        // "second consecutive" rule; a background landing neither adds to it
        // nor resets it. `.timedOut` is unknown and leaves it alone.
        switch (kind, context) {
        case (.landedOnLoginPage, .foreground):
            silentRenewalConsecutiveLandings += 1
        case (.renewed, _), (.needsDuo, .foreground), (.passwordRejected, _):
            silentRenewalConsecutiveLandings = 0
        default:
            break
        }
        // The Duo stand-down is set by any `.needsDuo` and lifted by any
        // `.renewed`; every other outcome, including the landings that
        // overwrite `lastSilentRenewalAttemptOutcome`, leaves it alone.
        switch kind {
        case .needsDuo: backgroundDuoStandDown = true
        case .renewed: backgroundDuoStandDown = false
        default: break
        }
        // A cooldown no-op proves nothing; don't let it overwrite the answer.
        // Neither does a background abort: that is iOS cutting the wake off
        // (a background `AppState` never has the login pane open), and
        // "abortedByLoginPane" would replace the real last answer in
        // Profile's sign-in health row with something false.
        if kind != .notAttempted && !(kind == .abortedByLoginPane && context == .background) {
            lastSilentRenewalSummary = Self.renewalSummary(kind: kind, at: now, context: context)
        }
        // Each context writes only its own slot. The foreground slot's
        // timestamp and outcome feed `shouldRetrySilentRenewal`; a
        // background outcome written there would make the foreground policy
        // wait an hour on the strength of a 20-second wake.
        if kind != .notAttempted && kind != .abortedByLoginPane {
            switch context {
            case .foreground:
                lastSilentRenewalAttemptAt = now
                lastSilentRenewalAttemptOutcome = kind
            case .background:
                lastBackgroundSilentRenewalAttemptAt = now
            }
        }
        guard persistsConfirmedDeadFlag else { return }
        let defaults = UserDefaults.lhf
        if let summary = lastSilentRenewalSummary {
            defaults.set(summary, forKey: Self.lastSilentRenewalSummaryKey)
        }
        if let at = lastSilentRenewalAttemptAt, let outcome = lastSilentRenewalAttemptOutcome {
            defaults.set(at.timeIntervalSince1970, forKey: Self.lastSilentRenewalAttemptAtKey)
            defaults.set(outcome.rawValue, forKey: Self.lastSilentRenewalAttemptOutcomeKey)
        }
        if let at = lastBackgroundSilentRenewalAttemptAt {
            defaults.set(at.timeIntervalSince1970, forKey: Self.lastBackgroundSilentRenewalAttemptAtKey)
        }
        defaults.set(silentRenewalConsecutiveLandings, forKey: Self.silentRenewalConsecutiveLandingsKey)
        if backgroundDuoStandDown {
            defaults.set(true, forKey: Self.backgroundDuoStandDownKey)
        } else {
            defaults.removeObject(forKey: Self.backgroundDuoStandDownKey)
        }
    }

    /// The failed-submission clock (`CanvasSessionRenewer.failedSubmissionSpacing`)
    /// as this instance sees it, seeded from the persisted copy at init and
    /// mirrored back by `setFailedSubmissionClock`. Held per instance so a
    /// test can seed and read it without writing the shared defaults domain.
    private(set) var failedCredentialSubmissionAt: Date? = AppState.persistedFailedCredentialSubmissionAt()

    private func setFailedSubmissionClock(_ date: Date) {
        failedCredentialSubmissionAt = date
        if persistsConfirmedDeadFlag {
            UserDefaults.lhf.set(date.timeIntervalSince1970, forKey: Self.lastFailedCredentialSubmissionAtKey)
        }
    }

    /// Forgets the failed-submission wait everywhere it lives: this
    /// instance, the persisted copy, and the running renewer's copy (which
    /// only ever takes the later of two clocks, so would keep it otherwise).
    private func clearFailedSubmissionClock() {
        failedCredentialSubmissionAt = nil
        if persistsConfirmedDeadFlag {
            UserDefaults.lhf.removeObject(forKey: Self.lastFailedCredentialSubmissionAtKey)
            // The degree portal's streak of failed submissions ends with it.
            UserDefaults.lhf.removeObject(forKey: Self.pathFailedStreakKey)
        }
        canvasSessionRenewer?.clearFailedSubmissionClock()
    }

    func seedFailedSubmissionClockForTesting(_ date: Date?) {
        failedCredentialSubmissionAt = date
    }

    private static func persistedFailedCredentialSubmissionAt() -> Date? {
        (UserDefaults.lhf.object(forKey: lastFailedCredentialSubmissionAtKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
    }

    private static func persistedCredentialSubmissionAt() -> Date? {
        (UserDefaults.lhf.object(forKey: lastCredentialSubmissionAtKey) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
    }

    /// Forgets the renewal history: Canvas disconnect (nothing left to
    /// renew) and a fresh interactive login (`landings` only).
    private func resetSilentRenewalHistory() {
        lastSilentRenewalSummary = nil
        lastSilentRenewalAttemptAt = nil
        lastSilentRenewalAttemptOutcome = nil
        lastBackgroundSilentRenewalAttemptAt = nil
        silentRenewalConsecutiveLandings = 0
        backgroundDuoStandDown = false
        clearFailedSubmissionClock()
        silentRenewalCannotProceed = false
        credentiallessLandings = 0
        // Honours the persistence flag like `recordSilentRenewal`: a state
        // under test must not delete keys in the shared domain either.
        guard persistsConfirmedDeadFlag else { return }
        let defaults = UserDefaults.lhf
        defaults.removeObject(forKey: Self.backgroundDuoStandDownKey)
        defaults.removeObject(forKey: Self.lastSilentRenewalSummaryKey)
        defaults.removeObject(forKey: Self.lastSilentRenewalAttemptAtKey)
        defaults.removeObject(forKey: Self.lastSilentRenewalAttemptOutcomeKey)
        defaults.removeObject(forKey: Self.lastBackgroundSilentRenewalAttemptAtKey)
        defaults.removeObject(forKey: Self.silentRenewalConsecutiveLandingsKey)
        defaults.removeObject(forKey: Self.lastCredentialSubmissionAtKey)
        defaults.removeObject(forKey: Self.duoTrustRenewalAttemptAtKey)
    }

    // MARK: - Duo remembered-device diagnostics

    /// Plain-language read of how long Duo will keep skipping its own
    /// prompt for this device — computed from a live Keychain-free cookie
    /// read (`refreshDuoRememberSummary()`), never persisted, `nil` until
    /// the first refresh completes (there's nothing stale worth showing
    /// before that; a launch is fast enough that this fills in almost
    /// immediately). Surfaced in `DiagnosticsReport`, under the "stay signed
    /// in" toggle's footer in `SettingsPage` (only while the toggle is on),
    /// and appended to the "simulate canvas logout" button's own output.
    /// Never a cookie VALUE — see `duoRememberSummary(cookies:now:)`'s doc
    /// comment for exactly what this does and doesn't read.
    @Published private(set) var duoRememberSummary: String?

    /// The expiry of Duo's longest-lived live remembered-device cookie. The
    /// student-facing Duo line in Profile uses only whether it is non-nil
    /// ("a live Duo cookie exists", i.e. trusted or not) and never shows the
    /// date: the cookie lives about 399 days while Penn's own remember window
    /// is about 30. A separate value rather than a parse of
    /// `duoRememberSummary`, which is a diagnostics string that also feeds
    /// `DiagnosticsReport`. `nil` means no live Duo cookie with an expiry, or
    /// nothing read yet; use `hasRefreshedDuoSummary` to tell those apart.
    /// Never a cookie value.
    @Published private(set) var duoTrustExpiry: Date?

    /// False until `refreshDuoRememberSummary()` has completed once. Without
    /// it the Duo line could not tell "not read yet" from "read and not
    /// trusted", and would claim the latter for the first moments of a launch.
    @Published private(set) var hasRefreshedDuoSummary = false

    // `ISO8601DateFormatter`/`DateFormatter` aren't `Sendable`, but every use
    // here is a simple stateless format call (no shared mutable
    // configuration is ever written after init) — same reasoning
    // `SessionCookieStore.isoFormatter`'s doc comment gives for the
    // identical `nonisolated(unsafe)` shape. Pinned to UTC/`en_US_POSIX` so
    // `duoRememberSummary(cookies:now:)` produces the exact same string
    // regardless of the calling device's (or test machine's) local time
    // zone — the same discipline this file's `AssistantContextDocument`
    // trap (CLAUDE.md) argues for, applied here for test determinism rather
    // than cache-prefix stability.
    nonisolated(unsafe) private static let duoRememberDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()

    /// Pure decision behind `duoRememberSummary`'s three possible shapes —
    /// `nonisolated` because `AppState` is `@MainActor` and a `static func`
    /// on it inherits that isolation by default (the `decidedText`/
    /// `tokenIsHealthyEnoughToSkipExpiryCheck` trap, CLAUDE.md), which would
    /// make this uncallable from a plain synchronous `swift-testing` test.
    /// It touches nothing but its own arguments and the stateless formatter
    /// above, so it has no business being isolated.
    ///
    /// `cookies` is expected to be PRE-FILTERED to the `duosecurity` domain
    /// by the caller (`refreshDuoRememberSummary()`) — this function doesn't
    /// filter by domain itself, since that's a trivial one-line concern
    /// separate from the actual logic worth unit-testing here (which
    /// expiry, if any, to report). Reads only `cookie.name` and
    /// `cookie.expiresDate`; a cookie's VALUE (Duo's actual trust token)
    /// never appears in the string this returns, matching the same
    /// never-a-cookie-value discipline `LoginRedirectLogEntry` and
    /// `DiagnosticsReport` already hold elsewhere in this codebase.
    ///
    /// Three shapes, in order:
    /// 1. `cookies` is empty — Duo has never (or no longer) left a
    ///    remembered-device cookie in this store at all.
    /// 2. At least one cookie has a real `expiresDate` — report the
    ///    LATEST one (Duo's own remember-device cookie renews on reuse, so
    ///    an older, now-superseded expiry could still be sitting alongside
    ///    a fresher one) and how many days out it is, floored to whole days
    ///    the same way `canvasAccessTokenDiagnosticDescription` already
    ///    reports token age elsewhere in this file. Deliberately does NOT
    ///    say Duo "remembers this device" until that date — a real phone
    ///    (2026-09-21) showed this cookie living 399 days out, and the
    ///    cookie's own lifetime (capped at 400 days by the browser, per the
    ///    `Set-Cookie: Max-Age`/`Expires` ceiling every browser enforces) is
    ///    NOT the same thing as Penn's actual remembered-device POLICY,
    ///    which Duo enforces server-side and can lapse long before the
    ///    cookie itself expires — the very case this whole feature exists
    ///    to catch shows up as a `.needsDuo` outcome despite a
    ///    still-unexpired cookie, not as this string going stale. The
    ///    wording says exactly that, so a reader doesn't read a 399-day
    ///    number as a promise this app can't back up.
    /// 3. `cookies` is non-empty but EVERY one is a true session cookie (no
    ///    `expiresDate` — Duo can mint these too, and they say nothing about
    ///    a remembered device since they die with the WebView process) —
    ///    report the count so a reader knows Duo cookies exist but none of
    ///    them mean "remembered," rather than this silently falling through
    ///    to shape 1's "no cookie at all" claim, which would be false.
    nonisolated static func duoRememberSummary(cookies: [HTTPCookie], now: Date) -> String {
        guard !cookies.isEmpty else {
            return "duo has no remembered-device cookie in the login store"
        }
        let withExpiry = cookies.compactMap { cookie -> (name: String, expires: Date)? in
            guard let expires = cookie.expiresDate else { return nil }
            return (cookie.name, expires)
        }
        guard let latest = withExpiry.max(by: { $0.expires < $1.expires }) else {
            return "duo: \(cookies.count) session-only cookies, none with an expiry"
        }
        let daysLeft = max(0, Int(latest.expires.timeIntervalSince(now) / 86_400))
        let dateString = duoRememberDateFormatter.string(from: latest.expires)
        let displayName = duoCookieDisplayName(latest.name)
        return "duo cookie \(displayName) lives until \(dateString) (\(daysLeft) days); "
            + "penn's own remember window is shorter and shows up here as needsDuo when it lapses"
    }

    /// The latest expiry among the Duo cookies that have not already expired
    /// (non-nil means a live Duo cookie exists; the date itself is not a
    /// promise of how long Penn will skip Duo), or `nil` when there is none (no cookies, only session cookies, or only
    /// expired ones). Same pre-filtered-to-`duosecurity` input as
    /// `duoRememberSummary(cookies:now:)` and the same "latest wins" rule,
    /// since Duo renews its cookie on reuse and an older expiry can sit
    /// beside a fresher one. A date already in the past is ignored so an
    /// expired cookie never counts as trust. Reads only `expiresDate`, never a name or a value, and is
    /// `nonisolated` for the same reason as its sibling above.
    ///
    /// Only Duo's remembered-device cookies count (2026-11-21): the jar also
    /// holds other Duo cookies that live a year, and the max over all of them
    /// kept the renewal's five-day window from ever opening. The cookie's
    /// purpose tag is the part of its name before the first `|`
    /// (`duoCookieDisplayName` explains the tag is not a secret and the part
    /// after the `|` is); the remembered-device tag is `browsertrust`.
    nonisolated static func duoTrustExpiry(cookies: [HTTPCookie], now: Date) -> Date? {
        cookies
            .filter { duoCookieTag($0.name) == duoTrustCookieTag }
            .compactMap { $0.expiresDate }
            .filter { $0 > now }
            .max()
    }

    nonisolated static let duoTrustCookieTag = "browsertrust"

    /// The purpose tag of a Duo cookie name: everything before the first `|`.
    nonisolated static func duoCookieTag(_ name: String) -> String {
        guard let separator = name.firstIndex(of: "|") else { return name }
        return String(name[name.startIndex..<separator])
    }

    /// Truncates a Duo cookie name to everything before its first `|` plus
    /// a trailing `…`, or the name unchanged if it has no `|` at all. Duo's
    /// own remembered-device cookie names embed a per-device identifier
    /// after that separator (a real one seen on-device, 2026-09-21:
    /// `trc|DUTKR0NGCLJFQTDS0HKM|DAERLE1A5S4KKX9U2Q6M`) — this string ends
    /// up in `DiagnosticsReport` and, from there, in "report a problem"
    /// emails, so the identifier half never leaves this function. The
    /// prefix before the first `|` (`trc` in the example above) is Duo's
    /// own cookie-purpose tag, not a per-device secret, so it's the useful
    /// part worth keeping.
    nonisolated private static func duoCookieDisplayName(_ name: String) -> String {
        guard let separator = name.firstIndex(of: "|") else { return name }
        return String(name[name.startIndex...separator]) + "…"
    }

    /// Recomputes `duoRememberSummary` from the persistent login WebView's
    /// own cookie jar (`LoginDataStores.canvas`) — Duo's remembered-device
    /// trust (the student's own "Yes, this is my device" answer, good for
    /// about 30 days by Duo's own default) lives entirely in a cookie
    /// there, not anywhere this app controls or persists itself. Read-only,
    /// the same "never write into `LoginDataStores.canvas`" discipline
    /// `CanvasSessionRenewer` already follows for this identical store.
    ///
    /// Called after every event that could plausibly change this: a
    /// completed interactive login (`noteCanvasLoginSessionCaptured()`,
    /// fire-and-forget — see that method's own comment on why), every
    /// silent renewal outcome (`applyRenewalOutcome`, fire-and-forget for
    /// the same reason — a `.needsDuo` or a `.renewed`-via-Duo-pass-through
    /// attempt just touched this exact cookie), directly and awaited from
    /// `simulateCanvasLogoutForTesting()` (so that button's own output is
    /// never stale by even one fire-and-forget `Task`'s worth of a race),
    /// and on app foreground (`ContentView.refresh()`).
    func refreshDuoRememberSummary() async {
        // Attach a web view to the store first, or a cold process reads an
        // empty jar (see `LoginDataStores.warmCanvasStore`).
        LoginDataStores.warmCanvasStore()
        let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
            LoginDataStores.canvas.httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        let duoCookies = cookies.filter { $0.domain.localizedCaseInsensitiveContains("duosecurity") }
        let now = Date()
        #if DEBUG
        // Counts only: how many cookies the store answered with, and how many
        // of them are Duo's, so an empty read is visible on a phone.
        DebugRenewalLog.record("duo jar: \(cookies.count) cookies, \(duoCookies.count) duo")
        #endif
        duoRememberSummary = Self.duoRememberSummary(cookies: duoCookies, now: now)
        duoTrustExpiry = Self.duoTrustExpiry(cookies: duoCookies, now: now)
        hasRefreshedDuoSummary = true
    }

    /// True while `CanvasLoginPane` (OnboardingView.swift) is on screen — set
    /// on its appear, cleared on its disappear. Not `@Published`: nothing
    /// renders off this, it exists purely as a guard `CanvasSessionRenewer`
    /// consults before touching `LoginDataStores.canvas` (session-longevity
    /// Layer 2 — see that type's doc comment), so a background silent-renewal
    /// attempt can never run concurrently with the visible login pane reading
    /// from/writing to the same isolated `WKWebsiteDataStore`.
    /// The `didSet` closes the guard's other half: the gate stops a NEW
    /// silent attempt while the pane is open, and this aborts an ALREADY
    /// IN-FLIGHT one the moment the pane opens — likely in practice, since
    /// the same expiry transition that starts a silent attempt also surfaces
    /// the reconnect banner the user is now responding to. Both types are
    /// `@MainActor`, so the teardown is synchronous with the flag flip.
    var isCanvasLoginPaneActive = false {
        didSet {
            if isCanvasLoginPaneActive {
                canvasSessionRenewer?.abortForLoginPane()
            }
        }
    }

    /// Lazily-created, reused across calls so its own cooldown/in-flight
    /// state (see `CanvasSessionRenewer.gate`) persists between the multiple
    /// observer sites that can trigger `attemptSilentCanvasRenewal()`.
    private var canvasSessionRenewer: CanvasSessionRenewer?

    /// Recomputes `canvasSessionExpired` from `SessionCookieStore`'s current
    /// Keychain state. Call after anything that could change it: connecting,
    /// disconnecting, or a periodic dashboard refresh.
    ///
    /// A false-to-true transition here is also the trigger for a SILENT
    /// Canvas re-login attempt (session-longevity Layer 2 —
    /// `CanvasSessionRenewer`), fired once per transition rather than from
    /// every individual call site: `CanvasSessionRenewer.renewIfNeeded()`'s
    /// own cooldown/in-flight/pane-active guards make it safe to call from
    /// the launch/connect/disconnect recompute sites without any further
    /// gating here. `disconnectCanvas()` calls this too, but never actually
    /// trips this branch in practice: it clears `canvasLoginEverCaptured`
    /// first, and `SessionCookieStore.remove(service:)` deletes that
    /// service's Keychain item outright, so neither the login-is-missing
    /// rule below nor `isExpired(service:)` — which requires a NON-empty,
    /// now-all-stale persisted set — reads `true` afterward. No
    /// special-casing needed for that call site.
    ///
    /// The Keychain-derived input has two halves. `isExpired(service:)` is
    /// "something is saved and none of it is live"; `canvasLoginIsMissing` is
    /// "nothing is saved, but this install did log in once" (see
    /// `canvasLoginEverCaptured` for the 2026-10-10 incident). Either one
    /// raises the same flag, so the banner and the renew-on-open trigger
    /// below treat a deleted session exactly as they treat an aged one.
    ///
    /// ORs in `canvasSessionConfirmedDead` alongside the Keychain check — the
    /// sticky, server-side-proven half of the flag (see that property's doc
    /// comment). Either input alone is enough to show the banner: a
    /// explicitly expired cookie set, OR a client-side-live one a real
    /// renewal attempt already proved dead against Penn's IdP.
    ///
    /// A healthy access token (see `tokenIsHealthyEnoughToSkipExpiryCheck`)
    /// now short-circuits BOTH of those inputs to `false`: a token with
    /// months left on it means the reconnect banner has nothing useful to
    /// ask the student to do, since the very login that would clear it also
    /// mints a fresh token, and the point of minting one at all is that the
    /// student stops seeing this banner whenever their cookie session is
    /// rejected. Only once the token itself is
    /// absent or has entered its own `renewalWindow` does this fall back to
    /// the cookie-only rule above — so the banner still shows, once, in the
    /// weeks before the token's ~120-day ceiling, same as it always has for
    /// a cookie-only install.
    func refreshCanvasSessionExpiredState() {
        let wasExpired = canvasSessionExpired
        let now = Date()
        if Self.tokenIsHealthyEnoughToSkipExpiryCheck(canvasAccessTokenOnFile, now: now) {
            canvasSessionExpired = false
        } else {
            let cookieSessionExpired = cookieSessionExpiredOverrideForTesting ?? SessionCookieStore.isExpired(service: .canvas)
            let loginMissing = canvasLoginIsMissing
            if !hasFinishedInit,
               Self.shouldProbeBeforeExpiring(
                   clockExpired: cookieSessionExpired,
                   loginMissing: loginMissing,
                   confirmedDead: canvasSessionConfirmedDead,
                   canProbe: canProbeSessionOnceInitialized
               ) {
                // `init`'s own recompute: `renewalContext` is still the
                // default `.foreground` here even on a cold background wake
                // (`beginWake` marks it afterwards), so a probe started now
                // could run unawaited in the background. Leave the flag
                // alone and start nothing; the first `ContentView.refresh()`
                // probes moments later in a real foreground, and a wake's
                // `run()` recomputes after marking its context.
                return
            }
            if Self.shouldProbeBeforeExpiring(
                clockExpired: cookieSessionExpired,
                loginMissing: loginMissing,
                confirmedDead: canvasSessionConfirmedDead,
                canProbe: canProbeSession
            ) {
                // The clock is the ONLY reason to call this session expired,
                // and the clock is not evidence (see
                // `shouldProbeBeforeExpiring`). Leave the flag where it is,
                // ask Canvas, and let the verdict set it.
                if let aliveAt = lastSessionProbeAliveAt, now.timeIntervalSince(aliveAt) < Self.sessionProbeAliveReuse {
                    canvasSessionExpired = false
                } else if let startedAt = lastSessionProbeAt, now.timeIntervalSince(startedAt) < Self.sessionProbeThrottle {
                    // A `.dead` or `.unknown` answer is not cached like
                    // `.alive`, and about a dozen sites recompute: offline,
                    // each would otherwise fire its own 15 s GET.
                } else {
                    startSessionProbe()
                }
                return
            }
            // The probe's `.dead` verdict is a server-side fact like
            // `canvasSessionConfirmedDead` (item 13). Left out, this
            // recompute, which about a dozen sites run, set the flag back to
            // false a moment after `applySessionProbeResult(.dead)` raised
            // it whenever the cookies were under 24 hours old, so the
            // retry policy saw "not expired" and the dead verdict was
            // forgotten. It clears only on a successful renewal, an alive
            // answer or a new interactive login (`invalidateSessionProbe`).
            canvasSessionExpired = cookieSessionExpired || loginMissing || canvasSessionConfirmedDead
                || sessionProbeSaidDead
            // Keepalive (2026-11-02): Canvas expires the session a day after
            // its LAST REQUEST, so a student who opens the app every few
            // hours but whose only fetches fail or are skipped would still
            // lose it. A session the clock still calls live but that has not
            // been stamped for 12 hours is asked about now; an `.alive`
            // answer re-stamps the cookies, which also resets Canvas's own
            // window. A `.dead` answer starts the silent renewal, as ever.
            if !canvasSessionExpired, canProbeSession, pendingSessionProbe == nil,
               Self.shouldKeepAliveProbe(
                   newestCaptureAt: keepAliveNewestCapture(),
                   now: now,
                   lastAliveAt: lastSessionProbeAliveAt
               ),
               lastSessionProbeAt.map({ now.timeIntervalSince($0) >= Self.sessionProbeThrottle }) ?? true {
                startSessionProbe()
            }
        }
        if canvasSessionExpired && !wasExpired {
            #if DEBUG
            DebugRenewalLog.record("canvasSessionExpired false -> true, triggering silent renewal")
            #endif
            startSilentCanvasRenewal()
        }
    }

    // MARK: - Ask Canvas before believing the clock

    /// Pure rule: does this recompute need an answer from Canvas before it
    /// may raise `canvasSessionExpired`? Only when the 24-hour clock is the
    /// SOLE reason. A deleted session (`loginMissing`) and a session a real
    /// renewal already proved dead (`confirmedDead`) are server- or
    /// Keychain-side facts and raise the flag at once, as before.
    ///
    /// Why the clock alone is not enough (2026-11-01, Marco's phone,
    /// docs/SIGNOUT_2026-11-01.md): Canvas's cookie lives a day from the
    /// last request, the app only re-stamps it when something fetches, so a
    /// phone left closed for a day reads "expired" while Canvas still
    /// accepts the cookies. The banner then showed over a live session until
    /// the next grade fetch rotated the cookie. The wrong fix is to change
    /// the 24-hour rule in `SessionCookieStore.load`: that rule is what
    /// starts a renewal on open (CLAUDE.md, the 24-hour trap). It stays;
    /// what the app does with its answer changes.
    nonisolated static func shouldProbeBeforeExpiring(
        clockExpired: Bool,
        loginMissing: Bool,
        confirmedDead: Bool,
        canProbe: Bool
    ) -> Bool {
        canProbe && clockExpired && !loginMissing && !confirmedDead
    }

    /// Pure rule: should a probe run just to keep Canvas's one-day window
    /// open? Yes when the newest Canvas session cookie was captured at least
    /// `minimumAge` ago (12 hours in the foreground, 6 in a background wake)
    /// and no `.alive` answer is newer than `sessionProbeAliveReuse`, which
    /// covers a re-stamp the Keychain refused. No capture on record, or one
    /// in the future (clock change), is a no. The 24-hour rule is not
    /// involved: a clock-expired session goes through
    /// `shouldProbeBeforeExpiring` instead.
    nonisolated static func shouldKeepAliveProbe(
        newestCaptureAt: Date?,
        now: Date,
        lastAliveAt: Date?,
        minimumAge: TimeInterval = AppState.keepAliveForegroundAge
    ) -> Bool {
        guard let newestCaptureAt else { return false }
        guard now.timeIntervalSince(newestCaptureAt) >= minimumAge else { return false }
        if let lastAliveAt, now.timeIntervalSince(lastAliveAt) < sessionProbeAliveReuse { return false }
        return true
    }

    nonisolated static let keepAliveForegroundAge: TimeInterval = 12 * 60 * 60
    nonisolated static let keepAliveBackgroundAge: TimeInterval = 6 * 60 * 60

    /// Test seam for the capture time the keepalive reads; the real read is
    /// the Keychain, which the test runner never touches.
    private var keepAliveNewestCaptureForTesting: (() -> Date?)?

    func setKeepAliveNewestCaptureForTesting(_ loader: (() -> Date?)?) {
        keepAliveNewestCaptureForTesting = loader
    }

    private func keepAliveNewestCapture() -> Date? {
        if let keepAliveNewestCaptureForTesting { return keepAliveNewestCaptureForTesting() }
        return SessionCookieStore.newestCanvasSessionCaptureAt()
    }

    /// The background wake's keepalive: one GET, no WebView, awaited before
    /// the wake's fetches so they ride a freshly stamped session. Runs only
    /// when the newest capture is at least 6 hours old and the clock still
    /// calls the session live (a clock-expired one is already the wake's
    /// renewal). Its `.dead` answer sets the flags but never starts a
    /// renewal (`applySessionProbeResult`): the wake does exactly what it did
    /// before this existed, and the foreground retry picks the rest up on
    /// the next open. The probe's own timeout is 8 seconds so a bad network
    /// cannot spend the wake's ~30.
    func runBackgroundKeepAliveProbe(now: Date = Date()) async {
        #if DEBUG
        if debugSkipSessionProbe { noteProbeSkipped(); return }
        #endif
        guard renewalContext == .background, hasFinishedInit, !isUsingFixtureData,
              !canvasSessionExpired, pendingSessionProbe == nil else { return }
        guard sessionProbeForTesting != nil || !SharedDefaults.isTestRunner else { return }
        guard Self.shouldKeepAliveProbe(
            newestCaptureAt: keepAliveNewestCapture(),
            now: now,
            lastAliveAt: lastSessionProbeAliveAt,
            minimumAge: Self.keepAliveBackgroundAge
        ) else { return }
        #if DEBUG
        DebugRenewalLog.record("background keepalive probe")
        #endif
        startSessionProbe(timeout: 8)
        await awaitPendingSessionProbe()
    }

    /// Which cookies to save back after the probe said `.alive`: the Canvas
    /// SESSION cookies from the folded jar, with any the probe's own response
    /// rotated winning. Name-filtered through
    /// `CanvasSessionRenewer.isCanvasSessionCookie`, so the analytics
    /// cookies on the same domain (`_ga`, the 2026-10-08 trap) and anything
    /// from another host never reach the Keychain.
    static func cookiesToRestamp(
        folded: [HTTPCookie],
        rotated: [HTTPCookie],
        canvasHost: String
    ) -> [HTTPCookie] {
        func key(_ c: HTTPCookie) -> String { "\(c.name)|\(c.domain)|\(c.path)" }
        let rotatedSession = rotated.filter { CanvasSessionRenewer.isCanvasSessionCookie($0, canvasHost: canvasHost) }
        let rotatedKeys = Set(rotatedSession.map(key))
        let keptFolded = folded.filter {
            CanvasSessionRenewer.isCanvasSessionCookie($0, canvasHost: canvasHost) && !rotatedKeys.contains(key($0))
        }
        return keptFolded + rotatedSession
    }

    /// How long an `.alive` answer is reused before the next clock-only
    /// recompute asks again. The recompute runs from about a dozen sites; one
    /// GET per five minutes is plenty, and it covers the case where the
    /// Keychain refused the re-stamp so the clock still reads expired.
    nonisolated private static let sessionProbeAliveReuse: TimeInterval = 10 * 60

    /// Foreground only, never from `init`, never against fixtures, and under
    /// the test runner only when a test injected a probe (so no existing test
    /// touches the network). The clock-driven probe is foreground only; a wake's only probe is the 6-hour keepalive (`runBackgroundKeepAliveProbe`). Background keeps today's clock-driven
    /// behaviour: a probe there is not awaited by the wake, which would end
    /// the process mid-request. Not from `init` because `renewalContext` is
    /// still the default `.foreground` while `init` runs, even on a cold
    /// background wake.
    private var canProbeSession: Bool {
        hasFinishedInit && canProbeSessionOnceInitialized
    }

    /// Everything `canProbeSession` needs except "init is done", so `init`'s
    /// own recompute can tell "would probe, but must wait" from "never
    /// probes here" (which keeps today's clock behaviour).
    private var canProbeSessionOnceInitialized: Bool {
        guard renewalContext == .foreground, !isUsingFixtureData else { return false }
        #if DEBUG
        if debugSkipSessionProbe { noteProbeSkipped(); return false }
        #endif
        if sessionProbeForTesting != nil { return true }
        return !SharedDefaults.isTestRunner
    }

    /// False until `init` has run its first recompute; see there.
    private var hasFinishedInit = false

    /// Minimum gap between probe STARTS when the last answer was not
    /// `.alive`.
    private static let sessionProbeThrottle: TimeInterval = 60

    /// Test seam: replaces both the cookie fold and the network call. A
    /// per-instance closure, like the other `...ForTesting` seams, so no
    /// shared state is written.
    /// Receives the jar the real probe would have sent. Because the real
    /// loader reads the Keychain, `savedCookieLoaderForTesting` stands in for
    /// `loadIncludingClockStale` and the WebView is not consulted at all.
    private var sessionProbeForTesting: (([HTTPCookie]) async -> CanvasSessionProbe.Result)?
    private var savedCookieLoaderForTesting: (() -> [HTTPCookie])?

    func setSessionProbeForTesting(
        savedCookies: (() -> [HTTPCookie])? = nil,
        _ probe: (([HTTPCookie]) async -> CanvasSessionProbe.Result)?
    ) {
        sessionProbeForTesting = probe
        savedCookieLoaderForTesting = savedCookies
    }

    /// The probe's jar: live WebView cookies folded over every saved cookie
    /// the server has not dated as dead (`loadIncludingClockStale`), live
    /// winning on name|domain|path, host-filtered. This is the same fold
    /// `AutoSyncCoordinator.canvasCookies` does, but that helper fetches and
    /// folds in one step over `load()`, which is exactly what drops the
    /// cookie being asked about; so the three-line fold is repeated here over
    /// the other loader.
    static func probeJar(live: [HTTPCookie], saved: [HTTPCookie], canvasHost: String) -> [HTTPCookie] {
        let liveKeys = Set(live.map { "\($0.name)|\($0.domain)|\($0.path)" })
        let merged = saved.filter { !liveKeys.contains("\($0.name)|\($0.domain)|\($0.path)") } + live
        if canvasHost == CanvasInstallation.penn.host {
            return merged.filter { $0.domain.localizedCaseInsensitiveContains("canvas") }
        }
        return merged.filter { AutoSyncCoordinator.cookie($0, belongsTo: canvasHost) }
    }

    /// The probe currently running, if any; at most one at a time.
    private(set) var pendingSessionProbe: Task<Void, Never>?
    private var lastSessionProbeAliveAt: Date?
    private var lastSessionProbeAt: Date?
    /// Distinguishes one probe from the next, like `silentRenewalGeneration`:
    /// a probe that outlives a disconnect, a school switch or a fresh login
    /// must not apply its answer (a late `.alive` would re-merge the deleted
    /// session into the Keychain; a late `.dead` would start a renewal for a
    /// login that no longer exists).
    private(set) var sessionProbeGeneration = 0
    /// In-memory only: the last probe said Canvas rejects the session. The
    /// banner counts it as a verdict, so a `.dead` followed by a refused
    /// (`.notAttempted`) renewal still tells the student.
    @Published private(set) var sessionProbeSaidDead = false

    /// Drops any in-flight probe and everything remembered from earlier
    /// answers. Called on disconnect, school switch and a fresh login.
    private func invalidateSessionProbe() {
        sessionProbeGeneration += 1
        pendingSessionProbe?.cancel()
        pendingSessionProbe = nil
        lastSessionProbeAliveAt = nil
        lastSessionProbeAt = nil
        sessionProbeSaidDead = false
    }

    /// Waits for the probe the last recompute started, if any. Call it right
    /// after that recompute and before fetching, like
    /// `awaitPendingSilentRenewal()`.
    func awaitPendingSessionProbe() async {
        await pendingSessionProbe?.value
    }

    private func startSessionProbe(timeout: TimeInterval = 15) {
        guard pendingSessionProbe == nil else { return }
        lastSessionProbeAt = Date()
        let generation = sessionProbeGeneration
        let host = canvasInstallation.host
        let base = canvasBaseURL
        let injected = sessionProbeForTesting
        let savedLoader = savedCookieLoaderForTesting
        pendingSessionProbe = Task { @MainActor [weak self] in
            let result: CanvasSessionProbe.Result
            let folded: [HTTPCookie]
            if let injected {
                folded = Self.probeJar(live: [], saved: savedLoader?() ?? [], canvasHost: host)
                result = await injected(folded)
            } else {
                let live: [HTTPCookie] = await withCheckedContinuation { continuation in
                    LoginDataStores.canvas.httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
                }
                folded = Self.probeJar(
                    live: live,
                    saved: SessionCookieStore.loadIncludingClockStale(service: .canvas),
                    canvasHost: host
                )
                result = await CanvasSessionProbe.probeDetailed(baseURL: base, cookies: folded, timeout: timeout)
            }
            guard let self, self.sessionProbeGeneration == generation else { return }
            self.applySessionProbeResult(result, folded: folded, canvasHost: host)
            self.pendingSessionProbe = nil
        }
    }

    private func applySessionProbeResult(_ result: CanvasSessionProbe.Result, folded: [HTTPCookie], canvasHost: String) {
        switch result.verdict {
        case .alive:
            let stamp = Self.cookiesToRestamp(folded: folded, rotated: result.rotatedCookies, canvasHost: canvasHost)
            SessionCookieStore.merge(stamp, service: .canvas)
            lastSessionProbeAliveAt = Date()
            sessionProbeSaidDead = false
            noteCanvasSessionProvenAlive()
            // Alive means Duo is waiting on nothing (2026-11-02).
            if autoLoginAwaitingDuo { setAutoLoginAwaitingDuo(false) }
            // Set directly rather than recomputing: with the Keychain write
            // refused (or the override seam on) the clock may still read
            // expired, and a recompute would just ask again.
            canvasSessionExpired = false
            #if DEBUG
            DebugRenewalLog.record("session probe: alive, re-stamped \(stamp.count) cookies")
            #endif
        case .dead:
            #if DEBUG
            DebugRenewalLog.record("session probe: dead")
            #endif
            sessionProbeSaidDead = true
            let wasExpired = canvasSessionExpired
            canvasSessionExpired = true
            // Never from a background wake: a keepalive probe there must not
            // start a WebView renewal the wake would not have made before.
            if !wasExpired && renewalContext == .foreground {
                #if DEBUG
                DebugRenewalLog.record("canvasSessionExpired false -> true, triggering silent renewal")
                #endif
                startSilentCanvasRenewal()
            }
        case .unknown:
            // Offline or no answer: no news is not "signed out".
            #if DEBUG
            DebugRenewalLog.record("session probe: unknown, flag unchanged")
            #endif
        }
    }

    // MARK: - Status line

    /// The one thing the dashboard may say about the Canvas session.
    /// Owner's rule (Marco, 2026-11-02): "The student signs in once, and the
    /// app must never show a sign-out banner again. Anything that breaks is
    /// the app's job to fix silently. If the connection is slow it may show
    /// 'slow connection \u{00B7} reconnecting'." This replaced the "reconnect
    /// canvas" banner and its `bannerHasVerdict` rule, which had to guess
    /// whether the clock, a probe or a failed attempt was enough to alarm
    /// the student (it was not, on 2026-11-01).
    enum CanvasSessionStatusLine: Equatable {
        case none
        /// A silent renewal has run for 3 seconds or more.
        case reconnecting
        /// The hidden renewer tapped Duo's push; the student approves it in
        /// Duo Mobile.
        case duoPush
        /// A foreground attempt timed out at Duo and latched
        /// `autoLoginAwaitingDuo`; the student finishes it in the login pane.
        case duoNeedsYou
        /// Penn rejected the saved password.
        case passwordChanged
        /// The Canvas login is gone and there is no saved password to
        /// restore it with.
        case signInNeeded
        /// The Keychain refused the PennKey password write (item 17). Not a
        /// rejected password; nothing about renewal is disabled.
        case couldntSavePassword
    }

    /// Pure rule behind the status line, in priority order. What never
    /// produces a line: the 24-hour clock, `canvasSessionExpired`, a
    /// confirmed-dead latch, a dead probe, and a failed, timed-out or
    /// landed-on-login attempt. Those are the app's to fix silently; the
    /// student hears only about the things that need them (a changed
    /// password, a Duo tap, a sign-in that cannot be restored) or that the
    /// connection is slow. The wrong fix is bringing a banner back "just for
    /// confirmed-dead sessions": that latch is exactly what showed over a
    /// live session on 2026-11-01.
    nonisolated static func canvasSessionStatusLine(
        renewalInFlight: Bool,
        inFlightFor: TimeInterval,
        duoPushSent: Bool,
        awaitingDuo: Bool,
        passwordRejected: Bool,
        loginMissing: Bool,
        hasSavedCredentials: Bool,
        sessionExpired: Bool = true,
        saveFailed: Bool = false,
        forcedRenewal: Bool = false
    ) -> CanvasSessionStatusLine {
        if passwordRejected { return .passwordChanged }
        if saveFailed { return .couldntSavePassword }
        // Only over a session the app believes dead: a latch left over from
        // a missed push must not speak over a live one (2026-11-02 review).
        if awaitingDuo && sessionExpired && !renewalInFlight { return .duoNeedsYou }
        if loginMissing && !hasSavedCredentials { return .signInNeeded }
        // A push the forced Duo-trust renewal sent is still the student's to
        // approve, so that line stays; "reconnecting" does not, because a
        // forced attempt runs over a live session and nothing is being
        // reconnected (`silentRenewalIsForced`).
        if renewalInFlight && duoPushSent { return .duoPush }
        if renewalInFlight && inFlightFor >= 3 && !forcedRenewal { return .reconnecting }
        return .none
    }

    /// Exact host match for Duo's cookies (`-LHFForgetDuoTrust`): the domain
    /// itself or a subdomain, never a lookalike that merely contains the name.
    nonisolated static func isDuoCookieDomain(_ domain: String) -> Bool {
        let d = domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return d == "duosecurity.com" || d.hasSuffix(".duosecurity.com")
    }

    /// True when a Canvas reconnect is the app's own job right now: a saved
    /// PennKey password that has not been rejected, or a renewal or probe
    /// already pending. Copy that used to say "reconnect canvas" because the
    /// 24-hour clock emptied the cookie read says nothing, or "reconnecting",
    /// when this is true; "reconnect canvas" stays for a login that is gone
    /// with no saved password.
    var canvasReconnectIsAutomatic: Bool {
        if isSilentRenewalInFlight || pendingSessionProbe != nil { return true }
        return autoLoginDisabledReason == nil && PennKeyCredentialStore.hasCredentials
    }

    /// The rule over this instance's state at `now`. The Keychain-reading
    /// inputs are evaluated only when they can matter, because the dashboard
    /// asks on every body pass.
    func canvasSessionStatusLine(at now: Date = Date()) -> CanvasSessionStatusLine {
        guard !isUsingFixtureData else { return .none }
        // "Missing" also covers a session that silent renewal has given up on
        // for lack of anything to fill (item 15): the same row, no new
        // banner.
        let missing = canvasSessionExpired && (canvasLoginIsMissing || silentRenewalCannotProceed)
        return Self.canvasSessionStatusLine(
            renewalInFlight: isSilentRenewalInFlight,
            inFlightFor: silentRenewalStartedAt.map { now.timeIntervalSince($0) } ?? 0,
            duoPushSent: duoPushSent,
            awaitingDuo: autoLoginAwaitingDuo,
            passwordRejected: autoLoginDisabledReason != nil,
            loginMissing: missing,
            hasSavedCredentials: missing ? hasCredentialForSilentRenewal : false,
            sessionExpired: canvasSessionExpired,
            saveFailed: credentialSaveFailed,
            forcedRenewal: silentRenewalIsForced
        )
    }

    /// Pure decision behind the token short-circuit in
    /// `refreshCanvasSessionExpiredState()` above — kept static/pure for the
    /// same testability reason as `confirmedDeadAfterRenewal` below. A token
    /// with a `nil` `expiresAt` (Canvas allows a null expiration for some
    /// account types — see `CanvasAccessTokenPolicy.isUsable`) reads as
    /// "never expires," the same treatment that case gets everywhere else in
    /// this file. `nonisolated` because `AppState` is `@MainActor` and a static
    /// on it inherits that isolation -- the first compile of v6 failed on a
    /// plain test suite calling this (CLAUDE.md, the `decidedText` trap);
    /// it reads nothing but its arguments, so it has no business being
    /// isolated.
    nonisolated static func tokenIsHealthyEnoughToSkipExpiryCheck(_ token: CanvasAccessToken?, now: Date) -> Bool {
        guard let token, CanvasAccessTokenPolicy.isUsable(token, now: now) else { return false }
        guard let expiresAt = token.expiresAt else { return true }
        return expiresAt.timeIntervalSince(now) > CanvasAccessTokenPolicy.renewalWindow
    }

    // MARK: - Sticky dead-state pure decisions

    /// Pure decision behind wiring a silent-renewal `Outcome` into
    /// `canvasSessionConfirmedDead` — mirrors `CanvasSessionRenewer`'s own
    /// documented "pure decision logic" pattern (see `gate(...)` /
    /// `classifyFinalHost(...)` there) so this is unit-testable without
    /// constructing an `AppState` or touching WebKit at all.
    ///
    /// `.landedOnLoginPage` (twice running, in the foreground; see the
    /// Context section below) is a real network round trip against Penn's
    /// IdP that ended somewhere other than a fresh Canvas session — that's
    /// the server-side proof of death this flag exists to record.
    /// (`.timedOut` used to be in this group and no longer is: a timeout
    /// proves nothing.) `.passwordRejected` joins it: a stored PennKey password was
    /// actually submitted and the chain landed back on the login form
    /// instead of Duo/Canvas, which is just as much proof the session needs
    /// a real (human) login as the no-credentials case. `.renewed` is the
    /// opposite proof: the session is alive, so any prior "confirmed dead"
    /// record is stale and gets cleared.
    ///
    /// `.needsDuo` ALSO confirms the session dead, not merely "unchanged" —
    /// a real-device run found this the hard way: the password was accepted
    /// (proof the credential half of the login is fine) and the chain still
    /// didn't reach Canvas, because only Duo stands between here and a live
    /// session, and only the student can answer Duo. That is exactly as much
    /// proof the CANVAS session needs a human as `.landedOnLoginPage` is —
    /// the earlier reasoning here ("proves nothing either way about the
    /// Canvas session") mixed up "is the stored password good" (a separate
    /// question, tracked by `autoLoginDisabledReason`/`autoLoginAwaitingDuo`,
    /// not this flag) with "is Canvas signed in right now" (this flag's only
    /// job, answered by this outcome: no). Returning `current` here left
    /// `canvasSessionExpired` false and the reconnect banner hidden after a
    /// real Duo-gated logout, which also silently starved `canUseGradeWatcher`
    /// (cookies-or-`canvasSessionExpired`) of the one signal that would have
    /// kept its button showing. Only `.notAttempted`
    /// (cooldown/in-flight/pane-active/test-runner) and `.abortedByLoginPane`
    /// (the attempt never actually reached the IdP) prove nothing either way
    /// now, so `current` passes through unchanged for those two alone.
    ///
    /// **Context (2026-10-09, docs/SIGNOUT_INVESTIGATION.md H2/H3).** The
    /// rule above latched on the first bad outcome and nothing ever retried,
    /// so one slow Duo page or one bad connection showed the banner until a
    /// manual login. It now distinguishes how strong the evidence is:
    /// - `.renewed` clears the flag in any context.
    /// - `.passwordRejected` latches in any context: a rejected password is
    ///   never retried, whoever saw it.
    /// - In `.background`, nothing else latches. A background wake has a
    ///   throttled WebView and a 20 s budget, so its failures are weak
    ///   evidence, and a `.needsDuo` there would also have set the
    ///   awaiting-Duo latch against a Duo prompt the student never saw.
    /// - In `.foreground`, `.needsDuo` still latches (only a human clears it).
    ///   `.timedOut` is unknown and never latches (`current` passes
    ///   through). `.landedOnLoginPage` latches only when
    ///   `priorConsecutiveLandings` is at least 1, i.e. on the SECOND
    ///   landing in a row; the first is retried under
    ///   `shouldRetrySilentRenewal`. The cookie rule in
    ///   `SessionCookieStore.load` still marks the session expired
    ///   independently, so not latching here does not hide the banner for an
    ///   aged-out cookie.
    nonisolated static func confirmedDeadAfterRenewal(
        current: Bool,
        outcome: CanvasSessionRenewer.Outcome,
        context: RenewalContext = .foreground,
        priorConsecutiveLandings: Int = 0
    ) -> Bool {
        switch outcome {
        case .renewed:
            return false
        case .passwordRejected:
            return true
        case .abortedByLoginPane, .notAttempted:
            return current
        case .needsDuo:
            return context == .foreground ? true : current
        case .timedOut:
            return current
        case .landedOnLoginPage:
            guard context == .foreground else { return current }
            return priorConsecutiveLandings >= 1 ? true : current
        }
    }

    /// Pure decision behind clearing `canvasSessionConfirmedDead` from a
    /// Grade Watcher refresh: `lastRefreshed` only advances when at least one
    /// course fetch actually succeeded (`GradeWatcherStore`'s own doc
    /// comment), and a successful course fetch could only have happened with
    /// a live, cookie-authed session — so an advance is proof strong enough
    /// to clear a "confirmed dead" record even though this refresh never
    /// went near `CanvasSessionRenewer`/the IdP at all.
    static func renewalProvedSessionAlive(
        lastRefreshedBefore: Date?,
        lastRefreshedAfter: Date?
    ) -> Bool {
        guard let lastRefreshedAfter else { return false }
        return lastRefreshedAfter != lastRefreshedBefore
    }

    /// Attempts one SILENT Canvas re-login (session-longevity Layer 2) before
    /// the user ever sees the "needs a refresh" banner — see
    /// `CanvasSessionRenewer`'s doc comment for the full mechanism and its
    /// safety rules. Production triggers go through
    /// `startSilentCanvasRenewal()` (which can be awaited); safe to call
    /// redundantly since the renewer's own guards make repeat calls within
    /// the same cooldown window a no-op.
    ///
    /// Gated here (rather than inside `CanvasSessionRenewer`) on
    /// `isUsingFixtureData`: that flag is `AppState`'s own state, and the
    /// renewer is deliberately kept free of any `AppState` dependency beyond
    /// the `isLoginPaneActive` closure it's constructed with.
    func attemptSilentCanvasRenewal() async {
        _ = await performSilentCanvasRenewal()
    }

    /// The actual body `attemptSilentCanvasRenewal()` always ran, factored
    /// out so it can hand its `Outcome` back to a caller that wants one —
    /// every production call site is fire-and-forget through the Void
    /// wrapper above, unchanged; the only other caller is the DEBUG-only
    /// `attemptSilentCanvasRenewalForTesting()` below, which exists purely
    /// so the "simulate canvas logout" test button (SettingsPage.swift) can
    /// report which `CanvasSessionRenewer.Outcome` case a real attempt
    /// actually landed on instead of the button just going quiet the way a
    /// production silent renewal is supposed to.
    ///
    /// `cooldown` overrides the renewer's spacing for this one call (tests);
    /// by default the foreground uses `foregroundSpacing` and the background
    /// the one-hour `cooldown`.
    /// A background `AppState` gets `CanvasSessionRenewer.backgroundTimeout`
    /// so the attempt fits inside the system's wake budget.
    @discardableResult
    private func performSilentCanvasRenewal(cooldown: TimeInterval? = nil, forceReauthentication: Bool = false) async -> CanvasSessionRenewer.Outcome {
        guard !isUsingFixtureData else {
            #if DEBUG
            DebugRenewalLog.record("requested, skipped: fixture data (-LHFDemoData)")
            #endif
            return .notAttempted(reason: "fixture data (-LHFDemoData)")
        }
        #if DEBUG
        await forgetDuoTrustTask?.value
        #endif
        let renewer = canvasSessionRenewer ?? CanvasSessionRenewer(
            installation: canvasInstallation,
            isLoginPaneActive: { [weak self] in
                self?.isCanvasLoginPaneActive ?? false
            },
            // A closure, not a stored reference to the credentials
            // themselves, so `CanvasSessionRenewer` never holds the secret
            // — it asks for it fresh on every attempt and only gets one back
            // when `canAutoLoginSilently` says the UNATTENDED path is
            // actually usable right now (on, credentials on file, no
            // unresolved rejection, and — unlike the visible pane, which
            // reads the looser `canAutoLogin` — no pending Duo latch). This
            // is also what makes a rejection (or a Duo-gated logout) stick:
            // once `autoLoginDisabledReason` or `autoLoginAwaitingDuo` is
            // set, `canAutoLoginSilently` is false, this closure starts
            // returning `nil`, and the renewer's own "GET-only unless
            // credentials are offered" behavior falls back to exactly what
            // it did before this feature existed.
            autoLogin: { [weak self] in
                guard let self else { return nil }
                // A latched Duo wait normally stands the silent path down;
                // the one retry `awaitingDuoRetryAllowed` granted for this
                // foreground attempt may still offer the password.
                guard self.canAutoLoginSilently || (self.duoRetryGrantedForThisAttempt && self.canAutoLogin) else {
                    return nil
                }
                // A background wake never re-offers the password once Duo
                // has asked, nor within six hours of the last submission.
                if self.renewalContext == .background,
                   !Self.backgroundMayUseCredentials(
                       duoStandDown: self.backgroundDuoStandDown,
                       lastCredentialSubmissionAt: Self.persistedCredentialSubmissionAt(),
                       now: Date()
                   ) {
                    return nil
                }
                return PennKeyCredentialStore.load()
            },
            lastCredentialSubmissionAt: Self.persistedCredentialSubmissionAt(),
            lastAttemptAt: lastSilentRenewalAttemptAt,
            lastBackgroundAttemptAt: lastBackgroundSilentRenewalAttemptAt,
            onCredentialSubmission: { date in
                UserDefaults.lhf.set(date.timeIntervalSince1970, forKey: Self.lastCredentialSubmissionAtKey)
            },
            onDuoPushSent: { [weak self] in
                self?.duoPushSent = true
            },
            lastFailedCredentialSubmissionAt: failedCredentialSubmissionAt,
            onFailedCredentialSubmission: { [weak self] date in
                self?.setFailedSubmissionClock(date)
            }
        )
        canvasSessionRenewer = renewer
        // The renewer is reused across attempts and was seeded once, so a
        // submission persisted by a background wake is invisible to it
        // unless it is told; without this a foreground retry could resubmit
        // the password inside the six-hour window.
        renewer.refreshCredentialSubmissionClock(Self.persistedCredentialSubmissionAt())
        renewer.refreshFailedSubmissionClock(failedCredentialSubmissionAt)
        // Decided before the foreground flag below flips, so "the first try
        // of this process" is still true for this very attempt.
        let isForegroundAttempt = renewalContext == .foreground
        duoRetryGrantedForThisAttempt = isForegroundAttempt && autoLoginAwaitingDuo
            && Self.awaitingDuoRetryAllowed(
                latchedAt: autoLoginAwaitingDuoSince,
                now: Date(),
                madeForegroundAttemptThisProcess: madeForegroundRenewalThisProcess
            )
        // A forced Duo-trust attempt must not spend the once-per-open Duo
        // retry grant the ordinary path keeps for a real latch.
        if isForegroundAttempt && !forceReauthentication { madeForegroundRenewalThisProcess = true }
        defer { duoRetryGrantedForThisAttempt = false }

        let attemptTimeout = renewalContext == .background
            ? CanvasSessionRenewer.backgroundTimeout
            : CanvasSessionRenewer.timeout
        // Each context is measured against its own spacing: the background
        // keeps the one-hour `cooldown`, the foreground gets
        // `foregroundSpacing` (90 s) so a student's open is never refused
        // because of an hour-old attempt. `cooldown` overrides it for tests.
        let attemptSpacing = cooldown ?? (renewalContext == .background
            ? CanvasSessionRenewer.cooldown
            : CanvasSessionRenewer.foregroundSpacing)
        let startedGeneration = canvasAccountGeneration
        let outcome = await renewer.renewIfNeeded(
            timeout: attemptTimeout,
            cooldown: attemptSpacing,
            isBackground: renewalContext == .background,
            forceReauthentication: forceReauthentication
        )
        // Recorded only when the attempt actually ran (not gated away), so a
        // refused start does not cost the week.
        if forceReauthentication {
            if case .notAttempted = outcome {} else {
                UserDefaults.lhf.set(Date().timeIntervalSince1970, forKey: Self.duoTrustRenewalAttemptAtKey)
            }
        }
        // The account may have been disconnected, switched or re-keyed while
        // the attempt ran (item 14): its verdict is about an account that is
        // gone and must change nothing here.
        guard !Self.renewalResultIsStale(startedGeneration: startedGeneration, currentGeneration: canvasAccountGeneration) else {
            return .abortedByLoginPane
        }
        applyRenewalOutcome(outcome, forced: forceReauthentication)

        guard outcome == .renewed else { return outcome }
        let cookies = await AutoSyncCoordinator.canvasCookies(forHost: canvasInstallation.host)
        guard !cookies.isEmpty else { return outcome }
        await refreshGradeWatcher(cookies: cookies)
        return outcome
    }

    /// The side effects a `CanvasSessionRenewer.Outcome` — real or synthetic
    /// — always applies, pulled out of `performSilentCanvasRenewal()` so
    /// `noteRenewalOutcomeForTesting(_:)` below can drive the exact same code
    /// a real attempt runs without needing a real network round trip.
    private func applyRenewalOutcome(_ outcome: CanvasSessionRenewer.Outcome, forced: Bool = false) {
        // Wired on EVERY outcome, not just `.renewed` — the whole point of
        // the sticky dead-state fix is that a foreground `.needsDuo` or a
        // second `.landedOnLoginPage` (real proof the session is dead
        // server-side; `.timedOut` and anything seen in the background are
        // deliberately not proof — see `confirmedDeadAfterRenewal`'s doc
        // comment) must reach `canvasSessionExpired` too, not just a
        // successful renewal.
        let context = renewalContext
        // A forced attempt (Duo trust renewal) runs over a session that is
        // alive. Its Duo prompt or its login-page landing says nothing about
        // that session, so it records the summary and latches nothing: no
        // awaiting-Duo, no confirmed-dead, no stand-down, no landing counts.
        // `.renewed`, `.passwordRejected` and `.timedOut` are handled as for
        // any attempt (a rejection is real; a timeout changes nothing).
        let forcedWithoutLatch: Bool = {
            guard forced else { return false }
            switch outcome {
            case .needsDuo, .landedOnLoginPage: return true
            default: return false
            }
        }()
        if forcedWithoutLatch {
            recordSilentRenewal(kind: Self.renewalOutcomeKind(outcome), context: context, at: Date(), forcedWithoutLatch: true)
            #if DEBUG
            DebugRenewalLog.record("forced duo trust renewal: \(Self.renewalOutcomeKind(outcome).rawValue), nothing latched")
            #endif
            Task { @MainActor [weak self] in
                await self?.refreshDuoRememberSummary()
            }
            return
        }
        if case .renewed = outcome {
            sessionProbeSaidDead = false
            // A success ends the 60-minute failed-submission wait (item 12):
            // a Duo timeout earlier must not block a corrected password or
            // the next legitimate fill.
            clearFailedSubmissionClock()
            silentRenewalCannotProceed = false
            credentiallessLandings = 0
        }
        setCanvasSessionConfirmedDead(Self.confirmedDeadAfterRenewal(
            current: canvasSessionConfirmedDead,
            outcome: outcome,
            context: context,
            priorConsecutiveLandings: silentRenewalConsecutiveLandings
        ))
        // `.passwordRejected` and `.needsDuo` are ALSO evidence about the
        // stored PennKey password/silent-path specifically (as opposed to
        // the Canvas session in general, which the line above already
        // tracks) — see `autoLoginDisabledReason`'s and
        // `autoLoginAwaitingDuo`'s own doc comments for why each latches
        // until the student acts. `.renewed` is deliberately NOT wired to
        // clear either one here (or anywhere but `enableStayLoggedIn()` /
        // `noteCanvasLoginSessionCaptured()`): a plain cookie-only renewal
        // succeeding proves the Canvas session is alive, not that the stored
        // password is correct or that Duo has been answered, and clearing
        // either latch on that unrelated evidence would silently re-arm the
        // silent path to repeat the exact failure it just latched against.
        //
        // (Revised 2026-11-02: a FOREGROUND `.renewed` now DOES clear the Duo
        // latch. The session is proven alive, so Duo is waiting on nothing;
        // leaving it set showed "duo needs you" over a live session. It
        // never clears the password-rejection latch.)
        //
        // `.passwordRejected` disables auto-login in ANY context (a rejected
        // password must never be retried). `.needsDuo` sets the awaiting-Duo
        // latch only in the foreground: a background wake's Duo page is not
        // evidence that the student has anything to answer, and the latch
        // also hides the retry path and turns the banner into "duo needs you".
        switch outcome {
        case .passwordRejected:
            noteAutoLoginRejected()
        case .needsDuo:
            if context == .foreground { setAutoLoginAwaitingDuo(true) }
        case .renewed:
            // The renewer has just merged fresh Canvas cookies into the
            // store, so a login was captured (`canvasLoginEverCaptured`).
            // Normally already true; it matters for an install whose flag
            // was cleared or never resolved, and it keeps the recompute a
            // few lines down from reading "no login yet" over live cookies.
            setCanvasLoginEverCaptured(true)
            if context == .foreground { setAutoLoginAwaitingDuo(false) }
        case .landedOnLoginPage:
            // A foreground attempt that had nothing to fill the login form
            // with and still landed there: stop trying silently (item 15).
            // A background landing is weak evidence and never latches.
            //
            // Only after three such landings that were positively the login
            // page (`CanvasSessionRenewer.lastLandingWasPositive`): the same
            // outcome is what a network error produces, and one blip must
            // not stop silent renewal for the run on exactly the installs
            // whose hidden WebView can still renew from live identity-
            // provider cookies. A network-failure landing neither counts
            // nor resets the streak.
            if context == .foreground, !hasCredentialForSilentRenewal,
               landingWasPositiveForTesting ?? canvasSessionRenewer?.lastLandingWasPositive ?? false {
                credentiallessLandings += 1
                if credentiallessLandings >= Self.credentiallessLandingsToLatch {
                    silentRenewalCannotProceed = true
                }
            }
        case .timedOut, .abortedByLoginPane, .notAttempted:
            break
        }
        recordSilentRenewal(kind: Self.renewalOutcomeKind(outcome), context: context, at: Date())
        // Recomputes on both the dead and renewed paths so the banner
        // reflects whichever way this attempt cut. Note: if this call flips
        // `canvasSessionExpired` false→true (the dead path), its own
        // false→true branch fires one more `attemptSilentCanvasRenewal`
        // Task — that redundant bounce no-ops inside `renewer.renewIfNeeded()`'s
        // own 1-hour cooldown (`.notAttempted`), and `.notAttempted` leaves
        // `canvasSessionConfirmedDead` unchanged above, so this is exactly
        // one harmless extra bounce, never a loop.
        refreshCanvasSessionExpiredState()
        // Fire-and-forget, same reasoning as `noteCanvasLoginSessionCaptured()`'s
        // own comment: this method stays synchronous so
        // `noteRenewalOutcomeForTesting(_:)` and its existing (synchronous)
        // test suite don't need `async`/`await` threaded through them for a
        // diagnostics-only value. A `.needsDuo` or a `.renewed`-via-Duo
        // pass-through attempt is exactly the kind of event that could have
        // just changed this cookie.
        Task { @MainActor [weak self] in
            await self?.refreshDuoRememberSummary()
        }
    }

    /// Test seam: applies `applyRenewalOutcome(_:)` — the exact same code
    /// `performSilentCanvasRenewal()` runs after a real attempt — to a
    /// synthetic `Outcome`, without touching WebKit or the network.
    /// `swift test` cannot drive a genuine `.needsDuo`/`.passwordRejected`
    /// outcome end to end: `CanvasSessionRenewer.gate(...)` hard-codes
    /// `SharedDefaults.isTestRunner` to short-circuit every attempt to
    /// `.notAttempted` before any real navigation, by design (rule 5 of that
    /// class's safety rules). This is how `StayLoggedInTests` proves the
    /// `autoLoginAwaitingDuo` latch actually gets set by the same code the
    /// real path calls, rather than merely asserting the UserDefaults
    /// plumbing round-trips a value nothing production ever writes to it.
    /// Not a parameter on any production call site; production always goes
    /// through `performSilentCanvasRenewal()`'s own `renewIfNeeded()` call.
    func noteRenewalOutcomeForTesting(_ outcome: CanvasSessionRenewer.Outcome, forced: Bool = false) {
        // Restores the PRIOR value, not `true`: a state that called
        // `disablePersistenceForTesting()` must stay unpersisted after this
        // seam returns, or the Duo stand-down, landing count and attempt
        // stamps written by the refresh that follows leak into the shared
        // defaults domain and poison the next `AppState.init`.
        let previous = persistsConfirmedDeadFlag
        persistsConfirmedDeadFlag = false
        defer { persistsConfirmedDeadFlag = previous }
        applyRenewalOutcome(outcome, forced: forced)
    }

    #if DEBUG
    /// DEBUG-only twin of `attemptSilentCanvasRenewal()` that hands back the
    /// `Outcome` the Void wrapper discards — see `performSilentCanvasRenewal()`'s
    /// doc comment. The only caller is `simulateCanvasLogoutForTesting()`
    /// below. Compiles out of every Release build.
    func attemptSilentCanvasRenewalForTesting() async -> CanvasSessionRenewer.Outcome {
        await performSilentCanvasRenewal()
    }

    /// One of exactly four strings, matching `canAutoLoginSilently`'s own
    /// four-way decision — used only to annotate
    /// `simulateCanvasLogoutForTesting()`'s output with WHY the silent
    /// renewer's `autoLogin` closure will or won't hand over the stored
    /// password for this attempt, since "timedOut" alone gives no hint
    /// whether that's because nothing was ever offered. Checked in the same
    /// order `canAutoLoginSilently`/`canAutoLogin` are defined so this can
    /// never disagree with what the real closure actually does.
    private var credentialOfferDescriptionForTesting: String {
        if canAutoLoginSilently { return "offered" }
        if !stayLoggedInEnabled { return "not offered — toggle off" }
        if autoLoginDisabledReason != nil { return "not offered — rejected" }
        if autoLoginAwaitingDuo { return "not offered — awaiting duo" }
        // Toggle on, no rejection, no Duo latch, yet `canAutoLoginSilently`
        // is still false — only reachable if `PennKeyCredentialStore` has
        // nothing on file despite the toggle being on, which
        // `canAutoLogin`'s own doc comment already calls "a state that
        // should never happen in practice." Folded into the same message as
        // "toggle off" rather than inventing a fifth string for a case this
        // button was never asked to distinguish.
        return "not offered — toggle off"
    }

    /// Owner-only "simulate canvas logout" (CLAUDE.md's "stay signed in"
    /// section) — the fastest way to exercise the whole silent-renewal path
    /// on a real phone without waiting a day for Canvas's cookie to actually
    /// age out or the IdP session with it. Kills the session ourselves, in
    /// the shape a real month-later expiry actually takes:
    ///
    /// 1. Deletes the persisted Canvas cookie set (`SessionCookieStore`) —
    ///    what a real cookie expiry leaves stale on its own.
    /// 2. Purges the LOGIN WEBVIEW'S OWN cookie jar (`LoginDataStores.canvas`
    ///    — the same persistent store `CanvasSessionRenewer.performAttempt()`
    ///    replays against) for canvas.upenn.edu and idp.pennkey.upenn.edu,
    ///    but deliberately NOT duosecurity.com: `WebsiteDataReset
    ///    .purgeWebsiteData` filters whole `WKWebsiteDataRecord`s by eTLD+1
    ///    (its own doc comment explains why "upenn" alone is the right
    ///    needle rather than the full hostname), and duosecurity.com is a
    ///    wholly separate record that a needle list without "duosecurity"
    ///    can never match — so Duo's own "remember this device" cookie
    ///    survives untouched. That is the realistic case worth testing: a
    ///    month on, Penn's IdP session is long dead but Duo still recognizes
    ///    the device, which is exactly what lets the stored password renew
    ///    the session with no Duo prompt at all. `canvasLoginDomainHints`
    ///    (used everywhere else in this file) is NOT reused here for exactly
    ///    that reason — it includes "duosecurity" on purpose, for a
    ///    fresh-login purge that SHOULD force a new Duo prompt, which is the
    ///    opposite of what this button needs.
    /// 3. Resets `CanvasSessionRenewer`'s own throttles
    ///    (`resetThrottlesForTesting()`), which otherwise no-op every attempt
    ///    but the first within the hour (`cooldown`) — a real background
    ///    trigger is supposed to be this stingy; a deliberate manual test
    ///    isn't.
    ///
    /// Deliberately does NOT touch `PennKeyCredentialStore` — the stored
    /// password surviving the simulated logout is the entire point of this
    /// button; wiping it too would just be `disableStayLoggedIn()` with
    /// extra steps and would prove nothing about auto-fill.
    ///
    /// Runs the real silent-renewal attempt afterward
    /// (`attemptSilentCanvasRenewalForTesting()`) and translates its
    /// `Outcome` into the one-line strings `SettingsPage`'s DEBUG button
    /// shows under itself.
    ///
    /// `isUsingFixtureData` is checked (inside `performSilentCanvasRenewal()`)
    /// before this ever reaches `CanvasSessionRenewer` — true only under
    /// `-LHFDemoData` or preview mode, which is not the real-device,
    /// real-login case this button exists for, so this simply reports that
    /// rather than pretending an attempt ran. Nothing else in the silent-
    /// renewal path holds a real device back: `isCanvasLoginPaneActive` is
    /// false whenever Settings itself is on screen (the login pane is a
    /// different, mutually-exclusive part of the view tree), and
    /// `SharedDefaults.isTestRunner` is only ever true under `swift test`.
    func simulateCanvasLogoutForTesting() async -> String {
        SessionCookieStore.remove(service: .canvas)
        await WebsiteDataReset.purgeWebsiteData(
            matchingDomainContains: ["upenn"],
            in: LoginDataStores.canvas
        )
        canvasSessionRenewer?.resetThrottlesForTesting()
        // The renewer's clocks are now seeded from persistence (and the
        // credential clock is re-read before every attempt), so resetting
        // the in-memory renewer alone no longer frees the button: a nil
        // renewer would be built with the persisted last-attempt time and
        // answer `.notAttempted` within the hour, and the persisted
        // submission time would re-arm the six-hour cooldown on the next
        // read. The button means "attempt now", so forget both clocks here
        // too. DEBUG-only, the same clearing `-LHFAgeCanvasSession` does.
        lastSilentRenewalAttemptAt = nil
        lastBackgroundSilentRenewalAttemptAt = nil
        UserDefaults.lhf.removeObject(forKey: Self.lastSilentRenewalAttemptAtKey)
        UserDefaults.lhf.removeObject(forKey: Self.lastBackgroundSilentRenewalAttemptAtKey)
        UserDefaults.lhf.removeObject(forKey: Self.lastCredentialSubmissionAtKey)
        // With the cookie item deleted and `canvasLoginEverCaptured` set, this
        // recompute now reads the login as missing, raises the banner and
        // queues the same renew-on-open `startSilentCanvasRenewal()` a real
        // lost session gets (before the fix it read `false` here, which was
        // the bug). That queued task and the direct attempt below share one
        // renewer; this call enters the renewer first, so it owns the attempt
        // whose outcome is reported and the queued one comes back
        // `.notAttempted`, which records nothing.
        refreshCanvasSessionExpiredState()

        // Recorded BEFORE the attempt, matching what the renewer's own
        // `autoLogin` closure will actually see/decide when it runs — the
        // point of appending this to the message is to say WHY credentials
        // were or weren't offered, and that answer has to reflect the state
        // this attempt used, not whatever it happens to be by the time this
        // string gets built (nothing here should change it, but recording
        // it up front rather than after removes any doubt).
        let credentialOfferNote = " (credentials: \(credentialOfferDescriptionForTesting))"
        let outcome = await attemptSilentCanvasRenewalForTesting()
        // Host+path only, never the query string (which can carry live SAML
        // request state) — see `CanvasSessionRenewer.lastSettledOrTimedOutURL`'s
        // doc comment. Only appended for `.timedOut`/`.landedOnLoginPage`,
        // the two outcomes that leave a real "where did it actually stop"
        // question: `.renewed` succeeded, `.passwordRejected`/`.needsDuo`
        // already name the page they landed on in their own fixed strings
        // (and, structurally, only ever happen after credentials WERE
        // offered — appending the credential note there would be
        // redundant), and `.notAttempted`/`.abortedByLoginPane` never
        // reached a page worth naming.
        func lastPageNote() -> String {
            guard let page = canvasSessionRenewer?.lastSettledOrTimedOutURL else { return "" }
            return " — last page: \(page)"
        }
        let message: String
        switch outcome {
        case .renewed:
            let cookiesAreBack = !SessionCookieStore.load(service: .canvas).isEmpty
            message = cookiesAreBack
                ? "renewed — signed back in with no taps (cookies confirmed back)"
                : "renewed — but no cookies were found afterward (unexpected)"
        case .needsDuo:
            message = "needsDuo — duo asked; the password was accepted"
        case .passwordRejected:
            message = "passwordRejected — penn refused the stored password"
        case .landedOnLoginPage:
            message = "landedOnLoginPage — no credentials were used (is stay signed in on?)"
                + lastPageNote() + credentialOfferNote
        case .timedOut:
            message = "timedOut" + lastPageNote() + credentialOfferNote
        case .abortedByLoginPane:
            message = "notAttempted: the visible login pane was open"
        case .notAttempted(let reason):
            message = "notAttempted: \(reason)"
        }
        // Awaited directly here rather than relying on `applyRenewalOutcome`'s
        // own fire-and-forget refresh (see that method's comment) — this
        // button's whole purpose is showing the owner an up-to-date read
        // right now, so it can't afford to race a detached `Task` that might
        // not have finished by the time this string is built.
        await refreshDuoRememberSummary()
        let duoNote = duoRememberSummary ?? "duo: summary unavailable"
        return message + " · " + duoNote
    }

    /// Owner-only "probe ed discussion" diagnostic (CLAUDE.md names this
    /// task exactly that): answers whether opening a Canvas course's "Ed
    /// Discussion" navigation tool (an LTI launch) inside the app's own
    /// Canvas `WKWebView` actually lands on Ed, signed in. First lists, per
    /// course this app has a cached Canvas id for, whether that course's
    /// navigation (`CanvasCourseContentClient.tabs`) carries an Ed tool at
    /// all (`EdTabFinder.edTab`) — itself a finding if the answer is "no
    /// course has one" or a fetch fails, which is why this returns early in
    /// that case rather than always trying to launch something. Then
    /// launches the FIRST course with an Ed tab (one launch is enough to
    /// answer the yes/no question this diagnostic exists for; trying every
    /// course's tool would just be N tabs' worth of real logins for no
    /// additional signal) in a hidden WebView (`EdDiscussionProbe`) and
    /// appends its report.
    ///
    /// Never reads, stores, prints or forwards a storage/cookie VALUE, a
    /// token, or anything from the student's own academic content — see
    /// `EdProbeScript`'s doc comment for the privacy rule this whole task is
    /// built under. Compiles out of every Release build; the only caller is
    /// `SettingsPage`'s DEBUG "probe ed discussion" row.
    func probeEdDiscussionForTesting() async -> String {
        let cookies = SessionCookieStore.load(service: .canvas)
        guard !cookies.isEmpty else {
            return "no canvas cookies — connect canvas first"
        }

        let client = CanvasCourseContentClient(cookies: cookies)
        var perCourseLines: [String] = []
        var firstEdTab: (code: String, tab: CanvasCourseTab)?
        for (code, id) in canvasCourseIDsByCode.sorted(by: { $0.key < $1.key }) {
            do {
                let tabs = try await client.tabs(courseID: id)
                if let edTab = EdTabFinder.edTab(in: tabs) {
                    perCourseLines.append("\(code): ed tab \"\(edTab.label)\" (\(edTab.type ?? "unknown type"))")
                    if firstEdTab == nil {
                        firstEdTab = (code, edTab)
                    }
                } else {
                    let labels = tabs.map(\.label).joined(separator: ", ")
                    perCourseLines.append("\(code): no ed tab (\(tabs.count) tabs: \(labels))")
                }
            } catch {
                perCourseLines.append("\(code): tabs failed: \(error.localizedDescription)")
            }
        }

        // No course has an Ed tab at all — that IS the finding; nothing left
        // to launch.
        guard let firstEdTab else {
            return perCourseLines.joined(separator: "\n")
        }

        let canvasBase = URL(string: "https://canvas.upenn.edu")!
        guard let launchURL = EdTabFinder.launchURL(for: firstEdTab.tab, canvasBase: canvasBase) else {
            return (perCourseLines + ["", "\(firstEdTab.code)'s ed tab has no usable launch URL"]).joined(separator: "\n")
        }

        let launchHostPath = CanvasSessionRenewer.hostPathString(launchURL) ?? launchURL.absoluteString
        let probeResult = await EdDiscussionProbe().run(launchURL: launchURL)

        var lines = perCourseLines
        lines.append("")
        lines.append("launched: \(firstEdTab.code) via \(launchHostPath)")
        lines.append(probeResult)
        return lines.joined(separator: "\n")
    }
    #endif

    /// Clears `canvasSessionConfirmedDead` after a fresh interactive Canvas
    /// login captures new session cookies (`CanvasLoginPane.connect()` in
    /// OnboardingView.swift) — a user who just typed their PennKey/Duo
    /// credentials in has, by definition, a live session, so any earlier
    /// "confirmed dead" record from before this login is now stale. A
    /// should-have wiring rather than a strict must-have: the very next Grade
    /// Watcher refresh that actually fetches a course would clear it anyway
    /// via `renewalProvedSessionAlive`, but clearing it here means the
    /// banner doesn't flash stale-true for even that one extra cycle.
    ///
    /// Also clears `autoLoginAwaitingDuo`: a real login — through this exact
    /// visible pane, Duo prompt and all — just completed, which is precisely
    /// the human action that latch was waiting for. Leaving it set after
    /// this would keep the SILENT path standing down indefinitely even
    /// though there is nothing left for it to wait on.
    ///
    /// Also fires a fire-and-forget refresh of `duoRememberSummary`: this
    /// exact login just walked through (or skipped) a Duo prompt, so it's
    /// the single most likely moment for that cookie's expiry to have
    /// changed. Deliberately NOT `await`ed — this method stays synchronous
    /// on purpose, since its one production call site
    /// (`CanvasLoginPane.connect()`) and its tests would otherwise have to
    /// thread `async`/`await` through for a diagnostics-only value nothing
    /// here is gating real behavior on; a `Task` fire-and-forget (same shape
    /// `refreshCanvasSessionExpiredState()` already uses for
    /// `attemptSilentCanvasRenewal()`) is the lower-risk choice.
    func noteCanvasLoginSessionCaptured() {
        // The cookies were saved a moment ago by the caller; this is the
        // record that a login happened (`canvasLoginEverCaptured`). Before
        // the recompute below, which reads it.
        setCanvasLoginEverCaptured(true)
        invalidateSessionProbe()
        noteCanvasSessionProvenAlive()
        silentRenewalCannotProceed = false
        credentiallessLandings = 0
        setAutoLoginAwaitingDuo(false)
        // A real login is the human action the background's Duo stand-down
        // was waiting for. (A token mint or a Grade Watcher success proves
        // the session alive but says nothing about Duo, so only this path
        // and `enableStayLoggedIn` lift it.)
        clearBackgroundDuoStandDown()
        refreshCanvasSessionExpiredState()
        Task { @MainActor [weak self] in
            await self?.refreshDuoRememberSummary()
        }
    }

    /// Everything that follows from "the Canvas session is demonstrably alive
    /// right now": the confirmed-dead latch clears, and so do the landing
    /// streak and the last attempt's outcome. The last two matter because
    /// the "second consecutive landing" rule has to mean consecutive. They
    /// used to reset only on `.renewed` and on an interactive login, so a
    /// token mint or a Grade Watcher fetch (which prove the session alive
    /// without a renewal) left one landing from days ago on the books and the
    /// next landing latched the session dead at once. Forgetting the outcome
    /// also stops a stale `.landedOnLoginPage` from making a healthy session
    /// look retry-eligible. Does NOT touch the Duo stand-down: a live cookie
    /// session says nothing about whether Duo has been answered.
    ///
    /// The defaults removals honour `persistsConfirmedDeadFlag`, like
    /// `recordSilentRenewal`, so the testing seam stays out of the shared
    /// defaults domain; in production that flag is always true.
    ///
    /// This is also why a phone can hold `lastSilentRenewalAttemptAtV1` and
    /// the summary but no `lastSilentRenewalAttemptOutcomeV1` (found on
    /// Marco's phone 2026-11-01): `recordSilentRenewal` writes the three
    /// together, then the launch-time grade fetch succeeded and this method
    /// removed the outcome on purpose. The timestamp is kept deliberately,
    /// because it seeds the renewer's cooldown.
    private func noteCanvasSessionProvenAlive() {
        setCanvasSessionConfirmedDead(false)
        // Positive server-side evidence (an alive probe, a token mint, a
        // Grade Watcher fetch) outranks an older dead verdict; otherwise the
        // verdict above would outlive the session it described.
        sessionProbeSaidDead = false
        silentRenewalConsecutiveLandings = 0
        lastSilentRenewalAttemptOutcome = nil
        guard persistsConfirmedDeadFlag else { return }
        UserDefaults.lhf.removeObject(forKey: Self.silentRenewalConsecutiveLandingsKey)
        UserDefaults.lhf.removeObject(forKey: Self.lastSilentRenewalAttemptOutcomeKey)
    }

    /// Test seam for `noteCanvasSessionProvenAlive()`: the real triggers (a
    /// token mint writes the Keychain, a Grade Watcher success needs the
    /// network) cannot be driven from `swift test`. Memory-only, same shape
    /// as `noteRenewalOutcomeForTesting(_:)`.
    /// Test seam for the wiring `disconnectCanvas`, `selectCanvasInstallation`
    /// and `noteCanvasLoginSessionCaptured` share; those three themselves
    /// touch the Keychain and shared defaults, so a test cannot call them.
    func invalidateSessionProbeForTesting() { invalidateSessionProbe() }

    func disablePersistenceForTesting() {
        persistsConfirmedDeadFlag = false
    }

    func noteCanvasSessionProvenAliveForTesting() {
        let previous = persistsConfirmedDeadFlag
        persistsConfirmedDeadFlag = false
        defer { persistsConfirmedDeadFlag = previous }
        noteCanvasSessionProvenAlive()
    }

    /// Persists a freshly minted Canvas access token
    /// (`CanvasAccessTokenMinter.mint`, called from `CanvasLoginPane.connect()`
    /// right after this same login captures cookies) and recomputes the
    /// reconnect banner. A successful mint is proof-positive the cookie
    /// session it rode in on was alive at that moment — the same reasoning
    /// `noteCanvasLoginSessionCaptured()` above already applies to the
    /// cookies themselves — so this clears any earlier "confirmed dead"
    /// sticky record too, even though `connect()` already calls
    /// `noteCanvasLoginSessionCaptured()` first; doing it again here is
    /// harmless (both are simple idempotent writes) and keeps this method
    /// correct on its own if a future caller ever invokes it without that
    /// other call preceding it.
    func noteCanvasAccessTokenMinted(_ token: CanvasAccessToken) {
        CanvasAccessTokenStore.save(token)
        noteCanvasSessionProvenAlive()
        refreshCanvasSessionExpiredState()
    }

    /// Called when `CanvasAccessTokenMinter.mint` fails — Canvas can refuse
    /// to mint a student token outright (Penn is known to gate this off at
    /// the instance level, which comes back as a 403), or the reply can be
    /// malformed, or the attempt can simply time out. Deliberately does
    /// nothing beyond a status-only diagnostics line: the login this mint
    /// rode in on already succeeded on cookies by the time this runs (see
    /// `CanvasLoginPane.connect()`), and nothing here should make that look
    /// like a failed Canvas connection. Reuses `LoginDiagnosticsLog` — the
    /// existing host/path/status-only redirect log Settings' diagnostics
    /// report already surfaces — rather than a separate `Logger` line, so
    /// there is exactly one place a support conversation needs to look.
    /// Never logs a token value, a `purpose`, or a Canvas error message —
    /// only the HTTP status, matching every other entry in that log.
    func noteCanvasAccessTokenMintFailed(status: Int?) {
        LoginDiagnosticsLog.shared.record(
            LoginRedirectLogEntry(
                host: "canvas.upenn.edu",
                path: "/api/v1/users/self/tokens",
                status: status,
                at: Date()
            )
        )
    }

    /// Called when a Canvas fetch that was authenticated with a bearer
    /// token comes back 401 — see `refreshGradeWatcher`'s
    /// `hadTokenBeforeRefresh` branch, the one place this is currently
    /// wired up. Clears the token (real Keychain item, plus the in-memory
    /// test seam so a test observes the same outcome without ever having
    /// written the real one) and, deliberately, nothing else:
    /// `canvasSessionConfirmedDead` is untouched and no silent renewal is
    /// attempted, because a token being revoked or expired says nothing
    /// about whether the COOKIE session that originally minted it is still
    /// alive — treating it as cookie death would put the reconnect banner
    /// up over a session that may be completely fine. The very next fetch
    /// simply has no bearer token to send and falls back to cookies
    /// (`CanvasAuth.apply`), same as an install that never minted one at
    /// all; the next successful interactive login will mint a replacement
    /// (`CanvasAccessTokenPolicy.needsMint` sees no usable token on file).
    func noteCanvasAccessTokenRejected() {
        CanvasAccessTokenStore.clear()
        forcedCanvasAccessTokenForTesting = nil
    }

    func completeOnboarding() {
        onboardingDestination = .full
        isReconnecting = false
        hasCompletedOnboarding = true
        UserDefaults.lhf.set(true, forKey: Self.onboardingCompletedKey)
    }

    /// The user's first name, captured during onboarding and shown in the
    /// dashboard greeting ("Hello, Marco").
    func updateName(_ name: String) {
        userName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.lhf.set(userName, forKey: Self.userNameKey)
    }

    /// Switches the app's Light/Dark appearance (Settings → Appearance).
    func setAppearanceMode(_ mode: AppearanceMode) {
        appearanceMode = mode
        UserDefaults.lhf.set(mode.rawValue, forKey: Self.appearanceModeKey)
    }

    // MARK: - Announcement extraction

    /// Retained so existing preferences and older callers remain compatible.
    /// This no longer stops announcement collection or controls dashboard
    /// placement; the latter is now configured independently for each course.
    func setAnnouncementWatcherEnabled(_ enabled: Bool) {
        announcementWatcherEnabled = enabled
        UserDefaults.lhf.set(enabled, forKey: Self.announcementWatcherEnabledKey)
    }

    /// Settings → "ai assist".
    func setAnnouncementAIEnabled(_ enabled: Bool) {
        announcementAIEnabled = enabled
        UserDefaults.lhf.set(enabled, forKey: Self.announcementAIEnabledKey)
    }

    // MARK: - iCloud sync (Settings → "Sync between my devices")

    /// Persists and republishes the toggle immediately. Deliberately does
    /// NOT rebuild `assignmentStore` or reconfigure `cloudPrefsMirror` here —
    /// swapping a live SwiftData `ModelContainer` (or tearing down and
    /// re-arming the iCloud key-value observer) out from under a running app
    /// is not worth the risk this feature already goes out of its way to
    /// avoid elsewhere. Both wait for the next launch's `init` to read the
    /// freshly-persisted value — see `cloudSyncEnabledAtLaunch`.
    func setCloudSyncEnabled(_ enabled: Bool) {
        cloudSyncEnabled = enabled
        UserDefaults.lhf.set(enabled, forKey: Self.cloudSyncEnabledKey)
    }

    /// Called by `cloudPrefsMirror.onExternalChange` after a pull from
    /// iCloud wrote fresh values for one or more mirrored keys into
    /// `UserDefaults.lhf` (another device's course deletion, rename, or
    /// content decision). Re-reads every mirrored key from disk — the same
    /// reads `init` itself does on a cold launch — rather than trying to
    /// patch in just the keys that changed, so this can never drift from
    /// `init`'s own parsing of the same keys. Whole-value last-writer-wins
    /// (see `CloudPrefsMirror`'s doc comment) means there is nothing to
    /// merge: whatever is now on disk for a key is simply this device's new
    /// truth for it. Finishes with `rebuildDashboardItems()` so a deleted or
    /// newly-included course takes effect on screen immediately, without
    /// waiting for the next sync or relaunch.
    private func reloadMirroredPreferences() {
        coursePreferences.reloadFromDefaults()
        courseContentDecisions = CourseContentDecisionStore.load()
        rebuildDashboardItems()
    }

    /// Whether a reconnect for `destination` opens as a cover over the
    /// dashboard (`isReconnecting`) rather than sending the whole app back to
    /// onboarding. Only a single-service reconnect, from a real (non-preview)
    /// install that has finished onboarding: `.full` is the whole walk and has
    /// always replaced the root, preview mode must keep exiting through the
    /// old path (which is what drops its fixtures), and a first-run root has
    /// no dashboard underneath to keep mounted. Pure so it can be tested.
    ///
    /// `nonisolated` for the same reason as `OnboardingView.initialPhase`:
    /// tests call it off the main actor.
    nonisolated static func reconnectsInCover(
        for destination: OnboardingDestination,
        isPreviewMode: Bool,
        hasCompletedOnboarding: Bool
    ) -> Bool {
        destination != .full && !isPreviewMode && hasCompletedOnboarding
    }

    /// Sends the user back to the connect flow (used by the dashboard's reconnect
    /// buttons). Already-connected services stay connected and show as done.
    ///
    /// A single-service reconnect from a finished, non-preview install opens
    /// as a cover over the still-mounted dashboard (`reconnectsInCover`,
    /// `isReconnecting`) and touches neither `hasCompletedOnboarding` nor its
    /// persisted flag, so closing the cover, or the app being killed with it
    /// open, leaves the student on the dashboard they came from. Everything
    /// else takes the original path below: clear the flag and let `RootView`
    /// swap the root to `OnboardingView`.
    ///
    /// Deliberately leaves `hasSeenIntro` alone: this lands the user on the
    /// connect checklist, not back at the first-run pitch.
    func restartOnboarding(for destination: OnboardingDestination = .full) {
        onboardingDestination = destination
        if Self.reconnectsInCover(
            for: destination,
            isPreviewMode: isPreviewMode,
            hasCompletedOnboarding: hasCompletedOnboarding
        ) {
            isReconnecting = true
            return
        }
        isReconnecting = false
        hasCompletedOnboarding = false
        UserDefaults.lhf.set(false, forKey: Self.onboardingCompletedKey)
        // Leaving onboarding via "Connect Canvas" also exits the demo, so a real
        // student who tapped Preview can switch to their own Canvas cleanly.
        let wasPreview = isPreviewMode
        isPreviewMode = false
        UserDefaults.lhf.set(false, forKey: Self.previewModeKey)
        if wasPreview {
            // Drop the fixtures on the way out. They'd never render again
            // (their course ids leave with preview mode), but leaving demo
            // grades in the store means the first real refresh merges into
            // sample data rather than starting clean. Not `clearAll()`: that
            // also wipes the observed grade history, which belongs to a real
            // student who tapped Preview out of curiosity (see
            // `GradeWatcherStore.clearPreviewFixtures`).
            canvasItems = []
            gradeWatcher.clearPreviewFixtures()
            rebuildDashboardItems()
        }
    }

    /// Closes the reconnect cover without connecting anything (the cover's
    /// close control, and the macOS sheet's own dismissal). The student never
    /// left the dashboard, so there is nothing to restore beyond forgetting
    /// which service the cover was for. A no-op when no cover is open, so it
    /// is safe to call from a presentation binding's setter.
    func dismissReconnect() {
        guard isReconnecting else { return }
        isReconnecting = false
        onboardingDestination = .full
    }

    /// Enters a read-only demo populated with sample courses and assignments, so
    /// anyone who can't pass Penn SSO (notably an App Store reviewer) can explore
    /// the full app. No network, no login; the dashboard reads bundled fixtures.
    /// Populates the demo's *shared* state — the class list, the widget
    /// snapshot, and Grade Watcher — from the bundled fixtures.
    ///
    /// The dashboard itself doesn't come through here: `ContentView` hands
    /// `DashboardViewModel` its own `SampleData` items and never binds to this
    /// store in preview. But everything that reads `AppState` directly
    /// (Settings → Classes, the class picker, Grade Watcher's course list) was
    /// reading an empty store and rendering an empty screen, which is exactly
    /// the "app looks broken" impression preview mode exists to prevent.
    ///
    /// Deliberately non-destructive: it never touches `completedAssignmentIDs`
    /// or `completionDates` (unlike DEBUG's `loadSampleData`), so a real
    /// student who taps Preview out of curiosity doesn't lose their own
    /// completion history.
    func loadPreviewData() {
        canvasItems = SampleData.items().map(\.assignment)
        rebuildDashboardItems()
        gradeWatcher.loadPreviewSnapshots(SampleData.gradeSnapshots())
    }

    func enterPreviewMode() {
        isPreviewMode = true
        UserDefaults.lhf.set(true, forKey: Self.previewModeKey)
        // Preview is entered *from* the intro's first pane, so the panes have
        // served their purpose. Marking them seen also keeps a reviewer who
        // later taps Connect Canvas (via `restartOnboarding()`) on the
        // checklist instead of replaying the pitch.
        completeIntro()
        if userName.isEmpty { userName = "there" }
        // Seed immediately, not just on the next launch: `init` only reaches
        // `loadPreviewData` when preview mode was already persisted, so
        // without this the reviewer who just tapped "Preview with sample data"
        // gets an empty class list and an empty Grade Watcher until they
        // relaunch the app.
        loadPreviewData()
        completeOnboarding()
    }

    /// Selects the institution that owns the Canvas session. Switching an
    /// already-configured account first removes all state derived from the old
    /// installation so numeric course ids and cookies can never cross schools.
    func selectCanvasInstallation(_ installation: CanvasInstallation) {
        guard installation != canvasInstallation || !hasChosenCanvasInstallation else { return }
        invalidateSessionProbe()
        // The hidden Path@Penn WebView and the saved audit belong to the old
        // school's login; a disconnect below clears them too, but a switch from
        // an unconnected state would otherwise leave the portal standing.
        if installation != canvasInstallation { clearDegreeData() }
        if installation != canvasInstallation,
           (isCanvasConnected || !SessionCookieStore.load(service: .canvas).isEmpty) {
            disconnectCanvas(keepingStudentWork: false)
        }
        canvasInstallation = installation
        hasChosenCanvasInstallation = true
        if let data = try? JSONEncoder().encode(installation) {
            UserDefaults.lhf.set(data, forKey: Self.canvasInstallationKey)
        }
        UserDefaults.lhf.set(true, forKey: Self.canvasInstallationChosenKey)
        // A renewer owns the origin it was constructed with. Never carry its
        // cooldown or WebView across an institution change; and abort it, or
        // its attempt lands in the new school's session (item 14).
        retireCanvasSessionRenewer()
        silentRenewalCannotProceed = false; credentiallessLandings = 0
    }

    var canvasBaseURL: URL { canvasInstallation.baseURL }

    /// Sets the Canvas calendar feed URL — either captured automatically from
    /// a login (`connectCanvas`) or pasted by hand (docs/CANVAS_LOGIN_HARDENING.md
    /// item 3b, "Paste your Canvas calendar link"). Canvas's own "Calendar
    /// Feed" copy button on the web hands out a `webcal://` URL, which
    /// `URLSession`/`CanvasICSClient` can't fetch directly — rewritten to
    /// `https://` here (identical resource, different scheme) so pasting
    /// exactly what Canvas gives you just works.
    func updateCanvasICSURL(_ value: String) {
        canvasICSURL = Self.rewritingWebcalScheme(value.trimmingCharacters(in: .whitespacesAndNewlines))
        ICSFeedURLStore.save(canvasICSURL)
        if canvasICSURL.isEmpty {
            canvasItems = []
            rebuildDashboardItems()
            error = nil
            lastSync = nil
        }
    }

    /// Rewrites a leading `webcal://` to `https://`, case-insensitively.
    /// `webcal:` is just a hint to calendar apps to subscribe rather than
    /// download once — the resource behind it is identical over `https:`,
    /// which is what `URLSession` needs to fetch it at all. A no-op for any
    /// other scheme (including an already-`https://` URL).
    static func rewritingWebcalScheme(_ value: String) -> String {
        guard value.range(of: "^webcal://", options: [.regularExpression, .caseInsensitive]) != nil else {
            return value
        }
        return "https://" + value.dropFirst("webcal://".count)
    }

    // MARK: - Disconnecting (Settings → Account)

    /// Signs out of Canvas: drops the captured calendar feed, purges the
    /// Keychain session cookies, and clears everything derived from them.
    ///
    /// There's no account to delete on our side (no backend, no sign-up), but
    /// the app does hold live credentials for two services, and until now the
    /// only way to get rid of them was to delete the app — `SessionCookieStore`
    /// had no caller in the UI at all.
    ///
    /// Gradescope's cookies are keyed and stored separately
    /// (`SessionCookieStore.Service.gradescope`, not `.clear()`) — see
    /// `SessionCookieStore`'s doc comment for why this matters even though
    /// Canvas and Gradescope can both leave cookies on `upenn.edu` (Penn
    /// SSO) — so disconnecting one service never silently signs the user out
    /// of the other.
    ///
    /// **What it keeps (`keepingStudentWork`, the default).** The ledger rows
    /// the student finished or that carry only a completion, and the observed
    /// grade history. Disconnect is also the only repair a student with a
    /// stuck login can reach, and it used to delete their whole Done history,
    /// every tick and the grade trail with it, on a confirmation that never
    /// says so; CLAUDE.md's invariant is that nothing the student did is ever
    /// lost. Unfinished rows, which are only the feed's own copy, still go.
    /// `selectCanvasInstallation` passes `false`: switching school must keep
    /// removing every row, because the kept ones are keyed on ids from the
    /// old school's Canvas and a numeric id means something else at the new
    /// one. Keeping across schools needs rows stamped with the account they
    /// came from (hardening plan B1, second bullet), which does not exist yet.
    func disconnectCanvas(keepingStudentWork: Bool = true) {
        invalidateSessionProbe()
        // Before anything is deleted: a running silent attempt must not land
        // after the cookies are gone and write them back (item 14).
        retireCanvasSessionRenewer()
        let websiteDataHints = canvasInstallation.websiteDataDomainHints
        // Disconnecting Canvas is the student saying "forget my Canvas" —
        // the stored PennKey password goes with it. Called first, ahead of
        // everything else below: there's no ordering hazard to protect
        // against here (unlike the token revoke just below, this has no
        // dependency on anything this method clears afterward), so it's
        // simplest to get out of the way immediately.
        disableStayLoggedIn()
        resetSilentRenewalHistory()
        SessionCookieStore.remove(service: .canvas)
        // The Ed session exists only as a child of the Canvas login (the LTI
        // launch minted it), so it goes with it, along with the caches that
        // describe this Canvas account's courses. A user-initiated
        // disconnect only: `simulateCanvasLogoutForTesting` also removes
        // `.canvas` but is a session-death rehearsal, not a sign-out.
        SessionCookieStore.remove(service: .ed)
        EdDiscussionCoordinator.clearCaches()
        clearDegreeData()
        // Friends: leave on the server (if a profile was ever made) and forget
        // the cached names. Before the identity is forgotten below.
        leaveFriendsOnDisconnect()
        edDiscussionCoordinator.resetThrottle()
        edDiscussionStatus = nil
        // Best-effort revoke BEFORE the local clear, not after: the revoke
        // authenticates as the token itself (`Authorization: Bearer
        // <token>` — see `CanvasAccessTokenMinter.revoke`), so it needs the
        // secret still in hand. Detached so a slow or failed revoke can
        // never delay the rest of this synchronous teardown; every error is
        // swallowed there for the same reason. Worst case if it never lands:
        // the token stays valid in Canvas's own records until it naturally
        // expires (`CanvasAccessTokenPolicy.lifetime`) or the student
        // removes it by hand under Canvas → Settings → Approved
        // Integrations — never a security regression, since this device no
        // longer has the secret to use it with either way.
        if let outgoingToken = Self.canvasAccessTokenForDisconnect({ CanvasAccessTokenStore.load() }) {
            Task.detached {
                await CanvasAccessTokenMinter.revoke(outgoingToken)
            }
        }
        // The agent connection goes the same way, after the revoke above for
        // the same reason: detached, best-effort, so the server's list and
        // every agent's access are removed even if the local clear below
        // races or the account deletion never lands.
        if let backend = BackendServices.client {
            Task.detached { _ = try? await AgentConnectionClient(client: backend).deleteSnapshot() }
        }
        // The Sweeper's server wake goes too: the server forgets this phone's
        // token and moments. Ungated by the flag, like the agent's, but only
        // when a list was ever sent.
        Task { @MainActor [weak self] in await self?.withdrawSweeperWakeIfSent() }
        UserDefaults.lhf.removeObject(forKey: SharedDefaults.agentConnectionEnabledKey)
        // The off-switch cleanup's one-shot marker goes too: with the opt-in
        // gone it can never fire again, and a new Canvas account starts clean.
        UserDefaults.lhf.removeObject(forKey: Self.agentOffCleanupDoneKey)
        agentConnectionEnabled = false
        hasAgentConnections = false
        // The server deletes the drafts with the snapshot; the phone's copies,
        // its notice memory and its attempt records go with them.
        clearAgentDraftsLocally()
        // The assignment-PDF pass's memory is Canvas-account state too: file
        // ids and when each was last tried (a scan waits a week). Kept, a
        // reconnect would skip files for days, and a switch to another
        // school would read the old school's numeric ids. The rules the
        // review sheet reads first are the same kind of state, in memory.
        UserDefaults.lhf.removeObject(forKey: Self.attachmentAttemptsKey)
        UserDefaults.lhf.removeObject(forKey: Self.lastAttachmentSyncSummaryKey)
        canvasSubmissionRulesByAssignmentID = [:]
        CanvasAccessTokenStore.clear()
        forcedCanvasAccessTokenForTesting = nil
        updateCanvasICSURL("")
        coursePreferences.clearAllCanvasCourseIDs()
        // Readings/silent-course detection (docs/READINGS_COURSES_PLAN.md) is
        // Canvas-session-derived state too — clear it wholesale so a
        // reconnect re-probes and re-imports from scratch instead of
        // inheriting decisions tied to a fingerprint history the new session
        // may never reproduce. This is deliberate, not an oversight: see the
        // plan's "Hard requirement — Grade Watcher independence" for why this
        // never touches `canvasCourseIDsByCode`'s Grade Watcher role beyond
        // the clear already above.
        enrolledCanvasCourses = []
        UserDefaults.lhf.removeObject(forKey: Self.enrolledCanvasCoursesKey)
        canvasOwnSectionByCourseID = [:]
        UserDefaults.lhf.removeObject(forKey: Self.canvasOwnSectionsKey)
        courseProbes = [:]
        courseProfileReports = []
        courseContentDecisions = [:]
        CourseContentDecisionStore.clear()
        // Propagate the clear to the iCloud copy too, or the next external
        // pull resurrects decisions this disconnect just threw away. A
        // removal, so `pushRemoval`: `push(key:)` never removes, because an
        // absent local value is not the same as a cleared one.
        if cloudSyncEnabled { cloudPrefsMirror.pushRemoval(key: "courseContentDecisionsV1") }
        submittedCanvasAssignmentIDs = []
        // The no-submission cache is Canvas-session-derived the same way the
        // submitted-ids side channel is — clear it wholesale rather than
        // leaving stale ids behind that a reconnect (possibly a different
        // Canvas account) would otherwise inherit and caveat incorrectly.
        noSubmissionCanvasAssignmentIDs = []
        UserDefaults.lhf.removeObject(forKey: Self.noSubmissionCanvasAssignmentIDsKey)
        onPaperCanvasAssignmentIDs = []
        UserDefaults.lhf.removeObject(forKey: Self.onPaperCanvasAssignmentIDsKey)
        externalToolCanvasAssignmentIDs = []
        UserDefaults.lhf.removeObject(forKey: Self.externalToolCanvasAssignmentIDsKey)
        mcgrawHillToolCanvasAssignmentIDs = []
        UserDefaults.lhf.removeObject(forKey: Self.mcgrawHillToolCanvasAssignmentIDsKey)
        // McGraw Hill's session exists only beside a Canvas login (the reader
        // enriches Canvas rows), so it goes with Canvas, as Ed's does.
        SessionCookieStore.remove(service: .mcgrawHill)
        McGrawHillReauthStore.reset()
        gradeWatcher.clearAll(keepingHistory: keepingStudentWork)
        // Drop the durable ledger's Canvas rows too, or a disconnected
        // account's unfinished work survives in the store and reappears on
        // the dashboard. Finished and completion-only rows stay, flagged
        // gone from the feed (`purgeKeepingStudentWork`).
        let purgeLedger: (Assignment.Source) -> Void = { [assignmentStore] source in
            if keepingStudentWork {
                assignmentStore?.purgeKeepingStudentWork(source: source)
            } else {
                assignmentStore?.purge(source: source)
            }
        }
        purgeLedger(.canvas)
        // Module-imported readings are session-derived the same way the probe
        // state above is — purge their ledger rows too, or a disconnected
        // account's readings survive the reconnect and reappear once the
        // course re-qualifies for a decision.
        purgeLedger(.canvasModules)
        moduleReadingItems = []
        // Session-derived the same way: a different account must not inherit
        // the last one's planner ticks, dismissals or section dates.
        clearStructuredState()
        // Facts are derived from the course material of the account being left.
        clearAppliedFacts()
        // Announcement-extracted tasks are session-derived the identical way
        // — purge the ledger rows (a disconnected/reconnected account,
        // possibly a different one, shouldn't have a prior session's
        // extracted tasks reappear) and clear the in-memory array so they
        // vanish from the dashboard immediately rather than waiting for the
        // next `syncAnnouncements()` to notice they're gone.
        purgeLedger(.canvasAnnouncement)
        announcementItems = []
        // The plain announcement list is Canvas-derived text too, and goes
        // here, unconditionally: `clearCourseKnowledge()` only runs when the
        // backend deletion succeeds (or is configured at all), and an
        // on-device list of a disconnected account's posts must not depend on
        // that.
        clearAnnouncementLog()
        // `processedAnnouncementIDs` is the "have we looked at this yet"
        // cache that gates re-extraction — it must be cleared alongside the
        // rows above, or a reconnect (even to the SAME account) would treat
        // every announcement Canvas re-serves as already processed and skip
        // it forever, since the rows it was gating just got purged out from
        // under it.
        processedAnnouncementIDs = []
        UserDefaults.lhf.removeObject(forKey: Self.processedAnnouncementIDsKey)
        UserDefaults.lhf.removeObject(forKey: Self.announcementExtractionAttemptsKey)
        UserDefaults.lhf.removeObject(forKey: Self.announcementExtractionBackoffUntilKey)
        // The three DEBUG sync summaries describe the account just left.
        lastAnnouncementSyncSummary = nil
        UserDefaults.lhf.removeObject(forKey: Self.lastAnnouncementSyncSummaryKey)
        lastCourseKnowledgeSyncSummary = nil
        UserDefaults.lhf.removeObject(forKey: Self.lastCourseKnowledgeSyncSummaryKey)
        lastEdTaskSyncSummary = nil
        UserDefaults.lhf.removeObject(forKey: Self.lastEdTaskSyncSummaryKey)
        // The two guards that live beside it describe this account's posts too
        // (misses toward "deleted", Ed posts waiting out a failed read).
        UserDefaults.lhf.removeObject(forKey: Self.announcementMissCountsKey)
        UserDefaults.lhf.removeObject(forKey: Self.edTaskRetryAfterKey)
        // The backend identity (`BackendIdentityStore`) is deliberately left
        // alone here, by the same precedent Gradescope's login already sets:
        // it is not a Canvas-session-derived credential. It is the anonymous
        // LHF account that scopes the student's quota and enrollments, and
        // disconnecting Canvas has never cleared Gradescope's credentials
        // either. The one path that removes it is Settings' "delete my class
        // data" button (`deleteBackendData`), which the student reaches on
        // purpose.
        reloadCompletionFromLedger()
        rebuildDashboardItems()
        // A disconnected user has no session to reconnect, so any earlier
        // "confirmed dead" record is moot — clear it before the recompute
        // below or a disconnected user would keep seeing the reconnect nag
        // this whole method exists to let them escape.
        setCanvasSessionConfirmedDead(false)
        // Same reasoning for "this install logged in once": with no Canvas
        // connection left there is no login to be missing. Written as an
        // explicit `false`, not removed, so the legacy evidence at `init`
        // (`hasOfferedStayLoggedIn` is never reset) cannot bring it back.
        setCanvasLoginEverCaptured(false)
        refreshCanvasSessionExpiredState()
        // Last of the synchronous teardown, after the ledger purge and the
        // dashboard rebuild above, so the re-plan sees the work that is left.
        replanRemindersAfterDisconnect()
        // Also drop the live WebView cookie/cache jar for Canvas's isolated
        // store, not just the Keychain copy above — otherwise a still-resident
        // WKWebsiteDataStore session survives disconnect and gets presented
        // to a "Reconnect" attempt later in the same app process (see
        // docs/CANVAS_LOGIN_DIAGNOSIS.md H1/H2).
        // "edstem" too: the Ed launch ran in this same store, and an Ed
        // cookie left behind would be presented to the next account's launch.
        Task {
            await WebsiteDataReset.purgeWebsiteData(
                matchingDomainContains: websiteDataHints + ["edstem"],
                in: LoginDataStores.canvas
            )
        }
    }

    /// Re-plans reminders and alarms at the end of a Canvas disconnect, through
    /// the same path every other re-plan takes (`NotificationScheduler.reschedule
    /// (from:)`, wired in `reminderReplanner`).
    ///
    /// Until this, the notifications and Berserk alarms already scheduled for a
    /// Canvas assignment kept ringing after the student disconnected, until
    /// they next opened the dashboard (the screen that re-plans), so a student
    /// who had just taken their Canvas off the phone was still woken for work
    /// from it (hardening plan C9). `reschedule` removes
    /// what is pending and adds back only what the items still justify, so the
    /// Gradescope and manual work that is left keeps its reminders.
    ///
    /// Not `rescheduleAfterPreferenceChange`, which looks cheaper: it returns
    /// at once when the item list is empty, and for a student whose only
    /// source was Canvas the list is exactly empty after a disconnect, which is
    /// the one case where everything pending has to go. Run as a task so the
    /// disconnect stays synchronous; with no dashboard mounted
    /// (`reminderReplanner` is nil: a school switch or a login reset from
    /// onboarding) there are no items to plan from and the dashboard's own
    /// re-plan covers it on its return.
    func replanRemindersAfterDisconnect() {
        guard let replanner = reminderReplanner else { return }
        pendingReminderReplan = Task { @MainActor in await replanner() }
    }

    /// Waits for the re-plan `disconnectCanvas` started, if any.
    func awaitPendingReminderReplan() async {
        await pendingReminderReplan?.value
    }

    /// Lazy decision used by `disconnectCanvas`: when the token experiment is
    /// disabled, even an explicit disconnect must not synchronously query its
    /// dormant Keychain item. Local clearing remains unconditional.
    nonisolated static func canvasAccessTokenForDisconnect(
        _ load: () -> CanvasAccessToken?
    ) -> CanvasAccessToken? {
        FeatureFlags.canvasAccessTokenValue(load)
    }

    /// Signs out of Gradescope: purges its cookies and everything scraped with
    /// them. Canvas stays connected.
    func disconnectGradescope() {
        SessionCookieStore.remove(service: .gradescope)
        setGradescopeConnected(false)
        gradescopeItems = []
        // Ledger rows too — same reasoning as disconnectCanvas.
        assignmentStore?.purge(source: .gradescope)
        reloadCompletionFromLedger()
        rebuildDashboardItems()
        Task {
            await WebsiteDataReset.purgeWebsiteData(
                matchingDomainContains: ["gradescope"],
                in: LoginDataStores.gradescope
            )
        }
    }

    /// Domain substrings covering the whole Canvas/Penn SSO login chain.
    ///
    /// `WebsiteDataReset.purgeWebsiteData` matches these against
    /// `WKWebsiteDataRecord.displayName`, which WebKit derives as the
    /// record's eTLD+1 (registrable domain) — e.g. a cookie on
    /// `canvas.upenn.edu` or `idp.pennkey.upenn.edu` both report a
    /// `displayName` of `"upenn.edu"`, NOT `"canvas.upenn.edu"` or
    /// `"pennkey.upenn.edu"`. So `"canvas"` and `"pennkey"` as needles never
    /// match anything — they were silently dead. `"upenn"` (covers the SP and
    /// the Shibboleth IdP), `"duosecurity"` (Duo 2FA, if reached), and
    /// `"instructure"` (Canvas's own SaaS domain, for Instructure-hosted
    /// instances or embedded Canvas resources that don't live under
    /// upenn.edu) are what actually match real records. Shared by the
    /// pre-login purge in `OnboardingView`'s login panes and the
    /// post-disconnect purge above so both stay in sync.
    static let canvasLoginDomainHints = CanvasInstallation.penn.websiteDataDomainHints

    /// Onboarding's "Trouble connecting? Reset login data" escape hatch. Wipes
    /// every trace of a stuck/stale login: the live `WKWebsiteDataStore`
    /// (cookies, cache, local storage — all domains, not just Canvas's, since
    /// this is the button a lost user reaches for when nothing else worked),
    /// the Keychain-persisted cookie copy, and every connected-service flag.
    ///
    /// This exists because a full delete-and-reinstall — the only other way
    /// to reach a clean slate — does NOT actually reach one: `SessionCookieStore`
    /// lives in the Keychain, which iOS keeps across app deletion by design,
    /// and onboarding never runs the code path that would replay those
    /// cookies anyway (`AutoSyncCoordinator` is only reachable from the
    /// post-onboarding dashboard). So reinstalling clears less state than
    /// this button does, while looking to the user like it should clear
    /// everything. This button is the actual "start completely over."
    func resetAllLoginData() async {
        disconnectCanvas()
        disconnectGradescope()
        setCanvasDiscoveryConnected(false)
        SessionCookieStore.clear()
        // Sweeps the legacy shared store, both isolated per-service stores,
        // AND `HTTPCookieStorage.shared` (docs/CANVAS_LOGIN_HARDENING.md item
        // 2d) — the one jar nothing else here touches, since it's a separate,
        // non-WebKit cookie storage.
        await WebsiteDataReset.purgeAllLoginStores()
        // Diagnostics shouldn't outlive a reset — nothing sensitive is in it
        // (host/path/status only), but it's specific to the login attempt(s)
        // being thrown away.
        LoginDiagnosticsLog.shared.clear()
    }

    func syncIfConfigured() async {
        guard !canvasICSURL.isEmpty else { return }
        await sync()
    }

    /// Recovers course attribution for a Canvas calendar item that fell into
    /// `unknownCourse` because its SUMMARY carried no `[Course Name]` suffix.
    /// Sanitized on-device diagnostics showed this happening for real: 17
    /// `.event` items with no suffix all bucketed under "(unknown course)",
    /// while the course they actually belonged to (enrolled, Canvas id known)
    /// had zero feed items and profiled as SILENT. The SUMMARY doesn't name
    /// the course, but the event's own URL still embeds the Canvas course id
    /// (`courseID(from:)`) — the only recoverable attribution left — so an
    /// unknown-course item whose URL resolves to an id in `enrolledCanvasCourses`
    /// is re-keyed to that course. An item whose URL points at a course id that
    /// ISN'T enrolled deliberately stays `unknownCourse`: that's an
    /// institution-wide calendar entry (a holiday, a "no class / no exams"
    /// day), not a misattributed one.
    ///
    /// Internal, not private, so it's directly testable — see
    /// `UnknownCourseAttributionTests.swift` — the same reasoning as
    /// `isEnrolledCourseCurrent`.
    func attributingUnknownCourse(_ item: Assignment) -> Assignment {
        guard item.course == Self.unknownCourse,
              let url = item.url,
              let id = Self.courseID(from: url),
              let match = enrolledCanvasCourses.first(where: { $0.id == id })
        else { return item }
        return Assignment(
            source: item.source,
            sourceID: item.sourceID,
            kind: item.kind,
            course: Self.courseKey(forEnrolled: match),
            title: item.title,
            dueAt: item.dueAt,
            url: item.url,
            term: item.term,
            submitted: item.submitted,
            scoreEarned: item.scoreEarned,
            scoreMax: item.scoreMax,
            linkedID: item.linkedID
        )
    }

    /// The notice a Canvas sync leaves when it could not safely replace what the
    /// dashboard shows: the fetch looked suspiciously empty, or the ledger could
    /// not be read to reconcile it into. Either way the saved assignments stay.
    private static let canvasKeptSavedNotice =
        "couldn't fully refresh canvas just now. showing your saved assignments."

    /// What `sync()` does with a fetched Canvas feed once it has one: reconcile
    /// it into the ledger and take the ledger's answer as the pool. A function
    /// of its own so a test can drive it without a network.
    ///
    /// If the ledger could not be read (`readFailed`), nothing was reconciled
    /// and the pool is left exactly as it was. Replacing it with the result's
    /// empty `items` would turn a read error into a wiped dashboard, and
    /// replacing it with `fetched` would show the feed's rolling window as if
    /// it were everything the student has. Same notice as a suspiciously empty
    /// fetch, because to the student it is the same thing: Canvas could not be
    /// refreshed just now, and what they see is what was saved.
    func reconcileCanvasFetch(_ fetched: [Assignment], into store: AssignmentStore) {
        let result = store.reconcile(fetched, source: .canvas)
        guard !result.readFailed else {
            syncNotice = Self.canvasKeptSavedNotice
            return
        }
        canvasItems = result.items.sorted(by: Self.byDueDate)
        if result.wasSuspectedPartial {
            syncNotice = Self.canvasKeptSavedNotice
        }
        // Rows this reconcile just created may be the ones a carried-over
        // completion has been waiting for.
        reloadCompletionFromLedger()
    }

    /// The Gradescope half of `reconcileCanvasFetch`: same ledger, same rule
    /// that an unreadable ledger leaves the pool alone. It posts no notice,
    /// as before; a Gradescope sync that did not land is not announced either.
    func reconcileGradescopeFetch(_ fetched: [Assignment], into store: AssignmentStore) {
        // `holdingEmptiedCourses` is the A4 rule: a course that had rows and
        // now reads empty is held rather than emptied (see `AssignmentStore.
        // reconcile`), and the B6 rule is that a ledger read failure is a
        // failure, not an empty fetch. Both have to hold here, which is why
        // the two groups' edits met in this one function.
        let result = store.reconcile(fetched, source: .gradescope, holdingEmptiedCourses: true)
        guard !result.readFailed else { return }
        gradescopeItems = result.items
        // A fetch the ledger refused as partial (nothing came back for the
        // whole source, or for one course that had work) kept the saved rows.
        // Say so with the existing refresh-failure line.
        if result.wasSuspectedPartial {
            syncNotice = "Gradescope couldn\u{2019}t refresh right now."
        }
        reloadCompletionFromLedger()
    }

    func sync() async {
        guard let url = URL(string: canvasICSURL), !canvasICSURL.isEmpty else {
            error = "Paste your Canvas calendar feed URL first."
            return
        }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let client = CanvasICSClient(feedURL: url)
            // Re-attribute unknown-course items by their URL's course id
            // BEFORE reconciling: `StoredAssignment.refresh(from:now:)` copies
            // `course` from the feed item on every sync a row is seen again
            // (verified by reading it), so doing this first means the
            // ledger's course field picks up the correction on this very
            // sync rather than needing a special-case write. On a fresh
            // install the first sync can run before `enrolledCanvasCourses`
            // has ever been populated, so attribution can lag one sync —
            // it self-heals on the next one since `course` is feed-refreshed
            // every time.
            let fetched = try await client.fetchCalendarItems()
                .map(attributingUnknownCourse)
                .sorted(by: Self.byDueDate)
            // Reconcile into the durable ledger rather than replacing the pool:
            // items that dropped out of the rolling feed are retained, and a
            // suspiciously empty fetch is refused so one blip can't wipe the list.
            if let store = assignmentStore {
                reconcileCanvasFetch(fetched, into: store)
            } else {
                canvasItems = fetched
            }
            rebuildDashboardItems()
            recomputeCourseProfiles()
            lastSync = Date()
        } catch {
            self.error = "Sync failed: \(error.localizedDescription)"
        }
    }

    /// One-step Canvas connect for onboarding: captures the personal ICS feed URL
    /// from the logged-in session, syncs Canvas, then scans for requirements.
    /// Returns true once the feed was captured (the bar for "Canvas connected").
    @discardableResult
    func connectCanvas(cookies: [HTTPCookie]) async -> Bool {
        isCanvasDiscoveryLoading = true
        error = nil
        defer { isCanvasDiscoveryLoading = false }

        guard !cookies.isEmpty else {
            error = "No Canvas session was found yet. Finish logging in to Canvas, then try again."
            return false
        }

        // `CanvasDiscoveryClient` scrapes Canvas's HTML pages (/calendar,
        // /dashboard) rather than the /api/ REST surface a Bearer token is
        // honored on, so it stays cookie-only here — never `accessToken:`.
        let client = CanvasDiscoveryClient(baseURL: canvasBaseURL, cookies: cookies)
        do {
            let feedURL = try await client.discoverCalendarFeedURL()
            updateCanvasICSURL(feedURL.absoluteString)
        } catch {
            self.error = error.localizedDescription
            return false
        }

        await sync()
        refreshCanvasSessionExpiredState()

        if isCanvasConnected {
            // Not awaited: the first course-materials sync can be several
            // seconds per course (syllabus, modules, assignments,
            // announcements), and onboarding's job is "get the student to
            // the dashboard", not "have ask fully indexed before the first
            // screen shows." `refreshCourseKnowledge` records its own
            // notice in `courseKnowledgeNotice` on failure, so nothing here
            // needs to observe how it turns out.
            Task { [weak self] in
                guard let self else { return }
                await self.refreshCourseKnowledge(cookies: cookies, force: true)
            }
        }

        return isCanvasConnected
    }

    func scanCanvasRequirements(cookies: [HTTPCookie]) async {
        await scanCanvasRequirements(cookies: cookies, reportErrors: true)
    }

    func scanCanvasRequirements(cookies: [HTTPCookie], reportErrors: Bool) async {
        isCanvasDiscoveryLoading = true
        if reportErrors { error = nil }
        defer { isCanvasDiscoveryLoading = false }

        let courseIDs = canvasCourseIDs()

        do {
            // Cookie-only — see the comment on `scanCanvasRequirements`'s
            // sibling `CanvasDiscoveryClient` construction above: this
            // client scrapes HTML pages, which a Bearer token is never
            // honored on.
            let client = CanvasDiscoveryClient(baseURL: canvasBaseURL, cookies: cookies)
            canvasRequirementSuggestions = try await client.scan(courseIDs: courseIDs)
            setCanvasDiscoveryConnected(true)
            syncNotice = canvasRequirementSuggestions.isEmpty ? "Canvas Scan connected. No recurring syllabus or announcement requirements found yet." : nil
        } catch {
            setCanvasDiscoveryConnected(false)
            let message = "Canvas Scan needs you to reconnect or open Canvas once."
            if reportErrors {
                self.error = "\(message) \(error.localizedDescription)"
            } else {
                self.syncNotice = message
            }
        }
    }

    func setCanvasDiscoveryConnected(_ connected: Bool) {
        isCanvasDiscoveryConnected = connected
        UserDefaults.lhf.set(connected, forKey: Self.canvasDiscoveryConnectedKey)
    }

    func syncGradescope(cookies: [HTTPCookie]) async {
        await syncGradescope(cookies: cookies, reportErrors: true)
    }

    /// Scrapes the user's Gradescope assignments using the captured login cookies
    /// and folds them into the dashboard. Nothing here marks Gradescope
    /// disconnected: a login-form response counts toward a saved reconnect
    /// verdict (`GradescopeReauthRule`) and every other failure keeps the
    /// session and retries on the next normal refresh.
    func syncGradescope(cookies: [HTTPCookie], reportErrors: Bool) async {
        // Reentrancy guard: the 5-min loop and a scene-activation can both fire a
        // sync; without this they'd run two full scrapes concurrently. The check
        // and set are synchronous on the main actor, so there's no TOCTOU window.
        guard !isGradescopeLoading else { return }
        isGradescopeLoading = true
        if reportErrors { error = nil }
        defer { isGradescopeLoading = false }

        guard !cookies.isEmpty else {
            if reportErrors { error = "No Gradescope session was found yet. Finish logging in, then try again." }
            // Not `setGradescopeConnected(false)`: an empty cookie set proves
            // nothing about the server's session (a read that came back empty,
            // a pane read before its cookies landed), and a disconnect here
            // stopped the coordinator for good. See `GradescopeReauthRule`.
            return
        }

        do {
            let client = GradescopeClient(cookies: cookies)
            // Normalize Gradescope's course labels through the same parser as
            // Canvas so a course shared by both sources collapses to one picker
            // entry (e.g. "CIS 2400 Systems Programming" → "CIS 2400").
            let report = try await client.fetchAssignmentsReport()
            // A row whose detail page could not be read this time keeps the
            // "submitted" the ledger already holds for it (see
            // `GradescopeClient.preservingUnverifiedSubmissions`); an explicit
            // "not submitted" still overrides.
            let fetched = GradescopeClient.preservingUnverifiedSubmissions(
                fetched: report.assignments.map(Self.normalizingCourse),
                unverifiedIDs: report.unverifiedAssignmentIDs,
                previous: gradescopeItems
            )
            // Same durable reconciliation as Canvas (see `sync()`).
            // What was already read as submitted, taken before the reconcile
            // so the cancel below is only for work that turned submitted in
            // THIS read (a hook on the result; the scrape is untouched).
            let gradescopeSubmittedBefore = Set(gradescopeItems.filter { $0.submitted }.map(\.id))
            if let store = assignmentStore {
                reconcileGradescopeFetch(fetched, into: store)
            } else {
                gradescopeItems = fetched
            }
            noteSubmittedIDs(
                Set(gradescopeItems.filter { $0.submitted }.map(\.id)).subtracting(gradescopeSubmittedBefore),
                source: .gradescope)
            lastGradescopeSync = Date()
            // Re-stamp the Gradescope session after every authenticated
            // fetch, as Canvas already does (`GradeWatcherStore`,
            // `CanvasSessionRenewer`). Gradescope's session cookie carries no
            // expiry, so `SessionCookieStore.load` drops it 24 hours after its
            // `capturedAt`, and the only thing that ever wrote `capturedAt` was
            // the login; a student using the app daily was therefore dropped a
            // day after connecting, and `AutoSyncCoordinator` read the empty
            // set as "disconnected" (docs/SIGNOUT_INVESTIGATION.md H5).
            // `GradescopeClient` does not surface rotated `Set-Cookie` values,
            // so this merges the cookies the request just proved live. They
            // are only ones the server accepted (we are past a successful
            // `fetchAssignments`), and `merge` itself drops any with a past
            // expiry, so nothing the server deleted is resurrected. This
            // sits on the success path only: a failed or rejected fetch never
            // re-stamps anything. Since 2026-10-27 the 24-hour clock this
            // refreshed is gone for Gradescope (`SessionCookieStore.maxAge`
            // is nil), so the merge now only keeps the saved set equal to
            // the cookies the server last accepted.
            SessionCookieStore.merge(cookies, service: .gradescope)
            setGradescopeConnected(true)
            recordGradescopeOutcome(.sessionAccepted)
            rebuildDashboardItems()
        } catch {
            // Never `setGradescopeConnected(false)` from here: one failed
            // fetch, even a login form, is a single observation. Only a login
            // form counts as evidence, and it takes a second one an hour
            // later to raise the reconnect line (`GradescopeReauthRule`).
            // A 401/403, a timeout or an unreadable page changes nothing.
            let sawLoginForm = (error as? GradescopeClient.Error)?.sawLoginForm == true
            let verdict = recordGradescopeOutcome(sawLoginForm ? .loginForm : .inconclusive)
            let message = verdict.needsReauth
                ? "Gradescope needs you to reconnect."
                : "Gradescope couldn\u{2019}t refresh right now."
            if reportErrors {
                self.error = "\(message) \(error.localizedDescription)"
            } else {
                self.syncNotice = message
            }
        }
    }

    func setGradescopeConnected(_ connected: Bool) {
        isGradescopeConnected = connected
        UserDefaults.lhf.set(connected, forKey: Self.gradescopeConnectedKey)
        // An explicit disconnect is a fresh start: a verdict about the old
        // session must not follow the student into the next one.
        if !connected {
            gradescopeReauthState = .clear
            GradescopeReauthStore.reset()
            gradescopeNeedsReauth = false
        }
    }

    /// Feeds one Gradescope run's result into the saved reconnect verdict
    /// (`GradescopeReauthRule`) and publishes it. Never disconnects, hides rows
    /// or touches cookies: the only effect of a verdict is the reconnect line.
    @discardableResult
    func recordGradescopeOutcome(
        _ outcome: GradescopeReauthRule.Outcome,
        now: Date = Date()
    ) -> GradescopeReauthRule.State {
        let next = GradescopeReauthRule.advance(gradescopeReauthState, after: outcome, now: now)
        gradescopeReauthState = next
        GradescopeReauthStore.save(next)
        if gradescopeNeedsReauth != next.needsReauth { gradescopeNeedsReauth = next.needsReauth }
        return next
    }

    /// Refreshes Grade Watcher for the SELECTED courses only (docs/grades.md
    /// Decision 4) — a course the user hid from the dashboard via the class
    /// picker is also skipped here, so we never fetch grades for a course
    /// nobody asked to see.
    func refreshGradeWatcher(cookies: [HTTPCookie]) async {
        // The demo has no session and must never reach the network. Re-seed
        // the fixtures instead of falling through to a refresh that would set
        // the "No saved Canvas session" banner over the sample grades.
        guard !isUsingFixtureData else {
            gradeWatcher.loadPreviewSnapshots(SampleData.gradeSnapshots())
            return
        }

        // Captured before the refresh so `renewalProvedSessionAlive` below
        // can tell "a course actually fetched this call" apart from "nothing
        // changed" — `lastRefreshed` only advances on at least one succeeded
        // course fetch (`GradeWatcherStore`'s own doc comment).
        let lastRefreshedBefore = gradeWatcher.lastRefreshed
        gradeWatcher.reconnectIsAutomatic = canvasReconnectIsAutomatic

        // Captured BEFORE the refresh, not read again afterward: if this
        // refresh's `.sessionExpired` outcome below turns out to be a
        // rejected token, `noteCanvasAccessTokenRejected()` clears the very
        // token this boolean is asking about, so reading it again after
        // `gradeWatcher.refresh` returns would always find "no token" and
        // misattribute the failure to cookies every time.
        let hadTokenBeforeRefresh = canvasAccessTokenBearer != nil

        // Piggyback on Gradescope items this launch's throttled AutoSyncCoordinator
        // sync already fetched (docs/grades.md §4/§9) — never a second, unthrottled
        // Gradescope scrape just for the overlay.
        await gradeWatcher.refresh(
            courseIDs: selectedCanvasCourseIDs(),
            baseURL: canvasBaseURL,
            cookies: cookies,
            gradescopeItems: isGradescopeConnected ? gradescopeItems : []
        )
        updateSubmissionState()
        await requestSharedCategoryMappingsIfNeeded()

        // A course actually fetching here is proof the session is alive —
        // stronger proof than a silent-renewal attempt even gets, since this
        // came from the real cookie-authed API, not a WebView probe. Clears
        // any earlier "confirmed dead" record so a session that quietly
        // recovered (or was never really dead — a false read from a stale
        // renewal attempt) doesn't leave the reconnect banner stuck up.
        if Self.renewalProvedSessionAlive(lastRefreshedBefore: lastRefreshedBefore, lastRefreshedAfter: gradeWatcher.lastRefreshed) {
            noteCanvasSessionProvenAlive()
            refreshCanvasSessionExpiredState()
        }

        // Second trigger site for session-longevity Layer 2
        // (`CanvasSessionRenewer`): a per-course 401 this refresh folded into
        // `isSessionExpired` can surface a lapsed session before
        // `canvasSessionExpired`'s own launch/connect/disconnect cadence
        // catches up. Fire-and-forget, kept here rather than inside
        // `GradeWatcherStore` itself so that store stays free of any
        // renewer/WebKit dependency; safe to call alongside the
        // `refreshCanvasSessionExpiredState()` trigger site since the
        // renewer's own cooldown/in-flight guards make redundant calls a
        // no-op.
        //
        // A bearer token was in use for this refresh (see
        // `hadTokenBeforeRefresh` above): a session-expired outcome here
        // means Canvas rejected/revoked the TOKEN, which says nothing about
        // the cookie session's own health — so this branches away from the
        // cookie-focused silent-renewal path entirely and just clears the
        // token (`noteCanvasAccessTokenRejected`), letting the very next
        // fetch fall back to cookies. Kicking off `attemptSilentCanvasRenewal()`
        // here instead would burn `CanvasSessionRenewer`'s one-hour cooldown
        // on an attempt that has no bearing on what actually failed, and —
        // worse — a failed renewal attempt (`.timedOut`/`.landedOnLoginPage`)
        // would mark the cookie session `canvasSessionConfirmedDead` for a
        // session that was never implicated at all.
        if gradeWatcher.isSessionExpired {
            if hadTokenBeforeRefresh {
                noteCanvasAccessTokenRejected()
            } else {
                startSilentCanvasRenewal()
            }
        }
    }

    /// Builds `"\(courseID)|\(hash)"` — the key `sharedMappingRequestedHashes`
    /// tracks against, factored out to a pure `static` function so the
    /// dedup logic itself is unit-testable without spinning up a whole
    /// `AppState`.
    static func sharedMappingRequestKey(courseID: String, hash: String) -> String {
        "\(courseID)|\(hash)"
    }

    /// Offers Grade Watcher's category-map report the server's pooled
    /// `map-categories` suggestion for each watched course, one course at a
    /// time. Fire-and-forget and per-course: nothing here changes a grade or
    /// touches `categoryMapEdits` directly — `GradeWatcherStore
    /// .setSharedMapping` only ever records a SUGGESTION the student can
    /// tap "use it" on in the report
    /// (`GradeCategoryMapEditor.sharedSuggestionBlock`); the local matcher's
    /// answer keeps computing the actual grade either way until the student
    /// accepts one.
    ///
    /// Sequential rather than concurrent, unlike `GradeWatcherStore
    /// .refresh`'s bounded-3 grade fetches: those are rate-limited per
    /// request (Canvas's own session throttling), but `map-categories` is
    /// quota-limited per USER per DAY (`MAP_DAILY_LIMIT`,
    /// `backend/PROTOCOL.md`) — there's no wall-clock reason to parallelize
    /// a handful of calls that all draw from the same daily budget, and
    /// firing them concurrently buys nothing but a slightly earlier moment
    /// of exhausting it. Capped at 5 courses per refresh for the same
    /// reason: a student watching more than that gets the rest on a later
    /// refresh rather than this one call spending most of a day's quota by
    /// itself.
    ///
    /// Errors are swallowed entirely — no error state set, no retry inside
    /// this call, just `continue` to the next course. The backend being
    /// unreachable, rate-limited, or simply unconfigured
    /// (`BackendServices.client == nil`) must never be visible anywhere in
    /// Grade Watcher, whose whole contract is "grades come from Canvas
    /// either way" — a `map-categories` suggestion is a bonus on top of a
    /// report that already works completely without it.
    func requestSharedCategoryMappingsIfNeeded() async {
        guard let client = BackendServices.client else { return }
        var attempted = 0
        for courseID in gradeWatcher.watchedCourseIDs.sorted() {
            guard attempted < 5 else { break }
            guard gradeWatcher.shouldRequestSharedMapping(courseID: courseID) else { continue }
            guard let request = gradeWatcher.mapCategoriesRequest(courseID: courseID) else { continue }
            let hash = request.localStructureHash
            let key = Self.sharedMappingRequestKey(courseID: courseID, hash: hash)
            guard !sharedMappingRequestedHashes.contains(key) else { continue }
            sharedMappingRequestedHashes.insert(key)
            attempted += 1
            do {
                let response = try await client.mapCategories(request)
                gradeWatcher.setSharedMapping(response.mapping, courseID: courseID, localStructureHash: hash)
            } catch {
                continue
            }
        }
    }

    /// Discovers the full enrolled-course list (including courses with zero
    /// feed presence) and probes the ones the feed hasn't already covered,
    /// so SILENT and READINGS_ON_CALENDAR courses can be detected and
    /// explained (docs/READINGS_COURSES_PLAN.md Phase 2). Mirrors
    /// `refreshGradeWatcher`'s guard and cookie handling — fixture/demo mode
    /// never reaches the network, and an empty cookie set is a silent no-op
    /// rather than an error the user has to dismiss.
    ///
    /// This is entirely a DETECTION/list-visibility path. Its only effect on
    /// Grade Watcher is additive — folding newly-discovered courses into
    /// `canvasCourseIDsByCode` so they become watchable at all — never a
    /// removal, and never anything routed through `courseContentDecisions`
    /// (see the plan's "Hard requirement — Grade Watcher independence").
    func refreshCourseIntel(cookies: [HTTPCookie]) async {
        guard !isUsingFixtureData, !cookies.isEmpty else { return }

        // Cookie-only — see the comment on `connectCanvas`'s
        // `CanvasDiscoveryClient` construction: this client scrapes HTML
        // pages, which a Bearer token is never honored on.
        let client = CanvasDiscoveryClient(baseURL: canvasBaseURL, cookies: cookies)
        // Backstop behind `CanvasCourseDiscoveryParser.currentEnrollmentLinks`'s
        // HTML-section split: that filter is best-effort page-shape scraping,
        // so anything that leaks through (a redesign quietly renames the
        // markers, an odd cross-listed section) gets one more chance to be
        // caught here by its own course-code term suffix.
        //
        // `CourseCode.containsExplicitCode` filters out enrollment entries
        // whose Canvas display name never carries a real DEPT+number course
        // code — sanitized on-device data showed these are Canvas
        // community/resource sites the enrollment scrape can't otherwise
        // tell apart from a real class: "Chemistry Diagnostic 2024-2025",
        // "Math Diagnostic 2024-2025", "Penn Engineering Class of 2028",
        // "Physics Exam Archive", "The Studios @ Venture Labs",
        // "Connections@Wharton". A real class ("ACCT 1010", "LGST 1010")
        // always parses. Effect, traced through the rest of this file: a
        // filtered-out entry never enters `enrolledCanvasCourses`, so it's
        // never folded into `canvasCourseIDsByCode` (`mergeEnrolledCoursesIntoCourseIDCache`
        // below — keeps it out of the Grade Watcher picker), never reaches
        // the probe loop or `CourseProfileEngine.reports` (never probed for
        // readings, never listed in Settings' "Courses & content"), and a junk entry
        // that snuck into `canvasCourseIDsByCode` on an earlier launch gets
        // dropped by `pruneStaleCourseIDCacheEntries` below on this one,
        // since it's absent from `currentEnrolledKeys` and (being a resource
        // site, not a class) has no feed or Gradescope items either. One
        // known accepted false positive: "TAP 2028" parses like a course
        // code and survives this filter; a user who doesn't want it toggles
        // it off manually like any other course.
        let enrolled = await client.discoverEnrolledCourses()
            .filter { Self.isEnrolledCourseCurrent($0) && CourseCode.containsExplicitCode($0.name) }
        if !enrolled.isEmpty {
            enrolledCanvasCourses = enrolled
            // The enrolled list just arrived or changed, which is exactly
            // when an item stuck at `unknownCourse` (its URL's course id
            // wasn't enrolled yet) might now resolve. Re-attribute in memory
            // and rebuild so the correction shows up without waiting for the
            // next feed sync. Deliberately BEFORE `pruneStaleCourseIDCacheEntries`
            // and the probe loop below: both read `canvasItems.map(\.course)`
            // to decide what already has feed presence, and a still-unknown
            // course would make the probe fetch it needlessly (or the prune
            // wrongly treat its cache entry as stale).
            canvasItems = canvasItems.map(attributingUnknownCourse)
            rebuildDashboardItems()
            persistEnrolledCanvasCourses()
            pruneStaleCourseIDCacheEntries(
                currentEnrolledKeys: Set(enrolled.map { Self.courseKey(forEnrolled: $0) })
            )
        }

        mergeEnrolledCoursesIntoCourseIDCache()
        await refreshCanvasOwnSections(cookies: cookies)

        // Probe only courses the feed hasn't already accounted for (a course
        // with feed items is never SILENT — see `CourseProfileEngine
        // .reports`) and that have no probe result yet this launch. Capped
        // at 8 per refresh so a heavy course load can't turn one refresh
        // into dozens of sequential HTML fetches.
        let feedCourseKeys = Set(canvasItems.map(\.course))
        let toProbe = enrolledCanvasCourses
            .filter { course in
                !feedCourseKeys.contains(Self.courseKey(forEnrolled: course))
                    && courseProbes[course.id] == nil
            }
            .prefix(8)

        for course in toProbe {
            let courseKey = Self.courseKey(forEnrolled: course)
            // The JSON modules API (`CanvasModulesClient`) is the robust
            // source for a course's readings — it's tried FIRST. Only when it
            // throws (expired session, HTTP error — never on a merely empty
            // result, which still counts as "probed, found nothing") do we
            // fall back to the HTML scrape (`fetchModulesReadings`) that ran
            // here before, keeping that path's exact result semantics.
            let modulesClient = CanvasModulesClient(
                baseURL: canvasBaseURL,
                cookies: cookies,
                accessToken: canvasAccessTokenBearer
            )
            if let items = try? await modulesClient.fetchModuleItems(courseID: course.id) {
                courseProbes[course.id] = CourseProbeResult(submittableAssignmentCount: nil, moduleReadingCount: items.count)
                // Import is no longer consent-gated (the one-ask popup was
                // removed 2026-08-27, docs/decisions.md): a silent course's
                // Modules readings are imported the moment a probe finds
                // them, via the shared `importModuleReadings`, instead of
                // collecting into a batch reconciled once after this loop.
                // Only an explicit `.exclude` (Settings' "Courses & content"
                // toggle) blocks it — `shouldAutoImportReadings` is that one
                // check, kept as its own method so it's directly testable.
                // This costs one extra `fetchModuleItems` call for that
                // course (`importModuleReadings` fetches its own copy rather
                // than taking `items` as a parameter, so it can be shared
                // verbatim with `importReadingsIfNeeded` below) — an
                // acceptable trade for not having a second, batch-shaped
                // import path with its own reconcile/upsert semantics to
                // keep in sync with this one.
                if !items.isEmpty && shouldAutoImportReadings(for: courseKey) {
                    _ = await importModuleReadings(courseKey: courseKey, courseID: course.id, cookies: cookies)
                }
                continue
            }
            // A thrown fetch (expired session, HTTP error) leaves NO probe
            // entry — that's what keeps `.unknownSilent` honest instead of
            // quietly reporting "probed, found nothing" for a course LHF
            // never actually looked at this launch.
            guard let items = try? await client.fetchModulesReadings(courseID: course.id) else { continue }
            courseProbes[course.id] = CourseProbeResult(submittableAssignmentCount: nil, moduleReadingCount: items.count)
        }

        // After the module step so the planner and modules read here land on
        // rows that already exist; before the rebuild so one rebuild shows it.
        await syncStructuredCanvasSources(cookies: cookies)

        rebuildDashboardItems()

        recomputeCourseProfiles()

        // Announcements piggyback on the exact same Canvas cookie session
        // this whole method already has in hand, the same reasoning
        // `AutoSyncCoordinator.refreshCanvasGrades` gives for chaining THIS
        // method after `refreshGradeWatcher` rather than gathering its own
        // cookies. Placed here — the end of the one secondary-import path
        // this file has for "stuff derived from a Canvas session but not the
        // ICS feed" — rather than as a third call `AutoSyncCoordinator` has
        // to remember to chain: `refreshCourseIntel` already runs once per
        // foreground sync (launch, activation, and manual Grade Watcher
        // refreshes all reach it — see `GradeWatcherView`), and
        // `syncAnnouncements()` is idempotent on `processedAnnouncementIDs`,
        // so a session that reaches this method twice in one launch costs
        // nothing beyond a cheap "nothing new" fetch the second time.
        await syncAnnouncements()
    }

    /// Whether a silent course's Modules readings should be imported the
    /// moment a probe finds them. Internal (not private) so it's directly
    /// testable without a live Canvas session. Import used to wait on a
    /// one-ask popup (`.include` required); the popup was removed 2026-08-27
    /// (docs/decisions.md — the data is the student's own and the ask was
    /// friction, not consent that mattered) so this is now the single
    /// remaining gate: only an explicit `.exclude`, set via Settings'
    /// "Courses & content" toggle, blocks the import. A course with no
    /// decision on file — the common case — auto-imports.
    func shouldAutoImportReadings(for courseKey: String) -> Bool {
        courseContentDecisions[courseKey]?.choice != .exclude
    }

    /// Fetches a probed course's Modules-page readings via the JSON API and
    /// upserts them into the ledger as `.canvasModules` rows, then refreshes
    /// `moduleReadingItems` from the ledger. Shared by the probe loop above
    /// (which auto-imports the moment a probe finds readings, gated only by
    /// `shouldAutoImportReadings`) and `importReadingsIfNeeded` below (the
    /// immediate import that runs the moment a user flips the Settings
    /// toggle back on after excluding a course). Returns whether the fetch
    /// itself succeeded — a thrown fetch (expired session, HTTP error) leaves the ledger
    /// untouched rather than being treated as "confirmed empty."
    ///
    /// Persists via `upsert`, not `reconcile`: `upsert` only ever inserts a
    /// new row or refreshes an existing one by id (see `AssignmentStore
    /// .upsert`) — it never marks anything `isGoneFromFeed`. `reconcile` was
    /// the wrong tool here because it partitions by SOURCE, not by course:
    /// reconciling THIS course's freshly-fetched items against the WHOLE
    /// `.canvasModules` ledger meant every other already-imported course's
    /// rows — invisible to this fetch, since it only ever asked Canvas about
    /// one course — looked "missing from a non-empty fetch" and got marked
    /// gone (this is what happened before this fix: one course's import
    /// batch could mark another course's module rows gone). `upsert`
    /// sidesteps that distinction entirely: it only ever touches rows for
    /// the ids in the list it's given.
    private func importModuleReadings(courseKey: String, courseID: String, cookies: [HTTPCookie]) async -> Bool {
        let modulesClient = CanvasModulesClient(
            baseURL: canvasBaseURL,
            cookies: cookies,
            accessToken: canvasAccessTokenBearer
        )
        let items: [CanvasModulesClient.ModuleItem]
        do {
            items = try await modulesClient.fetchModuleItems(courseID: courseID)
        } catch {
            recordModuleImport("\(courseKey): fetch failed code=\((error as NSError).code)")
            return false
        }
        recordModuleImport("\(courseKey): fetched \(items.count) items, dated=\(items.filter { $0.dueAt != nil }.count)")

        // Pages/Files can't carry a `due_at` — Canvas's own dashboard still
        // shows them with times because a professor set a per-student
        // "to-do" date, which lives only in the planner API (field evidence:
        // a real course's 55 module readings all imported dated=0 despite
        // showing times on the dashboard). Only worth the extra round trip
        // when something actually needs it. Window: 120 days back to 365
        // days forward covers a whole semester in both directions off one
        // cheap paginated call, so it doesn't need to track term boundaries.
        // Which module-item types this course actually uses — the planner
        // can only date types that map to a plannable (Page/Assignment/Quiz/
        // Discussion); a course built from ExternalUrls or Files is
        // undateable through the planner no matter what, and this line is
        // how the diagnostics report says so. Types + counts only.
        var typeTally: [String: Int] = [:]
        for item in items { typeTally[item.typeRaw, default: 0] += 1 }
        let typeSummary = typeTally.keys.sorted()
            .map { "\($0)=\(typeTally[$0]!)" }
            .joined(separator: " ")
        recordModuleImport("\(courseKey): types \(typeSummary)")

        let overlaidItems: [CanvasModulesClient.ModuleItem]
        if items.contains(where: { $0.dueAt == nil }) {
            let now = Date()
            let plannerStart = now.addingTimeInterval(-120 * 24 * 60 * 60)
            let plannerEnd = now.addingTimeInterval(365 * 24 * 60 * 60)
            var plannerDates: [PlannerDatedItem] = []
            do {
                plannerDates = try await modulesClient.fetchPlannerDates(
                    courseID: courseID,
                    start: plannerStart,
                    end: plannerEnd
                )
                // matched = entries the decoder kept FOR THIS COURSE; a
                // healthy fetch with matched=0 means the planner has nothing
                // for the course (or ids/types don't line up), which is a
                // different failure from the request dying.
                recordModuleImport("\(courseKey): planner fetch ok, matched=\(plannerDates.count)")
            } catch {
                recordModuleImport("\(courseKey): planner fetch failed code=\((error as NSError).code)")
            }
            overlaidItems = CanvasModulesClient.overlayDates(items, planner: plannerDates)
            let newlyDated = overlaidItems.filter { $0.dueAt != nil }.count - items.filter { $0.dueAt != nil }.count
            recordModuleImport("\(courseKey): planner dated=\(newlyDated) of \(items.count)")
        } else {
            overlaidItems = items
            recordModuleImport("\(courseKey): planner dated=0 of \(items.count)")
        }

        let readings = overlaidItems.map { item in
            Self.moduleReadingAssignment(
                item: item,
                courseKey: courseKey,
                courseID: courseID,
                baseURL: canvasBaseURL
            )
        }
        if let store = assignmentStore {
            store.upsert(readings)
            moduleReadingItems = store.assignments(source: .canvasModules)
        } else {
            moduleReadingItems = readings
        }
        recordModuleImport("\(courseKey): holding \(moduleReadingItems.count) rows after upsert")
        return true
    }

    /// Builds the `.canvasModules` row for one Modules-page item. Pulled out
    /// of `importModuleReadings` as a pure, static helper so it's directly
    /// testable without a live Canvas session.
    ///
    /// `url` is set only for `typeRaw == "Assignment"` with a non-nil
    /// `contentID` — Canvas's Modules JSON gives the *module item's* id in
    /// `item.id` (a wrapper object, one layer removed from the thing it
    /// points at) and the *underlying content's* id in `contentID`, and only
    /// the second one lands in the id space `/courses/<courseID>/assignments/
    /// <contentID>` actually resolves. A quiz or discussion module item also
    /// carries a `contentID`, but quizzes and discussions live in Canvas's
    /// quiz/discussion id spaces, not the assignment one, so building an
    /// `/assignments/<contentID>` url for those would point at a DIFFERENT
    /// object that happens to share a number — silently mis-joining this row
    /// to the wrong submission the next time Grade Watcher's side-channel
    /// reads `Assignment.canvasAssignmentID` off of it. Restricting this to
    /// `"Assignment"` is what keeps that join exact instead of a coincidence.
    /// A Page/File/ExternalUrl has no assignment id at all, so those simply
    /// get `url: nil`, same as before this existed — they fall back to
    /// `SubmissionMatcher`'s title/due-date heuristic (or don't join at all)
    /// exactly as they always have.
    ///
    /// The host, `canvas.upenn.edu`, is the same one hard-coded at
    /// `CanvasModulesClient`'s own default `baseURL` and at
    /// `canvasCourseSummaries()`'s own course-url construction — LHF has only
    /// ever supported Penn's own Canvas instance, so this isn't a new
    /// assumption, just this call site's share of an existing one.
    static func moduleReadingAssignment(
        item: CanvasModulesClient.ModuleItem,
        courseKey: String,
        courseID: String,
        baseURL: URL = CanvasInstallation.penn.baseURL
    ) -> Assignment {
        let url: URL?
        if item.typeRaw == "Assignment", let contentID = item.contentID {
            url = baseURL.appendingPathComponent("courses/\(courseID)/assignments/\(contentID)")
        } else {
            url = nil
        }
        return Assignment(
            source: .canvasModules,
            sourceID: "module-item-\(item.id)",
            kind: .event,
            course: courseKey,
            title: item.title,
            dueAt: item.dueAt,
            url: url
        )
    }

    /// Imports a just-re-included course's readings right away, instead of
    /// waiting for the next launch's `refreshCourseIntel` probe loop to
    /// notice the decision. Field evidence this fixes: probes run at most
    /// once per course per launch (the `courseProbes` gate), and a course
    /// that was previously excluded and gets flipped back on via
    /// `setCourseContentIncluded` — the only remaining caller, now that
    /// readings otherwise auto-import at probe time — would otherwise import
    /// nothing until the app was relaunched.
    ///
    /// Fire-and-forget: started as an unstructured `Task`, not awaited by
    /// the caller. That's acceptable because the caller has already updated
    /// `courseContentDecisions` and rebuilt the dashboard synchronously —
    /// this call only needs to catch the ledger
    /// and dashboard up with the freshly-imported readings once the network
    /// round trip completes, the same "sync happens in the background, the
    /// toggle itself is immediate" posture as the rest of this file's
    /// cookie-gathering call sites.
    ///
    /// No-ops in fixture/preview mode, when there's no live Canvas session
    /// to fetch with, or when `courseKey`'s Canvas course id can't be
    /// resolved — the "silent no-op, not a user-facing error" posture
    /// `refreshGradeWatcher`/`refreshCourseIntel` already use for the same
    /// situations.
    func importReadingsIfNeeded(for courseKey: String) {
        guard !isUsingFixtureData else { return }
        guard let courseID = courseProfileReports.first(where: { $0.courseKey == courseKey })?.canvasCourseID
            ?? enrolledCanvasCourses.first(where: { Self.courseKey(forEnrolled: $0) == courseKey })?.id
        else {
            recordModuleImport("\(courseKey): no course id resolvable")
            return
        }

        recordModuleImport("\(courseKey): on-decision import starting")
        Task { @MainActor in
            let cookies = await AutoSyncCoordinator.canvasCookies(forHost: canvasInstallation.host)
            // `importModuleReadings` authenticates via `canvasAccessTokenBearer`
            // when cookies are empty, so a token-only session still gets here.
            guard !cookies.isEmpty || hasCanvasCredentials else {
                recordModuleImport("\(courseKey): no canvas cookies or token")
                return
            }
            _ = await importModuleReadings(courseKey: courseKey, courseID: courseID, cookies: cookies)
            rebuildDashboardItems()
        }
    }

    // MARK: - Announcement watcher (Canvas announcements → dashboard items)

    /// Builds the ledger-ready `Assignment`s an extractor's `ExtractedAssignment`s
    /// become for one announcement. Pure and static so it's testable without a
    /// network or a live `AppState` — `syncAnnouncements()` below is the only
    /// caller.
    ///
    /// `sourceID` is `"announcement-<announcementID>-<index>"` rather than
    /// something derived from the extracted title: two different sentences in
    /// the same announcement can produce the same title (the heuristic falls
    /// back to the announcement's own title when a sentence is too short to
    /// stand alone — see `HeuristicAnnouncementExtractor.title`), and the index
    /// is what keeps their ids distinct instead of one silently overwriting the
    /// other on `upsert`. It's also stable across re-syncs for the SAME
    /// announcement (same extraction backend, same input, same output order),
    /// which matters not because this announcement will be re-extracted —
    /// `processedAnnouncementIDs` ensures it won't — but because a completed
    /// item's identity must never change out from under the ledger's completion
    /// record.
    ///
    /// `ExtractedTaskKind.preparation` becomes `Assignment.Kind.event` —
    /// `.event` is the dashboard's "nothing to hand in" kind (`isCompleted`,
    /// `isExpired`, `DashboardViewModel.showsNothingToSubmit` all key off
    /// it), which is exactly what "the slides discussed today have been
    /// posted" or "read chapter 4 before Friday" are: visible until the
    /// moment they describe has passed, never OVERDUE. `.submission` becomes
    /// `.assignment`, the ordinary "this needs to be turned in" kind. Getting
    /// this wrong the first time — every extraction filed as `.assignment` —
    /// is exactly the bug this file's `announcementExtractionVersion` repair
    /// exists to clean up: a purely informational post with an invented
    /// 11:59 PM due time read as overdue for something nobody was ever
    /// meant to submit.
    static func announcementAssignments(
        from extracted: [ExtractedAssignment],
        announcement: CanvasAnnouncement,
        courseCode: String
    ) -> [Assignment] {
        extracted.enumerated().map { index, e in
            Assignment(
                source: .canvasAnnouncement,
                sourceID: AnnouncementRecord.findSourceID(announcementID: announcement.id, index: index),
                kind: e.kind == .preparation ? .event : .assignment,
                course: courseCode,
                title: e.title,
                dueAt: e.dueAt,
                url: announcement.url,
                term: nil,
                submitted: false
            )
        }
    }

    /// Drops any `candidates` entry that's plausibly the same assignment as
    /// something already on the dashboard for the same course — an
    /// announcement restating a real Canvas (or Gradescope) assignment
    /// ("please remember Homework 3 is due Friday") must not create a visible
    /// twin next to the assignment it's describing.
    ///
    /// Course-scoped by hand here (loop + `==` on `course`) rather than
    /// leaning on `AssignmentDeduplicator.matchPairs`, which does its own
    /// course scoping internally but is shaped for a very different job — a
    /// 1:1 greedy pairing between exactly two platforms that then gets merged
    /// into one surviving item. This is a plain duplicate-suppression filter:
    /// an announcement candidate can duplicate zero, one, or (in principle)
    /// more than one existing item, and there is no pairing state to record
    /// and no merge to perform, just a drop/keep decision per candidate — so
    /// this calls the same underlying heuristic, `isLikelyDuplicate`, directly.
    ///
    /// `isLikelyDuplicate(titleA:dueA:titleB:dueB:)` has no notion of which
    /// side is "Canvas" and which is "Gradescope" — it only ever compares two
    /// titles and two optional due dates — so candidate-as-A / existing-as-B
    /// is exactly as valid as the reverse; the two are interchangeable and
    /// the choice below is arbitrary.
    static func filteringAnnouncementDuplicates(
        _ candidates: [Assignment],
        against existing: [Assignment]
    ) -> [Assignment] {
        resolvingAnnouncementDuplicates(candidates, against: existing).survivors
    }

    /// One dropped candidate and what it collapsed into, with both dates, so the
    /// caller can decide whether the student's tick on the hidden one still
    /// means anything on the one that is shown (`completionFollows`).
    struct AnnouncementTwin {
        let hiddenID: String
        let survivorID: String
        let hiddenDue: Date?
        let survivorDue: Date?
    }

    /// `filteringAnnouncementDuplicates` plus the other half of the answer:
    /// which survivor (or existing item) each dropped candidate collapsed
    /// into (`absorbed`), and which undated feed exams a dated candidate took
    /// the place of (`displaced`). The rebuild needs the pairs to carry a
    /// completion across, the way it already does for the Canvas/Modules and
    /// override collapses: a candidate the student ticked off must not lose
    /// that tick because a twin now represents it.
    ///
    /// A candidate that is itself announcement-derived is compared with another
    /// announcement-derived item in **both** directions. The one-directional
    /// check strips a leading imperative ("Submit", "Take") from the
    /// announcement side only, which is right against a structured Canvas
    /// title but leaves two announcement titles unequal when one is worded
    /// "Submit PS3" and the other "PS3": the same task announced on Canvas and
    /// again on Ed. Against feed items the check stays one-directional, so
    /// nothing that deduplicated before deduplicates differently now.
    ///
    /// **Two announcements are one task only on the same day.** Against a feed
    /// item the title heuristic tolerates 21 days between dates, because a feed
    /// date is Canvas's own and an announcement restating it can be loose. Two
    /// *announcements* are two people's prose, and "Submit weekly reflection"
    /// posted for Oct 6 and again for Oct 20 is two weeks of reflections, not
    /// one: collapsed, the earlier one survived, went past on the 7th and
    /// off the dashboard, and left the live one hidden behind it. So a pair of announcement-derived
    /// rows needs dates within `AssignmentDeduplicator.similarTitleDueDateTolerance`
    /// (about a day) or one side undated, whatever the titles say. Exams are the
    /// one exception, below.
    ///
    /// **Exams are matched by what they are, not by how the title reads.**
    /// A midterm reaches the dashboard as a Canvas item ("Midterm 1"), as an
    /// announcement ("Take Midterm 1 on Thursday") and as a syllabus line
    /// ("Midterm: Oct 23"), and the title heuristic above cannot join all of
    /// those: it needs the words to line up, and an unnumbered "Midterm" does
    /// not line up with "Midterm 1" by design. `ExamDetection.isSameSitting`
    /// joins them by exam identity and date (see there for the rules), across
    /// dates on purpose: a rescheduled exam is still the one exam, so a found
    /// exam is dropped when the class already shows that sitting, and the order
    /// the caller offers candidates in (`announcementDedupOrder`) decides who
    /// that is: a real feed item first because it is in `existing`, then an
    /// announcement, then the syllabus, so the announced date replaces the
    /// syllabus's. The completion of a sitting does not cross a reschedule
    /// (`completionFollows`).
    ///
    /// **An undated feed exam does not hide a dated twin.** A Canvas "Midterm 1"
    /// with no due date (common for exams graded by hand) used to win outright,
    /// and the card read "no date" while the syllabus knew the day. When every
    /// twin a dated exam candidate has is an undated real item of the same
    /// sitting, the candidate stays and those items are `displaced`: the
    /// caller drops them from the dashboard instead of copying a date onto a
    /// feed row, which would be a fact the feed never said. Any dated feed twin
    /// still wins, as before.
    static func resolvingAnnouncementDuplicates(
        _ candidates: [Assignment],
        against existing: [Assignment]
    ) -> (survivors: [Assignment], absorbed: [AnnouncementTwin], displaced: [AnnouncementTwin]) {
        // The comparison pool, bucketed by course identity. A candidate can
        // only be the twin of an item of its own class (the first test of the
        // old all-pairs filter was `announcementCoursesMatch`, an equality of
        // identities), so each candidate scans its own class's bucket and not
        // every item the student has, and each course string is parsed once
        // (`CourseCode.parse` per pair was the cost). Order inside a bucket is
        // the old pool's order, so `twins.first` is the same twin as before.
        var courseIdentities = AnnouncementCourseIdentities()
        var poolByIdentity: [String: [Assignment]] = [:]
        for item in existing {
            poolByIdentity[courseIdentities.identity(of: item.course), default: []].append(item)
        }
        var survivors: [Assignment] = []
        var absorbed: [AnnouncementTwin] = []
        var displaced: [AnnouncementTwin] = []
        // Identities are read once per row, not once per pair: the pool is
        // every item the student has and most candidates are not exams.
        //
        // An announcement-derived row counts as an exam here only when its
        // title leads with one (`ExamDetection.leadingExamIdentity`). Every
        // candidate is announcement-derived, and "Bring a calculator to the
        // exam" names an exam without being one: matched by identity it would
        // be absorbed into the exam card, or worse, absorb the syllabus's
        // midterm and leave a calculator reminder where the midterm was. A feed
        // item's title is the name of a Canvas object, so any exam in it is its
        // exam.
        var identities: [String: ExamIdentity?] = [:]
        func examIdentity(of item: Assignment) -> ExamIdentity? {
            if let known = identities[item.id] { return known }
            let identity = item.source == .canvasAnnouncement
                ? ExamDetection.leadingExamIdentity(title: item.title, course: item.course)
                : ExamDetection.examIdentity(title: item.title, course: item.course)
            identities[item.id] = .some(identity)
            return identity
        }
        for candidate in candidates {
            let candidateIdentity = courseIdentities.identity(of: candidate.course)
            let candidateExam = examIdentity(of: candidate)
            func sameSitting(_ other: Assignment) -> Bool {
                guard let candidateExam, let otherExam = examIdentity(of: other) else { return false }
                return ExamDetection.isSameSitting(
                    candidateExam, due: candidate.dueAt, otherExam, due: other.dueAt
                )
            }
            let twins = (poolByIdentity[candidateIdentity] ?? []).filter { other in
                if sameSitting(other) { return true }
                let otherIsAnnouncement = other.source == .canvasAnnouncement
                if otherIsAnnouncement,
                   !announcementDatesCompatible(candidate.dueAt, other.dueAt) { return false }
                if AssignmentDeduplicator.isLikelyAnnouncementDuplicate(
                    announcementTitle: candidate.title,
                    announcementDue: candidate.dueAt,
                    existingTitle: other.title,
                    existingDue: other.dueAt
                ) { return true }
                guard otherIsAnnouncement else { return false }
                return AssignmentDeduplicator.isLikelyAnnouncementDuplicate(
                    announcementTitle: other.title,
                    announcementDue: other.dueAt,
                    existingTitle: candidate.title,
                    existingDue: candidate.dueAt
                )
            }
            guard let twin = twins.first else {
                survivors.append(candidate)
                poolByIdentity[candidateIdentity, default: []].append(candidate)
                continue
            }
            let displaceable: (Assignment) -> Bool = { item in
                item.dueAt == nil
                    && [Assignment.Source.canvas, .canvasModules, .gradescope].contains(item.source)
                    && sameSitting(item)
            }
            if candidate.dueAt != nil, candidateExam != nil, twins.allSatisfy(displaceable) {
                for item in twins {
                    displaced.append(AnnouncementTwin(
                        hiddenID: item.id, survivorID: candidate.id,
                        hiddenDue: item.dueAt, survivorDue: candidate.dueAt
                    ))
                }
                // Every twin is in the candidate's own bucket (that is how it
                // became a twin), so that is the only place to remove from.
                let gone = Set(twins.map(\.id))
                poolByIdentity[candidateIdentity]?.removeAll { gone.contains($0.id) }
                survivors.append(candidate)
                poolByIdentity[candidateIdentity, default: []].append(candidate)
            } else {
                absorbed.append(AnnouncementTwin(
                    hiddenID: candidate.id, survivorID: twin.id,
                    hiddenDue: candidate.dueAt, survivorDue: twin.dueAt
                ))
            }
        }
        return (survivors, absorbed, displaced)
    }

    /// Whether two dates could be one task's: either is missing, or they are
    /// within `AssignmentDeduplicator.similarTitleDueDateTolerance`.
    nonisolated static func announcementDatesCompatible(_ lhs: Date?, _ rhs: Date?) -> Bool {
        guard let lhs, let rhs else { return true }
        return abs(lhs.timeIntervalSince(rhs)) <= AssignmentDeduplicator.similarTitleDueDateTolerance
    }

    /// Each find (a row out of `announcementItems`) paired with the real item
    /// that is the same task, for the finds that have one. This is the match
    /// `rebuildDashboardItems` has always used to carry a tick from a find onto
    /// its real twin, lifted out so the megaphone's found list can ask the very
    /// same question (`announcementFindsWithFinishedTwin`): two copies of the
    /// rule would drift, and the sheet would call something a twin that the
    /// dashboard does not, or the other way round.
    ///
    /// A twin is the first item of the find's own class (compared by course
    /// identity, `announcementCourseIdentity`, in the order `realItems` came)
    /// that `AssignmentDeduplicator.isLikelyAnnouncementDuplicate` accepts,
    /// and only if that item's date is compatible with the find's
    /// (`announcementDatesCompatible`). The date test is applied to the first
    /// title match and not folded into the search: asking "first item that
    /// matches by title *and* date" would let a find skip past its true twin
    /// to a later, same-titled item in another week and hand the tick to the
    /// wrong one. Pairs come out in `finds` order.
    ///
    /// Real items are bucketed by course identity once, each distinct course
    /// string parsed once, so a find scans its own class and not all of them.
    nonisolated static func announcementRealTwins(
        of finds: [Assignment],
        among realItems: [Assignment]
    ) -> [(find: Assignment, real: Assignment)] {
        var identities: [String: String] = [:]
        func identity(of raw: String) -> String {
            if let known = identities[raw] { return known }
            let made = announcementCourseIdentity(raw)
            identities[raw] = made
            return made
        }
        var realByIdentity: [String: [Assignment]] = [:]
        for item in realItems {
            realByIdentity[identity(of: item.course), default: []].append(item)
        }
        var twins: [(find: Assignment, real: Assignment)] = []
        for find in finds {
            let sameClass = realByIdentity[identity(of: find.course)] ?? []
            if let real = sameClass.first(where: { other in
                AssignmentDeduplicator.isLikelyAnnouncementDuplicate(
                    announcementTitle: find.title,
                    announcementDue: find.dueAt,
                    existingTitle: other.title,
                    existingDue: other.dueAt
                )
            }), announcementDatesCompatible(find.dueAt, real.dueAt) {
                twins.append((find, real))
            }
        }
        return twins
    }

    /// The ids of the finds whose real twin (`announcementRealTwins`) is
    /// finished by `isFinished`, which the app passes as `isCompleted(_:)`:
    /// done, turned in or submitted, resolved against Grade Watcher, or filed
    /// as nothing to submit. The megaphone leaves these out of its found list.
    ///
    /// The student turned in "Worksheet 6-7" on Canvas; the announcement that
    /// said "combined worksheet 6-7 is due Friday" is the same piece of work,
    /// and listing it as found would keep a finished task in front of them.
    /// Completion already flows from a find onto its real twin (the tick the
    /// student gives the find is carried forward), but never back, which is
    /// why the real assignment's submission never reached the find.
    ///
    /// This is display only. Nothing is written onto the find or the ledger,
    /// so if the twin is later un-finished or leaves the feed, the find comes
    /// back on the next rebuild. The wrong fix is to copy the twin's
    /// completion onto the find (`carryCompletion` the other way): a
    /// completion is the one fact in the ledger that cannot be re-derived, and
    /// writing it on the strength of a title heuristic could mark work done
    /// that the student never did.
    nonisolated static func announcementFindsWithFinishedTwin(
        _ finds: [Assignment],
        among realItems: [Assignment],
        isFinished: (Assignment) -> Bool
    ) -> Set<String> {
        Set(
            announcementRealTwins(of: finds, among: realItems)
                .filter { isFinished($0.real) }
                .map { $0.find.id }
        )
    }

    /// Whether a tick on `hidden` may follow onto `survivor`: only when the two
    /// are the same task on the same day (`announcementDatesCompatible`). Two
    /// rows can be one card without being one piece of work: a rescheduled
    /// exam is one sitting on the dashboard, and "I did the Oct 6 one" says
    /// nothing about the Oct 30 one. Carrying across the gap would mark a
    /// future sitting done on the strength of the student's tick on the old
    /// date, and a completion is the one fact in the ledger that cannot be
    /// re-derived from anything. Undated on either side is compatible: a tick
    /// on a task that never had a date is about the task.
    nonisolated static func completionFollows(from hidden: AnnouncementTwin) -> Bool {
        announcementDatesCompatible(hidden.hiddenDue, hidden.survivorDue)
    }

    /// The order announcement candidates are offered to
    /// `resolvingAnnouncementDuplicates`, so that when two of them are the same
    /// task the same one survives on every rebuild. The first in the list wins,
    /// and `announcementItems` comes out of the ledger in no particular order,
    /// so without this the card the student sees (and ticks off) could be the
    /// Canvas copy on one rebuild and the Ed copy on the next.
    ///
    /// Dated before undated (an announcement that names the day is worth more
    /// than a twin that does not), then the syllabus after every announcement,
    /// then Canvas before Ed (the post the class has always had, and the one
    /// whose link opens Canvas), then by id.
    ///
    /// The syllabus comes after the announcements because an announcement is
    /// newer and is where a reschedule is announced, so when both name the same
    /// exam the announcement's date is the one the class sees. It comes after
    /// *dating*, not before it, so an announcement that names the exam without
    /// a day ("the midterm will be in class") cannot hide the syllabus row that
    /// has one: it is the undated twin that goes, as for any other pair.
    ///
    /// `hidden` is the ids the dashboard keeps off the dashboard
    /// (`isHiddenAnnouncementTask`: past, aged out, or a same-day reminder),
    /// and they go last of all. Hiding is decided after the duplicate check,
    /// so without this a hidden twin could be the survivor and take a live
    /// copy of the same task off the dashboard with it. A live twin that
    /// outlives a hidden one is the card the student can still act on.
    nonisolated static func announcementDedupOrder(
        _ items: [Assignment], hidden: Set<String> = []
    ) -> [Assignment] {
        items.sorted { lhs, rhs in
            let lhsHidden = hidden.contains(lhs.id)
            let rhsHidden = hidden.contains(rhs.id)
            if lhsHidden != rhsHidden { return !lhsHidden }
            let lhsDated = lhs.dueAt != nil
            let rhsDated = rhs.dueAt != nil
            if lhsDated != rhsDated { return lhsDated }
            let lhsSyllabus = lhs.announcementOrigin == .syllabus
            let rhsSyllabus = rhs.announcementOrigin == .syllabus
            if lhsSyllabus != rhsSyllabus { return !lhsSyllabus }
            let lhsEd = lhs.announcementOrigin == .ed
            let rhsEd = rhs.announcementOrigin == .ed
            if lhsEd != rhsEd { return !lhsEd }
            return lhs.id < rhs.id
        }
    }

    /// A memo of `announcementCourseIdentity` for one pass over many items.
    /// Parsing a course descriptor is the expensive part of comparing two
    /// items' classes, and a rebuild compares every announcement row with
    /// every item the student has, so a pass reads each distinct course string
    /// once and then looks identities up. Same results as calling
    /// `announcementCourseIdentity` directly; made per pass, never kept.
    @MainActor
    struct AnnouncementCourseIdentities {
        private var known: [String: String] = [:]

        mutating func identity(of raw: String) -> String {
            if let hit = known[raw] { return hit }
            let made = AppState.announcementCourseIdentity(raw)
            known[raw] = made
            return made
        }
    }

    /// Announcement rows can be keyed by a raw Canvas descriptor while the
    /// ICS assignment beside them already carries the cleaned course code.
    /// CourseCode is the app's identity boundary, so de-duplication must use
    /// that same canonical form rather than requiring byte-identical labels.
    /// The fallback behavior remains conservative: unparseable labels only
    /// match when their trimmed text matches case-insensitively.
    static func announcementCoursesMatch(_ lhs: String, _ rhs: String) -> Bool {
        announcementCourseIdentity(lhs) == announcementCourseIdentity(rhs)
    }

    /// Course preference/dedup identity. Penn descriptors sometimes spell the
    /// same catalog number with or without leading zeroes (`PHYS 0151` vs
    /// `PHYS 151`). Department stays in the key, so different subjects never
    /// collide merely because their numbers match.
    ///
    /// `nonisolated` because it is a pure string rule that the twin matcher
    /// (`announcementRealTwins`) call from their own `nonisolated` helpers,
    /// which tests call directly; `AppState` is `@MainActor`, and Swift 6
    /// enforces that at run time (see CLAUDE.md, the `decidedText` trap).
    nonisolated static func announcementCourseIdentity(_ raw: String) -> String {
        let parsed = CourseCode.parse(raw).code
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        let parts = parsed.split(separator: " ")
        guard parts.count == 2,
              parts[0].allSatisfy({ $0.isLetter }),
              let number = Int(parts[1])
        else { return parsed }
        return "\(parts[0]) \(number)"
    }

    private func announcementAssignmentsOnDashboard(for rawCourse: String) -> Bool {
        let identity = Self.announcementCourseIdentity(rawCourse)
        if let configuredKey = coursePreferences.configuredCourseKeys.first(where: {
            Self.announcementCourseIdentity($0) == identity
        }) {
            return coursePreferences.announcementAssignmentsOnDashboard(configuredKey)
        }
        return coursePreferences.announcementAssignmentsOnDashboard(CourseCode.parse(rawCourse).code)
    }

    enum AnnouncementDashboardPlacement: Equatable {
        case main
        case find
    }

    /// Whether a task found in an announcement is a card on the dashboard
    /// (`.main`) or listed only in the megaphone (`.find`).
    ///
    /// **Changed 2026-10-18 (owner's call): every task is a card.** Until then
    /// only owed work ("submit", "take the quiz") was `.main`, and preparation
    /// ("read chapter 4", "bring a calculator", a practice exam) was `.find`,
    /// on the reasoning that the dashboard is a debt list and not a transcript
    /// of everything a professor mentioned. The owner wants those tasks on the
    /// dashboard too, so the only thing left for `.find` is a row whose own
    /// wording reads as information ("grades posted"): the extractors discard a
    /// post like that before they run, and this is what still holds back the
    /// odd sentence that gets through. The kind of task no longer decides
    /// placement, so a preparation task that an older backend persisted as
    /// `.assignment` needs no repair here. Evaluated at rebuild time, so old
    /// ledger rows follow without being deleted or rewritten.
    ///
    /// Whether a *class* shows these cards at all is the separate, per-class
    /// "announcements on dashboard" switch, applied by the caller.
    ///
    /// An exam out of the syllabus is always a card: its title is the exam's
    /// name, written by the app and not by a professor, so there is no prose
    /// for the informational check to misread, and it is not a megaphone find
    /// (`announcementPageItems` leaves it out).
    static func announcementDashboardPlacement(for item: Assignment) -> AnnouncementDashboardPlacement {
        if item.announcementOrigin == .syllabus { return .main }
        return AnnouncementTaskClassifier.isInformational(item.title) ? .find : .main
    }

    /// The announcement rows worth keeping in memory: every row still in its
    /// post's window, plus the ones the student finished. A row whose post
    /// Canvas stopped returning (`syncAnnouncements`'s deletion check) is
    /// hidden, but a completion is the student's own record of what they did
    /// and stays visible in prev however the post fared.
    nonisolated static func announcementRowsToShow(
        _ rows: [Assignment],
        gone: Set<String>,
        completed: Set<String>
    ) -> [Assignment] {
        rows.filter { !gone.contains($0.id) || completed.contains($0.id) }
    }

    /// Re-reads `announcementItems` from the ledger, minus rows flagged gone
    /// that the student never finished.
    func reloadAnnouncementItems(from store: AssignmentStore) {
        announcementItems = Self.announcementRowsToShow(
            store.assignments(source: .canvasAnnouncement),
            gone: store.goneFromFeedIDs(source: .canvasAnnouncement),
            completed: completedAssignmentIDs
        )
    }

    /// What an announcement pass calls after it has written to the ledger:
    /// re-read the rows and rebuild the dashboard. The rebuild itself is
    /// private to this file, and the Ed pass lives in another.
    func applyAnnouncementLedgerChange() {
        if let store = assignmentStore { reloadAnnouncementItems(from: store) }
        rebuildDashboardItems()
    }

    /// Records announcement ids as read by an extractor (successfully, or with
    /// nothing found: both are a completed parse), so they are never sent
    /// again. One ratchet for Canvas ids (digits) and Ed document ids
    /// (`ed:…`): the two cannot collide, and sharing the set means every place
    /// that already clears it (the extraction repair, disconnecting Canvas)
    /// clears Ed's as well.
    func recordProcessedAnnouncementIDs(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        processedAnnouncementIDs.formUnion(ids)
        UserDefaults.lhf.set(Array(processedAnnouncementIDs), forKey: Self.processedAnnouncementIDsKey)
    }

    /// Which extractor reads one post: the test seam, the backend's AI assist,
    /// or the free on-device heuristic. Shared by the Canvas sync below and the
    /// Ed pass, so the toggle, the Penn gate and the on-device "could this
    /// carry a task" gate apply to both identically. Built per post, not per
    /// batch: the AI path pays for a post only when its own text could plausibly
    /// carry a task, which is a per-post question.
    func announcementExtractor(
        for announcement: CanvasAnnouncement,
        courseCode: String
    ) -> any AnnouncementAssignmentExtractor {
        if let announcementExtractorForTesting {
            return announcementExtractorForTesting(announcement)
        }
        if announcementAIEnabled,
           canvasInstallation.id == CanvasInstallation.penn.id,
           let client = BackendServices.client,
           HeuristicAnnouncementExtractor.mightContainTask(
               title: announcement.title, body: announcement.message
           ) {
            return BackendAnnouncementExtractor(client: client)
        }
        // `meetings` comes from the course catalog `SyncPlanner.applyCatalog`
        // folds into `courseKnowledge` (`AppState+CourseKnowledge.swift`) --
        // empty when this course has no synced catalog entry yet, which the
        // heuristic extractor's own default already tolerates.
        let meetings = courseKnowledge.catalogEntry(forCourseCode: courseCode)?.meetings ?? []
        return HeuristicAnnouncementExtractor(meetings: meetings)
    }

    /// The word a sync summary uses for the extractor `announcementExtractor`
    /// picked: "injected" (a test's), "backend" (the AI assist) or "heuristic"
    /// (on-device). Words only, for `lastAnnouncementSyncSummary` and
    /// `lastEdTaskSyncSummary`.
    nonisolated static func announcementExtractorLabel(
        _ extractor: any AnnouncementAssignmentExtractor,
        injected: Bool
    ) -> String {
        if injected { return "injected" }
        return extractor is HeuristicAnnouncementExtractor ? "heuristic" : "backend"
    }

    /// Fetches recent Canvas course announcements, extracts candidate tasks
    /// from them (heuristically, free, on-device by default — or through
    /// LHF's backend if the student turned on "ai assist"), dedupes
    /// against what's already on the dashboard, and upserts the survivors as
    /// `.canvasAnnouncement` ledger rows.
    ///
    /// Every guard below returns silently rather than setting `error` or
    /// `syncNotice` — this is a background nicety layered on top of syncs
    /// that already have their own user-facing error handling
    /// (`syncGradescope`, `sync()`, `refreshGradeWatcher`'s session-expiry
    /// path); a missed announcement fetch is not something worth interrupting
    /// the student over, and the sync-banner machinery exists for failures
    /// that ARE.
    ///
    /// **Two windows, one fetch.** The fetch asks Canvas for the last 60
    /// days (`AnnouncementLogStore.retention`) so the megaphone sheet can
    /// list every announcement (`recordFetchedAnnouncements`, before any
    /// gate below). Extraction is a different question and keeps its old
    /// answer: only announcements posted in the last 14 days
    /// (`announcementsEligibleForExtraction`) go on to the informational
    /// gate, the extractors and the AI assist, so widening the fetch sends
    /// nothing extra to the backend and creates no extra ledger row. The
    /// wrong version is widening the window and filtering nothing: every
    /// 15-to-60-day-old post would be extracted once, and on the AI path
    /// that is a bill and an upload nobody asked for.
    ///
    /// **Ed Discussion posts are not read here.** They have their own pass,
    /// `syncEdAnnouncementTasks` (`AppState+EdAnnouncementTasks.swift`), which
    /// shares this loop's extractor choice (`announcementExtractor`), its
    /// informational gate, its processed-id ratchet and its twin check
    /// (`droppingAnnouncementTwins`). For one day (2026-10-19) this loop read
    /// them too, as `CanvasAnnouncement`s with `ed:` ids; the two merged lines
    /// of work kept the pass, because it files the find under the Ed thread
    /// (`AnnouncementRecord.edFindSourceID`) and checks the class afresh after
    /// each network call. The retry cap, the quota stop and the back-off
    /// below are this loop's; the Ed pass has its own retry clock.
    func syncAnnouncements(now: Date = Date()) async {
        guard !isUsingFixtureData else { return noteAnnouncementSync("skipped: fixture", at: now) }
        guard let store = assignmentStore else { return noteAnnouncementSync("skipped: no store", at: now) }

        // A usable Canvas access token authenticates the
        // `CanvasAnnouncementsClient` fetch below on its own, so an empty
        // cookie array alone is no longer "nothing to sync with." A test
        // that supplies its own fetch needs neither.
        let cookies = announcementFetchForTesting == nil ? SessionCookieStore.load(service: .canvas) : []
        guard announcementFetchForTesting != nil || !cookies.isEmpty || hasCanvasCredentials else {
            return noteAnnouncementSync("skipped: no canvas session", at: now)
        }

        // id -> code, filtered to the courses the class picker has selected —
        // exactly `selectedCanvasCourseIDs()`'s existing contract (Grade
        // Watcher uses the same map for the same "never fetch a hidden
        // course" reason).
        let courseCodesByID = selectedCanvasCourseIDs()
        guard !courseCodesByID.isEmpty else { return noteAnnouncementSync("skipped: no selected courses", at: now) }

        // THE WINDOW MUST HAVE AN END. Canvas's announcements API defaults
        // `end_date` to 28 days after `start_date`, so a request that sends
        // only a start asks for "start through start + 28 days". At the old
        // 14-day look-back that ran past today and the default was invisible.
        // At 60 days it is "60 to 32 days ago": the log filled with nothing
        // newer than a month old, and, because extraction reads this same
        // fetch, the Announcement Watcher silently stopped seeing every
        // recent post. Found on a real phone: two records, 46 and 39 days
        // old, beside four newer ids already in `processedAnnouncementIDs`.
        // `since` alone is only correct for a start within 28 days; this one
        // is not, so `until` is always sent (`announcementFetchWindow`).
        // The wrong fix is shortening the look-back to 28 days: the list is
        // meant to reach back 60.
        let window = Self.announcementFetchWindow(now: now)
        let courseIDs = Array(courseCodesByID.keys)
        let fetched: [CanvasAnnouncement]
        do {
            if let announcementFetchForTesting {
                fetched = try await announcementFetchForTesting(courseIDs, window.since, window.until)
            } else {
                // Constructed locally, never stored on `self` —
                // `CanvasAnnouncementsClient` is deliberately not `Sendable`
                // (see its type doc comment), so an instance must not outlive
                // this single call.
                let client = CanvasAnnouncementsClient(
                    baseURL: canvasBaseURL,
                    cookies: cookies,
                    accessToken: canvasAccessTokenBearer
                )
                fetched = try await client.fetchAnnouncements(
                    courseIDs: courseIDs, since: window.since, until: window.until
                )
            }
        } catch {
            // Silent — see the method doc comment. A lapsed Canvas session
            // surfaces plenty loudly already through `refreshGradeWatcher`'s
            // and `refreshCanvasSessionExpiredState`'s own paths; this method
            // doesn't need to pile on. The log is left exactly as it was.
            // (It is recorded, though, in `lastAnnouncementSyncSummary`: the
            // error's kind only, never its text.)
            return noteAnnouncementSync("canvas fetch failed: \(Self.errorKindForSummary(error))", at: now)
        }

        // Before the early return below and before every gate: a fetch with
        // nothing new to extract still updates the list.
        recordFetchedAnnouncements(fetched, courseCodesByID: courseCodesByID, now: now)

        // Also before the early return below: whether a post has been
        // deleted has nothing to do with whether there is a new one to read.
        let presenceChanged = reconcileAnnouncementPresence(
            fetched: fetched, requestedCourseIDs: Set(courseIDs), window: window, store: store, now: now
        )

        let unprocessed = Self.announcementsEligibleForExtraction(fetched, now: now)
            .filter { !processedAnnouncementIDs.contains($0.id) }
        guard !unprocessed.isEmpty else {
            if presenceChanged { applyAnnouncementLedgerChange() }
            // Nothing to read for tasks, but posts read before the server
            // judged can still be waiting for a judgment (see
            // `AppState+RelevanceBackfill.swift`), from this same fetch.
            let backfill = await backfillRelevance(
                canvasRelevanceBackfillCandidates(
                    fetched: fetched, courseCodesByID: courseCodesByID, readThisRun: [], now: now
                ),
                now: now
            )
            return noteAnnouncementSync(
                "nothing new \u{00B7} canvas \(fetched.count)" + backfill.summary, at: now
            )
        }

        // THE QUOTA IS SHARED WITH ASK, so a persistent extractor failure must
        // not be retried at full volume forever. On 2026-10-19 every call
        // failed (a 429 after the daily cap, but a decoding bug or a dead
        // model does the same), each 15-minute sync re-sent the same 13
        // posts, and the student's chat quota was gone within the hour.
        // Three rules, all here: a run in which every backend extraction
        // failed backs the extractor off for an hour; an id that fails three
        // times is given up on; and a quota refusal stops the run without
        // counting against any announcement. The wrong fix is marking a
        // failed id processed at once: a network blip would then eat it.
        // (Ed Discussion posts are read by their own pass, which has its own
        // retry clock: `AppState+EdAnnouncementTasks.swift`.)
        let defaults = UserDefaults.lhf
        if let until = defaults.object(forKey: Self.announcementExtractionBackoffUntilKey) as? Double {
            if now.timeIntervalSince1970 < until {
                // The list and the deletion judgement above already ran.
                if presenceChanged { applyAnnouncementLedgerChange() }
                return noteAnnouncementSync(
                    "skipped: extraction backoff until \(Self.backoffClockStamp(Date(timeIntervalSince1970: until)))",
                    at: now
                )
            }
            defaults.removeObject(forKey: Self.announcementExtractionBackoffUntilKey)
        }
        var attempts = defaults.dictionary(forKey: Self.announcementExtractionAttemptsKey) as? [String: Int] ?? [:]

        var collected: [Assignment] = []
        var newlyProcessedIDs: [String] = []
        // The posts whose extraction produced rows, which are only "read" once
        // those rows are on disk. A post that found nothing, or was judged
        // informational, has nothing to lose and is recorded either way.
        var idsNeedingSave: Set<String> = []
        // Each post's relevance judgment, by read-state key, for the megaphone
        // sheet (`recordAnnouncementRelevance`).
        var relevanceByKey: [String: AnnouncementRelevance] = [:]
        var gaveUpCount = 0
        // Backend-or-injected extractions started and failed (not quota);
        // the heuristic cannot throw and is not counted. All-failed is what
        // starts the back-off.
        var attemptedExtractions = 0
        var failedExtractions = 0
        var quotaRefused = false
        // Only for `lastAnnouncementSyncSummary`: which extractors ran, and
        // how many failed (those announcements stay unprocessed).
        var extractorsUsed: Set<String> = []
        var extractorErrors = 0
        // The kind of the first extraction failure only (never free text), so
        // the summary can say why `errors N` is not zero.
        var firstExtractorError: String?

        for announcement in unprocessed {
            guard let courseCode = courseCodesByID[announcement.courseID] else {
                // Unmapped course: the id -> code map fills in as more syncs
                // land (a course discovered by `refreshCourseIntel` this
                // launch, a class the picker selects mid-session), so this
                // announcement is left OFF `processedAnnouncementIDs` and
                // gets a second chance on the next sync rather than being
                // permanently skipped for a mapping gap that may resolve
                // itself in minutes.
                continue
            }

            // A purely informational announcement ("the slides discussed
            // today have been posted") has nothing to extract regardless of
            // which backend would otherwise run — checked before either
            // backend is even constructed, so it costs nothing on the AI
            // path either. This is the fix for the bug that motivated this
            // whole gate: that exact sentence used to be filed as a graded
            // assignment due 11:59 PM and then shown OVERDUE. Still marked
            // processed: "read it, there was nothing to do" is a completed
            // parse, same as an extractor running and finding nothing.
            if HeuristicAnnouncementExtractor.isLikelyInformational(
                title: announcement.title, body: announcement.message
            ) {
                newlyProcessedIDs.append(announcement.id)
                // A post that only reports something done is news by
                // construction, with no server call to say so.
                relevanceByKey[AnnouncementReadState.recordKey(announcement.id)] = AnnouncementRelevance(kind: .news)
                continue
            }

            let sourceText = AnnouncementSourceText(
                announcementID: announcement.id,
                courseCode: courseCode,
                title: announcement.title,
                body: announcement.message,
                postedAt: announcement.postedAt
            )

            // Built per announcement, not once for the batch -- see
            // `announcementExtractor(for:courseCode:)`.
            let extractor = announcementExtractor(for: announcement, courseCode: courseCode)
            extractorsUsed.insert(
                Self.announcementExtractorLabel(extractor, injected: announcementExtractorForTesting != nil)
            )

            let extracted: [ExtractedAssignment]
            let countsTowardBackoff = !(extractor is HeuristicAnnouncementExtractor)
            if countsTowardBackoff { attemptedExtractions += 1 }
            do {
                let extraction = try await extractor.extractWithRelevance(from: sourceText, now: now)
                extracted = extraction.assignments
                if let relevance = extraction.relevance {
                    relevanceByKey[AnnouncementReadState.recordKey(announcement.id)] = relevance
                    // The first judgment ever seen turns on the Ed staff-post
                    // reads and the backfill (`ServerJudgesRelevance`).
                    serverJudgesRelevance.markSeen()
                }
            } catch {
                // A transient extraction failure (network blip on the AI
                // path, a rate limit) must not permanently eat this
                // announcement — leave it unprocessed so the next sync tries
                // again, the same reasoning as the unmapped-course branch
                // above.
                extractorErrors += 1
                if firstExtractorError == nil {
                    firstExtractorError = Self.extractorErrorKindForSummary(
                        error, decodingDetail: BackendDiagnostics.lastDecodingFailure
                    )
                }
                if let backendError = error as? BackendError, case .quotaExceeded = backendError {
                    // Not this announcement's fault, and every further call
                    // would be refused too: stop here, leave the rest
                    // unprocessed and their counters alone.
                    quotaRefused = true
                    break
                }
                if countsTowardBackoff { failedExtractions += 1 }
                let failures = (attempts[announcement.id] ?? 0) + 1
                if failures >= Self.announcementExtractionMaxAttempts {
                    // Dropped, no find; `processed` below counts it.
                    newlyProcessedIDs.append(announcement.id)
                    gaveUpCount += 1
                } else {
                    attempts[announcement.id] = failures
                }
                continue
            }

            // A task the Ed pass already filed for the same thing is not filed
            // again, whichever pass read its post first. Only Ed finds are in
            // the pool: Canvas posts are not compared with each other here
            // (the ledger keeps every Canvas extraction), and a syllabus exam
            // is excluded by the helper itself.
            let candidates = Self.droppingAnnouncementTwins(
                Self.announcementAssignments(from: extracted, announcement: announcement, courseCode: courseCode),
                against: announcementItems.filter { $0.announcementOrigin == .ed }
            )
            // Keep every extraction on the ledger. Duplicate suppression is a
            // dashboard presentation rule; the announcements page remains a
            // complete, inspectable inbox even when official coursework wins.
            collected.append(contentsOf: candidates)
            if !candidates.isEmpty { idsNeedingSave.insert(announcement.id) }
            // Marked processed even when extraction yielded zero results —
            // per the method's own doc comment on `processedAnnouncementIDs`,
            // "extracted, found nothing actionable" is a completed parse, not
            // a failure, and must not be retried forever.
            newlyProcessedIDs.append(announcement.id)
        }

        // Save first, then forget. "Read" is a ratchet: a recorded id is never
        // sent to an extractor again, so recording one whose rows were never
        // written loses the task for good. `upsert` used to swallow a failed
        // save, and the ids were recorded all the same (hardening plan
        // 2026-10-25, B5: DAT-07). Now the ids of posts that produced rows wait
        // for a save that landed, and are simply read again on the next sync
        // if it did not. The rows themselves stay in the context and show on
        // the dashboard meanwhile, and the next save that works writes them.
        if !collected.isEmpty, !store.upsert(collected).saved {
            newlyProcessedIDs.removeAll { idsNeedingSave.contains($0) }
        }
        recordProcessedAnnouncementIDs(newlyProcessedIDs)
        // Before the rebuild below, which ends in the badge: the sheet's list
        // reads these.
        recordAnnouncementRelevance(relevanceByKey)
        // A processed id (found, found nothing, informational, or given up
        // on) has no use for a counter.
        for id in newlyProcessedIDs { attempts.removeValue(forKey: id) }
        if attempts.isEmpty {
            defaults.removeObject(forKey: Self.announcementExtractionAttemptsKey)
        } else {
            defaults.set(attempts, forKey: Self.announcementExtractionAttemptsKey)
        }
        if !quotaRefused, attemptedExtractions > 0, failedExtractions == attemptedExtractions {
            defaults.set(
                now.addingTimeInterval(Self.announcementExtractionBackoff).timeIntervalSince1970,
                forKey: Self.announcementExtractionBackoffUntilKey
            )
        }
        if !collected.isEmpty || !newlyProcessedIDs.isEmpty || presenceChanged {
            applyAnnouncementLedgerChange()
        }
        // The judgment backfill, from this run's fetch: posts read before the
        // server judged. After the reads (they go first), skipping this run's
        // own, and not while the server is refusing or failing.
        let serverUsable = !quotaRefused && !(attemptedExtractions > 0 && failedExtractions == attemptedExtractions)
        let backfill = serverUsable
            ? await backfillRelevance(
                canvasRelevanceBackfillCandidates(
                    fetched: fetched, courseCodesByID: courseCodesByID,
                    readThisRun: Set(newlyProcessedIDs), now: now
                ),
                now: now
            )
            : RelevanceBackfillOutcome()
        let used = extractorsUsed.isEmpty ? "none" : extractorsUsed.sorted().joined(separator: "+")
        noteAnnouncementSync(
            "extractor \(used) \u{00B7} ok \u{00B7} canvas \(fetched.count)"
                + " \u{00B7} eligible \(unprocessed.count) \u{00B7} finds \(collected.count)"
                + " \u{00B7} errors \(extractorErrors) \u{00B7} processed \(newlyProcessedIDs.count)"
                + (firstExtractorError.map { " \u{00B7} first error: \($0)" } ?? "")
                + (gaveUpCount > 0 ? " \u{00B7} gave up \(gaveUpCount)" : "")
                + backfill.summary,
            at: now
        )
    }

    /// `HH:mm` in the zone given, for the back-off line of the summary.
    nonisolated static func backoffClockStamp(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// Records what the last `syncAnnouncements` did (see
    /// `lastAnnouncementSyncSummary`): the time, then `detail`, which the
    /// caller builds from counts and fixed words only.
    private func noteAnnouncementSync(_ detail: String, at now: Date) {
        let summary = "\(Self.diagnosticStamp(now)) \u{00B7} \(detail)"
        lastAnnouncementSyncSummary = summary
        UserDefaults.lhf.set(summary, forKey: Self.lastAnnouncementSyncSummaryKey)
    }

    /// Hides the cards of a Canvas post Canvas has stopped returning, and
    /// brings them back if it returns. True when any row changed.
    ///
    /// **What counts as deleted.** The fetch is a window (`window`), not a
    /// census, so a post missing from it proves nothing by itself: it may be
    /// older than the window, or the response may be partial. A post counts as
    /// missing only when the log remembers it (`announcementLogRecords`, which
    /// holds the posted date) and that date lies inside the window we asked
    /// for, a day clear of its start to cover clock skew at the edge, for a
    /// class this fetch covered. A post the log never saw, or saw without a
    /// date, is never judged.
    ///
    /// **An empty fetch judges nothing**, the same refusal `reconcile` makes
    /// for a source that suddenly returns no items: a response with no
    /// announcements at all is far likelier a blip or a lapsed session than
    /// every post in every class being deleted at once. (A failed fetch never
    /// reaches here: `syncAnnouncements` returns on a throw.)
    ///
    /// **A class that returned nothing is not judged, and one miss is not
    /// deletion.** The fetch is paged (`CanvasAnnouncementsClient` stops at 50
    /// pages and refuses a `Link` header that leaves the host), and a response
    /// that is cut short looks exactly like a response with some posts deleted.
    /// So a class's posts are judged only if this very fetch returned at least
    /// one post for that class, and a post must be missing from two judged
    /// fetches in a row before its rows are flagged
    /// (`advanceAnnouncementMisses`; the counts are in `UserDefaults.lhf`, keyed
    /// by post id, and a post seen again starts over). It is a cheap guard, not
    /// proof: a fetch that is truncated the same way every time would still be
    /// believed on its second run, which is why the flag is reversible.
    ///
    /// **Flagged, never deleted.** The rows get `isGoneFromFeed` through
    /// `AssignmentStore.markGoneFromFeed`; their completions are untouched, and
    /// a row the student finished stays visible in prev
    /// (`announcementRowsToShow`). A post that comes back is restored. That
    /// sentence was only a comment until 2026-10-18: `AssignmentStore.isAgedOut`
    /// deleted every unfinished flagged row 14 days after its date, through
    /// `reconcile`'s prune on each Canvas sync, and `markPresentInFeed` cannot
    /// restore a row that is gone. Announcement rows are now exempt from aging
    /// by name (CLAUDE.md, Traps).
    ///
    /// The log is the evidence, so this does nothing while the log is off (the
    /// test-runner default) or cleared. Ed posts are never judged here: see
    /// `AppState+EdAnnouncementTasks.swift`.
    private func reconcileAnnouncementPresence(
        fetched: [CanvasAnnouncement],
        requestedCourseIDs: Set<String>,
        window: (since: Date, until: Date),
        store: AssignmentStore,
        now: Date
    ) -> Bool {
        guard let presence = Self.announcementPresence(
            fetched: fetched,
            requestedCourseIDs: requestedCourseIDs,
            known: announcementLogRecords,
            window: window
        ) else { return false }

        let defaults = UserDefaults.lhf
        let advanced = Self.advanceAnnouncementMisses(
            counts: defaults.dictionary(forKey: Self.announcementMissCountsKey) as? [String: Int] ?? [:],
            missing: presence.missing
        )
        if advanced.counts.isEmpty {
            defaults.removeObject(forKey: Self.announcementMissCountsKey)
        } else {
            defaults.set(advanced.counts, forKey: Self.announcementMissCountsKey)
        }

        let rows = store.assignments(source: .canvasAnnouncement)
        let alreadyGone = store.goneFromFeedIDs(source: .canvasAnnouncement)
        var toHide: Set<String> = []
        var toRestore: Set<String> = []
        for row in rows {
            guard let announcementID = AnnouncementRecord.announcementID(fromFindSourceID: row.sourceID) else {
                continue
            }
            if advanced.confirmed.contains(announcementID) {
                toHide.insert(row.id)
            } else if presence.returned.contains(announcementID), alreadyGone.contains(row.id) {
                toRestore.insert(row.id)
            }
        }
        let hidden = store.markGoneFromFeed(ids: toHide)
        let restored = store.markPresentInFeed(ids: toRestore, now: now)
        return hidden + restored > 0
    }

    /// How many judged fetches in a row a post must be missing from before its
    /// rows are flagged gone.
    nonisolated static let announcementMissesToFlag = 2
    private static let announcementMissCountsKey = "announcementMissCountsV1"

    /// The pure half of the two-miss rule. `counts` is what was saved after the
    /// previous judged fetch (post id -> consecutive misses) and `missing` is
    /// what this one proved missing. Returns the counts to save and the posts
    /// that have now been missing `announcementMissesToFlag` times.
    ///
    /// Only posts missing *now* keep a count: anything else (seen again, or no
    /// longer judged because it drifted out of the window) starts over, so the
    /// misses really are consecutive, and the saved dictionary cannot grow
    /// past the posts currently in doubt.
    nonisolated static func advanceAnnouncementMisses(
        counts: [String: Int],
        missing: Set<String>
    ) -> (counts: [String: Int], confirmed: Set<String>) {
        var next: [String: Int] = [:]
        for id in missing { next[id] = (counts[id] ?? 0) + 1 }
        let confirmed = Set(next.filter { $0.value >= announcementMissesToFlag }.map(\.key))
        return (next, confirmed)
    }

    /// The pure half of `reconcileAnnouncementPresence`: which known Canvas
    /// posts a fetch proves missing, and which it returned. Nil when the
    /// fetch is empty (nothing can be judged from it).
    ///
    /// A class is judged only if the fetch returned at least one of its posts.
    /// `requestedCourseIDs` says which classes were *asked for*, which is not
    /// the same thing: a class whose pages were cut off, or whose request was
    /// refused halfway, was asked for and returned nothing, and "returned
    /// nothing" is the signature of a failure at least as often as of every
    /// post in a class being deleted at once. (The cost: a class whose last
    /// post is deleted keeps its cards until another post appears. That is the
    /// cheaper mistake.)
    nonisolated static func announcementPresence(
        fetched: [CanvasAnnouncement],
        requestedCourseIDs: Set<String>,
        known: [AnnouncementRecord],
        window: (since: Date, until: Date)
    ) -> (missing: Set<String>, returned: Set<String>)? {
        guard !fetched.isEmpty else { return nil }
        let returned = Set(fetched.map(\.id))
        let judgedCourseIDs = Set(fetched.map(\.courseID)).intersection(requestedCourseIDs)
        let earliest = window.since.addingTimeInterval(24 * 60 * 60)
        let missing = known.filter { record in
            guard !record.isEd,
                  judgedCourseIDs.contains(record.courseID),
                  !returned.contains(record.id),
                  let posted = record.postedAt
            else { return false }
            return posted >= earliest && posted <= window.until
        }
        return (Set(missing.map(\.id)), returned)
    }

    /// Folds the enrolled-course list into `canvasCourseIDsByCode` — the map
    /// `selectedCanvasCourseIDs()` reads for Grade Watcher — so a course
    /// with zero feed items (readings-only, or genuinely silent) becomes
    /// watchable at all; today it's invisible to Grade Watcher because
    /// nothing else ever discovers it (docs/READINGS_COURSES_PLAN.md "Hard
    /// requirement — Grade Watcher independence"). Only ADDS: an id already
    /// resolved from a feed item's URL (`updateCanvasCourseIDCache`) is a
    /// stronger source and is never overwritten by this name-parsed one.
    private func mergeEnrolledCoursesIntoCourseIDCache() {
        let byCode = canvasCourseIDsByCode
        var additions: [String: String] = [:]
        for course in enrolledCanvasCourses {
            let key = Self.courseKey(forEnrolled: course)
            // Skip only the degenerate case: an unparseable AND empty raw
            // name, which would otherwise insert a useless "" key. The
            // `byCode[key] == nil` guard keeps this pass add-only: an id
            // already resolved from a feed item's URL is a stronger source
            // and is never overwritten by this name-parsed one.
            guard !key.isEmpty, byCode[key] == nil, additions[key] == nil else { continue }
            additions[key] = course.id
        }
        guard !additions.isEmpty else { return }
        coursePreferences.mergeCanvasCourseIDs(additions)
    }

    /// The same course-key derivation `CourseProfileEngine` uses internally
    /// (parse the enrolled display name; fall back to the raw name when it
    /// doesn't parse), duplicated here because the engine's version is
    /// private — this is the join key between an enrolled course and its
    /// feed items' already-clean `course` field.
    private static func courseKey(forEnrolled course: CanvasCourseDiscoveryParser.Course) -> String {
        let parsed = CourseCode.parse(course.name).code
        return parsed == unknownCourse ? course.name : parsed
    }

    /// True when `course`'s parsed term (from the `YYYYTT` suffix Canvas
    /// embeds in its display name, via `CourseCode.parse`) is absent, or not
    /// strictly before `now`'s term. Internal (not private) and pure so it's
    /// directly testable — see `CurrentEnrollmentTests.swift` — without a
    /// live Canvas session. A course with NO parseable term passes through
    /// unfiltered: the HTML-section filter (`currentEnrollmentLinks`)
    /// already vouched for it, and a term-less course is better shown than
    /// wrongly hidden.
    static func isEnrolledCourseCurrent(_ course: CanvasCourseDiscoveryParser.Course, now: Date = Date()) -> Bool {
        guard let term = CourseCode.parse(course.name).term else { return true }
        return term >= Term(date: now)
    }

    /// Removes `canvasCourseIDsByCode` entries that can only be leftovers
    /// from the earlier over-inclusive `/courses` scrape (the bug
    /// `currentEnrollmentLinks` fixes): a course code that (1) isn't among
    /// this refresh's current enrolled courses, (2) has zero items in this
    /// launch's Canvas feed, and (3) has zero items in Gradescope. Such an
    /// entry has nothing to display and nothing for Grade Watcher to
    /// watch — it can only be dead weight, so it's safe to drop. This isn't
    /// permanent: a course that becomes real again re-enters through either
    /// a fresh discovery pass or its own feed items
    /// (`updateCanvasCourseIDCache`). Deliberately leaves `deletedCourseKeys`
    /// and hidden/selection state untouched — this only prunes the id
    /// lookup table, never a user's own choices.
    func pruneStaleCourseIDCacheEntries(currentEnrolledKeys: Set<String>) {
        let feedCourseKeys = Set(canvasItems.map(\.course))
        let gradescopeCourseKeys = Set(gradescopeItems.map(\.course))

        let byCode = canvasCourseIDsByCode
        let staleKeys = byCode.keys.filter { key in
            !currentEnrolledKeys.contains(key)
                && !feedCourseKeys.contains(key)
                && !gradescopeCourseKeys.contains(key)
        }
        guard !staleKeys.isEmpty else { return }

        for key in staleKeys { coursePreferences.setCanvasCourseID(key, nil) }
    }

    /// Reads the student's own sections from Canvas and keeps, for each
    /// enrolled site, the one section number they settle
    /// (`CanvasOwnSections.sectionNumber`). A failed read changes nothing,
    /// so a flaky request never forgets a number already known; a
    /// successful one replaces the map, so a section change is followed.
    /// Only sites in `enrolledCanvasCourses` are kept, keyed by the code
    /// that site parses to, so the map never holds a site the app does not
    /// list.
    func refreshCanvasOwnSections(cookies: [HTTPCookie]) async {
        guard !isUsingFixtureData, !cookies.isEmpty,
              let courses = await CanvasOwnSections.fetch(baseURL: canvasBaseURL, cookies: cookies)
        else { return }
        var byID: [String: String] = [:]
        for course in courses {
            guard let enrolled = enrolledCanvasCourses.first(where: { $0.id == course.courseID }) else { continue }
            let code = CourseCode.parse(enrolled.name).code
            if let number = CanvasOwnSections.sectionNumber(courseCode: code, sectionNames: course.sectionNames) {
                byID[course.courseID] = number
            }
        }
        canvasOwnSectionByCourseID = byID
        UserDefaults.lhf.set(byID, forKey: Self.canvasOwnSectionsKey)
    }

    private func persistEnrolledCanvasCourses() {
        // First wins if Canvas lists a course id twice; a duplicate key must not trap on the way to disk.
        let byID = Dictionary(enrolledCanvasCourses.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        UserDefaults.lhf.set(byID, forKey: Self.enrolledCanvasCoursesKey)
    }

    /// Recomputes every course's profile from current feed items, the
    /// cached enrolled-course list, and this launch's probes. Call after
    /// anything that could change any of those three inputs — a successful
    /// `sync()`, or `refreshCourseIntel`. Used to also queue a one-ask
    /// consent popup here; that popup was removed 2026-08-27
    /// (docs/decisions.md), so this is now purely a recompute.
    private func recomputeCourseProfiles() {
        // Deliberately `canvasItems`, never `canvasItems + moduleReadingItems`:
        // silence is a property of the ICS FEED (does this course publish
        // anything on the calendar at all?), and `moduleReadingItems` is
        // itself the OUTCOME of probing a course this engine already called
        // silent. Folding imported readings back in here would make an
        // opted-in silent course look `.normal` on the very next refresh and
        // silently stop managing it as silent.
        courseProfileReports = CourseProfileEngine.reports(
            feedItems: canvasItems,
            enrolledCourses: enrolledCanvasCourses,
            probes: courseProbes
        )
        logCourseIntelDiagnostics()
    }

    /// Whether `course`'s readings/events currently show on the dashboard.
    /// True by default — only an explicit `.exclude` decision hides them
    /// (see `includesAsOptedInContent` for why the default flipped).
    func courseContentIncluded(_ course: String) -> Bool {
        courseContentDecisions[course]?.choice != .exclude
    }

    /// Settings surface ("Courses & content"): sets or overwrites the
    /// decision for `course` directly. This is now the ONLY way a decision
    /// gets recorded — the one-ask popup that used to record a decision from
    /// a nudge answer was removed 2026-08-27 (docs/decisions.md). Uses the
    /// current profile report's fingerprint when one is on file for this
    /// course, so a later profile-class change is still measured against a
    /// real fingerprint; falls back to "manual" when this course has no
    /// computed report yet (e.g. set before the first sync this launch).
    func setCourseContentIncluded(_ course: String, _ include: Bool) {
        let fingerprint = courseProfileReports.first { $0.courseKey == course }?.fingerprint ?? "manual"
        setCourseContentDecision(courseKey: course, choice: include ? .include : .exclude, fingerprint: fingerprint)
        rebuildDashboardItems()
        // Import right away rather than waiting for the next launch's probe
        // loop to notice this decision — see `importReadingsIfNeeded`'s doc
        // comment for the field evidence this fixes.
        if include { importReadingsIfNeeded(for: course) }
    }

    private func setCourseContentDecision(courseKey: String, choice: CourseContentDecision.Choice, fingerprint: String) {
        courseContentDecisions[courseKey] = CourseContentDecision(
            choice: choice,
            fingerprint: fingerprint,
            decidedAt: Date()
        )
        CourseContentDecisionStore.save(courseContentDecisions)
        if cloudSyncEnabled { cloudPrefsMirror.push(key: "courseContentDecisionsV1") }
    }

    // MARK: - Diagnostics (course intel)
    //
    // There is no telemetry in this app by design — everything is on-device.
    // These two surfaces (the copyable `DiagnosticsReport` and the console
    // log below) are the ONLY debug channels for a puzzling on-device course
    // profile, so they're read-only projections of state this file already
    // holds, not a new source of truth.
    //
    // Privacy budget, same as `DiagnosticsReport`'s: course codes, profile
    // shapes, counts, item kinds, and dates are fine. NEVER an assignment or
    // reading title, a URL, or a token/cookie value — nothing here ever
    // touches `Assignment.title` or `Assignment.url`.

    /// One line per course's computed profile, one line per course's feed-kind
    /// histogram (built from `canvasItems` alone — titles never enter this
    /// computation), and a final summary line. Consumed verbatim by
    /// `DiagnosticsReport` and mirrored to the console log by
    /// `recomputeCourseProfiles()`.
    var courseIntelDiagnosticLines: [String] {
        var lines: [String] = []

        for report in courseProfileReports {
            lines.append(
                "\(report.courseKey): \(Self.courseProfileDescription(report.profile)) fingerprint=\(report.fingerprint) id=\(report.canvasCourseID ?? "-")"
            )
        }

        var tallies: [String: CourseFeedKindTally] = [:]
        for item in canvasItems {
            var tally = tallies[item.course] ?? CourseFeedKindTally()
            switch item.kind {
            case .assignment: tally.assignment += 1
            case .quiz: tally.quiz += 1
            case .event: tally.event += 1
            case .discussion, .other: tally.other += 1
            }
            if item.dueAt == nil { tally.undated += 1 }
            tallies[item.course] = tally
        }
        for course in tallies.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            let t = tallies[course]!
            lines.append(
                "\(course): feed kinds assignment=\(t.assignment) quiz=\(t.quiz) event=\(t.event) other=\(t.other), undated=\(t.undated)"
            )
        }

        // One line per recorded decision, sorted for stable output — same
        // privacy budget as everything else here: the course key, the
        // include/exclude choice, and the stored fingerprint (a shape+count
        // summary, never a title) are all that's shown, e.g.
        // "decision LGST 1010: include (silent:55)".
        for key in courseContentDecisions.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            let decision = courseContentDecisions[key]!
            let choiceText = decision.choice == .include ? "include" : "exclude"
            lines.append("decision \(key): \(choiceText) (\(decision.fingerprint))")
        }

        // Import-path visibility (2026-08-23): a device kept reporting
        // "toggled include, nothing appeared" and every guard on the import
        // path fails SILENTLY by design — so the path now confesses here.
        // Same privacy budget: keys, counts, and error codes only.
        let datedModuleRows = moduleReadingItems.filter { $0.dueAt != nil }.count
        lines.append("module rows held=\(moduleReadingItems.count) dated=\(datedModuleRows)")
        let moduleInBuckets = (assignments + laterAssignments).filter { $0.source == .canvasModules }.count
        lines.append(
            "buckets near=\(assignments.count) later=\(laterAssignments.count) assessments=\(assessments.count) moduleRowsShown=\(moduleInBuckets)"
        )
        for entry in moduleImportLog {
            lines.append("import \(entry)")
        }
        lines.append(
            "enrolled=\(enrolledCanvasCourses.count) probed=\(courseProbes.count) decisions=\(courseContentDecisions.count)"
        )
        return lines
    }

    /// One line per selected course's most recent grades-fetch outcome, then
    /// one line per overdue, uncompleted Canvas assignment currently on the
    /// dashboard, showing how (or whether) its Canvas assignment id resolved
    /// and what Grade Watcher last observed for it.
    ///
    /// This exists to tell apart three otherwise-indistinguishable silent
    /// failure modes reported from real devices — a File-Upload assignment
    /// Canvas shows as "Submitted" that still sits in OVERDUE on the
    /// dashboard for one course while auto-detection works fine for another:
    /// (a) that course's grades fetch is failing quietly
    /// (`GradeWatcherStore.lastRefreshOutcomes` — previously every per-course
    /// failure collapsed into one banner string, so there was no way to see
    /// "PHYS 0151's fetch got an http 403" without instrumenting a device);
    /// (b) the join from the ICS feed item to its numeric Canvas assignment
    /// id failed — Canvas emits `event-assignment-override-<id>@…` UIDs for
    /// section-specific due dates, which the plain `assignment-(\d+)` UID
    /// fallback in `Assignment.canvasAssignmentID` cannot parse, so an item
    /// with no `/assignments/<id>` URL and only an override UID never
    /// resolves an id at all (`uidPrefixClass` surfaces the UID's shape
    /// without printing the id or domain, so this is visible without
    /// decoding a raw identifier by hand); or (c) the id resolved and the
    /// fetch succeeded, but Canvas is genuinely reporting the item as not
    /// submitted.
    ///
    /// Same privacy budget as `courseIntelDiagnosticLines`: course codes,
    /// numeric Canvas course/assignment ids, enum states, and booleans only.
    /// Never a title, a URL, a query string, or a raw UID — see
    /// `uidPrefixClass`, which strips both the id and the domain before
    /// anything is printed.
    var submissionDiagnosticLines: [String] {
        var lines: [String] = []

        let selectedCourses = selectedCanvasCourseIDs()
            .map { (id: $0.key, code: $0.value) }
            .sorted { $0.code.localizedStandardCompare($1.code) == .orderedAscending }
        for entry in selectedCourses {
            let outcome = gradeWatcher.lastRefreshOutcomes[entry.id] ?? "never"
            lines.append("\(entry.code) (id \(entry.id)): grades fetch \(outcome)")
        }

        let now = Date()
        // Every source, not just `.canvas`: the 2026-09-09 device report of
        // a lab assignment shown twice and never read as submitted could not
        // be diagnosed from a `.canvas`-only list, because whichever row was
        // the second copy (a Modules-page row, an announcement-extracted
        // row, a section-override ICS twin) was by definition not in it.
        let overdueItems = assignments
            .filter { item in
                item.source != .manual
                    && (item.kind == .assignment || item.kind == .event)
                    && !isCompleted(item)
                    && (item.dueAt.map { $0 < now } ?? false)
            }
            .sorted { (lhs, rhs) in
                (lhs.dueAt ?? .distantFuture) < (rhs.dueAt ?? .distantFuture)
            }

        guard !overdueItems.isEmpty else {
            lines.append("(no overdue Canvas assignments)")
            return lines
        }

        let fetchedIDs = refreshedCanvasAssignmentIDs()
        let allSubmissions = gradeWatcher.snapshots.values.flatMap(\.submissions)

        for item in overdueItems.prefix(12) {
            let id = item.canvasAssignmentID
            let path = Self.joinPath(url: item.url, sourceID: item.sourceID)
            let prefixClass = Self.uidPrefixClass(item.sourceID)
            let fetched = id.map { fetchedIDs.contains($0) } ?? false
            let submissionInfo = id.flatMap { candidateID in
                allSubmissions.first(where: { $0.assignmentID == candidateID })
            }
            let observed = submissionInfo?.workflowState.rawValue ?? "-"
            let submittedAtText = submissionInfo.map { $0.submittedAt != nil ? "yes" : "no" } ?? "-"
            let missingText = submissionInfo.map { $0.isMissing ? "yes" : "no" } ?? "-"
            let inSubmittedSet = id.map { submittedCanvasAssignmentIDs.contains($0) } ?? false
            let resolved = resolvedCanvasAssignmentIDs[item.id]
            lines.append(
                "\(item.course): source=\(item.source.rawValue) kind=\(item.kind.rawValue) "
                    + "id=\(id ?? "-") resolved=\(resolved ?? "-") via=\(path) uid=\(prefixClass) "
                    + "fetched=\(fetched ? "yes" : "no") observed=\(observed) "
                    + "submittedAt=\(submittedAtText) missing=\(missingText) "
                    + "inSubmittedSet=\(inSubmittedSet ? "yes" : "no")"
            )
            // The same assignment seen through every other pool the dashboard
            // is built from — this is the line that names what a "duplicate"
            // actually is (which source, which kind, whether it resolved an
            // id, whether the collapse in `rebuildDashboardItems` let it
            // through) without printing a title.
            let twinPool = canvasItems + moduleReadingItems + announcementItems + gradescopeItems
            for twin in Self.duplicateTwins(of: item, among: twinPool) {
                let onDashboard = assignments.contains { $0.id == twin.id }
                lines.append(
                    "  twin: source=\(twin.source.rawValue) kind=\(twin.kind.rawValue) "
                        + "id=\(twin.canvasAssignmentID ?? "-") "
                        + "via=\(Self.joinPath(url: twin.url, sourceID: twin.sourceID)) "
                        + "uid=\(Self.uidPrefixClass(twin.sourceID)) "
                        + "completed=\(isCompleted(twin) ? "yes" : "no") "
                        + "onDashboard=\(onDashboard ? "yes" : "no")"
                )
            }
        }
        if overdueItems.count > 12 {
            lines.append("  +\(overdueItems.count - 12) more overdue Canvas assignments")
        }
        return lines
    }

    /// Other rows that look like the same assignment as `item` — same course
    /// and either the same Canvas assignment id or the deduplicator's own
    /// title/due-date judgement. Diagnostic only; nothing on the dashboard
    /// path calls this. Pure and static so a test can pin its behaviour.
    static func duplicateTwins(of item: Assignment, among pool: [Assignment]) -> [Assignment] {
        pool.filter { other in
            guard other.id != item.id, other.course == item.course else { return false }
            if let mine = item.canvasAssignmentID, let theirs = other.canvasAssignmentID, mine == theirs {
                return true
            }
            return AssignmentDeduplicator.isLikelyDuplicate(
                titleA: item.title, dueA: item.dueAt,
                titleB: other.title, dueB: other.dueAt
            )
        }
    }

    /// Which of the id sources resolved `item.canvasAssignmentID` — "url" for
    /// a direct `/assignments/<id>` link, "fragment" for a calendar-context
    /// URL's `#assignment_<id>` fragment (the ONLY id a section-override ICS
    /// row carries — see `Assignment.canvasAssignmentID`), "uid" for the
    /// `assignment-<id>@…` ICS UID fallback, or "none" when nothing matched
    /// (e.g. a `#sub_assignment_<id>` or `#quiz_<id>` fragment, which use
    /// different id spaces and must not match the fragment pattern, or a
    /// section-override UID like `event-assignment-override-<id>@…`, which
    /// contains "assignment-" but not immediately followed by digits, so the
    /// UID fallback regex never matches it either). Mirrors the exact
    /// precedence and patterns `Assignment.canvasAssignmentID` uses, without
    /// exposing its private `firstMatch` helper.
    static func joinPath(url: URL?, sourceID: String) -> String {
        if let url, Self.regexMatches(Self.joinPathURLRegex, in: url.absoluteString) {
            return "url"
        }
        if let url, Self.regexMatches(Self.joinPathFragmentRegex, in: url.absoluteString) {
            return "fragment"
        }
        if Self.regexMatches(Self.joinPathUIDRegex, in: sourceID) {
            return "uid"
        }
        return "none"
    }

    /// The three patterns `Assignment.canvasAssignmentID` uses, compiled once
    /// here too (that property's expressions are private to the Kit). Same
    /// patterns, same order in `joinPath`; this is a diagnostics mirror, and the
    /// two must keep agreeing. `try?` kept: a pattern that failed to compile
    /// reads as "no match", as it did when it was built per call.
    private static let joinPathURLRegex = try? NSRegularExpression(pattern: #"/assignments/(\d+)"#)
    private static let joinPathFragmentRegex = try? NSRegularExpression(pattern: #"#assignment_(\d+)"#)
    private static let joinPathUIDRegex = try? NSRegularExpression(pattern: #"assignment-(\d+)"#)

    private static func regexMatches(_ regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// A privacy-safe stand-in for a raw ICS UID: everything from the first
    /// `@` on (the domain) and everything from the first digit on (the id)
    /// is stripped, so `event-assignment-override-1234567@canvas.upenn.edu`
    /// becomes `event-assignment-override-` — enough to tell a
    /// section-override UID apart from a plain assignment UID without ever
    /// printing an id or a domain. "-" for an empty UID.
    static func uidPrefixClass(_ sourceID: String) -> String {
        guard !sourceID.isEmpty else { return "-" }
        var trimmed = sourceID
        if let atIndex = trimmed.firstIndex(of: "@") {
            trimmed = String(trimmed[trimmed.startIndex..<atIndex])
        }
        if let digitIndex = trimmed.firstIndex(where: { $0.isNumber }) {
            trimmed = String(trimmed[trimmed.startIndex..<digitIndex])
        }
        let result = trimmed.lowercased()
        return result.isEmpty ? "-" : result
    }

    /// Rolling record of what the module-reading import path did this
    /// launch — every silent guard exit and every fetch outcome, newest
    /// last, capped so a pathological retry loop can't grow it unbounded.
    /// Course keys, counts, and error codes only; never titles or URLs.
    private(set) var moduleImportLog: [String] = []

    func recordModuleImport(_ entry: String) {
        moduleImportLog.append(entry)
        if moduleImportLog.count > 12 {
            moduleImportLog.removeFirst(moduleImportLog.count - 12)
        }
    }

    /// `<profile-name>(<counts>)` text for `courseIntelDiagnosticLines` — e.g.
    /// `normal`, `readingsOnCalendar(12, through 2026-12-08)`,
    /// `silent(modules: 3)`, `silent(modules: none)`, `unknownSilent`.
    private static func courseProfileDescription(_ profile: CourseProfile) -> String {
        switch profile {
        case .normal:
            return "normal"
        case let .readingsOnCalendar(eventCount, latestDate):
            let dateText = latestDate.map { courseIntelDateFormatter.string(from: $0) } ?? "unknown"
            return "readingsOnCalendar(\(eventCount), through \(dateText))"
        case let .silent(moduleReadingCount):
            let countText = moduleReadingCount.map(String.init) ?? "none"
            return "silent(modules: \(countText))"
        case .unknownSilent:
            return "unknownSilent"
        }
    }

    private static let courseIntelDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    /// Console-log mirror of `courseIntelDiagnosticLines`, so a puzzling
    /// on-device profile is visible live in Xcode's console without the user
    /// having to export the copyable report. Skipped in fixture/preview mode:
    /// that's sample data, not a real account worth logging.
    ///
    /// `.private`, not `.public` (2026-10-27, SEC-17). The report is built to
    /// stay inside a privacy budget (course keys, Canvas course ids and
    /// counts, never a title), and that budget is right for a report the
    /// student chooses to copy out. It is the wrong one for the unified log,
    /// which a Release build writes too and which a sysdiagnose carries off
    /// the phone: these lines name every class the student takes and how many
    /// items each has. An attached debugger still shows the values, which is
    /// the only place this was ever read; the wrong fix would be to delete the
    /// mirror, since the live console is how a puzzling profile gets seen.
    private static let courseIntelLog = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "LHF",
        category: "course-intel"
    )

    private func logCourseIntelDiagnostics() {
        guard !isUsingFixtureData else { return }
        for line in courseIntelDiagnosticLines {
            Self.courseIntelLog.info("\(line, privacy: .private)")
        }
    }

    /// Rewrites an item's course label to the canonical `CourseCode` form so
    /// Gradescope and Canvas agree on course identity (the class picker keys on it).
    private static func normalizingCourse(_ a: Assignment) -> Assignment {
        let cleaned = CourseCode.parse(a.course).code
        guard cleaned != a.course else { return a }
        return Assignment(source: a.source, sourceID: a.sourceID, kind: a.kind,
                          course: cleaned, title: a.title, dueAt: a.dueAt,
                          url: a.url, term: a.term, submitted: a.submitted,
                          scoreEarned: a.scoreEarned, scoreMax: a.scoreMax)
    }

    // MARK: Course selection (class picker)

    /// Every distinct course the app knows about, sorted for a stable picker
    /// order. Drives the onboarding + Profile class list.
    ///
    /// **The union with hand-added classes is the fix for "only one class shows
    /// up".** This list used to be derived purely from what the feeds currently
    /// contain, which sounds reasonable and fails in exactly the week it matters
    /// most: a course that hasn't posted an assignment yet contributes no items,
    /// so it contributes no class, so in week one of a semester most of a
    /// student's timetable simply doesn't exist in the app. `canvasCourseID`
    /// already caches resolved ids so grades survive a quiet week; this is the
    /// same idea for the class list itself.
    ///
    /// Feed courses and hand-added courses share one namespace — the canonical
    /// `CourseCode` — so this is a set union and not a merge. When Canvas
    /// finally posts for a class the student typed in, the two are the same
    /// element and there is nothing to reconcile.
    ///
    /// Two more sources joined the union for the same reason (the CIS 2620
    /// regression — a Modules-only class had no surface at all once Settings'
    /// reading-classes section was removed):
    /// - `moduleReadingItems`: a silent course whose imported Modules readings
    ///   are on the ledger lists like any other class.
    /// - the cached enrolled-course list: an enrolled class appears here
    ///   before it posts anything anywhere, closing the week-one gap for
    ///   real. The ingestion filters (`isEnrolledCourseCurrent` +
    ///   `containsExplicitCode`) are re-applied at read time: idempotent for
    ///   a cache written by this version, and they keep a cache persisted
    ///   last term (or by a pre-filter build) from resurrecting a finished
    ///   class or a Canvas resource site.
    /// Listing is not the same thing as importing: a silent course's readings
    /// only download once `refreshCourseIntel`'s probe loop actually reaches
    /// it, and even then only if `shouldAutoImportReadings` allows it (an
    /// explicit `.exclude` still blocks the network fetch) — the fact a
    /// course is *listed* here doesn't mean its readings are already on the
    /// dashboard.
    func allCourseCodes() -> [String] {
        let pool = canvasItems + gradescopeItems + moduleReadingItems
        let enrolledKeys = enrolledCanvasCourses
            .filter { Self.isEnrolledCourseCurrent($0) && CourseCode.containsExplicitCode($0.name) }
            .map { Self.courseKey(forEnrolled: $0) }
            .filter { !$0.isEmpty }
        let codes = Set(pool.map(\.course))
            .union(coursePreferences.manuallyAddedCourseKeys)
            .union(enrolledKeys)
            .subtracting([Self.unknownCourse])
            // Never listed, not even toggled off in Settings: a program site
            // is not a class the student could want back (`NonClassCanvasSite`).
            .filter { !NonClassCanvasSite.matches($0) }
        return codes.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// The canonical form of a course code the student typed. Everything that
    /// identifies a class — selection, reminders, grades, dedup — keys on the
    /// output of `CourseCode.parse`, so an added class has to arrive through it
    /// or it will sit next to the feed's copy of the same course forever.
    /// "cis1200", "CIS 1200" and "cis-1200" all land on `CIS 1200`.
    /// A class the feed has never mentioned may legitimately have no course
    /// code at all — a thesis, a reading group, a lab that lives off Canvas — so
    /// a name that doesn't parse is kept as typed rather than refused. The one
    /// thing rejected is a name with nothing nameable in it: `CourseCode.parse`
    /// falls back to the raw string when it recognises nothing, which is right
    /// for a noisy feed descriptor and would otherwise let "???" become a class.
    static func normalizedCourseKey(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        let parsed = CourseCode.parse(trimmed).code
        guard parsed != Self.unknownCourse else { return nil }
        return parsed
    }

    /// Adds a class by hand. Returns the canonical key it was filed under, or
    /// nil when the input wasn't usable.
    ///
    /// Idempotent, and idempotent in the way that matters: adding a class the
    /// feed already supplies is not an error and does not create a second entry
    /// — it just marks the existing course as one the student also vouched for.
    /// A previously deleted class is un-deleted, since typing its name in again
    /// is a clearer statement of intent than the deletion it supersedes.
    @discardableResult
    func addCourse(_ raw: String) -> String? {
        guard let key = Self.normalizedCourseKey(raw) else { return nil }
        coursePreferences.update(key) {
            $0.isManuallyAdded = true
            $0.isDeleted = false
            $0.isVisible = true
            // Typing in a class is a statement about this term. If a rollover
            // had filed it away, bring it back rather than adding a class that
            // is invisible the moment it is created.
            $0.archivedTerm = nil
        }
        rebuildDashboardItems()
        return key
    }

    /// Undoes `addCourse`. Only clears the hand-added mark — a class the feed
    /// is also publishing stays in the list, because it is real regardless of
    /// who mentioned it first. Manual assignments already attached to it are
    /// untouched; they are ledger rows and deleting a label must not delete
    /// work.
    func removeAddedCourse(_ course: String) {
        coursePreferences.setManuallyAdded(course, false)
        rebuildDashboardItems()
    }

    /// Classes the student typed in themselves, sorted.
    func manuallyAddedCourseCodes() -> [String] {
        coursePreferences.manuallyAddedCourseKeys
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// False if the course is hidden OR deleted — both keep it out of the
    /// dashboard, notifications, and Grade Watcher (see `selectedCanvasCourseIDs`).
    func isCourseSelected(_ course: String) -> Bool {
        // A program site (`NonClassCanvasSite`, "TAP 2028") is never a class,
        // whatever its stored switch says, so nothing of it reaches the
        // dashboard, a reminder or the megaphone.
        coursePreferences.isSelected(course) && !NonClassCanvasSite.matches(course)
    }

    /// Toggle a course on/off. Off = hidden from the dashboard and notifications.
    func setCourse(_ course: String, selected: Bool) {
        coursePreferences.setVisible(course, selected)
        rebuildDashboardItems()
    }

    /// Profile → notifications' "items with nothing to submit" toggle.
    /// Mirrors `setCourse`/`setCourseContentIncluded`'s shape rather than
    /// leaving the UI to call `coursePreferences.setNothingToSubmitEnabled`
    /// directly, and that shape is load-bearing here, not just a style
    /// preference: this toggle now hides items from `assignments`/
    /// `laterAssignments` (see `rebuildDashboardItems`'s filter), and
    /// `CoursePreferencesStore.commit`'s `willChange` hook only republishes
    /// `AppState.objectWillChange` — it does not itself recompute those
    /// arrays. Without the explicit `rebuildDashboardItems()` call below,
    /// `DashboardViewModel`'s subscription would still fire and re-read
    /// `state.assignments`/`laterAssignments`, but those would still hold
    /// the STALE pre-toggle contents until some unrelated mutation happened
    /// to trigger a rebuild — the toggle would visibly lag or seem to do
    /// nothing. Calling `rebuildDashboardItems()` synchronously, before that
    /// notification even goes out, is what makes the hide/show immediate.
    func setNothingToSubmitEnabled(_ course: String, _ enabled: Bool) {
        coursePreferences.setNothingToSubmitEnabled(course, enabled)
        rebuildDashboardItems()
    }

    /// Controls only promotion onto the owed-work dashboard. The underlying
    /// extracted rows remain visible on the announcements page.
    func setAnnouncementAssignmentsOnDashboard(_ course: String, _ enabled: Bool) {
        coursePreferences.setAnnouncementAssignmentsOnDashboard(course, enabled)
        rebuildDashboardItems()
    }

    /// Courses to render in the Profile classes list — every known course minus
    /// deleted ones and minus the ones a semester rollover took off the roster.
    /// (Hidden-but-not-deleted courses still appear here, toggled off.)
    ///
    /// Archived courses drop out of the *list* but keep `isCourseSelected`
    /// true, and the split is deliberate. Done reads
    /// `isCourseSelected` when deciding whose finished work to show, so
    /// folding archival into selection would empty last semester out of the
    /// student's own history — which is the thing archiving exists not to do.
    func visibleCourseCodes() -> [String] {
        allCourseCodes().filter {
            !coursePreferences.isDeleted($0) && !coursePreferences.isArchived($0)
        }
    }

    /// Classes a rollover has taken off the roster, sorted. The "you archived
    /// these" list.
    func archivedCourseCodes() -> [String] {
        allCourseCodes()
            .filter { coursePreferences.isArchived($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Deleted courses, sorted for a stable "Deleted classes" restore list.
    func deletedCourseCodes() -> [String] {
        allCourseCodes().filter { coursePreferences.isDeleted($0) }
    }

    func isCourseDeleted(_ course: String) -> Bool {
        coursePreferences.isDeleted(course)
    }

    /// Removes a course from the classes list. Purely local — there's nothing
    /// to delete on Canvas's end — so it's fully reversible with `restoreCourse`.
    func deleteCourse(_ course: String) {
        coursePreferences.setDeleted(course, true)
        rebuildDashboardItems()
    }

    /// Undoes `deleteCourse`. The course reappears in the classes list at
    /// whatever hidden/shown state it had before deletion — deletion and hiding
    /// are separate fields on one record, so undoing one cannot disturb the
    /// other.
    func restoreCourse(_ course: String) {
        coursePreferences.setDeleted(course, false)
        rebuildDashboardItems()
    }

    /// Classes currently switched on, by code. Kept separate from
    /// `selectedCanvasCourseIDs` so callers can tell "nothing is selected" apart
    /// from "things are selected but have no Canvas id yet" — states that used to
    /// be indistinguishable and produced a misleading empty screen in Grades.
    func selectedCourseCodes() -> [String] {
        visibleCourseCodes().filter { isCourseSelected($0) }
    }

    // MARK: Course names

    /// What to show for a class: the user's own name if they set one, otherwise
    /// the code parsed from Canvas/Gradescope.
    func courseDisplayName(_ course: String) -> String {
        coursePreferences.displayName(for: course)
    }

    func hasCustomName(_ course: String) -> Bool {
        coursePreferences.hasCustomName(course)
    }

    /// Renames a class for display only — every other system (hiding, deletion,
    /// reminders, grades) still keys on `course`, so the rename survives a
    /// re-sync and can't orphan the class. Clearing the field restores the code.
    func renameCourse(_ course: String, to newName: String) {
        coursePreferences.setDisplayName(course, to: newName)
        // The widget snapshot carries the displayed class name
        // (`widgetNextDueItems`), and a rename rebuilds nothing, so without this
        // the home screen would keep the old name until the next sync happened
        // to rebuild the dashboard.
        publishWidgetSnapshot()
    }

    /// Remembers every course-code -> Canvas-id pair this sync revealed. Called
    /// from `rebuildDashboardItems` (i.e. when items change) rather than from the
    /// `canvasCourseIDs` read path, because that read happens inside SwiftUI body
    /// evaluation and must not publish changes. `mergeCanvasCourseIDs` keeps
    /// that guarantee: it publishes nothing when this sync revealed no new ids.
    private func updateCanvasCourseIDCache() {
        var resolved: [String: String] = [:]
        for item in canvasItems {
            guard item.course != Self.unknownCourse,
                  let url = item.url,
                  let id = Self.courseID(from: url)
            else { continue }
            resolved[item.course] = id
        }
        coursePreferences.mergeCanvasCourseIDs(resolved)
    }

    // MARK: Semester rollover

    /// Re-derives the archive read model from the ledger, and recomputes what
    /// the rollover card should offer.
    ///
    /// Called from `rebuildDashboardItems`, which is the same place the Canvas
    /// id cache is refreshed and for the same reason: it runs whenever the pool
    /// of known items changes, so a sync that brings in this term's first
    /// assignment is what surfaces the offer. Nothing is published unless a
    /// value actually changed — `rebuildDashboardItems` also runs on every
    /// completion toggle, and re-publishing an unchanged offer would redraw the
    /// dashboard for nothing.
    private func refreshArchiveState(now: Date = Date()) {
        guard let store = assignmentStore else { return }
        // One pass over the table for all three answers — see
        // `AssignmentStore.archiveState`. This runs on every completion toggle,
        // so asking three separate questions was three full scans per tick.
        let state = store.archiveState(now: now)
        if state.archivedIDs != archivedAssignmentIDs { archivedAssignmentIDs = state.archivedIDs }
        if state.terms != archivedTerms { archivedTerms = state.terms }

        let resolved = Self.visibleRolloverOffer(
            state.offer,
            dismissedTerm: rolloverDismissedTerm
        )
        if resolved != rolloverOffer { rolloverOffer = resolved }
    }

    /// Applies the student's "not now" to a freshly-detected offer.
    ///
    /// A dismissal is **suppressed rather than remembered forever**, and it is
    /// scoped to the boundary that produced it: waving away "archive Spring
    /// 2026" in August must not also wave away "archive Fall 2026" next
    /// January. When a later boundary comes around `currentTerm` has moved, the
    /// stored term no longer matches, and the card asks again.
    ///
    /// Pure and static so the scoping can be tested without a store, a clock or
    /// a `UserDefaults` domain — it is one comparison, and it is the difference
    /// between a card that respects a "no" and one that nags.
    static func visibleRolloverOffer(
        _ offer: SemesterRollover.Offer?,
        dismissedTerm: Term?
    ) -> SemesterRollover.Offer? {
        guard let offer, dismissedTerm != offer.currentTerm else { return nil }
        return offer
    }

    /// The term whose rollover offer the student most recently dismissed.
    private var rolloverDismissedTerm: Term? {
        UserDefaults.lhf.string(forKey: Self.rolloverDismissedTermKey).flatMap(Term.init(code:))
    }

    /// Files every item belonging to `terms` away, and takes their classes off
    /// the roster. Returns how many ledger rows were stamped.
    ///
    /// **Archiving is not deleting, and the two halves below are why.** The
    /// ledger stamp (`store.archive`) is what stops the work reaching the
    /// dashboard, `reschedule()` and the widget. The course stamp is what takes
    /// the class out of the class list. Neither removes a row, clears a
    /// completion, or touches a score — every archived item is still on disk,
    /// still in `mergedCoursework`, and still in Done. `unarchiveTerms` puts it
    /// all back.
    ///
    /// Only ever called from a control the student tapped, with the count in
    /// front of them.
    @discardableResult
    func archiveTerms(_ terms: Set<Term>, now: Date = Date()) -> Int {
        guard let store = assignmentStore, !terms.isEmpty else { return 0 }

        // Which classes belong to the terms being archived has to be read
        // *before* the rows are stamped: `rolloverOffer` skips archived rows, so
        // asking afterwards returns nothing and the classes would stay on the
        // roster with no items behind them.
        let coursesByTerm = store.rolloverOffer(now: now)?
            .candidates
            .filter { terms.contains($0.term) }
            ?? []

        // Hoisted out of the loop below: it walks every known item, and asking
        // it once per course made archiving quadratic in a student's timetable.
        let stillCurrent = currentTermCourseKeys(now: now)

        let stamped = store.archive(terms: terms, now: now)
        for candidate in coursesByTerm {
            for course in candidate.courseKeys {
                // A class that is also in the *current* term keeps its place.
                // A student retaking CIS 1200 has one course key spanning two
                // terms, and taking it off the roster because last spring was
                // archived would hide a class they are sitting in this week.
                guard !stillCurrent.contains(course) else { continue }
                coursePreferences.setArchivedTerm(course, candidate.term)
            }
        }
        refreshArchiveState(now: now)
        rebuildDashboardItems(now: now)
        return stamped
    }

    /// Course keys with at least one live (unarchived) item in the current term
    /// — the roster as the feed currently describes it.
    private func currentTermCourseKeys(now: Date = Date()) -> Set<String> {
        let current = Term(date: now)
        var keys = coursePreferences.manuallyAddedCourseKeys
        for item in canvasItems + gradescopeItems {
            guard !archivedAssignmentIDs.contains(item.id) else { continue }
            let term = item.term ?? item.dueAt.map { Term(date: $0) }
            if term == current { keys.insert(item.course) }
        }
        return keys
    }

    /// Puts archived terms back on the dashboard and their classes back on the
    /// roster. The way out of a rollover the student regrets.
    @discardableResult
    func unarchiveTerms(_ terms: Set<Term>, now: Date = Date()) -> Int {
        guard let store = assignmentStore, !terms.isEmpty else { return 0 }
        let cleared = store.unarchive(terms: terms, now: now)
        // Read straight off the preferences store rather than through
        // `archivedCourseCodes()`, which filters `allCourseCodes()` — a course
        // whose every item had left the known pool would not appear there, and
        // its archived stamp would then be unclearable by any route the UI
        // offers. The record is the thing being cleared, so the record is what
        // to enumerate.
        for course in coursePreferences.archivedCourseKeys where
            coursePreferences.archivedTerm(for: course).map(terms.contains) == true {
            coursePreferences.setArchivedTerm(course, nil)
        }
        // Clearing the dismissal too: a student who un-archives has changed
        // their mind about this boundary, and the card should be allowed to ask
        // again rather than staying silenced by a tap they've since reversed.
        UserDefaults.lhf.removeObject(forKey: Self.rolloverDismissedTermKey)
        refreshArchiveState(now: now)
        rebuildDashboardItems(now: now)
        return cleared
    }

    /// Dismisses the current rollover offer without archiving anything. Scoped
    /// to the term boundary that produced it, so the next one still asks.
    func dismissRolloverOffer(now: Date = Date()) {
        UserDefaults.lhf.set(Term(date: now).code, forKey: Self.rolloverDismissedTermKey)
        refreshArchiveState(now: now)
    }

    /// `recurringTasks` with any classless task filed under the class its
    /// title names (`RecurringTask.adoptingCourse`). Every reader that turns
    /// tasks into dashboard or assistant items goes through this, so the
    /// two can't disagree about which class a task belongs to.
    var effectiveRecurringTasks: [RecurringTask] {
        let knownCourses = allCourseCodes()
        return recurringTasks.map { $0.adoptingCourse(from: knownCourses) }
    }

    func addRecurringTask(_ task: RecurringTask) {
        recordSyncChange(.manual, ids: [task.id.uuidString])
        recurringTasks.append(task)
        persistRecurringTasks()
        rebuildDashboardItems()
    }

    /// Stops a recurring task: the rule goes, so no further occurrence is
    /// generated, and nothing the student did with its past occurrences goes
    /// with it.
    ///
    /// **Why the finished occurrences survive.** An occurrence is never stored;
    /// `RecurringTask.upcomingAssignments` mints it fresh on every rebuild. The
    /// only trace of one is the record of its completion, a hidden
    /// completion-only row on the ledger keyed by the occurrence's id
    /// (`markCompleted` writes it, `StoredAssignment.completionOnly`). That row
    /// belongs to the ledger, not to the task, and this deliberately does not
    /// touch the ledger at all: the rule is removed from the defaults blob and
    /// that is all. Deleting the rows "for tidiness" would be the wrong fix, and
    /// it is the one that would lose work.
    ///
    /// What does go is anything that exists only because the task did: the
    /// student's edited due dates for its occurrences. `pruneDueDateEdits` cannot
    /// do this one, because it forgets an edit only while its family still has
    /// items in the pool, and the last recurring task leaves none.
    ///
    /// A syllabus- or announcement-suggested task is stored exactly like a typed
    /// one (`addCanvasSuggestion` calls `addRecurringTask`), so it goes the same
    /// way. Suggestions are not remembered anywhere (`canvasRequirementSuggestions`
    /// is in memory, rebuilt by a scan), so there is no list for it to return to;
    /// a later scan offers it again exactly as it offered an accepted one before.
    func removeRecurringTask(id: UUID) {
        if recurringTasks.contains(where: { $0.id == id }) {
            recordSyncChange(.manual, ids: [id.uuidString])
        }
        recurringTasks.removeAll { $0.id == id }
        persistRecurringTasks()
        clearDueDateEdits(forRecurringTask: id)
        rebuildDashboardItems()
    }

    /// True when manual work is ledger-backed. False only where the ledger fell
    /// back to memory, in which case the UserDefaults blob is still the durable
    /// copy and has to keep being written.
    private var manualWorkIsLedgerBacked: Bool { assignmentStore?.isPersistent == true }

    func addManualAssignment(_ assignment: ManualAssignment) {
        recordSyncChange(.manual, ids: [assignment.id.uuidString])
        manualAssignments.append(assignment)
        if let store = assignmentStore, manualWorkIsLedgerBacked {
            store.upsert([assignment.asAssignment()])
        } else {
            persistManualAssignments()
        }
        rebuildDashboardItems()
    }

    /// Replaces a manual task's content in place, keeping its id and so its
    /// completion and its edited due date. Only device sync calls this (a task
    /// edited on another device); a remove-then-add would clear the due edit
    /// (`removeManualAssignment`) and tombstone the id. Records no sync change
    /// itself: the caller is applying a remote plan.
    func replaceManualAssignment(_ assignment: ManualAssignment) {
        guard let index = manualAssignments.firstIndex(where: { $0.id == assignment.id }) else { return }
        manualAssignments[index] = assignment
        if let store = assignmentStore, manualWorkIsLedgerBacked {
            store.upsert([assignment.asAssignment()])
        } else {
            persistManualAssignments()
        }
        rebuildDashboardItems()
    }

    /// The recurring-task counterpart of `replaceManualAssignment`.
    func replaceRecurringTask(_ task: RecurringTask) {
        guard let index = recurringTasks.firstIndex(where: { $0.id == task.id }) else { return }
        recurringTasks[index] = task
        persistRecurringTasks()
        rebuildDashboardItems()
    }

    func removeManualAssignment(id: UUID) {
        let removed = manualAssignments.filter { $0.id == id }
        if !removed.isEmpty { recordSyncChange(.manual, ids: [id.uuidString]) }
        manualAssignments.removeAll { $0.id == id }
        if let store = assignmentStore, manualWorkIsLedgerBacked {
            // The user deleting their own item is the one case where removing a
            // row is what they actually meant.
            store.delete(ids: Set(removed.map { $0.asAssignment().id }))
        } else {
            persistManualAssignments()
        }
        // The task's edited due date goes with it. `pruneDueDateEdits` (called
        // by the rebuild below) would not: it forgets an edit only while its
        // family still has items in the pool, and the last one-off task leaves
        // none, so the edit would sit in the defaults for good.
        for task in removed { setDueDateEdit(nil, for: task.asAssignment()) }
        rebuildDashboardItems()
    }

    func addCanvasSuggestion(_ suggestion: CanvasRequirementSuggestion) {
        addRecurringTask(RecurringTask(
            title: suggestion.title,
            course: suggestion.course,
            weekday: suggestion.weekday,
            hour: suggestion.hour,
            minute: suggestion.minute,
            startDate: Date(),
            endDate: nil,
            origin: RecurringTask.Origin(suggestion.source),
            evidence: suggestion.evidence
        ))
        canvasRequirementSuggestions.removeAll { $0.id == suggestion.id }
    }

    func dismissCanvasSuggestion(_ suggestion: CanvasRequirementSuggestion) {
        canvasRequirementSuggestions.removeAll { $0.id == suggestion.id }
    }

    /// How far ahead "this week" reaches.
    static let dashboardWindow: TimeInterval = 7 * 86_400

    /// Near bucket: overdue OR due within the dashboard window. Its complement
    /// (undated, or beyond the window) is "later" — together they cover the whole
    /// pool with no gap, so items overdue by more than a week still surface.
    static func isNearOrOverdue(_ assignment: Assignment, now: Date = Date()) -> Bool {
        guard let due = assignment.dueAt else { return false }
        return due <= now.addingTimeInterval(dashboardWindow)
    }

    /// Whether an `.event`-kind item (a reading, a lecture, an exam date with
    /// nothing to submit) has simply passed and should leave the dashboard
    /// rather than sit in OVERDUE. It has no submission to be late on, so it
    /// can never be overdue.
    ///
    /// **Only `.event`. A task found in an announcement is not judged here.**
    /// Until the 2026-10-20 merge this also matched every
    /// `.canvasAnnouncement` item (the owner's rule of 2026-10-19: an
    /// announcement or Ed task disappears at its due time and is never
    /// overdue). The other line of work, Marco's, had by then written the same
    /// rule with more to it (`isHiddenAnnouncementTask`: the date the card
    /// shows, a student's edit included; same-day "be there" reminders; an
    /// undated task after a week), and two rules for one thing would drift
    /// apart. So the announcement half was removed from here, and each place
    /// it applied is covered by exactly one of the two:
    ///
    /// - the dashboard's buckets, the megaphone's found list, the badge and
    ///   ask's work pool (`announcementItemsStillOpen`) ask
    ///   `isHiddenAnnouncementTask`;
    /// - the widget's ledger fallback (`LedgerWidgetReader.isExpired`), a
    ///   separate-process copy that cannot call `AppState`, keeps its own
    ///   `dueAt < now` clause for announcement rows, which is the dated half
    ///   of that rule (it has no post dates for the rest).
    ///
    /// An `.event` that is itself an unlinked task found in an announcement (a
    /// "bring a form" preparation task, a syllabus exam) has source
    /// `.canvasAnnouncement` and is left to `isHiddenAnnouncementTask` alone:
    /// asked of both, the two would disagree the moment the student edits its
    /// date, because this one reads the feed date and that one the card's.
    ///
    /// This is a display rule only. The wrong fix is deleting the ledger row
    /// or marking it complete when it expires: either loses the student's
    /// record ("nothing the student did is ever lost") and a completion would
    /// make prev claim work was finished that never was. The row stays; a
    /// completed item still reaches prev, because prev reads completed work
    /// and never goes through this filter.
    ///
    /// For an `.event`, the product rule is that it is gone the moment it
    /// starts, or was due. This used to be a calendar-day comparison
    /// (`startOfDay(due) < startOfDay(now)`), which left a 10:45am class
    /// showing as "late" in OVERDUE for the rest of the afternoon — exactly
    /// the state this function exists to prevent, just delayed by however
    /// many hours were left in the day. `due < now` is the hard boundary that
    /// actually delivers the rule: gone at the moment it happens, not at
    /// midnight.
    ///
    /// This does not regress a dateless-time reading despite dropping the day
    /// rounding: Canvas's ICS feed represents an all-day entry with a
    /// date-only `DTSTART`, and `CanvasICSClient` already parses that to
    /// end-of-day LOCAL time rather than midnight (see the ICS test
    /// "date-only DTSTART becomes end-of-day LOCAL time"), so an undated-time
    /// reading's `dueAt` is already effectively end of its day and still
    /// lasts until then under the plain `<` comparison. Only a genuinely
    /// timed entry — a lecture or exam with a real start time — now leaves
    /// the list at that time instead of at midnight, which is exactly the
    /// case the owner's device pass caught. Undated events are still never
    /// expired, since there's no due time to compare against.
    static func isExpired(_ assignment: Assignment, now: Date = Date()) -> Bool {
        // Only an *unlinked* announcement row is left to `isHiddenAnnouncementTask`
        // (it judges `source == .canvasAnnouncement && linkedID == nil`); one
        // linked to a Gradescope twin stands for a real assignment and falls
        // back to this rule rather than to no rule at all.
        let judgedByAnnouncementRule = assignment.source == .canvasAnnouncement && assignment.linkedID == nil
        guard assignment.kind == .event, !judgedByAnnouncementRule,
              let due = assignment.dueAt else { return false }
        return due < now
    }

    /// Keeps the dashboard to the current term so next-term courses Canvas still
    /// lists as "active" can't leak in. When the item's term is known (parsed
    /// from the Canvas course code) we use it directly — exact, and immune to the
    /// fuzzy month→season boundary. Otherwise we fall back to a due-date cap that
    /// is never tighter than the dashboard window, so genuinely-soon items are
    /// safe at term boundaries. Undated and overdue items pass unless their term
    /// has been archived.
    ///
    /// ## The past bound, and why it is a set rather than a comparison
    ///
    /// This function used to read `term <= current`, which bounds only the
    /// future: every past term passed, so an entire prior semester stayed on the
    /// dashboard and kept feeding `reschedule()`. The obvious repair — demanding
    /// `term == current` — is wrong, and expensively so. `Term(date:)` maps
    /// August to fall, so on 23 August a summer course with an August deadline
    /// is a *past* term by that test, and a student still finishing it would
    /// watch their live work vanish with no way to ask for it back.
    ///
    /// So the past bound is `archivedTerms`: a term is excluded once the student
    /// has been shown a count and agreed to file it away, and not before.
    /// Detected and offered, never automatic — the same rule the rollover card
    /// is built on, enforced in the one filter that could otherwise quietly
    /// break it.
    ///
    /// The parameter defaults to empty, which is exactly the old behaviour: with
    /// nothing archived, a past term still passes. That is deliberate rather
    /// than convenient. The term cap is not the mechanism that hides last
    /// semester — the student's confirmed archive is, and this reads it.
    static func withinTermCap(
        _ assignment: Assignment,
        now: Date = Date(),
        archivedTerms: Set<Term> = [],
        archivedCourseTerms: [String: Term] = [:]
    ) -> Bool {
        let current = Term(date: now)
        if let term = assignment.term {
            if archivedTerms.contains(term) { return false }   // archived past term
            return term <= current                             // future term → excluded
        }
        // An item with no term of its own still belongs to one. Dating it by its
        // due date is what stops an archived semester's leftovers coming back in
        // through the undated-and-overdue door — the specific clause that kept
        // showing a student work from a semester they had already put away.
        guard let due = assignment.dueAt else {
            // Neither a term nor a due date to derive one from. Canvas items are
            // rarely here (the course code carries `YYYYTT`), but a Gradescope
            // one with no posted deadline has nothing at all — and returning
            // `true` unconditionally is how an archived class's undated
            // leftovers outlived the archive the student confirmed. The course
            // is the remaining evidence: the rollover stamps every class it
            // files (and deliberately skips one still running this term), so a
            // stamp here means the student put this class away.
            return archivedCourseTerms[assignment.course] == nil
        }
        if archivedTerms.contains(Term(date: due)) { return false }
        let cap = max(current.endDate(), now.addingTimeInterval(dashboardWindow))
        return due <= cap
    }

    /// Stale leftovers — anything due more than 5 months ago — are hidden
    /// everywhere. Undated items are never "too old" since we can't date them.
    static func isTooOld(_ assignment: Assignment, now: Date = Date()) -> Bool {
        guard let due = assignment.dueAt,
              let cutoff = Calendar.current.date(byAdding: .month, value: -5, to: now)
        else { return false }
        return due < cutoff
    }

    /// The first-launch submission hold's whole rule, kept pure (no store, no
    /// network) so it can be exercised directly from a test. The problem it
    /// solves: on a fresh install, the first dashboard frame is built from the
    /// Canvas ICS feed — which knows nothing about submission state — while
    /// "is this actually turned in" comes from Grade Watcher's per-course
    /// grade fetch, which starts afterwards and runs one course at a time.
    /// Until a course's fetch has completed at least once, *nothing on this
    /// device* has ever asked Canvas whether that course's overdue items were
    /// turned in, so treating "overdue" at face value would show a brand-new
    /// student a page of work they may have already submitted — the worst
    /// possible first impression, and one that corrects itself minutes later
    /// only by accident of timing.
    ///
    /// A course counts as verified — safe to trust "overdue" for — the moment
    /// any of these is true:
    ///  - `!gradeWatcherUsable`: nothing on this device could *ever* check
    ///    this course (a link-only Canvas connection carries no cookies, or
    ///    Grade Watcher is otherwise unusable). Holding forever in that case
    ///    would hide real overdue work permanently rather than briefly, which
    ///    is a worse failure than the guess this hold exists to avoid — so a
    ///    course that can never be verified is never held in the first place.
    ///  - the safety valve: `holdWindow` has elapsed since launch. A failing
    ///    or endlessly-retrying grade fetch must not hide overdue work
    ///    forever; five minutes is long enough for a normal per-course fetch
    ///    loop to reach every selected class, short enough that a genuinely
    ///    broken refresh doesn't read as "nothing is due".
    ///  - one of the course's Canvas *site* ids appears in `checkedSiteIDs` —
    ///    this launch's grade refresh has produced an outcome (`ok` or an
    ///    error string) or a snapshot for that site. An *error* still counts:
    ///    Grade Watcher answered the question "did we check", just not the
    ///    question "what did Canvas say", and a failing fetch must not hold
    ///    an item hostage indefinitely (that is what the time-based valve
    ///    above is for; a course with a real answer doesn't need it).
    ///  - `observedCourses` (from
    ///    `AssignmentStore.coursesWithCanvasSubmissionObservation()`)
    ///    contains the course — a *previous* launch already got a submission
    ///    answer for it and the ledger remembers, so this launch doesn't need
    ///    to re-earn that trust before showing the item.
    static func isCanvasSubmissionVerified(
        course: String,
        siteIDs: [String],
        checkedSiteIDs: Set<String>,
        observedCourses: Set<String>,
        gradeWatcherUsable: Bool,
        launchedAt: Date,
        now: Date,
        holdWindow: TimeInterval = AppState.submissionHoldWindow
    ) -> Bool {
        if !gradeWatcherUsable { return true }
        if now.timeIntervalSince(launchedAt) > holdWindow { return true }
        if siteIDs.contains(where: checkedSiteIDs.contains) { return true }
        if observedCourses.contains(course) { return true }
        return false
    }

    /// The safety-valve duration `isCanvasSubmissionVerified`'s default
    /// parameter and `rebuildDashboardItems`'s release timer both use — a
    /// single named constant so the two can never quietly drift out of step
    /// with each other.
    static let submissionHoldWindow: TimeInterval = 5 * 60

    static let unknownCourse = "(unknown course)"

    /// Quizzes, midterms, and exams live on their own Assessments page rather than
    /// mixed into coursework. Detected by Canvas's quiz classification or by title.
    static func isAssessment(_ assignment: Assignment) -> Bool {
        if assignment.kind == .quiz { return true }
        // Institution-wide calendar entries — holidays, "no class / no exams"
        // days — carry no course and no submission. Never promote them to
        // assessments even when the title mentions "exam"; this was what surfaced
        // "(unknown course) · Rosh Hashanah no exams" on the dashboard.
        guard assignment.course != Self.unknownCourse else { return false }
        let pattern = #"(?i)\b(midterms?|exams?|quiz|quizzes|prelims?|finals|final exam)\b"#
        return assignment.title.range(of: pattern, options: .regularExpression) != nil
    }

    /// Extra content beyond assignments/assessments: a dated calendar event
    /// (reading, discussion prep, etc.) from any real course.
    ///
    /// **Default is include** (owner's call, 2026-08-26, reversing the
    /// READINGS_COURSES_PLAN opt-in design): a class that only posts calendar
    /// events used to vanish from the dashboard until its one-ask consent
    /// popup was answered, which on a real device read as "my class
    /// disappeared", not as a feature. The wrong fix would have been
    /// deleting the decision store — an explicit `.exclude` (set via
    /// Settings' "Courses & content" toggle, or synced from another device)
    /// is still honoured; only the no-decision default flips. The popup
    /// itself was removed entirely 2026-08-27 (docs/decisions.md), extending
    /// this same "default include, explicit exclude only" posture to
    /// Modules-imported readings too.
    private func includesAsOptedInContent(_ assignment: Assignment) -> Bool {
        assignment.kind == .event
            && assignment.course != Self.unknownCourse
            && courseContentDecisions[assignment.course]?.choice != .exclude
    }

    /// Carries a manual completion from a row a dedup/collapse pass is about
    /// to hide onto the row that survives to represent it on the dashboard —
    /// used by both the section-override collapse and the Canvas-ICS/Modules
    /// collapse in `rebuildDashboardItems`, since a hidden row's own
    /// completion would otherwise silently disappear along with the row
    /// itself the moment a resync collapses it, which is exactly the "the
    /// student's own data is lost" failure the ledger exists to prevent. A
    /// no-op if the hidden id was never marked complete, or if the survivor
    /// is already marked complete on its own. Writes the ledger and the
    /// in-memory sets directly rather than going through `markCompleted` —
    /// `markCompleted` ends by calling `rebuildDashboardItems()` itself, and
    /// this helper is only ever called FROM `rebuildDashboardItems`, so
    /// routing through it here would recurse.
    ///
    /// **Two guards against undoing an un-tick (hardening plan B4).** Every
    /// call records the pair as a twin (`completionTwins`) whether or not a
    /// carry is due, so `markActive` can clear the hidden copy as well as the
    /// card. And a carry fires once per tick (`carriedCompletions`): this runs
    /// on every rebuild, so a hidden twin that still held the old completion
    /// after the student un-ticked the card, for any reason, would otherwise
    /// tick the card again each time. A fresh tick on the twin has a new
    /// completion time and so a new key, and does carry.
    private func carryCompletion(from hiddenID: String, to survivorID: String) {
        completionTwins[survivorID, default: []].insert(hiddenID)
        guard completedAssignmentIDs.contains(hiddenID),
              !completedAssignmentIDs.contains(survivorID)
        else { return }
        let completedAt = completionDates[hiddenID]
        let key = CompletionTwins.carryKey(hiddenID: hiddenID, survivorID: survivorID, completedAt: completedAt)
        guard carriedCompletions.insert(key).inserted else { return }
        assignmentStore?.setCompleted(ids: [survivorID], at: completedAt)
        completedAssignmentIDs.insert(survivorID)
        if let completedAt {
            completionDates[survivorID] = completedAt
        }
    }

    /// The card the dashboard shows for a snapshot item id, resolved the way
    /// the dashboard collapses twins: the card's own id, then a card whose
    /// `linkedID` is this id, then a card this id is a hidden twin of
    /// (`completionTwins`, from the last rebuild), then, for an id the
    /// merged coursework holds, the card its own `linkedID` names. A draft
    /// on the Gradescope half of a Canvas+Gradescope pair still finds the
    /// one card the student sees.
    func shownAssignment(forItemID itemID: String) -> Assignment? {
        let shown = assignments + laterAssignments + assessments
        if let a = shown.first(where: { $0.id == itemID }) { return a }
        if let a = shown.first(where: { $0.linkedID == itemID }) { return a }
        if let survivor = completionTwins.first(where: { $0.value.contains(itemID) })?.key,
           let a = shown.first(where: { $0.id == survivor }) { return a }
        if let source = mergedCoursework.first(where: { $0.id == itemID }), let linked = source.linkedID,
           let a = shown.first(where: { $0.id == linked || $0.linkedID == linked }) { return a }
        return nil
    }

    func rebuildDashboardItems(now: Date = Date()) {
        // Found afresh by the collapse passes below (`carryCompletion`), so a
        // pair that no longer exists is not cleared with an unrelated card.
        completionTwins = [:]
        updateCanvasCourseIDCache()
        refreshArchiveState(now: now)
        let recurringAssignments = effectiveRecurringTasks.flatMap { $0.upcomingAssignments() }
        let manualItems = manualAssignments.map { $0.asAssignment() }
        // Canvas contributes graded assignments plus anything that reads as an
        // assessment (quizzes/exams), plus — for any course the student
        // hasn't explicitly excluded via Settings — its dated calendar
        // events (docs/READINGS_COURSES_PLAN.md), whether those events came in
        // on the ICS feed or were imported from a probed course's Modules page
        // (`moduleReadingItems`). Both are `.event`-kind, so
        // `includesAsOptedInContent` gates a module-imported reading exactly
        // the same way it gates a feed one — a course toggled OFF hides its
        // already-imported readings without deleting them from the ledger.
        // Gradescope items are already assignments. `announcementItems`
        // (`.canvasAnnouncement` rows `syncAnnouncements()` extracted from
        // announcement text) are folded in here too, unconditionally rather
        // than behind `includesAsOptedInContent` — they're always
        // `kind: .assignment` (real, if extractor-guessed, coursework, not
        // opt-in calendar content like a reading), so `isAssignment` already
        // admits them below without needing the opt-in gate `.event` items
        // go through.
        //
        // Even before that: one professor's Canvas assignment can itself be
        // described more than once on the ICS feed alone, as several
        // `.canvas` rows, when a section due-date override applies to the
        // student — Canvas's `to_ics` emits one VEVENT per applicable
        // section override rather than one per assignment (see
        // `Assignment.canvasAssignmentID` for the full mechanism). Each of
        // those rows shares the same `canvasAssignmentID` (only recoverable
        // from the URL's `#assignment_<id>` fragment on an override row, since
        // the UID instead carries an unrelated per-override id) but can carry
        // a different `dueAt` — whichever section's date Canvas happened to
        // stamp on that VEVENT — so a PHYS-151-style multi-section lab would
        // otherwise show up as several near-duplicate dashboard rows with
        // different deadlines. `preferredDueDates`, gathered from every
        // Grade Watcher snapshot's `GradeItem.dueAt` (Canvas's assignments
        // API resolves the override that actually applies to THIS student),
        // lets `collapseCanvasOverrides` pick the row matching the real
        // deadline when it's known, or the earliest row otherwise — see that
        // function's doc comment for why earliest, never latest, is the safe
        // default with no grades data yet.
        var preferredDueDates: [String: Date] = [:]
        for snapshot in gradeWatcher.snapshots.values {
            for category in snapshot.categories {
                for item in category.items {
                    if let dueAt = item.dueAt {
                        preferredDueDates[item.id] = dueAt
                    }
                }
            }
        }
        let overrideCollapse = AssignmentDeduplicator.collapseCanvasOverrides(
            canvasItems: canvasItems,
            preferredDueDates: preferredDueDates
        )
        for pair in overrideCollapse.collapses {
            carryCompletion(from: pair.hiddenID, to: pair.survivorID)
        }

        // Next: a professor's Canvas item can itself be described TWICE by
        // Canvas — once on the ICS calendar feed as a `.canvas` row, once on
        // the Modules JSON page as a `.canvasModules` row imported for a
        // readings-opted-in course. Unlike the Canvas ↔ Gradescope pairing
        // below, which merges two *different platforms'* independent
        // postings (each carrying information the other lacks), this is one
        // platform describing one assignment through two APIs — nothing to
        // merge, just a second copy that needs to stop being shown.
        // `AssignmentDeduplicator.collapseCanvasDuplicates` hides the
        // module-side row (id match first, title/due-date heuristic as a
        // fallback for module items whose url — and so
        // `canvasAssignmentID` — a professor's module structure never gave
        // them), leaving the canvas items themselves untouched and
        // `moduleItems` trimmed to its survivors. It runs on
        // `overrideCollapse.canvasItems`, not the raw `canvasItems`, so a
        // section-override row already hidden above can never separately
        // absorb a module row under its own, now-retired id. Running this
        // BEFORE `canvasRelevant`'s filter matters too: a collapsed-away
        // module row must never also reach
        // `AssignmentDeduplicator.matchPairs`/`merge` and get paired against
        // a Gradescope item under its own, now-hidden id.
        let collapse = AssignmentDeduplicator.collapseCanvasDuplicates(
            canvasItems: overrideCollapse.canvasItems,
            moduleItems: moduleReadingItems
        )
        // A collapsed module row's own completion must not silently vanish
        // out from under the student: if the module-side id was already
        // marked done (ticked before the two copies ever collapsed, or
        // auto-filed) and the surviving Canvas-side id hasn't separately
        // been marked, carry the completion over onto the id that's about to
        // be the only one shown.
        for pair in collapse.collapses {
            carryCompletion(from: pair.moduleID, to: pair.canvasID)
        }
        // Section `all_dates` overrides go on after the collapses (which judge
        // by the feed's own dates) and before everything that reads `dueAt`.
        // The student's own edit still outranks the result (`effectiveDueDate`).
        let sectionDatedItems = (collapse.canvasItems + collapse.moduleItems)
            .map(applyingStructuredDueOverride)
        // Facts from the server (`AppState+AppliedFacts.swift`) are judged on
        // what Canvas itself says, so after the section dates and before
        // anything that reads `dueAt`. New-task rows are written to the ledger
        // here; if any were, the announcement rows are re-read and this
        // rebuild runs once more so the new cards are in its pool.
        let factPass = evaluateAppliedFacts(canvasPool: sectionDatedItems, now: now)
        if factPass.wroteRows, !isRebuildingForFactRows {
            isRebuildingForFactRows = true
            if let store = assignmentStore { reloadAnnouncementItems(from: store) }
            rebuildDashboardItems(now: now)
            isRebuildingForFactRows = false
            return
        }
        // A rescheduled row is the pool's copy only, never the ledger's. The
        // student's own edit still outranks it (`effectiveDueDate`; the engine
        // also stood the fact down for an edited row).
        let structuredCanvasItems = sectionDatedItems.map { item in
            factPass.reschedules[item.id].map { Self.applyingFactReschedule(item, to: $0) } ?? item
        }
        // Rows a fact created that the dashboard must not show (undone,
        // withdrawn, switched off) are out of the announcement pool for the
        // rest of this rebuild. The ledger rows stay.
        let announcementItems = self.announcementItems.filter { !factHiddenRowIDs.contains($0.id) }
        let realItems = structuredCanvasItems + gradescopeItems + manualItems
        // Suppression is a presentation collapse, so it carries the same
        // ledger invariant as the Canvas/Modules collapses above: if the user
        // completed the announcement-shaped copy before the structured row
        // arrived, that work must follow the surviving identity.
        //
        // Only between copies of the same day's task: the title heuristic
        // tolerates 21 days against a feed item, which is right for hiding a
        // restatement and wrong for passing a tick along, because "I did the
        // one due the 6th" is not "I did the one due the 20th"
        // (`completionFollows`).
        //
        // Which real item is a find's twin is `announcementRealTwins`, which
        // buckets the real items by course identity once so an announcement
        // scans its own class's items and not all of them. The megaphone's
        // found list asks the same function whether a twin is finished, so
        // the sheet and this loop cannot disagree about what a twin is.
        for twin in Self.announcementRealTwins(of: announcementItems, among: realItems) {
            carryCompletion(from: twin.find.id, to: twin.real.id)
        }
        // Canvas and Ed announcements share this pool (`announcementItems`),
        // so the same task announced in both places, or announced in one and
        // already a Canvas assignment, collapses to one card here. The order
        // fixes which twin survives (`announcementDedupOrder`), and a tick on
        // the one that is hidden follows onto the one that is shown, as in
        // the collapses above.
        //
        // A found exam is a candidate whatever the class's "announcements on
        // dashboard" switch says: that switch is about tasks professors
        // mention in passing, and a midterm is not one. Exams show for every
        // class the student has not hidden (`isCourseSelected`, applied below
        // like everything else).
        //
        // Rows the dashboard is about to keep off it (`isHiddenAnnouncementTask`)
        // are offered last (`announcementDedupOrder(hidden:)`): that is decided
        // after this, and a survivor that has already gone by would take its
        // twin's live copy off the dashboard with it.
        let postDates = announcementPostDates(for: announcementItems)
        let hiddenAnnouncementIDs = Set(announcementItems.filter {
            Self.isHiddenAnnouncementTask(
                $0, dueAt: effectiveDueDate(for: $0), postedAt: postDates.postedAt(for: $0),
                firstSeenAt: postDates.firstSeenAt(for: $0),
                examEnd: registrarExamEnd(for: $0, dueAt: effectiveDueDate(for: $0)), now: now
            )
        }.map(\.id))
        let announcementResolution = Self.resolvingAnnouncementDuplicates(
            Self.announcementDedupOrder(announcementItems.filter {
                Self.announcementDashboardPlacement(for: $0) == .main
                    && ($0.isFoundExam || announcementAssignmentsOnDashboard(for: $0.course))
            }, hidden: hiddenAnnouncementIDs),
            against: realItems
        )
        for pair in announcementResolution.absorbed + announcementResolution.displaced
        where Self.completionFollows(from: pair) {
            carryCompletion(from: pair.hiddenID, to: pair.survivorID)
        }
        let mainAnnouncementItems = announcementResolution.survivors
        // Undated feed exams a dated twin took the place of: out of the pool
        // below, so the card is the one with the date. The ledger rows are
        // untouched, and they come back the moment the twin goes.
        let displacedFeedIDs = Set(announcementResolution.displaced.map(\.hiddenID))
        let secondaryAnnouncementItems = Self.filteringAnnouncementDuplicates(
            Self.announcementDedupOrder(announcementItems.filter {
                Self.announcementDashboardPlacement(for: $0) == .find
            }),
            against: realItems + mainAnnouncementItems
        )

        let canvasPool = structuredCanvasItems.filter { !displacedFeedIDs.contains($0.id) } + mainAnnouncementItems
        let gradescopePool = gradescopeItems.filter { !displacedFeedIDs.contains($0.id) }
        // A found exam is admitted outright. Its kind is `.event` when the
        // syllabus found it, and a course whose readings are switched off
        // (`includesAsOptedInContent`) or a title the assessment regex does
        // not know ("Test 2") would otherwise drop it here.
        let canvasRelevant = canvasPool.filter {
            $0.isAssignment || Self.isAssessment($0) || $0.isFoundExam || includesAsOptedInContent($0)
        }
        // Collapse anything a professor posted on BOTH Canvas and Gradescope
        // (same course, matching title/due date — see `AssignmentDeduplicator`)
        // into a single Canvas-anchored item before it ever reaches the
        // dashboard buckets below.
        // Pairings already on the ledger are honored before the live heuristic
        // re-runs, so a merge survives a professor moving one platform's due
        // date out of the heuristic's tolerance; this rebuild's pairings are
        // written back so the merge is durable from here on.
        let storedPairings = assignmentStore?.confirmedPairings() ?? []
        let pairings = AssignmentDeduplicator.matchPairs(
            canvasItems: canvasRelevant,
            gradescopeItems: gradescopePool,
            confirmedPairings: storedPairings
        )
        assignmentStore?.recordPairings(pairings)
        // `merge(pairs:)` collapses exactly the pairs just resolved and runs no
        // heuristic. This used to pass them back as `confirmedPairings`, which
        // are only the first step of `matchPairs`, so the whole pairing scan
        // ran a second time over every unmatched item.
        let dedupedCoursework = AssignmentDeduplicator.merge(
            canvasItems: canvasRelevant,
            gradescopeItems: gradescopePool,
            pairs: pairings
        )
        mergedCoursework = dedupedCoursework
        let allItems = (dedupedCoursework + recurringAssignments + manualItems)
            .sorted(by: Self.byDueDate)

        // `mergedCoursework` is assigned above, *before* this filter, and that
        // ordering is what keeps archiving from being deletion: the Done tab
        // reads that pool, so a semester the student put away is still their own
        // history. Only the dashboard buckets below lose it — and, through them,
        // `reschedule()`, which is driven by exactly these arrays.
        let archivedTermSet = Set(archivedTerms)
        // Per-course archive stamps, for items carrying neither a term nor a due
        // date — see `withinTermCap`. Read from the preferences store rather
        // than derived from the pool: the stamp is the record of what the
        // student archived, and an undated leftover is exactly the item whose
        // own fields can't reproduce it.
        var archivedCourseTerms: [String: Term] = [:]
        for key in coursePreferences.archivedCourseKeys {
            archivedCourseTerms[key] = coursePreferences.archivedTerm(for: key)
        }
        // These two lists are the sheet's *input*, deliberately not filtered by
        // `isHiddenAnnouncementTask`: the megaphone judges them at display time
        // (`announcementFoundItems(now:)`, which asks the rule of the date each
        // card shows), so the page keeps a past row the sheet will not show
        // (`AnnouncementSheetTests`). The one rule is asked there, at the sheet,
        // and in `live` above for the dashboard; filtering here too would be
        // the same rule one level early. (`isExpired` stays as it was on this
        // line for an `.event` the announcement rule does not judge.)
        let isVisibleAnnouncement: (Assignment) -> Bool = { item in
            !self.isCompleted(item)
                && !Self.isTooOld(item, now: now)
                && self.isCourseSelected(item.course)
                && !Self.isExpired(item, now: now)
                && !self.archivedAssignmentIDs.contains(item.id)
                && Self.withinTermCap(
                    item,
                    now: now,
                    archivedTerms: archivedTermSet,
                    archivedCourseTerms: archivedCourseTerms
                )
        }
        // The megaphone's found list is built from this
        // (`announcementFoundItems`, which also leaves out what
        // `isHiddenAnnouncementTask` keeps off the dashboard).
        // Since 2026-10-18 it takes an exam out of the syllabus as well: it
        // was found in no announcement, and an earlier version left it off
        // because a row with no post behind it opened to nothing and counted
        // as an unread find, but the owner wants every exam the class has
        // found in one place, rendered as the exam card it is on the
        // dashboard (whose "from syllabus" line says where it came from).
        //
        // A find whose real twin is already finished is left out
        // (`announcementFindsWithFinishedTwin`), decided here and not earlier
        // because the carries above may have just finished a twin. Display
        // only: the find's own ledger row and completion are untouched.
        let findsWithFinishedTwin = Self.announcementFindsWithFinishedTwin(
            announcementItems, among: realItems, isFinished: { self.isCompleted($0) }
        )
        announcementFindsWithFinishedTwinIDs = findsWithFinishedTwin
        announcementPageItems = announcementItems
            .filter { !findsWithFinishedTwin.contains($0.id) && isVisibleAnnouncement($0) }
            .sorted(by: Self.byDueDate)
        announcementFinds = secondaryAnnouncementItems
            .filter(isVisibleAnnouncement)
            .sorted(by: Self.byDueDate)
        // The plain-announcement list follows the same class selection, so
        // hiding or deleting a class (both end in a rebuild) takes its
        // announcements off the sheet in the same pass.
        refreshAnnouncementRecordsOnPage()
        let beforeBacklog = allItems.filter { item in
            !isCompleted(item)
                // Dismissed in Canvas's Planner: off todo and all, still in the
                // ledger. After `isCompleted` on purpose, so finished work the
                // student also dismissed still reaches prev.
                && !structuredDismissedItemIDs.contains(item.id)
                && !Self.isTooOld(item, now: now)
                && isCourseSelected(item.course)          // class picker
                // The per-row archive stamp. Authoritative, because it was
                // resolved against `firstSeen` at the moment the student
                // confirmed — evidence the value type below simply doesn't
                // carry.
                && !archivedAssignmentIDs.contains(item.id)
                // And the term-level bound, for items that never got a row:
                // recurring occurrences are generated fresh on every rebuild.
                && Self.withinTermCap(
                    item,
                    now: now,
                    archivedTerms: archivedTermSet,
                    archivedCourseTerms: archivedCourseTerms
                )
        }

        // The sign-up backlog (`SignupBacklog`): a new student's first sync
        // lists every assignment the semester ever had, and the ones already
        // more than a week overdue at sign-up are withheld here rather than
        // opening the dashboard on a wall of red. This is the one place the
        // rule is applied to the dashboard, so todo, all, the menu bar and the
        // widget snapshot (all built from `incomplete` below) follow it
        // together. It sits after `mergedCoursework` was assigned, like the
        // archive filter above, which is what keeps this a display rule and
        // not deletion: a finished item is never hidden by it and reaches the
        // prev tab through that pool regardless. The count is of what the rule
        // matches among otherwise-visible work, so the prev tab's "N hidden"
        // line is honest, and it is computed even while the student has chosen
        // to see everything (the line then offers "hide").
        recordSignupBacklogAtFirstFeedIfNeeded(now: now)
        let backlog = decidedSignupBacklog
        let backlogMatches: [Assignment] = backlog.map { rule in
            beforeBacklog.filter { rule.hides($0, isFinished: false) }
        } ?? []
        if signupBacklogHiddenCount != backlogMatches.count {
            signupBacklogHiddenCount = backlogMatches.count
        }
        let incomplete: [Assignment]
        if signupBacklogRevealed || backlogMatches.isEmpty {
            incomplete = beforeBacklog
        } else {
            let withheld = Set(backlogMatches.map(\.id))
            incomplete = beforeBacklog.filter { !withheld.contains($0.id) }
        }

        // First-launch submission hold. An overdue `.canvas`/`.canvasModules`
        // item is a *guess* — "still owed" — until something has actually
        // asked Canvas whether it was turned in, and on a fresh install
        // nothing has: the dashboard's first frame comes from the ICS feed
        // alone, while Grade Watcher's per-course fetch (the thing that
        // actually knows submission state) runs afterwards, one course at a
        // time. Held items are pulled out into `awaitingCanvasCheck` instead
        // of reaching `assessments`/`assignments`/`laterAssignments` below,
        // so a brand-new student's first impression is "checking Canvas",
        // not a page of debts they may have already cleared.
        //
        // Deliberately does not touch `mergedCoursework` (assigned above,
        // before this filter runs) or anything upstream of `incomplete` —
        // the Done tab, completion bookkeeping and archiving all already
        // ran, and a held item is simply absent from the dashboard rather
        // than miscategorized within it. See `isCanvasSubmissionVerified`
        // for the full per-course rule and its escape hatches.
        //
        // Skipped outright under fixture data: preview/demo mode has no live
        // grade fetch behind it (`canUseGradeWatcher` is unconditionally
        // `true` there for that exact reason), and there is no real "first
        // launch" moment to protect a reviewer from.
        let verifiedIncomplete: [Assignment]
        if isUsingFixtureData {
            awaitingCanvasCheck = []
            verifiedIncomplete = incomplete
        } else {
            let courseIDs = canvasCourseIDs()
            let siteIDsByCode = Dictionary(grouping: courseIDs.keys) { courseIDs[$0]! }
            let checkedSites = Set(gradeWatcher.lastRefreshOutcomes.keys)
                .union(gradeWatcher.snapshots.keys)
            let observedCourses = assignmentStore?.coursesWithCanvasSubmissionObservation() ?? []
            let gradeWatcherUsable = canUseGradeWatcher
            var held: [Assignment] = []
            var visible: [Assignment] = []
            for item in incomplete {
                let isOverdueCanvasItem = (item.source == .canvas || item.source == .canvasModules)
                    && (item.dueAt.map { $0 < now } ?? false)
                guard isOverdueCanvasItem else {
                    visible.append(item)
                    continue
                }
                if Self.isCanvasSubmissionVerified(
                    course: item.course,
                    siteIDs: siteIDsByCode[item.course] ?? [],
                    checkedSiteIDs: checkedSites,
                    observedCourses: observedCourses,
                    gradeWatcherUsable: gradeWatcherUsable,
                    launchedAt: launchedAt,
                    now: now
                ) {
                    visible.append(item)
                } else {
                    held.append(item)
                }
            }
            awaitingCanvasCheck = held
            verifiedIncomplete = visible

            // Safety valve: `updateSubmissionState()` already calls
            // `rebuildDashboardItems()` again at the end of every grade
            // refresh, success or failure, which is what releases the hold
            // in the normal case as each course's fetch completes. This
            // timer only matters when that never happens at all — an
            // expired session nobody has reconnected yet, or Grade Watcher
            // failing before producing a single outcome — so held items
            // don't sit there past `submissionHoldWindow` regardless.
            // `holdReleaseScheduled` caps this at one pending timer per
            // launch; without it, every rebuild while anything is held would
            // schedule its own five-minute timer.
            if !held.isEmpty, !holdReleaseScheduled {
                holdReleaseScheduled = true
                let deadline = launchedAt.addingTimeInterval(Self.submissionHoldWindow)
                Task { @MainActor [weak self] in
                    let remaining = deadline.timeIntervalSinceNow
                    if remaining > 0 {
                        try? await Task.sleep(for: .seconds(remaining))
                    }
                    guard let self else { return }
                    self.holdReleaseScheduled = false
                    self.rebuildDashboardItems()
                }
            }
        }

        // The per-class "items with nothing to submit" toggle
        // (`CoursePreferences.nothingToSubmitEnabled`): off for a course, an
        // `.event` item (reading, lecture, calendar event, a preparation task
        // found in an announcement) or a Canvas assignment cached as requiring
        // no submission is not shown. This is the one place its "hidden, not
        // just silent" promise is enforced; see `coursework` below for the
        // full reasoning. A closure so the `coursework` filter and any other
        // caller share one definition.
        //
        // A found exam passes whatever the switch says. A syllabus exam is
        // `.event` (a sitting, nothing to hand in) and would be the first thing
        // the switch hid, but the switch is for readings and check-ins: an
        // exam that vanished from a class because its "nothing to submit" box
        // was unticked would read as the app losing the midterm.
        let passesNothingToSubmitGate: (Assignment) -> Bool = { item in
            item.isFoundExam
                || self.coursePreferences.nothingToSubmitEnabled(item.course)
                || !(item.kind == .event || self.requiresNoSubmission(item))
        }

        // Announcement-derived tasks whose date has passed leave the
        // dashboard here, before any bucket below is built, and appear
        // nowhere: not todo, not all, not prev (a finished one reaches prev
        // through the completed pool, which this never looks at). So do an
        // undated one a week after its post and a same-day "be there"
        // reminder. They are not `isExpired`'s "gone the moment it
        // happens", and they are not parked in prev as "past" either, which is
        // what this used to do and what filled the owner's prev with tasks
        // already taken. They go by the date the card shows (the student's
        // edit, if any), so moving a task into the future brings it back. The
        // ledger rows are untouched. See `isHiddenAnnouncementTask`.
        let live = verifiedIncomplete.filter {
            !Self.isHiddenAnnouncementTask(
                $0, dueAt: effectiveDueDate(for: $0), postedAt: postDates.postedAt(for: $0),
                firstSeenAt: postDates.firstSeenAt(for: $0),
                examEnd: registrarExamEnd(for: $0, dueAt: effectiveDueDate(for: $0)), now: now
            )
        }

        // `.event` items never land in Assessments even when their title
        // matches the exam/quiz regex (`isAssessment` is title-based, and a
        // readings-course opt-in can surface something titled e.g. "Reading
        // quiz prep") — they're opted-in content, always coursework.
        // The announcement finds that have passed are already out of `live`
        // (`isHiddenAnnouncementTask`), which is the one rule for a task found
        // in a post; `isExpired` is the event rule alone. A real Canvas or
        // Gradescope quiz is never matched by either, so its overdue behaviour
        // is unchanged.
        assessments = live.filter { $0.kind != .event && Self.isAssessment($0) }

        // Near (overdue + this week) and later partition the coursework with no
        // gap, so nothing incomplete is silently dropped. An `.event` (reading,
        // lecture, exam date) has nothing to submit, so once its due time has
        // passed it isn't "overdue" — it's just gone from the dashboard (see
        // `isExpired`, the `.event` rule; an announcement find is `live`'s).
        let coursework = live
            .filter { $0.kind == .event || !Self.isAssessment($0) }
            .filter { !Self.isExpired($0, now: now) }
            // The per-class "items with nothing to submit" toggle
            // (`CoursePreferences.nothingToSubmitEnabled`) — this is the one
            // place its "hidden, not just silent" promise is actually
            // enforced. Off for a course, an `.event` item (reading,
            // lecture, calendar event) or a Canvas assignment cached as
            // requiring no submission is dropped from the pool these two
            // buckets are built from, not merely left unreminded — the
            // owner's device pass is exactly why: flipping the old
            // reminder-only toggle left the item sitting on the dashboard,
            // which read as broken. `RecurringTask` occurrences deliberately
            // pass through this filter untouched (`kind: .assignment`,
            // `requiresNoSubmission` false — see `NotificationScheduler`'s
            // matching gate for why hiding a student's own recurring task
            // would read as data loss rather than a quieter reminder). The
            // `assessments` bucket above is built from `incomplete` BEFORE
            // this filter runs, so an exam date is never hidden by a
            // notifications toggle either. Ripple: `NotificationScheduler`
            // never has to gate a hidden item — it only ever plans from
            // `vm.items`, which `DashboardViewModel` builds from these two
            // arrays, so an item dropped here simply never reaches it.
            .filter(passesNothingToSubmitGate)
        assignments = coursework.filter { Self.isNearOrOverdue($0, now: now) }
        laterAssignments = coursework.filter { !Self.isNearOrOverdue($0, now: now) }
        // Stale edited due dates go here, once the pool for this rebuild is
        // known; `pruneDueDateEdits` holds the rule and its guards. Before the
        // snapshot below so the widget never publishes an edit that was just
        // dropped.
        //
        // Announcement rows come from the ledger and not from `announcementItems`:
        // that array drops the rows of a post Canvas stopped returning (they are
        // flagged gone and hidden), and an edit on a hidden row is a student's
        // fact about a task that comes back when the post does. Only a row that
        // has left the ledger altogether should lose its edit. The store is the
        // source of the whole ledger because `isAgedOut` exempts these rows, so
        // "in the store" and "left the ledger" are the same question.
        let announcementLedgerRows = assignmentStore?.assignments(source: .canvasAnnouncement)
            ?? announcementItems
        pruneDueDateEdits(
            against: canvasItems + gradescopeItems + moduleReadingItems + announcementLedgerRows
                + recurringAssignments + manualItems
        )
        publishWidgetSnapshot()
        // Last, after the lists the badge reads are all assigned, and once
        // for the whole rebuild (it assigns only when the number changed).
        refreshAnnouncementBadge(now: now)
    }

    /// The widget's five soonest dated items, from the same arrays the
    /// dashboard shows. A function of its own so a test can read what would be
    /// published, since `WidgetSnapshotStore` is inert under the test runner.
    ///
    /// Both halves of what a card shows are applied here, because the widget is
    /// a separate process that cannot ask `AppState`: the date is the student's
    /// edited one when they edited it (`effectiveDueDate(for:)`, which also
    /// decides what is dated and in what order, so a card moved to next week
    /// sorts as next week), and the class is the name the student gave it, or
    /// "Misc" for a blank one (`displayCourse(overrides:)`, the same call the
    /// cards make). The widget's own ledger fallback (`LedgerWidgetReader`)
    /// already applies the rename; publishing the raw code here meant the
    /// widget's name for a class changed depending on which path built it.
    func widgetNextDueItems() -> [WidgetItem] {
        let overrides = courseNameOverrides
        let dated: [(assignment: Assignment, due: Date)] = (assignments + assessments + laterAssignments)
            // A cancelled item is not "next due" (`isFactCancelled`).
            .filter { !isFactCancelled($0) }
            .compactMap { assignment in
                effectiveDueDate(for: assignment).map { (assignment, $0) }
            }
        return dated
            .sorted { lhs, rhs in
                lhs.due == rhs.due ? lhs.assignment.id < rhs.assignment.id : lhs.due < rhs.due
            }
            .prefix(5)
            .map {
                WidgetItem(
                    title: $0.assignment.title,
                    course: $0.assignment.displayCourse(overrides: overrides),
                    dueAt: $0.due
                )
            }
    }

    /// Publishes the "next due" snapshot to the shared App Group container and
    /// asks WidgetKit to refresh. The widget extension is a separate process
    /// that can't read AppState, so this file is the bridge. Cheap (a few items
    /// as JSON) and safe when the App Group isn't configured (the store no-ops).
    /// Internal rather than `private` so `setDueDateEdit` (in
    /// `AppState+DueDateEdits.swift`) can republish when a date is edited.
    func publishWidgetSnapshot() {
        let now = Date()
        WidgetSnapshotStore.write(WidgetSnapshot(items: widgetNextDueItems(), generatedAt: now,
                                                 friendsToday: widgetFriendsToday(now: now)))
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    #if DEBUG
    /// Loads fake assignments (the preview fixtures) into the live store so the
    /// UI can be exercised without connecting a real Canvas account.
    func loadSampleData() {
        canvasItems = SampleData.items().map(\.assignment)
        completedAssignmentIDs = []
        completionDates = [:]
        rebuildDashboardItems()
    }
    #endif

    /// Marks `assignment` done. When it's a merged cross-platform item
    /// (`linkedID` set — see `AssignmentDeduplicator`), also marks its
    /// Gradescope counterpart done directly, so completion stays correct for
    /// both identities even if a later sync no longer matches the pair.
    ///
    /// If a swipe already committed this completion (`commitCompletion`), the
    /// ledger holds it and the sync log has it, and this does neither again:
    /// no second write, no second change record, and the timestamp stays the
    /// moment of the swipe. It still reads the completion back and rebuilds,
    /// which is what takes the card off the list. The committed mark is only
    /// honoured if the ledger confirms the completion is there, so a stale
    /// mark (the card left before its animation ended, the completion cleared
    /// since by another path) falls through to the full write.
    func markCompleted(_ assignment: Assignment, at date: Date = Date()) {
        var touched: Set<String> = [assignment.id]
        if let linkedID = assignment.linkedID { touched.insert(linkedID) }
        releaseStructuredCompletionOverride(ids: touched)
        let alreadyCommitted = committedCompletionIDs.remove(assignment.id) != nil
            && assignmentStore?.completionRecord()?.ids.contains(assignment.id) == true
        if !alreadyCommitted { recordSyncChange(.completion, ids: Array(touched)) }

        guard let store = assignmentStore else {
            applyCompletionInMemory(touched, at: date)
            rebuildDashboardItems()
            return
        }
        // The ledger is where completion actually lives. Both the tapped item
        // and, for a merged cross-platform pair, its counterpart are passed as
        // prototypes: `touched` already contains the counterpart's id, but only
        // the tapped item is in hand, so without resolving the other out of the
        // pools it would get a blank completion-only row — a durable record of
        // a completion with no idea what was completed. This also covers work
        // no feed reconciles at all, a manual or recurring task, which would
        // otherwise be dropped for want of a row.
        if !alreadyCommitted {
            store.setCompleted(ids: touched, at: date, prototypes: rowsNeededToComplete(assignment))
        }
        reloadCompletionFromLedger()
        rebuildDashboardItems()
    }

    /// The write half of a swipe, made the instant the swipe is accepted and
    /// before the card starts to leave: the completion goes to the ledger and
    /// the sync log, and nothing else happens. No published property changes,
    /// no dashboard rebuild, no reminder re-plan, so the card is still on the
    /// list for its exit animation, and `markCompleted` follows when the
    /// animation ends to do the rest.
    ///
    /// This is the fix for a completion shown to the student and lost if the
    /// process ended in the 0.38 seconds before that write (hardening plan
    /// 2026-10-25, B10: UCR-14). The wrong fix is to call `markCompleted`
    /// first: it saves and rebuilds in one go, and the rebuild takes the card
    /// off the list at once, with the animation it was built around.
    ///
    /// Returns whether the completion is on disk. False without a ledger or
    /// when the save failed, and then nothing is marked committed, so
    /// `markCompleted` writes it in full as it always did.
    @discardableResult
    func commitCompletion(_ assignment: Assignment, at date: Date = Date()) -> Bool {
        guard let store = assignmentStore else { return false }
        var touched: Set<String> = [assignment.id]
        if let linkedID = assignment.linkedID { touched.insert(linkedID) }
        releaseStructuredCompletionOverride(ids: touched)
        guard store.setCompleted(ids: touched, at: date, prototypes: rowsNeededToComplete(assignment)) else {
            return false
        }
        recordSyncChange(.completion, ids: Array(touched), at: date)
        committedCompletionIDs.insert(assignment.id)
        return true
    }

    /// Un-ticks `assignment`, and every hidden twin that stood in for it.
    ///
    /// The card is often several ledger ids (`completionTwins`), and a tick
    /// on any of them shows on the card (`carryCompletion`), so clearing only
    /// the card's own id left the hidden copy ticked and the rebuild at the
    /// end of this method put the tick straight back: the student saw the
    /// card flick off and on. The sync stamp stays on the ids the student
    /// actually touched, which is what the other device is told.
    func markActive(_ assignment: Assignment) {
        var touched: Set<String> = [assignment.id]
        if let linkedID = assignment.linkedID { touched.insert(linkedID) }
        committedCompletionIDs.subtract(touched)
        recordSyncChange(.completion, ids: Array(touched))
        let cleared = CompletionTwins.closure(of: touched, twins: completionTwins)

        guard assignmentStore != nil else {
            // Same session-only degradation as `applyCompletionInMemory`: with
            // no store there is nowhere for the un-tick to be recorded either.
            completedAssignmentIDs.subtract(cleared)
            for id in cleared { completionDates[id] = nil }
            overrideStructuredCompletionIfItWasTheOnlyReason(assignment, ids: cleared)
            rebuildDashboardItems()
            return
        }
        assignmentStore?.setCompleted(ids: [], at: nil, clearing: cleared)
        reloadCompletionFromLedger()
        overrideStructuredCompletionIfItWasTheOnlyReason(assignment, ids: cleared)
        rebuildDashboardItems()
    }

    /// The item plus its cross-platform counterpart.
    ///
    /// Completing a merged item marks both ids, but only the item the user
    /// tapped is in hand — the counterpart is just a `linkedID`. Where the pools
    /// came from a sync both already have rows and this changes nothing. Where
    /// they didn't — preview mode and sample data assign `canvasItems` /
    /// `gradescopeItems` directly, and preview mode is the path App Store
    /// reviewers use because they can't pass Penn SSO — the counterpart has no
    /// row, and half the merge comes back undone on the next launch.
    private func rowsNeededToComplete(_ assignment: Assignment) -> [Assignment] {
        guard let linkedID = assignment.linkedID else { return [assignment] }
        let counterpart = (gradescopeItems + canvasItems).first { $0.id == linkedID }
        return [assignment] + (counterpart.map { [$0] } ?? [])
    }

    /// The no-ledger fallback path — reachable only when even an in-memory store
    /// could not be created, where the app degrades to its pre-ledger behaviour
    /// and completion is session-only. Nothing persists here because there is
    /// nowhere left to persist to; `AssignmentStore.makeDefault()` records why
    /// in `storageFailureReason`, and Settings says so out loud rather than
    /// letting it look like it worked.
    private func applyCompletionInMemory(_ ids: Set<String>, at date: Date) {
        completedAssignmentIDs.formUnion(ids)
        for id in ids { completionDates[id] = date }
    }

    /// Re-derives the completion read models from the ledger.
    ///
    /// The mutators above update the published sets optimistically first, then
    /// call this: with a store, the ledger's answer replaces the optimistic one
    /// so the two can never drift; without one (store creation failed — see
    /// `assignmentStore`), the optimistic values stand and completion is
    /// session-only, which is the same degradation the rest of the ledger has.
    ///
    /// A ledger that cannot be read answers nil, and then nothing changes: the
    /// sets keep what they hold. Taking that for "no completions" overwrote the
    /// student's finished work with an empty set and reopened every card,
    /// though every row was intact on disk.
    func reloadCompletionFromLedger() {
        guard let record = assignmentStore?.completionRecord() else { return }
        completedAssignmentIDs = record.ids
        completionDates = record.dates
    }



    /// True if EITHER platform reports this done: this item's own submitted
    /// flag/manual completion, its cross-platform counterpart's manual
    /// completion (`linkedID` — e.g. the user completed the Gradescope copy
    /// before the two were ever merged), Canvas's own submission
    /// side-channel (`submittedCanvasAssignmentIDs`), or — the newest clause —
    /// `isAutoFiledNoSubmission`, which files a past-due no-submission
    /// assignment as done from the persisted cache even between grade
    /// refreshes. Routing that through here rather than a separate OVERDUE
    /// filter is deliberate: it means a no-submission item that has passed
    /// its due time lands in Done exactly like the snapshot-driven auto-file
    /// (`autoSubmittedNoSubmissionIDs`, applied in `updateSubmissionState`)
    /// eventually does on refresh — it does not silently vanish from the
    /// dashboard, which would read as data loss rather than as "nothing was
    /// ever expected here." A trailing clause covers a `.canvasModules` row
    /// whose own `canvasAssignmentID` is nil (no `/assignments/<id>` url to
    /// derive it from) but that `resolvedCanvasAssignmentIDs` — built each
    /// refresh by `SubmissionMatcher`'s title/due-date match against Grade
    /// Watcher's listing — resolved anyway.
    func isCompleted(_ assignment: Assignment) -> Bool {
        if assignment.submitted || completedAssignmentIDs.contains(assignment.id) { return true }
        if let linkedID = assignment.linkedID, completedAssignmentIDs.contains(linkedID) { return true }
        // Canvas's own structured say-so (planner tick, module requirement):
        // done on the card without the student's `userCompleted` ever being set.
        // Unless the student has since marked it active again: that un-tick
        // must outlast the next rebuild (`structuredCompletionOverrides`).
        // The wrong fix was removing the id from the structured set, which
        // the very next run would re-add from the same planner tick.
        if structuredCompletedItemIDs.contains(assignment.id),
           !structuredCompletionOverrides.contains(assignment.id) { return true }
        if let linkedID = assignment.linkedID, structuredCompletedItemIDs.contains(linkedID),
           !structuredCompletionOverrides.contains(linkedID) { return true }
        if let canvasID = assignment.canvasAssignmentID,
           submittedCanvasAssignmentIDs.contains(canvasID) {
            return true
        }
        if let resolved = resolvedCanvasAssignmentIDs[assignment.id],
           submittedCanvasAssignmentIDs.contains(resolved) {
            return true
        }
        if isAutoFiledNoSubmission(assignment) { return true }
        return false
    }

    /// True when Canvas alone keeps this item completed: it would still read
    /// done with the student's own tick and the structured (planner / module)
    /// completion both ignored, because Canvas says it was turned in
    /// (`assignment.submitted`, or its id in `submittedCanvasAssignmentIDs`,
    /// directly or through `resolvedCanvasAssignmentIDs`) or because it is
    /// auto-filed as "nothing to submit".
    ///
    /// Why it exists: a swipe to active cannot outrank Canvas saying the work
    /// was turned in. `markActive` clears the student's tick, but
    /// `overrideStructuredCompletionIfItWasTheOnlyReason` withdraws the
    /// override again in exactly this case, so `isCompleted` stays true. Before
    /// this the prev tab offered the swipe anyway, it silently did nothing, and
    /// the card hung mid-swipe. The wrong fix is letting the override beat a
    /// submission: it would hide a later genuine Canvas completion.
    func completionIsLockedByCanvas(_ assignment: Assignment) -> Bool {
        if assignment.submitted { return true }
        if let canvasID = assignment.canvasAssignmentID,
           submittedCanvasAssignmentIDs.contains(canvasID) { return true }
        if let resolved = resolvedCanvasAssignmentIDs[assignment.id],
           submittedCanvasAssignmentIDs.contains(resolved) { return true }
        return isAutoFiledNoSubmission(assignment)
    }

    /// True when Canvas has told Grade Watcher this Canvas assignment expects
    /// no online submission — the fact the dashboard card's "nothing to
    /// submit" caveat shows, and one of the two conditions
    /// `CoursePreferences.nothingToSubmitEnabled` (2026-08-27's merged
    /// toggle) gates hiding and reminders on for.
    ///
    /// Reads the persisted cache (`noSubmissionCanvasAssignmentIDs`) rather
    /// than the live Grade Watcher snapshots, on purpose: the cache is what
    /// survives a relaunch between grade refreshes, and this is the one
    /// question ("does this even take a submission?") that should still have
    /// an answer before the first fetch of a new session lands. False for
    /// anything that isn't a true Canvas assignment — `canvasAssignmentID` is
    /// nil for manual work, quizzes, discussions and events by design (see
    /// its own doc comment), which is exactly the scope this caveat and the
    /// per-class toggle are meant to have.
    func requiresNoSubmission(_ assignment: Assignment) -> Bool {
        assignment.canvasAssignmentID.map { noSubmissionCanvasAssignmentIDs.contains($0) } ?? false
    }

    /// True when Canvas says this no-submission assignment is handed in on
    /// paper (`onPaperCanvasAssignmentIDs`): the card may then say "in class".
    func submitsOnPaper(_ assignment: Assignment) -> Bool {
        guard requiresNoSubmission(assignment), let id = assignment.canvasAssignmentID else { return false }
        return onPaperCanvasAssignmentIDs.contains(id)
    }

    /// True when Canvas lists an external tool as this assignment's only
    /// submission type (`externalToolCanvasAssignmentIDs`).
    func isExternalTool(_ assignment: Assignment) -> Bool {
        assignment.canvasAssignmentID.map { externalToolCanvasAssignmentIDs.contains($0) } ?? false
    }

    /// The cache-backed, works-offline twin of `autoSubmittedNoSubmissionIDs`
    /// below. That function only ever runs as part of a live grade refresh —
    /// it writes durable ledger state (`applySubmissionState`) once one
    /// lands — which left a window between refreshes where a Canvas
    /// assignment past its due time and known to need no submission still
    /// sat in OVERDUE, showing as "late" for something that was never
    /// submittable in the first place. Same owner's rule as that function's
    /// doc comment: an "attend the session" assignment can't be late, and
    /// once its moment has passed it belongs with finished work. This
    /// predicate answers that immediately, from `noSubmissionCanvasAssignmentIDs`
    /// (populated on the last refresh, persisted since, available offline)
    /// rather than waiting for the next one — `isCompleted` calls it directly
    /// so a no-submission assignment never renders as overdue even in that
    /// window.
    ///
    /// Undated items never auto-file — nothing has "passed" without a due
    /// time to compare against. Pre-due reminders are unaffected: a lead-time
    /// reminder only ever fires before `dueAt`, at which point this predicate
    /// is still false by construction (`dueAt < now` cannot hold yet).
    func isAutoFiledNoSubmission(_ assignment: Assignment, now: Date = Date()) -> Bool {
        guard let canvasID = assignment.canvasAssignmentID,
              noSubmissionCanvasAssignmentIDs.contains(canvasID),
              let dueAt = assignment.dueAt
        else { return false }
        return dueAt < now
    }

    /// Recomputes `submittedCanvasAssignmentIDs` from the Grade Watcher snapshots'
    /// submission side-channel and rebuilds the dashboard. Called after any grade
    /// refresh. Reads every fetched course's submissions (Grade Watcher only
    /// fetches selected courses, which is exactly the set the dashboard shows).
    func updateSubmissionState() {
        // Captured before the merge below so "Turned in ✓" notifications can
        // diff against what was true a moment ago, not what's about to be true.
        let previousSubmittedIDs = submittedCanvasAssignmentIDs

        var ids: Set<String> = []
        for snapshot in gradeWatcher.snapshots.values {
            for submission in snapshot.submissions where submission.indicatesSubmitted {
                ids.insert(submission.assignmentID)
            }
        }

        // A `.canvasModules` row can't always derive its own Canvas
        // assignment id structurally (`Assignment.canvasAssignmentID` needs a
        // `/assignments/<id>` url, and a module can list an assignment by a
        // bare content id Canvas never resolved into one). Grade Watcher's
        // per-course category listing names every real assignment in the
        // course regardless, so `SubmissionMatcher` gets a shot at matching
        // such a row by title/due date before falling back to "not
        // submitted." Keyed by course code — `gradeWatcher.snapshots` is
        // keyed by Canvas course id, and `canvasCourseIDs()` (not the
        // one-id-per-code `canvasCourseIDsByCode`) is what covers a code with
        // more than one Canvas site, so a submission sitting on the second
        // site is still found.
        let courseIDsToKeys = canvasCourseIDs()
        var gradeItemsByCourse: [String: [GradeItem]] = [:]
        for (courseID, snapshot) in gradeWatcher.snapshots {
            guard let courseKey = courseIDsToKeys[courseID] else { continue }
            gradeItemsByCourse[courseKey, default: []].append(contentsOf: snapshot.categories.flatMap(\.items))
        }
        let fallback = SubmissionMatcher.fallbackCanvasAssignmentIDs(
            rows: canvasItems + moduleReadingItems,
            gradeItemsByCourse: gradeItemsByCourse
        )
        // Merged, not replaced — see `resolvedCanvasAssignmentIDs`'s own doc
        // comment for why a course this refresh didn't reach must keep its
        // last resolution rather than lose it.
        resolvedCanvasAssignmentIDs.merge(fallback) { _, new in new }

        // What THIS refresh actually saw Canvas report as submitted — captured
        // before the auto-submitted and ledger merges below, because it is the
        // only set "Turned in ✓" may ever notify from. Ids that enter the
        // submitted state any other way (the deadline-passed auto set, a
        // ledger row synced in from another device via CloudKit) are state,
        // not news: the device that first observed a real submission already
        // announced it, and announcing a merge re-reads someone's work back
        // to them as if it just happened.
        let observedSubmitted = ids
        // Assignments Canvas expects nothing online for (e.g. "attend the
        // review session") can't ever go "late" the normal way — once their
        // deadline passes they belong with finished work, not in the overdue
        // pile. Folded into `ids` alongside real submissions so both the
        // in-memory set below and the ledger persist below see the same
        // truth, which is what lets a deadline the professor later moves
        // into the future fall back out on the next refresh (replace
        // semantics on `applySubmissionState`, not an additive flag).
        let autoSubmitted = Self.autoSubmittedNoSubmissionIDs(
            snapshots: Array(gradeWatcher.snapshots.values),
            now: Date()
        )
        ids.formUnion(autoSubmitted)
        // Merge rather than replace: the ledger may know about work turned in
        // for a course that isn't in this refresh (deselected, or a fetch that
        // failed mid-loop), and dropping it would bounce finished items back
        // onto the dashboard.
        submittedCanvasAssignmentIDs = ids.union(persistedSubmittedIDsForUnfetchedCourses())

        // "Turned in ✓" confirmations, diffed against `observedSubmitted`
        // ONLY — never the merged set (see its comment above: a CloudKit-
        // synced row from another device must not re-announce itself, which
        // is exactly what happened on a phone whose laptop had auto-submitted
        // an assignment first). Skipped entirely under fixture/demo data
        // (reviewer preview, DEBUG screenshot seam) — nothing was actually
        // turned in there. Also excludes every no-submission assignment
        // outright (not just the past-due `autoSubmitted` subset): even when
        // Canvas itself reports an on-paper assignment submitted or graded,
        // "Turned in ✓" for something the student never turns in online is
        // noise at best and alarming at worst — the owner's rule is that
        // these assignments never produce turned-in notices, full stop.
        if !isUsingFixtureData {
            let noSubmission = Self.noSubmissionAssignmentIDs(
                snapshots: Array(gradeWatcher.snapshots.values)
            )
            let newlySubmitted = observedSubmitted
                .subtracting(previousSubmittedIDs)
                .subtracting(noSubmission)
            let notifications = Self.submissionNotifications(
                newIDs: newlySubmitted,
                previous: previousSubmittedIDs,
                items: canvasItems
            )
            if !notifications.isEmpty {
                pendingTurnedInNotices += notifications
            }
            // Cancel the alarm now, not at the next re-plan. Deliberately not
            // `newlySubmitted`: that set is shaped for notices (no-submission
            // items removed); a cancel for such an item is harmless and its
            // alarm never existed. These are Canvas assignment ids, which
            // `SubmissionObservation.cancellations` matches through
            // `canvasAssignmentID`.
            noteSubmittedIDs(observedSubmitted.subtracting(previousSubmittedIDs), source: .grades)
        }

        // Self-healing no-submission id cache (the dashboard card's caveat
        // and the per-class "assignments with nothing to submit" reminder
        // toggle both read `noSubmissionCanvasAssignmentIDs`). Guarded on
        // both conditions above, together: `!isUsingFixtureData` because a
        // reviewer's Preview-mode fixture must never leak into the real
        // persisted cache a genuine relaunch would then load, and
        // `!gradeWatcher.snapshots.isEmpty` for the same reason the ledger
        // persist below has it — an empty refresh (no session, nothing
        // selected) says nothing about whether any assignment's submission
        // type changed and must not be read as "check every cached id".
        if !isUsingFixtureData, !gradeWatcher.snapshots.isEmpty {
            noSubmissionCanvasAssignmentIDs = Self.updatedNoSubmissionIDs(
                cached: noSubmissionCanvasAssignmentIDs,
                snapshots: Array(gradeWatcher.snapshots.values)
            )
            UserDefaults.lhf.set(
                Array(noSubmissionCanvasAssignmentIDs).sorted(),
                forKey: Self.noSubmissionCanvasAssignmentIDsKey
            )
            onPaperCanvasAssignmentIDs = Self.updatedOnPaperIDs(
                cached: onPaperCanvasAssignmentIDs,
                snapshots: Array(gradeWatcher.snapshots.values)
            )
            UserDefaults.lhf.set(
                Array(onPaperCanvasAssignmentIDs).sorted(),
                forKey: Self.onPaperCanvasAssignmentIDsKey
            )
            externalToolCanvasAssignmentIDs = Self.updatedExternalToolIDs(
                cached: externalToolCanvasAssignmentIDs,
                snapshots: Array(gradeWatcher.snapshots.values)
            )
            UserDefaults.lhf.set(
                Array(externalToolCanvasAssignmentIDs).sorted(),
                forKey: Self.externalToolCanvasAssignmentIDsKey

            )
            mcgrawHillToolCanvasAssignmentIDs = Self.updatedMcGrawHillToolIDs(
                cached: mcgrawHillToolCanvasAssignmentIDs,
                snapshots: Array(gradeWatcher.snapshots.values)
            )
            UserDefaults.lhf.set(
                Array(mcgrawHillToolCanvasAssignmentIDs).sorted(),
                forKey: Self.mcgrawHillToolCanvasAssignmentIDsKey
            )
        }

        // Persist onto the ledger so the next cold launch already knows what's
        // turned in — and, more importantly, so a launch with a lapsed Canvas
        // session still does. Only write when a refresh actually produced
        // snapshots; an empty run (no session, nothing selected) must not be
        // read as "nothing is submitted any more" and wipe the persisted truth.
        if !gradeWatcher.snapshots.isEmpty {
            var scores: [String: (earned: Double?, max: Double?)] = [:]
            for snapshot in gradeWatcher.snapshots.values {
                for category in snapshot.categories {
                    for item in category.items {
                        scores[item.id] = (earned: item.score, max: item.pointsPossible)
                    }
                }
            }
            let changes = assignmentStore?.applySubmissionState(
                // The *union*, not the bare fetch. `applySubmissionState` is a
                // full replace by design (so a retraction self-heals), which
                // means handing it only this refresh's ids writes
                // `canvasSubmitted = false` onto every course the refresh
                // didn't cover. The session looks fine — `submittedCanvasAssignmentIDs`
                // above is the union — but the ledger is already wrong, and the
                // next cold launch seeds from the ledger and bounces finished
                // work back onto the dashboard for good.
                submittedCanvasAssignmentIDs: submittedCanvasAssignmentIDs,
                scores: scores,
                // Passing the union above fixes the flags but would corrupt the
                // timestamps if left alone: the ids for courses this refresh
                // never reached come from the ledger, and stamping them
                // "observed now" would relabel last Tuesday's answer as today's.
                // That is the precise lie `hasFreshSubmissionState` exists to
                // catch, so the store is told which ids Canvas genuinely spoke
                // for and dates only those.
                observedCanvasAssignmentIDs: refreshedCanvasAssignmentIDs(),
                // Lets the ledger flag a `.canvasModules` row `canvasSubmitted`
                // too, via the id `SubmissionMatcher` resolved above for it —
                // without this, only rows whose own `canvasAssignmentID`
                // resolves structurally ever get written, and the module row
                // would keep reading as outstanding on the very next cold
                // launch even though `isCompleted` shows it done this session.
                fallbackCanvasAssignmentIDs: resolvedCanvasAssignmentIDs
            ) ?? []
            pendingGradeChanges = notifiableGradeChanges(changes)
        }
        rebuildDashboardItems()
    }

    /// Canvas assignment ids that should read as submitted purely because their
    /// deadline has passed and Canvas expects nothing to be submitted for them
    /// (per the owner's rule: an "attend the session" assignment can't be late,
    /// and once its moment has passed it belongs with finished work). Pure so
    /// it can be tested without a network or a GradeWatcherStore. No end-of-day
    /// rounding — assignments carry real deadlines, unlike the calendar
    /// readings handled elsewhere.
    static func autoSubmittedNoSubmissionIDs(
        snapshots: [CourseGradeSnapshot],
        now: Date
    ) -> Set<String> {
        var ids: Set<String> = []
        for snapshot in snapshots {
            for category in snapshot.categories {
                for item in category.items {
                    guard item.requiresNoSubmission, let dueAt = item.dueAt, dueAt < now else { continue }
                    ids.insert(item.id)
                }
            }
        }
        return ids
    }

    /// Every no-submission assignment id across `snapshots`, dated or not,
    /// due or not — the superset of `autoSubmittedNoSubmissionIDs` that the
    /// "Turned in ✓" exclusion uses. The auto-submit STATE only flips once a
    /// deadline passes, but the no-notification rule has no time component:
    /// an on-paper assignment that Canvas marks submitted or graded before
    /// its due date still isn't something the student "turned in" in the
    /// sense that notification announces. Pure for the same testability
    /// reason as its sibling above.
    static func noSubmissionAssignmentIDs(snapshots: [CourseGradeSnapshot]) -> Set<String> {
        var ids: Set<String> = []
        for snapshot in snapshots {
            for category in snapshot.categories {
                for item in category.items where item.requiresNoSubmission {
                    ids.insert(item.id)
                }
            }
        }
        return ids
    }

    /// The update rule for the persisted `noSubmissionCanvasAssignmentIDs`
    /// cache: **per-item replace, not a wholesale rebuild.** Every item this
    /// refresh actually observed either enters the set (its current
    /// `requiresNoSubmission` is true) or leaves it (false) — so a professor
    /// who changes an assignment's submission type mid-semester is reflected
    /// on the very next refresh in either direction. Ids belonging to a
    /// course this refresh never touched (deselected, a fetch that failed
    /// mid-loop, a readings-only course Grade Watcher doesn't fetch at all)
    /// are left exactly as `cached` had them, because this function only
    /// knows what `snapshots` actually reported and has no way to tell "not
    /// mentioned" apart from "no longer true" without that distinction being
    /// made for it by the caller.
    ///
    /// Pure, mirroring `autoSubmittedNoSubmissionIDs` and
    /// `noSubmissionAssignmentIDs` above, so the cache's self-healing
    /// behaviour is testable without a network, a `GradeWatcherStore`, or
    /// `UserDefaults`.
    /// The same per-item replace as `updatedNoSubmissionIDs`, for the
    /// on-paper subset: an observed item enters when Canvas says on paper and
    /// leaves otherwise; an unobserved course keeps what `cached` had.
    static func updatedOnPaperIDs(
        cached: Set<String>,
        snapshots: [CourseGradeSnapshot]
    ) -> Set<String> {
        var next = cached
        for snapshot in snapshots {
            for category in snapshot.categories {
                for item in category.items {
                    if item.submitsOnPaper { next.insert(item.id) } else { next.remove(item.id) }
                }
            }
        }
        return next
    }

    /// The same per-item replace again, for the external-tool-only set.
    static func updatedExternalToolIDs(
        cached: Set<String>,
        snapshots: [CourseGradeSnapshot]
    ) -> Set<String> {
        var next = cached
        for snapshot in snapshots {
            for category in snapshot.categories {
                for item in category.items {
                    if item.isExternalToolOnly { next.insert(item.id) } else { next.remove(item.id) }
                }
            }
        }
        return next
    }

    static func updatedNoSubmissionIDs(
        cached: Set<String>,
        snapshots: [CourseGradeSnapshot]
    ) -> Set<String> {
        var next = cached
        for snapshot in snapshots {
            for category in snapshot.categories {
                for item in category.items {
                    if item.requiresNoSubmission {
                        next.insert(item.id)
                    } else {
                        next.remove(item.id)
                    }
                }
            }
        }
        return next
    }

    /// The update rule for `mcgrawHillToolCanvasAssignmentIDs`: the same
    /// per-item replace as `updatedNoSubmissionIDs`. Every item a refresh
    /// observed enters the set when its launch host is McGraw Hill's and
    /// leaves it otherwise; a course the refresh never touched keeps what the
    /// cache had. Pure, so it is tested without a network or defaults, and
    /// `nonisolated` so a test (or any caller) need not be on the main actor
    /// for a function that touches no state (`CLAUDE.md`, the `decidedText` trap).
    nonisolated static func updatedMcGrawHillToolIDs(
        cached: Set<String>,
        snapshots: [CourseGradeSnapshot]
    ) -> Set<String> {
        var next = cached
        for snapshot in snapshots {
            for category in snapshot.categories {
                for item in category.items {
                    if McGrawHillTool.isMcGrawHill(host: item.externalToolHost) {
                        next.insert(item.id)
                    } else {
                        next.remove(item.id)
                    }
                }
            }
        }
        return next
    }

    /// Whether the McGraw Hill reader may run right now (`ReaderGate`): the
    /// compile-time flag, the manifest's last-known `readers.mcgrawHill`
    /// (`ReaderSwitchStore`), never on preview or demo data, and in a DEBUG
    /// build `-LHFForceMcGrawHillReader` in place of the manifest, so a
    /// developer's phone can run it while the live switch stays off. No
    /// reader reads it yet (2026-11-02); the client lands after recon.
    var isMcGrawHillReaderOn: Bool {
        #if DEBUG
        let forced = ProcessInfo.processInfo.arguments.contains("-LHFForceMcGrawHillReader")
        #else
        let forced = false
        #endif
        return ReaderGate.mcgrawHill(
            compiledIn: FeatureFlags.mcgrawHillReader,
            switches: ReaderSwitchStore().load(),
            debugForced: forced,
            isUsingFixtureData: isUsingFixtureData
        )
    }

    /// Pure planning for "Turned in ✓" notifications — mirrors
    /// `NotificationScheduler`'s documented "Planning (pure)" pattern so the
    /// decision logic (what counts as new, what gets skipped, how the body
    /// reads) is unit-testable without touching `UNUserNotificationCenter`.
    /// Not itself gated on `isUsingFixtureData`; the caller
    /// (`updateSubmissionState`) skips invoking this at all for fixture/demo
    /// data.
    static func submissionNotifications(
        newIDs: Set<String>,
        previous: Set<String>,
        items: [Assignment]
    ) -> [(title: String, body: String)] {
        // Cold-start baseline: the first time `submittedCanvasAssignmentIDs`
        // is ever populated (first launch, or the very first Grade Watcher
        // run) there is nothing real to diff against. Treating an empty
        // `previous` as "nothing was submitted before" would read a whole
        // mid-semester backlog of already-turned-in work as newly submitted,
        // and fire a notification for every one of them. Stay silent until
        // there's an actual prior refresh to compare against.
        guard !previous.isEmpty else { return [] }

        // A single pass surfacing more than a handful of "new" submissions is
        // a sync artifact — a deselected/reselected course, a session that
        // just recovered from a lapse, a ledger merge — not five simultaneous
        // real submissions. Skip silently: no log, because this is expected
        // and logging it would just be noise on every one of those paths.
        guard newIDs.count <= 5 else { return [] }

        return newIDs.compactMap { id in
            guard let item = items.first(where: { $0.canvasAssignmentID == id }) else {
                // The id came from the grades feed but matches nothing among
                // the calendar-feed items we hold titles for. This used to
                // fall back to a generic "An assignment was turned in." —
                // retired (owner's call, 2026-08-26): a notice that can't
                // name what was turned in carries no information, and the
                // ids that land here are precisely the noise cases — the
                // submission backlog of a course fetched for the first time
                // (e.g. a readings course just opted in), or gradebook-only
                // work that never had a calendar card. Real submissions of
                // real dashboard items always have a title to show.
                return nil
            }
            let body = item.course.isEmpty ? item.title : "\(item.title) — \(item.course)"
            return (title: "Turned in ✓", body: body)
        }
    }

    /// Grade changes worth telling the user about, and the baseline bookkeeping
    /// that makes that possible.
    ///
    /// The first time a course's grades are ever fetched, every scored item
    /// transitions from "no score on the ledger" to "scored" at once — a whole
    /// semester of homework. Announcing that would mean a wall of notifications
    /// the moment someone connects Canvas. So the first sync for a course only
    /// *records* the baseline and stays silent; from then on a change is real
    /// news.
    private func notifiableGradeChanges(
        _ changes: [AssignmentStore.ScoreChange]
    ) -> [AssignmentStore.ScoreChange] {
        guard !changes.isEmpty else { return [] }
        var baselined = gradeBaselinedCourses
        let notifiable = changes.filter { baselined.contains($0.course) }
        let seen = Set(changes.map(\.course))
        if !seen.isSubset(of: baselined) {
            baselined.formUnion(seen)
            gradeBaselinedCourses = baselined
            UserDefaults.lhf.set(Array(baselined).sorted(), forKey: Self.gradeBaselinedCoursesKey)
        }
        return notifiable
    }

    /// Every Canvas assignment id this refresh actually got an answer about.
    ///
    /// This is the boundary between what the app *learned* just now and what it
    /// is merely still carrying from last time, and two separate things need to
    /// agree on where that boundary is: which persisted submissions survive a
    /// partial refresh, and which rows are entitled to a fresh observation
    /// timestamp. Deriving it once means they cannot drift apart.
    private func refreshedCanvasAssignmentIDs() -> Set<String> {
        Set(
            gradeWatcher.snapshots.values
                .flatMap(\.categories)
                .flatMap(\.items)
                .map(\.id)
        )
    }

    /// Persisted submissions belonging to courses this refresh didn't cover, so
    /// a partial or deselected refresh can't un-submit them in memory.
    private func persistedSubmittedIDsForUnfetchedCourses() -> Set<String> {
        guard let store = assignmentStore else { return [] }
        guard !gradeWatcher.snapshots.isEmpty else { return store.submittedCanvasAssignmentIDs() }

        // Anything this refresh actually saw is authoritative (including a
        // now-retracted submission, which must be allowed to clear). Everything
        // else keeps whatever the ledger last recorded.
        return store.submittedCanvasAssignmentIDs()
            .subtracting(refreshedCanvasAssignmentIDs())
    }

    /// When this item was marked done, if known. Items completed before the app
    /// tracked timestamps return nil — callers fall back to the due date.
    func completedAt(_ assignment: Assignment) -> Date? {
        completionDates[assignment.id]
    }

    private func persistRecurringTasks() {
        guard let data = try? JSONEncoder().encode(recurringTasks) else { return }
        ownTasksDefaults.set(data, forKey: Self.recurringTasksKey)
    }

    /// v4's CoursePreferences consolidation removed this helper along with the
    /// four per-course maps it used to load — but the enrolled-course cache
    /// (`enrolledCanvasCoursesKey`, a readings-course feature that never moved
    /// into `CoursePreferences`) still stores a plain [String: String] blob and
    /// still needs the same read in `init`.
    private static func loadStringMap(_ key: String) -> [String: String] {
        UserDefaults.lhf.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    private static func loadRecurringTasks(from defaults: UserDefaults) -> [RecurringTask] {
        // Lossy: one unreadable task costs that task, not the list, and the raw
        // blob is kept before the next save (`RecurringTask.load`).
        RecurringTask.load(from: defaults, key: recurringTasksKey)
    }

    private func persistManualAssignments() {
        guard let data = try? JSONEncoder().encode(manualAssignments) else { return }
        ownTasksDefaults.set(data, forKey: Self.manualAssignmentsKey)
    }

    private static func loadManualAssignments(from defaults: UserDefaults) -> [ManualAssignment] {
        guard let data = defaults.data(forKey: manualAssignmentsKey),
              let items = try? JSONDecoder().decode([ManualAssignment].self, from: data)
        else { return [] }
        return items
    }

    /// Canvas course id -> course code, kept **id-keyed with possibly several
    /// ids per code** rather than inverted from `canvasCourseIDsByCode`
    /// (`[code: id]`, one id per code) — the mismatch a real device exposed:
    /// a student cross-listed into two Canvas *sites* that both parse to the
    /// same code (a lecture site and a `-402` section site; `CourseCode.parse`
    /// deliberately drops the section number) has two distinct numeric course
    /// ids for one code. `canvasCourseIDsByCode` can only remember one of
    /// them — every writer to it (`updateCanvasCourseIDCache`,
    /// `mergeEnrolledCoursesIntoCourseIDCache`) is last-write-wins per code,
    /// on purpose, because readings import and course intel want a single
    /// "primary" id per code and widening that cache to an array would ripple
    /// through both. So instead this read path, which only ever feeds Grade
    /// Watcher (`selectedCanvasCourseIDs`), reconstructs the *other* site's id
    /// from whatever source still has it — this sync's feed items, or the
    /// enrolled-course list readings courses already populate — and adds it
    /// alongside the cached one rather than replacing it. The result: Grade
    /// Watcher fetches grades from every Canvas site behind a selected code,
    /// so a submission sitting in the second site is no longer invisible.
    /// (The one visible consequence, left alone here: the hidden Grade
    /// Watcher UI, which is keyed by id not code, shows one card per site for
    /// such a course.) See `AppState.courseIDsByID` for the merge rule.
    ///
    /// Internal, not private: `AssistantContextAssembly.swift`'s
    /// `gradeCategoryFacts` also needs every site behind a code (the same
    /// cross-listed-course gap this function exists to close for Grade
    /// Watcher — a course's second Canvas site would otherwise contribute no
    /// grading breakdown to the assistant's context document at all), and
    /// `private` in Swift is file-scoped even across an extension on the
    /// same type in a different file.
    func canvasCourseIDs() -> [String: String] {
        // Preview mode's sample assignments carry no Canvas URLs, so nothing
        // ever resolved a course id and Grade Watcher showed "Can't reach
        // Canvas for your classes" — the demo's most visible dead end. Serve
        // the fixture ids instead, in memory only: writing them into
        // `canvasCourseIDsByCode` would outlive the demo and later point a
        // real refresh at course ids that don't exist.
        if isUsingFixtureData { return SampleData.previewCourseIDsByID }

        let feedCourseIDs: [(course: String, id: String)] = canvasItems.compactMap { item in
            guard item.course != Self.unknownCourse,
                  let url = item.url,
                  let id = Self.courseID(from: url)
            else { return nil }
            return (item.course, id)
        }
        let enrolled: [(id: String, key: String)] = enrolledCanvasCourses.map {
            ($0.id, Self.courseKey(forEnrolled: $0))
        }
        return Self.courseIDsByID(
            cache: canvasCourseIDsByCode,
            feedCourseIDs: feedCourseIDs,
            enrolled: enrolled
        )
    }

    /// One `CourseSummary` per Canvas *site*, not per course code — course
    /// materials sync (`refreshCourseKnowledge`) used to build its course
    /// list straight from `canvasCourseIDsByCode`, the persisted `[code:
    /// id]` cache that (deliberately, for Grade Watcher's and readings
    /// import's sake — see that property's doc comment) can only remember
    /// one id per code. That is the wrong source here: Penn runs PHYS 0151
    /// as two Canvas sites, a lecture site and a lab site, that both parse
    /// to the code "PHYS 0151", so whichever site last won the cache was the
    /// only one ever synced for `ask` — the other site's announcements and
    /// pages were simply never fetched. `canvasCourseIDs()` already solves
    /// this for Grade Watcher by reconstructing every known site's id
    /// (id-keyed, several ids per code) from this sync's feed items and
    /// `enrolledCanvasCourses` rather than inverting the one-id-per-code
    /// cache; this builds on the same map so materials sync sees every site
    /// Grade Watcher does.
    ///
    /// The raw Canvas name (when a matching `enrolledCanvasCourses` entry
    /// has one) is preferred over the cosmetic display name because it
    /// carries the "Lab"/section text (`CourseCode.parse`'s `section`) that
    /// downstream component classification uses to tell the two sites'
    /// material apart; falls back to `courseDisplayName(code)` only when no
    /// enrolled entry names this specific id.
    func canvasCourseSummaries() -> [CourseSummary] {
        canvasCourseIDs()
            .map { id, code -> CourseSummary in
                let enrolledMatch = enrolledCanvasCourses.first(where: { $0.id == id })
                let name = enrolledMatch?.name ?? courseDisplayName(code)
                return CourseSummary(
                    courseID: id,
                    code: code,
                    name: name,
                    url: canvasBaseURL.appendingPathComponent("courses/\(id)"),
                    section: CourseCode.parse(name).section ?? canvasOwnSectionByCourseID[id]
                )
            }
            .sorted { lhs, rhs in
                if lhs.code != rhs.code {
                    return lhs.code.localizedStandardCompare(rhs.code) == .orderedAscending
                }
                return (lhs.section ?? "") < (rhs.section ?? "")
            }
    }

    /// "lecture" / "lab" / "recitation" for a Canvas site when its course
    /// code has more than one site, else `nil`. A course that was never
    /// split (a single-site "CIS 2400") has nothing to disambiguate, so
    /// labelling its one card would just be noise — Grade Watcher already
    /// shows the course name; this exists only for the PHYS-0151-shaped case
    /// where two cards share a code and a reader needs to tell them apart.
    ///
    /// Resolution order, cheapest and most authoritative first:
    /// 1. The registrar-catalog / site-name identity `DocumentComponent`
    ///    already computes for exactly this problem (`ask`'s component
    ///    labelling) — reused here rather than re-implemented so the two
    ///    features never disagree about which site is the lab.
    /// 2. A literal scan of this site's own Canvas name for "lab"/
    ///    "laboratory" or "recitation", for a site identity (1) couldn't
    ///    place — a course not yet synced into `courseKnowledge` (so no
    ///    catalog meetings to check) but still visibly named "PHYS 0151 Lab"
    ///    on Canvas shouldn't go unlabelled just because materials sync
    ///    hasn't run yet.
    /// 3. "lecture" by elimination, only when this site's own name says
    ///    nothing but ANOTHER site sharing the code resolved to lab or
    ///    recitation by (1) — the common shape where the lecture site's own
    ///    Canvas name never says "lecture" at all, it's just "PHYS 0151".
    func gradeSiteLabel(courseID: String) -> String? {
        let summary: CourseSummary
        if let known = courseKnowledge.summary(forCourseID: courseID) {
            summary = known
        } else if let built = canvasCourseSummaries().first(where: { $0.courseID == courseID }) {
            summary = built
        } else {
            return nil
        }

        // A code with only one known site anywhere (synced course materials
        // or this launch's own Canvas feed) has nothing to disambiguate.
        let knowledgeSiteCount = courseKnowledge.courseIDs(forCode: summary.code).count
        let feedSiteCount = canvasCourseIDs().values.filter { $0 == summary.code }.count
        guard knowledgeSiteCount >= 2 || feedSiteCount >= 2 else { return nil }

        if let identity = DocumentComponent.siteIdentityComponent(for: summary, in: courseKnowledge),
           identity != .general {
            return identity.label
        }

        let nameTokens = summary.name.lowercased()
        if nameTokens.contains("laboratory") || nameTokens.contains("lab") {
            return "lab"
        }
        if nameTokens.contains("recitation") {
            return "recitation"
        }

        let otherSiteIDs = courseKnowledge.courseIDs(forCode: summary.code).subtracting([courseID])
        for otherID in otherSiteIDs {
            guard let otherSummary = courseKnowledge.summary(forCourseID: otherID),
                  let otherIdentity = DocumentComponent.siteIdentityComponent(for: otherSummary, in: courseKnowledge)
            else { continue }
            if otherIdentity == .lab || otherIdentity == .recitation {
                return "lecture"
            }
        }
        return nil
    }

    /// Pure merge behind `canvasCourseIDs()` — see that function's doc
    /// comment for why this exists (two Canvas *sites* parsing to one course
    /// *code*) rather than widening the persisted `[code: id]` cache to hold
    /// several ids. Builds `[canvasCourseID: courseCode]` from three sources,
    /// each strictly additive over the last, so a code that's already known
    /// picks up every id that names it instead of losing all but one:
    ///
    /// 1. `cache` (`canvasCourseIDsByCode`, `[code: id]`) inverted to `[id:
    ///    code]` — the persisted, one-id-per-code record.
    /// 2. `feedCourseIDs`, this sync's ICS items' `(course, id)` pairs, minus
    ///    any tagged `unknownCourse` — unlike the old `canvasCourseIDs()`,
    ///    which folded these into a `[code: id]` dictionary and so kept only
    ///    the last id seen per code, every distinct id here survives.
    /// 3. `enrolled`, the readings-course discovery list's `(id, key)` pairs
    ///    — this is what actually recovers a second site's id, since a
    ///    cross-listed section's Canvas site often has nothing due and so
    ///    never appears in the ICS feed at all. Restricted to keys already
    ///    present among the codes from (1) and (2): the enrolled list is
    ///    already filtered at write time (`isEnrolledCourseCurrent`,
    ///    `CourseCode.containsExplicitCode`), but this function doesn't rely
    ///    on that — an enrolled entry whose code nothing else has ever
    ///    vouched for (a resource site, an old term) should not silently
    ///    start being fetched for grades.
    ///
    /// Conflict rule: if the same Canvas id is claimed by two different
    /// codes, the earliest source above wins (cache, then feed, then
    /// enrolled) — each loop below only writes `result[id]` when nothing has
    /// claimed that id yet, so processing the three sources in that order is
    /// what gives cache priority over feed and feed priority over enrolled.
    /// `unknownCourse` never appears as a value: the cache and feed sources
    /// exclude it explicitly, and the enrolled source can only contribute a
    /// code that already survived one of those two filters.
    static func courseIDsByID(
        cache: [String: String],
        feedCourseIDs: [(course: String, id: String)],
        enrolled: [(id: String, key: String)]
    ) -> [String: String] {
        var result: [String: String] = [:]
        for (code, id) in cache where code != Self.unknownCourse && result[id] == nil {
            result[id] = code
        }
        for pair in feedCourseIDs where pair.course != Self.unknownCourse && result[pair.id] == nil {
            result[pair.id] = pair.course
        }
        let knownCodes = Set(result.values)
        for pair in enrolled where knownCodes.contains(pair.key) && result[pair.id] == nil {
            result[pair.id] = pair.key
        }
        return result
    }

    /// Canvas course id -> display name, filtered to the class-picker's
    /// selected set. Drives Grade Watcher (docs/grades.md Decision 4) so a
    /// hidden course is never fetched.
    func selectedCanvasCourseIDs() -> [String: String] {
        if let selectedCanvasCourseIDsForTesting { return selectedCanvasCourseIDsForTesting }
        return canvasCourseIDs().filter { isCourseSelected($0.value) }
    }

    /// Per-instance test seam: the id -> code map `selectedCanvasCourseIDs()`
    /// returns, ignoring the shared course cache and the shared hidden-class
    /// keys. Without it a test of "no course is selected" reads whatever
    /// every concurrently running suite has left in `canvasCourseIDsByCode`
    /// (every `rebuildDashboardItems` over feed items with course URLs writes
    /// it) and in the hidden keys (`courseSelection` un-hides them all), which
    /// is the shared-defaults trap.
    var selectedCanvasCourseIDsForTesting: [String: String]?

    /// Pulls a Canvas course id out of an ICS item's URL. Canvas emits two
    /// shapes: a direct `/courses/<id>/assignments/<id>` link, and — for items
    /// surfaced through the calendar rather than the course — a
    /// `/calendar?include_contexts=course_<id>` link. Only the first was handled
    /// before, so a feed of the second kind resolved no courses at all and Grade
    /// Watcher reported that nothing was selected.
    ///
    /// The parsing itself moved to the Kit (`CanvasCourseURL`) so
    /// `Assignment.sourceLinks` reads course ids by exactly the same rule;
    /// this stays as the forwarding seam the app and its tests already call.
    static func courseID(from url: URL) -> String? {
        CanvasCourseURL.courseID(from: url)
    }

    private static func byDueDate(_ a: Assignment, _ b: Assignment) -> Bool {
        Assignment.isOrderedByDueDate(a, b)
    }
}

// MARK: - Degree portal: the shared PennKey budget

/// The degree portal (`PathPortal`) types the same saved PennKey the silent
/// Canvas renewer does, so it reads and stamps the renewer's own records
/// instead of keeping a second budget. These live here, not in
/// `AppState+Degree.swift`, only because the records' keys and the failed
/// clock's setter are `private` to this file. Nothing here carries a
/// credential: dates and one latch.
extension AppState {
    /// What the renewer's budget says now: the last submission (persisted by
    /// whoever made it, the renewer or the portal), the failed-submission
    /// clock (this instance's copy or the persisted one, the later), and the
    /// two latches.
    func pathCredentialBudget() -> PathPortal.CredentialBudget {
        let failed = [failedCredentialSubmissionAt, Self.persistedFailedCredentialSubmissionAt()]
            .compactMap { $0 }.max()
        return PathPortal.CredentialBudget(
            lastSubmission: Self.persistedCredentialSubmissionAt(),
            lastFailedSubmission: failed,
            passwordRejected: autoLoginDisabledReason != nil,
            autoLoginEnabled: stayLoggedInEnabled && PennKeyCredentialStore.hasCredentials,
            // From the cached Duo summary, never a cookie read here (this
            // closure is synchronous). Nil before the jar has been read this
            // launch, which is the safe side: no trust, no automatic typing.
            // `signInToPath` awaits `refreshDuoRememberSummary()` before an
            // automatic attempt so a fresh launch does not wrongly read none.
            duoTrustLive: duoTrustExpiry.map { $0 > Date() } ?? false,
            failedStreak: Self.persistedPathFailedStreak()
        )
    }

    /// Consecutive failed submissions (typed, no session), persisted beside the
    /// failed clock and cleared wherever that clock is cleared.
    static let pathFailedStreakKey = "pathFailedSubmissionStreakV1"

    static func persistedPathFailedStreak() -> Int {
        UserDefaults.lhf.integer(forKey: pathFailedStreakKey)
    }

    /// A portal attempt that typed the PennKey got a session: the streak ends.
    func notePathCredentialSucceeded() {
        guard persistsConfirmedDeadFlag else { return }
        UserDefaults.lhf.removeObject(forKey: Self.pathFailedStreakKey)
    }

    /// The portal filled the form: stamp the renewer's submission record
    /// (`onCredentialSubmission` writes the same key).
    func notePathCredentialSubmitted(at date: Date) {
        UserDefaults.lhf.set(date.timeIntervalSince1970, forKey: Self.lastCredentialSubmissionAtKey)
    }

    /// A portal attempt that filled the form ended without a token: the
    /// renewer's failed-submission record, the one its 60-minute wait reads.
    func notePathCredentialFailed(at date: Date) {
        setFailedSubmissionClock(date)
        if persistsConfirmedDeadFlag {
            UserDefaults.lhf.set(Self.persistedPathFailedStreak() + 1, forKey: Self.pathFailedStreakKey)
        }
    }
}
