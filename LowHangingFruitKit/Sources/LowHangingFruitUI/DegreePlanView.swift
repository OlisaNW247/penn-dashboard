import SwiftUI
import LowHangingFruitKit

/// The add sheet and its target. This file was the plan tab
/// (`DegreePlanView`, a summary line over the sideways semester table) until
/// 2026-12-09; nothing had drawn that tab since the road replaced the tabs on
/// 2026-11-27, and the degree redesign deleted it. The add sheet is opened
/// from the semester sheet and from the road's "room for n more" row.

/// What the add sheet is open for: the semester it will add to.
struct PlanSheetTarget: Identifiable {
    let termCode: String
    var id: String { termCode }
}

/// The add sheet: type any course code, or tap a course that counts toward a
/// requirement still open. Until 2026-11-13 this sheet listed Penn's options in
/// Penn's order and nothing in it ranked, filtered or suggested; the owner
/// reversed that ("it should guide you and only recommend courses that
/// contribute to your degree. classes that contribute to a higher percentage
/// of completion to your degrees should be highlighted differently"). So the
/// list is now ordered by how much each course raises the degree estimate, and
/// a course that raises it by more than half a point carries that figure.
///
/// What survives from before: every course offered is still one Penn itself
/// lists as an option of a requirement that still has room, the percent is this
/// app's own estimate (the one the ring labels "with plan", never Penn's), and
/// typing any code still works. A typed course that counts nowhere is added all
/// the same; the line under the field only says what it would do. The list is
/// computed once when the sheet opens, in `.task`, and not in `body`: it runs
/// one projection per candidate and a requirement can list hundreds of courses.
struct DegreePlanAddSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    let termCode: String
    /// The audits the table behind the sheet is drawn against, so a what-if's
    /// open requirements are the ones offered while a what-if is showing.
    let audits: [DegreeLabeledAudit]
    /// A saved proposal's plan to read and write instead of the student's own
    /// (2026-12-12); nil is the sheet as it was.
    var proposalEdit: DegreePlanEditing? = nil

    @State private var typed = ""
    @State private var credits = 1.0

    private var plan: DegreePlan { proposalEdit?.plan() ?? state.degreePlan }

    private func add(code: String, title: String?, credits: Double) {
        if let proposalEdit {
            let course = PlannedCourse(code: DegreePlanMath.normalizedCode(code), title: title, credits: credits)
            proposalEdit.write(DegreePlanMath.adding(course, to: termCode, in: proposalEdit.plan()))
        } else {
            state.addPlannedCourse(code: code, title: title, credits: credits, to: termCode)
        }
    }

    private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var termIsFull: Bool {
        guard let term = plan.terms.first(where: { $0.termCode == termCode }) else { return true }
        return term.courses.count >= DegreePlanMath.maxCoursesPerTerm
    }

    private var canAdd: Bool {
        !trimmed.isEmpty && !termIsFull && !DegreePlanMath.isPlanned(trimmed, in: plan)
    }

    @State private var suggestions: [DegreeSuggestion] = []
    /// The record's view of what is taken, built in `.task` (never in `body`).
    @State private var taken: DegreeTaken = .empty
    /// The typed code the student has been warned about; a second tap on "add"
    /// for the same code goes through (a retake is real).
    @State private var warnedCode: String?
    /// `filtered` laid out per degree; recomputed in `.task`, never in `body`.
    @State private var groups: [DegreeSuggestionGroup] = []

    /// Case-insensitive, spaces ignored on both sides, so "cis12" finds "CIS 1200".
    nonisolated static func matches(_ suggestion: DegreeSuggestion, query: String) -> Bool {
        let needle = query.lowercased().replacingOccurrences(of: " ", with: "")
        if needle.isEmpty { return true }
        let code = suggestion.course.code.lowercased().replacingOccurrences(of: " ", with: "")
        if code.contains(needle) { return true }
        let title = (suggestion.course.title ?? "").lowercased().replacingOccurrences(of: " ", with: "")
        return title.contains(needle)
    }

    /// The muted line under a suggestion for one requirement it counts toward.
    nonisolated static func gainLine(_ gain: DegreeGain) -> String {
        let requirement = gain.requirement.lowercased()
        if gain.degreeLabel.isEmpty { return requirement }
        return "\(gain.degreeLabel) · \(requirement)"
    }

    private var filtered: [DegreeSuggestion] {
        if trimmed.isEmpty { return suggestions }
        return suggestions.filter { Self.matches($0, query: trimmed) }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text(DegreePlanMath.termLabel(termCode))
                    .font(.lhfSerif(28))
                    .foregroundStyle(Color.smoothInk)
                    .accessibilityAddTraits(.isHeader)
                entryRow
                takenLine
                typedNote
                options
                CourseReviewSignInLine(codes: { suggestions.map { $0.course.code } })
            }
            .task {
                // 2026-12-11: a class on the record is never in the list, under
                // its own code or an alias (`DegreeTaken`).
                taken = state.degreeTaken(audits: audits)
                suggestions = DegreeContribution.suggestions(
                    plan: plan, audits: audits, history: state.degree.history,
                    reviews: state.courseReviews)
                groups = DegreeContribution.grouped(filtered, audits: audits)
                // Penn Course Review's figures for what the list offers. Opening
                // a sheet is not an ask to sign in: this read is automatic and
                // stops at Penn's form; the line under the list is the student's
                // own tap. The list, its order and the badges do not depend on
                // the answer.
                if state.courseReviewsAvailable {
                    state.loadCourseReviewsIfNeeded()
                    await state.refreshCourseReviews(
                        catalogCodes: suggestions.map { $0.course.code }, userInitiated: false)
                }
            }
            .task(id: trimmed) {
                groups = DegreeContribution.grouped(filtered, audits: audits)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.smoothPaper.ignoresSafeArea())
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
        .environmentObject(state)
        .lhfSheetTheme()
#if os(iOS)
        .presentationDetents([.medium, .large])
#endif
    }

    // MARK: Typed entry

    private var entryRow: some View {
        HStack(spacing: 10) {
            TextField("course code", text: $typed)
                .font(.lhfSans(14))
                .textFieldStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.smoothSurface.opacity(0.58), in: Capsule())
                .overlay { Capsule().stroke(Color.smoothRule.opacity(0.72), lineWidth: 1.25) }
                .onSubmit { addTyped() }
#if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
#endif
            DegreeCuFigure(text: DegreeProgressMath.credits(credits), size: 15,
                           tint: Color.smoothMuted, weight: .medium)
                .fixedSize()
            Stepper(value: $credits, in: 0.5...4, step: 0.5) { EmptyView() }
                .labelsHidden()
                .accessibilityLabel("credits")
            Button { addTyped() } label: {
                Text(typedIsTaken && warnedCode == typedKey ? "add anyway" : "add")
                    .font(.lhfSans(14, weight: .semibold))
                    .foregroundStyle(canAdd ? Color.smoothInk : Color.smoothMuted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Color.smoothSurface, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
        }
    }

    private var typedKey: String { DegreePlanMath.normalizedCode(trimmed) }

    private var typedIsTaken: Bool { !trimmed.isEmpty && taken.contains(trimmed) }

    /// One short line under the field; it never blocks (retakes are real).
    @ViewBuilder
    private var takenLine: some View {
        if typedIsTaken {
            Text(taken.isRegisteredOnly(trimmed)
                 ? "you're registered for this · add anyway"
                 : "you've taken this · add anyway")
                .font(.lhfSans(12))
                .foregroundStyle(Color.smoothMuted)
        }
    }

    private func addTyped() {
        guard canAdd else { return }
        if typedIsTaken, warnedCode != typedKey {
            warnedCode = typedKey
            return
        }
        add(code: trimmed, title: nil, credits: credits)
        dismiss()
    }

    // MARK: Penn's open options

    /// What a typed code would do, so the student can still add anything but
    /// knows whether it moves the estimate. Two projections per degree: cheap
    /// enough for `body`.
    @ViewBuilder
    private var typedNote: some View {
        // Only once nothing in the list matches what was typed: a note under a
        // half-typed "cis" would call the prefix itself a course that counts
        // nowhere while the matches sit right below it. And with no audit read
        // there is nothing to judge a code against.
        if !trimmed.isEmpty, canAdd, !audits.isEmpty, filtered.isEmpty {
            let typedGains = DegreeContribution.gains(
                for: trimmed, credits: credits, plan: plan, audits: audits)
            if typedGains.isEmpty {
                Text("not on an open requirement")
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothMuted)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(typedGains.prefix(2).enumerated()), id: \.offset) { _, gain in
                        Text(Self.gainLine(gain))
                            .font(.lhfSans(12))
                            .foregroundStyle(Color.smoothCobaltInk)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var options: some View {
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("counts toward your degree")
                    .font(.lhfSans(13, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups) { group in
                            if !group.title.isEmpty {
                                Text(group.title)
                                    .font(.lhfSans(12, weight: .semibold))
                                    .foregroundStyle(Color.smoothMuted)
                                    .padding(.top, 10)
                            }
                            ForEach(group.suggestions) { suggestion in
                                suggestionRow(suggestion)
                                Divider().overlay(Color.smoothRule.opacity(0.6))
                            }
                        }
                    }
                }
            }
        }
    }

    private func badge(_ suggestion: DegreeSuggestion, text: String) -> some View {
        let both = suggestion.gains.count >= 2
        return Text(text)
            .degreeLabel(11)
            .foregroundStyle(both ? Color.smoothInk : Color.smoothCobaltInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(both ? Color.smoothCobalt : Color.smoothCobalt.opacity(0.18), in: Capsule())
    }

    private func suggestionRow(_ suggestion: DegreeSuggestion) -> some View {
        Button { choose(suggestion.course) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(suggestion.course.code)
                        .font(.degreeCode(15))
                        .foregroundStyle(state.degreeCodeInk(forCode: suggestion.course.code))
                    if let title = suggestion.course.title, !title.isEmpty {
                        Text(title.lowercased())
                            .font(.lhfSans(14))
                            .foregroundStyle(Color.smoothMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if let value = suggestion.course.credits {
                        DegreeCuFigure(text: DegreeProgressMath.credits(value), size: 14,
                                       tint: Color.smoothMuted, weight: .medium)
                    }
                    if let text = DegreeProgressMath.gainBadge(suggestion.points) {
                        badge(suggestion, text: text)
                    }
                }
                ForEach(Array(suggestion.gains.prefix(2).enumerated()), id: \.offset) { _, gain in
                    Text(Self.gainLine(gain))
                        .font(.lhfSans(11))
                        .foregroundStyle(Color.smoothMuted)
                        .lineLimit(1)
                }
                if let line = state.courseReviewLine(for: suggestion.course.code) {
                    Text(line)
                        .font(.lhfMono(11))
                        .foregroundStyle(Color.smoothMuted)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(termIsFull)
    }

    private func choose(_ option: AdviceCourse) {
        guard !termIsFull else { return }
        add(code: option.code, title: option.title, credits: option.credits ?? 1)
        dismiss()
    }
}
