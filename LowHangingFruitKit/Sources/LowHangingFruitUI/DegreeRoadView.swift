import SwiftUI
import LowHangingFruitKit

/// The semesters, as a vertical road, from the ones behind the student (folded
/// into one stop) to the finish. "Plan Classes" (`DegreePlanClassesPage`)
/// draws it under its planner button.
///
/// Every state is a shape and a word, never a colour alone: done is a filled
/// teal tick, now a filled marigold dot, registered a half-filled one, planned
/// a dashed cobalt ring, an empty term a plain ring, the finish a flag on ink,
/// and the advisor's questions a grape "?". All the arithmetic is the Kit's
/// (`DegreeRoad`, `AppState.degreeRoad`); this view only draws it, and every
/// edit has a tap path (a semester opens a sheet with menus; nothing needs a
/// drag).
///
/// A row carries one number, the term's load in course units. Until
/// 2026-12-09 it also carried the class count and Penn Course Review's summed
/// workload, and the road sat under a 40pt finish-term headline, the
/// degrees' bars, a what-if banner and an earlier-finish line; Marco cut the
/// page to what it is for ("there's so much slop, and there's so much text").
/// The finish term is still on the road, as its last stop. Penn Course
/// Review's numbers are still read and shown per course in the semester sheet.
///
/// The sheets this opens belong to the host, which is handed closures: a sheet
/// cannot present over another presenter's sheet.
struct DegreeRoadView: View {
    @EnvironmentObject var state: AppState

    let openSemester: (String) -> Void
    let openAdd: (String) -> Void
    /// Opens the advisor questions sheet.
    let openAdvisor: () -> Void

    @State private var doneExpanded = false

    var body: some View {
        let road = state.degreeRoad
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(road.stops) { stop in
                stopRow(stop)
                // Only "room for n more" hangs off a stop: "plan the rest" is
                // the page's own button, and the advisor is a stop of its own.
                if road.nextStepStopID == stop.id, let step = road.nextStep, case .room = step {
                    callout(step)
                }
            }
            addSemesterRow
        }
        .background(alignment: .topLeading) {
            Rectangle()
                .fill(Color.smoothRule)
                .frame(width: 2)
                .padding(.leading, 13)
                .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private func stopRow(_ stop: DegreeRoadStop) -> some View {
        switch stop.kind {
        case .done(let termCodes, _):
            VStack(alignment: .leading, spacing: 0) {
                row(dot: .done) {
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { doneExpanded.toggle() }
                    } label: {
                        HStack(spacing: 8) {
                            Text(doneTitle(termCodes.count))
                                .font(.lhfSans(15, weight: .semibold))
                                .foregroundStyle(Color.smoothInk)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.smoothMuted)
                                .rotationEffect(.degrees(doneExpanded ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(doneTitle(termCodes.count))
                    .accessibilityHint(doneExpanded ? "hides them" : "lists them")
                }
                if doneExpanded {
                    ForEach(termCodes, id: \.self) { code in
                        Button { openSemester(code) } label: {
                            HStack(spacing: 8) {
                                Text(DegreePlanMath.termLabel(code))
                                    .font(.lhfSans(14))
                                    .foregroundStyle(Color.smoothInk)
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.smoothMuted)
                            }
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 40)
                        .accessibilityLabel("\(DegreePlanMath.termLabel(code)), done")
                    }
                }
            }
        case .term(let termCode, let termState, _, let credits, let overLimit, let isFinish):
            row(dot: isFinish ? .finish : look(for: termState)) {
                termContent(termCode: termCode, termState: termState, credits: credits,
                            overLimit: overLimit, isFinish: isFinish)
            }
        case .advisor(let open, _):
            row(dot: .advisor) {
                Button { openAdvisor() } label: {
                    HStack(spacing: 8) {
                        Text(open > 0 ? "ask your advisor · \(open)" : "advisor · all answered")
                            .font(.lhfSans(15, weight: .semibold))
                            .foregroundStyle(Color.smoothGrapeInk)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.smoothMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open > 0 ? "ask your advisor, \(open) open" : "advisor, all answered")
            }
        }
    }

    private func doneTitle(_ count: Int) -> String {
        count == 1 ? "1 semester done" : "\(count) semesters done"
    }

    private func look(for termState: DegreeRoadTermState) -> DegreeRoadDot.Look {
        switch termState {
        case .now: return .now
        case .registered: return .registered
        case .planned: return .planned
        case .empty: return .empty
        }
    }

    private func termContent(termCode: String, termState: DegreeRoadTermState,
                             credits: Double, overLimit: Bool, isFinish: Bool) -> some View {
        let word = isFinish ? "finish" : DegreeRoad.stateWord(termState)
        let showCredits = credits > 0
        let creditsText = "\(DegreePlanSummary.creditsText(credits)) cu"
        return Button { openSemester(termCode) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(DegreePlanMath.termLabel(termCode))
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                Text(word)
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
                Spacer(minLength: 8)
                if showCredits {
                    DegreeCuFigure(text: DegreePlanSummary.creditsText(credits), size: 14,
                                   tint: overLimit ? Color.smoothTomatoInk : Color.smoothMuted,
                                   weight: overLimit ? .semibold : .medium)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showCredits
            ? "\(DegreePlanMath.termLabel(termCode)), \(word), \(creditsText)"
            : "\(DegreePlanMath.termLabel(termCode)), \(word)")
        .accessibilityValue(showCredits && overLimit ? "over the limit" : "")
        .accessibilityHint("opens the semester")
    }

    /// One road row: the dot column, then the content.
    private func row<Content: View>(dot: DegreeRoadDot.Look, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            DegreeRoadDot(look: dot)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            content()
                .padding(.vertical, 4)
                .frame(minHeight: 28, alignment: .center)
        }
        .padding(.vertical, 6)
    }

    // MARK: Next step

    /// "room for 1 more" with its "+ add", under the semester it is about.
    @ViewBuilder
    private func callout(_ step: DegreeRoadNextStep) -> some View {
        if case .room(let termCode, _) = step {
            HStack(spacing: 10) {
                Text(DegreeRoad.nextStepText(step))
                    .font(.lhfSans(13, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                Spacer(minLength: 8)
                Button { openAdd(termCode) } label: {
                    Text("+ add")
                        .font(.lhfSans(13, weight: .semibold))
                        .foregroundStyle(Color.smoothInk)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(Color.smoothCobalt, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.smoothCobalt.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.leading, 40)
            .padding(.bottom, 6)
        }
    }

    private var addSemesterRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.smoothMuted)
                .frame(width: 22, height: 22)
                .background(Color.smoothPaper, in: Circle())
                .overlay { Circle().stroke(Color.smoothRule, lineWidth: 1.5) }
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            Button { state.addPlanTerm() } label: {
                Text("+ semester")
                    .font(.lhfSans(14, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                    .frame(minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(state.degreePlan.terms.count >= DegreePlanMath.maxTerms)
        }
        .padding(.vertical, 6)
    }
}

/// The dot on the road. Each look is a different shape as well as a different
/// colour, so no state rests on colour alone.
struct DegreeRoadDot: View {
    enum Look { case done, now, registered, planned, empty, finish, advisor }

    let look: Look

    private let size: CGFloat = 22

    var body: some View {
        ZStack {
            switch look {
            case .done:
                Circle().fill(Color.smoothTeal)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
            case .now:
                Circle().fill(Color.smoothMarigold)
            case .registered:
                Circle().fill(Color.smoothPaper)
                Circle().trim(from: 0, to: 0.5).fill(Color.smoothMarigold)
                Circle().stroke(Color.smoothMarigold, lineWidth: 2)
            case .planned:
                Circle().fill(Color.smoothPaper)
                Circle().strokeBorder(Color.smoothCobalt, style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
            case .empty:
                Circle().fill(Color.smoothPaper)
                Circle().stroke(Color.smoothRule, lineWidth: 2)
            case .finish:
                Circle().fill(Color.smoothInk)
                Image(systemName: "flag.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.smoothPaper)
            case .advisor:
                Circle().fill(Color.smoothGrape)
                Text("?")
                    .font(.lhfSans(12, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
            }
        }
        .frame(width: size, height: size)
    }
}
