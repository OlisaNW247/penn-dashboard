import SwiftUI
import LowHangingFruitKit

/// The stairs at the foot of the degree page, resting on the chat field
/// (2026-12-13, Olisa: "put the steps on top of the chat at the bottom of the
/// page in degree mode to fill up that empty space. set the color of the
/// steps to match the rest of the page").
///
/// They sit in the same bottom inset as the field, so the page scrolls
/// clear of them and they never cover a class. The conversation hides them
/// once it has a message or the keyboard is up, because the transcript and
/// the keyboard need that room. Sand (`smoothRule`), the colour of the page's own lines
/// and its segment switch, where "What's Left" keeps the lemon. Decoration
/// only: no tap, hidden from VoiceOver; the tappable stairs and the credit
/// stay on "What's Left".
struct DegreeHubStairs: View {
    @EnvironmentObject var state: AppState
    @State private var position: StairPosition?

    static let height: CGFloat = 96

    private struct Key: Equatable {
        let history: [String: [String]]
        let goal: String?
        let catalog: String?
        let target: String?
    }

    var body: some View {
        StairTilesView(layout: .progress(position, ballDiameter: 10), tint: .smoothRule)
            .frame(height: Self.height)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .task(id: Key(history: state.degree.history, goal: state.degreeGoalTerm,
                          catalog: state.degreeCatalogTermCode,
                          target: state.degreePlan.summary?.targetTerm)) {
                var calendar = Calendar.current
                calendar.timeZone = .current
                position = state.degreeStairPosition(now: Date(), calendar: calendar)
            }
    }
}
