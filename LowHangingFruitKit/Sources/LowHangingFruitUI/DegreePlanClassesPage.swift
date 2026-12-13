import SwiftUI
import LowHangingFruitKit

/// "Plan Classes" (Marco's name): the planner's button, what its last run did,
/// and the semesters (`DegreeRoadView`). A semester opens its sheet (move or
/// remove a course, "+ course"); the advisor stop opens the advisor's
/// questions; "why" after a run opens Ask, where the planner's answer is.
///
/// The planner runs in the background (`AppState.runDegreePlanner`): "plan the
/// rest" with no plan yet, "check with the planner" while the plan has not been
/// checked. With a checked plan there is no button; Ask and the advisor's
/// answers re-plan. The run's result sits under the button ("was spring 2029",
/// "plan updated", "nothing changed", with undo and why).
///
/// Every sheet is presented from here, since a sheet cannot present over
/// another presenter's sheet.
struct DegreePlanClassesPage: View {
    @EnvironmentObject var state: AppState

    @State private var roadSheet: DegreeRoadSheetTarget?
    @State private var showAdvisorQuestions = false
    /// "why" pops back to the degree tab, where the planner's answer sits in
    /// the chat (2026-12-11: the chat has no page of its own any more).
    @Environment(\.dismiss) private var dismiss

    private var running: Bool { state.degreePlannerIsRunning }

    var body: some View {
        let road = state.degreeRoad
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SmoothFormHeader(title: DegreeHubRoute.plan.title, accent: .smoothCobalt, spark: .smoothLemon)
                plannerButton(road)
                runStatus
                DegreeRoadView(
                    openSemester: { roadSheet = .semester($0) },
                    openAdd: { roadSheet = .add($0) },
                    openAdvisor: { showAdvisorQuestions = true })
                    .padding(.top, 14)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .refreshable { await state.refreshDegreeAudit(force: true, userInitiated: true) }
        .background(Color.smoothPaper.ignoresSafeArea())
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .sheet(isPresented: $showAdvisorQuestions, onDismiss: {
            // The sheet re-runs the planner itself when an answer changed.
            state.degreeAdvisorQuestionsClosed()
        }) {
            DegreeAdvisorQuestionsSheet(onUpdate: {
                state.runDegreePlanner(question: DegreeAdvisorQuestionsSheet.updatePrompt)
            })
            .environmentObject(state)
        }
        .sheet(item: $roadSheet) { target in
            switch target {
            case .semester(let code):
                DegreeSemesterSheet(termCode: code)
                    .environmentObject(state)
            case .add(let code):
                DegreePlanAddSheet(termCode: code, audits: state.degreeAudits)
                    .environmentObject(state)
            }
        }
        .pathSignInSheet(enabled: !showAdvisorQuestions && roadSheet == nil)
    }

    // MARK: Planner

    @ViewBuilder
    private func plannerButton(_ road: DegreeRoad) -> some View {
        switch road.headline {
        case .noPlan:
            button("plan the rest", question: AppState.degreePlanTheRestPrompt)
        case .finish(_, _, let checked):
            if !checked {
                button("check with the planner", question: "check my plan and fill anything missing")
            }
        }
    }

    private func button(_ title: String, question: String) -> some View {
        Button { state.runDegreePlanner(question: question) } label: {
            Text(title)
                .font(.lhfSans(15, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.smoothCobalt.opacity(0.32),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(DegreePressStyle())
        .disabled(running)
        .opacity(running ? 0.5 : 1)
        .padding(.top, 10)
    }

    /// What a planner run is doing or did.
    @ViewBuilder
    private var runStatus: some View {
        switch state.degreePlannerRun {
        case .idle:
            EmptyView()
        case .running(let stage):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(stage.isEmpty ? "planning…" : stage)
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
            }
            .padding(.top, 10)
        case .finished(let finishBefore, let finishAfter, let planBefore, _):
            HStack(spacing: 14) {
                Text(finishedLine(before: finishBefore, after: finishAfter, changed: planBefore != nil))
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
                if planBefore != nil {
                    textButton("undo") { state.undoDegreePlannerRun() }
                }
                textButton("why") { dismiss() }
                Spacer(minLength: 0)
                closeButton
            }
            .padding(.top, 8)
        case .failed(let line, let canRetry, _):
            HStack(spacing: 14) {
                Text(line)
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if canRetry {
                    textButton("try again") { state.retryDegreePlanner() }
                }
                Spacer(minLength: 0)
                closeButton
            }
            .padding(.top, 8)
        }
    }

    /// A run that changed nothing (the planner only answered) says so, rather
    /// than claiming an update; "why" then shows the answer.
    private func finishedLine(before: String?, after: String?, changed: Bool) -> String {
        guard changed else { return "nothing changed" }
        if let before, let after, before != after {
            return "was \(DegreePlanMath.termLabel(before))"
        }
        return "plan updated"
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lhfSans(13, weight: .semibold))
                .foregroundStyle(Color.smoothCobaltInk)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var closeButton: some View {
        Button { state.dismissDegreePlannerResult() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.smoothMuted)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("close")
    }
}
