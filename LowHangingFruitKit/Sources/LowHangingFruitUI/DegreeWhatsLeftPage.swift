import SwiftUI
import LowHangingFruitKit

/// What a tap on the stairs does. The stairs are after Jorge Selarón's steps in
/// Rio; a tap plays the stair moment (`StairMomentOverlay`) over the page, and
/// once it ends the credit line appears under the stairs. Under VoiceOver or
/// Reduce Motion there is no moment worth playing (the overlay would be nothing,
/// or a paper fade), so the tap opens the credit at once. Pure, so the table is
/// tested without a view.
enum DegreeStairsEasterEgg {
    enum Response: Equatable {
        case moment(StairMomentVariant)
        case credit
    }

    nonisolated static func response(voiceOver: Bool, reduceMotion: Bool) -> Response {
        if voiceOver || reduceMotion { return .credit }
        return .moment(.full)
    }
}

/// What the stairs and the goal are computed from; a change recomputes them in
/// `.task(id:)`, never in `body`.
private struct DegreeStairKey: Equatable {
    let history: [String: [String]]
    let goal: String?
    let catalog: String?
    let target: String?
}

/// "What's Left" (Marco's name): the stairs at the top, then Penn's
/// requirements for each degree, every block expandable to its rules and
/// courses. The only page with the stairs since 2026-12-09 (Olisa wants them
/// here; they left the conversation's header and the hub).
///
/// The stairs are one step per fall or spring semester from the student's
/// first (`StairPosition`, anchored on the catalog term since the miscount fix
/// of 2026-12-08: one pre-college credit made a real student read "step 8 of
/// 8"), solid to now, a ball on the current step. Beside them, the goal term,
/// a menu: the student's word, kept on the phone (`degreeGoalTermV1`) and read
/// by Ask's planner. A tap on the stairs is the easter egg
/// (`DegreeStairsEasterEgg`).
///
/// Each degree is its name, Penn's figure in course units, a bar in Penn's
/// shares with the plan's share after them in cobalt (drawn, not printed), and
/// the blocks. Planned courses are cobalt chips inside the rule they are laid
/// against; the "≈" lines and the ring went with the redesign.
struct DegreeWhatsLeftPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var position: StairPosition?
    @State private var moment: StairMomentVariant?

    /// `position` is for previews and renders, where `.task` never runs; the
    /// app passes nothing and the page computes it.
    init(position: StairPosition? = nil) {
        _position = State(initialValue: position)
    }

    @State private var creditRevealed = false
    @State private var showCredit = false

    private var key: DegreeStairKey {
        DegreeStairKey(history: state.degree.history, goal: state.degreeGoalTerm,
                       catalog: state.degreeCatalogTermCode, target: state.degreePlan.summary?.targetTerm)
    }

    var body: some View {
        let entries = state.degreeAudits
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SmoothFormHeader(title: DegreeHubRoute.whatsLeft.title, accent: .smoothTeal, spark: .smoothLemon)
                stairs
                    .padding(.top, 8)
                DegreeLegend(showsPlanned: !state.degreePlan.terms.allSatisfy { $0.courses.isEmpty })
                    .padding(.top, 22)
                ForEach(entries) { entry in
                    DegreeAuditSection(entry: entry, showsName: true)
                        .padding(.top, 20)
                }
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
        .task(id: key) {
            var calendar = Calendar.current
            calendar.timeZone = .current
            position = state.degreeStairPosition(now: Date(), calendar: calendar)
        }
        .overlay {
            if let moment {
                StairMomentOverlay(variant: moment, position: position, onFinish: {
                    self.moment = nil
                    withAnimation(.easeOut(duration: 0.3)) { creditRevealed = true }
                })
            }
        }
        .sheet(isPresented: $showCredit) {
            SelaronCreditSheet()
#if os(iOS)
                .presentationDetents([.medium])
#endif
        }
        .pathSignInSheet(enabled: !showCredit)
    }

    // MARK: Stairs

    private var stairs: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 16) {
                Button(action: playEasterEgg) {
                    StairTilesView(layout: .progress(position, ballDiameter: 10))
                        .frame(height: 64)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(DegreePressStyle())
                .accessibilityLabel(stairsLabel)
                .accessibilityHint("plays the stairs")
                goalMenu
            }
            if creditRevealed {
                Button { showCredit = true } label: {
                    Text("stairs after jorge selarón, rio ›")
                        .font(.lhfSans(12))
                        .foregroundStyle(Color.smoothMuted)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
    }

    private var stairsLabel: String {
        guard let position else { return "stairs" }
        return "stairs, semester \(position.current) of \(position.total)"
    }

    @ViewBuilder
    private var goalMenu: some View {
        if let position {
            Menu {
                ForEach(DegreeConversation.goalChips(goalTermCode: position.goalTermCode), id: \.self) { code in
                    Button {
                        state.setDegreeGoalTerm(code)
                    } label: {
                        if code == position.goalTermCode {
                            Label(DegreePlanMath.termLabel(code), systemImage: "checkmark")
                        } else {
                            Text(DegreePlanMath.termLabel(code))
                        }
                    }
                }
            } label: {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("goal")
                        .font(.lhfMono(10))
                        .foregroundStyle(Color.smoothMuted)
                    HStack(spacing: 4) {
                        Text(DegreePlanMath.termLabel(position.goalTermCode))
                            .font(.lhfSans(15, weight: .semibold))
                            .foregroundStyle(Color.smoothInk)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.smoothMuted)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("goal, \(DegreePlanMath.termLabel(position.goalTermCode)). change it")
        }
    }

    private func playEasterEgg() {
        guard moment == nil else { return }
        switch DegreeStairsEasterEgg.response(voiceOver: StairVoiceOver.isRunning, reduceMotion: reduceMotion) {
        case .moment(let variant):
            moment = variant
        case .credit:
            creditRevealed = true
            showCredit = true
        }
    }
}

/// One audit's requirements: its name (when asked), Penn's figure, its bar with
/// the plan's share, and its blocks. Shared by "What's Left" (every degree)
/// and a tried major's own page.
struct DegreeAuditSection: View {
    @EnvironmentObject var state: AppState

    let entry: DegreeLabeledAudit
    var showsName: Bool = true

    @State private var expanded: Set<String> = []

    var body: some View {
        let audit = entry.audit
        let figures = state.degreeBarFigures(degreeID: entry.degreeID, audit: audit)
        let figure = DegreeProgressMath.leftLine(for: audit)
        let blocks = DegreeProgressMath.orderedBlocks(audit.blocks).filter(DegreeProgressMath.isShown)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if showsName {
                        Text(entry.label.isEmpty ? "your degree" : entry.label)
                            .font(.lhfSerif(22))
                            .foregroundStyle(Color.smoothInk)
                            .lineLimit(2)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 8)
                    if let figure {
                        Text(figure)
                            .font(.lhfMono(13, weight: .semibold))
                            .foregroundStyle(Color.smoothInk)
                    }
                }
                DegreeBar(shares: (met: figures.met, inProgress: figures.inProgress), planned: figures.planned)
            }
            ForEach(blocks) { block in
                DegreeBlockRow(block: block, isExpanded: expanded.contains(block.id), toggle: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        if expanded.contains(block.id) { expanded.remove(block.id) } else { expanded.insert(block.id) }
                    }
                }, projection: figures.projection)
            }
        }
    }
}

/// One audit on a page of its own: a tried major from "Try Another Major".
struct DegreeAuditPage: View {
    let entry: DegreeLabeledAudit

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(entry.label)
                    .font(.lhfSerif(28))
                    .foregroundStyle(Color.smoothInk)
                    .accessibilityAddTraits(.isHeader)
                DegreeLegend()
                DegreeAuditSection(entry: entry, showsName: false)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

/// What "What's Left" opens from the stairs' credit line (or at once from a
/// tap on the stairs under VoiceOver or Reduce Motion). Plain words, one public
/// link.
struct SelaronCreditSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            StairTilesView(layout: .band)
                .frame(height: 12)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            Text("inspired by the escadaria selarón in rio de janeiro, made by jorge selarón (1947–2013) with tiles from visitors around the world.")
                .font(.lhfSans(15))
                .foregroundStyle(Color.smoothInk)
            Text("not affiliated with his estate or the city.")
                .font(.lhfSans(13))
                .foregroundStyle(Color.smoothMuted)
            Link("escadaria selarón ↗", destination: URL(string: "https://pt.wikipedia.org/wiki/Escadaria_Selar%C3%B3n")!)
                .font(.lhfSans(14, weight: .semibold))
                .foregroundStyle(Color.smoothTealInk)
            Spacer(minLength: 0)
            Button("close") { dismiss() }
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothMuted)
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .background(Color.smoothPaper.ignoresSafeArea())
    }
}
