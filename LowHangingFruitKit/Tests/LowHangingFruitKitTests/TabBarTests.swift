import Foundation
import SwiftUI
import Testing
@testable import LowHangingFruitUI

/// The bottom bar (2026-12-08, the owner's request to copy ChatGPT's layout;
/// its third tab became degree mode on 2026-12-11 and the more grid and the
/// calendar were removed). Layout is not rendered by the package runner, so the
/// pure rules are tested directly and the wiring is pinned by what the source
/// says, as `VisualStructureTests` does.
@Suite("Tab bar")
struct TabBarTests {
    private func uiSource(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("the bar has home, ask and degree, in that order; VoiceOver calls ask the wizard")
    func tabs() {
        #expect(SmoothTab.allCases == [.home, .ask, .degree])
        #expect(SmoothTab.allCases.map(\.order) == [0, 1, 2])
        // The AI page is being renamed "wizard" (2026-12-08).
        #expect(SmoothTab.allCases.map(\.label) == ["home", "wizard", "degree"])
    }

    @Test("the bar shows degree only where the install has it, and home and wizard keep their places either way")
    func availableTabs() throws {
        #expect(SmoothTab.available(degree: true) == [.home, .ask, .degree])
        #expect(SmoothTab.available(degree: false) == [.home, .ask])
        #expect(!SmoothTab.available(degree: false).contains(.degree))
        // `order` comes from `allCases`, so the slide's direction does not
        // change with the list the bar draws.
        #expect(SmoothTab.available(degree: false).map(\.order) == [0, 1])
        #expect(SmoothTab.available(degree: true).map(\.order) == [0, 1, 2])
        // The bar draws the list it is given, and ContentView gives it the
        // install's list and can never leave `tab` on a tab that is not drawn.
        let bar = try uiSource("SmoothTabBar.swift")
        #expect(bar.contains("ForEach(tabs, id: \\.self) { tab in"))
        #expect(!bar.contains("ForEach(SmoothTab.allCases"))
        let content = try uiSource("ContentView.swift")
        #expect(content.contains("SmoothTab.available(degree: state.degreeFeatureAvailable)"))
        #expect(content.contains("SmoothTabBar(selection: $tab, tabs: availableTabs, willSelect: prepareForTab)"))
        #expect(content.contains("if !available && tab == .degree { tab = .home }"))
        #expect(content.contains("-LHFShowDegree\") { tab = .degree }"))
    }

    @Test("degree is a graduation cap: drawn in both states, board and bowl solid, the middle of the diamond's point clear of the bowl's outline")
    func degreeGlyph() throws {
        let cap = glyph(.degree)
        #expect(!cap.isEmpty)
        #expect(cap.contains(CGPoint(x: 12, y: 9.5)))     // the board
        #expect(cap.contains(CGPoint(x: 12, y: 16)))      // the bowl under it
        #expect(!cap.contains(CGPoint(x: 3, y: 18)))      // nothing in the lower corners
        #expect(!cap.contains(CGPoint(x: 21, y: 18)))
        // The tassel hangs from the board's right corner, below it.
        #expect(cap.boundingRect.maxX >= 20)
        // Outline idle and filled selected is the bar's one rule for every
        // tab, so degree needs no drawing of its own for either state.
        let bar = try uiSource("SmoothTabBar.swift")
        #expect(bar.contains("case .degree: raw = Self.gradCap"))
        #expect(!bar.contains("static let circles"))
    }

    // MARK: The glyphs (2026-12-08: "make the home more simple, same one as ChatGPT")

    private func glyph(_ tab: SmoothTab, in rect: CGRect = CGRect(x: 0, y: 0, width: 24, height: 24)) -> Path {
        SmoothTabGlyph(tab: tab).path(in: rect)
    }

    @Test("the glyphs are one optical size: 15 to 18 units across and tall, with room for the stroke")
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

    @Test("the house is one outline with an open door; the sparkle is solid at its heart")
    func glyphShapes() {
        let house = glyph(.home)
        #expect(house.contains(CGPoint(x: 6, y: 17)))          // a wall
        #expect(!house.contains(CGPoint(x: 12, y: 19.5)))      // the door stays open when filled
        #expect(house.contains(CGPoint(x: 12, y: 8)))          // under the roof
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

    @Test("the dashboard keeps its lifecycle: pages are layered, not swapped, and the ask button is gone")
    func dashboardWiring() throws {
        let source = try uiSource("ContentView.swift")
        let pages = try #require(source.range(of: "private var tabPages: some View"))
        let tail = String(source[pages.lowerBound...].prefix(1800))
        // Home is always alive, posed in place rather than removed; ask is
        // mounted once its snapshot exists; the degree page only while open
        // and only where the install has degree mode.
        #expect(tail.contains("dashboardPage\n                .modifier(TabPageMotion(page: .home, selected: tab))"))
        #expect(tail.contains("TabPageSlot(.ask, selected: tab, arrivingFrom: askArrivesFrom, value: askSnapshot) { snapshot in"))
        #expect(tail.contains("TabPageSlot(.degree, selected: tab, isMounted: tab == .degree && state.degreeFeatureAvailable) {"))
        #expect(tail.contains("DegreeProgressView()\n                    .environmentObject(state)"))
        #expect(!tail.contains("withAnimation"))
        // A hidden page takes no touches and is hidden from VoiceOver.
        let bar = try uiSource("SmoothTabBar.swift")
        let motion = try #require(bar.range(of: "struct TabPageMotion: ViewModifier"))
        let motionBody = String(bar[motion.lowerBound...].prefix(2200))
        #expect(motionBody.contains(".allowsHitTesting(shown)"))
        #expect(motionBody.contains(".accessibilityHidden(!shown)"))
        #expect(!source.contains("TabView("))
        #expect(source.contains("SmoothTabBar(selection: $tab, tabs: availableTabs, willSelect: prepareForTab)"))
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

    // MARK: The page change (2026-12-08: "a nice jump kind of sensation that's smooth")
    //
    // The slide is one of five styles since the same night (Marco: "not that
    // clean", then, having used it, "not that bad"). It is still what a
    // Release build has; the other four are DEBUG-only (`TabTransitionTests`).
    // These pin that `slide` is still the first try, number for number.

    @Test("a hidden page waits on its own side of the bar; the selected one sits still")
    func hiddenOffsets() {
        let d = SmoothTabMotion.slide
        #expect(d == 28)
        #expect(SmoothTabMotion.horizontalOffset(of: .home, toward: .home, distance: d) == 0)
        #expect(SmoothTabMotion.horizontalOffset(of: .home, toward: .ask, distance: d) == -d)
        #expect(SmoothTabMotion.horizontalOffset(of: .home, toward: .degree, distance: d) == -d)
        #expect(SmoothTabMotion.horizontalOffset(of: .ask, toward: .home, distance: d) == d)
        #expect(SmoothTabMotion.horizontalOffset(of: .ask, toward: .degree, distance: d) == -d)
        #expect(SmoothTabMotion.horizontalOffset(of: .degree, toward: .ask, distance: d) == d)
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
        #expect(SmoothTabMotion.entryOffset(of: .ask, from: .degree, distance: d) == -d)
        // The degree page is the rightmost tab: always from the right.
        #expect(SmoothTabMotion.entryOffset(of: .degree, from: nil, distance: d) == d)
        #expect(SmoothTabMotion.entryOffset(of: .degree, from: .ask, distance: d) == d)
        #expect(SmoothTabMotion.entryOffset(of: .home, from: nil, distance: d) == -d)
        #expect(SmoothTabMotion.entryOffset(of: .ask, from: .ask, distance: d) == d)
        #expect(SmoothTabMotion.entryPose(of: .ask, from: .degree, style: .slide, reduceMotion: false).x == -d)
        // The degree page leaves the way it came: to the right.
        #expect(SmoothTabMotion.exitPose(of: .degree, style: .slide, reduceMotion: false).x == d)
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

    // MARK: The header's three buttons and what was removed (2026-12-11)

    @Test("the header holds alarm, megaphone, menu, left to right, in 42pt squircles 8pt apart, flush with the control row")
    func headerButtons() throws {
        let source = try uiSource("ContentView.swift")
        let start = try #require(source.range(of: "private var header: some View {"))
        let header = String(source[start.lowerBound...].prefix(4200))
        let group = try #require(header.range(of: "HStack(spacing: Self.headerButtonSpacing) {"))
        let tail = String(header[group.lowerBound...].prefix(260))
        #expect(tail.contains("alarmButton\n                announcementFindsButton\n                menuButton"))
        #expect(tail.contains(".frame(height: Self.headerButtonSize)"))
        // Flush with the header's own 20pt inset: no extra trailing padding.
        #expect(!tail.contains(".padding(.trailing"))
        #expect(ContentView.headerButtonSize == 42)
        #expect(ContentView.headerButtonSpacing == 8)
        #expect(ContentView.headerGlyphSize == 17)
        // The old shared inset is gone; the wizard keeps its own 36 and 52.
        #expect(!source.contains("topRightInset"))
        let ask = try uiSource("AssistantView.swift")
        #expect(ask.contains("private static let topRightInset: CGFloat = 36"))
        #expect(ask.contains("private static let cornerSize: CGFloat = 52"))
    }

    @Test("the alarm button opens the Sweeper, wears the tomato wash and the new dot, and says alarm")
    func alarmButton() throws {
        let source = try uiSource("ContentView.swift")
        let start = try #require(source.range(of: "private var alarmButton: some View {"))
        let body = String(source[start.lowerBound...].prefix(1100))
        #expect(body.contains("Button { path.append(.sweeper) }"))
        #expect(body.contains("headerButton(color: .smoothTomato, fillOpacity: 0.22)"))
        #expect(body.contains("Image(systemName: \"alarm.fill\")"))
        #expect(body.contains("if !sweeperPageSeen {"))
        #expect(body.contains(".accessibilityLabel(\"alarm\")"))
    }

    @Test("the menu lists Classes, Reminders and Settings, in that order, and says more")
    func menuButton() throws {
        let source = try uiSource("ContentView.swift")
        let start = try #require(source.range(of: "private var menuButton: some View {"))
        let body = String(source[start.lowerBound...].prefix(900))
        let classes = try #require(body.range(of: "Button(\"Classes\") { path.append(.classes) }"))
        let reminders = try #require(body.range(of: "Button(\"Reminders\") { path.append(.reminders) }"))
        let settings = try #require(body.range(of: "Button(\"Settings\") { path.append(.settings) }"))
        #expect(classes.lowerBound < reminders.lowerBound && reminders.lowerBound < settings.lowerBound)
        #expect(body.components(separatedBy: "Button(\"").count == 4)
        #expect(body.contains("headerButton(icon: \"line.3.horizontal\", color: .smoothMuted)"))
        #expect(body.contains(".accessibilityLabel(\"more\")"))
    }

    @Test("the more tab and the calendar are gone from the UI sources")
    func removed() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        let names = files.map(\.lastPathComponent)
        for gone in ["MoreGridView.swift", "MoreTileIcon.swift", "CalendarPage.swift"] {
            #expect(!names.contains(gone), "\(gone) is back")
        }
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            // Code only: the history in doc comments may still name them.
            let code = text.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            for word in ["CalendarPage", "MoreGridView", "MoreTile", "CalendarActions", "openMoreTile"] {
                #expect(!code.contains(word), "\(file.lastPathComponent) still uses \(word)")
            }
        }
        let content = try uiSource("ContentView.swift")
        // `case calendar` is back (2026-12-19) as the route to `CalendarSyncPage`,
        // calendar sync's settings; the old month grid stays gone, which the
        // `CalendarPage` word scan above and this one pin.
        #expect(!content.contains("CalendarPage()"))
        #expect(!content.contains("case degree\n"))
        #expect(!content.contains("calendarActions"))
    }
}
