import SwiftUI
import LowHangingFruitKit

/// The dark-mode half of the "chill" illustration (see the doc comment on
/// `ContentView.chillArtwork`), factored to file scope so `ContentView`'s
/// empty state and the unrelated `SmoothTodoEmptyState` type further down
/// this file can't drift out of sync on how the asset is tinted and masked.
@ViewBuilder
func chillDarkArtwork(opacity: Double) -> some View {
    if let img = bundledImage("chill-dark", ext: "png") {
        img
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            // Only ever drawn after sunset, so this is the dark value of
            // cobalt ink (0xA8C4F5): a pale moonlight blue, the owner's pick
            // over cream on 2026-09-25.
            .foregroundStyle(Color.smoothCobaltInk)
            .opacity(opacity)
            .accessibilityHidden(true)
    }
}

/// Redesigned root screen: header (wordmark + date + weekly ring), a three-way
/// segmented toggle, and a timeline/done list. All data is read through
/// `DashboardViewModel`, which layers on top of the untouched `AppState`.
struct ContentView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var scheduler: NotificationScheduler
    @StateObject private var vm: DashboardViewModel

    @Environment(\.scenePhase) private var scenePhase
    /// The last-hour poll (`LastHourPoller`): runs while the scene is active.
    @State private var lastHourPoller = LastHourPoller()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @Environment(\.feedbackNoticeContext) private var feedbackNoticeContext

    /// Where taps on a loud alert's buttons wait for this view
    /// (`NotificationResponseRouter`); drained by `takeLoudAlertActions()`.
    @ObservedObject private var actionInbox = NotificationActionInbox.shared
    /// Ambassador mode's "open the page" signal: set by a tap on the daily
    /// reminder (`NotificationResponseRouter`) or a `smooth://ambassador`
    /// link (`RootView`), consumed here by pushing Profile → ambassador.
    @ObservedObject private var ambassador = AmbassadorModel.shared
    /// A tap on the missed-Duo-push notice (`DuoWaitNotice`): opens the same
    /// Canvas sign-in cover the "duo needs you" row does.
    @ObservedObject private var duoNotice = DuoWaitNoticeInbox.shared
    /// Set in `.onAppear` once `vm` holds the dashboard's items, and read by
    /// `takeLoudAlertActions()`. Until then nothing is taken, because a tap
    /// handled against an empty `vm.items` completes nothing and re-plans the
    /// reminders from an empty list (see `NotificationActionInbox.drain`).
    @State private var isDashboardBound = false
    /// The one-time overdue swipe lesson's card, while its cover is up.
    @State private var overdueLesson: DashItem?
    /// Decided once per process, on the first non-empty item list.
    @State private var overdueLessonDecided = false

    @State private var filter: DashFilter = .thisWeek
    @State private var editing: DashItem?
    /// The agent draft whose review sheet is up.
    @State private var reviewingDraft: AgentDraftReview?
    #if DEBUG
    /// The agent screenshot seam's two sheets (AppState+AgentDemo.swift).
    @State private var debugShowCodeSheet = false
    @State private var debugApproveLookup: AgentPendingLookup?
    #endif
    @State private var showAddSheet = false
    /// The one friends sheet (class or friend), `FriendsHost`.
    @State private var friendsTarget: FriendsSheetTarget?
    @State private var showAnnouncementFinds = false
    /// The alarm button's "new" dot leaves once the Sweeper page has been opened.
    @AppStorage(SweeperView.pageSeenKey, store: UserDefaults.lhf) private var sweeperPageSeen = false
    /// Frozen when the megaphone sheet opens, so rows can still say "new"
    /// after opening has marked everything seen. Holds both kinds of id: a
    /// find's `Assignment.id` and a record's `AnnouncementReadState.recordKey`.
    @State private var announcementNewIDs: Set<String> = []
    /// `Assignment.course` key of the class the list is narrowed to, or nil.
    @State private var classFilter: String?
    /// The pushed pages behind the header's alarm and menu buttons. A path rather than separate
    /// booleans keeps the screenshot seams deterministic.
    @State private var path: [DashRoute] = []
    /// Which page of the bottom bar is showing (2026-12-08, see `body`). Always
    /// home at launch; nothing persists it, like ChatGPT's.
    @State private var tab: SmoothTab = .home
    /// The ask page is built the first time the student opens it and kept
    /// alive afterwards, so a chat in progress survives a trip to another tab.
    /// What the ask page was built from; nil until the first visit. Held in
    /// state, not computed in `body`: see `AskTabPage`.
    @State private var askSnapshot: AskSnapshot?
    /// Whether the live chat is empty, reported by `AssistantView`.
    @State private var askIsFresh = true
    /// Bumped to rebuild an empty chat on a fresh snapshot of the student's data.
    @State private var askGeneration = 0
    /// The tab the student was on when the ask page was first built, so that
    /// first visit slides in from the right side (2026-12-08, `TabPageSlot`).
    /// Later visits move the page that is already there and need no record.
    @State private var askArrivesFrom: SmoothTab = .home
    /// While the iOS keyboard is up the bar is removed, so the ask composer
    /// sits directly on the keyboard.
    @State private var keyboardVisible = false

    /// Where the header's buttons lead. They push onto the dashboard's own
    /// stack, so Profile and Grades are full screens with a back button rather
    /// than cards presented over the list.
    /// `report` carries its own course identity so the stack can be restored
    /// (or, in DEBUG, seeded straight to the report for screenshots) without
    /// walking through the cards.
    ///
    enum DashRoute: Hashable {
        /// The pages behind home's menu (2026-12-08; the menu since
        /// 2026-12-11, Olisa: "classes and reminders are put into the first
        /// page on the top right"). They replace the one `profile` route:
        /// Marco split Profile into "classes" (accounts and the class list,
        /// `ClassesPage`), "reminders" (reminders and notifications,
        /// `RemindersPage`) and settings (everything else, `SettingsPage`,
        /// which lived behind the more tab's gear and now sits in the same
        /// menu, since the more tab is gone).
        case classes
        case reminders
        case settings
        /// The Smooth Sweeper's page (`SweeperView`), pushed like the other
        /// pages since 2026-12-08, now from the header's alarm button. It was the one tile that opened a
        /// sheet (a card rising from the bottom with a "done" button) while
        /// its neighbours slid in from the right with a back chevron; Marco,
        /// on his phone: "the sweeper page has a different pop up than the
        /// other ones."
        ///
        /// Every way in pushes this route: the alarm button appends it, and
        /// `-LHFShowSweeper` sets it as the whole path. No notification tap
        /// opens the page (a loud buzz or an alarm opens the takeover, not
        /// the settings). A push never dismisses a sheet first: one made while
        /// a sheet is up lands under it and is waiting when the sheet closes,
        /// the ambassador route's rule, because the sheets that can be up hold
        /// a half-typed task (add), a sign-in (the reconnect cover) or a
        /// submission (the draft review), and none of that is worth losing for
        /// a settings page. Neither way in can fire under a sheet today: the
        /// button is covered by it, and the launch argument runs before one.
        case sweeper
        case grades
        case report(courseID: String, courseName: String)
        /// Ambassador mode (2026-11-09), opened from settings, the header's
        /// "Ambassador" title, a reminder tap or a `smooth://ambassador`
        /// link. Always the whole path (`path = [.ambassador]`, Marco
        /// 2026-11-22), so back lands on the tab it was opened over, never
        /// on a page under it.
        case ambassador
        /// Menu → Friends (`FriendsPage`), only while `friendsAvailable`.
        case friends
    }

    /// How often to silently re-sync while the dashboard is open. 5 minutes is a
    /// gentle cadence for an academic dashboard (assignments rarely change minute
    /// to minute) and is easy on the Canvas servers; an immediate sync on app
    /// activation covers the "I just opened the app" case.
    private static let autoRefreshInterval: UInt64 = 5 * 60 * 1_000_000_000

    /// Lockstep sizes for the whole dashboard title. `ViewThatFits` chooses
    /// one candidate for the complete wordmark-plus-weekday group, so the two
    /// faces can never scale independently when header space gets tight.
    /// 1pt steps from 29 down since 2026-11-11 (Marco: the wordmark and
    /// weekday "look too small"). `ViewThatFits` takes the largest step that
    /// fits, so the title is now as large as the row allows. The old list
    /// (27, 24, 21, 18) made "Smooth Wednesday" fall from 27 straight to 24
    /// on a 402pt phone; simply adding 2pt to each step made it fall to 23,
    /// smaller than before, which is the wrong fix this replaces. The spacer
    /// before the buttons gave up 10pt (minimum 2) for it; the buttons keep
    /// their 42pt and their places.
    static let dashboardTitlePointSizes: [CGFloat] = Array(stride(from: 29, through: 18, by: -1))

    init(previewVM: DashboardViewModel? = nil) {
        _vm = StateObject(wrappedValue: previewVM ?? DashboardViewModel())
        #if DEBUG
        // Screenshot seam: pick the initial tab from launch flags. (Settings is
        // opened from onAppear, after data loads, so it presents reliably.)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-LHFTabAll") { _filter = State(initialValue: .all) }
        else if args.contains("-LHFTabDone") { _filter = State(initialValue: .done) }
        #endif
    }

    var body: some View {
        NavigationStack(path: $path) {
            tabPages
            // The bar hangs off the stack's root, so a pushed page (profile,
            // degree, ambassador) covers it without any hiding logic.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if !keyboardVisible { friendsBoopBar }
                    if !keyboardVisible {
                        SmoothTabBar(selection: $tab, tabs: availableTabs, willSelect: prepareForTab)
                    }
                }
            }
            #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardVisible = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardVisible = false
            }
            #endif
            .onChange(of: tab) { oldTab, newTab in
                // The bar prepares the ask page before it changes the tab
                // (`prepareForTab`). This only catches a change the bar did
                // not make, so the page is never missing; it never rebuilds
                // a page the bar has just built.
                guard newTab == .ask, askSnapshot == nil else { return }
                askArrivesFrom = oldTab
                rebuildAskPage()
            }
            // Degree is only a tab where the install has it; if that stops
            // being true while the tab is showing (a disconnect), go home so
            // `tab` is never a page the bar does not draw.
            .onChange(of: state.degreeFeatureAvailable) { _, available in
                if !available && tab == .degree { tab = .home }
            }
            .background(Color.smoothPaper.ignoresSafeArea())
            .navigationDestination(for: DashRoute.self) { route in
                switch route {
                case .classes:
                    ClassesPage()
                        .environmentObject(state)
                        .environmentObject(scheduler)
                case .reminders:
                    RemindersPage()
                        .environmentObject(state)
                        .environmentObject(scheduler)
                case .settings:
                    SettingsPage()
                        .environmentObject(state)
                        .environmentObject(scheduler)
                case .sweeper:
                    // The Sweeper's choices reschedule themselves as they are
                    // made (`NotificationScheduler.rescheduleAfterPreferenceChange`);
                    // popping it also empties the path, which reloads and
                    // replans like every other page (`.onChange(of: path)`).
                    SweeperView(items: vm.items)
                        .environmentObject(state)
                        .environmentObject(scheduler)
                case .grades:
                    GradeWatcherView(store: state.gradeWatcher)
                        .environmentObject(state)
                case let .report(courseID, courseName):
                    GradeReportView(store: state.gradeWatcher, courseID: courseID, courseName: courseName)
                        .environmentObject(state)
                case .ambassador:
                    AmbassadorPage()
                        .environmentObject(state)
                case .friends:
                    FriendsPage()
                        .environmentObject(state)
                }
            }
        }

        // A reminder tap or an ambassador link: land on the page, with
        // Profile under it. Read at appearance too, because a cold launch
        // from the notification sets the flag before this view exists.
        .onAppear { openAmbassadorIfAsked(); openDuoSignInIfAsked() }
        .onChange(of: ambassador.pendingOpen) { _, _ in openAmbassadorIfAsked() }
        .onChange(of: duoNotice.pendingOpen) { _, _ in openDuoSignInIfAsked() }
        // Class renames live in AppState but are read by the cards, which are
        // deliberately AppState-free so they still render in previews.
        .environment(\.courseNameOverrides, state.courseNameOverrides)
        .modifier(FriendsHost(target: $friendsTarget))
        .onAppear {
            // Lets a reminder switch flipped on Profile re-plan from what the
            // dashboard is showing right now, even if reminders were off until
            // that moment (see `NotificationScheduler.liveItems`). Captures
            // the view model itself, not this struct.
            scheduler.liveItems = { [vm] in vm.items }
            // The other direction: `AppState.disconnectCanvas` re-plans through
            // this, so the alarms and reminders scheduled for the Canvas work
            // that has just gone stop at once instead of when the dashboard is
            // next opened. The view model hears about state changes a
            // main-actor hop later, so it is asked to rebuild from state now,
            // the same two calls `settleAfterFetch` makes. Weak: `AppState`
            // owns this closure and must not keep a dashboard alive.
            state.reminderReplanner = { [weak vm, weak scheduler] in
                guard let vm, let scheduler else { return }
                vm.reload(preservingEdits: true)
                await scheduler.reschedule(from: vm.items)
            }
            // The server wake forgets this phone the moment reminders or the
            // Sweeper go off. Weak: `NotificationScheduler` owns the closure.
            scheduler.onSweeperWakeInputOff = { [weak state] in
                guard let state else { return }
                Task { @MainActor in await state.withdrawSweeperWakeIfSent() }
            }
            // Work a source has just confirmed submitted: take its reminders,
            // buzzes and alarm back now, through the scheduler's serializer,
            // instead of at the next full re-plan. Never completes anything.
            state.submissionCanceller = { [weak vm, weak scheduler] ids, source in
                guard let vm, let scheduler else { return }
                let started = Date()
                let counts = await scheduler.cancelForSubmitted(ids, items: vm.items, source: source)
                #if DEBUG
                DebugWakeLog.record(source: source, outcome: "cancel", duration: Date().timeIntervalSince(started),
                                    cancelledRequests: counts.requests, cancelledAlarms: counts.alarms)
                #endif
                _ = counts
            }
            // Berserk alarms never ring for preview or demo data. The scheduler
            // asks at every reschedule (`BerserkAlarmPlan.alarmsAllowed`), so a
            // probe rather than a flag copied in here, where it would go stale
            // the moment a student entered preview mode. It asks AppState's own
            // `isUsingFixtureData` (preview mode, and the DEBUG demo launch)
            // rather than keeping a second opinion about what is fixture data.
            scheduler.fixtureDataProbe = { [state] in state.isUsingFixtureData }
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            Task { await state.runDegreeAskScriptIfRequested() }
            Task { await state.runAskScriptIfRequested() }
            if args.contains("-LHFDemoData") {
                // Seed AppState too, so the Settings class list has courses.
                state.loadSampleData()
                vm.loadSampleData()
                state.gradeWatcher.loadPreviewSnapshots(SampleData.gradeSnapshots())
                if args.contains("-LHFShowSettings") { path = [.settings] }
                if args.contains("-LHFShowSweeper") { path = [.sweeper] }
                if args.contains("-LHFFriendsDemo") {
                    // The friends screens on invented friends (flag off).
                    // `friendsPass` is forced so the sample snapshot is
                    // published; the arguments below open one screen each.
                    state.loadFriendsCacheIfNeeded()
                    Task { await state.friendsPass(force: true) }
                    if args.contains("-LHFShowFriends") { path = [.friends] }
                    let sample = SampleData.friendsSnapshot().friends.first
                    if args.contains("-LHFShowClassSheet"), let code = sample?.shared.first?.code {
                        friendsTarget = .classSheet(code: code, mode: .here)
                    }
                    if args.contains("-LHFShowFriendSheet"), let id = sample?.id {
                        friendsTarget = .friend(id: id)
                    }
                }
                if args.contains("-LHFDemoAgentState") || args.contains("-LHFDemoAgentOff")
                    || args.contains("-LHFDraftReviewHarness") {
                    let demo = state.installAgentDemo(arguments: args)
                    vm.applyDemoAgentState(drafts: demo.drafts, submittedBy: demo.submittedBy)
                    if args.contains("-LHFDraftReviewHarness"), let first = state.agentDrafts.first {
                        reviewingDraft = AgentDraftReview(draftID: first.id)
                    }
                    if args.contains("-LHFShowCodeSheet") { debugShowCodeSheet = true }
                    if args.contains("-LHFShowApproveSheet") { debugApproveLookup = state.debugAgentDemo?.lookup }
                }
                // Profile was split on 2026-12-08; its old argument lands on
                // the classes page, which kept its accounts and class list.
                if args.contains("-LHFShowProfile") || args.contains("-LHFShowClasses") { path = [.classes] }
                if args.contains("-LHFShowReminders") { path = [.reminders] }
                if args.contains("-LHFShowGrades") { path = [.grades] }
                if args.contains("-LHFShowAssistant") { tab = .ask; rebuildAskPage() }
                if args.contains("-LHFShowDegree") { tab = .degree }
                if args.contains("-LHFShowReport") {
                    // Deepest screenshot target: Grades → the full report for
                    // the richest fixture course.
                    let course = SampleData.previewCourseIDsByID
                        .sorted { $0.key < $1.key }
                        .first
                    if let course {
                        path = [.grades, .report(courseID: course.key, courseName: course.value)]
                    }
                }
                return
            }
            #endif
            // Reviewer/demo preview: show bundled sample data instead of binding
            // to the (empty, un-synced) real store. No network, no login.
            if state.isPreviewMode {
                vm.loadSampleData()
                // Entering preview takes back any alarm the student's real
                // work had scheduled; later reschedules keep cancelling them.
                scheduler.cancelAlarms()
                // Dropped, not acted on: the sample data is not the student's
                // work (`LoudAlertActions.disposition`).
                isDashboardBound = true
                takeLoudAlertActions()
                return
            }
            vm.bind(to: state)
            // After the bind, never before: on a cold launch caused by a tap
            // on a loud alert's button the action is already waiting, and the
            // item it names is only in `vm.items` once the view model has
            // loaded. The flag is what makes "never before" true for the
            // `.onChange` below too, which can fire between this view's first
            // render and this closure.
            isDashboardBound = true
            takeLoudAlertActions()
            openDuoSignInIfAsked()
            decideOverdueLesson()
        }
        // Every later tap, with the dashboard already on screen.
        .onChange(of: actionInbox.queue) { _, queue in
            guard !queue.isEmpty else { return }
            takeLoudAlertActions()
        }
        .onChange(of: vm.items) { _, _ in decideOverdueLesson() }
        .task {
            // Read Duo's trust cookie once up front. The loop below sleeps
            // five minutes before its first `refresh()`, and
            // `onChange(of: scenePhase)` does not fire for the phase the view
            // starts in, so without this a trusted student would see Profile's
            // Duo line empty (or "not trusted yet") for the first five
            // minutes of every launch. Only the cheap cookie-jar read, kept
            // ahead of the launch pass below (which reads it again once its
            // network work is done) so Profile's line fills at once.
            await state.refreshDuoRememberSummary()
            // Run the session-sourced half of the refresh once, now, instead
            // of waiting out the loop's first sleep. Until this line existed
            // nothing ran the Canvas chain at a cold launch:
            // `onChange(of: scenePhase)` does not fire for the phase the view
            // starts in, the loop below sleeps five minutes before its first
            // pass, and `RootView`'s launch task fetches only the cookieless
            // calendar feed (plus the laptop sync). So a phone that locked
            // inside the first five minutes never ran Grade Watcher's
            // submission fetch, course intel, the course-material / Ed sync
            // or the session check until it next came to the foreground; on
            // 2026-10-23 a device went twenty minutes after launch with none
            // of them having run. Marco's parked `launch-submission-refresh`
            // (`56d27b9`) found the gap and split `refresh()` for it; this is
            // that split, narrowed.
            //
            // What it deliberately leaves out, on top of the feed fetch
            // (`RootView` has just started it, and `sync()` has no
            // reentrancy guard, so a second one is a double fetch):
            // `announceGradeChanges()` and `announceTurnedIn()`, which post
            // local notifications, and `deviceSyncPass()`, which `RootView`
            // ran seconds ago. A notice raised by this pass is not lost: it
            // waits in `pendingTurnedInNotices` / `pendingGradeChanges` and
            // the first pass of the loop (or the next activation) posts it,
            // so the cost is up to five minutes' delay on a "turned in"
            // confirmation, never a notification fired from a launch path
            // that has not been run on a device. The wrong fix is calling
            // `refresh()` here, or dropping the loop's first sleep, which
            // runs all of that.
            //
            // Beside the loud-alert inbox: the inbox hands out nothing until
            // `.onAppear` above has bound the view model and set
            // `isDashboardBound` (`takeLoudAlertActions`), whichever of
            // `.onAppear` and this task SwiftUI starts first, so a "turned
            // in" that cold-launched the app is never applied to an empty
            // list. This pass only reloads and replans; it completes nothing
            // itself. If it replans before that drain, the drain's own
            // replan (`needsReplan`) follows and takes the finished item's
            // buzzes back out.
            lastHourPoller.start(state: state, scheduler: scheduler, vm: vm, reason: .task)
            await refreshSessionSourcesAtLaunch()
            // Silent auto-refresh loop while the dashboard is on screen.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: Self.autoRefreshInterval)
                if Task.isCancelled { break }
                await refresh()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                lastHourPoller.start(state: state, scheduler: scheduler, vm: vm, reason: .active)
                // A tap back that landed while away shows without waiting for
                // the ten-minute pass.
                Task { await state.friendsRefreshTaps(minimumAge: FriendsPassRules.foregroundRefreshSpacing) }
                Task {
                    await scheduler.refreshAuthStatus()
                    // Before `refresh()`, whose first step is the network. See
                    // `replanFromLedger`.
                    await replanFromLedger()
                    // Inside the last hour before an alarm, ask Canvas's
                    // planner now, ahead of `refresh()` and its grades fetch
                    // (which the 15-minute throttle may skip).
                    await pollInsideTheHour(source: .foreground)
                    await refresh()
                }
            } else if phase == .background {
                // Only `.background` stops it. DEBUG traces of 2026-11-19
                // (20:53Z, and 04:26Z the day before) show "poller stop" with
                // no start after it while two refresh passes still ran: an
                // `.active -> .inactive` (a system overlay, Face ID, the
                // alarm's own full-screen alert, the app switcher) stopped
                // it, and nothing restarted it while the scene stayed
                // inactive. A planner GET while inactive is harmless and the
                // 5-minute loop keeps running then anyway.
                lastHourPoller.stop(reason: .background)
            }
        }
        // The reconnect cover (below) keeps this view mounted, so nothing
        // remounts it when the cover closes. The launch-time pass used to run
        // on that remount, because the old reconnect swapped the whole root to
        // `OnboardingView` and back, which re-ran `.task`; it has to be run
        // again here. Runs on a cancel as well as on a connect: a pass over an
        // unchanged session is cheap and settles the banner either way.
        .onChange(of: state.isReconnecting) { wasReconnecting, isReconnecting in
            guard wasReconnecting, !isReconnecting else { return }
            Task { await refreshSessionSourcesAtLaunch() }
        }
        .sheet(item: $editing, onDismiss: rescheduleNotifications) { item in
            EditDueSheet(
                assignment: item.assignment,
                overrideDate: Binding(
                    get: { vm.items.first(where: { $0.id == item.id })?.dueOverride },
                    set: { vm.setDue(item, to: $0) }
                )
            )
        }
        .sheet(item: $reviewingDraft, onDismiss: rescheduleNotifications) { review in
            AgentDraftReviewSheet(draftID: review.draftID)
                .environmentObject(state)
        }
        #if DEBUG
        .sheet(isPresented: $debugShowCodeSheet) {
            AgentCodeSheet().environmentObject(state)
        }
        .sheet(isPresented: Binding(get: { debugApproveLookup != nil },
                                    set: { if !$0 { debugApproveLookup = nil } })) {
            if let lookup = debugApproveLookup {
                AgentLinkApproveSheet(lookup: lookup).environmentObject(state)
            }
        }
        #endif
        .sheet(isPresented: $showAddSheet, onDismiss: rescheduleNotifications) {
            AddAssignmentSheet()
                .environmentObject(state)
        }
        // `onDismiss` replans reminders: a found card can be finished or have
        // its date edited in the sheet, and the dashboard's own sheets do the
        // same on the way out.
        .sheet(isPresented: $showAnnouncementFinds, onDismiss: rescheduleNotifications) {
            announcementFindsSheet
        }
        // A Canvas or Gradescope reconnect (`AppState.restartOnboarding(for:)`
        // with a single service, from a signed-in install) opens over the
        // dashboard instead of replacing the root, so the dashboard, its
        // refresh loop and its navigation stack stay where they were and a
        // cancelled reconnect costs the student nothing. iOS gets a full-screen
        // cover; macOS has no such presentation, so the same walk is a sheet.
        // Any other restart (the whole walk, preview mode, a first run) still
        // swaps the root, and `isReconnecting` is never true for them.
        // Presented from here, not from `RootView`: Settings and Grades are
        // pushes on this view's stack, never modal sheets, so there is no
        // second presentation for it to collide with.
        #if os(iOS)
        .fullScreenCover(isPresented: reconnectCoverBinding) { reconnectCover }
        #else
        .sheet(isPresented: reconnectCoverBinding) { reconnectCover }
        #endif
        #if os(iOS)
        .fullScreenCover(item: $overdueLesson) { overdueLessonCover(for: $0) }
        #else
        .sheet(item: $overdueLesson) { overdueLessonCover(for: $0) }
        #endif
        // The one-ask "include this class's readings?" popup that used to
        // live here (`CourseNudgeSheet`, driven off `pendingCourseNudge`)
        // was removed 2026-08-27 (docs/decisions.md): readings now import
        // automatically for every class unless the student has explicitly
        // excluded it via Settings' "Courses & content" toggle, so there is
        // nothing left to ask about at this point in the flow.
        // Settings is a push now, so there's no sheet-dismiss hook to hang this
        // on: returning to the dashboard is the moment class toggles, deletions
        // and renames need to be reflected in the list and in reminders.
        .onChange(of: path) { _, newPath in
            guard newPath.isEmpty else { return }
            vm.reload(preservingEdits: true)
            rescheduleNotifications()
        }
    }

    /// The dashboard itself: header, banners, the control row and the list.
    /// Always alive under the bar (hidden, not removed, on other tabs) so its
    /// scroll position survives.
    private var dashboardPage: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 18)

            // One-time feedback card from the update manifest; the
            // context exists only when `RootCore` has an unhandled
            // notice, and never for preview or demo data.
            if let feedback = feedbackNoticeContext, !state.isUsingFixtureData {
                FeedbackNoticeCard(
                    notice: feedback.notice,
                    open: feedback.open,
                    dismiss: feedback.dismiss
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            syncErrorBanner
                .padding(.horizontal, 20)
                .padding(.top, 12)

            notSavingBanner

            // The Canvas session's only voice (2026-11-02). Owner's
            // rule: the student signs in once and never sees a
            // sign-out banner again; the app fixes what breaks
            // silently. This line appears only for a slow
            // reconnection or for the few things only the student
            // can do (`AppState.canvasSessionStatusLine`). The clock,
            // `canvasSessionExpired` and a failed attempt never
            // produce it: on 2026-11-01 a banner built on those
            // showed over a live session.
            canvasSessionStatusLineView

            // "connected to claude": a connection that appeared while
            // the app was open (Marco, 2026-11-09: connecting was
            // "not that clear"). Same quiet line as the session's;
            // a tap puts it away.
            if let line = state.agentConnectionBanner {
                Button { state.agentConnectionBanner = nil } label: {
                    agentConnectedLine(line)
                }
                .buttonStyle(.plain)
            }

            // "maya joined · in 2 of your classes": a friend the last pass did
            // not have. A tap opens her sheet; the xmark puts it away.
            if state.friendsAvailable, let joined = state.friendsJoinedNotice {
                friendsJoinedLine(joined)
            } else if state.friendsAvailable, let digest = state.friendsDigestNotice {
                // Once a term, in the first three weeks: how many friends are
                // in your classes. A tap opens the Friends page.
                friendsNoticeLine(text: digest, icon: "person.2.fill", open: {
                    state.dismissFriendsDigestNotice()
                    path.append(.friends)
                }, dismiss: { state.dismissFriendsDigestNotice() })
            } else if FriendsIntro.shouldShow(
                available: state.friendsAvailable, setupLoaded: state.friendsSetup.loaded,
                verified: state.friendsSetup.verified, dismissed: state.friendsIntroDismissed,
                otherLine: state.friendsJoinedNotice != nil || state.friendsDigestNotice != nil) {
                friendsNoticeLine(text: FriendsCopy.seeWhosInYourClasses, icon: "person.2.fill",
                                  open: openFriendsSetup, dismiss: { state.dismissFriendsIntro() })
            }

            // Gradescope's own line, for a student whose connection the
            // server stopped recognising on two runs an hour apart
            // (`GradescopeReauthRule`). One line, no second-guessing
            // state: nothing renews a Gradescope session from the
            // phone, so there is no silent attempt to hide it behind.
            if state.needsGradescopeConnection {
                gradescopeReconnectBanner
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }

            HStack(alignment: .center, spacing: 8) {
                DashViewPicker(selection: $filter)
                ClassFilterMenu(courses: filterableCourses, selection: $classFilter, counts: openCountsByCourse)
                addInlineButton
            }
            .padding(.horizontal, 20)
            // 10, not 14, since 2026-11-12 (Marco: "can you push the
            // todo, all, prev, that part up a few pixels").
            .padding(.top, 10)

            if let classFilter {
                ClassFilterChip(name: courseDisplayName(classFilter)) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) {
                        self.classFilter = nil
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Ends at the tab bar's top edge (2026-12-08): the bar is a bottom
            // safe-area inset of the stack's root, so the list no longer runs
            // under the home indicator. The 24pt tail only keeps the last card
            // off the bar; it was 112 for the floating ask button, now gone.
            ScrollView {
                listContent
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                    .animation(.spring(response: 0.35, dampingFraction: 0.85), value: vm.items)
            }
        }
    }

    /// The three pages of the bottom bar (2026-12-08; the owner asked for
    /// ChatGPT's layout). Why not a system `TabView`: the 5-minute refresh
    /// loop, the Sweeper reads and notification routing are modifiers on this
    /// view, and a `TabView` would tear down or never start what sits in its
    /// unselected tabs. So home stays alive (opacity 0, no hits, hidden from
    /// VoiceOver), ask is created on first visit and then kept, and the more
    /// grid is stateless.
    ///
    /// Since 2026-12-08 the change between pages is animated (Marco: "a nice
    /// jump kind of sensation that's smooth"): the page you open slides in
    /// from its side of the bar and the one you leave eases out the same way
    /// (`TabTransitionStyle.slide`, `SmoothTabMotion`). Marco later found it
    /// "not that bad"; it keeps that look exactly, with the ask page now
    /// built before the change (`prepareForTab`), and a DEBUG build can try
    /// four other styles. The layering is unchanged:
    /// `TabPageMotion` only poses home and ask in place, and `TabPageSlot` mounts the degree page
    /// and the first ask page with a transition, so home is never rebuilt and
    /// a chat in progress is never torn down. Each animation is scoped to the
    /// page's own opacity, scale and offset; nothing inside a page animates
    /// because the tab changed.
    private var tabPages: some View {
        tabPagesStack
            // Friends: the tap's peek arrival (gated inside the modifier).
            .modifier(FriendsTapPeekLayer())
    }

    private var tabPagesStack: some View {
        ZStack {
            dashboardPage
                .modifier(TabPageMotion(page: .home, selected: tab))
            TabPageSlot(.ask, selected: tab, arrivingFrom: askArrivesFrom, value: askSnapshot) { snapshot in
                AskTabPage(snapshot: snapshot, generation: askGeneration,
                           onFreshChange: { askIsFresh = $0 })
                    .equatable()
            }
            TabPageSlot(.degree, selected: tab, isMounted: tab == .degree && state.degreeFeatureAvailable) {
                // The degree page as a tab root (2026-12-11). It has no back
                // chevron and never dismisses itself; its hub pushes pages
                // with its own `navigationDestination(item:)`, which this
                // stack serves, and those pages cover the bar like any push.
                DegreeProgressView()
                    .environmentObject(state)
            }
        }
    }

    /// Runs in the bar's tap, before the tab changes (`SmoothTabBar.willSelect`),
    /// so the ask page is built in the same update that starts the change and
    /// the motion starts with nothing left to build. Built afterwards, in
    /// `onChange(of: tab)`, the page (a fresh snapshot, and `AssistantView.init`
    /// reading every saved chat from disk) landed a frame into the motion and
    /// the change stuttered at its start (2026-12-08, `TabTransitionStyle`).
    private func prepareForTab(_ next: SmoothTab) {
        guard next == .ask else { return }
        // The first visit mounts the page; it arrives from the side of the
        // tab it left. Written only then, so an ordinary tab switch costs no
        // second redraw of this view.
        if askSnapshot == nil { askArrivesFrom = tab }
        // First visit, or an empty chat: open on a fresh snapshot of the
        // student's data. A chat in progress is left alone.
        if askSnapshot == nil || askIsFresh { rebuildAskPage() }
    }

    /// Takes a new snapshot of the student's data and bumps the generation in
    /// the same update, so `AskTabPage` is never built from a nil or stale
    /// snapshot. Called on the first visit, on entering ask while the chat is
    /// empty, and by `-LHFShowAssistant`; never from `body`.
    private func rebuildAskPage() {
        askSnapshot = AskSnapshot(
            courseCodes: state.allCourseCodes(),
            contextDocument: state.assistantContextDocument(),
            knowledge: state.assistantKnowledge,
            work: state.assistantWorkItems(),
            userName: state.userName,
            canvasHost: state.canvasBaseURL.host,
            allowBackend: state.canvasInstallation.id == CanvasInstallation.penn.id,
            savesHistory: !state.isUsingFixtureData
        )
        askGeneration += 1
    }

    /// The tabs the bar shows: degree only where the install has it
    /// (`SmoothTab.available(degree:)`).
    private var availableTabs: [SmoothTab] {
        SmoothTab.available(degree: state.degreeFeatureAvailable)
    }

    /// Decided once per process on the first non-empty item list; the key is
    /// written when the cover appears so a kill mid-screen never shows it
    /// twice and a cover that failed to present costs nothing.
    private func decideOverdueLesson() {
        guard isDashboardBound, !overdueLessonDecided, !vm.items.isEmpty else { return }
        let store = OverdueSwipeLessonStore()
        #if DEBUG
        if OverdueSwipeLesson.isForced {
            overdueLessonDecided = true
            overdueLesson = OverdueSwipeLesson.forcedCandidate(in: vm.items, now: Date())
            return
        }
        #endif
        let candidate = OverdueSwipeLesson.candidate(in: vm.items, now: Date())
        guard OverdueSwipeLesson.shouldShow(hasCandidate: candidate != nil, alreadyShown: store.hasShown,
                                            usingFixtureData: state.isUsingFixtureData,
                                            reconnecting: state.isReconnecting) else {
            // A reconnect in progress leaves it undecided so it is asked again.
            if store.hasShown || state.isUsingFixtureData || candidate == nil { overdueLessonDecided = true }
            return
        }
        // The key is written by the cover's `onAppear`, not here: if another
        // sheet is up, the cover never presents and the lesson must survive.
        overdueLessonDecided = true
        overdueLesson = candidate
    }

    /// The two closures are the timeline's own `onCommit`/`onComplete` wiring,
    /// byte for byte, so the lesson writes exactly what a dashboard swipe
    /// writes and nothing else.
    private func overdueLessonCover(for item: DashItem) -> some View {
        OverdueSwipeLessonView(
            item: item,
            overdueDays: OverdueSwipeLesson.overdueDays(of: item, now: Date()),
            onCommit: { vm.commitCompletion(item) },
            onComplete: {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    vm.complete(item)
                }
                rescheduleNotifications()
            },
            onDismiss: { overdueLesson = nil }
        )
        .lhfSheetTheme()
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
        .onAppear {
            #if DEBUG
            if OverdueSwipeLesson.isForced { return }
            #endif
            OverdueSwipeLessonStore().markShown()
        }
    }

    private func openDuoSignInIfAsked() {
        // Waits for the dashboard to bind (the loud-alert inbox's rule); this
        // view only exists past onboarding and the update wall.
        guard duoNotice.pendingOpen, isDashboardBound else { return }
        duoNotice.consume()
        state.restartOnboarding(for: .canvas)
    }

    private func openAmbassadorIfAsked() {
        guard ambassador.pendingOpen else { return }
        ambassador.consumePendingOpen()
        path = [.ambassador]
    }

    /// Reads `AppState.isReconnecting`; the only write it makes is closing the
    /// cover, which a macOS sheet's own dismissal (Escape) also arrives at.
    private var reconnectCoverBinding: Binding<Bool> {
        Binding(
            get: { state.isReconnecting },
            set: { if !$0 { state.dismissReconnect() } }
        )
    }

    /// The same `OnboardingView` the root shows, started at the service being
    /// reconnected. A presentation inherits neither the app's colour scheme nor
    /// its theme (`SheetTheme.swift`), so it is re-applied here; the two
    /// environment objects are passed explicitly, as every other presentation
    /// in this app does. A macOS sheet sizes to its content, so it is given the
    /// root window's minimum.
    private var reconnectCover: some View {
        OnboardingView(
            destination: state.onboardingDestination,
            hasChosenSchool: state.hasChosenCanvasInstallation
        )
        .environmentObject(state)
        .environmentObject(scheduler)
        .lhfSheetTheme()
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
    }

    /// Opens the existing add sheet, whose weekly-repeat toggle creates a
    /// recurring task without changing the dashboard's data flow.
    private var addInlineButton: some View {
        Button { showAddSheet = true } label: {
            // Lemon since 2026-11-11: tomato went to the Sweeper (Marco: "make
            // the plus a different color and make that the color of Smooth
            // Sweeper"). Not teal (the profile button beside the Sweeper),
            // not cobalt (the class filter next to it), not grape (ask and the
            // agent), not marigold (the megaphone).
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.smoothLemonInk)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color.smoothLemon.opacity(0.32)))
                // Drawn 38pt, tappable 44pt: the same inset `DashCircleIcon`
                // gives the filter button next to it, so the three controls
                // share one hit size without widening the row.
                .contentShape(Circle().inset(by: -3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("add assignment or recurring task")
        .help("add assignment or recurring task")
    }

    /// Unread finds plus unread plain announcements. The seen set lives on
    /// `AppState` (not view state) because the announcement sync marks the
    /// first fill of the log as seen while this view is already on screen.
    private var unreadAnnouncementCount: Int {
        state.unreadAnnouncementCount
    }

    private func openAnnouncements() {
        announcementNewIDs = state.openAnnouncementsSheet()
        showAnnouncementFinds = true
    }

    /// The megaphone, in the header (it was a 38pt control in the row under
    /// it until 2026-10-18). Same squircle as the alarm's and the menu's;
    /// only the action differs. The middle of the header's three buttons
    /// since 2026-12-11 (it was alone there from 2026-12-08).
    private var announcementFindsButton: some View {
        Button { openAnnouncements() } label: {
            // Marigold, the owner's pick (2026-10-18). The squircle is a fill
            // under an ink glyph, so the pastel is safe here; the sheet's own
            // teal accent is unchanged.
            headerButton(icon: "megaphone.fill", color: .smoothMarigold)
                // Unread only: the total never went down, so after the first
                // week it said nothing. No badge at all once everything's
                // been seen.
                //
                // Sits on the squircle's upper-right corner. The continuous
                // 15pt radius cuts the corner far less than the circle did,
                // so the same 2pt offsets still land on the shape. They leave it overhanging
                // the button frame by 2pt, which nothing above or beside it
                // clips (the profile button is 8pt away). A capsule, not a
                // circle, so "12" and "99+" widen it rather than overflow it.
                .overlay(alignment: .topTrailing) {
                    if unreadAnnouncementCount > 0 {
                        Text(AnnouncementSheetCopy.badgeText(unreadAnnouncementCount))
                            .font(.lhfMono(9, weight: .semibold))
                            .foregroundStyle(Color.smoothPaper)
                            .lineLimit(1)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 17, minHeight: 17)
                            .background(Capsule().fill(Color.smoothTomato))
                            .offset(x: 2, y: -2)
                            .transition(.scale.combined(with: .opacity))
                            .accessibilityHidden(true)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(unreadAnnouncementCount > 0 ? "announcements, \(unreadAnnouncementCount) new" : "announcements")
        .help("announcements")
    }

    /// The alarm, first of the header's three buttons (2026-12-11, Olisa:
    /// "alarm is a seperate button on the top right"; it was the more grid's
    /// "Alarm" tile). It opens the Sweeper's page. Drawn as it was when it
    /// last stood in this header: an ink `alarm.fill` on a 22% tomato wash
    /// (Marco, 2026-11-12: "it should still be red, but the icon should be
    /// black"; a solid tomato was "far too orange"), with the small dark-red
    /// "new" dot until the page has been opened once (`sweeperPageSeen`, set
    /// by `SweeperView`). The dot is "new", not "on": the whole-Sweeper
    /// switch has no control any more.
    private var alarmButton: some View {
        Button { path.append(.sweeper) } label: {
            headerButton(color: .smoothTomato, fillOpacity: 0.22) {
                Image(systemName: "alarm.fill")
                    .font(.system(size: Self.headerGlyphSize, weight: .semibold))
            }
            .overlay(alignment: .topTrailing) {
                if !sweeperPageSeen {
                    Circle()
                        .fill(Color.smoothTomatoInk)
                        .frame(width: 11, height: 11)
                        .overlay { Circle().stroke(Color.smoothPaper, lineWidth: 2) }
                        .offset(x: 3, y: -3)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("alarm")
        .help("alarm")
    }

    /// The menu, last of the header's three buttons (2026-12-11, Olisa:
    /// "classes and reminders are put into the first page on the top right").
    /// Classes and reminders were tiles on the more tab, and settings was
    /// that tab's gear; the tab is gone, so all three live here, in the
    /// order the tiles had them. A neutral squircle (`smoothMuted`, as the
    /// gear's was) so it does not read as a fourth accent beside the
    /// tomato alarm and the marigold megaphone.
    private var menuButton: some View {
        Menu {
            Button("Classes") { path.append(.classes) }
            Button("Reminders") { path.append(.reminders) }
            Button("Settings") { path.append(.settings) }
            if state.friendsAvailable { Button(FriendsCopy.menuRow) { path.append(.friends) } }
        } label: {
            headerButton(icon: "line.3.horizontal", color: .smoothMuted)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("more")
        .help("more")
    }

    /// The dark bar for the newest pending boop (mock C5), above the tab bar.
    /// Nothing at all while friends is unavailable or nobody has booped.
    @ViewBuilder
    private var friendsBoopBar: some View {
        if state.friendsAvailable, let boop = state.friends.newestBoop, state.friendsTapBarMayShow(boop),
           let friend = state.friends.friend(id: boop.from) {
            FriendsBoopBar(
                boop: boop, name: friend.firstName, code: friend.shared.first?.code,
                onBoopBack: {
                    Task {
                        _ = await state.friendsSendBoop(to: boop.from, emoji: boop.emoji)
                        await state.markBoopsSeen([boop.from])
                    }
                },
                onDismiss: { Task { await state.markBoopsSeen([boop.from]) } })
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Reschedule due-date reminders from the current (override-aware) items.
    private func rescheduleNotifications() {
        guard scheduler.isEnabled else { return }
        Task { await scheduler.reschedule(from: vm.items) }
    }

    /// Acts on the taps on a loud alert's buttons that are waiting, oldest
    /// first, once the dashboard is bound.
    ///
    /// The actions are drained out of the inbox before anything runs, so
    /// nothing here can be reached a second time for the same tap, however
    /// many times this view appears. What to do with each is decided by the
    /// pure `LoudAlertActions.dispositions`; this only carries it out.
    ///
    /// "turned in" is the swipe's own two calls, `vm.complete` and then
    /// `rescheduleNotifications()` (see the timeline's `onComplete`), plus
    /// taking the item's already-delivered alerts out of Notification Center.
    /// The re-plan is what keeps a completed item's buzzes from coming back:
    /// a completed item gets no alert. It runs once at the end of the batch,
    /// not once per action, and only if some "turned in" was handled.
    private func takeLoudAlertActions() {
        let actions = actionInbox.drain(isDashboardBound: isDashboardBound, now: Date())
        guard !actions.isEmpty else { return }

        let dispositions = LoudAlertActions.dispositions(
            for: actions, items: vm.items, isPreviewMode: state.isPreviewMode)
        for disposition in dispositions {
            switch disposition {
            case .drop:
                break
            case .complete(let item):
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                    vm.complete(item)
                }
                scheduler.clearDeliveredLoudAlerts(forAssignmentID: item.assignment.id)
            case .clearOnly(let assignmentID):
                scheduler.clearDeliveredLoudAlerts(forAssignmentID: assignmentID)
            case .open(let url):
                openURL(url)
            }
        }
        if dispositions.contains(where: \.needsReplan) {
            rescheduleNotifications()
        }
    }

    // MARK: Canvas session banner

    /// The Canvas status line: small text and a symbol, no card, no chevron.
    /// While a renewal is running it re-evaluates every second so "slow
    /// connection" can appear after 3 seconds; otherwise it is a plain read.
    @ViewBuilder
    private var canvasSessionStatusLineView: some View {
        if state.isSilentRenewalInFlight {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                canvasSessionStatusRow(state.canvasSessionStatusLine(at: context.date))
            }
        } else {
            canvasSessionStatusRow(state.canvasSessionStatusLine())
        }
    }

    @ViewBuilder
    private func canvasSessionStatusRow(_ line: AppState.CanvasSessionStatusLine) -> some View {
        switch line {
        case .none:
            EmptyView()
        case .reconnecting:
            statusLineLabel("slow connection \u{00B7} reconnecting")
        case .duoPush:
            statusLineLabel("approve the duo push on this phone")
        case .duoNeedsYou:
            Button { state.restartOnboarding(for: .canvas) } label: {
                statusLineLabel("duo needs you \u{00B7} tap to finish \u{2014} every 30 days, smooth can get signed out")
            }
            .buttonStyle(.plain)
        case .passwordChanged:
            Button { path.append(.classes) } label: {
                statusLineLabel("pennkey password changed \u{00B7} update in profile")
            }
            .buttonStyle(.plain)
        case .signInNeeded:
            Button { state.restartOnboarding(for: .canvas) } label: {
                statusLineLabel("sign in to canvas")
            }
            .buttonStyle(.plain)
        case .couldntSavePassword:
            Button { path.append(.classes) } label: {
                statusLineLabel("couldn\u{2019}t save pennkey \u{00B7} try again in profile")
            }
            .buttonStyle(.plain)
        }
    }

    /// Setup lives on the class sheet; with no current class, the Friends page.
    private func openFriendsSetup() {
        if let code = state.visibleCourseCodes().first {
            friendsTarget = .classSheet(code: code, mode: .here)
        } else {
            path.append(.friends)
        }
    }

    private func friendsJoinedLine(_ notice: FriendsJoinedNotice) -> some View {
        friendsNoticeLine(text: notice.text, icon: "person.crop.circle.badge.checkmark", open: {
            state.dismissFriendsJoinedNotice()
            friendsTarget = .friend(id: notice.id)
        }, dismiss: { state.dismissFriendsJoinedNotice() })
    }

    /// The one quiet friends line the joined notice and the term digest share.
    private func friendsNoticeLine(text: String, icon: String, open: @escaping () -> Void,
                                   dismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                    Text(text)
                        .font(.lhfSans(11))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(FriendsCopy.dismiss)
        }
        .foregroundStyle(Color.v2DateText)
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.top, 6)
    }

    private func agentConnectedLine(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(.lhfSans(11))
            Spacer(minLength: 0)
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
                .accessibilityLabel("dismiss")
        }
        .foregroundStyle(Color.v2DateText)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    private func statusLineLabel(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(.lhfSans(11))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.v2DateText)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    /// The Gradescope reconnect banner (the Canvas one became a status line on 2026-11-02), without
    /// rejected-password and Duo branches (neither exists for Gradescope).
    /// Opens the same single-service reconnect, which presents as a cover over
    /// this dashboard (`AppState.restartOnboarding(for:)`).
    private var gradescopeReconnectBanner: some View {
        Button {
            state.restartOnboarding(for: .gradescope)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .semibold))
                Text("reconnect gradescope")
                    .font(.lhfSans(12, weight: .semibold))
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.v2DateText)
            }
            .foregroundStyle(Color.v2Ink)
            .padding(12)
            .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("reconnect gradescope")
    }

    // MARK: Header

    /// The original v5 hierarchy, with Smooth's visual identity layered on top.
    private var header: some View {
        let now = Date()
        let weekday = Self.weekdayText(now)
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    ForEach(Self.dashboardTitlePointSizes, id: \.self) { size in
                        if ambassador.isSignedIn {
                            ambassadorTitle(pointSize: size)
                        } else {
                            headerTitle(weekday: weekday, pointSize: size)
                        }
                    }
                }
                .layoutPriority(1)
                .frame(height: Self.headerButtonSize, alignment: .center)

                // An ambassador gets no date line (Marco, 2026-11-22: "remove
                // the date entirely on the dashboard, just the users underneath
                // ambassador"): the one line under the title is how many people
                // at their school have the app, in the date line's own face,
                // and nothing at all until the server sends the count.
                if ambassador.isSignedIn {
                    if let plan = ambassador.plan, let users = plan.numbers?.schoolInstalls {
                        AmbassadorStatsLine(schoolLabel: plan.schoolLabel, users: users)
                    }
                } else {
                    Text(Self.dateText(now))
                        .font(.lhfMono(14, weight: .medium))
                        .foregroundStyle(Color.smoothMuted)
                }
            }

            // 2, not 12, since 2026-11-11: the title may sit right beside the
            // buttons (Marco: "even if the title sits a little closer"); the
            // buttons never move.
            Spacer(minLength: 2)

            // Three buttons since 2026-12-11 (Olisa's layout request): alarm,
            // megaphone, menu, left to right, 42pt squircles 8pt apart, the
            // size and spacing this header had when it last held three. The
            // megaphone was alone here from 2026-12-08 at 48 and then 52pt;
            // three of those would leave the title about 130pt less, so the
            // buttons give way and the title keeps shrinking through
            // `ViewThatFits` as it always has. Always all three, even with
            // nothing to list: a control that appears and disappears with the
            // sync leaves the header a different shape on every launch. The
            // title block is as tall as the buttons (`headerButtonSize`).
            // The group's right edge is the header's own 20pt inset, level
            // with the control row's + below it.
            HStack(spacing: Self.headerButtonSpacing) {
                alarmButton
                announcementFindsButton
                menuButton
            }
            .frame(height: Self.headerButtonSize)
        }
    }

    /// One indivisible title candidate. The faces keep their established
    /// italic/upright character, while both receive the exact same selected
    /// point size and the underline remains scoped to the wordmark alone.
    private func headerTitle(weekday: String, pointSize: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            SmoothWordmark(pointSize: pointSize)

            Text(" \(weekday)")
                .font(.lhfHeaderTitle(pointSize))
        }
        .foregroundStyle(Color.smoothInk)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }

    /// The title once the student has signed in as an ambassador (Marco,
    /// 2026-11-12: "Replace the Smooth ___ {day} with Ambassador with an
    /// underline, and a special icon for them. This is only when they become
    /// an ambassador"). "Ambassador" in the weekday's face at the same lockstep
    /// size, then the badge to its right (Marco, 2026-11-21; it led until then), with the wordmark's own gradient squiggle under
    /// the word so it reads as Smooth's. Nothing else in the header moves;
    /// signing out brings "Smooth {weekday}" back on the next draw, because
    /// `ambassador` is observed.
    private func ambassadorTitle(pointSize: CGFloat) -> some View {
        // The same view as the "Smooth" wordmark, so it squiggles and shines
        // on a tap and backflips on three (Marco, 2026-11-12: "the ambassador
        // squiggle needs to squiggle when you touch it. Super important").
        // The medal is drawn like the header buttons and sits under the same
        // squiggle as the word; a tap also opens the page, so the student
        // never has to go through Profile for it.
        SmoothWordmark(
            pointSize: pointSize,
            text: "Ambassador",
            font: .lhfHeaderTitle(pointSize)
        ) {
            path = [.ambassador]
        }
        .foregroundStyle(Color.smoothInk)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("ambassador")
        .accessibilityAddTraits(.isButton)
    }

    /// The ambassador's badge in the header. A medal: earned, and nothing
    /// else in the app uses it (the megaphone is announcements, the star
    /// would read as a rating).
    static let ambassadorBadgeSymbol = "medal.fill"

    /// The header's squircle: the alarm's, the megaphone's and the menu's.
    /// One drawing, so a button added later cannot drift in size, fill or
    /// stroke. A squircle, not a rounded square: `.continuous` corners are
    /// what make it one, and 0.32 of the side matches the other controls. The
    /// owner replaced the circles with these on 2026-11-06.
    ///
    /// **42pt since 2026-12-11** (Olisa's request for three buttons: alarm,
    /// megaphone and menu). The row is 8pt-spaced (`headerButtonSpacing`) so
    /// the three take 142pt, and the title gives way through `ViewThatFits`
    /// (`dashboardTitlePointSizes`) rather than the buttons: the owner's old
    /// rule for this header. Larger would crowd "Smooth Wednesday" off its
    /// larger sizes on a 375pt phone. The glyph is 17pt, the 0.4 of the side
    /// these squircles always had.
    ///
    /// History: 42pt from 2026-11-10, when the broom made three buttons; 48pt
    /// on 2026-12-08 (Marco: "make the announcements button larger") and 52pt
    /// the same night, when the megaphone stood alone; the wizard page's
    /// history button kept that 52 on its own (`AssistantView.cornerSize`),
    /// so the two pages do not share a size any more.
    static let headerButtonSize: CGFloat = 42
    /// The space between the header's buttons.
    static let headerButtonSpacing: CGFloat = 8
    /// The glyph in a header button.
    static let headerGlyphSize: CGFloat = 17
    private static let headerShape = RoundedRectangle(cornerRadius: headerButtonSize * 0.32, style: .continuous)

    private func headerButton(icon: String, color: Color) -> some View {
        headerButton(color: color) {
            Image(systemName: icon)
                .font(.system(size: Self.headerGlyphSize, weight: .semibold))
        }
    }

    /// `fillOpacity` and `glyph` are 0.18 and ink for every button but the
    /// Sweeper's, which wears the +'s old tomato (see `alarmButton`).
    private func headerButton<Glyph: View>(color: Color, fillOpacity: Double = 0.18,
                                           glyph glyphColor: Color = .smoothInk,
                                           @ViewBuilder glyph: () -> Glyph) -> some View {
        glyph()
            .foregroundStyle(glyphColor)
            .frame(width: Self.headerButtonSize, height: Self.headerButtonSize)
            .background(Self.headerShape.fill(color.opacity(fillOpacity)))
            // No outline since 2026-12-08 (Marco: "remove the outline of the
            // announcements button"): the 18% wash alone draws the squircle.
            // Touched 1pt beyond the drawing all round: 42pt drawn, 44pt
            // touched, the platform's minimum.
            .contentShape(Self.headerShape.inset(by: -1))
    }

    /// Silent refresh: re-fetch the cookieless Canvas feed, re-sync Gradescope
    /// from its persisted session, then reload the dashboard. Runs on
    /// activation (`onChange(of: scenePhase)`, which does not fire for the
    /// initial phase) and on the 5-minute loop, whose first pass comes after
    /// the sleep. At a cold launch the feed half is `RootView`'s
    /// `syncIfConfigured()` and the `.task` above runs the session-sourced
    /// half once by itself (`refreshSessionSourcesAtLaunch()`); this function
    /// is not called then, because it also posts notifications and runs the
    /// laptop sync. There's no manual sync button. `LHFScenes.swift`'s
    /// menu-bar copy mirrors the call order here.
    ///
    /// The order is the one this function always had; it is only cut into
    /// `fetchSessionSources()` and `settleAfterFetch()` so the launch pass can
    /// reuse the two halves without the calls that belong to this one.
    private func refresh() async {
        // Recompute and wait for Canvas's answer before fetching: when the
        // 24-hour clock alone says "expired" this asks Canvas and re-stamps
        // the live session (or, on a dead one, starts the renewal), so the
        // fetches below run on the verdict instead of racing it.
        state.refreshCanvasSessionExpiredState()
        await state.awaitPendingSessionProbe()
        await state.syncIfConfigured()
        await fetchSessionSources()
        // Encrypted sync with the paired laptop. Before the reload and the
        // reschedule below, so what a remote device ticked or moved reaches
        // the lists and the reminders in this same pass. A no-op without a
        // key, throttled to once per two minutes, never a banner.
        await state.deviceSyncPass()
        await state.agentOffSwitchCleanupPass()
        await state.agentSnapshotPass()
        // Before the reload in `settleAfterFetch`, so a new draft's chip is on
        // its card in this same pass.
        await state.agentDraftsPass()
        // Friends: after the snapshot passes, foreground only, throttled to ten
        // minutes, silent, and a no-op while `FeatureFlags.friends` is false.
        await state.friendsPass()
        await state.postFriendsJoinedNoticesIfDue(scheduler: scheduler, appActive: scenePhase == .active)
        await settleAfterFetch()
        await announceGradeChanges()
        await announceTurnedIn()
        await announceAgentDrafts()
    }

    /// "Claude drafted …", once per draft (`AgentDraftNotices`). Posted with
    /// the turned-in notices' rules: never asks for permission, silent when
    /// reminders are off.
    private func announceAgentDrafts() async {
        let notices = state.pendingAgentDraftNotices
        guard !notices.isEmpty else { return }
        state.pendingAgentDraftNotices = []
        await scheduler.postAgentDraftNotifications(notices)
    }

    /// The cold-launch pass: the cookie-authenticated fetches and the
    /// session check, then reload and replan. No feed sync, no laptop sync and
    /// no notification drains; see the comment at the call in `.task`.
    private func refreshSessionSourcesAtLaunch() async {
        // First, before the renewal wait and every fetch below: the reminders
        // and alarms are re-planned from the ledger as it stands. See
        // `replanFromLedger`.
        await replanFromLedger()
        // `AppState.init` has already judged the saved Canvas session, and when
        // it found the cookies aged or missing it started a silent renewal.
        // That renewal is the whole reason this pass exists on a phone that
        // was locked for a day: run the Canvas chain before it finishes and
        // `refreshCanvasGrades` meets an empty cookie jar, returns at its
        // guard, and nothing runs until the loop's first five-minute tick,
        // which is the gap this pass was written to close. So wait for it.
        // On a healthy session nothing is pending and this returns at once;
        // the background wake does the same before telling iOS it is done.
        // The probe first: a clock-only expiry is settled by asking Canvas,
        // and only a `.dead` answer starts the renewal waited on next.
        await state.awaitPendingSessionProbe()
        await state.awaitPendingSilentRenewal()
        // The throttle lift: inside the last hour before an alarm, one planner
        // read now, before the grades fetch and regardless of its throttle.
        await pollInsideTheHour(source: .launch)
        await fetchSessionSources()
        await settleAfterFetch()
    }

    /// One planner read when a Sweeper alarm is within the hour
    /// (`AppState.pollPlannerWindowIfInsideTheHour`, the one place that is
    /// decided). Skipped until the dashboard is bound, because `vm.items` is
    /// empty before that and an empty list has no next ring.
    private func pollInsideTheHour(source: WakeSource) async {
        guard isDashboardBound else {
            #if DEBUG
            DebugWakeLog.record(source: source, outcome: "skip unbound", duration: 0,
                                cancelledRequests: 0, cancelledAlarms: 0)
            #endif
            return
        }
        let ring = scheduler.nextSweep(in: vm.items)?.ringAt
        #if DEBUG
        if !LastHourPoll.insideTheHour(now: Date(), nextRing: ring) {
            let word = ring == nil ? "skip nil-ring"
                : (ring! <= Date() ? "skip past-ring" : "skip far-ring")
            DebugWakeLog.record(source: source, outcome: word, duration: 0,
                                cancelledRequests: 0, cancelledAlarms: 0)
        }
        #endif
        await state.pollPlannerWindowIfInsideTheHour(nextRing: ring, source: source)
    }

    /// Reloads the dashboard from the ledger and re-plans the reminders and
    /// alarms from it, with no network in front.
    ///
    /// The plan used to be rebuilt only at the end of a pass, after the feed
    /// fetch, the Canvas chain and, at a cold launch, a silent renewal that
    /// can wait out thirty seconds (`awaitPendingSilentRenewal`). So on a slow
    /// or dead network the reminders and alarms were as old as the last pass
    /// that got through, and an item the student had ticked off, or an edit
    /// they had made, was still ringing for it (hardening plan C7, NOT-12,
    /// SYN-08). The ledger is on disk and `AppState` loaded it in `init`, so
    /// what is already known can be planned at once; the pass after the fetch
    /// (`settleAfterFetch`) plans again from whatever the fetch added. The
    /// wrong fix is to move the replan out of `settleAfterFetch`: the fetch's
    /// news still has to reach the plan.
    ///
    /// **Only once the dashboard is bound.** Until `.onAppear` has bound the
    /// view model, `vm.items` is empty, and a plan made from an empty list
    /// takes every pending reminder and alarm back (the same trap
    /// `NotificationActionInbox.drain` guards). `.task` and `.onAppear` can
    /// start in either order, so the flag is checked, not assumed; when it is
    /// not set yet this does nothing and the pass after the fetch plans.
    ///
    /// Run at launch (`refreshSessionSourcesAtLaunch`, so also when the
    /// reconnect cover closes) and on returning to the foreground. Not in
    /// `refresh()`'s five-minute loop: a pass there plans after its fetch
    /// anyway, and a second plan before it would only be a second full re-add
    /// of the queue every five minutes.
    private func replanFromLedger() async {
        guard isDashboardBound else { return }
        vm.reload(preservingEdits: true)
        if scheduler.isEnabled { await scheduler.reschedule(from: vm.items) }
    }

    /// Gradescope's scrape, then the Canvas fetch that is the only source of
    /// Canvas submission state and carries course intel and the
    /// course-knowledge / Ed sync with it.
    private func fetchSessionSources() async {
        await AutoSyncCoordinator.syncConnectedServices(state: state)
        await AutoSyncCoordinator.refreshCanvasGrades(state: state)
    }

    /// Everything after the fetches that needs no network of its own: the
    /// session-expiry check and silent renewal, the Duo read, the reload, the
    /// badge and the reminder replan.
    private func settleAfterFetch() async {
        // A server-side account deletion a disconnect asked for and the
        // network refused is retried here, in the background, on every pass
        // until it lands (`PendingBackendDeletion`). Not awaited: it must
        // never hold up the reload and the reminder replan below.
        state.startPendingBackendDeletionRetryIfNeeded()
        state.refreshCanvasSessionExpiredState()
        // Retry a silent Canvas renewal if the policy says one is due (it
        // does nothing while awaiting Duo, after a rejected password, or
        // inside the cooldown). Rides this existing activation/5-minute
        // cadence rather than a timer of its own.
        state.retrySilentRenewalIfDue()
        // Duo's trust, renewed before it lapses (a forced hidden sign-in,
        // at most once a week, only while everything else is healthy).
        state.renewDuoTrustIfDue()
        // Path@Penn's session, kept warm quietly (no status, no sheet).
        state.keepPathSessionIfDue()
        // Cheap (one cookie-jar read, no network) — refreshed on the same
        // activation/5-minute cadence as everything else here (and once at
        // launch by the `.task` above) so
        // Settings' "stay signed in" footer and the diagnostics report never
        // show a stale read of how long Duo will keep skipping its prompt.
        await state.refreshDuoRememberSummary()
        vm.reload(preservingEdits: true)
        // The megaphone's badge is stored, not recomputed per read. A sync
        // rebuilds and refreshes it, but a post that ages out of the 7-day
        // window, or a found task whose time passes, changes the count with
        // no data change at all, so the loop that keeps the app alive moves
        // it too.
        state.refreshAnnouncementBadge()
        if scheduler.isEnabled { await scheduler.reschedule(from: vm.items) }
        // A Duo push nobody approved for an hour: one notice per latch.
        await state.postDuoWaitNoticeIfDue(scheduler: scheduler)
        // Backstop: the minute poller is foreground-only and has, once on a
        // device, made no read while an alarm was inside the hour
        // (2026-11-18). This makes every refresh pass inside the hour a
        // planner read as well, outside the grades fetch's 15-minute
        // throttle; outside the hour it costs nothing.
        // Revive the poller on every refresh pass: `start` is idempotent
        // (it guards `task == nil`), so a running one costs nothing, and a
        // stopped one is back even when the `.active` transition was never
        // delivered to `.onChange`.
        if scenePhase != .background {
            lastHourPoller.start(state: state, scheduler: scheduler, vm: vm, reason: .settle)
        }
        await pollInsideTheHour(source: .foreground)
        // The server wake: ask iOS for a token (no prompt) and tell the server
        // when the plan's moments changed. Foreground only; never a wake.
        SweeperWakeRegistrar.registerIfNeeded(state: state, scheduler: scheduler)
        await state.sweeperWakePass(plan: scheduler.plannedAlarms(from: vm.items),
                                    remindersOn: scheduler.isEnabled, sweeperOn: scheduler.loudAlertEnabled)
    }

    /// Drains "Turned in ✓" confirmations the same way grade changes drain —
    /// after `reschedule`, via the view-owned scheduler, so `AppState` stays
    /// free of notification plumbing (see `pendingTurnedInNotices`).
    private func announceTurnedIn() async {
        let notices = state.pendingTurnedInNotices
        guard !notices.isEmpty else { return }
        state.pendingTurnedInNotices = []
        await scheduler.postTurnedInNotifications(notices)
    }

    /// Drains any grades the refresh found had changed and posts them. Done
    /// after `reschedule` on purpose: that call clears pending requests, and
    /// draining afterwards keeps the ordering obvious even though grade
    /// notifications are delivered immediately rather than queued.
    private func announceGradeChanges() async {
        let changes = state.pendingGradeChanges
        guard !changes.isEmpty else { return }
        state.pendingGradeChanges = []
        await scheduler.notifyGradeChanges(changes)
    }

    // MARK: List

    @ViewBuilder
    private var listContent: some View {
        switch filter {
        case .thisWeek:
            let sections = filteredByClass(vm.todoSections())
            VStack(spacing: 0) {
                timeline(sections: sections, showsTodoEmptyState: true)
            }
        case .all:
            let sections = filteredByClass(vm.allSections())
            VStack(spacing: 0) {
                timeline(sections: sections)
            }
        case .done:
            DoneView(
                sections: filteredByClass(vm.doneSections()),
                weeklyDone: vm.weeklyProgress().done,
                onUncomplete: { item in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        vm.uncomplete(item)
                    }
                    rescheduleNotifications()
                }
            )
        }
    }

    // MARK: Class filter

    /// The same class list Profile shows (`visibleCourseCodes`), not just
    /// classes that currently have cards: a class with nothing due this
    /// week — CIS 3990 on a real phone, 2026-09-24 — is still one you'd
    /// want to filter to, if only to see that it's clear.
    private var filterableCourses: [(key: String, name: String)] {
        state.visibleCourseCodes()
            .map { (key: $0, name: state.courseDisplayName($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func courseDisplayName(_ key: String) -> String {
        filterableCourses.first { $0.key == key }?.name ?? key
    }

    /// Open (not-yet-done) item counts per class, straight off the pool the
    /// dashboard already loaded — no new fetch, just a group-by over
    /// `vm.items` for the "PHYS 151 · 3" line in the class filter menu.
    private var openCountsByCourse: [String: Int] {
        vm.items.reduce(into: [:]) { counts, item in
            guard !item.isCompleted else { return }
            counts[item.assignment.course, default: 0] += 1
        }
    }

    private func matchesClassFilter(_ item: DashItem) -> Bool {
        classFilter.map { item.assignment.course == $0 } ?? true
    }

    private func filteredByClass(_ sections: [DashSection]) -> [DashSection] {
        guard classFilter != nil else { return sections }
        return sections.compactMap { section in
            var section = section
            section.items = section.items.filter(matchesClassFilter)
            return section.items.isEmpty ? nil : section
        }
    }

    /// What the dashboard should show when there are no timeline sections to
    /// render. Distinguishes "still loading" and "sync failed" from a genuine
    /// "all caught up" — the old code always showed the celebratory empty state,
    /// so a student who opened the app mid-sync (or after a failed sync) with
    /// pending work was falsely told they were done.
    private enum DashboardStatus: Equatable {
        case loading
        case error(String)
        case caughtUp

        /// The Kit's name for it, so the foot's rule stays pure.
        var stairStatus: StairFoot.Status {
            switch self {
            case .loading: return .loading
            case .error: return .error
            case .caughtUp: return .caughtUp
            }
        }
    }

    /// Only meaningful when the visible tab has no sections. Uses the whole
    /// `vm.items` pool (not the filtered sections) so a background refresh can't
    /// flip an already-populated screen back to a spinner: once we have ANY real
    /// item, an empty "this week" genuinely means caught up for the week.
    private var emptyStateStatus: DashboardStatus {
        if !vm.items.isEmpty { return .caughtUp }
        if state.isLoading || state.isGradescopeLoading { return .loading }
        if let error = state.error { return .error(error) }
        // Connected but the first sync hasn't landed yet: treat as loading, not
        // "all caught up", so the very first frame after launch isn't a false
        // celebration before `refresh()` sets `isLoading`.
        if state.isCanvasConnected && state.lastSync == nil { return .loading }
        return .caughtUp
    }

    @ViewBuilder
    private func timeline(sections: [DashSection], showsTodoEmptyState: Bool = false) -> some View {
        if sections.isEmpty {
            switch emptyStateStatus {
            case .loading:            loadingState
            case .error:              errorState
            case .caughtUp:
                // A first-time install can have `awaitingCanvasCheck`
                // non-empty (see `AppState`'s doc comment on that property)
                // while every other bucket is genuinely empty — nothing
                // caught up yet, everything held pending a Canvas check.
                // `allDoneState`'s "go enjoy life" would be exactly
                // the false celebration this whole feature exists to
                // prevent, so this case takes priority over it here.
                if state.awaitingCanvasCheck.isEmpty {
                    if showsTodoEmptyState {
                        todoEmptyState
                    } else {
                        allDoneState
                    }
                } else {
                    awaitingCanvasCheckNotice
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                // Some items can be visible while others from a different,
                // not-yet-checked course are still held — the one-line notice
                // sits above the real sections rather than replacing them.
                if !state.awaitingCanvasCheck.isEmpty {
                    awaitingCanvasCheckNotice
                }
                ForEach(sections) { section in
                    TimelineSectionView(
                        section: section,
                        onComplete: { item in
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                                vm.complete(item)
                            }
                            rescheduleNotifications()
                        },
                        onEdit: { item in editing = item },
                        onRemove: { item in
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                                vm.removeOwnTask(item)
                            }
                            rescheduleNotifications()
                        },
                        // The swipe's write, made before the card animates away;
                        // `onComplete` above follows and finds it done.
                        onCommit: { item in vm.commitCompletion(item) },
                        // `undo` on a card a fact changed; the rebuild it
                        // triggers puts the card back as it was.
                        onUndo: { item in
                            vm.undoFacts(item)
                            rescheduleNotifications()
                        },
                        onReviewDraft: { item in
                            if let draft = item.agentDraft { reviewingDraft = AgentDraftReview(draftID: draft.draftID) }
                        },
                        onDraftOpened: { item in
                            guard let draft = item.agentDraft else { return }
                            Task { await state.markAgentDraftSeen(draft.draftID) }
                        }
                    )
                }
            }
        }
    }

    /// The megaphone sheet's content, built apart from `body` so that view's
    /// expression stays small enough to type-check.
    private var announcementFindsSheet: some View {
        AnnouncementFindsView(
            records: state.announcementSheetRecords(),
            newIDs: announcementNewIDs,
            // Classes the student has on only: the sheet never lists a
            // hidden class's posts, so its bubble would always be empty.
            courses: filterableCourses.filter { state.isCourseSelected($0.key) },
            facts: state.currentAppliedFacts(),
            findStates: state.announcementFindStates(),
            relevance: state.announcementRelevance
        )
    }

    /// The first-launch submission hold's on-screen half — see
    /// `AppState.awaitingCanvasCheck`'s doc comment for the underlying rule.
    /// Doubles as a small one-line notice above populated sections and as the
    /// whole empty-state content when nothing else has cleared the hold yet,
    /// which is why it carries `loadingState`'s `ProgressView` rather than
    /// inventing its own look for either spot.
    private var awaitingCanvasCheckNotice: some View {
        HStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.7)
            Text("checking canvas…")
                .font(.lhfSans(13))
                .foregroundStyle(Color.v2DateText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var allDoneState: some View {
        ZStack {
            chillArtwork(maxWidth: 320, opacity: 0.35)
            Text("go enjoy life")
                .font(.lhfSerif(46))
                .foregroundStyle(Color.v2Ink)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private var todoEmptyState: some View {
        SmoothTodoEmptyState()
    }

    /// The source illustration is black ink on white paper. Multiply makes
    /// that paper disappear in light mode, which is the whole trick there.
    ///
    /// Dark mode used to do `.colorInvert().blendMode(.screen)`, which reads
    /// as the obvious dual of multiply but is not one: inverting a
    /// black-ink-on-white drawing doesn't turn it into "cream ink on navy",
    /// it produces a photographic *negative* — the face (paper, bright)
    /// inverts to near-black and the ink (headphones, shadows) inverts to
    /// near-white, so the drawing reads as backwards: a dark face glowing
    /// out of pale headphones. `chillDarkArtwork` is a separately generated
    /// asset (`chill-dark.png`, built by flood-filling the paper from the
    /// image border so only the *enclosed* paper — the face, the headphone
    /// highlights — survives as opaque; everything reachable from the edge,
    /// paper and ink alike, is transparent) applied as a template tinted
    /// light blue (`Color.smoothCobaltInk`), so the lit areas read as moonlight
    /// and the navy `smoothPaper` ground shows through as the shadow, with
    /// no surrounding white rectangle to key out.
    @ViewBuilder
    private func chillArtwork(maxWidth: CGFloat, opacity: Double) -> some View {
        if colorScheme == .dark {
            chillDarkArtwork(opacity: opacity * 0.72)
                .frame(maxWidth: maxWidth)
        } else if let img = bundledImage("chill", ext: "jpg") {
            img
                .resizable()
                .scaledToFit()
                .frame(maxWidth: maxWidth)
                .blendMode(.multiply)
                .opacity(opacity)
                .accessibilityHidden(true)
        }
    }

    /// Shown in place of the "all caught up" art while the first sync is still in
    /// flight, so an empty screen doesn't read as "you're done".
    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("loading…")
                .font(.lhfSecondary(15))
                .foregroundStyle(Color.v2DateText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("loading your assignments")
    }

    /// Full-screen failure state, shown only when a sync failed AND there's
    /// nothing cached to fall back on. When we do have items, the slimmer
    /// `syncErrorBanner` surfaces the error without hiding the list.
    private var errorState: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Color.v2SpineRed)
            Text("couldn't sync")
                .font(.lhfSerif(30))
                .foregroundStyle(Color.v2Ink)
            Button { Task { await refresh() } } label: {
                Text("try again")
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.v2ToggleActiveTx)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(Capsule().fill(Color.v2Ink))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    /// A slim, dismissible notice shown above the list when a refresh failed but
    /// we still have (possibly stale) data to show. Makes sync failures visible
    /// on the dashboard itself — previously they only surfaced in Settings.
    @ViewBuilder
    private var syncErrorBanner: some View {
        if !vm.items.isEmpty, state.error != nil {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.v2SpineRed)
                    .padding(.top, 1)
                Text("couldn't sync")
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.v2Ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("retry") { Task { await refresh() } }
                    .font(.lhfSans(13, weight: .semibold))
                    .foregroundStyle(Color.v2SpineRed)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.v2SpineRed.opacity(0.10))
            )
            .accessibilityElement(children: .combine)
            .accessibilityLabel("couldn't sync. double-tap to retry.")
            .accessibilityAddTraits(.isButton)
        }
    }

    /// Quiet notice that nothing on this screen will survive a relaunch: the
    /// ledger fell back to memory, or its last write failed (see
    /// `AppState.showsNotSavingBanner` for the rule and why it is read here).
    /// Fixed words on purpose: the system error behind a failed write is
    /// nothing a student can act on, and there is no button because there is
    /// nothing in the app that fixes a full disk. The padding sits inside the
    /// `if` so a healthy dashboard has no gap where this would be.
    @ViewBuilder
    private var notSavingBanner: some View {
        if state.showsNotSavingBanner {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.smoothMarigoldInk)
                Text("not saving on this phone")
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.v2Ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.smoothMarigold.opacity(0.16))
            )
            .accessibilityElement(children: .combine)
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
    }

    // MARK: Date

    /// Cached rather than built per call: `DateFormatter` construction is
    /// expensive and this ran up to four times per header render (once per
    /// `ViewThatFits` candidate). Static members on a `View` are MainActor-
    /// isolated (see the CLAUDE.md trap on this), same as `body` itself, so a
    /// mutable `DateFormatter` here is only ever touched from one thread —
    /// no lock or `nonisolated(unsafe)` needed. `timeZone` is set per call,
    /// not baked in at creation, so a timezone change mid-session (travel,
    /// DST) is still reflected; only the locale is fixed at first use, which
    /// matches `DateFormatter`'s own default behaviour since iOS never
    /// changes locale without a relaunch.
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEEE"
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    private static func weekdayText(_ date: Date) -> String {
        weekdayFormatter.timeZone = .current
        return weekdayFormatter.string(from: date)
    }

    private static func dateText(_ date: Date) -> String {
        dateFormatter.timeZone = .current
        return dateFormatter.string(from: date)
    }
}

/// The "Smooth" wordmark and its squiggle. A tap sets the squiggle rolling
/// like a wave for a moment and sweeps a highlight across the letters — a
/// small reward for poking the logo, nothing more, so it does no work and
/// skips itself entirely under Reduce Motion.
struct SmoothWordmark: View {
    let pointSize: CGFloat
    /// "Smooth" in the wordmark face by default; the ambassador header passes
    /// "Ambassador" in the weekday's face (`ContentView.ambassadorTitle`).
    var text: String = "Smooth"
    var font: Font? = nil
    /// An SF Symbol drawn in front of the word as a header-button-style
    /// squircle (`WordmarkBadge`), under the same squiggle and shine.
    var badge: String? = nil
    var badgeColor: Color = .smoothMarigold
    /// The badge after the word instead of before it (the ambassador header
    /// since 2026-11-21, Marco: "move the ambassador to the left and then
    /// have the ambassador icon to the right of it"). The squiggle and the
    /// shine cover the whole row either way.
    var badgeTrailing: Bool = false
    /// The badge's side. Defaults to a size that follows the title; the
    /// ambassador header passes the header buttons' own size (Marco,
    /// 2026-11-22) so the medal is the same size as they are.
    var badgeSize: CGFloat? = nil
    /// Runs on every tap after the ripple or flip has been started.
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wavePhase: CGFloat = 0
    @State private var waveLift: CGFloat = 1
    @State private var shine: CGFloat = 0
    @State private var isPlaying = false
    /// The backflip: one full turn about the x axis, then reset to 0 with no
    /// animation so the next flip starts from the normal pose.
    @State private var flip: Double = 0
    @State private var taps = WordmarkTripleTap()

    /// The letters, with the badge in front when there is one. Used twice:
    /// drawn, and as the mask the shine sweeps through.
    private var letters: some View {
        HStack(alignment: .center, spacing: 6) {
            if let badge, !badgeTrailing {
                WordmarkBadge(symbol: badge, color: badgeColor, size: badgeSize ?? pointSize * 1.25)
            }
            if let font {
                Text(text).font(font)
            } else {
                Text(text).font(.lhfWordmark(pointSize))
            }
            if let badge, badgeTrailing {
                WordmarkBadge(symbol: badge, color: badgeColor, size: badgeSize ?? pointSize * 1.25)
            }
        }
    }

    var body: some View {
        letters
            .overlay { shineOverlay }
            .overlay(alignment: .bottomLeading) {
                SmoothSquiggle(phase: wavePhase, lift: waveLift)
                    .stroke(
                        LinearGradient(
                            colors: [.smoothTomato, .smoothMarigold, .smoothGrape],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                    )
                    .frame(height: 6)
                    .offset(y: 6)
            }
            .rotation3DEffect(.degrees(flip), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .contentShape(Rectangle())
            .onTapGesture(perform: tapped)
    }

    /// Every tap feeds the counter first (the ripple ignores taps while it
    /// plays, the counter must not); the third tap inside the window flips,
    /// the others ripple as before.
    private func tapped() {
        if taps.register(at: Date()), !reduceMotion {
            backflip()
        } else {
            play()
        }
        onTap?()
    }

    /// Marco, 2026-11-11: "if you click on the smooth button three times in a
    /// row, you should make the whole smooth thing do a 360, basically do a
    /// backflip ... then it goes back to normal and resets." One turn about
    /// the horizontal axis, ending exactly at 360, which looks like 0; then
    /// the angle is set back to 0 without animation. Skipped under Reduce
    /// Motion (the counter still resets).
    private func backflip() {
        lhfHapticLight()
        withAnimation(.easeInOut(duration: 0.8)) { flip = 360 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { flip = 0 }
        }
    }

    /// A soft white band masked to the glyphs, so only the letters catch
    /// the light; parked off the leading edge until a tap sweeps it across.
    private var shineOverlay: some View {
        GeometryReader { geo in
            let band = geo.size.width * 0.45
            LinearGradient(
                colors: [.white.opacity(0), .white.opacity(0.85), .white.opacity(0)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: band)
            .offset(x: -band + shine * (geo.size.width + band))
        }
        .mask(letters)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func play() {
        guard !reduceMotion, !isPlaying else { return }
        isPlaying = true
        lhfHapticLight()
        shine = 0
        withAnimation(.easeInOut(duration: 0.9)) { shine = 1 }
        withAnimation(.easeOut(duration: 0.25)) { waveLift = 1.8 }
        withAnimation(.linear(duration: 1.6)) { wavePhase += .pi * 4 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { waveLift = 1 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) {
            shine = 0
            isPlaying = false
        }
    }
}

/// The ambassador's medal in the header title: the header buttons' squircle
/// (continuous corners, radius 0.32 × size, an 18% wash and a 48% stroke of
/// its colour, an ink glyph), scaled to the title's point size so it reads as
/// one of them rather than a loose symbol (Marco, 2026-11-12: "make it like
/// the other icons").
struct WordmarkBadge: View {
    let symbol: String
    let color: Color
    let size: CGFloat

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(Color.smoothInk)
            .frame(width: size, height: size)
            .background(shape.fill(color.opacity(0.18)))
            .overlay { shape.stroke(color.opacity(0.48), lineWidth: 1.25) }
            .accessibilityHidden(true)
    }
}

/// Three taps on the wordmark inside `window` seconds fire once; the count
/// then starts again, and a tap after the window starts a new count. Pure and
/// clock-free (the caller passes the time), so the rule is tested with fixed
/// dates.
struct WordmarkTripleTap: Equatable {
    static let window: TimeInterval = 1.5
    private(set) var count = 0
    private(set) var firstTapAt: Date?

    /// True on the third tap of a run; the run resets either way.
    mutating func register(at now: Date) -> Bool {
        if let first = firstTapAt, now.timeIntervalSince(first) <= Self.window, count > 0 {
            count += 1
        } else {
            count = 1
            firstTapAt = now
        }
        if count >= 3 {
            count = 0
            firstTapAt = nil
            return true
        }
        return false
    }
}

/// A compact three-wave underline with a hand-drawn rhythm. It is drawn into
/// whatever width the overlay hands it — the rendered width of the Roobert
/// "Smooth" wordmark, scaled or not — so it always ends where the word ends
/// and never reaches the weekday. `phase` shifts the wave along its length
/// and `lift` scales its height; both animate, which is what makes the tap
/// read as a travelling wave instead of a redraw.
private struct SmoothSquiggle: Shape {
    var phase: CGFloat = 0
    var lift: CGFloat = 1

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(phase, lift) }
        set { phase = newValue.first; lift = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let amplitude = rect.height * 0.32 * lift
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + sin(phase) * amplitude))

        for step in 1...48 {
            let progress = CGFloat(step) / 48
            let x = rect.minX + rect.width * progress
            let y = rect.midY + sin(progress * .pi * 6 + phase) * amplitude
            path.addLine(to: CGPoint(x: x, y: y))
        }
        return path
    }
}

private struct SmoothTodoEmptyState: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                // Lemon on the navy ground read as a muddy yellow halo behind
                // the moonlit art; after sunset the disc is cobalt, matching
                // the art's pale-blue tint (owner's call, 2026-09-25).
                Circle()
                    .fill(colorScheme == .dark
                          ? Color.smoothCobalt.opacity(0.18)
                          : Color.smoothLemon.opacity(0.16))
                    .frame(width: 218, height: 218)
                    .scaleEffect(appeared ? 1 : 0.78)
                    .opacity(appeared ? 1 : 0)

                if !reduceMotion {
                    ForEach(Array(Self.confetti.enumerated()), id: \.offset) { index, piece in
                        EmptyStateConfettiPiece(piece: piece)
                            .offset(appeared ? piece.destination : .zero)
                            .rotationEffect(.degrees(appeared ? piece.rotation : 0))
                            .scaleEffect(appeared ? 1 : 0.18)
                            .opacity(appeared ? piece.opacity : 0)
                            .animation(
                                .spring(response: 0.62, dampingFraction: 0.68)
                                    .delay(0.06 + (Double(index) * 0.028)),
                                value: appeared
                            )
                    }
                }

                Group {
                    if colorScheme == .dark {
                        chillDarkArtwork(opacity: appeared ? 0.4 : 0)
                    } else if let img = bundledImage("chill", ext: "jpg") {
                        img
                            .resizable()
                            .scaledToFit()
                            .blendMode(.multiply)
                            .opacity(appeared ? 0.35 : 0)
                    }
                }
                .frame(maxWidth: 242)
                .scaleEffect(appeared ? 1 : 0.86)
                .offset(y: appeared ? -4 : 14)
                .animation(.spring(response: 0.68, dampingFraction: 0.76), value: appeared)
                .accessibilityHidden(true)
            }

            Text("go enjoy life")
                .font(.lhfSerif(46))
                .foregroundStyle(Color.v2Ink)
                .multilineTextAlignment(.center)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 8)
                .animation(.easeOut(duration: 0.34).delay(0.12), value: appeared)

            Text("nothing due soon")
                .font(.lhfMono(10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(Color.v2DateText)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 6)
                .animation(.easeOut(duration: 0.32).delay(0.18), value: appeared)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("nothing due soon. go enjoy life")
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                // Defer one run-loop so every piece gets a real origin frame;
                // otherwise SwiftUI may render the destination immediately.
                DispatchQueue.main.async {
                    appeared = true
                }
            }
        }
        .onDisappear { appeared = false }
    }

    private static let confetti: [EmptyStateConfetti] = [
        .init(destination: .init(width: -92, height: -68), rotation: -54, color: .smoothTomato, shape: .ticket, opacity: 0.85),
        .init(destination: .init(width: -50, height: -102), rotation: 34, color: .smoothMarigold, shape: .dash, opacity: 0.9),
        .init(destination: .init(width: 4, height: -112), rotation: -18, color: .smoothCobalt, shape: .dot, opacity: 0.8),
        .init(destination: .init(width: 62, height: -94), rotation: 58, color: .smoothGrape, shape: .ticket, opacity: 0.82),
        .init(destination: .init(width: 102, height: -48), rotation: -38, color: .smoothTeal, shape: .dash, opacity: 0.9),
        .init(destination: .init(width: 108, height: 18), rotation: 48, color: .smoothTomato, shape: .dot, opacity: 0.78),
        .init(destination: .init(width: 82, height: 72), rotation: -62, color: .smoothLemon, shape: .ticket, opacity: 0.88),
        .init(destination: .init(width: -78, height: 74), rotation: 46, color: .smoothCobalt, shape: .dash, opacity: 0.78),
        .init(destination: .init(width: -108, height: 24), rotation: -28, color: .smoothGrape, shape: .dot, opacity: 0.8),
    ]
}

/// Tiny deadline-colored paper pieces, shaped like the cards they celebrate
/// clearing. Their irregular destinations keep the burst playful, not glossy.
private struct EmptyStateConfetti {
    enum Shape { case ticket, dash, dot }
    let destination: CGSize
    let rotation: Double
    let color: Color
    let shape: Shape
    let opacity: Double
}

private struct EmptyStateConfettiPiece: View {
    let piece: EmptyStateConfetti

    var body: some View {
        Group {
            switch piece.shape {
            case .ticket:
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .frame(width: 13, height: 8)
            case .dash:
                Capsule().frame(width: 13, height: 4)
            case .dot:
                Circle().frame(width: 7, height: 7)
            }
        }
        .foregroundStyle(piece.color)
    }
}

#if DEBUG
#Preview {
    let vm = DashboardViewModel()
    vm.loadSampleData()
    return ContentView(previewVM: vm)
        .environmentObject(AppState())
        .environmentObject(NotificationScheduler())
        .frame(width: 430, height: 880)
}
#endif

/// The eight inputs of the ask page, captured when it is (re)built. They are
/// not rebuilt per redraw because the document, the work items and
/// `AssistantView.init` itself are costly: `init` makes an
/// `AssistantHistoryStore`, which decodes every saved chat from disk.
struct AskSnapshot {
    let courseCodes: [String]
    let contextDocument: String
    let knowledge: CourseKnowledgeBase
    let work: [WorkItem]
    let userName: String
    let canvasHost: String?
    let allowBackend: Bool
    let savesHistory: Bool
}

/// Hosts the ask page for the tab (2026-12-08). `ContentView` redraws on every
/// `AppState` publish while the student is on home, and the ask page is kept
/// alive beside the dashboard, so without this wrapper each redraw would
/// re-run `AssistantView.init` and its disk read. Used with `.equatable()`,
/// and `==` compares only the generation: the snapshot is replaced together
/// with a generation bump, and the callback only writes state.
struct AskTabPage: View, Equatable {
    let snapshot: AskSnapshot
    let generation: Int
    let onFreshChange: (Bool) -> Void

    nonisolated static func == (lhs: AskTabPage, rhs: AskTabPage) -> Bool { lhs.generation == rhs.generation }

    var body: some View {
        AssistantView(
            courseCodes: snapshot.courseCodes,
            contextDocument: snapshot.contextDocument,
            knowledge: snapshot.knowledge,
            work: snapshot.work,
            userName: snapshot.userName,
            canvasHost: snapshot.canvasHost,
            allowBackend: snapshot.allowBackend,
            savesHistory: snapshot.savesHistory,
            embeddedInTab: true,
            onFreshChange: onFreshChange
        )
        .id(generation)
    }
}
