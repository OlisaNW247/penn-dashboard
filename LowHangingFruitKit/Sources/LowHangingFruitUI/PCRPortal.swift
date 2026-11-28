import Foundation
import WebKit
import LowHangingFruitKit

/// The client of Penn Course Review (Penn Labs, `penncoursereview.com`): a
/// hidden `WKWebView` on the Canvas login data store, so Penn's SSO session and
/// Duo trust carry over, that runs Penn Labs' own login and then reads
/// course-level ratings through `PCRScripts`
/// (docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md, docs/research/pcr-signin-spec.md).
///
/// **A simpler sibling of `PathPortal`.** The chain is penncoursereview.com,
/// then platform.pennlabs.org, then Penn's IdP and Duo, then back, and every hop
/// is a top-level navigation: there is no popup and no `window.opener`, so no
/// `WKUIDelegate` is set and any `window.open` is swallowed. The web view is
/// built fresh for each attempt and dropped at its end, so nothing of a previous
/// attempt's page state can leak into the next.
///
/// **One PennKey, one submission budget.** The saved PennKey is typed only
/// under `PathPortal.mayFillCredential`, through the same `CredentialBudget`
/// and the same hooks `AppState+Degree` gives `PathPortal`
/// (`AppState+CourseReviews` binds them), so the Canvas renewer, Path@Penn and
/// this portal spend one budget. The wrong fix is a private budget here: two
/// budgets for one account is twice the lock-out risk. An automatic attempt
/// (`userInitiated` false) types only while Duo remembers the phone and ends at
/// Penn's form otherwise; Duo's own buttons are tapped by `DuoPromptAutoTap`
/// only in a student's own attempt.
///
/// **A page this code does not know is never clicked.** If the web view sits on
/// platform.pennlabs.org for `consentWait` seconds (what a consent page would
/// look like; unknown from source), the attempt ends `.failed("consent")` and
/// nothing on that page is touched.
///
/// **Privacy of the log.** DEBUG only, prefixed "pcr:", step names and hosts:
/// never a cookie, a query string, a name, a PennKey or a course.
@MainActor
final class PCRPortal {
    enum Outcome: Sendable, Equatable {
        case ok(PCRCoursesResult)
        /// An automatic attempt reached Penn's form (or Duo) and stopped there.
        case needsStudentSignIn
        case needsDuo
        case failed(String)
        case timedOut
    }

    nonisolated static let siteHost = "penncoursereview.com"
    nonisolated static let platformHost = "platform.pennlabs.org"
    nonisolated static let loginURLString = "https://penncoursereview.com/accounts/login/?next=/"
    /// The codes one run may read.
    nonisolated static let maxCodes = 15
    nonisolated static let consentWait: TimeInterval = 8
    nonisolated static let signInWait: TimeInterval = 60
    nonisolated static let signInWaitAfterDuo: TimeInterval = 120
    nonisolated static let scriptTimeout: TimeInterval = 20
    nonisolated static let readTimeout: TimeInterval = 90
    private static let pollNanoseconds: UInt64 = 500_000_000

    /// Bound by `AppState+CourseReviews` before every use. Unbound means the
    /// fill is refused.
    var credentialBudget: (() -> PathPortal.CredentialBudget)?
    var onCredentialSubmitted: ((Date) -> Void)?
    var onCredentialFailed: ((Date) -> Void)?
    var onCredentialRejected: (() -> Void)?
    var onCredentialSucceeded: (() -> Void)?
    var onDuoReached: (() -> Void)?

    // Per-attempt state.
    private var webView: WKWebView?
    private var navigationDelegate: PCRNavigationDelegate?
    private var userContent: WKUserContentController?
    private var inFlight: Task<Outcome, Never>?
    private var attemptUserInitiated = false
    private var hasSubmittedCredentials = false
    private var bounceHandled = false
    private var stopForStudent = false
    private var stopForSkip = false
    private var stopForBounce = false
    private var navigationFailed = false
    private var duoReached = false
    /// The main frame reached the site itself (outside /accounts/) in this
    /// attempt, which after a typed PennKey proves the PennKey worked.
    private var reachedSite = false
    private var successReported = false
    private var lastFinishedURL: URL?
    private var platformSince: Date?
    private var platformPath: String?

    // MARK: Pure rules

    /// True for a page of the site itself outside the login routes: the flow
    /// has come back and the session can be asked about.
    nonisolated static func isReadable(_ url: URL?) -> Bool {
        guard let url, let host = url.host?.lowercased() else { return false }
        guard host == siteHost || host == "www." + siteHost else { return false }
        return !url.path.hasPrefix("/accounts/")
    }

    nonisolated static func isPlatform(_ url: URL?) -> Bool {
        url?.host?.lowercased() == platformHost
    }

    /// The HTTP status out of the `signedIn` script's answer, nil if unreadable.
    nonisolated static func status(from json: String) -> Int? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let number = object["status"] as? NSNumber else { return nil }
        return number.intValue
    }

    /// Where a page is, for `CourseReviewFreshness.credentialStanding`: Penn's
    /// own sign-in (the IdP form or Duo), Penn Labs' sign-in host, the site.
    nonisolated static func hostKind(of url: URL?) -> CourseReviewFreshness.HostKind {
        guard let url else { return .other }
        if PennKeyLoginForm.isDuo(url) || PennKeyLoginForm.isLoginForm(url) { return .penn }
        if isPlatform(url) { return .platform }
        if isReadable(url) { return .site }
        return .other
    }

    // MARK: Fetch

    /// Signs in (if needed) and reads `codes`, at most `maxCodes` of them, each
    /// like "CIS-1200". An automatic caller while one runs joins it and gets
    /// the same answer. A student's own call never joins (an automatic attempt
    /// may have stopped at the form, and their tap must be allowed to sign in):
    /// it waits for the run in flight to finish and then runs its own.
    func fetch(codes: [String], userInitiated: Bool) async -> Outcome {
        while let running = inFlight {
            if !userInitiated { return await running.value }
            _ = await running.value
            if inFlight == running { inFlight = nil }
        }
        let wanted = Array(codes.prefix(Self.maxCodes))
        let task = Task { @MainActor [self] in
            await self.perform(codes: wanted, userInitiated: userInitiated)
        }
        inFlight = task
        let result = await task.value
        if inFlight == task { inFlight = nil }
        return result
    }

    /// Drops the attempt in flight and its web view (a Canvas disconnect).
    /// A cancelled attempt reports nothing to the shared budget (`conclude`).
    func reset() {
        inFlight?.cancel()
        inFlight = nil
        teardownCurrent()
    }

    private func perform(codes: [String], userInitiated: Bool) async -> Outcome {
        attemptUserInitiated = userInitiated
        hasSubmittedCredentials = false
        bounceHandled = false
        stopForStudent = false
        stopForSkip = false
        stopForBounce = false
        navigationFailed = false
        duoReached = false
        reachedSite = false
        successReported = false
        lastFinishedURL = nil
        platformSince = nil
        platformPath = nil

        guard let loginURL = URL(string: Self.loginURLString) else { return .failed("url") }
        let view = makeWebView()
        // This attempt's own objects: its teardown touches nothing else, so a
        // reset followed by a new fetch cannot have the old attempt destroy
        // the new one's view.
        let ownDelegate = navigationDelegate
        let ownContent = userContent
        defer { teardown(view: view, delegate: ownDelegate, content: ownContent) }
        log("pcr: loading login")
        view.load(URLRequest(url: loginURL))

        var startedAt = Date()
        var restarted = false
        var probeFailures = 0

        while true {
            if Task.isCancelled || webView !== view { return conclude(.timedOut) }
            if stopForStudent {
                log("pcr: automatic attempt stopped at the form")
                return conclude(.needsStudentSignIn)
            }
            if stopForSkip {
                log("pcr: sign-in stopped: nothing to type")
                return conclude(.failed("sign-in blocked"))
            }
            if stopForBounce {
                log("pcr: sign-in bounced")
                return conclude(.failed("sign-in rejected"))
            }
            if navigationFailed {
                log("pcr: navigation failed")
                return conclude(.failed("navigation"))
            }
            if let since = platformSince, Date().timeIntervalSince(since) >= Self.consentWait {
                // An unknown page on Penn Labs' sign-in host. Nothing on it is
                // clicked; the DEBUG line is how the next session learns what
                // it is.
                log("pcr: consent page")
                return conclude(.failed("consent"))
            }
            if duoReached && !attemptUserInitiated {
                log("pcr: automatic attempt reached duo")
                return conclude(.needsStudentSignIn)
            }
            let limit = duoReached ? Self.signInWaitAfterDuo : Self.signInWait

            if let url = lastFinishedURL, Self.isReadable(url) {
                guard let json = await run(view, PCRScripts.signedIn, name: "signedIn", timeout: Self.scriptTimeout),
                      let status = Self.status(from: json) else {
                    probeFailures += 1
                    if probeFailures >= 4 { return conclude(.failed("status")) }
                    try? await Task.sleep(nanoseconds: Self.pollNanoseconds)
                    continue
                }
                if status == 200 {
                    log("pcr: signed in")
                    if hasSubmittedCredentials, !successReported {
                        successReported = true
                        onCredentialSucceeded?()
                    }
                    let arguments: [String: Any] = ["codes": codes]
                    guard let answer = await run(
                        view, PCRScripts.courses, name: "courses", arguments: arguments, timeout: Self.readTimeout
                    ), let result = PCRResultDecoder.decodeCourses(answer) else {
                        return conclude(.failed("read"))
                    }
                    if result.signedOut {
                        guard !restarted else { return conclude(.failed("signed out")) }
                        restarted = true
                        log("pcr: refused mid-read, restarting once")
                        lastFinishedURL = nil
                        startedAt = Date()
                        view.load(URLRequest(url: loginURL))
                        continue
                    }
                    log("pcr: read \(result.reviews.count) reviews, \(result.missing.count) unknown")
                    return .ok(result)
                }
                if status == 403 {
                    guard !restarted else { return conclude(.failed("signed out")) }
                    restarted = true
                    log("pcr: not signed in, restarting login once")
                    lastFinishedURL = nil
                    startedAt = Date()
                    view.load(URLRequest(url: loginURL))
                    continue
                }
                log("pcr: status unexpected")
                return conclude(.failed("status"))
            }

            if Date().timeIntervalSince(startedAt) >= limit {
                if duoReached {
                    log("pcr: duo not approved in time")
                    return conclude(.needsDuo)
                }
                log("pcr: sign-in timed out")
                return conclude(.timedOut)
            }
            try? await Task.sleep(nanoseconds: Self.pollNanoseconds)
        }
    }

    /// Every way out without reviews goes through here. Whether the attempt
    /// counts against the shared failed budget is `CourseReviewFreshness
    /// .credentialStanding`: only a typed PennKey that ended while still on
    /// Penn's IdP or Duo does. Once the main frame reached penncoursereview.com
    /// the PennKey worked, whatever failed later (a stall on Penn Labs' own
    /// page, a script, a status). A cancelled attempt (`reset()`) reports nothing.
    private func conclude(_ result: Outcome) -> Outcome {
        guard !Task.isCancelled else { return result }
        let standing = CourseReviewFreshness.credentialStanding(
            typed: hasSubmittedCredentials, reachedSite: reachedSite,
            endedOn: Self.hostKind(of: lastFinishedURL))
        switch standing {
        case .failed:
            if result != .needsStudentSignIn { onCredentialFailed?(Date()) }
        case .succeeded:
            if !successReported {
                successReported = true
                onCredentialSucceeded?()
            }
        case .none:
            break
        }
        return result
    }

    // MARK: Navigation callbacks (from `PCRNavigationDelegate`)

    fileprivate func didFinish(_ view: WKWebView) {
        guard view === webView else { return }
        let url = view.url
        log("pcr: at \(url?.host?.lowercased() ?? "(no host)")")
        lastFinishedURL = url
        if Self.isReadable(url) { reachedSite = true }
        if Self.isPlatform(url) {
            let path = url?.path ?? ""
            if platformSince == nil || platformPath != path {
                platformSince = Date()
                platformPath = path
            }
        } else {
            platformSince = nil
            platformPath = nil
        }
        if PennKeyLoginForm.isDuo(url) {
            markDuoReached()
            return
        }
        if PennKeyLoginForm.isLoginForm(url) {
            Task { @MainActor [weak self, weak view] in
                guard let self, let view else { return }
                await self.considerCredentialForm(view)
            }
        }
    }

    fileprivate func didFail(_ error: Error) {
        let failure = error as NSError
        // A redirect interrupting the load in flight is routine in an SSO chain.
        if failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled { return }
        log("pcr: navigation failed \(failure.domain) \(failure.code)")
        navigationFailed = true
    }

    fileprivate func contentProcessDied() {
        log("pcr: content process terminated")
        navigationFailed = true
    }

    private func markDuoReached() {
        guard !duoReached else { return }
        duoReached = true
        log("pcr: duo reached")
        onDuoReached?()
    }

    private func noteDuoPush() {
        log("pcr: duo push sent")
        markDuoReached()
    }

    private func noteDuoTrust() {
        log("pcr: duo trust tapped")
    }

    /// Fills the saved PennKey into Penn's credential form, once per attempt
    /// and only inside the shared budget; when the form comes back after our
    /// own fill, reads why and ends the attempt.
    private func considerCredentialForm(_ view: WKWebView) async {
        guard view === webView, !bounceHandled else { return }
        let submittedAtStart = hasSubmittedCredentials
        let detected: String? = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            view.evaluateJavaScript(PennKeyLoginForm.detectFormScript) { value, _ in
                continuation.resume(returning: value as? String)
            }
        }
        guard view === webView, !bounceHandled, hasSubmittedCredentials == submittedAtStart,
              PennKeyLoginForm.isLoginForm(view.url)
        else { return }
        let presence = PennKeyLoginForm.presence(from: detected)
        guard presence == .form || presence == .formError else { return }

        if hasSubmittedCredentials {
            bounceHandled = true
            let text: String? = await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
                view.evaluateJavaScript(PennKeyLoginForm.errorTextScript) { value, _ in
                    continuation.resume(returning: value as? String)
                }
            }
            guard view === webView else { return }
            if PennKeyLoginForm.errorTextIndicatesBadCredential(text) {
                log("pcr: form bounce: credential error")
                onCredentialRejected?()
            } else {
                log("pcr: form bounce: no credential error")
            }
            stopForBounce = true
            return
        }

        guard let budget = credentialBudget?() else {
            log("pcr: credential fill skipped: budget unbound")
            endAtForm()
            return
        }
        guard PathPortal.mayFillCredential(
            now: Date(),
            lastSubmission: budget.lastSubmission,
            lastFailedSubmission: budget.lastFailedSubmission,
            passwordRejected: budget.passwordRejected,
            autoLoginEnabled: budget.autoLoginEnabled,
            userInitiated: attemptUserInitiated,
            duoTrustLive: budget.duoTrustLive,
            failedStreak: budget.failedStreak
        ) else {
            log("pcr: credential fill skipped")
            endAtForm()
            return
        }
        guard let credentials = PennKeyCredentialStore.load() else {
            log("pcr: credential fill skipped: none saved")
            endAtForm()
            return
        }
        hasSubmittedCredentials = true
        onCredentialSubmitted?(Date())
        log("pcr: login form filled")
        view.evaluateJavaScript(
            PennKeyLoginForm.fillAndSubmitScript(username: credentials.username, password: credentials.password),
            completionHandler: nil
        )
    }

    /// The form may not be filled: an automatic attempt is handed back to the
    /// student's own tap, a student's own attempt ends with a failure.
    private func endAtForm() {
        if attemptUserInitiated { stopForSkip = true } else { stopForStudent = true }
    }

    // MARK: Plumbing

    private func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = LoginDataStores.canvas
        if attemptUserInitiated {
            // Duo's buttons are tapped only in a student's own attempt: an
            // automatic one must not spend a push nobody asked for.
            let handler = DuoPromptMessageHandler { [weak self] event in
                switch event {
                case .push: self?.noteDuoPush()
                case .trusted: self?.noteDuoTrust()
                }
            }
            configuration.userContentController.add(handler, name: DuoPromptAutoTap.handlerName)
            configuration.userContentController.addUserScript(DuoPromptAutoTap.makeUserScript())
        }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = false
        view.customUserAgent = LoginUserAgent.mobileSafari
        let delegate = PCRNavigationDelegate(portal: self)
        view.navigationDelegate = delegate
        self.navigationDelegate = delegate
        self.userContent = configuration.userContentController
        self.webView = view
        return view
    }

    /// Tears down the attempt's own view, delegate and content controller, and
    /// clears the shared references only if they still are those.
    private func teardown(view: WKWebView, delegate: PCRNavigationDelegate?, content: WKUserContentController?) {
        view.stopLoading()
        view.navigationDelegate = nil
        content?.removeScriptMessageHandler(forName: DuoPromptAutoTap.handlerName)
        content?.removeAllUserScripts()
        if webView === view { webView = nil }
        if let content, userContent === content { userContent = nil }
        if let delegate, navigationDelegate === delegate { navigationDelegate = nil }
    }

    /// The current attempt's objects, for `reset()`.
    private func teardownCurrent() {
        guard let view = webView else { return }
        teardown(view: view, delegate: navigationDelegate, content: userContent)
    }

    /// Runs one `PCRScripts` body in the page's world and returns the JSON
    /// string it produced, or nil on any failure or after `timeout`. The
    /// completion-handler form with the result narrowed to `String?` inside the
    /// handler, for the reason `PathPortal.run` gives.
    private func run(
        _ view: WKWebView,
        _ body: String,
        name: String,
        arguments: [String: Any] = [:],
        timeout: TimeInterval
    ) async -> String? {
        guard webView === view else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let box = PCROneShot(continuation)
            view.callAsyncJavaScript(body, arguments: arguments, in: nil, in: .page) { result in
                switch result {
                case let .success(value):
                    box.finish(value as? String)
                case .failure:
                    box.finish(nil)
                }
            }
            let nanoseconds = UInt64(max(timeout, 0.1) * 1_000_000_000)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: nanoseconds)
                if box.finish(nil) { self?.log("pcr: script timed out: \(name)") }
            }
        }
    }

    private func log(_ line: String) {
        #if DEBUG
        DebugDegreeLog.record(line)
        #endif
    }
}

/// Resumes a continuation exactly once, from whichever thread gets there first.
private final class PCROneShot: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?

    init(_ continuation: CheckedContinuation<String?, Never>) {
        self.continuation = continuation
    }

    @discardableResult
    func finish(_ value: String?) -> Bool {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        guard let pending else { return false }
        pending.resume(returning: value)
        return true
    }
}

/// Watches the portal's one web view. It allows every navigation except one:
/// a main-frame arrival `AppLinkGuard` flags, which is cancelled and replayed
/// as a programmatic load so an installed Canvas Student app (or any app that
/// claims one of these hosts) cannot take the hop, exactly as the hidden
/// Canvas renewer does. The reissue count is per attempt (this delegate lives
/// for one).
@MainActor
private final class PCRNavigationDelegate: NSObject, WKNavigationDelegate {
    private weak var portal: PCRPortal?
    private var reissueCount = 0
    private static let guardHosts = ["canvas.upenn.edu", PCRPortal.siteHost]

    init(portal: PCRPortal) {
        self.portal = portal
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        portal?.didFinish(webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        portal?.didFail(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        portal?.didFail(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        portal?.contentProcessDied()
    }

    // `@MainActor @Sendable` on the decision handler is what the SDK's protocol
    // requirement demands; without it WebKit never calls this override.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard navigationAction.targetFrame?.isMainFrame == true,
              let url = navigationAction.request.url,
              Self.guardHosts.contains(where: { guardHost in
                  AppLinkGuard.needsAppLinkGuard(
                      destinationHost: url.host,
                      currentHost: webView.url?.host,
                      guardHost: guardHost,
                      navigationType: navigationAction.navigationType,
                      hasReissueMarker: navigationAction.request.value(
                          forHTTPHeaderField: AppLinkGuard.reissueMarkerHeader) != nil)
              })
        else {
            decisionHandler(.allow)
            return
        }
        guard AppLinkGuard.reissueAllowed(count: reissueCount) else {
            decisionHandler(.allow)
            return
        }
        reissueCount += 1

        guard (navigationAction.request.httpMethod ?? "GET") == "POST" else {
            decisionHandler(.cancel)
            webView.load(AppLinkGuard.reissuedRequest(url: url, method: "GET", body: nil))
            return
        }
        // A POST's body is only in the on-screen form; ask the source frame.
        let script = AppLinkGuard.formSerializerScript(targetURL: url)
        webView.evaluateJavaScript(script, in: navigationAction.sourceFrame, in: .page) { result in
            if case .success(let value) = result,
               let dict = value as? [String: Any],
               let action = dict["action"] as? String,
               let body = dict["body"] as? String {
                decisionHandler(.cancel)
                webView.load(AppLinkGuard.reissuedRequest(url: URL(string: action) ?? url, method: "POST", body: body))
            } else {
                decisionHandler(.allow)
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(.allow)
    }
}
