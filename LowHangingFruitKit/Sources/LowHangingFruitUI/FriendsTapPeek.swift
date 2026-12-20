import SwiftUI
import LowHangingFruitKit

/// What the peek shows, captured once when it starts so nothing in `body`
/// reads a store.
struct FriendsTapPeekPlay: Equatable, Identifiable {
    let id: String
    let emoji: String
    let friendID: String
    let first: String
    let last: String
    let avatar: Int?
    /// The bar's own line, announced to VoiceOver when the peek starts.
    let spoken: String
}

/// The arrival of a friend's tap (owner's pick "Peek"): their picture, with
/// the emoji to its left, slides in from the right edge, the hand waves three
/// times, and the pair slides back out. Drawn above the dashboard and never
/// in the way: it takes no touches and nothing waits for it except the dark
/// bar, which springs in as the pair leaves.
struct FriendsTapPeek: View {
    let play: FriendsTapPeekPlay
    let onFinish: () -> Void

    private typealias T = FriendsTapPeekTiming

    /// Off the right edge, far enough for the tilted pair to be fully hidden.
    private static let hidden: CGFloat = 150

    @State private var x: CGFloat = hidden
    @State private var tilt: Double = 0
    @State private var wave: Double = 0
    @State private var opacity: Double = 1

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 4) {
                Text(play.emoji)
                    .font(.system(size: 30))
                    // Anchored near the wrist (70% across, 80% down), as the mock.
                    .rotationEffect(.degrees(wave), anchor: UnitPoint(x: 0.7, y: 0.8))
                FriendAvatarView(id: play.friendID, version: play.avatar, first: play.first,
                                 last: play.last, size: CGFloat(T.avatarSize))
                    // The initials squircle is a tint meant for a paper
                    // ground. Over the dashboard's coloured cards it read as
                    // see-through in the simulator, so it gets paper behind
                    // it and a soft shadow to lift it off the cards.
                    .background(
                        RoundedRectangle(cornerRadius: CGFloat(T.avatarSize) * 0.32, style: .continuous)
                            .fill(Color.smoothPaper)
                            .shadow(color: .black.opacity(0.18), radius: 8, y: 3))
            }
            .rotationEffect(.degrees(tilt), anchor: .bottomTrailing)
            .offset(x: x)
            .opacity(opacity)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 8)
            .padding(.top, geo.size.height * T.heightFraction)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task { await run() }
    }

    /// One sequence on a single clock, so a slow frame never lets the waves
    /// drift against the slide out.
    private func run() async {
        let clock = ContinuousClock()
        let start = clock.now
        func at(_ seconds: Double) async -> Bool {
            do { try await clock.sleep(until: start + .milliseconds(Int(seconds * 1000))) } catch { return false }
            return true
        }
        // timingCurve with a control point above 1 overshoots, like the mock's
        // cubic-bezier(.3, 1.5, .5, 1).
        withAnimation(.timingCurve(0.3, 1.5, 0.5, 1, duration: T.slideIn)) {
            x = 0
            tilt = T.tilt
        }
        if await at(T.slideIn * 0.8) { lhfHapticLight() } else { return }
        if await at(T.waveStart) == false { return }
        for i in 0..<T.waveCount {
            withAnimation(.easeInOut(duration: T.waveDuration / 2)) { wave = T.waveAngle }
            if await at(T.waveStart + Double(i) * T.waveDuration + T.waveDuration / 2) == false { return }
            withAnimation(.easeInOut(duration: T.waveDuration / 2)) { wave = 0 }
            if await at(T.waveStart + Double(i + 1) * T.waveDuration) == false { return }
        }
        if await at(T.slideOutStart) == false { return }
        withAnimation(.easeIn(duration: T.slideOut)) {
            x = Self.hidden
            opacity = 0
        }
        if await at(T.barAt) == false { return }
        onFinish()
    }
}

/// Lean, overlay and driver in one modifier, so `ContentView` carries a single
/// line. Applied to the dashboard's page container (not to a card), so no card
/// gesture is touched; the 5 pt lean moves the whole page once as the pair
/// arrives, and the overlay sits outside it so it does not lean with it.
struct FriendsTapPeekLayer: ViewModifier {
    @EnvironmentObject private var state: AppState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var playing: FriendsTapPeekPlay?
    @State private var lean = false
    @State private var demoReplayed = false

    /// What the driver restarts on: a new newest tap, the app coming to the
    /// front, or friends becoming available.
    private struct Trigger: Hashable {
        let newest: String?
        let active: Bool
        let available: Bool
    }

    private var trigger: Trigger {
        Trigger(newest: state.friends.newestBoop.map(FriendsTapArrival.id),
                active: scenePhase == .active, available: state.friendsAvailable)
    }

    func body(content: Content) -> some View {
        content
            .offset(x: lean ? -FriendsTapPeekTiming.leanPoints : 0)
            .overlay {
                if state.friendsAvailable, let play = playing {
                    FriendsTapPeek(play: play, onFinish: finish)
                        .id(play.id)
                        // The bar comes in as the pair leaves, with a spring.
                        .onDisappear { release() }
                }
            }
            .task(id: trigger) { await decide() }
            .task(id: playing?.id) { await leanOnce() }
    }

    private func decide() async {
        let t = trigger
        guard t.available, t.active else { return }
        let pending = state.friends.boops
        var forced = false
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-LHFFriendsPeekDemo"), !demoReplayed {
            do { try await Task.sleep(for: .seconds(FriendsTapPeekTiming.demoDelay)) } catch { return }
            demoReplayed = true
            forced = true
        }
        #endif
        guard let newest = state.friends.newestBoop else { return }
        let pick = forced ? newest : FriendsTapArrival.next(pending: pending, announced: state.friendsTapAnnouncedIDs)
        // Hold the bar and mark every pending tap in the same turn, so the bar
        // never shows for a frame before the peek starts.
        let play = pick.flatMap { $0 == newest && !reduceMotion ? makePlay($0) : nil }
        if let play { state.friendsTapHeldID = play.id }
        state.noteFriendsTapAnnounced(pending.map(FriendsTapArrival.id))
        guard let play else { return }
        playing = play
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: play.spoken)
        #endif
    }

    private func makePlay(_ tap: FriendsBoop) -> FriendsTapPeekPlay? {
        guard let friend = state.friends.friend(id: tap.from) else { return nil }
        return FriendsTapPeekPlay(
            id: FriendsTapArrival.id(of: tap), emoji: tap.emoji, friendID: friend.id,
            first: friend.firstName, last: friend.lastName, avatar: friend.avatar,
            spoken: FriendsCopy.boopBar(name: friend.firstName, emoji: tap.emoji,
                                        code: friend.shared.first?.code))
    }

    private func finish() { playing = nil }

    private func release() {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { state.friendsTapHeldID = nil }
    }

    private func leanOnce() async {
        guard playing != nil else { return }
        let half = FriendsTapPeekTiming.leanDuration / 2
        do {
            try await Task.sleep(for: .seconds(FriendsTapPeekTiming.leanDelay))
            withAnimation(.easeOut(duration: half)) { lean = true }
            try await Task.sleep(for: .seconds(half))
            withAnimation(.easeInOut(duration: half)) { lean = false }
        } catch { lean = false }
    }
}
