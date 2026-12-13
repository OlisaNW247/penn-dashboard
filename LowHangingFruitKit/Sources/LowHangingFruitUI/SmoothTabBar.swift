import SwiftUI

/// The pages of the bottom bar: the dashboard, the ask chat, and degree mode.
///
/// Added 2026-12-08 at the owner's request, copying the ChatGPT iPhone app's
/// layout (a three-button bar, a chat page, and a "more" grid of big tiles).
/// **On 2026-12-11 the third tab became degree** (Olisa: "I want degree mode
/// to be the third main page on the bottom dashboard ... get rid of the
/// calendar feature in general"): the more grid and the calendar are gone,
/// classes, reminders and settings moved behind a menu in home's header, and
/// the alarm became a header button of its own. The app always opens on
/// `.home`; nothing persists the choice.
enum SmoothTab: Hashable, CaseIterable {
    case home, ask, degree

    /// Lowercase, as the rest of the app speaks, and read aloud by VoiceOver.
    /// The ask page is being renamed "wizard" (2026-12-08, another session's
    /// work on `AssistantView`), so VoiceOver says the new name already; the
    /// case keeps its name because the rest of the app routes on `.ask`.
    var label: String {
        switch self {
        case .home: "home"
        case .ask: "wizard"
        case .degree: "degree"
        }
    }

    /// Left to right, the order the bar draws them in. The page transition
    /// reads it to know which side a page arrives from. Taken from
    /// `allCases`, not from the tabs a given install shows, so home and wizard
    /// keep their places whether or not degree is on the bar.
    var order: Int { SmoothTab.allCases.firstIndex(of: self) ?? 0 }

    /// The tabs the bar draws. Degree mode is only on some installs
    /// (`AppState.degreeFeatureAvailable`: Penn, with the feature on); where
    /// it is not, the bar is home and wizard alone and the selection can never
    /// be `.degree`.
    static func available(degree: Bool) -> [SmoothTab] {
        degree ? allCases : allCases.filter { $0 != .degree }
    }
}

/// The bar's glyphs, drawn here rather than taken from SF Symbols
/// (2026-12-08). Marco: "make the home more simple, same one as ChatGPT".
/// ChatGPT's bar is one family: thin, rounded outlines that fill in when
/// selected. SF Symbols cannot get there: `house`, `circle.grid.2x2` and
/// `sparkles` are three different drawings at three different weights and
/// optical sizes, and `sparkles` has no outline form at all, so the bar
/// never read as one set. Drawn by hand, all three share one stroke width, one
/// optical size (about 17pt across inside a 24pt box) and one rule: outline
/// when idle, filled when selected.
///
/// Coordinates are on a 24-unit grid, scaled to whatever rect the shape is
/// given, so the stroke width is chosen by the caller in points.
struct SmoothTabGlyph: Shape {
    let tab: SmoothTab

    /// The design grid every glyph is drawn on.
    static let grid: CGFloat = 24

    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / Self.grid
        let origin = CGPoint(x: rect.midX - Self.grid * unit / 2, y: rect.midY - Self.grid * unit / 2)
        let raw: Path
        switch tab {
        case .home: raw = Self.house
        case .ask: raw = Self.sparkles
        case .degree: raw = Self.gradCap
        }
        return raw.applying(CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: unit, y: unit))
    }

    /// A five-sided house with a rounded peak and an arched door cut out of
    /// the bottom, one closed outline: filled, the door stays open.
    static let house: Path = {
        var path = Path()
        let left: CGFloat = 4, right: CGFloat = 20, bottom: CGFloat = 20.75, eave: CGFloat = 10.25
        let peak = CGPoint(x: 12, y: 3.5)
        let doorHalf: CGFloat = 2.4, doorTop: CGFloat = 13.95
        path.move(to: CGPoint(x: 12 - doorHalf, y: bottom))
        path.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left, y: eave), radius: 2.25)
        path.addArc(tangent1End: CGPoint(x: left, y: eave), tangent2End: peak, radius: 1.5)
        path.addArc(tangent1End: peak, tangent2End: CGPoint(x: right, y: eave), radius: 1.6)
        path.addArc(tangent1End: CGPoint(x: right, y: eave), tangent2End: CGPoint(x: right, y: bottom), radius: 1.5)
        path.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: 12 + doorHalf, y: bottom), radius: 2.25)
        path.addLine(to: CGPoint(x: 12 + doorHalf, y: bottom))
        // The door: up its right side, two quarter turns over the top, down.
        path.addArc(tangent1End: CGPoint(x: 12 + doorHalf, y: doorTop), tangent2End: CGPoint(x: 12, y: doorTop), radius: doorHalf)
        path.addArc(tangent1End: CGPoint(x: 12 - doorHalf, y: doorTop), tangent2End: CGPoint(x: 12 - doorHalf, y: bottom), radius: doorHalf)
        path.closeSubpath()
        return path
    }()

    /// A graduation cap for degree mode (2026-12-11, replacing the four
    /// circles of the more tab): a mortarboard diamond, the cap's skull bowl
    /// under it and a tassel hanging from its right corner. The bowl is an
    /// open subpath on purpose: stroked it is a U joined to the diamond's
    /// lower edges, with no line drawn across the diamond's inside; filled,
    /// SwiftUI closes it, so the selected glyph is the cap, solid. Same
    /// 24-unit grid and about 17 units across, like the house and sparkles.
    static let gradCap: Path = {
        var path = Path()
        // The board.
        path.move(to: CGPoint(x: 12, y: 4))
        path.addLine(to: CGPoint(x: 20.5, y: 9))
        path.addLine(to: CGPoint(x: 12, y: 14))
        path.addLine(to: CGPoint(x: 3.5, y: 9))
        path.closeSubpath()
        // The bowl, starting and ending on the board's lower edges
        // (y = 11.06 at x = 7 and 17).
        path.move(to: CGPoint(x: 7, y: 11.06))
        path.addLine(to: CGPoint(x: 7, y: 15.5))
        path.addQuadCurve(to: CGPoint(x: 17, y: 15.5), control: CGPoint(x: 12, y: 22.5))
        path.addLine(to: CGPoint(x: 17, y: 11.06))
        // The tassel.
        path.move(to: CGPoint(x: 20.5, y: 9))
        path.addLine(to: CGPoint(x: 20.5, y: 15))
        return path
    }()

    /// The ask page keeps its sparkles (the owner's ask), redrawn as two
    /// four-pointed stars with softly pinched sides so they can be outlined
    /// like the other two.
    static let sparkles: Path = {
        var path = Path()
        addStar(to: &path, center: CGPoint(x: 10.5, y: 13.25), radius: 7)
        addStar(to: &path, center: CGPoint(x: 18, y: 6), radius: 3.25)
        return path
    }()

    /// Tips at north, east, south and west; each side a quadratic curve whose
    /// control point sits 14% of the radius off the centre, toward the corner
    /// between the two tips. At 0 the star is all needles; at 0.14 it has
    /// the plump middle a sparkle reads by at 24pt.
    private static func addStar(to path: inout Path, center c: CGPoint, radius r: CGFloat) {
        let pinch = r * 0.14
        let tips = [CGPoint(x: c.x, y: c.y - r), CGPoint(x: c.x + r, y: c.y),
                    CGPoint(x: c.x, y: c.y + r), CGPoint(x: c.x - r, y: c.y)]
        let controls = [CGPoint(x: c.x + pinch, y: c.y - pinch), CGPoint(x: c.x + pinch, y: c.y + pinch),
                        CGPoint(x: c.x - pinch, y: c.y + pinch), CGPoint(x: c.x - pinch, y: c.y - pinch)]
        path.move(to: tips[0])
        for index in 0..<4 {
            path.addQuadCurve(to: tips[(index + 1) % 4], control: controls[index])
        }
        path.closeSubpath()
    }
}

/// The ways a page change can look (2026-12-08, second pass). Marco, on the
/// phone, after the first try: "the switch from one tab to the other is not
/// that clean ... it's because of how different each page is".
///
/// What made the first try (`slide`) unclean, read off the code:
/// 1. Both pages were on screen together for most of the change, the old one
///    fading out over 0.2s while the new one sprang in over about 0.35s, each
///    displaced sideways by a different amount at each instant. Home is a
///    dense list, wizard an owl over a centred greeting, more four tiles in
///    the middle of the page: they share no structure, so two of them ghosted
///    over each other read as one broken page.
/// 2. The ask and more pages paint their own paper. Displaced 28pt and drawn
///    at 98.5%, that sheet stopped 31pt short of the screen's edge, so a strip
///    of the page beneath showed unveiled while the rest sat under a
///    half-faded sheet: a vertical seam sliding across the cards.
/// 3. The pages were stacked in a fixed order (home, ask, more), so going
///    right the new page veiled the old one, and going left the old one,
///    still on top, hid the new one's arrival. The change looked different
///    in each direction.
/// 4. The scale was taken about the page's centre, so the tops of the pages,
///    the very part that differs most (title, owl, gear), also drifted 6pt
///    down and 3pt in while they faded.
/// 5. Opening wizard on an empty chat rebuilt the page (a fresh snapshot of
///    the student's data and `AssistantView.init`, which reads every saved
///    chat from disk) in an update after the one that started the motion,
///    so the first frames of the change were dropped and the pages jumped
///    in part way. `ContentView` now does that work before the tab changes
///    (`SmoothTabBar.willSelect`), which costs a few milliseconds of
///    latency at the tap instead of a stutter in the middle of the motion.
///
/// Having used the build, Marco then said the change "isn't actually that
/// bad, and this was always going to be like this. It's hard to have one
/// way." So the slide stays the style a Release build has, looking exactly as
/// it did, with only 5 fixed (it changes nothing you see but the stutter).
/// 3 was left alone on purpose: drawing the page you open on top only
/// changes the switches to home, and home paints no paper of its own, so on
/// top it veils nothing and the two pages would overlap more than they do
/// now. `fadeThrough` answers 1 to 4 and is the candidate if the slide ever
/// needs replacing; it and the others stay in DEBUG builds so the owner can
/// compare them on the phone without a rebuild (`TabTransitionLab`).
enum TabTransitionStyle: String, CaseIterable, Sendable {
    /// The slide of 2026-12-08, number for number: the page you open comes in
    /// 28pt from its side of the bar, drawn slightly small, on a soft spring;
    /// the page you leave eases out the same way in 0.2s. What a Release
    /// build has (`recommended`).
    case slide
    /// The page you leave fades out in a tenth of a second without moving;
    /// the page you open starts a beat later and rises 10pt into place as it
    /// fades in, with no overshoot. The two are hardly ever on screen
    /// together, nothing slides across anything, and since they barely
    /// overlap, which one is on top hardly matters. Material Design calls this "fade through" and keeps it for
    /// exactly this case: siblings in a bottom bar that do not relate to each
    /// other spatially. The bar's pill still slides, so the direction of the
    /// change is still shown, by the one thing that is the same on every page.
    case fadeThrough
    /// The fade-through's timing with a 12pt sideways move instead of the
    /// rise, both pages travelling the way the pill does.
    case shortSlide
    /// Both pages fade at once over 0.2s, nothing moves (Reduce Motion's look).
    case crossFade
    /// No animation: the page swaps in one frame, as a system tab bar does.
    case instant

    /// What a Release build uses, and a DEBUG build until told otherwise.
    /// The slide, at the owner's word (see above); first in `allCases`, so
    /// the DEBUG switcher starts from it.
    static let recommended: TabTransitionStyle = .slide

    /// Lowercase, as the app speaks; shown by the DEBUG switcher.
    var name: String {
        switch self {
        case .fadeThrough: "fade through"
        case .shortSlide: "short slide"
        case .crossFade: "cross-fade"
        case .slide: "slide"
        case .instant: "instant"
        }
    }

    /// The next style in the DEBUG switcher's cycle, wrapping round.
    var next: TabTransitionStyle {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }

    /// Reads a style from its raw value or its name, ignoring case, spaces,
    /// dashes and anything in brackets, so `-LHFTabTransition fade-through`,
    /// `fadethrough` and `fadeThrough` all work.
    static func named(_ text: String) -> TabTransitionStyle? {
        func squeeze(_ value: String) -> String {
            let unbracketed = value.split(separator: "(").first.map(String.init) ?? value
            return unbracketed.lowercased().filter { $0.isLetter }
        }
        let wanted = squeeze(text)
        guard !wanted.isEmpty else { return nil }
        return allCases.first { squeeze($0.rawValue) == wanted || squeeze($0.name) == wanted }
    }

    /// The launch argument the DEBUG switcher reads.
    static let launchArgument = "-LHFTabTransition"

    /// Which style a DEBUG build starts in: the launch argument's, then the
    /// one last chosen on the bar, then the recommendation. A launch argument
    /// that names nothing is ignored rather than trusted.
    static func resolve(arguments: [String], stored: String?) -> TabTransitionStyle {
        if let flag = arguments.firstIndex(of: launchArgument), arguments.indices.contains(flag + 1),
           let style = named(arguments[flag + 1]) {
            return style
        }
        if let stored, let style = named(stored) { return style }
        return recommended
    }
}

#if DEBUG
/// The owner's way to try every style on the phone without a rebuild
/// (2026-12-08). Start with `-LHFTabTransition <name>`, or hold anywhere on
/// the bar for 0.7s: the style moves to the next one, the phone ticks, and
/// its name shows above the bar for a moment. The choice is remembered
/// across launches (`UserDefaults.lhf`), so a style can be lived with for a
/// day; a launch argument wins over it for that launch. Release builds have
/// none of this: their style is `TabTransitionStyle.recommended`, the slide.
@MainActor
final class TabTransitionLab: ObservableObject {
    static let shared = TabTransitionLab()
    static let storageKey = "debugTabTransitionStyleV1"

    @Published private(set) var style: TabTransitionStyle
    /// "2/5 short slide", while it is showing.
    @Published private(set) var toast: String?
    private var toastClear: Task<Void, Never>?

    private init() {
        style = TabTransitionStyle.resolve(arguments: ProcessInfo.processInfo.arguments,
                                           stored: UserDefaults.lhf.string(forKey: Self.storageKey))
    }

    func cycle() {
        style = style.next
        UserDefaults.lhf.set(style.rawValue, forKey: Self.storageKey)
        let position = (TabTransitionStyle.allCases.firstIndex(of: style) ?? 0) + 1
        toast = "\(position)/\(TabTransitionStyle.allCases.count) \(style.name)"
        toastClear?.cancel()
        toastClear = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
#endif

/// How the pages move when the bar changes (2026-12-08). Marco: "when you jump
/// from one page to another it should have a nice jump kind of sensation
/// that's smooth, not just delayed like a jump". Until then the pages
/// swapped in a single frame and only the pill moved.
///
/// A page's look is split in two, and each half has its own animation: its
/// opacity (`fade`) and its movement, offset and scale (`motion`). That split
/// is what lets the fade-through's leaving page vanish where it stands and
/// only then move to the place it will next rise from (`park`).
///
/// Under Reduce Motion nothing moves or scales in any style: the poses keep
/// their opacity only, the pill slides on a plain 0.2s ease, and `slide`
/// cross-fades in 0.2s as it always did.
///
/// Every number lives here so the feel can be tuned in one place.
enum SmoothTabMotion {
    // MARK: Fade through (a DEBUG alternative, and the candidate)

    /// How far below its place a page waits, and rises from.
    static let rise: CGFloat = 10
    /// The page you leave is gone in a tenth of a second, before the one you
    /// open is a third of the way in.
    static let fadeOutDuration: Double = 0.1
    static let fadeOut = Animation.easeOut(duration: fadeOutDuration)
    /// The page you open waits this long, so the two overlap for a few frames
    /// at most and never as two half-pages.
    static let handOff: Double = 0.04
    /// The page you open, and the pill. Critically damped: it settles in
    /// about a quarter of a second and never passes its place, so the end of
    /// the change is crisp rather than soft.
    static let settle = Animation.spring(response: 0.3, dampingFraction: 1)
    /// Moves a page that has just left to the place it will next arrive from,
    /// once it can no longer be seen: it holds still while it fades, then
    /// jumps.
    static let park = Animation.linear(duration: 0.01).delay(fadeOutDuration)

    // MARK: Short slide

    /// The short slide's distance: enough to say which way, too little for
    /// the two pages to sit side by side.
    static let shortSlide: CGFloat = 12

    // MARK: The slide (what a Release build has)

    /// How far a page sat to its side while it was not the one showing.
    static let slide: CGFloat = 28
    /// A hidden page was drawn this much smaller, so the arriving one settled
    /// forward into place.
    static let hiddenScale: CGFloat = 0.985
    /// The arriving page and the pill: a soft spring with a fraction of a
    /// point of overshoot, settled to the eye in about 0.35s.
    static let arrival = Animation.spring(response: 0.34, dampingFraction: 0.86)
    /// The leaving page.
    static let departure = Animation.easeOut(duration: 0.2)
    /// Reduce Motion's fade, and the cross-fade style's.
    static let reducedFade = Animation.easeInOut(duration: 0.2)

    // MARK: Animations

    /// A page's opacity, arriving or leaving.
    static func fade(arriving: Bool, style: TabTransitionStyle, reduceMotion: Bool) -> Animation? {
        switch style {
        case .fadeThrough, .shortSlide: return arriving ? settle.delay(handOff) : fadeOut
        case .crossFade: return reducedFade
        case .slide: return reduceMotion ? reducedFade : (arriving ? arrival : departure)
        case .instant: return nil
        }
    }

    /// A page's offset and scale, arriving or leaving. Under Reduce Motion
    /// the poses hold neither, so whatever this returns moves nothing.
    static func motion(arriving: Bool, style: TabTransitionStyle, reduceMotion: Bool) -> Animation? {
        switch style {
        case .fadeThrough: return arriving ? settle.delay(handOff) : park
        case .shortSlide: return arriving ? settle.delay(handOff) : fadeOut
        case .crossFade: return reducedFade
        case .slide: return reduceMotion ? reducedFade : (arriving ? arrival : departure)
        case .instant: return nil
        }
    }

    /// Mounting or unmounting a page (the degree page, the ask page's first
    /// visit): a transition takes one animation for all of its pose.
    static func transition(arriving: Bool, style: TabTransitionStyle, reduceMotion: Bool) -> Animation? {
        fade(arriving: arriving, style: style, reduceMotion: reduceMotion)
    }

    /// The pill and the glyphs filling in. It starts at once, with no
    /// hand-off: the pill answers the finger, the page follows it.
    static func bar(style: TabTransitionStyle, reduceMotion: Bool) -> Animation? {
        if style == .instant { return nil }
        if reduceMotion { return reducedFade }
        switch style {
        case .fadeThrough, .shortSlide: return settle
        case .crossFade: return reducedFade
        case .slide: return arrival
        case .instant: return nil
        }
    }

    // MARK: Poses

    /// Where `page` waits while `selected` is showing, `distance` to the side
    /// it sits on in the bar: a page to the right of the selected tab waits
    /// to the right and comes in leftwards. Zero for the selected page.
    static func horizontalOffset(of page: SmoothTab, toward selected: SmoothTab, distance: CGFloat) -> CGFloat {
        if page.order == selected.order { return 0 }
        return page.order > selected.order ? distance : -distance
    }

    /// Where a page that is mounted only while showing (the degree page, and
    /// the ask page on its first visit) comes in from. With the tab it left
    /// known, that tab's side; otherwise its own end of the bar, so the degree
    /// page, the rightmost tab, always arrives from the right.
    static func entryOffset(of page: SmoothTab, from previous: SmoothTab?, distance: CGFloat) -> CGFloat {
        if let previous, previous != page { return horizontalOffset(of: page, toward: previous, distance: distance) }
        return page == SmoothTab.allCases.first ? -distance : distance
    }

    /// Where a page that stays mounted (home, and ask after its first visit)
    /// waits while another is showing.
    static func hiddenPose(of page: SmoothTab, toward selected: SmoothTab,
                           style: TabTransitionStyle, reduceMotion: Bool) -> TabPagePose {
        if reduceMotion { return .faded }
        switch style {
        case .fadeThrough:
            return TabPagePose(opacity: 0, scale: 1, x: 0, y: rise)
        case .shortSlide:
            return TabPagePose(opacity: 0, scale: 1,
                               x: horizontalOffset(of: page, toward: selected, distance: shortSlide), y: 0)
        case .slide:
            return TabPagePose(opacity: 0, scale: hiddenScale,
                               x: horizontalOffset(of: page, toward: selected, distance: slide), y: 0)
        case .crossFade, .instant:
            return .faded
        }
    }

    /// Where a page mounted on demand comes in from.
    static func entryPose(of page: SmoothTab, from previous: SmoothTab?,
                          style: TabTransitionStyle, reduceMotion: Bool) -> TabPagePose {
        if reduceMotion { return .faded }
        switch style {
        case .fadeThrough:
            return TabPagePose(opacity: 0, scale: 1, x: 0, y: rise)
        case .shortSlide:
            return TabPagePose(opacity: 0, scale: 1,
                               x: entryOffset(of: page, from: previous, distance: shortSlide), y: 0)
        case .slide:
            return TabPagePose(opacity: 0, scale: hiddenScale,
                               x: entryOffset(of: page, from: previous, distance: slide), y: 0)
        case .crossFade, .instant:
            return .faded
        }
    }

    /// Where a page mounted on demand goes when it is taken away. Only the
    /// degree page ever is, and every other tab is to its left, so a sideways
    /// exit is always toward its own end of the bar. The fade-through's
    /// leaving page does not move.
    static func exitPose(of page: SmoothTab, style: TabTransitionStyle, reduceMotion: Bool) -> TabPagePose {
        if reduceMotion { return .faded }
        switch style {
        case .fadeThrough, .crossFade, .instant:
            return .faded
        case .shortSlide:
            return TabPagePose(opacity: 0, scale: 1, x: entryOffset(of: page, from: nil, distance: shortSlide), y: 0)
        case .slide:
            return TabPagePose(opacity: 0, scale: hiddenScale,
                               x: entryOffset(of: page, from: nil, distance: slide), y: 0)
        }
    }
}

/// The values a page moves through. A plain value, not the modifier that
/// draws it (`TabPagePoseEffect`): a `ViewModifier` is main-actor isolated,
/// and the rules in `SmoothTabMotion` that choose a pose are not.
struct TabPagePose: Equatable, Sendable {
    let opacity: Double
    let scale: CGFloat
    let x: CGFloat
    let y: CGFloat

    static let shown = TabPagePose(opacity: 1, scale: 1, x: 0, y: 0)
    /// Invisible where it stands: the cross-fade's, and every style's under
    /// Reduce Motion.
    static let faded = TabPagePose(opacity: 0, scale: 1, x: 0, y: 0)
}

/// Draws a pose, so a transition and a page that stays mounted draw the same
/// pose identically.
struct TabPagePoseEffect: ViewModifier {
    let pose: TabPagePose

    func body(content: Content) -> some View {
        content
            .opacity(pose.opacity)
            .scaleEffect(pose.scale)
            .offset(x: pose.x, y: pose.y)
    }
}

/// The style in force: the DEBUG switcher's, or the recommendation.
@MainActor
private func currentTabTransitionStyle() -> TabTransitionStyle {
    #if DEBUG
    return TabTransitionLab.shared.style
    #else
    return TabTransitionStyle.recommended
    #endif
}

/// For a page that stays mounted (home, and ask after its first visit): it
/// is shown or hidden in place, never rebuilt, so its state and the
/// dashboard's refresh loop survive every trip to another tab.
///
/// The animations are scoped (`animation(_:body:)`) to the pose alone, so
/// only the page's opacity, scale and offset animate. Nothing inside the
/// page picks them up: not the list, not the banners, not the ask page's
/// rebuild of an empty chat, which happens in the same moment.
///
/// The pages keep their fixed stacking order (home, ask, degree). Raising the
/// page you open was tried and left out: home has no paper of its own, so
/// raised it hides nothing (`TabTransitionStyle`, item 3).
struct TabPageMotion: ViewModifier {
    let page: SmoothTab
    let selected: SmoothTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @ObservedObject private var lab = TabTransitionLab.shared
    #endif

    func body(content: Content) -> some View {
        let shown = page == selected
        let style = currentTabTransitionStyle()
        let pose = shown ? TabPagePose.shown
            : SmoothTabMotion.hiddenPose(of: page, toward: selected, style: style, reduceMotion: reduceMotion)
        content
            .animation(SmoothTabMotion.fade(arriving: shown, style: style, reduceMotion: reduceMotion)) { view in
                view.opacity(pose.opacity)
            }
            .animation(SmoothTabMotion.motion(arriving: shown, style: style, reduceMotion: reduceMotion)) { view in
                view.scaleEffect(pose.scale).offset(x: pose.x, y: pose.y)
            }
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }
}

/// For a page that is not in the tree until it is needed: the degree page,
/// built each time it is opened, and the ask page, built on its first visit.
/// While mounted it moves like any other page (`TabPageMotion`); being
/// mounted or unmounted is a transition from its entry pose or to its exit
/// pose.
///
/// The transition's animation is set only on the update that mounts or
/// unmounts the page (`transaction(value:)` keyed on whether it is
/// mounted), never on any other change under it. That is why the ask
/// page's later rebuilds, which replace its content while it stays mounted,
/// are never animated.
struct TabPageSlot<Value, Content: View>: View {
    let page: SmoothTab
    let selected: SmoothTab
    let arrivingFrom: SmoothTab?
    let value: Value?
    let content: (Value) -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @ObservedObject private var lab = TabTransitionLab.shared
    #endif

    init(_ page: SmoothTab, selected: SmoothTab, arrivingFrom: SmoothTab? = nil, value: Value?,
         @ViewBuilder content: @escaping (Value) -> Content) {
        self.page = page
        self.selected = selected
        self.arrivingFrom = arrivingFrom
        self.value = value
        self.content = content
    }

    var body: some View {
        let style = currentTabTransitionStyle()
        // A real container, not a `Group`: the transaction has to sit on
        // something that outlives the page, or the insertion it is meant to
        // animate would happen above it.
        ZStack {
            if let value {
                content(value)
                    .modifier(TabPageMotion(page: page, selected: selected))
                    .transition(.asymmetric(
                        insertion: .modifier(
                            active: TabPagePoseEffect(pose: SmoothTabMotion.entryPose(
                                of: page, from: arrivingFrom, style: style, reduceMotion: reduceMotion)),
                            identity: TabPagePoseEffect(pose: .shown)),
                        removal: .modifier(
                            active: TabPagePoseEffect(pose: SmoothTabMotion.exitPose(
                                of: page, style: style, reduceMotion: reduceMotion)),
                            identity: TabPagePoseEffect(pose: .shown))))
            }
        }
        .transaction(value: value != nil) { transaction in
            transaction.animation = SmoothTabMotion.transition(arriving: value != nil, style: style,
                                                               reduceMotion: reduceMotion)
        }
    }
}

extension TabPageSlot where Value == Void {
    init(_ page: SmoothTab, selected: SmoothTab, arrivingFrom: SmoothTab? = nil, isMounted: Bool,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(page, selected: selected, arrivingFrom: arrivingFrom, value: isMounted ? () : nil) { _ in
            content()
        }
    }
}

/// The bar itself. Measured from ChatGPT on a 402pt-wide phone: three items
/// about 86pt apart, the group centred, the selected one in a roughly 66x42pt
/// pill that slides between them. The pill wears the todo/all/prev switch's
/// selected-segment fill (`SmoothSegmentStyle.selectedFill`) so the two
/// controls stay one family whichever way that style goes.
///
/// Opaque paper, no divider and no shadow: the page above ends at its top
/// edge (`ContentView` attaches it as a bottom safe-area inset).
struct SmoothTabBar: View {
    @Binding var selection: SmoothTab
    /// The tabs to draw, left to right (`SmoothTab.available(degree:)`): two
    /// where degree mode is not on the install, centred like the three.
    let tabs: [SmoothTab]
    /// Told which tab is about to show, before the selection changes, so the
    /// host can do its costly work (building the ask page) in the same update
    /// as the change and before any animation has started. Done afterwards,
    /// in an `onChange`, the work lands in the next frame and the motion
    /// stutters at its start.
    let willSelect: (SmoothTab) -> Void
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if DEBUG
    @ObservedObject private var lab = TabTransitionLab.shared
    #endif

    static let itemWidth: CGFloat = 86
    static let pillSize = CGSize(width: 66, height: 42)
    /// The glyphs' box and their one stroke weight: thin like ChatGPT's,
    /// heavy enough to hold on the muted colour in sunlight.
    static let glyphSize: CGFloat = 24
    static let glyphStroke: CGFloat = 1.75
    /// How long a hold on the bar takes to change the DEBUG style.
    static let labHold: Double = 0.7

    init(selection: Binding<SmoothTab>, tabs: [SmoothTab] = SmoothTab.allCases,
         willSelect: @escaping (SmoothTab) -> Void = { _ in }) {
        _selection = selection
        self.tabs = tabs
        self.willSelect = willSelect
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                let isSelected = tab == selection
                Button { select(tab) } label: {
                    glyph(tab, isSelected: isSelected)
                        .frame(width: Self.itemWidth, height: Self.pillSize.height)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(SmoothSegmentStyle.selectedFill)
                                    .frame(width: Self.pillSize.width, height: Self.pillSize.height)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        // The pill and the glyphs filling in start with the tap and land with
        // the page (`SmoothTabMotion.bar`).
        .animation(SmoothTabMotion.bar(style: currentTabTransitionStyle(), reduceMotion: reduceMotion),
                   value: selection)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.smoothPaper)
        #if os(iOS)
        .sensoryFeedback(.selection, trigger: selection)
        #endif
        #if DEBUG
        .contentShape(Rectangle())
        .simultaneousGesture(LongPressGesture(minimumDuration: Self.labHold).onEnded { _ in lab.cycle() })
        .overlay(alignment: .top) { labToast }
        #if os(iOS)
        .sensoryFeedback(.impact(weight: .light), trigger: lab.style)
        #endif
        #endif
    }

    #if DEBUG
    /// The style's name, just above the bar, for a moment after a change.
    private var labToast: some View {
        ZStack {
            if let toast = lab.toast {
                Text(toast)
                    .font(.lhfMono(12, weight: .medium))
                    .foregroundStyle(Color.smoothPaper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.smoothInk))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: lab.toast)
        .offset(y: -36)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    #endif

    /// Outline always; the fill fades in under it when selected, so the
    /// selected glyph is the outline's own shape, solid.
    private func glyph(_ tab: SmoothTab, isSelected: Bool) -> some View {
        let shape = SmoothTabGlyph(tab: tab)
        let ink = isSelected ? Color.smoothInk : Color.smoothMuted
        return ZStack {
            shape.fill(ink).opacity(isSelected ? 1 : 0)
            shape.stroke(ink, style: StrokeStyle(lineWidth: Self.glyphStroke, lineCap: .round, lineJoin: .round))
        }
        .frame(width: Self.glyphSize, height: Self.glyphSize)
        .accessibilityHidden(true)
    }

    private func select(_ tab: SmoothTab) {
        guard tab != selection else { return }
        // The host's work first, in this same update, so the change starts
        // with nothing left to build.
        willSelect(tab)
        // Not wrapped in an animation block, on purpose: a transaction would
        // animate everything under `ContentView` that changes with it. The
        // pages animate their own pose (`TabPageMotion`, `TabPageSlot`) and
        // the pill animates on the HStack above, each scoped to itself.
        selection = tab
    }
}
