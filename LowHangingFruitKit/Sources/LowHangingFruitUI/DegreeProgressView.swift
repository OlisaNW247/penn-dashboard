import SwiftUI
import LowHangingFruitKit

/// The arithmetic behind the degree pages, kept out of the views so a test
/// (and the classes page's degree row, which wants the same "31 of 40 cu") can
/// ask it without building any SwiftUI. Every number here is a reading of
/// Penn's own audit; nothing is computed that the audit did not already say,
/// which is why none of it ever produces a word like a verdict.
///
/// One unit where a number is needed (Marco, 2026-12-09: "so much slop, and
/// there's so much text"): course units from Penn's own credit sentence, and
/// Penn's percent only when the audit states no credits. The three hedged
/// "≈" lines (with the plan, by the target term, if approved) that sat under the old ring
/// went with it; the planned share is still drawn, as a cobalt segment.
enum DegreeProgressMath {
    struct Ring: Equatable {
        var fraction: Double
        var extraFraction: Double
        var centre: String
        var caption: String
    }

    /// Every rule at every depth, `.info` left out (a note is not a
    /// requirement and must not count toward "n of N").
    static func countable(_ rules: [AuditRule]) -> [AuditRule] {
        var out: [AuditRule] = []
        for rule in rules {
            if rule.status != .info { out.append(rule) }
            out.append(contentsOf: countable(rule.children))
        }
        return out
    }

    /// "31", "31.5": whole credits print without a decimal.
    static func credits(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.1f", value)
    }

    /// "+3%" for what a course adds to the estimate; nil under half a point, because "+0%" reads as a verdict.
    static func gainBadge(_ points: Double) -> String? {
        guard points >= 0.5 else { return nil }
        return "+\(Int(min(points, 100).rounded()))%"
    }

    static func degreeBlock(of audit: DegreeAudit) -> AuditBlock? {
        audit.blocks.first { $0.type.uppercased() == "DEGREE" }
    }

    /// "NN%" from Penn's own percent, rounded and clamped.
    static func percentText(_ percent: Double) -> String {
        "\(Int(min(max(percent, 0), 100).rounded()))%"
    }

    /// "31 of 40 cu" when Penn's own sentence in the DEGREE block says it,
    /// else "NN%" from the audit's percent, else nil.
    static func creditLine(for audit: DegreeAudit) -> String? {
        if let totals = PathAuditDecoder.creditTotals(in: audit) {
            return "\(credits(totals.have)) of \(credits(totals.need)) cu"
        }
        if let percent = audit.percentComplete { return percentText(percent) }
        return nil
    }

    /// The figure beside a degree's bar on the hub and on "What's Left":
    /// "9 cu left" from Penn's own credit sentence; "53% done" from Penn's
    /// percent when the audit states no credits (Olisa's two real audits read
    /// that way on 2026-11-10); nil when the audit says neither.
    static func leftLine(for audit: DegreeAudit) -> String? {
        if let totals = PathAuditDecoder.creditTotals(in: audit) {
            return "\(credits(max(0, totals.need - totals.have))) cu left"
        }
        if let percent = audit.percentComplete { return "\(percentText(percent)) done" }
        return nil
    }

    /// The hub's title: the term the student is in, "Fall 2026", computed
    /// from the date with Penn's season boundaries (`Term(date:)`), never
    /// written down. Capitalised like the other pages' titles.
    static func termTitle(now: Date, calendar: Calendar = .current) -> String {
        let term = Term(date: now, calendar: calendar)
        return "\(term.season.name) \(term.year)"
    }

    static func ring(for audit: DegreeAudit) -> Ring {
        let counts = audit.ruleCounts
        let total = counts.met + counts.inProgress + counts.open
        let denominator = Double(max(total, 1))
        let fallbackFraction = Double(counts.met) / denominator
        let fraction: Double
        let extra: Double
        if let percent = audit.percentComplete {
            fraction = min(max(percent / 100, 0), 1)
            extra = 0
        } else {
            fraction = fallbackFraction
            extra = Double(counts.inProgress) / denominator
        }
        if let totals = PathAuditDecoder.creditTotals(in: audit) {
            return Ring(fraction: fraction, extraFraction: extra,
                        centre: credits(totals.have), caption: "of \(credits(totals.need)) cu")
        }
        if let percent = audit.percentComplete {
            return Ring(fraction: fraction, extraFraction: extra, centre: percentText(percent), caption: "")
        }
        return Ring(fraction: fraction, extraFraction: extra,
                    centre: "\(counts.met)", caption: "of \(total) met")
    }

    /// A block Penn left empty: no rules, no percent, and a synthetic or
    /// not-applicable type ("Elective Coursework", "Exceptions Applied").
    static func isShown(_ block: AuditBlock) -> Bool {
        guard block.rules.isEmpty else { return true }
        let type = block.type.uppercased()
        guard type == "CL_SYNTHETIC_BLOCK" || type == "N/A" else { return true }
        return (block.percentComplete ?? 0) > 0
    }

    /// An `.info` rule with nothing under it is a sentence, drawn as a quiet note.
    static func isQuietNote(_ rule: AuditRule) -> Bool {
        rule.status == .info && rule.children.isEmpty && rule.applied.isEmpty && rule.advice.isEmpty
    }

    /// A block's loose courses: the synthetic "courses" rule has no label row.
    static func isLooseCourses(_ rule: AuditRule) -> Bool {
        rule.ruleType == "courses" && rule.label.lowercased() == "courses"
    }

    /// The right-hand count of a block row, Penn's reading alone.
    static func blockCount(_ block: AuditBlock) -> String {
        let withCredits = block.rules.filter { ($0.needCredits ?? 0) > 0 }
        if !withCredits.isEmpty {
            let need = withCredits.reduce(0) { $0 + ($1.needCredits ?? 0) }
            let applied = withCredits.reduce(0) { $0 + ($1.appliedCredits ?? 0) }
            return "\(credits(applied)) of \(credits(need)) cu"
        }
        let rules = countable(block.rules)
        if rules.isEmpty, let percent = block.percentComplete { return percentText(percent) }
        let met = rules.filter { $0.status == .met }.count
        return "\(met) of \(rules.count)"
    }

    /// A rule's right-hand count: Penn's "n of N" only when the audit said how
    /// many courses the rule needs. Until 2026-12-09 it also carried
    /// "· 2 planned"; the planned courses are the cobalt chips under the rule,
    /// so the count said it twice.
    static func ruleCountText(_ rule: AuditRule) -> String? {
        guard let need = rule.needCourses, need > 0 else { return nil }
        return "\(rule.appliedCount ?? rule.applied.count) of \(need)"
    }

    /// Met and in-progress shares of a block's bar.
    static func blockShares(_ block: AuditBlock) -> (met: Double, inProgress: Double) {
        let rules = countable(block.rules)
        guard !rules.isEmpty else { return (0, 0) }
        let total = Double(rules.count)
        return (Double(rules.filter { $0.status == .met }.count) / total,
                Double(rules.filter { $0.status == .inProgress }.count) / total)
    }

    /// Degree block last, the others in the audit's own order.
    static func orderedBlocks(_ blocks: [AuditBlock]) -> [AuditBlock] {
        blocks.filter { $0.type.uppercased() != "DEGREE" } + blocks.filter { $0.type.uppercased() == "DEGREE" }
    }

    static func blockTitle(_ block: AuditBlock) -> String {
        block.type.uppercased() == "DEGREE" ? "everything else" : block.title.lowercased()
    }

    /// The right side of the classes page's degree row: "31 of 40 cu" or
    /// "NN%", else met rules.
    static func profileSummary(_ audit: DegreeAudit) -> String {
        if let line = creditLine(for: audit) { return line }
        let ring = ring(for: audit)
        return "\(ring.centre) \(ring.caption)"
    }
}

/// What one degree's bar draws: Penn's own shares, then the share the plan
/// adds in cobalt. The planned share is the planner's coverage when the plan
/// carries one for this audit (`degreeRingCases`, the fix of 2026-11-27 for
/// "still not 100 percent on either"), else the projection's estimate. It is
/// drawn, never printed: the "≈" lines that used to carry it are gone.
struct DegreeBarFigures {
    var met: Double
    var inProgress: Double
    var planned: Double
    var projection: DegreeProjection
}

extension AppState {
    func degreeBarFigures(degreeID: String, audit: DegreeAudit) -> DegreeBarFigures {
        let ring = DegreeProgressMath.ring(for: audit)
        let projection = degreeProjection(degreeID: degreeID, audit: audit)
        let inProgress = audit.isWhatIf ? ring.extraFraction : 0
        let base = ring.fraction + inProgress
        let planned = degreeRingCases(degreeID: degreeID, audit: audit, base: base)?.granted
            ?? projection.ringGain(base: base)
        return DegreeBarFigures(met: ring.fraction, inProgress: inProgress, planned: planned,
                                projection: projection)
    }
}

/// A sheet the plan page opens: a semester's courses, or the add sheet for one.
enum DegreeRoadSheetTarget: Identifiable, Equatable {
    case semester(String)
    case add(String)

    var id: String {
        switch self {
        case .semester(let code): return "semester:" + code
        case .add(let code): return "add:" + code
        }
    }
}

/// The degree tile's page (`ContentView.DashRoute.degree`), redesigned on
/// 2026-12-09 to Marco's spec. Before any audit it is the start page, one
/// button ("Audit my degree"); after, the hub (`DegreeHubPage`): the schedule
/// with the chat under it (2026-12-11), and quiet links that push the other
/// pages.
///
/// What this view owns, because only it is on screen in both states:
///
/// - **The intro.** The stair moment (`StairMomentOverlay`) plays once, over
///   the hub, when the audit the start page's button asked for lands
///   (`DegreeIntro`). Marco: "That animation it shows should only play at the
///   start." It never plays again, on any later visit; the stairs live on the
///   "What's Left" page, where a tap plays the moment as Jorge Selarón's
///   easter egg.
/// - **The reads that need an audit.** A stale audit is read again on open,
///   the other degrees' audits are fetched for the combined view, and Penn
///   Course Review's numbers are pooled for the courses on the plan. None of
///   it runs on the start page: before the first audit, nothing is read until
///   the student taps.
/// - **Where the hub's buttons go** (`DegreeHubRoute`), and the sign-in sheet
///   while no page is pushed over it; each pushed page presents its own,
///   because a sheet cannot present over another presenter's sheet.
///
/// Gone with the redesign: the conversation as the front door, the stair
/// header, the "⋯" menu with its link to Penn's own audit page (Marco: "I would
/// clip that"), and the dashboard's stair hand-off (the foot left the
/// dashboard with the tab bar on 2026-12-08).
struct DegreeProgressView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var route: DegreeHubRoute?
    /// A full-schedule block's page (2026-12-11), pushed beside `route` so
    /// the four tiles keep their `CaseIterable` enum.
    @State private var termRoute: DegreeTermRoute?
    /// The chat's proposal page, pushed from a proposal card (2026-12-11).
    @State private var proposalRoute: DegreeProposalRoute?
    /// The pencil's edit sheet, for one term. Presented here, with the advisor
    /// questions sheet, because the chat is on the hub and a sheet cannot
    /// present over another presenter's sheet.
    @State private var editTerm: PlanSheetTarget?
    @State private var showAdvisorQuestions = false
    /// The header's friends button pushes the Friends page here, so back
    /// returns to the degree tab (the same page the home menu opens).
    @State private var showFriends = false
    @Environment(\.friendsUI) private var friendsUI
    /// Set by the start page's button: the next audit to land is the first.
    @State private var introRequested = false
    @State private var intro: StairMomentVariant?
    @State private var introPosition: StairPosition?

    private var hasAudit: Bool { state.degree.current != nil || !state.degreeAudits.isEmpty }

    /// Reads and pools Penn Course Review's numbers for the plan's courses,
    /// so the semester and add sheets have them.
    private func refreshCourseReviewsForRoad() async {
        guard hasAudit, state.courseReviewsAvailable else { return }
        state.loadCourseReviewsIfNeeded()
        await state.refreshCourseReviews(
            catalogCodes: state.courseReviewCodesOnTheRoad(), userInitiated: false)
    }

    var body: some View {
        Group {
            if hasAudit {
                DegreeHubPage(open: { route = $0 }, openTerm: { termRoute = DegreeTermRoute(termCode: $0) },
                              openEdit: { editTerm = PlanSheetTarget(termCode: $0) },
                              openAdvisorQuestions: { showAdvisorQuestions = true },
                              openProposal: { proposalRoute = DegreeProposalRoute(messageID: $0) },
                              openFriends: { showFriends = true })
            } else {
                DegreeStartPage(onAudit: startFirstAudit)
            }
        }
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .onAppear {
            state.loadDegreePlanIfNeeded()
#if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-LHFSandboxDemo") { state.installDegreeSandboxDemo() }
#endif
        }
        // Keyed on `hasAudit`, so the reads start the moment the first audit
        // lands as well as on every open after it.
        .task(id: hasAudit) {
            guard hasAudit else { return }
#if DEBUG
            // `-LHFShowSandbox`: open the Sandbox once the degree tab is up.
            if ProcessInfo.processInfo.arguments.contains("-LHFShowSandbox"), route == nil { route = .sandbox }
#endif
            await state.refreshDegreeAudit(force: false)
            await state.ensureAllDegreeAudits()
        }
        // Penn Course Review's numbers for the courses on the plan. Automatic:
        // it types the PennKey only while Duo remembers the phone, at most
        // every ten minutes, and says nothing if it cannot read.
        .task { await refreshCourseReviewsForRoad() }
        .onChange(of: state.degree.history) { _, _ in
            Task { await refreshCourseReviewsForRoad() }
        }
        .onChange(of: hasAudit) { _, arrived in
            guard DegreeIntro.shouldPlay(requested: introRequested,
                                         alreadyPlayed: DegreeIntro.hasPlayed(UserDefaults.lhf),
                                         hasAudit: arrived) else { return }
            introRequested = false
            playIntro()
        }
        .overlay {
            if let intro {
                StairMomentOverlay(variant: intro, position: introPosition, onFinish: { self.intro = nil })
            }
        }
        .navigationDestination(item: $route) { route in
            switch route {
            case .plan: DegreePlanClassesPage()
            case .whatsLeft: DegreeWhatsLeftPage()
            case .sandbox: DegreeSandboxPage()
            }
        }
        .navigationDestination(item: $termRoute) { term in
            DegreeTermPage(termCode: term.termCode, openEdit: { editTerm = PlanSheetTarget(termCode: $0) })
        }
        .navigationDestination(isPresented: $showFriends) {
            // Pushed content does not always inherit the host's environment,
            // and the page's rows open sheets through `friendsUI`.
            FriendsPage()
                .environmentObject(state)
                .environment(\.friendsUI, friendsUI)
        }
        .navigationDestination(item: $proposalRoute) { proposal in
            DegreeProposalPage(messageID: proposal.messageID)
        }
        .sheet(item: $editTerm) { target in
            DegreeSemesterSheet(termCode: target.termCode, editing: true, onPlanTheRest: {
                editTerm = nil
                // A push cannot start while the sheet is still leaving.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    route = .plan
                }
            })
            .environmentObject(state)
        }
        .sheet(isPresented: $showAdvisorQuestions, onDismiss: {
            // The sheet re-runs the planner itself when an answer changed.
            state.degreeAdvisorQuestionsClosed()
        }) {
            // The planner's answer lands in the chat: it shares the history
            // (`degreeAdvisorMessages`).
            DegreeAdvisorQuestionsSheet(onUpdate: {
                state.runDegreePlanner(question: DegreeAdvisorQuestionsSheet.updatePrompt)
            })
            .environmentObject(state)
        }
        // The sign-in page, unless a page or a sheet is up: each presents its own.
        .pathSignInSheet(enabled: route == nil && termRoute == nil && proposalRoute == nil
                         && editTerm == nil && !showAdvisorQuestions && !showFriends)
    }

    /// The start page's button: the student's own ask, so the portal may type
    /// the PennKey. The intro waits for the audit to land.
    private func startFirstAudit() {
        introRequested = true
        Task { await state.refreshDegreeAudit(force: true, userInitiated: true) }
    }

    /// The moment, once: the flag is written as it starts, so a kill mid-way
    /// never plays it twice. The position is computed here, never in `body`.
    private func playIntro() {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let variant = DegreeIntro.variant(voiceOver: StairVoiceOver.isRunning, reduceMotion: reduceMotion)
        DegreeIntro.markPlayed(UserDefaults.lhf)
        guard variant != .none else { return }
        introPosition = state.degreeStairPosition(now: Date(), calendar: calendar)
        intro = variant
    }
}


/// The key to the bars: teal is done, marigold is being taken now, the track
/// is what is left. Added 2026-11-10, when the owner looked at the first real
/// audit on his phone and asked what orange against green meant. Three words,
/// because the bars carry no other explanation and a colour alone is not one.
struct DegreeLegend: View {
    /// Only while some bar on screen draws a planned share or a planned chip.
    var showsPlanned: Bool = false

    var body: some View {
        HStack(spacing: 14) {
            entry(Color.smoothTeal, "done")
            entry(Color.smoothMarigold, "in progress")
            if showsPlanned {
                entry(Color.smoothCobalt, "planned")
            }
            entry(Color.smoothRule, "left")
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func entry(_ colour: Color, _ word: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(colour).frame(width: 8, height: 8)
            Text(word)
                .font(.lhfSans(12))
                .foregroundStyle(Color.smoothMuted)
        }
    }
}

// MARK: - Block

struct DegreeBlockRow: View {
    let block: AuditBlock
    let isExpanded: Bool
    let toggle: () -> Void
    var projection: DegreeProjection = .empty

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) { summary }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isButton)
            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(block.rules) { rule in
                        DegreeRuleRow(rule: rule, depth: 0, blockID: block.id, projection: projection)
                    }
                }
                .padding(.top, 14)
                .transition(.opacity)
            }
        }
        .padding(16)
        .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.smoothRule, lineWidth: 1) }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(DegreeProgressMath.blockTitle(block))
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(DegreeProgressMath.blockCount(block))
                    .font(.lhfMono(12))
                    .foregroundStyle(Color.smoothMuted)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            DegreeBar(shares: DegreeProgressMath.blockShares(block))
        }
        .contentShape(Rectangle())
    }
}

/// Segments on a rule-grey track: met in teal, in progress in marigold, and
/// the planned share in cobalt after them.
struct DegreeBar: View {
    let shares: (met: Double, inProgress: Double)
    var planned: Double = 0

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.smoothRule)
                if planned > 0 {
                    Capsule().fill(Color.smoothCobalt)
                        .frame(width: width * CGFloat(min(1, shares.met + shares.inProgress + planned)))
                }
                Capsule().fill(Color.smoothMarigold)
                    .frame(width: width * CGFloat(min(1, shares.met + shares.inProgress)))
                Capsule().fill(Color.smoothTeal)
                    .frame(width: width * CGFloat(min(1, shares.met)))
            }
        }
        .frame(height: 6)
        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: planned)
        .accessibilityHidden(true)
    }
}

// MARK: - Rule

struct DegreeRuleRow: View {
    let rule: AuditRule
    let depth: Int
    var blockID: String = ""
    var projection: DegreeProjection = .empty

    private var statusWord: String {
        switch rule.status {
        case .met: return "met"
        case .inProgress: return "in progress"
        case .open, .info: return "open"
        }
    }

    private var statusColor: Color {
        switch rule.status {
        case .met: return .smoothTealInk
        case .inProgress: return .smoothMarigoldInk
        case .open, .info: return .smoothMuted
        }
    }

    private var entry: DegreeRuleProjection? {
        projection.rule(blockID: blockID, ruleID: rule.id)
    }

    private var plannedCourses: [PlannedCourse] { entry?.planned ?? [] }

    /// "n of N" only when the audit said how many courses the rule needs.
    /// The planned courses show as cobalt chips under it, not as a count.
    private var countText: String? {
        DegreeProgressMath.ruleCountText(rule)
    }

    var body: some View {
        if DegreeProgressMath.isQuietNote(rule) {
            Text(rule.label.lowercased())
                .font(.lhfSans(12))
                .foregroundStyle(Color.smoothMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, depth == 0 ? 0 : 12)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if !DegreeProgressMath.isLooseCourses(rule) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(rule.label.lowercased())
                            .font(.lhfSans(14, weight: .medium))
                            .foregroundStyle(Color.smoothInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if let countText {
                            Text(countText)
                                .font(.lhfMono(11))
                                .foregroundStyle(Color.smoothMuted)
                        }
                        if rule.status != .info {
                            Text(statusWord)
                                .font(.lhfMono(11, weight: .semibold))
                                .foregroundStyle(statusColor)
                        }
                    }
                }
                chips
                ForEach(rule.children) { child in
                    DegreeRuleRow(rule: child, depth: depth + 1, blockID: blockID, projection: projection)
                }
            }
            .padding(.leading, depth == 0 ? 0 : 12)
        }
    }

    @ViewBuilder
    private var chips: some View {
        let planned = plannedCourses
        let plannedCodes = Set(planned.map { DegreePlanMath.normalizedCode($0.code) })
        if rule.status == .open || rule.status == .info {
            // Courses already counted toward an open rule come first, then
            // the planned ones in cobalt, then the suggestions as ghosts;
            // showing only the advice hid progress. A suggestion the plan
            // already holds is drawn once, as the planned chip.
            let ghosts = rule.advice.filter { !plannedCodes.contains(DegreePlanMath.normalizedCode($0.code)) }
            if !rule.applied.isEmpty || !planned.isEmpty || !ghosts.isEmpty {
                DegreeFlowLayout(spacing: 6) {
                    ForEach(rule.applied) { course in
                        DegreeCourseChip(course: course)
                    }
                    ForEach(Array(planned.enumerated()), id: \.offset) { _, course in
                        DegreePlannedChip(code: course.code)
                    }
                    ForEach(ghosts.prefix(6)) { course in
                        DegreeGhostChip(code: course.code)
                    }
                }
            }
        } else if !rule.applied.isEmpty || !planned.isEmpty {
            DegreeFlowLayout(spacing: 6) {
                ForEach(rule.applied) { course in
                    DegreeCourseChip(course: course)
                }
                ForEach(Array(planned.enumerated()), id: \.offset) { _, course in
                    DegreePlannedChip(code: course.code)
                }
            }
        }
    }
}

struct DegreeCourseChip: View {
    let course: AuditCourse

    var body: some View {
        Text(course.isInProgress ? "\(course.code) · now" : course.code)
            .font(.lhfMono(11))
            .foregroundStyle(courseAccentInk(for: course.code))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(courseAccent(for: course.code).opacity(0.28), in: Capsule())
            .accessibilityLabel(course.isInProgress ? "\(course.code), in progress" : course.code)
    }
}

/// A course Degree Works suggested for an open rule: a dashed outline and
/// muted type, so it never reads as something the student has.
struct DegreeGhostChip: View {
    let code: String

    var body: some View {
        Text(code)
            .font(.lhfMono(11))
            .foregroundStyle(Color.smoothMuted)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .overlay {
                Capsule().strokeBorder(Color.smoothRule, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
            .accessibilityLabel("\(code), could count")
    }
}

/// A course the student has planned against a rule: the ghost chip's metrics
/// in cobalt, so it reads as a sketch and never as something Penn counted.
struct DegreePlannedChip: View {
    let code: String

    var body: some View {
        Text(code)
            .font(.lhfMono(11))
            .foregroundStyle(Color.smoothCobaltInk)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.smoothCobalt.opacity(0.18), in: Capsule())
            .accessibilityLabel("\(code), planned")
    }
}

/// A left-to-right wrapping row; chips are short and numerous, and a
/// horizontal scroller would hide most of them.
struct DegreeFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// The one status line the degree pages show: a read in flight, a Duo push to
/// approve, a sign-in to finish, a failure. A read that worked says nothing:
/// "read today" only restated the page under it. A failure and "tap to sign
/// in to path@penn" retry on a tap, the student's own ask, so the portal may
/// type the PennKey. The words are `DegreeStatus.line`'s, never this view's.
struct DegreeStatusLine: View {
    @EnvironmentObject var state: AppState

    private var retries: Bool {
        switch state.degreeStatus {
        case .failed, .needsPathSignIn: return true
        default: return false
        }
    }

    private var text: String? {
        if case .read = state.degreeStatus { return nil }
        return state.degreeStatus.line(now: Date())
    }

    var body: some View {
        if let text {
            let label = HStack(spacing: 8) {
                if state.degreeStatus == .reading || state.degreeStatus == .waitingForDuo {
                    ProgressView().controlSize(.small)
                }
                Text(text)
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
            }
            if retries {
                Button { Task { await state.refreshDegreeAudit(force: true, userInitiated: true) } } label: { label }
                    .buttonStyle(.plain)
            } else {
                label
            }
        }
    }
}
