import Foundation
import LowHangingFruitKit

// Penn Course Review in degree mode (docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md).
//
// The phone asks Smooth's `course-reviews` function for the codes it is about
// to draw (`get`). For the codes the function does not hold, or holds from more
// than 45 days ago (`wanted`, at most 15), it signs in to Penn Course Review
// with the saved PennKey through `PCRPortal`, reads course-level numbers, and
// uploads them (`put`), a 404 as a tombstone so nobody asks again for a while.
// Every failure is silent apart from the DEBUG degree log: ratings are a small
// extra under a course, never something the screen waits for or apologises for.
//
// Nothing here is shown or sent for preview or demo data, outside a Penn
// install, or with `FeatureFlags.courseReviews` off. The numbers are Penn
// Course Review's own and are never used as a sort, in "+N%", or in a verdict.

extension AppState {
    /// An automatic run happens at most this often; a student's own tap is
    /// never held back by it.
    nonisolated static let courseReviewAutomaticSpacing: TimeInterval = 600
    /// What the function accepts in one `get`.
    nonisolated static let courseReviewMaxAsked = 150
    /// The reviews kept on the phone; the oldest go first.
    nonisolated static let courseReviewMaxKept = 800

    // MARK: Rules

    /// Whether reviews exist on this install at all: the flag, a Penn install
    /// with Canvas connected and the degree feature on, a backend, and real
    /// data (never the preview or the demo).
    var courseReviewsAvailable: Bool {
        FeatureFlags.courseReviews
            && degreeFeatureAvailable
            && !isUsingFixtureData
            && BackendServices.client != nil
            && isCanvasConnected
            && canvasInstallation.id == CanvasInstallation.penn.id
    }

    /// "CIS 1200" and "cis1200" become "CIS-1200", in order, once each; text
    /// that is not shaped like a course code is dropped.
    nonisolated static func courseReviewCodes(from catalogCodes: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in catalogCodes {
            guard let code = PCRCode.pcr(raw), seen.insert(code).inserted else { continue }
            out.append(code)
            if out.count >= courseReviewMaxAsked { break }
        }
        return out
    }

    // MARK: Store

    /// Reads the file once, when reviews are first wanted on a real Penn
    /// install (the plan store's pattern).
    func loadCourseReviewsIfNeeded() {
        guard !courseReviewsLoaded, courseReviewsAvailable else { return }
        courseReviewsLoaded = true
        let cache = courseReviewStore.load()
        courseReviewList = cache.reviews
        courseReviews = CourseReviewIndex.build(cache.reviews)
        refreshCourseReviewWorkLines()
    }

    /// Folds rows into what is kept, by canonical code. A tombstone never
    /// replaces a row that holds numbers. Saves the file and republishes the
    /// index.
    func mergeCourseReviews(_ rows: [CourseReview]) {
        guard !rows.isEmpty else { return }
        var list = courseReviewList
        for row in rows {
            if let at = list.firstIndex(where: { $0.code == row.code }) {
                if row.missing && !list[at].missing { continue }
                list.remove(at: at)
            }
            list.append(row)
        }
        if list.count > Self.courseReviewMaxKept {
            list.sort { ($0.fetchedAt ?? .distantPast) < ($1.fetchedAt ?? .distantPast) }
            list.removeFirst(list.count - Self.courseReviewMaxKept)
        }
        courseReviewList = list
        courseReviews = CourseReviewIndex.build(list)
        try? courseReviewStore.save(CourseReviewCache(reviews: list, savedAt: Date()))
        refreshCourseReviewWorkLines()
    }

    /// Everything this feature kept, gone: the file, the index, a run in
    /// flight and the web view. Called with the rest of the degree data on a
    /// Canvas disconnect and a school switch.
    func clearCourseReviews() {
        courseReviewsGeneration += 1
        courseReviewsTask?.cancel()
        courseReviewsTask = nil
        pcrPortal.reset()
        courseReviewStore.clear()
        courseReviewList = []
        courseReviews = [:]
        courseReviewsLoaded = false
        courseReviewsAutomaticAt = nil
        courseReviewsNeedSignIn = false
        courseReviewTriedAt = [:]
        courseReviewStoppedDay = nil
        courseReviewWorkLinesByTerm = [:]
    }

    /// Recomputes `courseReviewWorkLinesByTerm`; called when the reviews or the
    /// plan change (`mergeCourseReviews`, the load, `degreePlan`'s `didSet`).
    func refreshCourseReviewWorkLines() {
        let lines = courseReviewWorkLines()
        if lines != courseReviewWorkLinesByTerm { courseReviewWorkLinesByTerm = lines }
    }

    /// "2026-11-28" for a moment, in UTC (the server's day).
    nonisolated static func courseReviewUTCDay(_ date: Date) -> String {
        String(ISO8601DateFormatter().string(from: date).prefix(10))
    }

    /// The server refused an upload for the day's cap.
    nonisolated static func courseReviewIsRateLimited(_ error: Error) -> Bool {
        guard let backend = error as? BackendError else { return false }
        switch backend {
        case .http(429), .quotaExceeded: return true
        default: return false
        }
    }

    // MARK: Display

    /// "pcr · work 2.7 · difficulty 3.1" for one course, nil when unknown.
    func courseReviewLine(for code: String) -> String? {
        guard courseReviewsAvailable, !courseReviews.isEmpty,
              let review = CourseReviewIndex.review(for: code, in: courseReviews) else { return nil }
        return CourseReviewText.courseLine(review)
    }

    /// The semester lines of the road, by term code, from one pass over the
    /// plan. A past semester gets none.
    func courseReviewWorkLines() -> [String: String] {
        guard courseReviewsAvailable, !courseReviews.isEmpty else { return [:] }
        var out: [String: String] = [:]
        for column in courseReviewColumns() where column.kind != .past {
            let codes = column.taken.map(\.code) + column.planned.map(\.code)
            guard !codes.isEmpty else { continue }
            let work = CourseReviewText.semesterWork(codes: codes, index: courseReviews)
            if let line = CourseReviewText.workLine(sum: work.sum, rated: work.rated, total: work.total) {
                out[column.termCode] = line
            }
        }
        return out
    }

    // MARK: Which codes

    /// The columns the road draws, built the way `degreeRoad` builds them.
    func courseReviewColumns() -> [TimelineColumn] {
        courseReviewColumns(plan: degreePlan, audits: degreeAudits)
    }

    /// The same columns for a plan that is not the live one (a proposal the
    /// chat made), against the audits that plan was made from.
    func courseReviewColumns(plan: DegreePlan, audits: [DegreeLabeledAudit]) -> [TimelineColumn] {
        var lookup: DegreeAudit?
        if let first = audits.first?.audit {
            if audits.count == 1 {
                lookup = first
            } else {
                lookup = DegreeAudit(
                    goals: first.goals, isWhatIf: first.isWhatIf, percentComplete: first.percentComplete,
                    degreeLabel: first.degreeLabel, catalogYearLabel: first.catalogYearLabel,
                    blocks: first.blocks, courses: DegreeOverall.mergedCourses(audits),
                    fetchedAt: first.fetchedAt)
            }
        }
        return DegreeTimeline.columns(
            history: degree.history, plan: plan, audit: lookup, now: Date())
    }

    /// Every course the road knows: the semesters ahead first, then the
    /// current one, then those behind, so the function's cap of fifteen to read
    /// favours the courses the student is deciding about.
    func courseReviewCodesOnTheRoad() -> [String] {
        let columns = courseReviewColumns()
        var out: [String] = []
        for kind in [TimelineColumn.Kind.future, .current, .past] {
            for column in columns where column.kind == kind {
                out.append(contentsOf: column.taken.map(\.code))
                out.append(contentsOf: column.planned.map(\.code))
            }
        }
        return out
    }

    /// The courses of one semester, for the semester sheet.
    func courseReviewCodes(forTerm termCode: String) -> [String] {
        guard let column = courseReviewColumns().first(where: { $0.termCode == termCode }) else { return [] }
        return column.taken.map(\.code) + column.planned.map(\.code)
    }

    // MARK: Refresh

    /// Asks the function for the codes of `catalogCodes` the phone has no fresh
    /// row for, and reads what it lacks from Penn Course Review. One run at a
    /// time. An automatic caller that finds a run in flight joins it; a
    /// student's own call waits for it and then runs its own codes (only those
    /// still wanted by then). Automatic runs happen at most every ten minutes.
    /// `userInitiated` is true only for the student's own tap (the line the two
    /// sheets show when an automatic run could not sign in), and only then may
    /// the sign-in type the PennKey without Duo's trust
    /// (`PathPortal.mayFillCredential`). The sheets' own `.task` is automatic.
    func refreshCourseReviews(catalogCodes: [String], userInitiated: Bool) async {
        guard courseReviewsAvailable else { return }
        loadCourseReviewsIfNeeded()
        while let running = courseReviewsTask {
            await running.value
            if !userInitiated { return }
            if courseReviewsTask == running { courseReviewsTask = nil }
        }
        if !userInitiated, let last = courseReviewsAutomaticAt,
           Date().timeIntervalSince(last) < Self.courseReviewAutomaticSpacing {
            return
        }
        // Only codes without a fresh kept row leave the phone: a run with
        // everything cached makes no request at all.
        let codes = CourseReviewFreshness.codesToAsk(
            Self.courseReviewCodes(from: catalogCodes), index: courseReviews, now: Date())
        guard !codes.isEmpty else {
            courseReviewsNeedSignIn = false
            return
        }
        if !userInitiated { courseReviewsAutomaticAt = Date() }
        let generation = courseReviewsGeneration
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runCourseReviews(codes: codes, userInitiated: userInitiated, generation: generation)
        }
        courseReviewsTask = task
        await task.value
        if courseReviewsTask == task { courseReviewsTask = nil }
    }

    private func runCourseReviews(codes: [String], userInitiated: Bool, generation: Int) async {
        guard let backend = BackendServices.client else { return }
        let transport = CourseReviewsTransport.live(CourseReviewsClient(client: backend))
        let answer: CourseReviewsGetResponse
        do {
            answer = try await transport.get(codes)
        } catch {
            logCourseReviews("pcr: get failed")
            return
        }
        guard generation == courseReviewsGeneration else { return }
        mergeCourseReviews(answer.reviews)

        // Only codes this run asked about, at most what the portal reads.
        let asked = Set(codes)
        var wanted: [String] = []
        for code in answer.wanted where asked.contains(code) && !wanted.contains(code) {
            wanted.append(code)
            if wanted.count >= PCRPortal.maxCodes { break }
        }
        // The phone's own spacing: a code read, unknown or errored in the
        // six-hour window is not asked for again, however long the server lists it,
        // and after a 429 nothing is read for the rest of the UTC day.
        wanted = CourseReviewFreshness.readable(wanted, lastTried: courseReviewTriedAt, now: Date())
        guard !wanted.isEmpty else {
            courseReviewsNeedSignIn = false
            return
        }
        if courseReviewStoppedDay == Self.courseReviewUTCDay(Date()) { return }

        bindCourseReviewPortal()
        // A fresh launch must not read "no Duo trust" and refuse to type.
        if !userInitiated { await refreshDuoRememberSummary() }
        guard generation == courseReviewsGeneration else { return }
        let outcome = await pcrPortal.fetch(codes: wanted, userInitiated: userInitiated)
        guard generation == courseReviewsGeneration else { return }
        guard case let .ok(result) = outcome else {
            switch outcome {
            case .needsStudentSignIn:
                if !userInitiated { courseReviewsNeedSignIn = true }
            case .failed("sign-in blocked"):
                if !userInitiated { courseReviewsNeedSignIn = true }
            default:
                break
            }
            logCourseReviews("pcr: portal did not read")
            return
        }
        courseReviewsNeedSignIn = false
        let now = Date()
        for code in wanted { courseReviewTriedAt[code] = now }
        var uploads = result.reviews
        for code in result.missing {
            uploads.append(CourseReview.missingMarker(requested: code, at: now))
        }
        guard !uploads.isEmpty else { return }
        mergeCourseReviews(uploads)
        do {
            _ = try await transport.put(uploads)
        } catch {
            if Self.courseReviewIsRateLimited(error) {
                courseReviewStoppedDay = Self.courseReviewUTCDay(Date())
            }
            logCourseReviews("pcr: put failed")
        }
    }

    /// Gives the portal the shared PennKey budget (the same records
    /// `PathPortal` and the Canvas renewer read and stamp), so the three spend
    /// one budget.
    private func bindCourseReviewPortal() {
        let portal = pcrPortal
        portal.credentialBudget = { [weak self] in
            self?.pathCredentialBudget() ?? PathPortal.CredentialBudget(
                lastSubmission: nil, lastFailedSubmission: nil,
                passwordRejected: true, autoLoginEnabled: false)
        }
        portal.onCredentialSubmitted = { [weak self] date in self?.notePathCredentialSubmitted(at: date) }
        portal.onCredentialFailed = { [weak self] date in self?.notePathCredentialFailed(at: date) }
        portal.onCredentialSucceeded = { [weak self] in self?.notePathCredentialSucceeded() }
        portal.onCredentialRejected = { [weak self] in self?.noteAutoLoginRejected() }
        // The Duo status line of the degree screen belongs to a degree sign-in
        // call; this one only logs (the push itself still reaches Duo Mobile).
        portal.onDuoReached = { [weak self] in self?.logCourseReviews("pcr: duo reached") }
    }

    private func logCourseReviews(_ line: String) {
        #if DEBUG
        DebugDegreeLog.record(line)
        #endif
    }
}
