import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

private func uiSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

@Suite("Course reviews: the portal")
struct PCRPortalRuleTests {
    @Test("the site's own pages outside the login routes are where the session is asked about")
    func readable() {
        #expect(PCRPortal.isReadable(URL(string: "https://penncoursereview.com/")))
        #expect(PCRPortal.isReadable(URL(string: "https://penncoursereview.com/about")))
        #expect(!PCRPortal.isReadable(URL(string: "https://penncoursereview.com/accounts/callback/?code=x")))
        #expect(!PCRPortal.isReadable(URL(string: "https://penncoursereview.com/accounts/login/?next=/")))
        #expect(!PCRPortal.isReadable(URL(string: "https://platform.pennlabs.org/accounts/authorize/")))
        #expect(!PCRPortal.isReadable(URL(string: "https://evil.example/penncoursereview.com/")))
        #expect(!PCRPortal.isReadable(nil))
        #expect(PCRPortal.isPlatform(URL(string: "https://platform.pennlabs.org/accounts/authorize/")))
        #expect(!PCRPortal.isPlatform(URL(string: "https://penncoursereview.com/")))
    }

    @Test("the status comes out of the script's answer and nothing else does")
    func status() {
        #expect(PCRPortal.status(from: "{\"status\":200}") == 200)
        #expect(PCRPortal.status(from: "{\"status\":403}") == 403)
        #expect(PCRPortal.status(from: "{\"status\":\"200\"}") == nil)
        #expect(PCRPortal.status(from: "nope") == nil)
    }

    @Test("hosts are classified for the budget rule: Penn's sign-in, Penn Labs, the site")
    func hostKinds() {
        #expect(PCRPortal.hostKind(of: URL(string: "https://penncoursereview.com/")) == .site)
        #expect(PCRPortal.hostKind(of: URL(string: "https://platform.pennlabs.org/accounts/authorize/")) == .platform)
        #expect(PCRPortal.hostKind(of: URL(string: "https://penncoursereview.com/accounts/login/")) == .other)
        #expect(PCRPortal.hostKind(of: nil) == .other)
    }

    @Test("a run reads at most fifteen codes and waits eight seconds on an unknown Penn Labs page")
    func limits() {
        #expect(PCRPortal.maxCodes == 15)
        #expect(PCRPortal.consentWait == 8)
        #expect(PCRPortal.signInWait == 60)
        #expect(PCRPortal.signInWaitAfterDuo == 120)
    }

    @Test("the portal types the PennKey only under the shared fill rule and never clicks the Penn Labs page")
    func sourcePins() throws {
        let source = try uiSource("PCRPortal.swift")
        #expect(source.contains("PathPortal.mayFillCredential("))
        #expect(source.contains("PathPortal.CredentialBudget"))
        #expect(source.contains("PennKeyLoginForm.fillAndSubmitScript"))
        #expect(source.contains("onCredentialSubmitted?(Date())"))
        #expect(source.contains("onCredentialFailed?("))
        // Nothing on platform.pennlabs.org is ever clicked or submitted.
        #expect(!source.contains(".click()"))
        #expect(!source.contains(".submit()"))
        #expect(!source.contains("querySelector"))
        // Only the page scripts of `PCRScripts` run in the page.
        #expect(source.contains("PCRScripts.signedIn"))
        #expect(source.contains("PCRScripts.courses"))
        #expect(source.contains("PCRResultDecoder.decodeCourses"))
        // Same data store as Canvas, so Penn's session and Duo trust carry over.
        #expect(source.contains("LoginDataStores.canvas"))
        #expect(source.contains("LoginUserAgent.mobileSafari"))
        // The Canvas Student app never takes a hop.
        #expect(source.contains("AppLinkGuard.needsAppLinkGuard("))
        // No popup is accepted: no UI delegate is installed.
        #expect(!source.contains("uiDelegate = self"))
        // The shared failed budget is judged by the pure rule; a stall on Penn
        // Labs' page or a script failure never counts, a reset never counts.
        #expect(source.contains("CourseReviewFreshness.credentialStanding("))
        let conclude = try #require(source.range(of: "private func conclude("))
        #expect(String(source[conclude.lowerBound...].prefix(400)).contains("guard !Task.isCancelled"))
        let resetAt = try #require(source.range(of: "func reset() {"))
        #expect(!String(source[resetAt.lowerBound...].prefix(250)).contains("onCredentialFailed"))
        // A student's own fetch waits for a run in flight, never joins it.
        #expect(source.contains("if !userInitiated { return await running.value }"))
        // Per-attempt ownership: teardown touches only the attempt's own view.
        #expect(source.contains("teardown(view: view, delegate: ownDelegate, content: ownContent)"))
        #expect(source.contains("if webView === view { webView = nil }"))
        // Duo's buttons only in the student's own attempt.
        let build = try #require(source.range(of: "private func makeWebView()"))
        let tail = String(source[build.lowerBound...])
        #expect(tail.contains("if attemptUserInitiated {"))
        // Log lines carry the prefix and no address.
        #expect(!source.contains("absoluteString)\")"))
    }
}

@MainActor
@Suite("Course reviews: wired to AppState")
struct CourseReviewsAppStateTests {
    private func makeState() throws -> AppState {
        let suite = "CourseReviewsAppStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = try AssignmentStore(inMemory: true)
        let state = AppState(assignmentStore: store, dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(false)
        return state
    }

    @Test("codes are normalised, kept in order, deduplicated and capped")
    func codes() {
        let out = AppState.courseReviewCodes(from: ["CIS 1200", "cis1200", "MATH 1410", "not a code", "CIS-1200"])
        #expect(out == ["CIS-1200", "MATH-1410"])
        let many = (1000..<1300).map { "CIS \($0)" }
        #expect(AppState.courseReviewCodes(from: many).count == AppState.courseReviewMaxAsked)
    }

    @Test("never available in preview or demo mode")
    func notInFixtures() throws {
        let state = try makeState()
        state.forceFixtureDataForTesting(true)
        #expect(!state.courseReviewsAvailable)
        #expect(state.courseReviewLine(for: "CIS 1200") == nil)
        #expect(state.courseReviewWorkLines().isEmpty)
    }

    @Test("a tombstone never replaces numbers, and clearing empties the store and the index")
    func mergeAndClear() throws {
        let state = try makeState()
        let real = CourseReview(
            code: "CIS-1200", average: CourseReviewRatings(difficulty: 2.5, workRequired: 2.0))
        state.mergeCourseReviews([real])
        #expect(CourseReviewIndex.review(for: "CIS 1200", in: state.courseReviews)?.average.workRequired == 2.0)
        state.mergeCourseReviews([CourseReview.missingMarker(requested: "CIS-1200")])
        #expect(CourseReviewIndex.review(for: "CIS 1200", in: state.courseReviews)?.missing == false)
        #expect(FileManager.default.fileExists(atPath: state.courseReviewStore.fileURL.path))
        state.clearDegreeData()
        #expect(state.courseReviews.isEmpty)
        #expect(state.courseReviewList.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: state.courseReviewStore.fileURL.path))
    }

    @Test("availability checks the flag, the fixtures, Penn, a backend and a connected Canvas")
    func availabilitySource() throws {
        let source = try uiSource("AppState+CourseReviews.swift")
        let head = try #require(source.range(of: "var courseReviewsAvailable: Bool {"))
        let rule = String(source[head.lowerBound...].prefix(420))
        for part in ["FeatureFlags.courseReviews", "degreeFeatureAvailable", "!isUsingFixtureData",
                     "BackendServices.client != nil", "isCanvasConnected", "CanvasInstallation.penn.id"] {
            #expect(rule.contains(part), "missing \(part)")
        }
    }

    @Test("the store is cleared where the degree data is, and the run joins a run in flight")
    func clearingAndJoining() throws {
        let degree = try uiSource("AppState+Degree.swift")
        let clear = try #require(degree.range(of: "func clearDegreeData() {"))
        #expect(String(degree[clear.lowerBound...].prefix(1800)).contains("clearCourseReviews()"))
        let source = try uiSource("AppState+CourseReviews.swift")
        #expect(source.contains("let running = courseReviewsTask"))
        #expect(source.contains("courseReviewAutomaticSpacing"))
        #expect(source.contains("courseReviewStore.clear()"))
        // The portal is bound to the shared budget, never one of its own.
        #expect(source.contains("pathCredentialBudget()"))
        #expect(source.contains("notePathCredentialSubmitted"))
        // Only codes without a fresh kept row are sent; a 429 stops reading for the UTC day.
        #expect(source.contains("CourseReviewFreshness.codesToAsk("))
        #expect(source.contains("CourseReviewFreshness.readable("))
        #expect(source.contains("courseReviewStoppedDay"))
        // A student's own call waits for the run in flight and then runs.
        #expect(source.contains("if !userInitiated { return }"))
    }

    @Test("a 429 is rate limiting and nothing else is; the UTC day is the server's")
    func rateLimited() {
        #expect(AppState.courseReviewIsRateLimited(BackendError.http(429)))
        #expect(AppState.courseReviewIsRateLimited(BackendError.quotaExceeded(resetAt: nil)))
        #expect(!AppState.courseReviewIsRateLimited(BackendError.http(500)))
        #expect(!AppState.courseReviewIsRateLimited(BackendError.transport))
        #expect(AppState.courseReviewUTCDay(Date(timeIntervalSince1970: 1_800_000_000)) == "2027-01-15")
    }

    // The road stopped drawing the "≈ work" sums on 2026-12-09 (a hedged
    // figure in a second unit); the state behind them is still kept.
    @Test("the road's work lines are stored and refreshed, never computed in body")
    func workLinesStored() throws {
        let road = try uiSource("DegreeRoadView.swift")
        #expect(!road.contains("courseReviewWorkLinesByTerm"))
        #expect(!road.contains("courseReviewWorkLines()"))
        let state = try uiSource("AppState.swift")
        let plan = try #require(state.range(of: "@Published var degreePlan: DegreePlan = .empty {"))
        #expect(String(state[plan.lowerBound...].prefix(300)).contains("refreshCourseReviewWorkLines()"))
    }
}

@Suite("Course reviews: the screens")
struct CourseReviewsScreenTests {
    private static let files = [
        "DegreeRoadView.swift", "DegreeSemesterSheet.swift", "DegreePlanView.swift",
        "DegreeProgressView.swift", "AppState+CourseReviews.swift",
    ]

    @Test("the views carry none of the words that would judge a number")
    func noVerdictWords() throws {
        for file in Self.files {
            let source = try uiSource(file).lowercased()
            for word in ["average", "recommended", "graduate", "on track", "eligible", "hours"] {
                #expect(!source.contains(word), "\(file) contains \(word)")
            }
        }
    }

    @Test("the semester sheet and the add sheet read the figures from CourseReviewText through AppState")
    func displays() throws {
        let sheet = try uiSource("DegreeSemesterSheet.swift")
        #expect(sheet.contains("courseReviewLine(for:"))
        #expect(sheet.contains("ratings from penn course review"))
        let add = try uiSource("DegreePlanView.swift")
        #expect(add.contains("courseReviewLine(for: suggestion.course.code)"))
        let state = try uiSource("AppState+CourseReviews.swift")
        #expect(state.contains("CourseReviewText.courseLine("))
        #expect(state.contains("CourseReviewText.semesterWork("))
        #expect(state.contains("CourseReviewText.workLine("))
    }

    @Test("a figure never feeds a sort, the badge or a colour")
    func notARanking() throws {
        let add = try uiSource("DegreePlanView.swift")
        #expect(!add.contains("courseReviews["))
        #expect(!add.contains("workRequired"))
        #expect(!add.contains("difficulty"))
        // The order of the list is still the contribution model's.
        #expect(add.contains("DegreeContribution.suggestions("))
        #expect(add.contains("DegreeContribution.grouped("))
        #expect(add.contains("DegreeProgressMath.gainBadge(suggestion.points)"))
        let road = try uiSource("DegreeRoadView.swift")
        let lines = road.split(separator: "\n").filter { $0.contains("workLine") }
        for line in lines { #expect(!line.contains("Tomato") && !line.contains("Teal")) }
    }

    @Test("the three screens read automatically; only the sign-in line's tap is the student's own ask")
    func triggers() throws {
        let progress = try uiSource("DegreeProgressView.swift")
        #expect(progress.contains("userInitiated: false"))
        let sheet = try uiSource("DegreeSemesterSheet.swift")
        #expect(sheet.contains("userInitiated: false"))
        #expect(!sheet.contains("userInitiated: true"))
        #expect(sheet.contains("CourseReviewSignInLine("))
        let add = try uiSource("DegreePlanView.swift")
        #expect(add.contains("userInitiated: false"))
        #expect(!add.contains("userInitiated: true"))
        #expect(add.contains("CourseReviewSignInLine("))
        let line = try uiSource("CourseReviewSignInLine.swift")
        #expect(line.contains("userInitiated: true"))
        #expect(line.contains("load penn course review ratings"))
        #expect(line.contains("state.courseReviewsNeedSignIn"))
    }
}
