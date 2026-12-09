import Foundation
import SwiftUI
import Testing
@testable import LowHangingFruitUI

/// The bottom bar and the more grid (2026-12-08, the owner's request to copy
/// ChatGPT's layout). Layout is not rendered by the package runner, so the
/// pure rules are tested directly and the wiring is pinned by what the source
/// says, as `VisualStructureTests` does.
@Suite("Tab bar and more grid")
struct TabBarTests {
    private func uiSource(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("the bar has home, ask and more, in that order; VoiceOver calls ask the wizard")
    func tabs() {
        #expect(SmoothTab.allCases == [.home, .ask, .more])
        #expect(SmoothTab.allCases.map(\.order) == [0, 1, 2])
        // The AI page is being renamed "wizard" (2026-12-08).
        #expect(SmoothTab.allCases.map(\.label) == ["home", "wizard", "more"])
    }

    // MARK: The glyphs (2026-12-08: "make the home more simple, same one as ChatGPT")

    private func glyph(_ tab: SmoothTab, in rect: CGRect = CGRect(x: 0, y: 0, width: 24, height: 24)) -> Path {
        SmoothTabGlyph(tab: tab).path(in: rect)
    }

    @Test("the three glyphs are one optical size: 15 to 18 units across and tall, with room for the stroke")
    func glyphsShareOneSize() {
        for tab in SmoothTab.allCases {
            let box = glyph(tab).boundingRect
            #expect(!glyph(tab).isEmpty, "\(tab) draws nothing")
            #expect((15...18).contains(box.width), "\(tab) is \(box.width) wide")
            #expect((15...18).contains(box.height), "\(tab) is \(box.height) tall")
            // A 1.75pt stroke reaches 0.875 outside the outline; keep it inside the box.
            #expect(box.minX >= 1 && box.minY >= 1 && box.maxX <= 23 && box.maxY <= 23, "\(tab) would clip: \(box)")
        }
    }

    @Test("the house is one outline with an open door; the grid is four circles with gaps; the sparkle is solid at its heart")
    func glyphShapes() {
        let house = glyph(.home)
        #expect(house.contains(CGPoint(x: 6, y: 17)))          // a wall
        #expect(!house.contains(CGPoint(x: 12, y: 19.5)))      // the door stays open when filled
        #expect(house.contains(CGPoint(x: 12, y: 8)))          // under the roof
        let circles = glyph(.more)
        for x in [7.15, 16.85] as [CGFloat] {
            for y in [7.15, 16.85] as [CGFloat] {
                #expect(circles.contains(CGPoint(x: x, y: y)))
            }
        }
        #expect(!circles.contains(CGPoint(x: 12, y: 12)))      // the gap between them
        let sparkles = glyph(.ask)
        #expect(sparkles.contains(CGPoint(x: 10.5, y: 13.25))) // the big star
        #expect(sparkles.contains(CGPoint(x: 18, y: 6)))       // the small one
        #expect(!sparkles.contains(CGPoint(x: 15, y: 9)))      // apart from each other
    }

    @Test("a glyph scales with its rect and stays centred in a wide one")
    func glyphScales() {
        let small = glyph(.home).boundingRect
        let large = glyph(.home, in: CGRect(x: 0, y: 0, width: 48, height: 48)).boundingRect
        #expect(abs(large.width - small.width * 2) < 0.01)
        let wide = glyph(.home, in: CGRect(x: 0, y: 0, width: 100, height: 24)).boundingRect
        #expect(abs(wide.midX - 50) < 0.5)
    }

    @Test("the bar draws its own glyphs, outline always, filled when selected, one stroke weight")
    func barUsesGlyphs() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        #expect(!bar.contains("Image(systemName:"))
        #expect(bar.contains("SmoothTabGlyph(tab: tab)"))
        #expect(bar.contains("shape.fill(ink).opacity(isSelected ? 1 : 0)"))
        #expect(bar.contains("StrokeStyle(lineWidth: Self.glyphStroke, lineCap: .round, lineJoin: .round)"))
        #expect(SmoothTabBar.glyphStroke == 1.75)
        #expect(SmoothTabBar.glyphSize == 24)
    }

    /// Profile became two tiles on 2026-12-08 (Marco: classes, reminders);
    /// ambassador mode went behind the gear, so it is never a tile.
    @Test("the tiles are sweeper, degree, classes, reminders, in that order")
    func tileOrder() {
        #expect(MoreGridView.tiles(degreeAvailable: true, ambassadorSignedIn: true)
                == [.sweeper, .degree, .classes, .reminders])
    }

    @Test("degree is hidden when unavailable; being an ambassador adds no tile; settings is never a tile")
    func tileGates() {
        for signedIn in [false, true] {
            #expect(MoreGridView.tiles(degreeAvailable: false, ambassadorSignedIn: signedIn)
                    == [.sweeper, .classes, .reminders])
            #expect(MoreGridView.tiles(degreeAvailable: true, ambassadorSignedIn: signedIn)
                    == [.sweeper, .degree, .classes, .reminders])
            for degree in [false, true] {
                #expect(!MoreGridView.tiles(degreeAvailable: degree, ambassadorSignedIn: signedIn).contains(.settings))
            }
        }
    }

    @Test("tile titles are lowercase and the symbols are the agreed ones")
    func tileLook() {
        #expect(MoreTile.allCases.map(\.title) == ["sweeper", "degree", "classes", "reminders", "settings"])
        #expect(MoreTile.allCases.allSatisfy { $0.title == $0.title.lowercased() })
        #expect(MoreTile.sweeper.symbol == "alarm.fill")
        #expect(MoreTile.degree.symbol == "stairs")
        #expect(MoreTile.classes.symbol == "books.vertical.fill")
        #expect(MoreTile.reminders.symbol == "bell.fill")
        #expect(MoreTile.settings.symbol == "gearshape")
    }

    /// Marco, 2026-12-08: "Center everything in the last page", and a gear
    /// at the top right like ChatGPT's. The gear sits where the megaphone
    /// sits on home (the header's 18pt + megaphone-high row, 20pt in), drawn like the
    /// header's squircles, and opens the settings page through the grid's
    /// own `open`.
    @Test("the grid is centred on the page and the gear opens settings from the top right")
    func centredGridAndGear() throws {
        let more = try uiSource("MoreGridView.swift")
        #expect(more.contains("GeometryReader { page in"))
        #expect(more.contains(".frame(maxWidth: .infinity, minHeight: page.size.height)"))
        #expect(more.contains(".padding(.vertical, Self.headerTop + Self.headerRow)"))
        #expect(!more.contains(".padding(.top, 18 + 48)"))
        #expect(more.contains(".overlay(alignment: .topTrailing) { gearButton }"))
        #expect(more.contains("Button { open(.settings) }"))
        #expect(more.contains(".frame(width: ContentView.headerButtonSize, height: ContentView.headerButtonSize)"))
        #expect(more.contains("cornerRadius: ContentView.headerButtonSize * 0.32"))
        #expect(more.contains("private static let headerTop: CGFloat = 18"))
        #expect(more.contains("private static let headerRow: CGFloat = ContentView.headerButtonSize"))
        #expect(more.contains("private static let edge: CGFloat = 20"))
        #expect(MoreTile.settings.accessibilityLabel == "settings")
    }

    @Test("the dashboard keeps its lifecycle: pages are layered, not swapped, and the ask button is gone")
    func dashboardWiring() throws {
        let source = try uiSource("ContentView.swift")
        let pages = try #require(source.range(of: "private var tabPages: some View"))
        let tail = String(source[pages.lowerBound...].prefix(1800))
        // Home is always alive, posed in place rather than removed; ask is
        // mounted once its snapshot exists; the more grid only while open.
        #expect(tail.contains("dashboardPage\n                .modifier(TabPageMotion(page: .home, selected: tab))"))
        #expect(tail.contains("TabPageSlot(.ask, selected: tab, arrivingFrom: askArrivesFrom, value: askSnapshot) { snapshot in"))
        #expect(tail.contains("TabPageSlot(.more, selected: tab, isMounted: tab == .more) {"))
        #expect(!tail.contains("withAnimation"))
        // A hidden page takes no touches and is hidden from VoiceOver.
        let bar = try uiSource("SmoothTabBar.swift")
        let motion = try #require(bar.range(of: "struct TabPageMotion: ViewModifier"))
        let motionBody = String(bar[motion.lowerBound...].prefix(2200))
        #expect(motionBody.contains(".allowsHitTesting(shown)"))
        #expect(motionBody.contains(".accessibilityHidden(!shown)"))
        #expect(!source.contains("TabView("))
        #expect(source.contains("SmoothTabBar(selection: $tab, willSelect: prepareForTab)"))
        #expect(source.contains(".safeAreaInset(edge: .bottom, spacing: 0)"))
        #expect(source.contains("@State private var tab: SmoothTab = .home"))
        #expect(source.contains("-LHFShowAssistant\") { tab = .ask"))
        #expect(!source.contains("NavigationLink"))
        #expect(!source.contains("DashRoute.assistant"))
    }

    @Test("an empty chat is rebuilt when ask is opened; a chat in progress is not")
    func askRebuild() throws {
        let source = try uiSource("ContentView.swift")
        #expect(source.contains("if askSnapshot == nil || askIsFresh { rebuildAskPage() }"))
        // The inputs are captured when the page is rebuilt, never in `body`,
        // and the page is `.equatable()` on its generation alone.
        let rebuild = try #require(source.range(of: "private func rebuildAskPage()"))
        let rebuildBody = String(source[rebuild.lowerBound...].prefix(900))
        #expect(rebuildBody.contains("askSnapshot = AskSnapshot("))
        #expect(rebuildBody.contains("askGeneration += 1"))
        #expect(source.contains(".equatable()"))
        #expect(source.contains("lhs.generation == rhs.generation"))
        #expect(!source.contains("private var askPage"))
        #expect(source.contains("embeddedInTab: true"))
        let assistant = try uiSource("AssistantView.swift")
        #expect(assistant.contains("embeddedInTab: Bool = false"))
        #expect(assistant.contains("onFreshChange: ((Bool) -> Void)? = nil"))
        // The composer is never focused by the view itself.
        #expect(!assistant.contains("composerFocused = true"))
    }

    @Test("the more grid opens the Sweeper sheet and pushes the rest, the gear's settings included")
    func tileActions() throws {
        let source = try uiSource("ContentView.swift")
        let open = try #require(source.range(of: "private func openMoreTile"))
        let body = String(source[open.lowerBound...].prefix(400))
        #expect(body.contains("case .sweeper: showSweeper = true"))
        #expect(body.contains("case .degree: path.append(.degree)"))
        #expect(body.contains("case .classes: path.append(.classes)"))
        #expect(body.contains("case .reminders: path.append(.reminders)"))
        #expect(body.contains("case .settings: path.append(.settings)"))
        #expect(!body.contains(".profile"))
        #expect(!body.contains(".ambassador"))
    }

    // MARK: The page change (2026-12-08: "a nice jump kind of sensation that's smooth")
    //
    // The first try slid the pages sideways. The same night (Marco: "not that
    // clean") it became one of five styles, `slide`, kept in DEBUG builds for
    // comparison; a Release build fades through (`TabTransitionTests`). These
    // pin that `slide` is still the first try, number for number.

    @Test("a hidden page waits on its own side of the bar; the selected one sits still")
    func hiddenOffsets() {
        let d = SmoothTabMotion.slide
        #expect(d == 28)
        #expect(SmoothTabMotion.horizontalOffset(of: .home, toward: .home, distance: d) == 0)
        #expect(SmoothTabMotion.horizontalOffset(of: .home, toward: .ask, distance: d) == -d)
        #expect(SmoothTabMotion.horizontalOffset(of: .home, toward: .more, distance: d) == -d)
        #expect(SmoothTabMotion.horizontalOffset(of: .ask, toward: .home, distance: d) == d)
        #expect(SmoothTabMotion.horizontalOffset(of: .ask, toward: .more, distance: d) == -d)
        #expect(SmoothTabMotion.horizontalOffset(of: .more, toward: .ask, distance: d) == d)
        // Going home to ask: home leaves to the left, ask arrives from the right.
        #expect(SmoothTabMotion.horizontalOffset(of: .home, toward: .ask, distance: d) < 0)
        #expect(SmoothTabMotion.horizontalOffset(of: .ask, toward: .home, distance: d) > 0)
        // The slide style's hidden pose is that offset.
        #expect(SmoothTabMotion.hiddenPose(of: .home, toward: .ask, style: .slide, reduceMotion: false).x == -d)
        #expect(SmoothTabMotion.hiddenPose(of: .ask, toward: .home, style: .slide, reduceMotion: false).x == d)
    }

    @Test("a page mounted on demand enters from the tab it left, or from its own end of the bar")
    func entryOffsets() {
        let d = SmoothTabMotion.slide
        #expect(SmoothTabMotion.entryOffset(of: .ask, from: .home, distance: d) == d)
        #expect(SmoothTabMotion.entryOffset(of: .ask, from: .more, distance: d) == -d)
        // The more grid is the rightmost tab: always from the right.
        #expect(SmoothTabMotion.entryOffset(of: .more, from: nil, distance: d) == d)
        #expect(SmoothTabMotion.entryOffset(of: .more, from: .ask, distance: d) == d)
        #expect(SmoothTabMotion.entryOffset(of: .home, from: nil, distance: d) == -d)
        #expect(SmoothTabMotion.entryOffset(of: .ask, from: .ask, distance: d) == d)
        #expect(SmoothTabMotion.entryPose(of: .ask, from: .more, style: .slide, reduceMotion: false).x == -d)
        // The more grid leaves the way it came: to the right.
        #expect(SmoothTabMotion.exitPose(of: .more, style: .slide, reduceMotion: false).x == d)
    }

    @Test("the hidden pose is small and to the side, except under Reduce Motion, where it only fades")
    func poses() {
        let hidden = SmoothTabMotion.hiddenPose(of: .ask, toward: .home, style: .slide, reduceMotion: false)
        #expect(hidden.opacity == 0 && hidden.scale == SmoothTabMotion.hiddenScale && hidden.x == 28 && hidden.y == 0)
        #expect(SmoothTabMotion.hiddenScale == 0.985)
        let reduced = SmoothTabMotion.hiddenPose(of: .ask, toward: .home, style: .slide, reduceMotion: true)
        #expect(reduced.opacity == 0 && reduced.scale == 1 && reduced.x == 0 && reduced.y == 0)
        #expect(TabPagePose.shown.opacity == 1 && TabPagePose.shown.scale == 1
                && TabPagePose.shown.x == 0 && TabPagePose.shown.y == 0)
    }

    @Test("the arrival springs, the departure eases out faster, Reduce Motion is one short fade")
    func animations() {
        for curve in [SmoothTabMotion.fade, SmoothTabMotion.motion, SmoothTabMotion.transition] {
            #expect(curve(true, .slide, false) == SmoothTabMotion.arrival)
            #expect(curve(false, .slide, false) == SmoothTabMotion.departure)
            #expect(curve(true, .slide, true) == SmoothTabMotion.reducedFade)
            #expect(curve(false, .slide, true) == SmoothTabMotion.reducedFade)
        }
        #expect(SmoothTabMotion.bar(style: .slide, reduceMotion: false) == SmoothTabMotion.arrival)
        #expect(SmoothTabMotion.bar(style: .slide, reduceMotion: true) == SmoothTabMotion.reducedFade)
        #expect(SmoothTabMotion.arrival == .spring(response: 0.34, dampingFraction: 0.86))
        #expect(SmoothTabMotion.departure == .easeOut(duration: 0.2))
        #expect(SmoothTabMotion.reducedFade == .easeInOut(duration: 0.2))
    }

    @Test("only the pages' own pose animates: no transaction on the tab change, the pill rides the bar's curve")
    func scopedPageAnimation() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        // The tab change is never wrapped in an animation block, which would
        // animate everything under ContentView that changes with it.
        #expect(!bar.contains("withAnimation"))
        // The page's pose is animated in scoped bodies, so nothing inside the
        // page (the list, the banners, the ask page's rebuild) picks it up.
        #expect(bar.contains(".animation(SmoothTabMotion.fade(arriving: shown, style: style, reduceMotion: reduceMotion)) { view in"))
        #expect(bar.contains(".animation(SmoothTabMotion.motion(arriving: shown, style: style, reduceMotion: reduceMotion)) { view in"))
        // A page mounted on demand animates only the update that mounts it.
        #expect(bar.contains(".transaction(value: value != nil) { transaction in"))
        #expect(bar.contains("ZStack {\n            if let value {"))
        // The pill and the haptic start with the tap.
        #expect(bar.contains(".animation(SmoothTabMotion.bar(style: currentTabTransitionStyle(), reduceMotion: reduceMotion),\n                   value: selection)"))
        #expect(bar.contains(".sensoryFeedback(.selection, trigger: selection)"))
        // The ask page's first visit records where it came from: in the
        // bar's tap, or, for a change the bar did not make, in the handler.
        let source = try uiSource("ContentView.swift")
        #expect(source.contains("if askSnapshot == nil { askArrivesFrom = tab }"))
        #expect(source.contains("guard newTab == .ask, askSnapshot == nil else { return }\n                askArrivesFrom = oldTab"))
        #expect(source.components(separatedBy: "askArrivesFrom = ").count == 3)
    }

    @Test("the bar's pill and the switch's highlight are one token")
    func pillMatchesSwitch() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        let controls = try uiSource("DashboardControls.swift")
        #expect(bar.contains(".fill(SmoothSegmentStyle.selectedFill)"))
        #expect(controls.contains(".fill(SmoothSegmentStyle.selectedFill)"))
        // Marco, 2026-12-08: "the picked one is filled, the other ones are
        // white", then, on the phone, the cream back with both colours a
        // step lighter; the fill still touches the outline.
        #expect(controls.contains("static let track: Color = Color.smoothSurface.opacity(0.42)"))
        #expect(controls.contains("static let selectedFill: Color = Color.smoothRule.opacity(0.55)"))
        #expect(controls.contains("static let trackStroke: Color = Color.smoothRule.opacity(0.55)"))
        #expect(!controls.contains("        .padding(3)\n        .frame(maxWidth: .infinity)"))
        #expect(controls.contains(".frame(height: 38)"))
        #expect(!bar.contains("smoothRule"))
    }

    @Test("tiles are drawn like the header squircles: 18% fill, 48% stroke, ink glyph")
    func tileColours() throws {
        let more = try uiSource("MoreGridView.swift")
        #expect(more.contains(".fill(tile.accent.opacity(0.18))"))
        #expect(more.contains(".stroke(tile.accent.opacity(0.48), lineWidth: 1.25)"))
        #expect(more.contains(".foregroundStyle(tile.accentInk)"))
    }
}
