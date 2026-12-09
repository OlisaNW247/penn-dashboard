import Foundation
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

    @Test("the bar has home, ask and more, in that order")
    func tabs() {
        #expect(SmoothTab.allCases == [.home, .ask, .more])
        #expect(SmoothTab.allCases.map(\.label) == ["home", "ask", "more"])
        #expect(SmoothTab.home.symbol(selected: false) == "house")
        #expect(SmoothTab.home.symbol(selected: true) == "house.fill")
        #expect(SmoothTab.ask.symbol(selected: false) == SmoothTab.ask.symbol(selected: true))
        #expect(SmoothTab.more.symbol(selected: true) == "circle.grid.2x2.fill")
    }

    @Test("the tiles are sweeper, degree, profile, ambassador, in that order")
    func tileOrder() {
        #expect(MoreGridView.tiles(degreeAvailable: true, ambassadorSignedIn: true)
                == [.sweeper, .degree, .profile, .ambassador])
    }

    @Test("degree is hidden when unavailable, ambassador unless signed in")
    func tileGates() {
        #expect(MoreGridView.tiles(degreeAvailable: false, ambassadorSignedIn: false) == [.sweeper, .profile])
        #expect(MoreGridView.tiles(degreeAvailable: true, ambassadorSignedIn: false) == [.sweeper, .degree, .profile])
        #expect(MoreGridView.tiles(degreeAvailable: false, ambassadorSignedIn: true) == [.sweeper, .profile, .ambassador])
    }

    @Test("tile titles are lowercase and the symbols are the agreed ones")
    func tileLook() {
        #expect(MoreTile.allCases.map(\.title) == ["sweeper", "degree", "profile", "ambassador"])
        #expect(MoreTile.sweeper.symbol == "alarm.fill")
        #expect(MoreTile.degree.symbol == "stairs")
        #expect(MoreTile.profile.symbol == "person.crop.circle.fill")
        #expect(MoreTile.ambassador.symbol == ContentView.ambassadorBadgeSymbol)
    }

    @Test("the dashboard keeps its lifecycle: pages are layered, not swapped, and the ask button is gone")
    func dashboardWiring() throws {
        let source = try uiSource("ContentView.swift")
        let pages = try #require(source.range(of: "private var tabPages: some View"))
        let tail = String(source[pages.lowerBound...].prefix(1800))
        // Home is always alive, hidden rather than removed.
        #expect(tail.contains(".opacity(tab == .home ? 1 : 0)"))
        #expect(tail.contains(".allowsHitTesting(tab == .home)"))
        #expect(tail.contains(".accessibilityHidden(tab != .home)"))
        #expect(tail.contains("if let snapshot = askSnapshot {"))
        #expect(!source.contains("TabView("))
        #expect(source.contains("SmoothTabBar(selection: $tab)"))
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

    @Test("the more grid opens the Sweeper sheet and pushes the rest")
    func tileActions() throws {
        let source = try uiSource("ContentView.swift")
        let open = try #require(source.range(of: "private func openMoreTile"))
        let body = String(source[open.lowerBound...].prefix(400))
        #expect(body.contains("case .sweeper: showSweeper = true"))
        #expect(body.contains("case .degree: path.append(.degree)"))
        #expect(body.contains("case .profile: path.append(.profile)"))
        #expect(body.contains("case .ambassador: path = [.ambassador]"))
    }

    @Test("the pages swap instantly: only the bar's pill is animated")
    func noPageAnimation() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        #expect(!bar.contains("withAnimation"))
        #expect(bar.contains(".animation(.spring(response: 0.35, dampingFraction: 0.86), value: selection)"))
    }

    @Test("tiles are drawn like the header squircles: 18% fill, 48% stroke, ink glyph")
    func tileColours() throws {
        let more = try uiSource("MoreGridView.swift")
        #expect(more.contains(".fill(tile.accent.opacity(0.18))"))
        #expect(more.contains(".stroke(tile.accent.opacity(0.48), lineWidth: 1.25)"))
        #expect(more.contains(".foregroundStyle(tile.accentInk)"))
    }
}
