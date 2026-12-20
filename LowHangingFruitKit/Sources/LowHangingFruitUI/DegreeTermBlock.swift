import SwiftUI
import LowHangingFruitKit

// The block views degree mode opens on (Olisa, 2026-12-11): "current sem, next
// sem and full schedule ... all in a block view". Restyled the same day after
// he saw it: "Right now the dashboard is yellow. I don't know how I feel about
// that ... It is also no longer going to be in a bubble". So the term is plain
// type on the paper ground with hairline rules between the classes, and the
// full schedule's small blocks are neutral (card fill, hairline outline, the
// current term in ink); no yellow anywhere in this file. One shared `DegreeTermBlock`
// draws a semester in the three places it appears: the current-sem and
// next-sem views of the hub, and the single-term page a full-schedule block
// pushes. The arithmetic is `DegreeTermSummary` (Kit, pure); nothing here
// scans the plan in `body`: the board is built in a `.task`/`onChange` and held
// in state.

/// The three views the hub switches between, in order.
enum DegreeHubView: String, CaseIterable, Identifiable {
    case currentSem, nextSem, fullSchedule

    var id: String { rawValue }

    var label: String {
        switch self {
        case .currentSem: return "current sem"
        case .nextSem: return "next sem"
        case .fullSchedule: return "full schedule"
        }
    }
}

/// What a full-schedule block pushes: one semester's page.
struct DegreeTermRoute: Hashable, Identifiable {
    let termCode: String
    var id: String { termCode }
}

/// The hub's three views, computed together.
struct DegreeTermBoard: Equatable {
    var current: DegreeTermSummary
    var next: DegreeTermSummary
    var all: [DegreeTermSummary]

    static let empty = DegreeTermBoard(
        current: DegreeTermSummary(termCode: "", kind: .current, rows: []),
        next: DegreeTermSummary(termCode: "", kind: .future, rows: []),
        all: [])
}

extension AppState {
    /// Whether the difficulty column is drawn at all: real data needs the
    /// reviews feature to be available (`courseReviewsAvailable`); the demo
    /// and preview draw invented numbers so the simulator shows the design.
    var degreeShowsDifficulty: Bool {
        courseReviewsAvailable || (isUsingFixtureData && FeatureFlags.courseReviews && degreeFeatureAvailable)
    }

    /// The reviews the blocks read: the cached index, or the invented sample
    /// set in preview and demo.
    var degreeReviewIndex: [String: CourseReview] {
        if isUsingFixtureData { return SampleData.courseReviews() }
        return degreeShowsDifficulty ? courseReviews : [:]
    }

    func degreeTermBoard(now: Date = Date()) -> DegreeTermBoard {
        let columns = courseReviewColumns()
        let reviews = degreeReviewIndex
        return DegreeTermBoard(
            current: DegreeTermSummary.current(columns: columns, reviews: reviews, now: now),
            next: DegreeTermSummary.next(columns: columns, reviews: reviews, now: now),
            all: DegreeTermSummary.fullSchedule(columns: columns, reviews: reviews, now: now))
    }

    func degreeTermSummary(_ termCode: String, now: Date = Date()) -> DegreeTermSummary {
        DegreeTermSummary.term(
            termCode, columns: courseReviewColumns(), reviews: degreeReviewIndex, now: now)
    }
}

/// One semester, flat on the page: its name on the left and, on the right, one
/// line "3 cu · 3.3" (2026-12-12, Olisa's declutter: "less cluttered and a lot
/// more minimalist"); then a row per class between hairline rules, the code
/// alone on one line. A planned class is drawn lighter, never with the word
/// (`DegreeRowWeight`); a tap on a row opens one quiet line under it with the
/// title and the state in words, one row at a time. The cu column exists only
/// when some class is not 1 cu, and prints only the figures that are not 1.
/// `newCodes` marks a course the proposal page says is new, with a quiet dot.
struct DegreeTermBlock: View {
    let summary: DegreeTermSummary
    let showsDifficulty: Bool
    var newCodes: Set<String> = []
    /// A small share glyph beside the term name: the current semester's card
    /// for stories and group chats (friends growth). Drawn only while friends
    /// is on and the term has classes.
    var sharesSchedule = false

    /// The row whose detail line is open; local, never remembered.
    @State private var openRowID: String?
    /// Friends (direction C): who took each class in this term, from the one
    /// `took` call made in `.task`. Empty, and never loaded, while friends is
    /// off (`friendsUI.isOn`).
    @Environment(\.friendsUI) private var friendsUI
    @State private var friendCounts: [String: Int] = [:]

    var body: some View {
        let over = DegreeTimeline.isOverLimit(termCode: summary.termCode, credits: summary.credits)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.name)
                    .font(.lhfSerif(26))
                    .foregroundStyle(Color.smoothInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                if sharesSchedule, friendsUI.isOn, !summary.rows.isEmpty {
                    FriendsScheduleShareButton(termCode: summary.termCode, codes: summary.rows.map(\.code)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.smoothCobaltInk)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(FriendsCopy.shareSchedule)
                }
                Spacer(minLength: 8)
                DegreeCuDifficultyLine(
                    summary: summary, showsDifficulty: showsDifficulty, size: 16,
                    creditsTint: over ? Color.smoothTomatoInk : Color.smoothInk)
            }
            // No colour key (2026-12-12, Olisa: "remove the easy moderate
            // hard color labelling"). The colours stay; the number beside
            // each class says what its colour means.
            if summary.isEmpty {
                Text("nothing here yet")
                    .font(.lhfSans(14))
                    .foregroundStyle(Color.smoothMuted)
            } else {
                VStack(spacing: 0) {
                    columnHeads
                    Divider().overlay(Color.smoothRule)
                    ForEach(Array(summary.rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider().overlay(Color.smoothRule.opacity(0.6)) }
                        rowView(row)
                    }
                    Divider().overlay(Color.smoothRule)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: friendsUI.isOn ? summary.rows.map(\.code) : []) {
            guard friendsUI.isOn, !summary.rows.isEmpty else { friendCounts = [:]; return }
            friendCounts = Self.friendCounts(from: await friendsUI.loadTook(summary.rows.map(\.code)))
        }
    }

    /// Distinct people per normalised code, those who took it and those in it now.
    static func friendCounts(from courses: [FriendsTookCourse]) -> [String: Int] {
        var out: [String: Int] = [:]
        for course in courses {
            let ids = Set(course.took.map(\.id)).union(course.taking.map(\.id))
            if !ids.isEmpty { out[course.code] = ids.count }
        }
        return out
    }

    /// Fixed widths, so the heads sit exactly over their figures.
    static let cuColumn: CGFloat = 34
    static let difficultyColumn: CGFloat = 70

    /// "cu" and "difficulty" as the table's column heads (2026-12-12, Olisa:
    /// "CU and difficulty should be headers of the table instead of
    /// represented on every line"). The small mono label of the Alarm page.
    /// "cu" is a head only while the column is drawn.
    @ViewBuilder
    private var columnHeads: some View {
        if summary.showsCreditColumn || showsDifficulty {
            HStack(spacing: 10) {
                Spacer(minLength: 6)
                if summary.showsCreditColumn {
                    Text("cu")
                        .degreeCaption(10)
                        .frame(width: Self.cuColumn, alignment: .trailing)
                }
                if showsDifficulty {
                    Text("difficulty")
                        .degreeCaption(10)
                        .frame(width: Self.difficultyColumn, alignment: .trailing)
                }
            }
            .foregroundStyle(Color.smoothMuted)
            .padding(.bottom, 6)
            .accessibilityHidden(true)
        }
    }

    private func rowView(_ row: DegreeTermRow) -> some View {
        let isNew = newCodes.contains(DegreePlanMath.normalizedCode(row.code))
        let planned = row.state.isPlanned
        let dim = DegreeRowWeight.opacity(planned: planned)
        let isOpen = openRowID == row.id
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { openRowID = isOpen ? nil : row.id }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    HStack(spacing: 6) {
                        Text(row.code)
                            .font(.degreeCode(15, planned: planned))
                            .foregroundStyle(showsDifficulty ? DegreeDifficultyBand.band(for: row.difficulty).ink : Color.smoothInk)
                            .opacity(dim)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if isNew {
                            Circle()
                                .fill(Color.smoothGrape)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                        }
                    }
                    Spacer(minLength: 6)
                    if summary.showsCreditColumn {
                        Text(DegreeTermSummary.rowCreditsText(row.credits))
                            .font(.degreeValue(15, weight: .medium))
                            .foregroundStyle(Color.smoothMuted)
                            .frame(width: Self.cuColumn, alignment: .trailing)
                    }
                    if showsDifficulty {
                        Text(DegreeTermSummary.difficultyText(row.difficulty))
                            .font(.degreeValue(18, weight: DegreeRowWeight.valueWeight(planned: planned)))
                            .foregroundStyle(DegreeDifficultyBand.band(for: row.difficulty).ink)
                            .opacity(dim)
                            .frame(width: Self.difficultyColumn, alignment: .trailing)
                    }
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(rowLabel(row, isNew: isNew))
            .accessibilityHint(isOpen ? "hides the title" : "shows the title")
            .overlay(alignment: .trailing) { friendsGlyph(row) }
            if isOpen {
                Text([row.title?.lowercased(), row.state.word].compactMap { $0 }
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothMuted)
                    .lineLimit(2)
                    .padding(.bottom, 9)
                    .accessibilityHidden(true)
            }
        }
    }

    /// A small people glyph and count before the difficulty figure; a tap
    /// opens the class sheet in "took it" mode. Laid over the row, right of
    /// the figures, so nothing in the row moves.
    @ViewBuilder
    private func friendsGlyph(_ row: DegreeTermRow) -> some View {
        if friendsUI.isOn, let key = FriendsCourseCode.normalize(row.code), let count = friendCounts[key], count > 0 {
            let inset = (showsDifficulty ? Self.difficultyColumn + 10 : 0)
                + (summary.showsCreditColumn ? Self.cuColumn + 10 : 0)
            Button { friendsUI.openClass(row.code, .tookIt) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "person.2.fill").font(.system(size: 11))
                    Text("\(count)").font(.lhfSans(13, weight: .bold))
                }
                .foregroundStyle(Color.smoothCobaltInk)
                .frame(minWidth: 44, minHeight: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, inset)
            .accessibilityLabel(FriendsCopy.friendsTookClass(count))
            .accessibilityHint("opens this class")
        }
    }

    /// The title and the state are always in the VoiceOver label, open or not.
    private func rowLabel(_ row: DegreeTermRow, isNew: Bool) -> String {
        var parts = [row.code]
        if let title = row.title, !title.isEmpty { parts.append(title) }
        if let word = row.state.word { parts.append(word) }
        if let credits = row.credits { parts.append("\(DegreePlanSummary.creditsText(credits)) cu") }
        if showsDifficulty {
            parts.append(row.difficulty.map {
                "difficulty \(CourseReviewText.oneDecimal($0)), \(DegreeDifficultyBand.band(for: $0).word)"
            } ?? "difficulty unknown")
        }
        if isNew { parts.append("new in this proposal") }
        return parts.joined(separator: ", ")
    }
}

/// The full schedule: two columns of smaller blocks, one per semester. A tap
/// opens that semester. Neutral: the card fill with a hairline outline; the
/// current term is drawn with an ink outline and "now", a term holding only
/// planned classes with its name in the lighter weight. Every finished term is
/// folded into one muted "done" block at the start (2026-12-12, Olisa's
/// declutter); a tap on it unfolds them in place and folds them again.
struct DegreeFullSchedule: View {
    let summaries: [DegreeTermSummary]
    let showsDifficulty: Bool
    let open: (String) -> Void

    @State private var doneOpen = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        if summaries.isEmpty {
            Text("nothing here yet")
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothMuted)
        } else {
            let fold = DegreeScheduleFold(summaries)
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: columns, spacing: 12) {
                    if let doneText = fold.pastCreditsText {
                        Button { withAnimation(.easeOut(duration: 0.2)) { doneOpen.toggle() } } label: {
                            doneBlock(doneText)
                        }
                        .buttonStyle(DegreePressStyle())
                        .accessibilityLabel("done, \(doneText), \(fold.past.count) finished semesters")
                        .accessibilityValue(doneOpen ? "shown" : "folded")
                        if doneOpen {
                            ForEach(fold.past) { summary in termButton(summary) }
                        }
                    }
                    ForEach(fold.upcoming) { summary in termButton(summary) }
                }
            }
        }
    }

    private func termButton(_ summary: DegreeTermSummary) -> some View {
        Button { open(summary.termCode) } label: { small(summary) }
            .buttonStyle(DegreePressStyle())
            .accessibilityLabel(label(summary))
    }

    private func doneBlock(_ credits: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("done")
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
                Spacer(minLength: 4)
                Image(systemName: doneOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
            }
            Text(credits)
                .font(.degreeValue(14, weight: .medium))
                .foregroundStyle(Color.smoothMuted)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .background(Color.v2Card.opacity(0.6), in: shape)
        .overlay { shape.stroke(Color.smoothRule.opacity(0.8), lineWidth: 1) }
        .contentShape(shape)
    }

    private func small(_ summary: DegreeTermSummary) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let past = summary.kind == .past
        let current = summary.kind == .current
        let over = DegreeTimeline.isOverLimit(termCode: summary.termCode, credits: summary.credits)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.name)
                    .font(.lhfSans(15, weight: summary.isPlannedOnly && !past ? .regular : .semibold))
                    .foregroundStyle(past ? Color.smoothMuted : Color.smoothInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if current {
                    Text("now")
                        .degreeLabel(10)
                        .foregroundStyle(Color.smoothInk)
                }
            }
            DegreeCuDifficultyLine(
                summary: summary, showsDifficulty: showsDifficulty, size: 14,
                creditsTint: over ? Color.smoothTomatoInk : (past ? Color.smoothMuted : Color.smoothInk),
                weight: .medium)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .background(Color.v2Card, in: shape)
        .overlay {
            shape.stroke(current ? Color.smoothInk : Color.smoothRule.opacity(0.8),
                         lineWidth: current ? 1.5 : 1)
        }
        .contentShape(shape)
    }

    private func label(_ summary: DegreeTermSummary) -> String {
        var parts = [summary.name]
        let line = DegreeCuDifficultyLine.label(summary, showsDifficulty: showsDifficulty)
        if !line.isEmpty { parts.append(line) }
        if summary.kind == .current { parts.append("current semester") }
        return parts.joined(separator: ", ")
    }
}

/// The small pencil under the schedule: a 30pt round button, neutral fill,
/// with no text beside it (Olisa, 2026-12-11; made smaller and quieter on
/// 2026-12-12 when "what's left" moved up beside the sandbox button).
struct DegreeEditButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .frame(width: 30, height: 30)
                .background(Color.v2Card, in: Circle())
                .overlay { Circle().stroke(Color.smoothRule, lineWidth: 1) }
                .frame(width: 44, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("edit")
    }
}

/// The page a full-schedule block pushes: the same flat term, alone, with the
/// same edit button.
struct DegreeTermPage: View {
    @EnvironmentObject var state: AppState
    let termCode: String
    let openEdit: (String) -> Void

    @State private var summary: DegreeTermSummary?

    var body: some View {
        let shown = summary ?? DegreeTermSummary(termCode: termCode, kind: .future, rows: [])
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                DegreeTermBlock(summary: shown, showsDifficulty: state.degreeShowsDifficulty)
                HStack {
                    Spacer()
                    DegreeEditButton { openEdit(termCode) }
                }
                CourseReviewSignInLine(codes: { state.courseReviewCodes(forTerm: termCode) })
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task { await reload() }
        .onChange(of: state.degreePlan) { _, _ in Task { await reload() } }
        .onChange(of: state.degree.history) { _, _ in Task { await reload() } }
        .onChange(of: state.courseReviews) { _, _ in Task { await reload() } }
    }

    @MainActor private func reload() async {
        summary = state.degreeTermSummary(termCode)
        guard state.courseReviewsAvailable else { return }
        state.loadCourseReviewsIfNeeded()
        // Automatic, like the semester sheet's: opening a page never asks to sign in.
        await state.refreshCourseReviews(
            catalogCodes: state.courseReviewCodes(forTerm: termCode), userInitiated: false)
    }
}
