import Foundation
import LowHangingFruitKit
#if canImport(WebKit)
import WebKit
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: – Degree progress (Path@Penn's audit, read with the student's own login)
//
// The student's degree audit is read from Path@Penn's advising page
// (`https://courses.upenn.edu/`) by `PathPortal`: one hidden WebView that lets
// the page sign in with the same Canvas/PennKey session the rest of the app
// rides, then asks the page's own scripts for the student's degrees, the audit
// and Penn's program catalogue (docs/DEGREE_PROGRESS_V12_BUILD_SPEC.md, "The
// rewrite contract"). This file is the only place those reads touch app state.
// Its bounds:
//
//  - Penn only, behind `FeatureFlags.degreeProgress`, foreground only, never
//    from a background wake, and never in preview or demo mode (the sample
//    snapshot is shown instead and the portal is never touched).
//  - Nothing leaves the phone: the audit is kept in `degree-audit.json`
//    (`DegreeAuditStore`). No token is ever in Swift, so nothing is in the
//    Keychain for this feature. Nothing goes to the backend, the laptop sync,
//    iCloud or the tree.
//  - Nothing is written to the ledger and no dashboard card comes from this.
//  - Disconnecting Canvas clears the file, the status and the WebView
//    (`clearDegreeData`, called from `disconnectCanvas`).
//  - Code decides nothing about requirements: the audit is Penn's. The one
//    thing rebuilt here is a what-if audit's `goals`, because the page's
//    reply may not echo an added minor (see `runWhatIf`).

/// What the degree screen says about the last read. `line(now:)` is the
/// exact one-line status the screen shows; nil means say nothing.
enum DegreeStatus: Equatable, Sendable {
    case idle
    case reading
    case waitingForDuo
    case needsCanvasSignIn
    /// An automatic read stopped at Penn's form; a tap signs in.
    case needsPathSignIn
    /// The sign-in page is shown to the student to finish by hand.
    case finishSigningIn
    case failed(String)
    case read(Date)

    /// Lowercase, the least text that works (CLAUDE.md copy rule).
    func line(now: Date) -> String? {
        switch self {
        case .idle:
            return nil
        case .reading:
            return "reading path@penn…"
        case .waitingForDuo:
            return "approve the duo push on this phone"
        case .needsCanvasSignIn:
            return "sign in to canvas"
        case .needsPathSignIn:
            return "tap to sign in to path@penn"
        case .finishSigningIn:
            return "finish signing in"
        case let .failed(message):
            return message
        case let .read(date):
            let calendar = Calendar.current
            if calendar.isDate(date, inSameDayAs: now) { return "read today" }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
               calendar.isDate(date, inSameDayAs: yesterday) {
                return "read yesterday"
            }
            return "read \(Self.shortDay(date))"
        }
    }

    /// "nov 7": lowercase month abbreviation, pinned to English so the
    /// screen's words never mix languages.
    private static func shortDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date).lowercased()
    }
}

extension AppState {
    nonisolated static let degreeFailedLine = "couldn't read path@penn · retry"
    nonisolated static let degreeServiceDownLine = "penn's sign-in is down · try later"
    /// Only a DATE is kept (never the token, which stays in the web view's own
    /// cookie store): when the kept session was obtained.
    nonisolated static let pathTokenObtainedAtKey = "pathTokenObtainedAtV1"
    nonisolated static let pathServiceDownPause: TimeInterval = 10 * 60
    /// A read is stale after seven days. The audit changes at registration and
    /// when grades post, and a read costs a hidden sign-in to Penn (the page's
    /// token lasts a day, so every automatic read is a sign-in and can be a
    /// Duo push). Pull-to-refresh is the student's way to read now. It was 12
    /// hours until 2026-11-12, which asked for a sign-in twice a day for data
    /// that had not moved.
    nonisolated static let degreeStaleAfter: TimeInterval = 7 * 24 * 3600
    /// Eight, so every concentration of a college can be flipped between
    /// without a second read. Matches `DegreeAuditStore.maxWhatIfs`.
    private static let maxWhatIfs = 8
    /// Which of the student's degrees is audited, as `StudentDegree.id`. Kept
    /// in `UserDefaults.lhf` as well as the snapshot so the choice survives a
    /// snapshot that is cleared or quarantined.
    private static let degreeSelectedKey = "degreeSelectedIDV1"

    // MARK: Rules

    /// Whether the feature exists on this install at all: the kill switch is
    /// on, and it is a Penn install or the preview/demo fixtures.
    var degreeFeatureAvailable: Bool {
        FeatureFlags.degreeProgress
            && (canvasInstallation.id == CanvasInstallation.penn.id || isUsingFixtureData)
    }

    /// Penn's code-to-name maps flattened for `DegreeGoals.title(descriptions:)`.
    var degreeDescriptions: [String: String] {
        degree.dictionaries?.descriptions ?? [:]
    }

    /// The degree being audited: the chosen one, else the first the record lists.
    var selectedStudentDegree: StudentDegree? {
        if let id = degree.selectedDegreeID, let match = degree.degrees.first(where: { $0.id == id }) {
            return match
        }
        return degree.degrees.first
    }

    /// The catalogue rows of the selected degree worth comparing (its sibling
    /// concentrations or majors); empty until the catalogue is loaded.
    var degreeOptionListings: [PathProgramListing] {
        guard let selected = selectedStudentDegree else { return [] }
        return DegreeOptions.listings(for: selected, in: degree.programs)
    }

    /// Whether the record lists more than one degree: the only case the
    /// combined view means anything.
    var degreeHasSeveral: Bool { degree.degrees.count > 1 }

    /// The combined scope is on and there is something to combine.
    var degreeOverallActive: Bool { degreeShowsOverall && degreeHasSeveral }

    /// One entry per degree of the record, in record order, that has an audit:
    /// the selected degree's is `current`, the others' are on the shelf. Penn
    /// publishes one audit per degree and no combined figure, so the combined
    /// view is these side by side and nothing more. A snapshot with no list of
    /// degrees but a current audit (an old file, a fixture) is one entry,
    /// "current", with no label.
    ///
    /// What is DRAWN: while the plan carries an engine summary made against a
    /// what-if for one of the degrees, that degree's entry is the kept what-if
    /// audit, labelled "<name> · what if", because the planned courses' slot ids
    /// belong to that audit (`DegreePlanStandIn`). Rings, the table and the add
    /// sheet read this. The advisor's brief reads `degreeOwnAudits` instead: it
    /// keeps its own what-ifs in the chat and must not see a stale stand-in.
    var degreeAudits: [DegreeLabeledAudit] {
        let standIns = degreePlan.summary?.standIns
        guard let standIns, !standIns.isEmpty else { return degreeOwnAudits }
        let kept = degree.whatIfs + degree.shelved.values.flatMap { $0.whatIfs }
        return degreeOwnAudits.map { entry in
            DegreePlanStandIn.drawing(
                degreeID: entry.degreeID, ownLabel: entry.label, ownAudit: entry.audit,
                standIns: standIns, lookup: { goals in kept.first { $0.goals == goals } })
        }
    }

    /// What the student has taken or is registered for, across `audits`, their
    /// own declared audits and the history (2026-12-11, `DegreeTaken`): a class
    /// counts whichever audit shows it, so a what-if standing in for a degree
    /// never hides what the declared audit it replaced says. Built here, once
    /// per use, never inside a view `body`.
    func degreeTaken(audits: [DegreeLabeledAudit]) -> DegreeTaken {
        DegreeTaken(audits: audits + degreeOwnAudits, history: degree.history, reviews: courseReviews)
    }

    /// The student's declared audits, never a stand-in.
    var degreeOwnAudits: [DegreeLabeledAudit] {
        let degrees = degree.degrees
        guard !degrees.isEmpty else {
            if let current = degree.current {
                return [DegreeLabeledAudit(degreeID: "current", label: "", audit: current)]
            }
            return []
        }
        let selectedID = selectedStudentDegree?.id
        let labels = DegreeGoals.chipTitles(for: degrees.map { $0.goals }, descriptions: degreeDescriptions)
        var out: [DegreeLabeledAudit] = []
        for (index, entry) in degrees.enumerated() {
            let audit: DegreeAudit? = entry.id == selectedID ? degree.current : degree.shelved[entry.id]?.audit
            guard let audit else { continue }
            var label = index < labels.count ? labels[index] : ""
            if label.isEmpty { label = entry.goals.title(descriptions: degreeDescriptions) }
            out.append(DegreeLabeledAudit(degreeID: entry.id, label: label, audit: audit))
        }
        return out
    }

    private static let degreeOverallKey = "degreeOverallScopeV1"

    func setDegreeShowsOverall(_ on: Bool) {
        degreeShowsOverall = on
        UserDefaults.lhf.set(on, forKey: Self.degreeOverallKey)
    }

    /// Asks for the audits the combined view lacks (the second degree's, the
    /// first time it is opened). A no-op in fixture mode, with one degree, or
    /// when every degree already has an audit; and at most one attempt in ten
    /// minutes, so a degree Penn will not audit cannot start a loop.
    func ensureAllDegreeAudits() async {
        guard !isUsingFixtureData, degreeFeatureAvailable, degreeHasSeveral else { return }
        guard degreeAudits.count < degree.degrees.count else { return }
        let now = Date()
        if let last = degreeEnsureAttemptedAt, now.timeIntervalSince(last) < 600 { return }
        degreeEnsureAttemptedAt = now
        await refreshDegreeAudit(force: true)
    }

    nonisolated static func degreeIsStale(readAt: Date?, now: Date) -> Bool {
        guard let readAt else { return true }
        return now.timeIntervalSince(readAt) >= degreeStaleAfter
    }

    /// The pure rule for "should a real read start now". Fixtures never read:
    /// they are handled before this is asked.
    nonisolated static func shouldRefreshDegree(
        isPenn: Bool,
        flag: Bool,
        fixture: Bool,
        isForeground: Bool,
        stale: Bool,
        force: Bool
    ) -> Bool {
        guard flag, isPenn, !fixture, isForeground else { return false }
        return stale || force
    }

    /// What a sign-in outcome means for the status line; nil for `.ready`.
    /// `.throttled` keeps whatever was showing before.
    nonisolated static func degreeStatus(for signIn: PathPortal.SignIn, previous: DegreeStatus) -> DegreeStatus? {
        switch signIn {
        case .ready:
            return nil
        case .needsDuo:
            return .waitingForDuo
        case .noCanvasSession:
            return .needsCanvasSignIn
        case .blocked, .timedOut:
            return .failed(degreeFailedLine)
        case .throttled:
            return previous == .reading ? .idle : previous
        case .needsStudentSignIn:
            return .needsPathSignIn
        case .serviceDown:
            return .failed(degreeServiceDownLine)
        }
    }

    /// The one retry a read gets when the page still held a token but a call
    /// failed (the 24-hour session lapsed under it): invalidate, sign in again,
    /// read again, once. Never a loop.
    nonisolated static func shouldRetryAfterInvalidate(readFailed: Bool, alreadyRetried: Bool) -> Bool {
        readFailed && !alreadyRetried
    }

    /// Which degree is selected once the record has been read again.
    ///
    /// The saved choice stands while the record lists the same degrees. When
    /// the list itself is different, the first one is selected instead, even
    /// if the saved one is still there. That second half exists because of
    /// the build that listed every curriculum the student had ever had
    /// (2026-11-10): the owner tapped through the stale chips, the last one
    /// he tapped happened to be a real second degree, and without this the
    /// corrected build would have opened on it rather than on his major. A
    /// record that changes is rare (a declared or dropped program), and
    /// opening on the first degree after one is the unsurprising thing.
    nonisolated static func degreeSelection(previous: [String], found: [String], saved: String?) -> String? {
        guard let first = found.first else { return nil }
        guard let saved, found.contains(saved) else { return first }
        if !previous.isEmpty, Set(previous) != Set(found) { return first }
        return saved
    }

    /// Where the status goes when a what-if finishes: back to what showed
    /// before it, but only if the status is still the "reading" this call set
    /// (anything else was written by a read that has since finished or failed,
    /// and restoring a `previous` captured before an await would clobber it),
    /// and never to "reading" itself, which another read owns.
    nonisolated static func degreeStatusAfterWhatIf(current: DegreeStatus, previous: DegreeStatus) -> DegreeStatus {
        guard current == .reading, previous != .reading else { return current }
        return previous
    }

    /// Binds the portal to the renewer's PennKey budget (`AppState.swift`,
    /// "the shared PennKey budget") and signs in. Every sign-in in this file
    /// goes through here, so the portal can never fill without the budget.
    ///
    /// `userInitiated` is true only for a student's own tap or ask; an
    /// automatic attempt never types the PennKey (`PathPortal.mayFillCredential`).
    /// Binds the portal's hooks (budget, credential stamps, token date). Safe
    /// to call again and from a background pass: every hook holds `self` weakly
    /// and the Duo and sheet hooks only act while a foreground sign-in awaits.
    private func bindDegreePortal() {
        let portal = degreePortal
        portal.credentialBudget = { [weak self] in
            self?.pathCredentialBudget() ?? PathPortal.CredentialBudget(
                lastSubmission: nil, lastFailedSubmission: nil,
                passwordRejected: true, autoLoginEnabled: false)
        }
        portal.onCredentialSubmitted = { [weak self] date in
            self?.notePathCredentialSubmitted(at: date)
            if self?.degreeAskActive == true { self?.degreeAskSubmitted = true }
            self?.degreeStageSink?("signing in to path@penn…")
        }
        portal.onCredentialFailed = { [weak self] date in self?.notePathCredentialFailed(at: date) }
        portal.onCredentialSucceeded = { [weak self] in self?.notePathCredentialSucceeded() }
        portal.onCredentialRejected = { [weak self] in self?.noteAutoLoginRejected() }
        portal.onDuoReached = { [weak self] in self?.noteDegreeDuoReached() }
        portal.onDuoLeft = { [weak self] in self?.noteDegreeDuoLeft() }
        portal.onInteractiveChanged = { [weak self] shown in self?.noteDegreeInteractive(shown) }
        portal.onTokenObtained = { [weak self] date in
            UserDefaults.lhf.set(date.timeIntervalSince1970, forKey: Self.pathTokenObtainedAtKey)
        }
        portal.onTokenLost = { [weak self] in
            self?.pathLastKeepAlive = nil
            UserDefaults.lhf.removeObject(forKey: Self.pathTokenObtainedAtKey)
        }
    }

    private func signInToPath(force: Bool, userInitiated: Bool) async -> PathPortal.SignIn {
        // Once one sign-in in the chat's ask ended without a session, no
        // second one starts in the same ask (one Duo push per ask at most).
        if degreeAskActive && degreeAskSignInFailed { return .throttled }
        // Hard rule: once the PennKey has been typed in this ask, a later
        // sign-in in the same ask runs as an AUTOMATIC attempt. Its own spacing
        // (ten minutes since the last typing) keeps it from typing again, and
        // with no trust it ends at the form instead of waiting. An attempt that
        // finds a live token (the common case after an approved push) still
        // succeeds, because the token check comes before any fill.
        let userInitiated = userInitiated && !(degreeAskActive && degreeAskSubmitted)
        // Whether Duo remembers this phone decides if an automatic attempt may
        // type the PennKey; read the jar now so a fresh launch is not "no trust".
        if !userInitiated { await refreshDuoRememberSummary() }
        bindDegreePortal()
        let portal = degreePortal
        degreeSignInsAwaiting += 1
        let result = await portal.ensureSignedIn(force: force, userInitiated: userInitiated)
        degreeSignInsAwaiting -= 1
        degreeDuoWaiting = false
        if let from = degreeStatusBeforeDuo {
            degreeStatusBeforeDuo = nil
            if degreeStatus == .waitingForDuo || degreeStatus == .finishSigningIn { degreeStatus = from }
        }
        lastPathEndedByStudent = portal.lastEndedByStudent
        lastPathSignIn = result
        if result == .serviceDown {
            pathServiceDownUntil = Date().addingTimeInterval(Self.pathServiceDownPause)
        }
        lastPathFillSkip = portal.lastFillSkip
        if degreeAskActive, result != .ready, result != .throttled { degreeAskSignInFailed = true }
        // A sheet the student closed is not a push nobody approved.
        if portal.lastEndedByStudent, result == .needsDuo { return .timedOut }
        return result
    }

    /// The portal handed its popup to the student (or took it back): the
    /// degree screens present the sheet from this, and the status reads
    /// "finish signing in" instead of the Duo line while it is up.
    private func noteDegreeInteractive(_ shown: Bool) {
        guard degreeSignInsAwaiting > 0 || !shown else { return }
        if shown {
            if degreeStatus != .finishSigningIn, degreeStatusBeforeDuo == nil {
                degreeStatusBeforeDuo = degreeStatus
            }
            degreeStatus = .finishSigningIn
        }
        degreeInteractiveSignIn = shown
    }

    #if canImport(WebKit)
    /// The popup's web view while the student finishes the sign-in by hand.
    var degreeInteractiveWebView: WKWebView? { degreePortal.interactiveWebView }
    #endif

    /// The student closed the sign-in sheet.
    func cancelDegreeInteractiveSignIn() {
        degreePortal.cancelInteractive()
    }

    /// How long the sign-in must sit on Duo's page before the screen says a
    /// push is waiting. Read off a phone on 2026-11-27: with a remembered
    /// device Duo hands the sign-in back in a second or two and sends no push,
    /// and "approve the duo push on this phone" then named something the
    /// student could not do. The silent Canvas sign-in waits four seconds for
    /// the same reason.
    nonisolated static let degreeDuoLineDelay: TimeInterval = 4

    /// The portal reached Duo. If it is still there a few seconds on, the
    /// status says so (restored after the sign-in call returns) and the phone
    /// buzzes; a remembered device is back before that and shows nothing.
    private func noteDegreeDuoReached() {
        // Only while a sign-in call is awaiting: a late Duo message after the
        // call returned would leave "approve the duo push" with nobody to
        // restore it.
        guard degreeSignInsAwaiting > 0, !degreeDuoWaiting else { return }
        degreeDuoWaiting = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(AppState.degreeDuoLineDelay * 1_000_000_000))
            guard let self, self.degreeDuoWaiting, self.degreeSignInsAwaiting > 0 else { return }
            if self.degreeStatus != .waitingForDuo, self.degreeStatus != .finishSigningIn,
               self.degreeStatusBeforeDuo == nil {
                self.degreeStatusBeforeDuo = self.degreeStatus
                self.degreeStatus = .waitingForDuo
            }
            // An attempt still on Duo buzzes, an automatic one most of all:
            // that is the push the student did not start and must not miss.
            #if os(iOS)
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            #endif
        }
    }

    /// Duo handed the sign-in back to Penn: whatever the wait is now, it is
    /// not a push, so the Duo line comes down.
    private func noteDegreeDuoLeft() {
        degreeDuoWaiting = false
        guard degreeStatus == .waitingForDuo, let from = degreeStatusBeforeDuo else { return }
        degreeStatusBeforeDuo = nil
        degreeStatus = from
    }

    /// Keeps Path@Penn's session warm without showing anything (2026-12-12):
    /// a keepalive ping, a warm sign-in when there is no kept token, or a
    /// renewal before the token's day is up (`PathSessionKeeping`). Called from
    /// the foreground pass only; never from a background wake. It talks to the
    /// portal directly and never through `signInToPath`, so it cannot set
    /// `degreeStatus`, the Duo line or the sheet. A sign-in here is always
    /// AUTOMATIC: the portal types the PennKey only under live Duo trust.
    func keepPathSessionIfDue(now: Date = Date()) {
        guard FeatureFlags.degreeProgress, !isUsingFixtureData,
              canvasInstallation.id == CanvasInstallation.penn.id,
              isCanvasConnected, degreeIsForeground,
              pathKeepTask == nil, degreeRefreshTask == nil,
              degreeSignInsAwaiting == 0, !degreePortal.isAttemptInFlight
        else { return }
        pathKeepTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.pathKeepTask = nil }
            if !self.hasRefreshedDuoSummary { await self.refreshDuoRememberSummary() }
            guard !Task.isCancelled else { return }
            let budget = self.pathCredentialBudget()
            let obtained = (UserDefaults.lhf.object(forKey: Self.pathTokenObtainedAtKey) as? Double)
                .map { Date(timeIntervalSince1970: $0) }
            let action = PathSessionKeeping.action(
                now: now,
                tokenObtainedAt: obtained,
                lastKeepAlive: self.pathLastKeepAlive,
                lastWarmAttempt: self.pathLastWarmAttempt,
                duoTrustLive: budget.duoTrustLive,
                autoLoginUsable: budget.autoLoginEnabled && !budget.passwordRejected,
                serviceDownUntil: self.pathServiceDownUntil)
            guard action != .none else { return }
            self.bindDegreePortal()
            let portal = self.degreePortal
            switch action {
            case .none:
                return
            case .keepAlive:
                self.pathLastKeepAlive = now
                if await portal.keepAlive() == "no-token" {
                    portal.invalidateSession()
                    self.pathLastWarmAttempt = now
                    await self.warmSignIn()
                }
            case .signIn:
                self.pathLastWarmAttempt = now
                await self.warmSignIn()
            case .renew:
                self.pathLastWarmAttempt = now
                portal.invalidateSession()
                await self.warmSignIn()
            }
        }
    }

    private func warmSignIn() async {
        let result = await degreePortal.ensureSignedIn(force: false, userInitiated: false)
        if result == .serviceDown {
            pathServiceDownUntil = Date().addingTimeInterval(Self.pathServiceDownPause)
        }
        if result == .ready { pathLastKeepAlive = Date() }
    }

    private var degreeIsForeground: Bool {
        #if os(iOS)
        if SharedDefaults.isTestRunner { return true }
        return UIApplication.shared.applicationState == .active
        #else
        return true
        #endif
    }

    // MARK: Launch and clear

    /// Loads the saved snapshot (or the sample, in fixture mode). Cheap and
    /// network-free, so it is safe at launch.
    func loadDegreeSnapshotAtLaunch() {
        guard FeatureFlags.degreeProgress else { return }
        degreeShowsOverall = UserDefaults.lhf.bool(forKey: Self.degreeOverallKey)
        if isUsingFixtureData {
            degree = SampleData.degreeSnapshot()
            degreeStatus = .read(Date())
            return
        }
        guard canvasInstallation.id == CanvasInstallation.penn.id else { return }
        var snapshot = degreeStore.load()
        if let saved = UserDefaults.lhf.string(forKey: Self.degreeSelectedKey), !saved.isEmpty {
            snapshot.selectedDegreeID = saved
        }
        degree = snapshot
        if let current = snapshot.current {
            degreeStatus = .read(current.fetchedAt)
        }
    }

    /// Everything this feature keeps, gone: the file, the in-memory snapshot,
    /// the status, the choice of degree and the WebView. Called on a Canvas
    /// disconnect, because the audit was read through that login.
    func clearDegreeData() {
        // A read in flight cannot be stopped mid-await, only told its work no
        // longer counts: every write below the awaits checks this number.
        degreeGeneration += 1
        degreeRefreshTask?.cancel()
        degreeRefreshTask = nil
        degreePortal.reset()
        degreeStore.clear()
        // The plan is degree data too: disconnecting Canvas deletes everything
        // this feature kept, the student's sample course load included, and the
        // loaded flag resets so the next sign-in starts from an empty plan.
        degreePlanStore.clear()
        degreeConversationStore.clear()
        degreeSandboxStore.clear()
        degreeSandboxPlans = []
        degreeSandboxLoaded = false
        degreePeekAudits = [:]
        degreeAdvisorMessages = []
        DegreeGoalStore.clear(UserDefaults.lhf)
        degreeGoalTerm = nil
        degreePlan = .empty
        degreeAdvisorPendingPrompt = nil
        degreePlanLoaded = false
        clearCourseReviews()
        // A reconnect must send the registration again.
        registrationSections = [:]
        registrationDefaults.removeObject(forKey: Self.registrationSentFingerprintKey)
        registrationDefaults.removeObject(forKey: Self.registrationSentAtKey)
        degree = .empty
        degreeStatus = .idle
        UserDefaults.lhf.removeObject(forKey: Self.pathTokenObtainedAtKey)
        pathLastKeepAlive = nil
        pathLastWarmAttempt = nil
        pathServiceDownUntil = nil
        pathKeepTask?.cancel()
        pathKeepTask = nil
        UserDefaults.lhf.removeObject(forKey: "degreeRecentWhatIfsV1")
        UserDefaults.lhf.removeObject(forKey: Self.degreeSelectedKey)
        degreeShowsOverall = false
        degreeEnsureAttemptedAt = nil
        UserDefaults.lhf.removeObject(forKey: Self.degreeOverallKey)
        #if DEBUG
        DebugDegreeLog.clear()
        #endif
    }

    // MARK: Reads

    /// Reads the current audit when the rule says to (or when forced).
    /// `userInitiated` is true only for the student's own tap or pull; it is
    /// what lets the portal type the PennKey. Never derived from `force`:
    /// the combined view forces a read by itself.
    func refreshDegreeAudit(force: Bool = false, userInitiated: Bool = false) async {
        if isUsingFixtureData {
            guard FeatureFlags.degreeProgress else { return }
            degree = SampleData.degreeSnapshot()
            degreeStatus = .read(Date())
            return
        }
        let readAt: Date? = {
            if case let .read(date) = degreeStatus { return date }
            return degree.current?.fetchedAt
        }()
        guard Self.shouldRefreshDegree(
            isPenn: canvasInstallation.id == CanvasInstallation.penn.id,
            flag: FeatureFlags.degreeProgress,
            fixture: false,
            isForeground: degreeIsForeground,
            stale: Self.degreeIsStale(readAt: readAt, now: Date()),
            force: force
        ) else { return }

        if let running = degreeRefreshTask {
            await running.value
            // A student's tap that joined an AUTOMATIC read which stopped at
            // Penn's form gets one read of its own. No loop.
            guard userInitiated, degreeStatus == .needsPathSignIn else { return }
            if degreeRefreshTask == running { degreeRefreshTask = nil }
            if degreeRefreshTask != nil { return }
        }
        let task = Task { await self.performDegreeRefresh(force: force, userInitiated: userInitiated) }
        degreeRefreshTask = task
        await task.value
        // Only the task this call started, and only if it is still the stored
        // one: `clearDegreeData` or a newer read may have replaced it, and
        // clearing theirs would let a second read start beside it.
        if degreeRefreshTask == task { degreeRefreshTask = nil }
    }

    private func performDegreeRefresh(force: Bool, userInitiated: Bool) async {
        let generation = degreeGeneration
        let now = Date()
        let previous = degreeStatus
        degreeStatus = .reading
        let portal = degreePortal

        // At most one retry per refresh (`shouldRetryAfterInvalidate`): a page
        // can keep an in-memory token for a session Penn has already ended, and
        // then every read fails forever unless the page is loaded again.
        var retried = false
        var readAudit: DegreeAudit?
        while readAudit == nil {
            let signIn = await signInToPath(force: force, userInitiated: userInitiated)
            guard generation == degreeGeneration else { return }
            if let stop = Self.degreeStatus(for: signIn, previous: previous) {
                degreeStatus = stop
                return
            }

            let found = await portal.degrees()
            guard generation == degreeGeneration else { return }
            guard !found.isEmpty else {
                if Self.shouldRetryAfterInvalidate(readFailed: true, alreadyRetried: retried) {
                    retried = true
                    portal.invalidateSession()
                    continue
                }
                degreeStatus = .failed(Self.degreeFailedLine)
                return
            }
            // A saved choice the record no longer lists (a dropped degree), or
            // a record whose list changed at all, falls back to the first one
            // (`degreeSelection`).
            let previousIDs = degree.degrees.map(\.id)
            let selectedBefore = degree.selectedDegreeID
            degree.degrees = found
            let chosen = Self.degreeSelection(
                previous: previousIDs, found: found.map(\.id), saved: selectedBefore)
            if let chosen, let selectedBefore, chosen != selectedBefore {
                // The list changed and the choice fell back: move the snapshot
                // with it, so `current` never shows one degree's audit under
                // another degree's chip.
                degree = degree.selecting(chosen, from: selectedBefore)
            } else {
                degree.selectedDegreeID = chosen
            }
            degree = degree.pruningShelves(keeping: found.map(\.id), selected: degree.selectedDegreeID)
            if let id = degree.selectedDegreeID {
                UserDefaults.lhf.set(id, forKey: Self.degreeSelectedKey)
            }
            guard let selected = selectedStudentDegree else {
                degreeStatus = .failed(Self.degreeFailedLine)
                return
            }

            let result = await portal.auditData(degreeInfo: selected.raw)
            guard generation == degreeGeneration else { return }
            if let data = result.data,
               let decoded = try? PathAuditDecoder.decode(
                data, fallbackGoals: selected.goals, isWhatIf: false, now: now) {
                readAudit = decoded
            } else if Self.shouldRetryAfterInvalidate(readFailed: true, alreadyRetried: retried) {
                retried = true
                portal.invalidateSession()
            } else {
                degreeStatus = .failed(Self.degreeFailedLine)
                return
            }
        }
        guard let finished = readAudit else { return }
        degree.current = finished
        persistDegree()
        degreeStatus = .read(now)

        // The student's other degrees, for the combined view. Each is read the
        // same way as the selected one and filed on its shelf, only when it has
        // no audit, its audit is stale, or the read was forced. A failure is
        // ignored: the old shelf stays, and it is never a failed status,
        // because the degree on screen read fine. The selected degree never
        // gets a shelf (its audit is `current`).
        let selectedID = selectedStudentDegree?.id
        for other in degree.degrees where other.id != selectedID {
            let shelf = degree.shelved[other.id]
            guard force || shelf?.audit == nil
                || Self.degreeIsStale(readAt: shelf?.audit?.fetchedAt, now: now) else { continue }
            let otherResult = await portal.auditData(degreeInfo: other.raw)
            guard generation == degreeGeneration else { return }
            guard other.id != selectedStudentDegree?.id else { continue }
            if let data = otherResult.data,
               let decoded = try? PathAuditDecoder.decode(
                data, fallbackGoals: other.goals, isWhatIf: false, now: now) {
                degree.shelved[other.id] = DegreeShelf(
                    audit: decoded, whatIfs: degree.shelved[other.id]?.whatIfs ?? [])
                persistDegree()
            }
        }

        // Which semester each course belongs to, for the semester table. The
        // audit does not say, so it is a second read of the record. A failed
        // read keeps the last map: an empty table for a network blip would be
        // worse than a slightly stale one, and the map only ever grows by a
        // term at a time.
        let terms = await portal.history()
        guard generation == degreeGeneration else { return }
        if let terms {
            let map = terms.timeline()
            if !map.isEmpty, map != degree.history {
                degree.history = map
                persistDegree()
            }
            // The section references stay in memory and go to the server in a
            // task of their own, so nothing here waits on the network.
            registrationSections = terms.sections
            let sections = terms.sections
            let registrationGeneration = degreeGeneration
            Task { @MainActor [weak self] in
                await self?.registrationUploadPass(
                    sections: sections, now: Date(), generation: registrationGeneration)
            }
        }

        // Penn's code-to-name maps are fetched once; a failure only means
        // codes show as themselves.
        if degree.dictionaries == nil {
            let maps = await portal.dictionaries()
            guard generation == degreeGeneration else { return }
            if let maps {
                degree.dictionaries = maps
                persistDegree()
            }
        }
    }

    /// The student chose another of their own degrees. The old degree's audit
    /// and what-ifs go on the snapshot's shelf and the new degree's come off
    /// it, so a degree read before shows at once and Penn is asked only when
    /// there is nothing shelved or the read is stale. Throwing the audit away
    /// here, as this used to, made every chip tap a blank screen and a
    /// 30-second sign-in and read of an audit that had not changed.
    func selectDegree(_ id: String, userInitiated: Bool = false) async {
        guard id != selectedStudentDegree?.id else { return }
        if isUsingFixtureData {
            // The demo has no network; the sample holds an audit for each of
            // its two degrees, so the chip moves through the snapshot's shelf
            // like a real switch. Nothing is saved.
            guard degree.degrees.contains(where: { $0.id == id }) else { return }
            degree = degree.selecting(id, from: selectedStudentDegree?.id)
            return
        }
        guard degreeFeatureAvailable else { return }
        // A read already in flight is auditing the old degree: tell it its
        // work no longer counts, wait for it to wind down, and only then start
        // the real one. Skipping the wait would make `refreshDegreeAudit`
        // join the old task and return having audited the wrong degree.
        degreeGeneration += 1
        let oldID = selectedStudentDegree?.id
        degree = degree.selecting(id, from: oldID)
        if let current = degree.current {
            degreeStatus = .read(current.fetchedAt)
        } else {
            degreeStatus = .idle
        }
        UserDefaults.lhf.set(id, forKey: Self.degreeSelectedKey)
        persistDegree()
        if let running = degreeRefreshTask {
            await running.value
            if degreeRefreshTask == running { degreeRefreshTask = nil }
        }
        // Forced only when nothing is shelved for this degree; otherwise the
        // ordinary staleness rule decides.
        await refreshDegreeAudit(force: degree.current == nil, userInitiated: userInitiated)
    }

    // MARK: What if

    /// Penn's program catalogue (code and title). Cached in the snapshot: it
    /// is about a thousand public rows and never personal.
    func loadDegreePrograms() async -> [PathProgramListing] {
        if isUsingFixtureData { return SampleData.degreeSnapshot().programs }
        guard degreeFeatureAvailable else { return [] }
        if !degree.programs.isEmpty { return degree.programs }
        let generation = degreeGeneration
        // An automatic caller (the sheet opening), not a tap: it never types
        // the PennKey without Duo trust, which is why `userInitiated` is false.
        // `force` skips only the 60-second attempt throttle. A throttle is
        // never a failure and says nothing; the list is simply not there yet.
        let signIn = await signInToPath(force: true, userInitiated: false)
        guard generation == degreeGeneration else { return [] }
        if signIn == .throttled { return [] }
        if let stop = Self.degreeStatus(for: signIn, previous: degreeStatus) {
            degreeStatus = stop
            return []
        }
        let list = await degreePortal.programs()
        guard generation == degreeGeneration else { return [] }
        guard !list.isEmpty else {
            degreeStatus = .failed(Self.degreeFailedLine)
            return []
        }
        degree.programs = list
        persistDegree()
        return list
    }

    /// The changes the page would allow for one catalogue entry, as plans the
    /// screen can offer. Empty when the entry could not be read.
    func degreeWhatIfPlans(for programCode: String) async -> [PathWhatIfPlan] {
        if isUsingFixtureData { return Self.fixtureWhatIfPlans(for: programCode) }
        guard degreeFeatureAvailable else { return [] }
        let generation = degreeGeneration
        let signIn = await signInToPath(force: true, userInitiated: true)
        guard generation == degreeGeneration, signIn == .ready else { return [] }
        guard let info = await degreePortal.programInfo(code: programCode) else { return [] }
        guard generation == degreeGeneration else { return [] }
        return PathWhatIf.plans(for: info, current: degree.degrees)
    }

    /// "What if I switched or added a program": audits the plan's description
    /// and files the result, most recent first, at most eight. A failure leaves
    /// the current audit alone and says the failure words.
    func runWhatIf(_ plan: PathWhatIfPlan) async {
        guard degreeFeatureAvailable else { return }
        if isUsingFixtureData {
            runFixtureWhatIf(plan)
            return
        }
        let generation = degreeGeneration
        let now = Date()
        let previous = degreeStatus
        degreeStatus = .reading
        // One retry after a page reload, like the refresh (see there).
        var retried = false
        var whatIfAudit: DegreeAudit?
        while whatIfAudit == nil {
            let signIn = await signInToPath(force: true, userInitiated: true)
            guard generation == degreeGeneration else { return }
            if signIn == .throttled {
                // Never a failure: nothing was asked.
                degreeStatus = Self.degreeStatusAfterWhatIf(current: degreeStatus, previous: previous)
                return
            }
            if let stop = Self.degreeStatus(for: signIn, previous: previous) {
                degreeStatus = stop
                return
            }
            let result = await degreePortal.auditData(degreeInfo: plan.degreeInfo)
            guard generation == degreeGeneration else { return }
            if let data = result.data,
               let audit = try? PathAuditDecoder.decode(
                data, fallbackGoals: plan.goals, isWhatIf: true, now: now) {
                whatIfAudit = audit
            } else if Self.shouldRetryAfterInvalidate(readFailed: true, alreadyRetried: retried) {
                retried = true
                degreePortal.invalidateSession()
            } else {
                degreeStatus = .failed(Self.degreeFailedLine)
                return
            }
        }
        guard let decoded = whatIfAudit else { return }
        // The decoder takes `goals` from the reply's own `degreeInfo`, which
        // may not reflect an added minor, and the screen keys a what-if by the
        // goals the student asked for. So the audit is rebuilt under the
        // plan's goals; every other field is Penn's, copied as decoded.
        let audit = DegreeAudit(
            goals: plan.goals, isWhatIf: true, percentComplete: decoded.percentComplete,
            degreeLabel: decoded.degreeLabel, catalogYearLabel: decoded.catalogYearLabel,
            blocks: decoded.blocks, courses: decoded.courses, fetchedAt: decoded.fetchedAt)
        degree.whatIfs.removeAll { $0.goals == audit.goals }
        degree.whatIfs.insert(audit, at: 0)
        if degree.whatIfs.count > Self.maxWhatIfs {
            degree.whatIfs.removeLast(degree.whatIfs.count - Self.maxWhatIfs)
        }
        recordOptionScore(for: plan, audit: audit, at: now)
        persistDegree()
        degreeStatus = Self.degreeStatusAfterWhatIf(current: degreeStatus, previous: previous)
    }

    /// Keeps the small result of a what-if (how far along, how many rules
    /// open) under the selected degree and the program, so options can be
    /// compared after the full audit has left the recent list. Nothing is
    /// recorded when no degree is selected, or for a change that is not a
    /// switch.
    private func recordOptionScore(for plan: PathWhatIfPlan, audit: DegreeAudit, at date: Date) {
        // Only a switch is "this program instead of mine". An "add major" run
        // from the sheet carries the same program code and audits something
        // else (both majors), and would put the wrong number on the chip.
        guard plan.change == .newProgram else { return }
        guard let degreeID = selectedStudentDegree?.id else { return }
        let summary = DegreeWhatIf.summarize(current: degree.current, target: audit)
        degree.optionScores[DegreeOptions.scoreKey(degreeID: degreeID, programCode: plan.programCode)] =
            DegreeOptionScore(
                fraction: DegreeProgressMath.ring(for: audit).fraction,
                open: summary.open,
                readAt: date,
                goals: audit.goals)
    }

    /// Runs the what-if for one catalogue row of the student's own degree
    /// (a sibling concentration or major): the row's `new-program` plan by the
    /// page's rule, then the same run as the what-if sheet. True when the
    /// result is filed first in the recent list.
    func runDegreeOption(_ listing: PathProgramListing) async -> Bool {
        let plans = await degreeWhatIfPlans(for: listing.code)
        guard let plan = plans.first(where: { $0.change == .newProgram }) else {
            if !isUsingFixtureData { degreeStatus = .failed(Self.degreeFailedLine) }
            return false
        }
        await runWhatIf(plan)
        return degree.whatIfs.first?.goals == plan.goals
    }

    /// The catalogue classified against the student's degrees, for the what-if
    /// search. The labels are the same chip titles `degreeAudits` shows, in the
    /// record's order, so a row reads "instead of computer science" in the
    /// words the rest of the screen already uses; the colleges map turns a
    /// degree's college code into the name the search matches on.
    func degreeProgramEntries(_ programs: [PathProgramListing]) -> [DegreeProgramEntry] {
        let degrees = degree.degrees
        let labels = DegreeGoals.chipTitles(for: degrees.map { $0.goals }, descriptions: degreeDescriptions)
        return DegreeProgramSearch.entries(
            programs: programs, degrees: degrees, labels: labels,
            colleges: degree.dictionaries?.colleges ?? [:])
    }

    /// Runs a one-tap entry. An entry that belongs to another of the student's
    /// degrees selects that degree first, so the result is filed (and its
    /// score kept) under the degree it is an option of; running it under the
    /// selected degree instead would put a Wharton concentration's percent on
    /// the engineering degree's chip.
    func runDegreeEntry(_ entry: DegreeProgramEntry) async -> Bool {
        if let id = entry.degreeID, id != selectedStudentDegree?.id {
            await selectDegree(id, userInitiated: true)
        }
        return await runDegreeOption(entry.listing)
    }

    // MARK: Fixtures

    /// The demo's plans: no portal, so one invented switch for any entry and
    /// one invented minor for a code ending "-MIN".
    private static func fixtureWhatIfPlans(for programCode: String) -> [PathWhatIfPlan] {
        let base = SampleData.degreeSnapshot().degrees.first
        let stem = programCode.split(separator: "-").first.map(String.init) ?? programCode
        var plans: [PathWhatIfPlan] = []
        let switchInfo: [String: String] = [
            "degc": "BSE", "levl": "UG", "coll": "EU", "major": stem, "program": "EU_BSE",
        ]
        plans.append(PathWhatIfPlan(
            change: .newProgram, programCode: programCode, degreeInfo: switchInfo,
            goals: StudentDegree(raw: switchInfo).goals))
        if programCode.uppercased().hasSuffix("-MIN") {
            var minorInfo = base?.raw ?? switchInfo
            minorInfo["minor"] = stem
            plans.append(PathWhatIfPlan(
                change: .addMinor, programCode: programCode, degreeInfo: minorInfo,
                goals: StudentDegree(raw: minorInfo).goals))
        }
        return plans
    }

    /// The demo's "run": no network, so a what-if the sample already holds for
    /// these goals moves to the front, and otherwise a copy of the first
    /// sample what-if is filed under the plan's goals, so the button visibly
    /// does something. Never saved: the demo must not write its sample to disk.
    private func runFixtureWhatIf(_ plan: PathWhatIfPlan) {
        guard FeatureFlags.degreeProgress else { return }
        let goals = plan.goals
        var snapshot = degree.current == nil ? SampleData.degreeSnapshot() : degree
        if let index = snapshot.whatIfs.firstIndex(where: { $0.goals == goals }) {
            let match = snapshot.whatIfs.remove(at: index)
            snapshot.whatIfs.insert(match, at: 0)
        } else if let template = snapshot.whatIfs.first ?? snapshot.current {
            let copy = DegreeAudit(
                goals: goals, isWhatIf: true, percentComplete: template.percentComplete,
                degreeLabel: template.degreeLabel, catalogYearLabel: template.catalogYearLabel,
                blocks: template.blocks, courses: template.courses, fetchedAt: Date()
            )
            snapshot.whatIfs.insert(copy, at: 0)
            if snapshot.whatIfs.count > Self.maxWhatIfs {
                snapshot.whatIfs.removeLast(snapshot.whatIfs.count - Self.maxWhatIfs)
            }
        }
        degree = snapshot
        if let filed = degree.whatIfs.first(where: { $0.goals == goals }) {
            recordOptionScore(for: plan, audit: filed, at: Date())
        }
    }

    // MARK: Plan

    /// Loads the student's sample course load once per `AppState`: the sample
    /// plan in fixture mode (in memory, never touching disk), the saved file
    /// otherwise, then makes sure there is a first semester to add to.
    func loadDegreePlanIfNeeded(now: Date = Date()) {
        guard !degreePlanLoaded else { return }
        degreePlanLoaded = true
        let loaded = isUsingFixtureData ? SampleData.degreePlan(now: now) : degreePlanStore.load()
        degreePlan = DegreePlanMath.ensuringFirstTerm(loaded, now: now)
    }

    func addPlannedCourse(code: String, title: String?, credits: Double, to termCode: String) {
        let course = PlannedCourse(code: DegreePlanMath.normalizedCode(code), title: title, credits: credits)
        commitDegreePlan(DegreePlanMath.adding(course, to: termCode, in: degreePlan))
    }

    /// Makes sure the plan has a column for `termCode`, so an add to it can
    /// land (`DegreePlanMath.adding` refuses a semester the plan lacks).
    func ensureDegreePlanTerm(_ termCode: String) {
        commitDegreePlan(DegreePlanMath.ensuringTerm(termCode, in: degreePlan))
    }

    func removePlannedCourse(code: String, from termCode: String) {
        commitDegreePlan(DegreePlanMath.removing(courseCode: code, from: termCode, in: degreePlan))
    }

    /// A drag of a planned course onto another semester, or onto another
    /// planned course (it lands before that one). The rules, including every
    /// refusal, are `DegreePlanMath.moving`.
    func movePlannedCourse(code: String, to termCode: String, before anchorCode: String?) {
        commitDegreePlan(DegreePlanMath.moving(
            courseCode: code, to: termCode, before: anchorCode, in: degreePlan))
    }

    func addPlanTerm(now: Date = Date()) {
        commitDegreePlan(DegreePlanMath.withTermAdded(degreePlan, now: now))
    }

    func removeLastPlanTermIfEmpty() {
        commitDegreePlan(DegreePlanMath.removingLastTermIfEmpty(degreePlan))
    }

    /// Assigns the new plan and saves it, except for the demo's sample, which
    /// must never be written to disk. A failed save costs only the next
    /// launch's copy; the in-memory plan is still right, so it is not an error
    /// the student sees.
    func commitDegreePlan(_ plan: DegreePlan) {
        guard plan != degreePlan else { return }
        degreePlan = plan
        guard !isUsingFixtureData else { return }
        try? degreePlanStore.save(plan)
    }

    /// The projection every ring, block bar and planned count is drawn from:
    /// the plan laid against the audit, adjusted by what the planner said its
    /// schedule fills for this degree, when that claim applies to the audit
    /// being drawn (`DegreePlanCoverage.applicable`). One place, so no screen
    /// applies the claim differently from another.
    func degreeProjection(degreeID: String, audit: DegreeAudit) -> DegreeProjection {
        let plain = DegreeProjection.make(plan: degreePlan, audit: audit)
        let coverage = DegreePlanCoverage.applicable(
            for: degreeID, audit: audit, summary: degreePlan.summary)
        return plain.adjusted(by: coverage, audit: audit)
    }

    /// The ring's granted and best cases for one drawn audit, or nil when the
    /// planner sent no target data that applies to it (the caller then keeps
    /// the single "with plan" figure). `base` is the ring's done fraction.
    func degreeRingCases(degreeID: String, audit: DegreeAudit, base: Double) -> DegreeRingCases? {
        let coverage = DegreePlanCoverage.applicable(
            for: degreeID, audit: audit, summary: degreePlan.summary)
        return DegreeRingCases.make(coverage: coverage, base: base)
    }

    /// Records (or, with nil, clears) the student's advisor's answer to one
    /// question and saves it with the plan, the way every other plan edit is
    /// saved. Nothing is sent: the answers travel only inside the next plan
    /// request. A question the plan does not list is ignored.
    func setDegreeAdvisorAnswer(_ answer: DegreeAdvisorAnswer?, for id: String) {
        guard let notes = degreePlan.advisor, notes.questions.contains(where: { $0.id == id }) else { return }
        var plan = degreePlan
        plan.advisor = notes.setting(answer, for: id)
        commitDegreePlan(plan)
    }

    // MARK: Plumbing

    /// Drops a tried major from the Sandbox: Penn's kept what-if audit for
    /// those goals, wherever it is filed. Only the kept copy goes; asking for
    /// that major again reads Penn again.
    func forgetTriedMajor(goals: DegreeGoals) {
        degree.whatIfs.removeAll { $0.goals == goals }
        for key in degree.shelved.keys {
            degree.shelved[key]?.whatIfs.removeAll { $0.goals == goals }
        }
        persistDegree()
    }

    /// Puts back what `forgetTriedMajor` removed, each audit near where it
    /// sat. An audit for the same goals that arrived meanwhile wins.
    func restoreTriedMajor(_ slots: [DegreeSandboxUndo.TriedSlot]) {
        for slot in slots.sorted(by: { $0.index < $1.index }) {
            if let key = slot.shelf {
                guard var shelf = degree.shelved[key],
                      !shelf.whatIfs.contains(where: { $0.goals == slot.audit.goals }) else { continue }
                shelf.whatIfs.insert(slot.audit, at: min(slot.index, shelf.whatIfs.count))
                degree.shelved[key] = shelf
            } else if !degree.whatIfs.contains(where: { $0.goals == slot.audit.goals }) {
                degree.whatIfs.insert(slot.audit, at: min(slot.index, degree.whatIfs.count))
            }
        }
        persistDegree()
    }

    /// Runs a what-if for a look and hands back its audit without filing it:
    /// the kept list is put back as it was, so nothing new shows in the
    /// Sandbox and no older tried major is pushed off the end of the list.
    /// A major the student had already tried stays tried, refreshed.
    func peekWhatIf(_ plan: PathWhatIfPlan) async -> DegreeAudit? {
        let before = degree.whatIfs
        await runWhatIf(plan)
        guard let audit = degree.whatIfs.first(where: { $0.goals == plan.goals }) else { return nil }
        if !before.contains(where: { $0.goals == plan.goals }) {
            degree.whatIfs = before
            persistDegree()
        }
        degreePeekAudits[plan.goals] = audit
        return audit
    }

    private func persistDegree() {
        // A failed save costs only the next launch's cache; the in-memory
        // snapshot is still right, so it is not an error the student sees.
        try? degreeStore.save(degree)
    }
}
