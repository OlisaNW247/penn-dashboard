import SwiftUI

/// The three pages of the bottom bar: the dashboard, the ask chat, and the
/// grid of everything else.
///
/// Added 2026-12-08 at the owner's request, copying the ChatGPT iPhone app's
/// layout (a three-button bar, a chat page, and a "more" grid of big tiles).
/// The app always opens on `.home`; nothing persists the choice.
enum SmoothTab: Hashable, CaseIterable {
    case home, ask, more

    /// Lowercase, as the rest of the app speaks, and read aloud by VoiceOver.
    /// The ask page is being renamed "wizard" (2026-12-08, another session's
    /// work on `AssistantView`), so VoiceOver says the new name already; the
    /// case keeps its name because the rest of the app routes on `.ask`.
    var label: String {
        switch self {
        case .home: "home"
        case .ask: "wizard"
        case .more: "more"
        }
    }

    /// Left to right, the order the bar draws them in. The page transition
    /// reads it to know which side a page arrives from.
    var order: Int { SmoothTab.allCases.firstIndex(of: self) ?? 0 }
}

/// The bar's three glyphs, drawn here rather than taken from SF Symbols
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
        case .more: raw = Self.circles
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

    /// Four circles in a square, ChatGPT's "more": 7.3 units across with
    /// 2.4 between them, measured to the outside of a 1.75pt stroke.
    static let circles: Path = {
        var path = Path()
        let radius: CGFloat = 2.775
        for x in [7.15, 16.85] as [CGFloat] {
            for y in [7.15, 16.85] as [CGFloat] {
                path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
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

/// How the pages move when the bar changes (2026-12-08). Marco: "when you jump
/// from one page to another it should have a nice jump kind of sensation
/// that's smooth, not just delayed like a jump". Until then the pages
/// swapped in a single frame and only the pill moved.
///
/// The page you open arrives from its own side of the bar, 28pt out and
/// slightly small, on a soft spring; the page you leave eases out the other
/// way in 0.2s, faster than the arrival so the two are never both half there
/// (a straight cross-fade of two full pages reads as mud). The pill rides the
/// same spring, so it lands with the page. Under Reduce Motion nothing moves
/// or scales: both pages cross-fade in 0.2s.
///
/// Every number lives here so the feel can be tuned in one place.
enum SmoothTabMotion {
    /// How far a page sits to its side while it is not the one showing.
    /// Small on purpose: a full-width slide is a navigation push, and these
    /// pages are siblings.
    static let slide: CGFloat = 28
    /// A hidden page is drawn this much smaller, so the arriving one settles
    /// forward into place: the "jump" without a bounce.
    static let hiddenScale: CGFloat = 0.985
    /// The arriving page and the pill. A soft spring: at 0.86 damping the
    /// overshoot is a fraction of a point, felt rather than seen, and it is
    /// settled to the eye in about 0.35s.
    static let arrival = Animation.spring(response: 0.34, dampingFraction: 0.86)
    /// The leaving page. Out of the way before the arrival is half done.
    static let departure = Animation.easeOut(duration: 0.2)
    /// Reduce Motion: a plain cross-fade, both ways.
    static let reducedFade = Animation.easeInOut(duration: 0.2)

    static func animation(arriving: Bool, reduceMotion: Bool) -> Animation {
        if reduceMotion { return reducedFade }
        return arriving ? arrival : departure
    }

    /// Where `page` waits while `selected` is showing: off to the side it
    /// sits on in the bar, so a page to the right of the selected tab waits
    /// to the right and slides in leftwards. Zero for the selected page.
    static func hiddenOffset(of page: SmoothTab, toward selected: SmoothTab) -> CGFloat {
        if page.order == selected.order { return 0 }
        return page.order > selected.order ? slide : -slide
    }

    /// Where a page that is mounted only while showing (the more grid, and
    /// the ask page on its first visit) comes in from. With the tab it left
    /// known, that tab's side; otherwise its own end of the bar, so the more
    /// grid, the rightmost tab, always arrives from the right.
    static func entryOffset(of page: SmoothTab, from previous: SmoothTab?) -> CGFloat {
        if let previous, previous != page { return hiddenOffset(of: page, toward: previous) }
        return page == SmoothTab.allCases.first ? -slide : slide
    }
}

/// The three values a page moves through, as one modifier so a transition
/// and a page that stays mounted draw the hidden pose identically.
struct TabPagePose: ViewModifier {
    let opacity: Double
    let scale: CGFloat
    let offset: CGFloat

    static let shown = TabPagePose(opacity: 1, scale: 1, offset: 0)

    static func hidden(offset: CGFloat, reduceMotion: Bool) -> TabPagePose {
        reduceMotion
            ? TabPagePose(opacity: 0, scale: 1, offset: 0)
            : TabPagePose(opacity: 0, scale: SmoothTabMotion.hiddenScale, offset: offset)
    }

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .scaleEffect(scale)
            .offset(x: offset)
    }
}

/// For a page that stays mounted (home, and ask after its first visit): it
/// is shown or hidden in place, never rebuilt, so its state and the
/// dashboard's refresh loop survive every trip to another tab.
///
/// The animation is scoped (`animation(_:body:)`) to the pose alone, so only
/// the page's opacity, scale and offset animate. Nothing inside the page
/// picks the animation up: not the list, not the banners, not the ask
/// page's rebuild of an empty chat, which happens in the same moment.
struct TabPageMotion: ViewModifier {
    let page: SmoothTab
    let selected: SmoothTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shown = page == selected
        content
            .animation(SmoothTabMotion.animation(arriving: shown, reduceMotion: reduceMotion)) { view in
                view.modifier(shown ? TabPagePose.shown : TabPagePose.hidden(
                    offset: SmoothTabMotion.hiddenOffset(of: page, toward: selected),
                    reduceMotion: reduceMotion))
            }
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
    }
}

/// For a page that is not in the tree until it is needed: the more grid,
/// built each time it is opened, and the ask page, built on its first visit.
/// While mounted it moves like any other page (`TabPageMotion`); being
/// mounted or unmounted is a transition from or to the same hidden pose.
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

    init(_ page: SmoothTab, selected: SmoothTab, arrivingFrom: SmoothTab? = nil, value: Value?,
         @ViewBuilder content: @escaping (Value) -> Content) {
        self.page = page
        self.selected = selected
        self.arrivingFrom = arrivingFrom
        self.value = value
        self.content = content
    }

    var body: some View {
        // A real container, not a `Group`: the transaction has to sit on
        // something that outlives the page, or the insertion it is meant to
        // animate would happen above it.
        ZStack {
            if let value {
                content(value)
                    .modifier(TabPageMotion(page: page, selected: selected))
                    .transition(.modifier(
                        active: TabPagePose.hidden(
                            offset: SmoothTabMotion.entryOffset(of: page, from: arrivingFrom),
                            reduceMotion: reduceMotion),
                        identity: TabPagePose.shown))
            }
        }
        .transaction(value: value != nil) { transaction in
            transaction.animation = SmoothTabMotion.animation(arriving: value != nil, reduceMotion: reduceMotion)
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
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let itemWidth: CGFloat = 86
    static let pillSize = CGSize(width: 66, height: 42)
    /// The glyphs' box and their one stroke weight: thin like ChatGPT's,
    /// heavy enough to hold on the muted colour in sunlight.
    static let glyphSize: CGFloat = 24
    static let glyphStroke: CGFloat = 1.75

    var body: some View {
        HStack(spacing: 0) {
            ForEach(SmoothTab.allCases, id: \.self) { tab in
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
        // The pill and the glyphs filling in ride the page's arrival spring,
        // so the bar and the page land together.
        .animation(SmoothTabMotion.animation(arriving: true, reduceMotion: reduceMotion), value: selection)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.smoothPaper)
        #if os(iOS)
        .sensoryFeedback(.selection, trigger: selection)
        #endif
    }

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
        // Not wrapped in an animation block, on purpose: a transaction would
        // animate everything under `ContentView` that changes with it. The
        // pages animate their own pose (`TabPageMotion`, `TabPageSlot`) and
        // the pill animates on the HStack above, each scoped to itself.
        selection = tab
    }
}
