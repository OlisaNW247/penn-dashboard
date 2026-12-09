import SwiftUI
import LowHangingFruitKit

/// "Try Another Major" (Marco's name for the what-if): the majors tried so far,
/// each opening Penn's audit for it, and under them the search over Penn's own
/// catalogue (`DegreeWhatIfSearch`). A run lands at the top of the list.
///
/// A tried major is a row: what it would be ("finance (what if)", from
/// `DegreeWhatIf.headline`), Penn's figure for it in course units, and how
/// many requirements Penn shows still open. Nothing is estimated: the audit is
/// Penn's own what-if. The list is the selected degree's what-ifs, then the
/// other degrees' (a dual-degree student's Wharton concentration is filed under
/// Wharton), at most eight, as the phone keeps them.
///
/// Before 2026-12-09 the what-if was a sheet that closed after a run, and the
/// result appeared as an extra bar under a grape banner on the road, or as two
/// identical staircases in the chat.
struct DegreeTryMajorPage: View {
    @EnvironmentObject var state: AppState

    @State private var opened: DegreeLabeledAudit?

    /// The tried majors, newest first per degree, each labelled against the
    /// degree it was tried from.
    private var tried: [DegreeLabeledAudit] {
        let descriptions = state.degreeDescriptions
        var out: [DegreeLabeledAudit] = []
        var seen = Set<DegreeGoals>()
        func add(_ audits: [DegreeAudit], current: DegreeGoals?, degreeID: String) {
            for audit in audits where seen.insert(audit.goals).inserted {
                let headline = DegreeWhatIf.headline(current: current, target: audit.goals,
                                                     descriptions: descriptions)
                out.append(DegreeLabeledAudit(degreeID: degreeID, label: headline, audit: audit))
            }
        }
        add(state.degree.whatIfs, current: state.degree.current?.goals,
            degreeID: state.selectedStudentDegree?.id ?? "")
        for (id, shelf) in state.degree.shelved.sorted(by: { $0.key < $1.key }) {
            add(shelf.whatIfs, current: shelf.audit?.goals, degreeID: id)
        }
        return Array(out.prefix(8))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SmoothFormHeader(title: DegreeHubRoute.tryMajor.title,
                                     accent: .smoothMarigold, spark: .smoothGrape)
                        .id("top")
                    DegreeStatusLine()
                    let rows = tried
                    if !rows.isEmpty {
                        SmoothSectionHeader("tried", accent: .smoothMarigoldInk)
                            .padding(.top, 14)
                            .padding(.bottom, 4)
                        // By position: two majors tried from one degree share its id.
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, entry in
                            triedRow(entry)
                        }
                    }
                    DegreeWhatIfSearch(onRan: {
                        withAnimation { proxy.scrollTo("top", anchor: .top) }
                    })
                    .padding(.top, 18)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .navigationDestination(isPresented: Binding(
            get: { opened != nil },
            set: { if !$0 { opened = nil } }
        )) {
            if let opened { DegreeAuditPage(entry: opened) }
        }
        .pathSignInSheet(enabled: opened == nil)
    }

    private func triedRow(_ entry: DegreeLabeledAudit) -> some View {
        let figure = DegreeProgressMath.leftLine(for: entry.audit)
        let open = DegreeConversation.openRequirements(in: entry.audit)
        let openText = open == 1 ? "1 open" : "\(open) open"
        return Button { opened = entry } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.label)
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(figure.map { "\($0) · \(openText)" } ?? openText)
                    .font(.lhfMono(12))
                    .foregroundStyle(Color.smoothMuted)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.label), \(figure.map { "\($0), " } ?? "")\(openText)")
    }
}
