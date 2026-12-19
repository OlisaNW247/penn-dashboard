import Foundation
import UserNotifications
import LowHangingFruitKit

/// Schedules local due-date reminders. Cross-platform: `UNUserNotificationCenter`
/// works on iOS 17 and macOS 14, and local notifications need no entitlement and
/// no Info.plist usage string. Notification logic lives in the app/UI layer (not
/// in the data-layer `AppState`) and reads the override-aware `DashItem`s from the
/// view-model so manually-adjusted due dates are respected.
///
/// **Two layers of settings, and only one of them lives here.** The properties
/// below (`isEnabled`, `leadOffsets`) are the
/// *global* configuration — the one control set in Settings → Reminders. Since
/// v4 there is a second, per-course layer in `CoursePreferences`: a mute, an
/// optional lead-time override, and a switch for recurring non-assignment work.
/// The planner consults both. Which one wins is decided by
/// `CoursePreferences.effectiveLeadOffsets(global:)`, and the global set stays
/// load-bearing precisely because a course that has never been configured
/// inherits from it rather than freezing a copy — see that property's note.
@MainActor
final class NotificationScheduler: ObservableObject {

    /// How far before a due date a reminder fires.
    ///
    /// **The enum itself moved into the Kit** (`Models/LeadOffset.swift`) when
    /// `CoursePreferences` grew a per-course `leadOffsets`: that type is in
    /// `LowHangingFruitKit`, which cannot import this module, so the shared
    /// vocabulary had to move down rather than be duplicated. This alias keeps
    /// `NotificationScheduler.LeadOffset` — the spelling Settings and every
    /// other call site already uses — resolving to exactly the same type, so
    /// nothing outside this file had to change.
    typealias LeadOffset = LowHangingFruitKit.LeadOffset

    @Published private(set) var isEnabled: Bool
    @Published private(set) var leadOffsets: Set<LeadOffset>
    /// Whether "Turned in ✓" confirmations post when a Grade Watcher refresh
    /// detects a new submission. Defaults ON (unlike reminders): the
    /// feature was requested as always-on, so the toggle exists to opt OUT.
    @Published private(set) var turnedInEnabled: Bool
    /// Whether an unsubmitted assignment gets the "loud" 10-minute alert (three
    /// Time Sensitive notifications a few seconds apart; see `loudAlerts`).
    /// Defaults ON for everyone, like `turnedInEnabled`: the owner asked for
    /// "make sure you don't miss any assignments", so the switch exists to
    /// opt OUT, and a missing key must read as on.
    @Published private(set) var loudAlertEnabled: Bool
    @Published private(set) var sweeperMinutes: Int
    @Published private(set) var sweeperSound: SweeperSound
    @Published private(set) var sweeperExcludedCourses: Set<String>
    /// A class's own lead time and sound, when it chose one. Absent means
    /// "follow the default", so changing the default moves every class that
    /// never chose (`SweeperSettings`). Versioned keys, because the shape
    /// (course -> value) is new and an older build must not misread it.
    @Published private(set) var sweeperMinutesOverrides: [String: Int]
    @Published private(set) var sweeperSoundOverrides: [String: SweeperSound]
    private static let sweeperMinutesOverridesKey = "notif.sweeperCourseMinutesV1"
    private static let sweeperSoundOverridesKey = "notif.sweeperCourseSoundV1"
    nonisolated static let sweeperMinuteOptions = [5, 10, 15, 20, 30, 60]
    var sweeperLead: TimeInterval { TimeInterval(sweeperMinutes * 60) }

    func setSweeperMinutes(_ minutes: Int) {
        guard Self.sweeperMinuteOptions.contains(minutes) else { return }
        sweeperMinutes = minutes
        defaults.set(minutes, forKey: "notif.sweeperMinutes")
        rescheduleAfterPreferenceChange()
    }

    func setSweeperSound(_ sound: SweeperSound) {
        sweeperSound = sound
        defaults.set(sound.rawValue, forKey: "notif.sweeperSound")
        rescheduleAfterPreferenceChange()
    }

    func setSweeperCourse(_ course: String, enabled: Bool) {
        if enabled { sweeperExcludedCourses.remove(course) }
        else { sweeperExcludedCourses.insert(course) }
        defaults.set(Array(sweeperExcludedCourses).sorted(), forKey: "notif.sweeperExcludedCourses")
        rescheduleAfterPreferenceChange()
    }

    func excludeSweeperCourses(_ courses: [String]) {
        sweeperExcludedCourses.formUnion(courses)
        defaults.set(Array(sweeperExcludedCourses).sorted(), forKey: "notif.sweeperExcludedCourses")
        rescheduleAfterPreferenceChange()
    }

    func resetSweeperCourses() {
        sweeperExcludedCourses = []
        defaults.removeObject(forKey: "notif.sweeperExcludedCourses")
        rescheduleAfterPreferenceChange()
    }

    /// Everything the Sweeper plans from, as one value (`SweeperSettings`).
    var sweeperSettings: SweeperSettings {
        SweeperSettings(
            isOn: loudAlertEnabled,
            defaultMinutes: sweeperMinutes,
            defaultSound: sweeperSound,
            excludedCourses: sweeperExcludedCourses,
            minutesOverrides: sweeperMinutesOverrides,
            soundOverrides: sweeperSoundOverrides)
    }

    /// Gives a class its own lead time; nil goes back to the default. An
    /// unoffered value is ignored, like `setSweeperMinutes`.
    func setSweeperCourseMinutes(_ course: String, minutes: Int?) {
        if let minutes {
            guard Self.sweeperMinuteOptions.contains(minutes) else { return }
            sweeperMinutesOverrides[course] = minutes
        } else {
            sweeperMinutesOverrides[course] = nil
        }
        persistSweeperOverrides()
        rescheduleAfterPreferenceChange()
    }

    /// Gives a class its own sound; nil goes back to the default.
    func setSweeperCourseSound(_ course: String, sound: SweeperSound?) {
        sweeperSoundOverrides[course] = sound
        persistSweeperOverrides()
        rescheduleAfterPreferenceChange()
    }

    /// Clears one class's lead time and sound. Whether the class is switched
    /// on or off is a separate choice and is left alone.
    func resetSweeperCourseOverrides(_ course: String) {
        sweeperMinutesOverrides[course] = nil
        sweeperSoundOverrides[course] = nil
        persistSweeperOverrides()
        rescheduleAfterPreferenceChange()
    }

    /// An empty map removes its key rather than storing `[:]`, so a student
    /// who never touched a class leaves nothing behind.
    private func persistSweeperOverrides() {
        if sweeperMinutesOverrides.isEmpty {
            defaults.removeObject(forKey: Self.sweeperMinutesOverridesKey)
        } else {
            defaults.set(sweeperMinutesOverrides, forKey: Self.sweeperMinutesOverridesKey)
        }
        if sweeperSoundOverrides.isEmpty {
            defaults.removeObject(forKey: Self.sweeperSoundOverridesKey)
        } else {
            defaults.set(sweeperSoundOverrides.mapValues(\.rawValue), forKey: Self.sweeperSoundOverridesKey)
        }
    }

    /// The soonest alarm that will really ring, for the Sweeper page's card.
    /// Nil while reminders are off as well as while the Sweeper is: `reschedule`
    /// returns before planning when reminders are off, so nothing is set.
    func nextSweep(in items: [DashItem], now: Date = Date()) -> SweepRing? {
        guard isEnabled else { return nil }
        let prefs = resolvedPreferences(nil)
        return SweeperSettings.nextSweep(in: items, now: now, settings: sweeperSettings,
                                         courseRemindersOn: { prefs.notificationsEnabled($0) })
    }
    @Published private(set) var authStatus: UNAuthorizationStatus = .notDetermined

    /// What the latest reschedule pass did, counted: the notifications the
    /// center took or refused, the stale ones taken back, the alarms AlarmKit
    /// would not hold. Nil until a pass has run. Not shown to the student and
    /// not persisted; it exists so a failed add is a number somewhere
    /// (`ReminderPassReport`, hardening plan C5). Set by `applyReminders`, so
    /// a pass that never got that far (reminders off) leaves the last one.
    var lastPassReport: ReminderPassReport?

    /// How long a pass waits for the notification center to list what is
    /// pending before it gives up on removing the stale ones
    /// (`applyNotifications`). Five seconds: the read is a local IPC and
    /// normally takes milliseconds, and the pass that waits on it holds the
    /// `RescheduleSerializer`, so a read that never came back would stop every
    /// later reschedule. A property, not a constant, so a test can shorten it.
    var pendingReadDeadline: TimeInterval = NotificationScheduler.defaultPendingReadDeadline
    nonisolated static let defaultPendingReadDeadline: TimeInterval = 5

    // Lazy so launch on an unbundled binary never touches the notification center.
    private lazy var center = UNUserNotificationCenter.current()

    /// Where the global reminder settings are read and written.
    ///
    /// Injected rather than reaching for `UserDefaults.lhf` inline so a test can
    /// drive a scratch suite. That is not a cosmetic change: `UserDefaults.lhf`
    /// resolves to the process-wide standard domain whenever the App Group is
    /// unavailable — which is every `swift test` run — so a scheduler that
    /// hard-coded it would be reading and writing the same five keys as every
    /// other test in the suite, and the failures that produces land in whichever
    /// test happens to run next. The default keeps every existing call site
    /// (`NotificationScheduler()`) working unchanged.
    private let defaults: UserDefaults

    // MARK: Berserk mode: the loud alert as a real alarm

    /// Asks the dashboard whether it is showing fixture data: preview mode, or
    /// the DEBUG `-LHFDemoData` launch (`AppState.isUsingFixtureData`, the
    /// app's one definition of that). Registered once by `ContentView` beside
    /// `liveItems`, and read afresh at every reschedule, so it cannot go stale
    /// the way a flag copied in at one moment would (a student can enter
    /// preview mode long after launch). Nil until the dashboard has appeared,
    /// which reads as "not fixture data".
    var fixtureDataProbe: (() -> Bool)?

    /// Stands in for AlarmKit in tests, which must never touch `AlarmManager`.
    /// Nil in the app, where `activeAlarmBackend()` supplies the real one.
    var alarmBackendOverride: (any BerserkAlarmBackend)?

    /// Stands in for the notification center in tests, which cannot touch it
    /// (`UNUserNotificationCenter.current()` traps in an unbundled test
    /// binary). Nil in the app, where the scheduler is its own sink.
    var notificationSinkOverride: (any PendingNotificationSink)?

    /// Stands in for the system's notification permission in tests, for the
    /// same reason. Nil in the app.
    var authStatusOverride: UNAuthorizationStatus?

    /// What one reschedule pass is asked to do: plan from `items`, and whether
    /// it may put the alarm-permission question to the student.
    ///
    /// The permission rides in the serializer's input, not beside it, because a
    /// call folded into a running pass is applied by that pass's rerun
    /// (`RescheduleSerializer`), and the rerun has to honour the folded call's
    /// permission, not the first caller's. A background re-plan that arrived
    /// behind a foreground pass must not be allowed to prompt just because
    /// the pass it joined was.
    private struct PassRequest {
        /// Nil for a pass that only cancels (`cancelForSubmitted`).
        let items: [DashItem]?
        let mayPrompt: Bool
        /// Cancels for work confirmed submitted, applied before any re-plan in
        /// the same pass. They ride in the request, and `merge` below
        /// concatenates them, so a cancel folded into a running pass is never
        /// lost to a later re-plan replacing it (nor a re-plan to a cancel).
        var cancels: [CancelJob] = []

        init(items: [DashItem]?, mayPrompt: Bool, cancels: [CancelJob] = []) {
            self.items = items
            self.mayPrompt = mayPrompt
            self.cancels = cancels
        }

        static func merged(waiting: PassRequest, arriving: PassRequest) -> PassRequest {
            // A re-plan is a function of its items, so the newest one wins; a
            // cancel-only arrival keeps the waiting re-plan.
            let items = arriving.items ?? waiting.items
            let mayPrompt = arriving.items != nil ? arriving.mayPrompt : waiting.mayPrompt
            return PassRequest(items: items, mayPrompt: mayPrompt, cancels: waiting.cancels + arriving.cancels)
        }
    }

    private struct CancelJob {
        let ids: Set<String>
        let items: [DashItem]
        let source: WakeSource
    }

    /// Makes `reschedule` run one pass at a time; see `RescheduleSerializer`.
    private let reschedulePasses = RescheduleSerializer<PassRequest>(merge: PassRequest.merged)

    private static let enabledKey      = "notif.enabled"
    private static let offsetsKey      = "notif.leadOffsets"
    private static let turnedInKey     = "notif.turnedInEnabled"
    private static let loudAlertKey    = "notif.loudAlertEnabled"

    /// iOS caps pending local notifications at 64; stay under it with headroom.
    static let maxPending = 60
    nonisolated static let horizonDays = 14

    /// Pending slots held by requests this planner does not own and must not
    /// count on: ambassador mode's daily reminder (one, or five for
    /// weekdays; `AmbassadorReminders.reservedSlots`). Subtracted from
    /// `maxPending` in `plannedRequests` so the queue as a whole stays under
    /// the cap, since `applyNotifications` leaves those requests in place.
    /// Set by `AmbassadorModel` whenever its cadence or sign-in state
    /// changes; zero for every student who is not an ambassador, which keeps
    /// every existing plan byte-identical.
    static var reservedForeignSlots = 0

    // MARK: The loud 10-minute alert's shape

    /// How long before the due time the first of the three fires.
    nonisolated static let loudAlertLead: TimeInterval = 600
    /// The gap between one notification of the alert and the next.
    nonisolated static let loudAlertSpacing: TimeInterval = 3
    /// How many notifications make up one alert.
    nonisolated static let loudAlertCount = 3
    /// The most items that get an alert in one plan: 10 items is 30 requests,
    /// half the budget. Loud alerts are planned first and nearest-due first,
    /// so with this ceiling a busy fortnight cannot spend all sixty slots on
    /// three buzzes apiece and leave the day-before and hour-before reminders
    /// for everything else unscheduled.
    ///
    /// There is deliberately no shorter "imminent only" window in front of this
    /// cap: items are considered out to `horizonDays`, like every other
    /// reminder. A shorter window (48 hours, say) means an alert exists only
    /// if the app happened to re-plan inside it, so a student who
    /// does not open the app in the two days before a deadline would get the
    /// ordinary reminders and never the loud one, which defeats the point of
    /// it. The nearest ten are the ones the cap keeps.
    nonisolated static let maxLoudItems = 10

    /// How far ahead a reminder counts as urgent when the slots are shared
    /// out: one that fires inside this window is given a slot before any that
    /// fires later (`allocate`). Two days, because that is the longest a
    /// student can go without opening the app and still be expected to be
    /// reminded of what is about to be due; anything further out is certain to
    /// be re-planned long before it would fire.
    nonisolated static let urgentWindow: TimeInterval = 48 * 3600

    /// Whether a reminder that fires at `fireDate` is urgent at `now`: the
    /// window's end is inclusive, so one firing at exactly 48 hours is. Judged
    /// on when the reminder fires, not on when the work is due: a 2-day lead on
    /// work due in 50 hours fires in 2, and is the one that matters first.
    nonisolated static func isUrgent(fireDate: Date, now: Date) -> Bool {
        fireDate <= now.addingTimeInterval(urgentWindow)
    }

    init(defaults: UserDefaults = .lhf) {
        self.defaults = defaults
        let d = defaults
        self.isEnabled = d.bool(forKey: Self.enabledKey)
        // A key that is present is the student's answer, and an empty list is
        // a legitimate answer: "no lead-time reminders". Only a MISSING key
        // means "never chosen, use the defaults". This used to also fall back
        // when the saved list was empty, so a student who switched every lead
        // time off got "1 day, 1 hour" back, silently, on the next launch;
        // `setOffset` writes the empty array on purpose when the last switch
        // goes off, and this read has to honour what that write meant.
        if let raw = d.array(forKey: Self.offsetsKey) as? [Int] {
            self.leadOffsets = Set(raw.compactMap(LeadOffset.init(rawValue:)))
        } else {
            // The same default a course with `leadOffsets == nil` inherits, so
            // the two cannot drift apart.
            self.leadOffsets = LeadOffset.defaults
        }
        // Default ON when never set — `bool(forKey:)` alone would read a
        // missing key as false and silently disable the feature for everyone.
        self.turnedInEnabled = d.object(forKey: Self.turnedInKey) as? Bool ?? true
        // Same missing-key-means-on rule as above, for the same reason.
        self.loudAlertEnabled = d.object(forKey: Self.loudAlertKey) as? Bool ?? true
        let minutes = d.integer(forKey: "notif.sweeperMinutes")
        self.sweeperMinutes = Self.sweeperMinuteOptions.contains(minutes) ? minutes : 10
        self.sweeperSound = SweeperSound(rawValue: d.string(forKey: "notif.sweeperSound") ?? "") ?? .smooth
        self.sweeperExcludedCourses = Set(d.stringArray(forKey: "notif.sweeperExcludedCourses") ?? [])
        // Read defensively: a value that is no longer an offered choice
        // (an option list that shrank) is dropped, not trusted.
        let savedMinutes = d.dictionary(forKey: Self.sweeperMinutesOverridesKey) as? [String: Int] ?? [:]
        self.sweeperMinutesOverrides = savedMinutes.filter { Self.sweeperMinuteOptions.contains($0.value) }
        let savedSounds = d.dictionary(forKey: Self.sweeperSoundOverridesKey) as? [String: String] ?? [:]
        self.sweeperSoundOverrides = savedSounds.compactMapValues(SweeperSound.init(rawValue:))

        #if DEBUG
        // Screenshot seam: show the reminders feature fully expanded (in-memory
        // only — never calls requestAuthorization, so no permission prompt fires).
        if ProcessInfo.processInfo.arguments.contains("-LHFDemoData") {
            self.isEnabled = true
        }
        #endif
    }

    // MARK: Authorization

    func refreshAuthStatus() async {
        if let authStatusOverride { authStatus = authStatusOverride; return }
        authStatus = await center.notificationSettings().authorizationStatus
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        // The same shared object `NotificationResponseRouter.install()` set at
        // launch, never one of this class's own: a second delegate assigned
        // here would replace the one that routes the loud alert's buttons.
        center.delegate = NotificationResponseDelegate.shared
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshAuthStatus()
        return granted
    }

    // MARK: Preferences (persisted; caller reschedules afterward)

    /// Enables/disables reminders. On enable, requests authorization. Rescheduling
    /// is left to the caller (it owns the current `items`).
    func setEnabled(_ on: Bool) async {
        isEnabled = on
        defaults.set(on, forKey: Self.enabledKey)
        if on {
            _ = await requestAuthorization()
        } else {
            cancelAll()
            cancelAlarms()
            onSweeperWakeInputOff?()
        }
    }

    /// Told when a switch the server wake depends on goes off (reminders, the
    /// Sweeper), so the server forgets this phone's moments at once rather
    /// than at the next foreground. Bound by `ContentView`, which owns the
    /// `AppState`; nil anywhere else, which is the old behaviour.
    var onSweeperWakeInputOff: (@MainActor () -> Void)?

    /// Whether any switch the Profile page shows is on. The empty answer is a
    /// real, saved state (see `init`), and it is invisible in a list of
    /// unticked switches, so Profile says so in words. Counted against
    /// `LeadOffset.offered` rather than the raw set because the planner only
    /// ever fires `offered` lead times: a set holding nothing but the retired
    /// `.d7` shows five off switches and sends nothing, which is "none on".
    var hasActiveLeadTimes: Bool {
        !leadOffsets.isDisjoint(with: LeadOffset.offered)
    }

    func setOffset(_ offset: LeadOffset, on: Bool) {
        if on { leadOffsets.insert(offset) } else { leadOffsets.remove(offset) }
        defaults.set(leadOffsets.map(\.rawValue), forKey: Self.offsetsKey)
    }

    func setTurnedInEnabled(_ on: Bool) {
        turnedInEnabled = on
        defaults.set(on, forKey: Self.turnedInKey)
    }

    /// Saves the loud-alert switch. Like `setOffset`, re-planning is the
    /// caller's job (`rescheduleAfterPreferenceChange()`): the alerts already
    /// pending stay pending until it runs.
    func setLoudAlertEnabled(_ on: Bool) {
        loudAlertEnabled = on
        defaults.set(on, forKey: Self.loudAlertKey)
        if !on { onSweeperWakeInputOff?() }
    }

    // MARK: Reschedule (idempotent)

    /// The item set the last `reschedule` planned from.
    ///
    /// Held so that a *preference* change — which happens on the Profile tab,
    /// far away from the dashboard view-model that owns the items — can re-plan
    /// without the editing screen having to reconstruct a `[DashItem]` of its
    /// own. `ProfileNotificationsSection` has `AppState` and this object in its
    /// environment and nothing else; asking it to rebuild the dashboard's item
    /// list would be a second, subtly-different copy of
    /// `DashboardViewModel.reload`, and the two would diverge the first time one
    /// of them learned about a new filter.
    ///
    /// Empty until the dashboard has scheduled at least once this launch. That
    /// alone used to be the honest failure mode (an edit made before then
    /// waited for the dashboard's own refresh), but it also made turning
    /// reminders on from Profile a no-op the first time, so the dashboard now
    /// registers `liveItems` as well.
    private var lastScheduledItems: [DashItem] = []

    /// Counts the reschedules that have handed the scheduler a fresh item list.
    ///
    /// The Berserk takeover host (`BerserkTakeoverHost`) holds signals it could
    /// not yet trace to an item, because a cold launch from the lock screen
    /// raises them before the dashboard has loaded. It learns that the
    /// dashboard has now handed over its items from this counter, rather than
    /// from `ContentView`, which is not its to edit. Only the changes matter,
    /// never the value.
    @Published private(set) var rescheduleGeneration = 0

    /// The dashboard's live item list, registered once by `ContentView`.
    ///
    /// `lastScheduledItems` is only filled by a `reschedule`, and the
    /// dashboard only calls `reschedule` while reminders are on. So a student
    /// who turns reminders on from Profile for the first time this launch has
    /// nothing recorded, and a preference-change reschedule would silently do
    /// nothing until they next returned to the dashboard, which is exactly the
    /// gap that change exists to close. Asking the dashboard for its items at
    /// the moment of the change needs no second copy of its filters (the
    /// concern in the note above) and cannot go stale.
    var liveItems: (() -> [DashItem])?

    /// What a preference-change reschedule plans from: the dashboard's live
    /// items when it has registered, otherwise the last set a `reschedule`
    /// saw.
    func itemsForPreferenceReschedule() -> [DashItem] {
        liveItems?() ?? lastScheduledItems
    }

    /// The in-flight debounce from `rescheduleAfterPreferenceChange`.
    private var pendingPreferenceReschedule: Task<Void, Never>?

    /// Cancels all app-scheduled reminders and re-adds them from the current items.
    /// Completed / submitted / too-old / rescheduled items drop off automatically.
    ///
    /// **One pass at a time.** A pass awaits in several places (the permission
    /// refresh, the alarm permission prompt, every `center.add`, AlarmKit), and
    /// the main actor is free at each, so before this a second `reschedule`
    /// could start in the middle of the first and the two would fight over the
    /// same notifications and the same alarm ids. Now a call that arrives
    /// during a pass records its items as the latest and returns; the running
    /// pass runs once more with the latest items before it finishes
    /// (`RescheduleSerializer`). So a call can return before its own items are
    /// applied, but they are always applied next, by the pass that is already
    /// running, whose caller is still awaiting. The rerun takes a fresh `now`;
    /// only the first pass uses the `now` passed in.
    ///
    /// See `applyReminders` for what one pass does, and why in that order.
    func reschedule(from items: [DashItem], now: Date = Date()) async {
        await submitPass(PassRequest(items: items, mayPrompt: true), now: now)
    }

    /// The re-plan for code that runs without the student: a background wake
    /// (`LHFBackgroundRefresh`). The same pass as `reschedule`, except that it
    /// never shows the alarm-permission prompt.
    ///
    /// **Why this is not `reschedule` called as it is.** `resolveLoudDelivery`
    /// asks AlarmKit for permission whenever it has never been asked and
    /// there is an alarm to ring, and AlarmKit cannot show that question from
    /// the background: the request would hang or throw in a process nobody is
    /// looking at, and the first thing the feature ever said to a student
    /// would be a system prompt out of nowhere on the lock screen. Here a
    /// permission that was never asked reads as "not allowed yet", so the
    /// loud alert is the three buzzes for this pass, and the question is put
    /// the next time the app is open (the dashboard's own `reschedule`). The
    /// wrong fix is to call `reschedule` and rely on the wake never
    /// reaching the prompt: nothing in `reschedule` knows it is in a wake.
    func rescheduleWithoutPrompting(from items: [DashItem], now: Date = Date()) async {
        await submitPass(PassRequest(items: items, mayPrompt: false), now: now)
    }

    private func submitPass(_ request: PassRequest, now: Date) async {
        if let items = request.items {
            lastScheduledItems = items
            rescheduleGeneration += 1
        }
        var firstPassNow: Date? = now
        await reschedulePasses.submit(request) { request in
            let passNow = firstPassNow ?? Date()
            firstPassNow = nil
            for job in request.cancels { self.performCancel(job) }
            if let items = request.items {
                await self.performReschedule(from: items, now: passNow, mayPrompt: request.mayPrompt)
            }
        }
    }

    /// Takes back, at once, the reminders, buzzes and Sweeper alarm of work a
    /// source has just confirmed submitted, instead of waiting for the next
    /// full re-plan (up to 15 minutes later, or a background wake that may not
    /// come: Marco's 2026-11-03 reminder fifteen minutes after he handed in).
    ///
    /// Runs through the same serializer as `reschedule`, so it cannot
    /// interleave with a pass that is adding the very requests it removes. If a
    /// pass is running the job is folded into it and runs first in the rerun;
    /// the return value is then (0, 0), the real counts being in
    /// `SweeperCounts`. **Never completes anything**: a Canvas-observed
    /// submission is `canvasSubmitted`, not the student's own tick, and the
    /// next ordinary re-plan drops the item by its own rules anyway. Only a
    /// confirmed `.submitted` read gets here; the alarm stays armed days ahead
    /// otherwise.
    @discardableResult
    func cancelForSubmitted(_ ids: Set<String>, items: [DashItem],
                            source: WakeSource = .foreground) async -> (requests: Int, alarms: Int) {
        guard !ids.isEmpty else { return (0, 0) }
        let before = lastCancelCounts
        let job = CancelJob(ids: ids, items: items, source: source)
        await reschedulePasses.submit(PassRequest(items: nil, mayPrompt: false, cancels: [job]), perform: { request in
            for job in request.cancels { self.performCancel(job) }
            if let items = request.items {
                await self.performReschedule(from: items, now: Date(), mayPrompt: request.mayPrompt)
            }
        })
        let after = lastCancelCounts
        return (after.requests - before.requests, after.alarms - before.alarms)
    }

    /// Running totals of what cancels removed, read as a difference by
    /// `cancelForSubmitted` so it can report its own counts.
    private var lastCancelCounts: (requests: Int, alarms: Int) = (0, 0)

    private func performCancel(_ job: CancelJob) {
        let plan = SubmissionObservation.cancellations(submittedAssignmentIDs: job.ids, items: job.items)
        guard !plan.requestIDs.isEmpty || !plan.alarmIDs.isEmpty else { return }
        let sink: any PendingNotificationSink = notificationSinkOverride ?? self
        sink.removePending(identifiers: plan.requestIDs)
        if let backend = activeAlarmBackend() {
            // A ringing alarm is stopped first (stopping is what silences it),
            // then every id the item could have been scheduled under is
            // cancelled; ids AlarmKit never held are ignored.
            backend.stopRinging(among: plan.alarmIDs)
            backend.cancel(ids: plan.alarmIDs)
        }
        lastCancelCounts.requests += plan.requestIDs.count
        lastCancelCounts.alarms += plan.alarmIDs.count
        SweeperCounts.increment(SweeperCounts.cancelledAtObservation, by: 1, defaults: defaults)
        SweeperCounts.increment(SweeperCounts.cancelledKey(job.source.rawValue), by: 1, defaults: defaults)
    }

    private func performReschedule(from items: [DashItem], now: Date, mayPrompt: Bool) async {
        let sink: any PendingNotificationSink = notificationSinkOverride ?? self
        guard isEnabled else { sink.removeAllPending(); cancelAlarms(); return }
        await refreshAuthStatus()
        // The notification permission gates the notifications, and nothing
        // else. This used to `cancelAlarms()` and return when it was refused,
        // on the reasoning that undeliverable reminders are not reminders the
        // student asked for. But the AlarmKit alarm is a different permission
        // with a different question, and declining notifications is the
        // commonest answer at onboarding: a student who refused them and
        // allowed alarms had the alarm switched off at every pass, with
        // nothing to show for it (hardening plan C2, NOT-02). The pass now
        // goes on without the notification half (`applyReminders`), and an
        // alarm is taken back only for the reasons that are about alarms.
        let notificationsAllowed = authStatus == .authorized || authStatus == .provisional
        await applyReminders(from: items, now: now, sink: sink, mayPrompt: mayPrompt,
                             notificationsAllowed: notificationsAllowed)
    }

    /// Re-plans from `lastScheduledItems` after the student changed a per-course
    /// preference, coalescing a burst of edits into one pass.
    ///
    /// The debounce is not politeness. Rescheduling is up to sixty awaited
    /// `add(_:)` calls plus a read of what is pending, and a student setting up
    /// a class flips five or six switches in about as many seconds — running
    /// the whole cycle per switch would mean the app spends that entire
    /// interval re-planning and re-adding the same requests. Coalescing means
    /// it happens once, after they stop. (It used to be a full
    /// `removeAllPendingNotificationRequests()` first, and the debounce also
    /// kept the queue from sitting empty; a pass now removes only what the plan
    /// no longer holds, `applyNotifications`.)
    func rescheduleAfterPreferenceChange(debounce: Duration = .milliseconds(600)) {
        pendingPreferenceReschedule?.cancel()
        guard isEnabled, !itemsForPreferenceReschedule().isEmpty else { return }
        pendingPreferenceReschedule = Task { [weak self] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled, let self else { return }
            await self.reschedule(from: self.itemsForPreferenceReschedule())
        }
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }

    // MARK: Grade changes

    /// How many individual grade notifications to post before collapsing the
    /// rest into one summary. A professor publishing a whole assignment group at
    /// once is normal; five separate banners for it is not.
    static let maxGradeNotifications = 3

    /// Posts "your grade posted" notifications for grades that changed since the
    /// last refresh. Delivered immediately rather than scheduled — the grade has
    /// *already* changed, so there is nothing to wait for.
    ///
    /// Safe against `reschedule`'s `cancelAll()`, which only clears *pending*
    /// requests: these have no trigger and are delivered on arrival.
    func notifyGradeChanges(_ changes: [AssignmentStore.ScoreChange]) async {
        let changes = Self.gradeNoticesToPost(changes)
        guard isEnabled, !changes.isEmpty else { return }
        await refreshAuthStatus()
        guard authStatus == .authorized || authStatus == .provisional else { return }
        for request in Self.gradeRequests(changes) {
            try? await center.add(request)
        }
    }

    /// Which of the detected grade changes may be announced: all of them while
    /// Grade Watcher is on, none once the owner has removed it
    /// (`FeatureFlags.gradeWatcher`, 2026-10-18). A student with no grades
    /// screen must not be told a grade posted, a notice that would lead
    /// nowhere.
    ///
    /// This is the only place the flag is read for notices, and it sits at the
    /// posting point on purpose. Both drains (`ContentView.announceGradeChanges`
    /// and the menu-bar copy in `LHFScenes`) still empty
    /// `AppState.pendingGradeChanges`, so nothing piles up while the flag is
    /// off, and the grade fetch that fills that list is untouched: it is also
    /// the source of auto-submitted state and "turned in" notices, which stay
    /// exactly as they were. The wrong fix is to stop detecting changes in
    /// `AppState.notifiableGradeChanges` or to skip the fetch.
    ///
    /// `nonisolated` and parameterised on the flag so a test can pin both
    /// values without recompiling; the app passes the real flag.
    nonisolated static func gradeNoticesToPost(
        _ changes: [AssignmentStore.ScoreChange],
        gradeWatcherEnabled: Bool = FeatureFlags.gradeWatcher
    ) -> [AssignmentStore.ScoreChange] {
        gradeWatcherEnabled ? changes : []
    }

    /// Pure request-building, so the wording and the collapse rule are testable
    /// without touching `UNUserNotificationCenter`.
    static func gradeRequests(_ changes: [AssignmentStore.ScoreChange]) -> [UNNotificationRequest] {
        guard !changes.isEmpty else { return [] }

        // Newly-posted grades are the news; regrades are a quieter follow-up.
        let ordered = changes.sorted { lhs, rhs in
            if lhs.isNewlyGraded != rhs.isNewlyGraded { return lhs.isNewlyGraded }
            return lhs.course < rhs.course
        }

        if ordered.count > maxGradeNotifications {
            let courses = Set(ordered.map(\.course)).sorted()
            let content = UNMutableNotificationContent()
            content.title = "📊 \(ordered.count) new grades"
            content.body = courses.count == 1
                ? "\(courses[0]) posted \(ordered.count) grades."
                : "Across \(courses.joined(separator: ", "))."
            content.sound = .default
            return [UNNotificationRequest(identifier: "grade:batch:\(Int(Date().timeIntervalSince1970))",
                                          content: content, trigger: nil)]
        }

        return ordered.map { change in
            let content = UNMutableNotificationContent()
            content.title = change.isNewlyGraded
                ? "📊 \(change.course) grade posted"
                : "📊 \(change.course) grade updated"
            content.body = "\(change.title). \(Self.formatScore(change))"
            content.sound = .default
            return UNNotificationRequest(
                identifier: "grade:\(change.assignmentID):\(change.earned)",
                content: content,
                trigger: nil
            )
        }
    }

    /// "18/20 (90%)", or just the raw number when the total isn't known or is
    /// zero (an ungraded-points item would otherwise divide by zero).
    static func formatScore(_ change: AssignmentStore.ScoreChange) -> String {
        let earned = Self.trim(change.earned)
        guard let max = change.max, max > 0 else { return earned }
        let percent = Int((change.earned / max * 100).rounded())
        return "\(earned)/\(Self.trim(max)) (\(percent)%)"
    }

    private static func trim(_ value: Double) -> String {
        value == value.rounded()
            ? String(Int(value))
            : String(format: "%.1f", value)
    }

    // MARK: The per-course layer

    /// The per-course settings the planner consults, resolved for one planning
    /// pass.
    ///
    /// Tests pass their own store; the app passes nothing and gets a fresh read
    /// of the same `UserDefaults` blob `AppState`'s store writes. Reading the
    /// blob afresh each pass rather than caching an instance is deliberate:
    /// `CoursePreferencesStore` persists synchronously on every mutation, so a
    /// fresh decode is always current, whereas a cached second instance would
    /// go stale the moment the student changed anything and would show it as a
    /// reminder that fires — or doesn't — against a setting they can see is off.
    /// This is a read-only use; nothing here ever mutates the returned store, so
    /// there is still exactly one writer.
    private func resolvedPreferences(_ explicit: CoursePreferencesStore?) -> CoursePreferencesStore {
        explicit ?? CoursePreferencesStore(defaults: defaults)
    }

    /// One candidate reminder: an item, the lead time it would fire at, and when
    /// that lands.
    private struct Candidate {
        let item: DashItem
        let offset: LeadOffset
        let fireDate: Date
        /// Whether this came from a `RecurringTask` occurrence (a weekly
        /// reading, a check-in) rather than from real coursework. Used both to
        /// honour the per-course recurring switch and as the last tiebreak when
        /// two candidates would otherwise fire at the same instant.
        let isRecurring: Bool

        var courseKey: String { item.assignment.course }
    }

    // MARK: Turned-in confirmations

    /// Posts one immediate "Turned in ✓" notification per newly-detected
    /// Canvas submission (see `AppState.updateSubmissionState` /
    /// `AppState.submissionNotifications`). Delivered with a nil trigger, like
    /// `notifyGradeChanges` — the submission has already happened, so there's
    /// nothing to wait for.
    ///
    /// Does NOT call `requestAuthorization()`: if the user has never granted
    /// (or has declined) notifications, this silently no-ops rather than
    /// prompting from a background Grade Watcher refresh. It reuses whatever
    /// authorization state the reminders flow already established, exactly
    /// like `notifyGradeChanges` does.
    func postTurnedInNotifications(_ notifications: [(title: String, body: String)]) async {
        guard isEnabled, turnedInEnabled, !notifications.isEmpty else { return }
        await refreshAuthStatus()
        guard authStatus == .authorized || authStatus == .provisional else { return }
        for request in Self.turnedInRequests(notifications) {
            try? await center.add(request)
        }
    }

    /// The missed-Duo-push notice (`DuoWaitNotice`). Same rules as the
    /// turned-in confirmations: no permission prompt, nothing when reminders
    /// are off. Answers whether it was handed to the system.
    func postDuoWaitNotification() async -> Bool {
        guard isEnabled else { return false }
        await refreshAuthStatus()
        guard authStatus == .authorized || authStatus == .provisional else { return false }
        return (try? await center.add(DuoWaitNotice.request())) != nil
    }

    /// "maya joined · in 2 of your classes" (`FriendsJoined`). Same rules as
    /// the Duo notice: reminders on, no permission prompt. The identifier
    /// carries the friend's id so a second join never replaces the first.
    func postFriendsJoinedNotification(_ notice: FriendsJoinedNotice) async {
        guard isEnabled else { return }
        await refreshAuthStatus()
        guard authStatus == .authorized || authStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = "Smooth"
        content.body = notice.text
        content.sound = .default
        let request = UNNotificationRequest(identifier: FriendsJoined.identifierPrefix + notice.id,
                                            content: content, trigger: nil)
        try? await center.add(request)
    }

    /// "Claude drafted Problem Set 7", one per new agent draft
    /// (`AgentDraftNotices`). Same rules as the turned-in confirmations: no
    /// permission prompt, nothing when reminders are off. Identifiers use the
    /// `agentdraft:` prefix, which no other scheme here shares.
    func postAgentDraftNotifications(_ notifications: [(title: String, body: String)]) async {
        guard isEnabled, !notifications.isEmpty else { return }
        await refreshAuthStatus()
        guard authStatus == .authorized || authStatus == .provisional else { return }
        for request in Self.agentDraftRequests(notifications) {
            try? await center.add(request)
        }
    }

    static func agentDraftRequests(_ notifications: [(title: String, body: String)]) -> [UNNotificationRequest] {
        notifications.map { notification in
            let content = UNMutableNotificationContent()
            content.title = notification.title
            content.body = notification.body
            content.sound = .default
            return UNNotificationRequest(identifier: "agentdraft:\(UUID().uuidString)", content: content, trigger: nil)
        }
    }

    /// Pure request-building for turned-in confirmations, mirroring
    /// `gradeRequests` — unit-testable without `UNUserNotificationCenter`.
    ///
    /// Identifiers use the `turnedin:` prefix, which does not collide with
    /// any scheme already in use here: due-date reminders are
    /// `due:<assignment id>:<offset>` (built/removed in `plannedRequests` /
    /// `reschedule`'s `cancelAll()`), loud 10-minute alerts are
    /// `loud:<assignment id>:<1...3>`, and grade alerts are
    /// `grade:<assignment id>:<earned>`
    /// or `grade:batch:<timestamp>`. A random UUID per call additionally
    /// guarantees two confirmations for the same assignment (e.g. a
    /// submission retracted and redone) never collide with each other either.
    static func turnedInRequests(_ notifications: [(title: String, body: String)]) -> [UNNotificationRequest] {
        notifications.map { notification in
            let content = UNMutableNotificationContent()
            content.title = notification.title
            content.body = notification.body
            content.sound = .default
            return UNNotificationRequest(
                identifier: "turnedin:\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
        }
    }

    // MARK: Planning (pure; no UNUserNotificationCenter access — unit-testable)

    /// Builds the pending requests for `items`, honouring both the global
    /// reminder settings and each course's own.
    ///
    /// # The 60-request budget, and how it is shared out
    ///
    /// iOS keeps at most 64 pending local notifications per app and silently
    /// drops whatever doesn't fit, so this function's real job is deciding which
    /// sixty reminders are worth a slot. Until per-course preferences existed
    /// that was a flat `prefix(budget)` over every (item, lead time) pair sorted
    /// by fire date, and it was fine: every course contributed the same number
    /// of pairs per assignment, so "soonest first" spread across classes on its
    /// own, roughly in proportion to how much work each class had.
    ///
    /// Per-course lead times break that proportionality. A student who gives
    /// CIS 1200 all five lead times makes it contribute five pairs per
    /// assignment where an untouched course contributes two. Twelve CIS 1200
    /// assignments inside the fourteen-day horizon is sixty pairs on its own,
    /// and a flat sort by fire date hands it the entire budget. The student then
    /// stops being reminded about the four classes they never configured — with
    /// no error, no warning, and nothing to notice until something is missed.
    /// **The class you tuned eats the classes you didn't**, which is the worst
    /// possible direction for this failure to run: the courses least likely to
    /// be on your mind are exactly the ones that go quiet.
    ///
    /// So the budget is allocated **round-robin across courses**. Each course
    /// forms a queue of its own candidates, and the planner walks the queues in
    /// turn, taking one reminder from each per pass, until the budget runs out
    /// or every queue is empty. Three properties fall out, and they are the
    /// reasons for choosing it over the alternatives:
    ///
    /// - **No course can be starved by another.** With *n* courses in play and a
    ///   budget of *b*, every course gets its first `b / n` reminders before any
    ///   course gets its `(b / n) + 1`-th. A student with six classes is
    ///   guaranteed nine reminders for each of them.
    /// - **Nothing is wasted.** A course with three candidates takes three slots
    ///   and drops out of the rotation; its unused share flows to whoever still
    ///   has candidates. A fixed per-course quota — the obvious alternative —
    ///   would have left slots unfilled while other courses went unscheduled,
    ///   which is a worse outcome than the problem it fixes.
    /// - **A quiet course is not privileged either.** Round-robin allocates by
    ///   *course*, not by assignment, so a course with one assignment and a
    ///   course with twenty each take one slot per pass. The busy course still
    ///   ends up with far more reminders in total — it simply cannot take them
    ///   all before the quiet one has had any.
    ///
    /// Within a course, candidates are ordered **soonest-firing first**, and
    /// that is a different thing from soonest-*due*. The planner re-runs on
    /// every sync, on every app activation, and after every preference change,
    /// so a request scheduled eight days out is nearly certain to be cancelled
    /// and re-planned long before it would have fired. The slots that actually
    /// buy the student anything are the earliest-firing ones; the far-out tail
    /// is what the cut should fall on, and sorting by fire date makes that
    /// automatic. Ties break assignments ahead of recurring occurrences (a
    /// problem set outranks a weekly reading scheduled to the same minute) and
    /// then on the request identifier, so the same inputs always produce the
    /// same plan — `Set<LeadOffset>` has no iteration order to rely on.
    ///
    /// # Urgent first, then round-robin
    ///
    /// Round-robin by class says who gets a slot, and nothing about when the
    /// reminder fires. With sixty slots and a busy fortnight that is the wrong
    /// thing to be even-handed about: a class with a dozen assignments due next
    /// month took slots in the same rotation as the class whose problem set is
    /// due tomorrow, so a reminder for tomorrow could be the one the cut fell
    /// on while a reminder three weeks out was kept (hardening plan C4,
    /// NOT-04). So the candidates are split at `urgentWindow` (48 hours) and
    /// the slots are shared out in two rounds: the reminders that fire inside
    /// the window first, round-robin by class among themselves, and only what
    /// is left goes round-robin by class to the rest. If more than the budget
    /// fires inside the window, the urgent round is itself shared by class, so
    /// even then no class goes quiet. The reasons for round-robin above all
    /// still hold inside each round. The wrong fix is a flat sort by fire date
    /// with no rotation: that is the original plan, and it let the class whose
    /// lead times had been tuned take every slot.
    ///
    /// # The loud alerts come out of the same sixty
    ///
    /// The loud 10-minute alert (`loudAlerts`) is planned first and its
    /// requests are subtracted from the budget before the round-robin above
    /// divides what is left. That order is the priority the owner asked for:
    /// the work due soonest is the work that can still be missed, so it is
    /// never the thing the cut falls on. `maxLoudItems` keeps that priority
    /// from becoming a monopoly, and `horizonDays` bounds how far ahead the
    /// alert looks, the same limit the plain reminders use. Returned
    /// loud-first, nearest-due first, so
    /// `reschedule` adds the requests that matter most before the rest.
    ///
    /// # Berserk mode: `loudAlertsAsAlarms`
    ///
    /// When the loud alert is delivered as an AlarmKit alarm instead
    /// (`BerserkAlarmPlan`), the three buzzes must not also go out. Passing
    /// `true` leaves exactly the loud buzzes out of the result, and **the slots
    /// they would have taken are given to the other reminders**: the budget
    /// counts only the requests that are actually returned. The same items are
    /// still chosen by `loudAlerts`, so they still get no plain "10 minutes
    /// before" reminder (the alarm replaces it just as the buzzes did).
    ///
    /// Until C4 the budget was spent on the buzzes whether or not they were
    /// emitted, so a student in alarm mode, who is the one with the most
    /// ringing for them, had thirty of sixty slots sitting idle in a busy
    /// fortnight. It was kept that way on the reasoning that a fallback to
    /// buzzes after an AlarmKit error could otherwise push the plan over the
    /// cap, and that reasoning does not hold: a pass plans against the delivery
    /// it ends up with, and the fallback pass plans again from scratch with the
    /// buzzes counted (`applyReminders`), so no plan is ever larger than
    /// `maxPending`. The cost is the one the old note named: the same student's
    /// other reminders differ with the delivery mode. That is the point.
    /// `false` is today's output, untouched.
    ///
    /// `calendar` is where the ordinary reminders' wall-clock triggers are read
    /// and pinned; the app passes nothing and gets the phone's current one, a
    /// test passes a fixed zone.
    ///
    /// `buzzFallbackAssignmentIDs` names the items (`Assignment.id`) whose
    /// alarm AlarmKit would not take while it took the others
    /// (`BerserkAlarmPlan.Settlement`): with `loudAlertsAsAlarms` true they
    /// alone keep their buzzes, so every item the loud alert covers has an
    /// alarm or its buzzes, and the budget counts the buzzes that are returned.
    func plannedRequests(
        from allItems: [DashItem],
        now: Date = Date(),
        preferences: CoursePreferencesStore? = nil,
        loudAlertsAsAlarms: Bool = false,
        buzzFallbackAssignmentIDs: Set<String> = [],
        calendar: Calendar = .current
    ) -> [UNNotificationRequest] {
        // A cancelled item gets no reminder (`DashItem.isFactCancelled`).
        let items = allItems.filter { !$0.isFactCancelled }
        let prefs = resolvedPreferences(preferences)
        // Read once per pass, from the same store the mute and lead-time
        // settings come from; `courseNameOverrides` is the canonical copy of
        // the renames (`SharedDefaults.courseNameOverridesKey` is only its
        // projection for the widget), so the two cannot disagree.
        let nameOverrides = prefs.courseNameOverrides
        let horizon = now.addingTimeInterval(Double(Self.horizonDays) * 86_400)

        let loud = loudAlerts(from: items, now: now, horizon: horizon, preferences: prefs)
        // Only items that really get the alert, not everything that qualified:
        // an item the `maxLoudItems` cut dropped keeps its plain 10-minute
        // reminder, if the student asked for one, because otherwise it would
        // have neither.
        // Each item's own lead, because a class can ring earlier or later than
        // the default: the plain reminder it replaces is the one at THAT lead.
        let loudLeadByItem = Dictionary(uniqueKeysWithValues: loud.map { ($0.item.id, TimeInterval($0.minutes * 60)) })
        // Work nothing can confirm (`SweeperSettings.isBuzzOnly`) has no alarm
        // in `plannedAlarms`, so its buzzes are returned whatever the delivery
        // is: in alarm mode they are the only alert it has.
        let buzzOnlyIDs = Set(loud.filter { SweeperSettings.isBuzzOnly($0.item) }.map { $0.item.assignment.id })
        let loudByItem = loud.map { alert in
            (id: alert.item.assignment.id,
             requests: Self.loudRequests(for: alert, now: now, nameOverrides: nameOverrides))
        }

        var byCourse: [String: [Candidate]] = [:]
        for item in items {
            guard !item.isCompleted, let due = item.due, due > now, due <= horizon else { continue }
            let course = item.assignment.course

            // A muted course produces nothing at all. That is the whole
            // promise of the switch.
            guard prefs.notificationsEnabled(course) else { continue }

            // The merged "items with nothing to submit" toggle
            // (`nothingToSubmitEnabled`, 2026-08-27 — see
            // `CoursePreferences`'s doc comment for why two switches became
            // one) is separate from the mute because the common request is
            // "keep telling me about assignments, stop telling me about the
            // weekly reading." It used to be two gates here: one for
            // `RecurringTask` occurrences, one for Canvas no-submission
            // assignments (`item.requiresNoSubmission`). The second gate is
            // gone, not merely renamed — `AppState.rebuildDashboardItems`
            // now HIDES `.event` items and cached no-submission assignments
            // outright when the toggle is off, so `vm.items` (what this
            // function is ever called with) can no longer contain one with
            // the toggle off; a scheduler-side gate for them would be
            // unreachable code. Only `RecurringTask` occurrences still need
            // a gate here, because hiding was deliberately NOT extended to
            // them — the student made those by hand, and hiding a student's
            // own recurring task via a notifications toggle would read as
            // data loss, not as "reminders got quieter." So they stay
            // visible and only go silent, which is what this one gate does.
            let isRecurring = RecurringTask.isOccurrence(item.assignment)
            if isRecurring, !prefs.nothingToSubmitEnabled(course) { continue }

            // `nil` here means the course never had its lead times set and
            // inherits whatever Settings currently says; an explicitly empty set
            // is the student saying "no lead-time reminders for this class" and
            // must not fall back to the global. Both cases are handled by
            // `effectiveLeadOffsets`, and the empty one simply produces no
            // candidates below.
            for offset in prefs.effectiveLeadOffsets(for: course, global: leadOffsets)
            where LeadOffset.offered.contains(offset) {
                // The loud alert IS the 10-minute reminder for this item, only
                // louder. Scheduling the plain one beside it would put a fourth
                // "Due in 10 minutes" on the lock screen at the same instant.
                if let loudLead = loudLeadByItem[item.id], TimeInterval(offset.rawValue) == loudLead { continue }
                let fire = due.addingTimeInterval(-Double(offset.rawValue))
                guard fire > now else { continue }
                byCourse[course, default: []]
                    .append(Candidate(item: item, offset: offset, fireDate: fire, isRecurring: isRecurring))
            }
        }

        // Only the buzzes that are really returned take slots; in alarm mode
        // that is none, or just those of the items whose alarm AlarmKit would
        // not take. See `loudAlertsAsAlarms` above.
        let buzzes = loudByItem
            .filter { !loudAlertsAsAlarms || buzzFallbackAssignmentIDs.contains($0.id) || buzzOnlyIDs.contains($0.id) }
            .flatMap(\.requests)
        let budget = max(0, Self.maxPending - buzzes.count - Self.reservedForeignSlots)

        let requests: [UNNotificationRequest] = Self.allocate(byCourse, budget: budget, now: now).map { pair in
            let content = UNMutableNotificationContent()
            // The class name is the headline; the body is the assignment's
            // name and then the lead phrase ("Problem Set 4. Due in 1 hour").
            // No urgency emoji and no formatted date: urgency still shapes
            // BEHAVIOR (the time-sensitive interruption level below), it
            // just doesn't shape the text.
            //
            // The 2026-08-26 redesign left the assignment's name out on
            // purpose ("look at this class now-ish; the app is one tap away
            // for everything else"). Reversed on 2026-10-09 at Marco's
            // request: a class with two things due the same evening sent two
            // identical notifications, and neither said which piece of work
            // it meant without opening the app. See `reminderBody`.
            let urgency = DueState(due: pair.item.due, now: pair.fireDate)
            // The headline is the class as the student sees it on the card:
            // their rename if they gave one, "Misc" when the work has no class
            // (`Assignment.displayCourse(overrides:)`, the same call the cards
            // make). It used to be the raw Canvas code, so a class renamed to
            // "Algorithms" still buzzed as "CIS 1210", and a classless task
            // arrived with an empty title.
            content.title = pair.item.assignment.displayCourse(overrides: nameOverrides)
            // Grouping stays on the RAW code, never the display name: a rename
            // must not split one class's reminders into two stacks on the lock
            // screen, and the code is the identity every other per-class
            // setting keys on (see CLAUDE.md, "Course identity").
            content.threadIdentifier = pair.item.assignment.course
            content.body = Self.reminderBody(
                assignmentTitle: pair.item.assignment.title,
                headline: pair.offset.headline
            )
            content.sound = .default
            content.interruptionLevel = urgency.isTimeSensitive ? .timeSensitive : .active
            var comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: pair.fireDate)
            // Pin the zone the wall-clock components were read in. Without one
            // the system reads them in whatever zone the phone is in when the
            // reminder is due, so a plan made in New York and a student who
            // lands in Tokyo that night is reminded at 9:00 Tokyo time, 13 hours
            // late (hardening plan C6, NOT-06). Measured on this Mac:
            // `UNCalendarNotificationTrigger.nextTriggerDate()` of Tokyo
            // components came back 13 hours after the instant planned with no
            // zone and on it with one (`ReminderTimeZoneTests`).
            //
            // The other fix is the loud buzzes' interval trigger. It was not
            // taken here: an interval is measured from the moment of the add
            // and the plan is re-added on every pass, so each reminder's
            // trigger would differ from its last pass's; a calendar trigger
            // with a zone is the same request every time the plan is unchanged,
            // and it follows the wall clock if the student sets the time by
            // hand. The price is the existing one: components stop at the
            // minute, so it can land up to 59 seconds early.
            comps.timeZone = calendar.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            return UNNotificationRequest(identifier: Self.identifier(for: pair),
                                         content: content, trigger: trigger)
        }

        return buzzes + requests
    }

    // MARK: The loud 10-minute alert

    /// One item's loud alert: which of its three notifications are still ahead.
    private struct LoudAlert {
        let item: DashItem
        /// The notifications that have not fired yet, each with its fixed
        /// position (1...3) so the identifier means the same thing on every
        /// pass. Never empty.
        let pending: [(number: Int, fire: Date)]
        /// The lead time and sound this item's class resolves to
        /// (`SweeperSettings.resolved(for:)`), so the buzzes' wording and
        /// sound and the plain reminder they replace all follow the class.
        let minutes: Int
        let sound: SweeperSound
    }

    /// Which items get the loud alert, nearest-due first, capped at
    /// `maxLoudItems`.
    ///
    /// An item qualifies when it is
    /// - not completed, and has a due time still ahead and inside the
    ///   `horizon` the plain reminders use (`horizonDays`), not a shorter one
    ///   of its own (see `maxLoudItems` for why);
    /// - not something that takes no submission: `showsNothingToSubmit`
    ///   already covers Canvas's no-submission assignments, calendar events,
    ///   modules readings and announcement "preparation" tasks (all `.event`),
    ///   and `RecurringTask.isOccurrence` covers the weekly readings and
    ///   check-ins, which `.event` does not;
    /// - not an exam the app found (`Assignment.isFoundExam`): an exam is a
    ///   sitting to show up for, not work left unsubmitted, and it keeps its
    ///   ordinary lead-time reminders. A syllabus exam is `.event` and is
    ///   already out by the line above. The announcement extractors, though,
    ///   file every exam they recognise as a *submission* (an assessment noun is
    ///   one, `AnnouncementTaskClassifier.taskKind`), so an exam announced in
    ///   prose is `.assignment` and would be the one card this alert is least
    ///   for. A feed exam is not covered by this line: Canvas knows whether it
    ///   takes a submission, and the line above already says so;
    /// - in a class whose reminders are not switched off.
    ///
    /// Those are the predicates the dashboard and the ordinary planner already
    /// use, reused rather than restated, so "does this take a submission?"
    /// cannot have a third answer.
    ///
    /// **A class's lead-time choices do not gate it.** A class set to "no
    /// reminder times" has opted out of the lead-time reminders, not of being
    /// warned about unsubmitted work; only the class's reminders-off switch
    /// silences the alert.
    ///
    /// **Each notification is judged on its own fire time, not the item's.**
    /// The planner re-runs on every sync and activation, and an app that
    /// re-plans in the six seconds between the first and third notification
    /// would, if the item were judged by its first fire time, find it already
    /// past, cancel the two still pending and re-add nothing. The remaining
    /// notifications are kept instead.
    private func loudAlerts(
        from items: [DashItem],
        now: Date,
        horizon: Date,
        preferences prefs: CoursePreferencesStore
    ) -> [LoudAlert] {
        guard loudAlertEnabled else { return [] }

        // The eligibility rule lives on `SweeperSettings`, shared with the
        // Sweeper page's "next sweep" card; only the timing is judged here.
        let settings = sweeperSettings
        var alerts: [LoudAlert] = []
        for item in items {
            guard settings.qualifies(item, now: now, horizon: horizon,
                                     courseRemindersOn: { prefs.notificationsEnabled($0) }),
                  let due = item.due else { continue }
            let (minutes, sound) = settings.resolved(for: item.assignment.course)

            let first = due.addingTimeInterval(-TimeInterval(minutes * 60))
            let pending = (1...Self.loudAlertCount)
                .map { (number: $0, fire: first.addingTimeInterval(Double($0 - 1) * Self.loudAlertSpacing)) }
                .filter { $0.fire > now }
            guard !pending.isEmpty else { continue }
            alerts.append(LoudAlert(item: item, pending: pending, minutes: minutes, sound: sound))
        }

        // Nearest first, and the id after that, so the cut is a function of
        // the inputs rather than of the order the dashboard happened to list
        // two items due at the same minute.
        alerts.sort { lhs, rhs in
            let l = lhs.pending[0].fire, r = rhs.pending[0].fire
            if l != r { return l < r }
            return lhs.item.id < rhs.item.id
        }
        return Array(alerts.prefix(Self.maxLoudItems))
    }

    /// The alarms Berserk mode would schedule: one per item `loudAlerts`
    /// selects, whose alarm time (due minus 10 minutes) is still ahead.
    ///
    /// **The selection is `loudAlerts`, not a copy of it.** Which work
    /// qualifies (not done, nothing-to-submit and recurring and found exams
    /// out, the class's switch, the nearest ten) has one definition, so the
    /// alarm and the buzzes can never disagree about which items to shout
    /// about. The alarm adds only its own timing rule on top
    /// (`BerserkAlarmPlan.alarms`).
    ///
    /// Pure: reads the per-course store and builds values, so a test can drive
    /// it without AlarmKit. Empty while the loud-alert switch is off, because
    /// `loudAlerts` is.
    func plannedAlarms(
        from items: [DashItem],
        now: Date = Date(),
        preferences: CoursePreferencesStore? = nil
    ) -> [PlannedAlarm] {
        let prefs = resolvedPreferences(preferences)
        let horizon = now.addingTimeInterval(Double(Self.horizonDays) * 86_400)
        let selection = loudAlerts(from: items.filter { !$0.isFactCancelled }, now: now, horizon: horizon, preferences: prefs)
            .map(\.item)
            // Unconfirmable work is buzzed, never alarmed (`isBuzzOnly`). It
            // stays in `loudAlerts`' selection (and the nearest-ten cut), so
            // `plannedRequests` returns its buzzes; leaving it out of this
            // plan is what keeps "exactly one of alarm or buzzes" true.
            .filter { !SweeperSettings.isBuzzOnly($0) }
        // One call per item, because each class resolves its own lead and
        // sound and `alarms` takes one of each. Order is the selection's.
        let settings = sweeperSettings
        return selection.flatMap { item -> [PlannedAlarm] in
            let (minutes, sound) = settings.resolved(for: item.assignment.course)
            return BerserkAlarmPlan.alarms(for: [item], now: now, nameOverrides: prefs.courseNameOverrides,
                                           lead: TimeInterval(minutes * 60), sound: sound)
        }
    }

    /// The notifications of one item's alert, in the voice of the ordinary
    /// reminders.
    ///
    /// **Why three notifications and not one.** iOS gives an app no way to set
    /// a vibration pattern, so "a triple buzz" can only be three notifications
    /// a few seconds apart. They share one `threadIdentifier`, scoped to the
    /// item rather than the class, so they sit on the lock screen as one stack
    /// with a count instead of three loose banners, and not inside the class's
    /// stack of ordinary reminders, where they would be buried among them.
    ///
    /// **Why a time-interval trigger.** The ordinary reminders use a calendar
    /// trigger built from year-to-minute components, so they land up to 59
    /// seconds early and cannot tell 12:00:03 from 12:00:06. Three
    /// notifications 3 seconds apart need second precision, and
    /// `UNTimeIntervalNotificationTrigger` is the trigger documented to have
    /// it. The tempting fix is to add `.second` to the calendar components, but
    /// whether the system honours them is exactly what nothing here can check
    /// without a device. The price of the interval trigger is that it is
    /// measured from the moment each request is added, not from `now`, so a
    /// plan that takes a second to hand over fires a second late; against a
    /// ten-minute lead that is nothing. `fire > now` is guaranteed by the
    /// caller, because the initialiser traps on an interval that is not
    /// positive.
    ///
    /// Always `.timeSensitive`, whatever `DueState` says: that is the whole
    /// point of the alert. It needs the
    /// `com.apple.developer.usernotifications.time-sensitive` entitlement
    /// (`App/LHFApp.entitlements`); without it iOS silently delivers these as
    /// ordinary notifications, with no error to notice.
    ///
    /// **The only notifications with buttons.** Each carries a category and a
    /// `userInfo` naming its item and, when it has one, the page to open
    /// (`LoudAlertActions.buttons(for:)`), and all three of one item carry the
    /// same, so whichever buzz the student taps offers the same choices.
    /// Ordinary reminders, grade notices and "turned in" notices set neither.
    private static func loudRequests(
        for alert: LoudAlert,
        now: Date,
        nameOverrides: [String: String]
    ) -> [UNNotificationRequest] {
        let minutes = alert.minutes
        let sound = alert.sound
        let assignment = alert.item.assignment
        let buttons = LoudAlertActions.buttons(for: assignment)
        return alert.pending.map { number, fire in
            let content = UNMutableNotificationContent()
            content.title = assignment.displayCourse(overrides: nameOverrides)
            content.body = reminderBody(assignmentTitle: assignment.title,
                                        headline: "Due in \(minutes) minutes")
            content.threadIdentifier = "loud:\(assignment.id)"
            content.sound = sound.filename.map { UNNotificationSound(named: UNNotificationSoundName(rawValue: $0)) } ?? .default
            content.interruptionLevel = .timeSensitive
            content.categoryIdentifier = buttons.categoryID
            content.userInfo = LoudAlertActions.userInfo(assignmentID: assignment.id, url: buttons.url)
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: fire.timeIntervalSince(now), repeats: false)
            return UNNotificationRequest(identifier: loudIdentifier(assignmentID: assignment.id, number: number),
                                         content: content, trigger: trigger)
        }
    }

    /// The identifier of the `number`-th (1...`loudAlertCount`) notification of
    /// an item's loud alert. One definition, shared by the planner and by
    /// `clearDeliveredLoudAlerts`, so what is planned and what is cleared
    /// cannot drift apart.
    nonisolated static func loudIdentifier(assignmentID: String, number: Int) -> String {
        "loud:\(assignmentID):\(number)"
    }

    /// Every identifier an item's loud alert can have had.
    nonisolated static func loudIdentifiers(forAssignmentID assignmentID: String) -> [String] {
        (1...loudAlertCount).map { loudIdentifier(assignmentID: assignmentID, number: $0) }
    }

    /// Takes an item's already-delivered loud notifications out of
    /// Notification Center, for when the student has just said it is handed in
    /// (the alert's "turned in" button). The ones still pending are not
    /// handled here: the re-plan that follows (`reschedule` cancels everything
    /// and re-adds only what is still wanted) drops them, because a completed
    /// item gets no alert. Without this the first buzz's stack would sit on
    /// the lock screen, telling the student about work they have just
    /// finished.
    func clearDeliveredLoudAlerts(forAssignmentID assignmentID: String) {
        center.removeDeliveredNotifications(
            withIdentifiers: Self.loudIdentifiers(forAssignmentID: assignmentID))
    }

    /// The longest assignment name a reminder shows before it is cut. A lock
    /// screen gives a notification about four short lines; an untrimmed
    /// "Homework 3: Dynamic Programming and Greedy Algorithms (Written
    /// Portion, Sections 001-004)" would push "Due in 1 hour", the one fact
    /// the reminder exists to deliver, off the end.
    nonisolated static let reminderTitleLimit = 80

    /// The body of a due-date reminder: the assignment's name, then the lead
    /// phrase, in the shape the grade alerts already use ("Problem Set 4.
    /// 18/20").
    ///
    /// - A name longer than `reminderTitleLimit` is cut at a word boundary and
    ///   ends in an ellipsis.
    /// - A name that already ends in punctuation ("Read ch. 3.", "Ready?", or
    ///   the ellipsis just added) is followed by a space alone, so the body
    ///   never reads "ch. 3.. Due in 1 hour".
    /// - A blank name leaves the lead phrase standing alone, which is what
    ///   every reminder said before this existed.
    ///
    /// Pure and `nonisolated`: it is called from the planner and from tests,
    /// and a string rule has no business inheriting an actor (CLAUDE.md, the
    /// `decidedText` trap).
    nonisolated static func reminderBody(assignmentTitle: String, headline: String) -> String {
        let name = reminderName(assignmentTitle)
        guard !name.isEmpty else { return headline }
        let endsSentence = name.last.map { ".!?\u{2026}:;,".contains($0) } ?? false
        return endsSentence ? "\(name) \(headline)" : "\(name). \(headline)"
    }

    /// An assignment's name as a reminder shows it: trimmed, and cut at a word
    /// boundary with an ellipsis when longer than `reminderTitleLimit`. Empty
    /// for a blank name.
    ///
    /// Split out of `reminderBody` so the Berserk alarm's title follows the
    /// very same rule rather than a second copy of it (`BerserkAlarmPlan`);
    /// `reminderBody` calls this, so its output is unchanged.
    nonisolated static func reminderName(_ assignmentTitle: String) -> String {
        var name = assignmentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return "" }
        if name.count > reminderTitleLimit {
            let head = name.prefix(reminderTitleLimit)
            // Back up to the last space so the cut never lands inside a word;
            // one unbroken run longer than the limit is cut where it stands.
            let cut = head.lastIndex(where: \.isWhitespace).map { head[head.startIndex..<$0] } ?? head
            name = cut.trimmingCharacters(in: .whitespacesAndNewlines) + "\u{2026}"
        }
        return name
    }

    /// The start of every due-date reminder's request id. One constant so the
    /// code that cancels a submitted item's requests builds the same ids the
    /// planner does instead of re-typing the string.
    nonisolated static let requestIdentifierPrefix = "due:"

    /// Stable, unique per (assignment, lead time) — the property `reschedule`'s
    /// cancel-and-re-add cycle depends on, since a request that re-plans to the
    /// same identifier simply replaces itself.
    private static func identifier(for candidate: Candidate) -> String {
        "\(requestIdentifierPrefix)\(candidate.item.assignment.id):\(candidate.offset.rawValue)"
    }

    /// Shares `budget` slots out: the reminders that fire inside `urgentWindow`
    /// first, then the rest, each round shared round-robin across the courses.
    /// See `plannedRequests` for why it is round-robin and not a flat sort, and
    /// why the urgent ones go first.
    ///
    /// Returned in fire-date order rather than in the order they were taken,
    /// because the caller's output is easier to reason about, and to assert
    /// on, when it reads as a timeline rather than as an interleaving
    /// artefact.
    private static func allocate(
        _ byCourse: [String: [Candidate]], budget: Int, now: Date
    ) -> [Candidate] {
        guard budget > 0, !byCourse.isEmpty else { return [] }

        var urgent: [String: [Candidate]] = [:]
        var later: [String: [Candidate]] = [:]
        for (course, candidates) in byCourse {
            for candidate in candidates {
                if isUrgent(fireDate: candidate.fireDate, now: now) {
                    urgent[course, default: []].append(candidate)
                } else {
                    later[course, default: []].append(candidate)
                }
            }
        }

        let first = roundRobin(urgent, budget: budget)
        let rest = roundRobin(later, budget: budget - first.count)
        return (first + rest).sorted(by: isMoreUrgent)
    }

    /// One round of the sharing: takes up to `budget` candidates, one course at
    /// a time in turn, the most urgent of each course's own queue first.
    private static func roundRobin(_ byCourse: [String: [Candidate]], budget: Int) -> [Candidate] {
        guard budget > 0, !byCourse.isEmpty else { return [] }

        // Each course's own queue, most urgent first.
        var queues = byCourse
            .map { (courseKey: $0.key, candidates: $0.value.sorted(by: isMoreUrgent)) }

        // The order courses take their turn in. Sorted by each course's most
        // urgent candidate so that when the budget runs out mid-pass, the slots
        // that were handed out went to the classes with something happening
        // soonest — and by course key after that, so the cut is deterministic
        // rather than dependent on dictionary iteration order.
        queues.sort { lhs, rhs in
            let l = lhs.candidates.first?.fireDate ?? .distantFuture
            let r = rhs.candidates.first?.fireDate ?? .distantFuture
            if l != r { return l < r }
            return lhs.courseKey < rhs.courseKey
        }

        var cursors = [Int](repeating: 0, count: queues.count)
        var chosen: [Candidate] = []
        chosen.reserveCapacity(min(budget, byCourse.values.reduce(0) { $0 + $1.count }))

        var tookSomething = true
        while chosen.count < budget && tookSomething {
            tookSomething = false
            for index in queues.indices {
                guard chosen.count < budget else { break }
                let cursor = cursors[index]
                guard cursor < queues[index].candidates.count else { continue }
                chosen.append(queues[index].candidates[cursor])
                cursors[index] = cursor + 1
                tookSomething = true
            }
        }

        return chosen
    }

    /// Soonest-firing first, then real coursework ahead of recurring
    /// occurrences, then by identifier. The last two exist purely so the plan is
    /// a function of its inputs: `Set<LeadOffset>` and `Dictionary` both iterate
    /// in an order that is not stable across runs, and a budget cut that landed
    /// differently on identical data would be untestable and unexplainable.
    private static func isMoreUrgent(_ lhs: Candidate, _ rhs: Candidate) -> Bool {
        if lhs.fireDate != rhs.fireDate { return lhs.fireDate < rhs.fireDate }
        if lhs.isRecurring != rhs.isRecurring { return !lhs.isRecurring }
        return identifier(for: lhs) < identifier(for: rhs)
    }

    private static func format(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d 'at' h:mm a"
        return f.string(from: date)
    }
}

/// The scheduler is the notification center's sink in the app. In its own
/// file-scope extension because `center` is private to this file.
extension NotificationScheduler: PendingNotificationSink {
    func prepare() {
        // The same shared object `NotificationResponseRouter.install()` set at
        // launch, never one of this class's own.
        center.delegate = NotificationResponseDelegate.shared
    }

    func removeAllPending() { cancelAll() }

    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func removePending(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func add(_ request: UNNotificationRequest) async -> Bool {
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }
}
