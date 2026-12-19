import Foundation

/// Compile-time feature gates for the shipping build.
///
/// One constant per feature, flipped in one place — deliberately not a
/// UserDefaults setting, because these gate what App Review sees and that must
/// not depend on device state.
enum FeatureFlags {
    /// **Grade Watcher is off: the owner removed it on 2026-10-18.**
    ///
    /// This hides the **entry points** and the **grade-change notices**, and
    /// nothing else. The header's grades button is the only route into
    /// `GradeWatcherView` (and from it `GradeReportView`); it is gated on
    /// this flag in `ContentView.header`, so with the flag false no Release
    /// build can reach either screen. The DEBUG launch arguments
    /// (`-LHFShowGrades`, `-LHFShowReport`) still seed the navigation path
    /// for screenshots, and compile out of Release. The "grade posted"
    /// notification is held back at the point it is posted
    /// (`NotificationScheduler.gradeNoticesToPost`), not by changing the fetch.
    /// The announcements megaphone took the grades button's place in the
    /// header.
    ///
    /// **The Canvas grade fetch deliberately keeps running.**
    /// `AutoSyncCoordinator.refreshCanvasGrades` is the only source of
    /// auto-submitted state (work already turned in filing itself under
    /// Done), of the "turned in" notices, of the session-renewal probe that
    /// runs on a 401, of course intel and announcements, and of the
    /// course-knowledge refresh that feeds ask. The wrong fix is to gate
    /// that fetch on this flag because "Grade Watcher is off": all of the
    /// above would go quiet with it, and the symptom (work that never moves
    /// to Done, a session that never renews) would not point back here. The
    /// privacy policy and review notes disclose the fetch accordingly.
    ///
    /// Nothing is deleted. The grading engine, the report, the category
    /// editor and their tests stay compiled so that re-enabling is a
    /// one-line change. History, since the value has flipped before: it was
    /// false in the 1.0 submission because the feature had never been
    /// verified against a real Canvas session; a merge artifact kept it
    /// false through the 2.0.0 line by accident (v4's value survived the
    /// v3.5+v4 merge with v3.5's comment); `v6` turned it back on
    /// deliberately (owner's call, 2026-08-31). The runtime gate
    /// `state.canUseGradeWatcher` is separate and still means "there is a
    /// Canvas credential", which the fetch above uses.
    static let gradeWatcher = false

    /// **The debug diagnostics on Profile are off.** Owner, 2026-10-20: "I
    /// just don't want the debug diagnostics to be visible to the user in
    /// this version." They are the sign-in health lines under the canvas
    /// row, the ed discussion status row and the three sync summaries
    /// ("announcements", "ed tasks", "course material") under gradescope,
    /// and the "testing (debug build only)" section at the foot of the page
    /// (the canvas-logout simulation and the Ed probe), all in
    /// `SettingsPage`. A Release build never compiled any of them; this
    /// flag also hides them from a DEBUG build, which is the one the owner
    /// was looking at. Nothing is deleted: the views, their state and the
    /// strings `SignInHealthTests` pins are all still there, so flipping
    /// this to true brings every row back in a DEBUG build, and a Release
    /// build still shows none of them. The facts themselves stay readable
    /// off the phone from the App Group plist (CLAUDE.md, Commands). The
    /// wrong fix is un-gating a row from `#if DEBUG` instead of flipping
    /// this: a student would then read it.
    static let profileDiagnostics = false

    /// **Canvas personal access tokens are off.** The whole mint-at-login
    /// path (`CanvasAccessTokenMinter`, `CanvasAccessTokenStore`, the
    /// `accessToken:` parameter on every `/api/v1` client) was built on
    /// 2026-09-16 so a student would log in once per semester instead of
    /// once a day -- and the same day Olisa's own Canvas settings page
    /// showed the "+ New Access Token" button disabled with "Your Canvas
    /// administrators have chosen to limit your ability to generate your
    /// own access token." That is Canvas's restrict-students-from-tokens
    /// account setting, and it makes every mint a 403 for every Penn
    /// student. Minting anyway would cost one doomed POST per login and
    /// log a failure nobody can act on, so the call is gated here rather
    /// than deleted: the code is correct, tested, and worth keeping for
    /// the day Penn issues a developer key (the OAuth route the Canvas
    /// Student app uses) or lifts the restriction. Everything downstream
    /// of the mint is inert without a stored token, so with this false the
    /// app behaves exactly as it did before the token work.
    static let canvasAccessTokens = false

    /// **Ed Discussion ingestion is on.** Olisa's call: classes that run
    /// their Q&A on Ed (the instructor's pinned posts and announcements
    /// often carry the policy that never reaches the syllabus) should feed
    /// ask without the student doing anything. `EdDiscussionCoordinator`
    /// finds each course's "Ed Discussion" nav tool, performs its LTI launch
    /// in a hidden WebView on the Canvas session the app already holds, and
    /// reads Ed's API with the cookies that launch produced. On is a
    /// decision, not a verification: the next step is proving it on his own
    /// phone (`docs/ED_DISCUSSION.md`), and nothing here has yet run against
    /// real Canvas or Ed data.
    ///
    /// Penn-only at runtime, independent of this flag: the backend pools
    /// course material by numeric Canvas course id, which two schools would
    /// share (see `refreshCourseKnowledge`), so every call site also checks
    /// `canvasInstallation.id == CanvasInstallation.penn.id`.
    ///
    /// **This is the kill switch.** Ed's API is private and undocumented; if
    /// Ed changes it and the sync starts failing or misbehaving, flipping
    /// this to `false` removes the whole path (the launch, the fetch, the
    /// Settings row) without touching anything the Canvas sync does. Ed
    /// documents already stored stay in the knowledge base until the next
    /// Canvas resync of their course drops them.
    static let edDiscussion = true

    /// **Canvas's structured sources feed the ledger.** Planner items,
    /// module completion, section due-date overrides and per-course modules,
    /// graded discussions and dated pages are read with the student's own
    /// session on each course refresh (`CanvasStructuredSourcesClient`) and
    /// applied by `AppState.applyStructuredSources`: module-only work gets
    /// rows, a planner tick or a met module requirement shows a card as done
    /// (never setting the student's own completion), a Planner dismissal
    /// hides a card, and a section override moves its date unless the student
    /// moved it themselves.
    ///
    /// **This is the kill switch.** False removes the whole path: no extra
    /// requests, nothing applied, and the saved completion, dismissal and
    /// date sets are not even read back, so every card behaves as it did
    /// before this existed. Rows already upserted stay in the ledger (it never
    /// deletes) and show as ordinary module rows. Turn it off if Canvas starts
    /// rate-limiting the app or a signal proves wrong, then fix the reconciler.
    static let structuredCanvasSources = true

    /// **Facts the server read out of pooled course posts change the
    /// dashboard.** The sync asks the server for facts newer than the last one
    /// it saw (`factsSince`), stores them (`AppliedFactStore`), and every
    /// dashboard rebuild runs the precedence engine over them
    /// (`FactApplication`): a cancelled item leaves todo (and says
    /// "cancelled" in all), a rescheduled one shows the new date with the old
    /// one struck through, a changed scope or a note is listed on the opened
    /// card, a new task appears as a "from announcements" card, and the
    /// megaphone lists what changed and what needs a look. Every effect has an
    /// `undo` on the card. No effect ever completes or deletes anything.
    ///
    /// **This is the kill switch.** False removes the whole path: the
    /// manifest request carries no `factsSince`, stored facts are not read,
    /// nothing is evaluated, and the `fact-` rows an earlier run wrote to the
    /// ledger are kept off the dashboard (they stay in the ledger, which never
    /// deletes). Turn it off if a bad fact keeps hiding or moving real work.
    static let appliedFacts = true

    /// **The agent connection** (docs/AGENT_CONNECTION_PLAN_V11_2026-11-07.md):
    /// a student connects an agent such as Claude to Smooth, approves the
    /// sign-in on this phone, and the phone uploads a closed-field snapshot
    /// of the work list for it to read.
    ///
    /// **This is the kill switch for every agent-connection surface on the
    /// phone**: the `smooth://link` handler, the Settings section, the
    /// snapshot upload, the drafts poll, the "drafted by" chip on a card,
    /// the review sheet and prev's "submitted by you · drafted by". False
    /// leaves none of them reachable and uploads nothing; a draft cache or
    /// an attempt record an earlier build left on the phone is not read.
    ///
    /// **Off since 2026-11-17, at Marco's word** ("we're not going to
    /// actually go with the agent stuff from V11 ... V12 will be solely the
    /// ambassador stuff and just some of the other stuff"), so that 3.5.0
    /// ships ambassador mode without the agent connection. Nothing was
    /// deleted: the code, its tests, the deployed backend (`agent-auth`,
    /// `mcp`, `agent-snapshot`) and anything a phone cached stay, and the
    /// DEBUG `-LHFDemoAgentState` arguments still draw the screens from
    /// invented data (they never reach the server). What was still open when
    /// it went off is in CLAUDE.md → Known gaps. To bring it back, set this
    /// to `true`; the tests skipped while it is false run again by
    /// themselves (`docs/V12_ISOLATION_2026-11-17.md`).
    static let agentConnection = false
    /// **A degree screen, read from Path@Penn with the student's own login.**
    /// Profile → classes gets a "degree" row that opens the student's
    /// audit (what is met, in progress and open, block by block) and a "what
    /// if" view that audits a switched or added major, concentration or minor.
    /// The phone reads it itself, through Penn's own page in a hidden WebView
    /// (`PathPortal`), keeps it in a file on the phone, and sends it
    /// nowhere. Penn installs only; preview and demo show invented data.
    ///
    /// **This is the kill switch.** False hides the row and the screen and
    /// stops every read; saved data is left alone until a Canvas disconnect
    /// clears it. **Unverified on a phone:** the page's shape was observed on
    /// 2026-11-10 from a real session, but the hidden WebView's sign-in
    /// (Cloudflare, the popup's opener) has not been seen on a device. Turn it
    /// off if reads misbehave on real phones.
    ///
    /// **Off since 2026-11-12, at Olisa's word** ("remove the degree progress
    /// thing temporarily because I don't think it is ready"), so that `v12`
    /// could go to Marco with ambassador mode and without a half-checked
    /// screen in Profile. Nothing was deleted: the code, its tests and any
    /// audit already saved on a phone stay, and the DEBUG `-LHFShowDegree`
    /// argument still opens the screen (it will read nothing while this is
    /// false). What was still unchecked when it went off is in CLAUDE.md →
    /// Known gaps. To bring it back, set this to `true`; the fixture tests
    /// that are skipped while it is false run again by themselves.
    ///
    /// **On again on the `degree-progress` branch only** (2026-11-12, Olisa:
    /// "keep v12 for the ambassador mode and work further on this in another
    /// branch"). `v12` keeps it false. This constant is the one line that
    /// differs in code between the two, so merging this branch back into the
    /// line is what switches the feature on there, and that merge should be
    /// a decision, not a side effect.
    static let degreeProgress = true

    /// **Penn Course Review ratings in degree mode** (2026-11-28, Olisa:
    /// "I want the use of the students penn key to sign in and retrieve this
    /// data. I also want this data saved in our database."). On a Penn install
    /// the phone signs in to Penn Course Review with the saved PennKey, reads
    /// course-level numbers for courses in the plan and pools them through the
    /// `course-reviews` function (`docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md`).
    /// Never in preview or demo mode. Setting this to `false` stops every read,
    /// upload and display; nothing is deleted.
    static let courseReviews = true

    /// **The registered sections go to the `registration` function**
    /// (2026-12-20, Olisa's ask: collect the section of each class a student is
    /// registered for). After a successful degree history read, a Penn install
    /// sends, for the current term and up to three after it, each registered
    /// course's code and the section reference Penn's record carries beside
    /// it, under the anonymous account: no name, no id, no credit, no grade.
    /// Only when the registration changed or a week has passed. The server half
    /// must be deployed before this does anything; a 404 from an undeployed
    /// function is a silent no-op. Setting it to `false` stops every send;
    /// nothing is deleted.
    static let registrationUpload = true

    /// **The server wake for the Sweeper: a silent push that makes the phone
    /// ask Canvas whether work was handed in, 15 and 3 minutes before a ring.**
    /// While this is true a Penn install with reminders and the Sweeper on
    /// registers for remote notifications (no permission prompt: a silent push
    /// needs none), tells the server a list of whole-minute instants and a
    /// hash of that list (`SweeperWakeClient`, `docs/PRIVACY.md`), and, when a
    /// push arrives, runs one planner read from the phone's own Canvas session
    /// (`LHFBackgroundRefresh.runWake(.push)`). The alarm stays armed
    /// regardless; only a confirmed submitted read takes it back.
    ///
    /// **On because it can only ever help:** the server sends nothing until a
    /// build carries the `aps-environment` entitlement (Olisa's step, not in
    /// this tree), so until then registration fails, the DEBUG wake log says
    /// `register-failed` once and the app runs as before.
    ///
    /// **Off registers nothing and sends nothing.** A phone that had sent a
    /// list before (`sweeperWakeEverSentV1`) makes one `delete` at its next
    /// foreground so the server forgets its token and moments.
    static let sweeperWake = true

    /// The anonymous install count (2026-11-22, the owner's ask: Apple
    /// reports no downloads by school, so how many students have set Smooth
    /// up at each one?). After a student has really connected Canvas, the app
    /// sends ONE request per install carrying the school's Canvas host and
    /// `new` or `existing`, and nothing else (`InstallCountReporter`).
    ///
    /// **This is the kill switch.** False sends nothing, ever; the three
    /// defaults keys it keeps are left alone.
    static let installCount = true

    /// **The McGraw Hill reader is compiled out: off until it exists.**
    /// Owners' decision of 2026-11-02 (`ROADMAP.md`): build a reader of the
    /// student's own Connect (later ALEKS) assignments, on the phone only,
    /// although McGraw Hill's terms appear to bar automated access without
    /// written permission. This flag is the release's hard off; the live,
    /// no-release switch is the update manifest's `readers.mcgrawHill`
    /// (`ReaderSwitches`), which is off unless the manifest says `true`. The
    /// reader runs only when both say on, and never on preview or demo data
    /// (`ReaderGate.mcgrawHill`).
    ///
    /// False today because there is no reader yet: only the pieces that need
    /// no McGraw Hill endpoint are built (the switch, the host recognition,
    /// the enrichment pass, the session store and reauth rule). Flip it to
    /// true in the commit that lands the client, once `docs/mcgraw-hill/
    /// RECON.md` exists; the manifest then decides, and Olisa turns it on.
    ///
    /// The Sweeper needs nothing from this flag: a Connect assignment is
    /// `external_tool`, which the buzz-only rule of 2026-11-18
    /// (`SweeperSettings.isBuzzOnly`) already gives three buzzes instead of
    /// the alarm, because no Canvas read can confirm it. When the reader
    /// can confirm it, that is the place to let it ring again.
    static let mcgrawHillReader = false

    /// **Calendar sync (2026-12-19): Smooth writes the student's exams, and
    /// where known their classes, onto a calendar of its own.** The page is
    /// "Calendar" in home's menu; the student connects Apple Calendar
    /// (EventKit) or Google Calendar and picks off, exams or classes +
    /// exams. Everything runs on the phone with the student's own access:
    /// nothing goes to Smooth's backend, nothing runs from a background
    /// wake, and preview and demo data never write to a real calendar.
    /// False hides the menu row and the onboarding block and stops every
    /// pass; events already written stay where they are (the student can
    /// delete the "Smooth" calendar themselves).
    static let calendarSync = true

    /// **Google Calendar, on since 2026-12-19** (it was off for a few hours
    /// that day, until the client id existed and Olisa asked for it). False
    /// hides the Google row and stops any sign-in; Apple Calendar needs
    /// nothing from Google and is unaffected. Never proven against Google
    /// when it was switched on: the first connect on a phone is its test.
    static let googleCalendar = true

    /// Evaluates a token-store read only while the experiment is enabled.
    /// Keeping the guard around the closure (rather than around its result)
    /// is load-bearing: Keychain reads are synchronous and must not happen at
    /// launch for a feature that cannot work for Penn students.
    static func canvasAccessTokenValue<T>(_ load: () -> T?) -> T? {
        guard canvasAccessTokens else { return nil }
        return load()
    }
}
