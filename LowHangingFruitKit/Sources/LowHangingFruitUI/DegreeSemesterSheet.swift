import SwiftUI
import LowHangingFruitKit

/// One semester of the road, opened by a tap on its row: the courses Penn
/// holds for it (fixed rows), then the student's own planned ones, each with a
/// menu to move it to another future semester or remove it. A menu rather than
/// a drag, so every edit has a tap path. "+ course" opens the add sheet from
/// here, because a sheet cannot present over another presenter's sheet.
///
/// The "fits" lines come from `DegreeContribution.planned`, the model behind
/// the road's planned layer, so a line here and a bar there cannot disagree;
/// the engine's own lines and the approval tag are the table's
/// (`DegreeSemesterTable.engineLines` and `.approvalTag`).
struct DegreeSemesterSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    let termCode: String
    /// The degree tab's edit button opens this sheet in editing mode
    /// (2026-12-11, Olisa: "a sleek edit button ... in case you want to edit
    /// classes specifically ... you could just type in another class"). The
    /// sheet is the same one the road opens, so the move, remove and add rules
    /// are the plan's own; editing mode only changes where an add lands when
    /// this term cannot hold planned courses.
    var editing = false
    /// Editing mode's "plan the rest ›": the host closes the sheet and pushes
    /// Plan Classes, which a sheet cannot do for itself.
    var onPlanTheRest: (() -> Void)? = nil
    /// 2026-12-12 (Olisa: proposed plans can be edited "manually"): when set,
    /// the sheet reads and writes this plan, a saved proposal, instead of the
    /// student's own, and offers the audits it was made against. Nil is the
    /// sheet as it always was; every edit below goes through `edit`, which is
    /// `state`'s own method in that case.
    var proposalEdit: DegreePlanEditing? = nil

    @State private var addTarget: PlanSheetTarget?

    private var planNow: DegreePlan { proposalEdit?.plan() ?? state.degreePlan }
    private var auditsNow: [DegreeLabeledAudit] { proposalEdit?.audits ?? state.degreeAudits }

    /// The term an add lands in: this one while it is ahead, else, in editing
    /// mode, the next fall or spring. The plan keeps no planned course in a
    /// semester that has begun (`DegreeTimeline.columns` drops them), so adding
    /// there would put a class nowhere.
    private func addTerm(_ column: TimelineColumn) -> String {
        column.kind == .future ? termCode : DegreePlanMath.firstPlanTermCode(now: Date())
    }

    /// The audit `DegreeTimeline.columns` looks courses up in. A dual-degree
    /// student's courses are spread over two audits, so with several the first
    /// is copied with every audit's courses merged into it.
    private var lookupAudit: DegreeAudit? {
        let audits = auditsNow
        guard let first = audits.first?.audit else { return state.degree.current }
        if audits.count == 1 { return first }
        return DegreeAudit(
            goals: first.goals, isWhatIf: first.isWhatIf, percentComplete: first.percentComplete,
            degreeLabel: first.degreeLabel, catalogYearLabel: first.catalogYearLabel,
            blocks: first.blocks, courses: DegreeOverall.mergedCourses(audits),
            fetchedAt: first.fetchedAt)
    }

    private var columns: [TimelineColumn] {
        DegreeTimeline.columns(
            history: state.degree.history, plan: planNow, audit: lookupAudit, now: Date())
    }

    var body: some View {
        let all = columns
        let column = all.first { $0.termCode == termCode }
            ?? TimelineColumn(termCode: termCode, kind: .future, taken: [], planned: [])
        let others = all.filter { $0.kind == .future && $0.termCode != termCode }.map(\.termCode)
        let coverage = DegreeContribution.planned(plan: planNow, audits: auditsNow)
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("\(DegreePlanMath.termLabel(termCode)) · \(stateWord(column))")
                        .font(.lhfSerif(28))
                        .foregroundStyle(Color.smoothInk)
                        .accessibilityAddTraits(.isHeader)
                    creditsLine(column)
                    if column.taken.isEmpty && column.planned.isEmpty {
                        Text(column.kind == .future ? "nothing planned yet" : "no classes")
                            .font(.lhfSans(14))
                            .foregroundStyle(Color.smoothMuted)
                    }
                    ForEach(column.taken) { course in
                        takenRow(course)
                    }
                    ForEach(column.planned) { course in
                        plannedRow(course, others: others,
                                   gains: coverage[DegreePlanMath.normalizedCode(course.code)] ?? [])
                    }
                    if state.courseReviewsAvailable, !state.courseReviews.isEmpty,
                       !(column.taken.isEmpty && column.planned.isEmpty) {
                        Text("ratings from penn course review")
                            .font(.lhfSans(11))
                            .foregroundStyle(Color.smoothMuted)
                    }
                    CourseReviewSignInLine(codes: { state.courseReviewCodes(forTerm: termCode) })
                    if editing {
                        editingAdd(column)
                    } else if column.kind == .future {
                        Button { addTarget = PlanSheetTarget(termCode: termCode) } label: {
                            Text("+ course")
                                .font(.lhfSans(14, weight: .semibold))
                                .foregroundStyle(Color.smoothTealInk)
                                .frame(minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
            }
            .background(Color.smoothPaper.ignoresSafeArea())
            // Opening a semester is not an ask to sign in: this read is
            // automatic; the line above "+ course" is the student's own tap.
            .task {
                guard state.courseReviewsAvailable else { return }
                state.loadCourseReviewsIfNeeded()
                await state.refreshCourseReviews(
                    catalogCodes: state.courseReviewCodes(forTerm: termCode), userInitiated: false)
            }
            .navigationTitle("")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("close") { dismiss() }
                }
            }
        }
        .sheet(item: $addTarget) { target in
            DegreePlanAddSheet(termCode: target.termCode, audits: auditsNow, proposalEdit: proposalEdit)
                .environmentObject(state)
        }
        .environmentObject(state)
        .lhfSheetTheme()
    }

    // MARK: Editing mode

    /// The add row of the edit sheet: a field-shaped row that opens the add
    /// sheet, whose own field filters the known list by code or title and still
    /// adds a typed code nothing matches (no new network call for search).
    @ViewBuilder
    private func editingAdd(_ column: TimelineColumn) -> some View {
        let target = addTerm(column)
        VStack(alignment: .leading, spacing: 10) {
            if column.kind != .future {
                Text("this term is penn's record · adds go to \(DegreePlanMath.termLabel(target).lowercased())")
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothMuted)
            }
            Button {
                if let proposalEdit {
                    proposalEdit.write(DegreePlanMath.ensuringTerm(target, in: proposalEdit.plan()))
                } else {
                    state.ensureDegreePlanTerm(target)
                }
                addTarget = PlanSheetTarget(termCode: target)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                    Text("type a class to add")
                        .font(.lhfSans(15))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.smoothMuted)
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.smoothRule, lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("add a class to \(DegreePlanMath.termLabel(target).lowercased())")
            if let onPlanTheRest {
                Button(action: onPlanTheRest) {
                    Text("plan the rest ›")
                        .font(.lhfSans(14, weight: .semibold))
                        .foregroundStyle(Color.smoothInk)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Pieces

    /// The same words the road uses for a term's state.
    private func stateWord(_ column: TimelineColumn) -> String {
        switch column.kind {
        case .past: return "done"
        case .current: return DegreeRoad.stateWord(.now)
        case .future:
            if !column.taken.isEmpty { return DegreeRoad.stateWord(.registered) }
            return column.planned.isEmpty ? DegreeRoad.stateWord(.empty) : DegreeRoad.stateWord(.planned)
        }
    }

    @ViewBuilder
    private func creditsLine(_ column: TimelineColumn) -> some View {
        let credits = DegreeTimeline.credits(column)
        if credits > 0 {
            let over = DegreeSemesterTable.loadIsOver(column)
            DegreeCuFigure(text: DegreeProgressMath.credits(credits), size: 16,
                           tint: over ? Color.smoothTomatoInk : Color.smoothMuted, weight: .medium)
                .accessibilityValue(over ? "over the limit" : "")
        }
    }

    private func codeText(_ code: String) -> some View {
        // 2026-12-11 (Olisa): the code is the Alarm page's class-row sans, in
        // its difficulty band's ink (plain ink while ratings are not showing).
        Text(code)
            .font(.degreeCode(15))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(state.degreeCodeInk(forCode: code))
            .accessibilityLabel(codeLabel(code))
    }

    private func takenRow(_ course: TimelineCourse) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                codeText(course.code)
                if let title = course.title, !title.isEmpty {
                    Text(title.lowercased())
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            reviewLine(course.code)
        }
        .accessibilityElement(children: .combine)
    }

    /// VoiceOver for a code: the band word beside the number, so colour is
    /// never the only signal.
    private func codeLabel(_ code: String) -> String {
        guard let value = state.degreeDifficulty(forCode: code) else { return code }
        return "\(code), difficulty \(CourseReviewText.oneDecimal(value)), \(DegreeDifficultyBand.band(for: value).word)"
    }

    /// Penn Course Review's own figures for a course, one muted line, shown
    /// as they are. Since 2026-12-11 the code above carries the band colour;
    /// this line stays Penn's numbers in the small mono caption.
    @ViewBuilder
    private func reviewLine(_ code: String) -> some View {
        if let line = state.courseReviewLine(for: code) {
            Text(line)
                .font(.lhfMono(11))
                .foregroundStyle(Color.smoothMuted)
        }
    }

    private func plannedRow(_ course: PlannedCourse, others: [String], gains: [DegreeGain]) -> some View {
        let engineLines = DegreeSemesterTable.engineLines(course)
        let lines = engineLines.isEmpty ? DegreeSemesterTable.fitLines(gains) : engineLines
        let tag = DegreeSemesterTable.approvalTag(course.approval)
        let pickLabel = course.pickLabel.flatMap { $0.isEmpty ? nil : $0 }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                codeText(course.code)
                if let title = course.title, !title.isEmpty {
                    Text(title.lowercased())
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Menu {
                    if !others.isEmpty {
                        Menu("move to") {
                            ForEach(others, id: \.self) { target in
                                Button(DegreePlanMath.termLabel(target)) {
                                    if let proposalEdit {
                                        proposalEdit.write(DegreePlanMath.moving(
                                            courseCode: course.code, to: target, before: nil, in: proposalEdit.plan()))
                                    } else {
                                        state.movePlannedCourse(code: course.code, to: target, before: nil)
                                    }
                                }
                            }
                        }
                    }
                    Button("remove", role: .destructive) {
                        if let proposalEdit {
                            proposalEdit.write(DegreePlanMath.removing(
                                courseCode: course.code, from: termCode, in: proposalEdit.plan()))
                        } else {
                            state.removePlannedCourse(code: course.code, from: termCode)
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.smoothMuted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("options for \(course.code)")
            }
            if let tag {
                Text(tag)
                    .degreeLabel(10)
                    .foregroundStyle(Color.smoothGrapeInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.smoothGrape.opacity(0.22), in: Capsule())
            }
            if !lines.isEmpty {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.lhfSans(12))
                        .foregroundStyle(Color.smoothMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if let pickLabel {
                Text("your pick · \(pickLabel)")
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            reviewLine(course.code)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.smoothRule.opacity(0.72), lineWidth: 1)
        }
    }
}
