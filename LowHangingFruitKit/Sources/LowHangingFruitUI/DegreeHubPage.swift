import SwiftUI
import LowHangingFruitKit

/// The hub's four buttons and the page each one pushes
/// (`DegreeProgressView`'s `navigationDestination`). Marco's names, as he
/// wrote them (2026-12-09), are the buttons' and the pages' titles.
enum DegreeHubRoute: String, Hashable, Identifiable, CaseIterable {
    case plan, whatsLeft, tryMajor, ask

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plan: return "Plan Classes"
        case .whatsLeft: return "What's Left"
        case .tryMajor: return "Try Another Major"
        case .ask: return "Ask"
        }
    }

    var symbol: String {
        switch self {
        case .plan: return "calendar"
        case .whatsLeft: return "checklist"
        case .tryMajor: return "arrow.triangle.branch"
        case .ask: return "bubble.left.fill"
        }
    }

    /// The tile's colour family. Grape for Ask because grape is the app's
    /// colour for its AI (the wizard's spine, the degree chat before it).
    var accent: Color {
        switch self {
        case .plan: return .smoothCobalt
        case .whatsLeft: return .smoothTeal
        case .tryMajor: return .smoothMarigold
        case .ask: return .smoothGrape
        }
    }

    var accentInk: Color {
        switch self {
        case .plan: return .smoothCobaltInk
        case .whatsLeft: return .smoothTealInk
        case .tryMajor: return .smoothMarigoldInk
        case .ask: return .smoothGrapeInk
        }
    }
}

/// Degree mode after the first audit (Marco, 2026-12-09: "The page should
/// look kind of like classes, sweeper, or reminders… with the shapes at the
/// top"). Top to bottom:
///
/// 1. The term the student is in, "Fall 2026", as the page title beside the
///    shape cluster (`SmoothFormHeader`, the classes and reminders pages'
///    header). Computed from the date, never written down.
/// 2. The status line, only while Penn is being read or needs the student.
/// 3. "what's left", compact: one bar per degree at Penn's own reading with
///    one figure in course units, and "more", which opens the full page.
/// 4. Four large buttons, the more grid's tiles a size down ("obviously
///    smaller because you got a few"), each pushing its own page.
///
/// No forecast, no step count, no percent the app made up. Pull to refresh
/// reads Penn again (the student's own ask).
struct DegreeHubPage: View {
    @EnvironmentObject var state: AppState
    let open: (DegreeHubRoute) -> Void

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SmoothFormHeader(title: DegreeProgressMath.termTitle(now: Date()),
                                 accent: .smoothLemon, spark: .smoothCobalt)
                DegreeStatusLine()
                    .padding(.top, 2)
                DegreeLeftSummary(audits: state.degreeAudits, more: { open(.whatsLeft) })
                    .padding(.top, 12)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(DegreeHubRoute.allCases) { route in
                        Button { open(route) } label: { tile(route) }
                            .buttonStyle(DegreePressStyle())
                            .accessibilityLabel(route.title)
                    }
                }
                .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .refreshable { await state.refreshDegreeAudit(force: true, userInitiated: true) }
        .background(Color.smoothPaper.ignoresSafeArea())
    }

    /// The more grid's tile, a size down: the 18% fill and 48% stroke of the
    /// accent, the title top left, the glyph bottom left.
    private func tile(_ route: DegreeHubRoute) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return shape
            .fill(route.accent.opacity(0.18))
            .overlay { shape.stroke(route.accent.opacity(0.48), lineWidth: 1.25) }
            .frame(height: 104)
            .overlay(alignment: .topLeading) {
                Text(route.title)
                    .font(.lhfSans(17, weight: .medium))
                    .foregroundStyle(Color.smoothInk)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .padding(16)
            }
            .overlay(alignment: .bottomLeading) {
                Image(systemName: route.symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(route.accentInk)
                    .padding(16)
            }
            .contentShape(shape)
    }
}

/// "what's left", compact: per degree its name, Penn's figure ("9 cu left",
/// or "53% done" when the audit states no credits) and a bar in Penn's own
/// shares. "more" opens the full page. Nothing planned is drawn here: the
/// cobalt share and its key live on the full page.
struct DegreeLeftSummary: View {
    let audits: [DegreeLabeledAudit]
    let more: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SmoothSectionHeader("what's left", accent: .smoothTealInk)
                Spacer(minLength: 8)
                Button(action: more) {
                    HStack(spacing: 3) {
                        Text("more")
                            .font(.lhfSans(13, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(Color.smoothTealInk)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("more, what's left")
            }
            ForEach(audits) { entry in
                row(entry)
            }
        }
        .padding(16)
        .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.smoothRule.opacity(0.72), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: more)
    }

    private func row(_ entry: DegreeLabeledAudit) -> some View {
        let ring = DegreeProgressMath.ring(for: entry.audit)
        let figure = DegreeProgressMath.leftLine(for: entry.audit)
        let name = entry.label.isEmpty ? "your degree" : entry.label
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name)
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let figure {
                    Text(figure)
                        .font(.lhfMono(12, weight: .semibold))
                        .foregroundStyle(Color.smoothInk)
                }
            }
            DegreeBar(shares: (met: ring.fraction,
                               inProgress: entry.audit.isWhatIf ? ring.extraFraction : 0))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(figure.map { "\(name), \($0)" } ?? name)
    }
}
