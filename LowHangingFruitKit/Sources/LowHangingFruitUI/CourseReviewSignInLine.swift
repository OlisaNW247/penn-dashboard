import SwiftUI
import LowHangingFruitKit

/// The one muted line the add sheet and the semester sheet show when an
/// automatic Penn Course Review run could not sign in. A tap is the student's
/// own ask, so it may type the saved PennKey and send a Duo push
/// (`userInitiated: true`); the sheets' own automatic `.task` never does. It
/// goes away once ratings load or nothing is wanted
/// (`AppState.courseReviewsNeedSignIn`).
struct CourseReviewSignInLine: View {
    @EnvironmentObject var state: AppState
    /// The catalog codes ("CIS 1200") the sheet shows, read only on a tap.
    let codes: () -> [String]

    var body: some View {
        if state.courseReviewsAvailable, state.courseReviewsNeedSignIn {
            Button {
                Task {
                    await state.refreshCourseReviews(catalogCodes: codes(), userInitiated: true)
                }
            } label: {
                Text("load penn course review ratings")
                    .font(.lhfSans(12))
                    .foregroundStyle(Color.smoothMuted)
                    .frame(minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
