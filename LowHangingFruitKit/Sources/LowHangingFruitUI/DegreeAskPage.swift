import SwiftUI
import LowHangingFruitKit

/// "Ask" (Marco's name): the degree conversation on a page of its own, drawn
/// like the wizard page (`DegreeConversationView`). It reasons about the
/// student's declared audits, never a stand-in, and opens the advisor's
/// questions from a plan answer. Presents its own sign-in sheet and the
/// advisor's questions, since a sheet cannot present over another presenter's
/// sheet.
struct DegreeAskPage: View {
    @EnvironmentObject var state: AppState
    @State private var showAdvisorQuestions = false

    /// The empty chat's greeting, the wizard's form ("Ask about classes").
    static let greeting = "Ask about your degree"
    /// The composer's placeholder: a question, as the wizard's is.
    static let placeholder = "What should I take next?"

    var body: some View {
        DegreeConversationView(audits: state.degreeOwnAudits,
                               openAdvisorQuestions: { showAdvisorQuestions = true })
            .navigationTitle("")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .sheet(isPresented: $showAdvisorQuestions, onDismiss: {
                // The sheet re-runs the planner itself when an answer changed.
                state.degreeAdvisorQuestionsClosed()
            }) {
                // The planner's answer lands in this chat: it shares the
                // history (`degreeAdvisorMessages`).
                DegreeAdvisorQuestionsSheet(onUpdate: {
                    state.runDegreePlanner(question: DegreeAdvisorQuestionsSheet.updatePrompt)
                })
                .environmentObject(state)
            }
            .pathSignInSheet(enabled: !showAdvisorQuestions)
    }
}

/// A dot that fades up and back on a loop, offset by `delay`, so a row of them
/// reads as a wave: the wizard's "Thinking…" dots. Still under Reduce Motion.
struct DegreeAskPulse: ViewModifier {
    var delay: Double
    var still: Bool
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .opacity(still ? 0.7 : (on ? 1 : 0.28))
            .animation(
                still ? nil : .easeInOut(duration: 0.55).repeatForever(autoreverses: true).delay(delay),
                value: on
            )
            .onAppear { on = true }
    }
}
