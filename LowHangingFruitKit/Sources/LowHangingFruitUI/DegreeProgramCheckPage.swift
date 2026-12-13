import SwiftUI
import LowHangingFruitKit

/// One program from browse: how much of it is already done, and two ways to
/// plan it (2026-12-13, Olisa: "when you click on a concentration or major it
/// should show you percentage of requirements completed. If this takes a
/// while ... a cool loading screen ... Once the loading screen is complete you
/// just see a circle with the percentage done filled. if you click on that you
/// can see more info ... Under the circle there should be two 'make a plan'
/// buttons. one replaces it with current major and one adds it to current
/// major").
///
/// The percent is Penn's what-if audit for "this instead of my major"; the
/// circle opens that audit (`DegreeAuditPage`). Each button hands an audit to
/// `planTriedMajor`, the same call a tried card in the Sandbox makes, and
/// opens the saved schedule. "add to" needs a second read from Penn (the
/// audit of both together), made only when that button is tapped.
struct DegreeProgramCheckPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: DegreeProgramEntry

    private enum Phase: Equatable {
        case loading
        case ready(DegreeProgramCheck)
        case failed(String)
    }
    private enum Making: Equatable { case replace, add }

    @State private var phase: Phase = .loading
    @State private var drawn: Double = 0
    @State private var making: Making?
    @State private var planFailure: String?
    @State private var savedRoute: UUID?
    @State private var work: Task<Void, Never>?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Text(entry.name)
                    .font(.lhfSans(24, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                switch phase {
                case .loading:
                    DegreeProgramLoading(still: reduceMotion)
                        .padding(.top, 44)
                case .failed(let line):
                    failedView(line)
                case .ready(let check):
                    readyView(check)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task { if phase == .loading { await load() } }
        .onDisappear { work?.cancel(); work = nil; making = nil }
        .navigationDestination(item: $savedRoute) { id in
            DegreeProposalPage(savedID: id)
        }
        .pathSignInSheet()
    }

    // MARK: ready

    private func readyView(_ check: DegreeProgramCheck) -> some View {
        let fraction = DegreeProgressMath.ring(for: check.replace.audit).fraction
        return VStack(spacing: 0) {
            NavigationLink {
                DegreeAuditPage(entry: check.replace)
            } label: {
                DegreePercentCircle(fraction: drawn)
            }
            .buttonStyle(DegreePressStyle())
            .accessibilityLabel("\(Int((fraction * 100).rounded())) percent of requirements done. see details")
            .padding(.top, 36)
            .onAppear {
                if reduceMotion { drawn = fraction } else {
                    withAnimation(.easeOut(duration: 0.9)) { drawn = fraction }
                }
            }
            // Two squares side by side, each led by a symbol (2026-12-13,
            // Olisa: "bigger square buttons with symbols sitting side by
            // side"): arrows swapping for "instead of", a plus for "added to".
            // Always both; where Penn's rules allow no addition the second
            // says so and is off.
            // One heading, one word per square (2026-12-13, Olisa: "remove
            // the extra text ... a header above the two buttons that says
            // make a plan"). The line naming the student's major went: on a
            // real record it read "instead of wharton ung prgm - undeclared".
            Text("make a plan")
                .font(.lhfSans(18, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 36)
                .padding(.bottom, 14)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                planButton(symbol: "arrow.left.arrow.right", title: "replace",
                           hint: "instead of \(check.currentName)",
                           busy: making == .replace, filled: true) {
                    make(.replace, check: check)
                }
                if check.addPlan != nil {
                    planButton(symbol: "plus", title: "add",
                               hint: "added to \(check.currentName)",
                               busy: making == .add, filled: false) {
                        make(.add, check: check)
                    }
                } else {
                    planButton(symbol: "plus", title: "add",
                               hint: "penn doesn't allow adding this",
                               busy: false, filled: false) {}
                        .disabled(true)
                        .opacity(0.5)
                }
            }
            if let planFailure {
                Text(planFailure)
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
            }
        }
    }

    private func planButton(
        symbol: String, title: String, hint: String, busy: Bool, filled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            // A clear square sets the size (half the row, as tall as wide);
            // the content sits on it. `aspectRatio` on the content itself
            // shrank the button to its text inside the scroll view.
            Color.clear.aspectRatio(1, contentMode: .fit).overlay {
            VStack(spacing: 8) {
                Group {
                    if busy {
                        ProgressView().controlSize(.large)
                    } else {
                        Image(systemName: symbol).font(.system(size: 52, weight: .semibold))
                    }
                }
                .frame(height: 64)
                Text(busy ? "planning…" : title)
                    .font(.lhfSans(17, weight: .semibold))
            }
            .foregroundStyle(Color.smoothInk)
            .padding(12)
            }
            .background(filled ? Color.smoothGrape : Color.smoothGrape.opacity(0.2),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(DegreePressStyle())
        .disabled(making != nil)
        .accessibilityLabel("make a plan, \(title)")
        .accessibilityHint(hint)
    }

    private func failedView(_ line: String) -> some View {
        VStack(spacing: 14) {
            Text(line)
                .font(.lhfSans(14))
                .foregroundStyle(Color.smoothMuted)
                .multilineTextAlignment(.center)
            Button("try again") {
                phase = .loading
                Task { await load() }
            }
            .font(.lhfSans(14, weight: .semibold))
            .foregroundStyle(Color.smoothInk)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Color.smoothSurface, in: Capsule())
            .buttonStyle(.plain)
        }
        .padding(.top, 60)
    }

    // MARK: actions

    private func load() async {
        switch await state.checkDegreeProgram(entry) {
        case .ready(let check): phase = .ready(check)
        case .failed(let line): phase = .failed(line)
        }
    }

    private func make(_ which: Making, check: DegreeProgramCheck) {
        guard making == nil else { return }
        making = which
        planFailure = nil
        work = Task {
            var audit: DegreeLabeledAudit? = check.replace
            if which == .add, let plan = check.addPlan {
                audit = await state.runDegreeProgramAdd(plan)
            }
            guard !Task.isCancelled else { return }
            guard let audit else {
                making = nil
                planFailure = state.degreeStatus.line(now: Date()) ?? AppState.degreeFailedLine
                return
            }
            let result = await state.planTriedMajor(audit)
            guard !Task.isCancelled else { return }
            making = nil
            switch result {
            case .saved(let id): savedRoute = id
            case .failed(let message): planFailure = message
            }
        }
    }
}

/// The percent, as a filled ring with the figure inside. Penn's number.
struct DegreePercentCircle: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.smoothRule.opacity(0.5), lineWidth: 18)
            Circle()
                .trim(from: 0, to: max(0.001, min(fraction, 1)))
                .stroke(Color.smoothTeal, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 4) {
                Text("\(Int((fraction * 100).rounded()))%")
                    .font(.lhfSans(46, weight: .bold))
                    .foregroundStyle(Color.smoothInk)
                    .contentTransition(.numericText())
                Text("done · details ›")
                    .font(.lhfSans(12, weight: .medium))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
        .frame(width: 200, height: 200)
        .contentShape(Circle())
    }
}

/// The wait while Penn answers: three arcs in the app's colours chasing each
/// other round the place the circle will be, and a line of words that moves
/// on every two seconds. Still (one arc, one line) under Reduce Motion.
struct DegreeProgramLoading: View {
    let still: Bool
    static let lines = ["asking path@penn", "matching your classes", "counting what's done"]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { context in
            let t = still ? 0 : context.date.timeIntervalSinceReferenceDate
            VStack(spacing: 28) {
                ZStack {
                    Circle().stroke(Color.smoothRule.opacity(0.35), lineWidth: 18)
                    arc(.smoothTeal, speed: 150, length: 0.22, t: t, offset: 0)
                    arc(.smoothGrape, speed: 230, length: 0.14, t: t, offset: 120)
                    arc(.smoothMarigold, speed: 310, length: 0.08, t: t, offset: 240)
                    SmoothFormShapes(accent: .smoothGrape, spark: .smoothMarigold, hovers: !still)
                        .frame(width: 84, height: 84)
                }
                .frame(width: 200, height: 200)
                Text(Self.lines[Int(t / 2) % Self.lines.count])
                    .font(.lhfMono(13))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("checking requirements")
    }

    private func arc(_ color: Color, speed: Double, length: Double, t: Double, offset: Double) -> some View {
        Circle()
            .trim(from: 0, to: length)
            .stroke(color, style: StrokeStyle(lineWidth: 18, lineCap: .round))
            .rotationEffect(.degrees(t * speed + offset))
    }
}
