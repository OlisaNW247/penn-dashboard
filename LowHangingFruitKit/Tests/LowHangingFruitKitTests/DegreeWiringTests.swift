import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

@Suite("Degree progress: when a read runs")
struct DegreeRefreshRuleTests {
    @Test("the rule needs Penn, the flag, no fixtures, the foreground, and stale or forced")
    func truthTable() {
        func rule(
            penn: Bool = true, flag: Bool = true, fixture: Bool = false,
            foreground: Bool = true, stale: Bool = true, force: Bool = false
        ) -> Bool {
            AppState.shouldRefreshDegree(
                isPenn: penn, flag: flag, fixture: fixture,
                isForeground: foreground, stale: stale, force: force
            )
        }
        #expect(rule())
        #expect(rule(stale: false, force: true))
        #expect(!rule(stale: false))
        #expect(!rule(penn: false))
        #expect(!rule(flag: false))
        #expect(!rule(fixture: true))
        #expect(!rule(foreground: false))
        #expect(!rule(penn: false, force: true))
        #expect(!rule(foreground: false, force: true))
    }

    @Test("a read is stale after seven days, and when there never was one")
    func staleness() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(AppState.degreeIsStale(readAt: nil, now: now))
        #expect(!AppState.degreeIsStale(readAt: now.addingTimeInterval(-6 * 24 * 3600), now: now))
        #expect(AppState.degreeIsStale(readAt: now.addingTimeInterval(-7 * 24 * 3600), now: now))
    }
}

@Suite("Degree progress: status words")
struct DegreeStatusLineTests {
    @Test("each status says exactly its words")
    func words() {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 15))!
        let earlierToday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 9, hour: 6))!
        let yesterday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 22))!
        let nov7 = calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 12))!

        #expect(DegreeStatus.idle.line(now: now) == nil)
        #expect(DegreeStatus.reading.line(now: now) == "reading path@penn…")
        #expect(DegreeStatus.waitingForDuo.line(now: now) == "approve the duo push on this phone")
        #expect(DegreeStatus.needsCanvasSignIn.line(now: now) == "sign in to canvas")
        #expect(DegreeStatus.failed("couldn't read path@penn · retry").line(now: now) == "couldn't read path@penn · retry")
        #expect(DegreeStatus.read(earlierToday).line(now: now) == "read today")
        #expect(DegreeStatus.read(yesterday).line(now: now) == "read yesterday")
        #expect(DegreeStatus.read(nov7).line(now: now) == "read nov 7")
    }

    @Test("the failure line is the spec's words")
    func failureWords() {
        #expect(AppState.degreeFailedLine == "couldn't read path@penn · retry")
    }
}

@Suite("Degree progress: what a sign-in outcome says")
struct DegreeSignInStatusTests {
    @Test("a stop at the form maps to the tap-to-sign-in status")
    func needsStudent() {
        #expect(AppState.degreeStatus(for: .needsStudentSignIn, previous: .idle) == .needsPathSignIn)
        #expect(DegreeStatus.needsPathSignIn.line(now: Date()) == "tap to sign in to path@penn")
    }

    @Test("each outcome maps to its status, and a throttle keeps what was showing")
    func mapping() {
        let kept = DegreeStatus.read(Date(timeIntervalSince1970: 1_800_000_000))
        #expect(AppState.degreeStatus(for: .ready, previous: kept) == nil)
        #expect(AppState.degreeStatus(for: .needsDuo, previous: kept) == .waitingForDuo)
        #expect(AppState.degreeStatus(for: .noCanvasSession, previous: kept) == .needsCanvasSignIn)
        #expect(AppState.degreeStatus(for: .blocked, previous: kept) == .failed(AppState.degreeFailedLine))
        #expect(AppState.degreeStatus(for: .timedOut, previous: kept) == .failed(AppState.degreeFailedLine))
        #expect(AppState.degreeStatus(for: .throttled, previous: kept) == kept)
        // A throttle must never leave "reading" standing with nothing reading.
        #expect(AppState.degreeStatus(for: .throttled, previous: .reading) == .idle)
    }
}

@Suite("Degree progress: the portal's source")
struct PathPortalSourceTests {
    private func portalSource() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/PathPortal.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("the popup is allowed, answered with the configuration WebKit passed, and scripts run in the page world")
    func popupContract() throws {
        let source = try portalSource()
        #expect(source.contains("javaScriptCanOpenWindowsAutomatically"))
        #expect(source.contains("createWebViewWith"))
        // The child is built from the passed-in configuration, and the only
        // fresh configuration in the file is the main WebView's.
        #expect(source.contains("WKWebView(frame: .zero, configuration: configuration)"))
        #expect(source.components(separatedBy: "WKWebViewConfiguration()").count == 2)
        #expect(source.contains("in: .page"))
        #expect(source.contains("PathPage.authHost"))
    }

    @Test("a page call has a deadline and resumes its continuation exactly once")
    func scriptDeadline() throws {
        let source = try portalSource()
        #expect(source.contains("timeout: TimeInterval"))
        #expect(source.contains("scriptTimeout"))
        #expect(source.contains("auditTimeout"))
        #expect(source.contains("PathOneShot"))
        #expect(source.contains("box.finish(nil)"))
        // The audit is the one slow script.
        #expect(source.contains("timeout: Self.auditTimeout"))
    }

    @Test("no log line carries text the page supplied")
    func logsAreFixed() throws {
        let source = try portalSource()
        for line in source.components(separatedBy: "\n") where line.contains("log(\"") {
            #expect(!line.contains("\\(message"), "a log line interpolates the page's message: \(line)")
            #expect(!line.contains("\\(text"), "a log line interpolates page text: \(line)")
        }
        for fixed in ["audit: page error", "audit: no blocks", "degrees: empty", "script timed out: "] {
            #expect(source.contains(fixed), "missing log line \(fixed)")
        }
        #expect(!source.contains("audit error:"))
    }

    @Test("the credential fill consults the renewer's budget and stamps its records")
    func sharesTheBudget() throws {
        let source = try portalSource()
        #expect(source.contains("mayFillCredential"))
        #expect(source.contains("CanvasSessionRenewer.failedSubmissionSpacing"))
        #expect(source.contains("CanvasSessionRenewer.foregroundCredentialSpacing"))
        #expect(source.contains("credentialBudget"))
        #expect(source.contains("onCredentialSubmitted"))
        #expect(source.contains("onCredentialFailed"))
        #expect(source.contains("onCredentialRejected"))
        // The renewer's own bounce rule, not a private one.
        #expect(source.contains("PennKeyLoginForm.errorTextIndicatesBadCredential"))
        // The old per-tap reset of the only limit is gone.
        #expect(!source.contains("lastAttemptStartedAt"))
        #expect(source.contains("lastAttemptEndedAt"))
    }

    @Test("a second caller joins the attempt in flight, and a dead page is reloaded")
    func joinsAndReloads() throws {
        let source = try portalSource()
        #expect(source.contains("Task<SignIn, Never>"))
        // Was "return await running.value": a student's ask that joins an
        // automatic attempt which stopped at the form now keeps the joined
        // answer in a local first (`joined`), then may start its own.
        #expect(source.contains("let joined = await running.value"))
        #expect(source.contains("return joined"))
        #expect(!source.contains("isEnsuring"))
        #expect(source.contains("func invalidateSession"))
        #expect(source.contains("webViewWebContentProcessDidTerminate"))
        #expect(source.contains("needsReload"))
    }

    @Test("the token and the student's id never appear in the portal")
    func nothingPersonal() throws {
        let source = try portalSource()
        #expect(!source.contains("\"sam.auth.token\""))
        #expect(!source.contains("\"idProof\""))
        #expect(!source.contains("evaluateJavaScript(\"sam"))
        // Not even named in a comment: the readiness script is the only door.
        #expect(!source.contains("sam.auth.token"))
        #expect(!source.contains("idProof"))
    }
}

@Suite("Degree progress: the portal's budget and retry rules")
struct PathPortalBudgetRuleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func may(
        submitted: TimeInterval? = nil, failed: TimeInterval? = nil,
        rejected: Bool = false, enabled: Bool = true,
        user: Bool = false, trust: Bool = true
    ) -> Bool {
        PathPortal.mayFillCredential(
            now: now,
            lastSubmission: submitted.map { now.addingTimeInterval(-$0) },
            lastFailedSubmission: failed.map { now.addingTimeInterval(-$0) },
            passwordRejected: rejected,
            autoLoginEnabled: enabled,
            userInitiated: user,
            duoTrustLive: trust
        )
    }

    @Test("a fill needs auto-login on and no rejection")
    func latches() {
        #expect(may())
        #expect(!may(rejected: true))
        #expect(!may(enabled: false))
        #expect(!may(rejected: true, enabled: false))
    }

    @Test("a fill waits ten minutes after the last submission, by either spender")
    func foregroundSpacing() {
        let spacing = CanvasSessionRenewer.foregroundCredentialSpacing
        #expect(spacing == 10 * 60)
        #expect(!may(submitted: 0))
        #expect(!may(submitted: spacing - 1))
        #expect(may(submitted: spacing))
        #expect(may(submitted: spacing + 1))
    }

    @Test("a fill waits an hour after a submission that did not end signed in")
    func failedSpacing() {
        let spacing = CanvasSessionRenewer.failedSubmissionSpacing
        #expect(spacing == 60 * 60)
        #expect(!may(submitted: 20 * 60, failed: spacing - 1))
        #expect(may(submitted: 20 * 60, failed: spacing))
        // The shorter wait alone still binds when the failure is old.
        #expect(!may(submitted: 5 * 60, failed: spacing + 600))
    }

    // Before 2026-11-26 this pinned parity for every automatic call. It now
    // pins parity only while Duo trust is live; with no trust an automatic
    // attempt never fills (the first assertion in the loop).
    @MainActor
    @Test("the portal's automatic rule agrees with the renewer's foreground rule while Duo trust is live, and never fills without it")
    func agreesWithRenewer() {
        let offsets: [TimeInterval?] = [nil, 0, 599, 600, 3599, 3600, 7200]
        for submitted in offsets {
            for failed in offsets {
                #expect(!may(submitted: submitted, failed: failed, trust: false))
                let portal = may(submitted: submitted, failed: failed, trust: true)
                let renewer = CanvasSessionRenewer.credentialSubmissionAllowed(
                    lastSubmissionAt: submitted.map { now.addingTimeInterval(-$0) },
                    now: now,
                    isBackground: false,
                    lastFailedSubmissionAt: failed.map { now.addingTimeInterval(-$0) })
                #expect(portal == renewer)
            }
        }
    }

    @Test("a read that failed after sign-in is retried once, never twice")
    func retryRule() {
        #expect(AppState.shouldRetryAfterInvalidate(readFailed: true, alreadyRetried: false))
        #expect(!AppState.shouldRetryAfterInvalidate(readFailed: true, alreadyRetried: true))
        #expect(!AppState.shouldRetryAfterInvalidate(readFailed: false, alreadyRetried: false))
        #expect(!AppState.shouldRetryAfterInvalidate(readFailed: false, alreadyRetried: true))
    }

    @Test("the saved degree stands while the record's list does; a changed list opens on the first")
    func selectionRule() {
        #expect(AppState.degreeSelection(previous: [], found: ["a", "b"], saved: nil) == "a")
        #expect(AppState.degreeSelection(previous: [], found: ["a", "b"], saved: "b") == "b")
        #expect(AppState.degreeSelection(previous: ["a", "b"], found: ["b", "a"], saved: "b") == "b")
        // Dropped from the record: the first one.
        #expect(AppState.degreeSelection(previous: ["a", "b"], found: ["a"], saved: "b") == "a")
        // Still listed, but the list changed (the stale-chips build): the first one.
        #expect(AppState.degreeSelection(previous: ["x", "y", "a", "b"], found: ["a", "b"], saved: "b") == "a")
        #expect(AppState.degreeSelection(previous: ["a"], found: [], saved: "a") == nil)
    }

    @Test("a what-if restores the old status only while its own reading still stands")
    func whatIfStatus() {
        let before = DegreeStatus.read(now)
        let later = DegreeStatus.read(now.addingTimeInterval(60))
        #expect(AppState.degreeStatusAfterWhatIf(current: .reading, previous: before) == before)
        // Another read finished and wrote its own status: leave it.
        #expect(AppState.degreeStatusAfterWhatIf(current: later, previous: before) == later)
        #expect(AppState.degreeStatusAfterWhatIf(current: .failed("x"), previous: before) == .failed("x"))
        // The other read owns "reading"; a what-if must not end it.
        #expect(AppState.degreeStatusAfterWhatIf(current: .reading, previous: .reading) == .reading)
    }
}

@MainActor
@Suite("Degree progress: wired to AppState")
struct DegreeAppStateTests {
    private func makeState() throws -> AppState {
        let suite = "DegreeAppStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = try AssignmentStore(inMemory: true)
        let state = AppState(assignmentStore: store, dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(false)
        return state
    }

    @Test("fixture mode shows the sample audit and never touches the portal", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureMode() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        await state.refreshDegreeAudit(force: true)
        #expect(state.degree.current != nil)
        #expect(!state.degree.degrees.isEmpty)
        if case .read = state.degreeStatus {} else {
            Issue.record("expected a read status, got \(state.degreeStatus)")
        }
        let programs = await state.loadDegreePrograms()
        #expect(programs.count >= 8)
        let plans = await state.degreeWhatIfPlans(for: "MATH-MIN")
        #expect(plans.map(\.change) == [.newProgram, .addMinor])
        let switchOnly = await state.degreeWhatIfPlans(for: "CMPE-BSE")
        #expect(switchOnly.map(\.change) == [.newProgram])
        if let plan = plans.last { await state.runWhatIf(plan) }
        #expect(state.degreeStatus != .reading)
    }

    @Test("in fixture mode a what-if run files a copy under the plan's goals", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureWhatIfRuns() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        await state.refreshDegreeAudit(force: true)
        let goals = DegreeGoals(school: "UG", college: "EU", program: "EU_BSE", degree: "BSE", minors: ["STAT"])
        let plan = PathWhatIfPlan(
            change: .addMinor, programCode: "STAT-MIN",
            degreeInfo: ["degc": "BSE", "minor": "STAT"], goals: goals)
        await state.runWhatIf(plan)
        #expect(state.degree.whatIfs.first?.goals == goals)
        #expect(state.degree.whatIfs.first?.isWhatIf == true)
        #expect(state.degree.whatIfs.count <= 8)
    }

    @Test("in fixture mode running an option files a what-if and records its score", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureOptionRuns() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        await state.refreshDegreeAudit(force: true)
        let listing = try #require(state.degreeOptionListings.first { $0.code == "CMPE-BSE" })
        let ok = await state.runDegreeOption(listing)
        #expect(ok)
        #expect(state.degree.whatIfs.first?.isWhatIf == true)
        let id = try #require(state.selectedStudentDegree?.id)
        let score = try #require(state.degree.optionScores[DegreeOptions.scoreKey(degreeID: id, programCode: "CMPE-BSE")])
        #expect(score.fraction >= 0 && score.fraction <= 1)
        // The student's own program is not an option.
        #expect(!state.degreeOptionListings.contains { $0.code == "CSCI-BSE" })
    }

    // Rewritten 2026-12-09: the what-if is "Try Another Major", a hub button
    // that pushes its own page, which hosts the search.
    @Test("the what-if is the Sandbox page's browse tab, not a tab or a menu item")
    func whatIfFromMenu() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let folder = url.appendingPathComponent("Sources/LowHangingFruitUI")
        let source = try String(contentsOf: folder.appendingPathComponent("DegreeProgressView.swift"), encoding: .utf8)
        #expect(source.contains("case .sandbox: DegreeSandboxPage()"))
        let page = try String(contentsOf: folder.appendingPathComponent("DegreeSandboxPage.swift"), encoding: .utf8)
        #expect(page.contains("DegreeWhatIfSearch(onRan:"))
        #expect(DegreeHubRoute.sandbox.title == "Sandbox")
    }

    @Test("in fixture mode the advisor answers with the demo line, no changes and no edit", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureAdvisor() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        #expect(state.degreeAdvisorAvailable)
        state.loadDegreePlanIfNeeded()
        let before = state.degreePlan
        let reply = await state.askDegreeAdvisor(question: "what is left?", turns: [], audits: state.degreeAudits)
        #expect(!reply.failed)
        #expect(reply.changes.isEmpty)
        #expect(reply.planBefore == nil)
        #expect(reply.audits == nil)
        #expect(reply.notice == nil)
        #expect(reply.answer == "this is the demo. connect canvas at penn to ask about your own audit.")
        #expect(state.degreePlan == before)
    }

    @Test("undoing an advisor edit puts the earlier plan back", .enabled(if: FeatureFlags.degreeProgress))
    func advisorUndo() throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        state.loadDegreePlanIfNeeded()
        let before = state.degreePlan
        let term = try #require(before.terms.first?.termCode)
        state.addPlannedCourse(code: "ZZZZ 9999", title: nil, credits: 1, to: term)
        #expect(state.degreePlan != before)
        state.undoDegreeAdvisor(to: before)
        #expect(state.degreePlan == before)
    }

    @Test("the degree screen offers the advisor only when it is available")
    func advisorWiringSource() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let path = url.appendingPathComponent("Sources/LowHangingFruitUI/DegreeHubPage.swift")
        let source = try String(contentsOf: path, encoding: .utf8)
        // The conversation is the lower half of the degree tab since
        // 2026-12-11 (a page of its own, "Ask", before); its composer waits
        // for the advisor.
        #expect(source.contains("DegreeConversationView("))
        let conversation = try String(
            contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/DegreeConversationView.swift"),
            encoding: .utf8)
        #expect(conversation.contains("degreeAdvisorAvailable"))
    }

    @Test("the advisor's source reads the what-if once and cannot loop")
    func advisorWhatIfSource() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let path = url.appendingPathComponent("Sources/LowHangingFruitUI/AppState+DegreeAdvisor.swift")
        let source = try String(contentsOf: path, encoding: .utf8)
        #expect(source.contains("runDegreeEntry("))
        #expect(source.contains("programs: []"))
        #expect(source.contains("lastDegreeAdvisorModelV1"))
    }

    @Test("a what-if replaces the audit of its degree, appends when absent, and leaves the rest")
    func advisorAuditSwap() {
        func audit(_ percent: Double) -> DegreeAudit {
            DegreeAudit(goals: DegreeGoals(), isWhatIf: false, percentComplete: percent, degreeLabel: nil,
                        catalogYearLabel: nil, blocks: [], courses: [],
                        fetchedAt: Date(timeIntervalSince1970: 0))
        }
        let a = DegreeLabeledAudit(degreeID: "a", label: "cs", audit: audit(10))
        let b = DegreeLabeledAudit(degreeID: "b", label: "wharton", audit: audit(20))
        let whatIf = audit(55)
        let swapped = AppState.degreeAdvisorAudits([a, b], replacing: "b", with: whatIf, name: "finance")
        #expect(swapped.count == 2)
        #expect(swapped[0] == a)
        #expect(swapped[1].degreeID == "b")
        #expect(swapped[1].label == "finance (what if, not declared)")
        #expect(swapped[1].audit == whatIf)
        let appended = AppState.degreeAdvisorAudits([a], replacing: "z", with: whatIf, name: "finance")
        #expect(appended.count == 2)
        #expect(appended[0] == a)
        #expect(appended[1].degreeID == "z")
    }

    @Test("each backend failure has its own line")
    func advisorFailureLines() {
        #expect(AppState.degreeAdvisorFailureLine(BackendError.quotaExceeded(resetAt: nil)) == "that's today's limit. try again tomorrow.")
        #expect(AppState.degreeAdvisorFailureLine(BackendError.http(426)) == "update smooth to use this.")
        #expect(AppState.degreeAdvisorFailureLine(BackendError.http(502)) == "couldn't reach smooth.")
        #expect(AppState.degreeAdvisorFailureLine(BackendError.transport) == "that took too long. try again.")
        #expect(AppState.degreeAdvisorFailureLine(BackendError.unauthorized) == "couldn't reach smooth.")
        #expect(AppState.degreeAdvisorFailureLine(BackendError.decoding) == "couldn't reach smooth.")
        #expect(AppState.degreeAdvisorFailureLine(BackendError.notConfigured) == "couldn't reach smooth.")
    }

    @Test("in fixture mode the catalogue is classified against both sample degrees", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureProgramEntries() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        await state.refreshDegreeAudit(force: true)
        let programs = await state.loadDegreePrograms()
        let entries = state.degreeProgramEntries(programs)
        let first = try #require(state.degree.degrees.first)
        let second = try #require(state.degree.degrees.first { $0.id != first.id })
        let major = try #require(entries.first { $0.listing.code == "CMPE-BSE" })
        #expect(major.kind == .major)
        #expect(major.isSibling)
        #expect(major.degreeID == first.id)
        let concentration = try #require(entries.first { $0.listing.code == "FNCS-BS" })
        #expect(concentration.kind == .concentration)
        #expect(concentration.isSibling)
        #expect(concentration.degreeID == second.id)
        let minor = try #require(entries.first { $0.listing.code == "MATH-MIN" })
        #expect(minor.kind == .minor)
    }

    @Test("in fixture mode running another degree's entry selects that degree and files its score there", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureEntryRuns() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        await state.refreshDegreeAudit(force: true)
        let programs = await state.loadDegreePrograms()
        let entries = state.degreeProgramEntries(programs)
        let first = try #require(state.selectedStudentDegree)
        let second = try #require(state.degree.degrees.first { $0.id != first.id })
        let entry = try #require(entries.first { $0.listing.code == "FNCS-BS" })
        let ok = await state.runDegreeEntry(entry)
        #expect(ok)
        #expect(state.selectedStudentDegree?.id == second.id)
        #expect(state.degree.optionScores[DegreeOptions.scoreKey(degreeID: second.id, programCode: "FNCS-BS")] != nil)
    }

    @Test("in fixture mode selecting a degree moves the choice and shows that degree's own sample audit", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureSelectDegree() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        await state.refreshDegreeAudit(force: true)
        let first = try #require(state.selectedStudentDegree)
        let second = try #require(state.degree.degrees.first { $0.id != first.id })
        let firstAudit = try #require(state.degree.current)
        // Compared as whole audits, not by goals: the sample audits' goals are
        // written by hand and do not repeat the record entries' codes.
        let secondAudit = try #require(state.degree.shelved[second.id]?.audit)
        #expect(firstAudit != secondAudit)
        await state.selectDegree(second.id)
        #expect(state.selectedStudentDegree?.id == second.id)
        // The second degree's own audit is current, the first went on the shelf.
        #expect(state.degree.current == secondAudit)
        #expect(state.degree.shelved[first.id]?.audit == firstAudit)
        #expect(state.degree.shelved[second.id] == nil)
        // Unchanged is a no-op, and an unknown id changes nothing.
        await state.selectDegree(second.id)
        await state.selectDegree("no such degree")
        #expect(state.selectedStudentDegree?.id == second.id)
        #expect(state.degree.current == secondAudit)
        // And back again restores the first.
        await state.selectDegree(first.id)
        #expect(state.degree.current == firstAudit)
        #expect(state.degree.shelved[second.id]?.audit != nil)
    }

    @Test("fixture mode is a dual-degree student: two labeled audits with distinct labels", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureDegreeAudits() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        state.loadDegreeSnapshotAtLaunch()
        #expect(state.degreeHasSeveral)
        let audits = state.degreeAudits
        #expect(audits.count == 2)
        #expect(audits.allSatisfy { !$0.label.isEmpty })
        #expect(Set(audits.map(\.label)).count == 2)
        #expect(!DegreeOverall.sharedCourses(audits).isEmpty)
        // Still two after the chip moves.
        let other = try #require(state.degree.degrees.first { $0.id != state.selectedStudentDegree?.id })
        await state.selectDegree(other.id)
        #expect(state.degreeAudits.map(\.degreeID) == audits.map(\.degreeID))
    }

    @Test("the overall scope persists, clears with the degree data, and needs more than one degree")
    func overallScope() throws {
        let key = "degreeOverallScopeV1"
        let saved = UserDefaults.lhf.object(forKey: key)
        // clearDegreeData also removes the selected-degree key and the recent list.
        let otherKeys = ["degreeSelectedIDV1", "degreeRecentWhatIfsV1"]
        let savedOthers = otherKeys.map { UserDefaults.lhf.object(forKey: $0) }
        defer {
            if let saved { UserDefaults.lhf.set(saved, forKey: key) } else { UserDefaults.lhf.removeObject(forKey: key) }
            for (name, value) in zip(otherKeys, savedOthers) {
                if let value { UserDefaults.lhf.set(value, forKey: name) } else { UserDefaults.lhf.removeObject(forKey: name) }
            }
        }
        let state = try makeState()
        state.setDegreeShowsOverall(true)
        #expect(state.degreeShowsOverall)
        #expect(UserDefaults.lhf.bool(forKey: key))
        // One degree (or none): the flag is set but the scope is not active.
        #expect(!state.degreeOverallActive)
        let one = StudentDegree(raw: ["degc": "BSE", "coll": "EU", "levl": "UG", "program": "EU_BSE", "major": "CSCI"])
        let two = StudentDegree(raw: ["degc": "BS", "coll": "WU", "levl": "UG", "program": "WU_BS", "major": "UNDL"])
        state.degree = DegreeSnapshot(degrees: [one])
        #expect(!state.degreeOverallActive)
        state.degree = DegreeSnapshot(degrees: [one, two])
        #expect(state.degreeOverallActive)
        state.clearDegreeData()
        #expect(!state.degreeShowsOverall)
        #expect(UserDefaults.lhf.object(forKey: key) == nil)
    }

    @Test("a snapshot with no degree list but a current audit is one unlabeled entry")
    func degreeAuditsWithoutList() throws {
        let state = try makeState()
        let audit = DegreeAudit(goals: DegreeGoals(), isWhatIf: false, percentComplete: nil, degreeLabel: nil,
                                catalogYearLabel: nil, blocks: [], courses: [],
                                fetchedAt: Date(timeIntervalSince1970: 0))
        state.degree = DegreeSnapshot(current: audit)
        #expect(state.degreeAudits == [DegreeLabeledAudit(degreeID: "current", label: "", audit: audit)])
        #expect(!state.degreeHasSeveral)
        state.degree = .empty
        #expect(state.degreeAudits.isEmpty)
    }

    @Test("selectDegree shelves and restores through the snapshot and no longer clears the audit")
    func selectDegreeSource() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let path = url.appendingPathComponent("Sources/LowHangingFruitUI/AppState+Degree.swift")
        let source = try String(contentsOf: path, encoding: .utf8)
        let start = try #require(source.range(of: "func selectDegree("))
        let body = String(source[start.lowerBound...].prefix(2500))
        let end = body.range(of: "// MARK: What if")?.lowerBound ?? body.endIndex
        let function = String(body[..<end])
        #expect(!function.contains("degree.current = nil"))
        #expect(!function.contains("degree.whatIfs = []"))
        #expect(function.contains("selecting("))
    }

    @Test("the selected degree falls back to the first, and descriptions come from the dictionaries")
    func selectionAndDescriptions() throws {
        let state = try makeState()
        #expect(state.selectedStudentDegree == nil)
        #expect(state.degreeDescriptions.isEmpty)
        let one = StudentDegree(raw: ["degc": "BSE", "coll": "EU", "major": "CSCI"])
        let two = StudentDegree(raw: ["degc": "BS", "coll": "WU", "major": "UNDL"])
        state.degree = DegreeSnapshot(
            degrees: [one, two], selectedDegreeID: nil,
            dictionaries: PathDictionaries(majors: ["CSCI": "Computer Science"]))
        #expect(state.selectedStudentDegree == one)
        #expect(state.degreeDescriptions["CSCI"] == "Computer Science")
        state.degree.selectedDegreeID = two.id
        #expect(state.selectedStudentDegree == two)
        state.degree.selectedDegreeID = "gone"
        #expect(state.selectedStudentDegree == one)
    }

    @Test("clearing leaves an empty snapshot, an idle status, an empty file and no saved choice")
    func clearing() throws {
        let state = try makeState()
        let key = "degreeSelectedIDV1"
        let saved = UserDefaults.lhf.object(forKey: key)
        defer {
            if let saved { UserDefaults.lhf.set(saved, forKey: key) } else { UserDefaults.lhf.removeObject(forKey: key) }
        }
        let snapshot = SampleData.degreeSnapshot()
        state.degree = snapshot
        state.degreeStatus = .failed(AppState.degreeFailedLine)
        UserDefaults.lhf.set("some|id", forKey: key)
        try state.degreeStore.save(snapshot)
        state.clearDegreeData()
        #expect(state.degree == .empty)
        #expect(state.degreeStatus == .idle)
        #expect(state.degreeStore.load() == .empty)
        #expect(UserDefaults.lhf.string(forKey: key) == nil)
    }

    @Test("a snapshot with the new fields survives a round trip through the store")
    func snapshotRoundTrip() throws {
        let state = try makeState()
        // A whole-second `now`: the store writes dates as ISO 8601, which
        // drops the fraction, so a snapshot stamped with `Date()` comes back
        // a few hundred milliseconds different and unequal. That is the
        // fixture's doing, not a loss in the store.
        let snapshot = SampleData.degreeSnapshot(now: Date(timeIntervalSince1970: 1_800_000_000))
        try state.degreeStore.save(snapshot)
        #expect(state.degreeStore.load() == snapshot)
        #expect(!snapshot.degrees.isEmpty)
        #expect(snapshot.selectedDegreeID == snapshot.degrees.first?.id)
        #expect(!snapshot.programs.isEmpty)
        #expect(snapshot.dictionaries != nil)
    }

    @Test("an old-format snapshot with a catalog key and none of the new keys still decodes")
    func oldFormatDecodes() throws {
        let old = #"{"whatIfs":[],"catalog":{"majors":[{"key":"CIS","description":"cs"}]},"lastShape":["x"]}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let snapshot = try decoder.decode(DegreeSnapshot.self, from: Data(old.utf8))
        #expect(snapshot.current == nil)
        #expect(snapshot.degrees.isEmpty)
        #expect(snapshot.selectedDegreeID == nil)
        #expect(snapshot.programs.isEmpty)
        #expect(snapshot.dictionaries == nil)
        #expect(snapshot.lastShape == ["x"])
    }

    @Test("in fixture mode the plan loads the sample, and adding then removing a course round-trips in memory")
    func fixturePlan() throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        state.loadDegreePlanIfNeeded()
        #expect(!state.degreePlan.terms.isEmpty)
        #expect(state.degreePlan.terms.contains { !$0.courses.isEmpty })
        let before = state.degreePlan
        let termCode = try #require(before.terms.last?.termCode)
        state.addPlannedCourse(code: "cis5550", title: nil, credits: 1, to: termCode)
        #expect(state.degreePlan.terms.last?.courses.contains { $0.code == "CIS 5550" } == true)
        state.removePlannedCourse(code: "CIS 5550", from: termCode)
        #expect(state.degreePlan == before)
        // Fixture mode never writes the sample to disk.
        #expect(state.degreePlanStore.load() == .empty)
    }

    @Test("in fixture mode the projection of the sample plan is a bounded gain", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureProjection() async throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        await state.refreshDegreeAudit(force: true)
        state.loadDegreePlanIfNeeded()
        let projection = DegreeProjection.make(plan: state.degreePlan, audit: state.degree.current)
        let gain = projection.ringGain(base: 0.5)
        #expect(gain >= 0 && gain <= 0.5)
    }

    @Test("fixture mode carries a term history for the timeline", .enabled(if: FeatureFlags.degreeProgress))
    func fixtureHistory() throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        state.loadDegreeSnapshotAtLaunch()
        #expect(!state.degree.history.isEmpty)
        #expect(state.degree.history.count >= 4)
        // No course is both in the history and in the sample plan.
        let held = Set(state.degree.history.values.flatMap { $0 }.map { DegreePlanMath.normalizedCode($0) })
        let plan = SampleData.degreePlan()
        for term in plan.terms {
            for course in term.courses { #expect(!held.contains(DegreePlanMath.normalizedCode(course.code))) }
        }
    }

    @Test("a planned course moves between the fixture plan's two terms, in memory")
    func fixtureMove() throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        state.loadDegreePlanIfNeeded()
        let first = try #require(state.degreePlan.terms.first)
        let last = try #require(state.degreePlan.terms.last)
        #expect(first.termCode != last.termCode)
        let course = try #require(first.courses.first)
        state.movePlannedCourse(code: course.code, to: last.termCode, before: nil)
        #expect(state.degreePlan.terms.first?.courses.contains { $0.code == course.code } == false)
        #expect(state.degreePlan.terms.last?.courses.last?.code == course.code)
        state.movePlannedCourse(code: course.code, to: first.termCode, before: first.courses.dropFirst().first?.code)
        #expect(state.degreePlan.terms.first?.courses.map(\.code) == first.courses.map(\.code))
        #expect(state.degreePlanStore.load() == .empty)
    }

    // Rewritten 2026-12-09: the sideways table and the plan view that hosted
    // it were deleted (unreachable since 2026-11-27); "Plan Classes" opens a
    // semester's sheet from the road.
    @Test("plan classes opens a semester sheet; the old table is gone")
    func tableIsShared() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI")
        let page = try String(contentsOf: root.appendingPathComponent("DegreePlanClassesPage.swift"), encoding: .utf8)
        let plan = try String(contentsOf: root.appendingPathComponent("DegreePlanView.swift"), encoding: .utf8)
        #expect(page.contains("DegreeSemesterSheet(termCode:"))
        #expect(!plan.contains("DegreeSemesterTable("))
        #expect(!plan.contains("struct DegreePlanView"))
    }

    @Test("clearing the degree data clears the plan and lets it load again")
    func clearingPlan() throws {
        let state = try makeState()
        state.loadDegreePlanIfNeeded()
        let termCode = try #require(state.degreePlan.terms.first?.termCode)
        state.addPlannedCourse(code: "CIS 5550", title: nil, credits: 1, to: termCode)
        #expect(state.degreePlanStore.load().terms.first?.courses.count == 1)
        state.clearDegreeData()
        #expect(state.degreePlan == .empty)
        #expect(state.degreePlanStore.load() == .empty)
        state.loadDegreePlanIfNeeded()
        #expect(state.degreePlan.terms.count == 1)
        #expect(state.degreePlan.terms.first?.courses.isEmpty == true)
    }

    /// The kill switch, seen from outside (it went off on 2026-11-12). With it
    /// off the row has nothing to show and a forced read does nothing, even
    /// with the sample data in hand, and the five fixture tests above are
    /// skipped because the sample audit they inspect is never loaded. This
    /// one skips itself when the switch goes back on, so flipping the flag
    /// needs no test edited.
    @Test("with the kill switch off there is no degree row and no read",
          .enabled(if: !FeatureFlags.degreeProgress))
    func killSwitchOff() async throws {
        let state = try makeState()
        #expect(!state.degreeFeatureAvailable)
        state.forceFixtureDataForTesting(true)
        #expect(!state.degreeFeatureAvailable)
        state.loadDegreeSnapshotAtLaunch()
        await state.refreshDegreeAudit(force: true)
        #expect(state.degree.current == nil)
        #expect(state.degree.whatIfs.isEmpty)
    }

    @Test("the feature is available on Penn, and with fixtures, when the flag is on")
    func availability() throws {
        let state = try makeState()
        #expect(state.degreeFeatureAvailable == (FeatureFlags.degreeProgress
            && state.canvasInstallation.id == CanvasInstallation.penn.id))
        state.forceFixtureDataForTesting(true)
        #expect(state.degreeFeatureAvailable == FeatureFlags.degreeProgress)
    }

    @Test("only a dropped connection or a server error is retried")
    func advisorRetryRule() {
        #expect(AppState.degreeAdvisorShouldRetry(BackendError.transport))
        #expect(AppState.degreeAdvisorShouldRetry(BackendError.http(502)))
        #expect(AppState.degreeAdvisorShouldRetry(BackendError.http(500)))
        #expect(!AppState.degreeAdvisorShouldRetry(BackendError.http(426)))
        #expect(!AppState.degreeAdvisorShouldRetry(BackendError.http(400)))
        #expect(!AppState.degreeAdvisorShouldRetry(BackendError.quotaExceeded(resetAt: nil)))
        #expect(!AppState.degreeAdvisorShouldRetry(BackendError.unauthorized))
    }

    @Test("the continuation question names dropped codes")
    func advisorContinuationText() {
        #expect(AppState.degreeAdvisorContinuation(dropped: []) == "continue the plan: fill what STILL NEEDED lists.")
        #expect(AppState.degreeAdvisorContinuation(dropped: ["A 1", "B 2"])
                == "continue the plan: fill what STILL NEEDED lists. these codes are not in penn's catalogue: A 1, B 2.")
    }

    @Test("the advisor's source continues the plan in at most three rounds and retries once")
    func advisorRoundsSource() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let root = url.appendingPathComponent("Sources/LowHangingFruitUI")
        let state = try String(contentsOf: root.appendingPathComponent("AppState+DegreeAdvisor.swift"), encoding: .utf8)
        #expect(state.contains("continue the plan: fill what STILL NEEDED lists."))
        #expect(state.contains("degreeAdvisorMaxRounds = 3"))
        #expect(state.contains("round < Self.degreeAdvisorMaxRounds"))
        #expect(state.contains("filling what's left…"))
        #expect(state.contains("still working…"))
        let client = try String(contentsOf: root.appendingPathComponent("BackendClient.swift"), encoding: .utf8)
        #expect(client.contains("degreeAdvisorTimeout: TimeInterval = 150"))
        #expect(client.contains("timeout: Self.degreeAdvisorTimeout"))
        #expect(client.contains("request.timeoutInterval = timeout"))
    }
}
