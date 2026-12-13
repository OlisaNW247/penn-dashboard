import Foundation
import Testing
@testable import LowHangingFruitUI

/// The Sweeper opens the way the other more tiles do (2026-12-08). Marco, on
/// his phone: "the sweeper page has a different pop up than the other ones."
/// It was the one tile that rose as a sheet with a "done" button; degree,
/// classes, reminders and the gear's settings slide in from the right on the
/// dashboard's own stack with a back chevron and cover the bar. Now it is
/// `ContentView.DashRoute.sweeper` too.
///
/// Navigation is not rendered by the package runner, so the route itself is
/// checked as a value and the wiring is pinned by what the source says, as
/// `TabBarTests` and `VisualStructureTests` do.
@Suite("Sweeper pushed like the other more tiles")
struct SweeperPushTests {
    private func uiSource(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func uiSourceNames() throws -> [String] {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI")
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
    }

    /// `SweeperView`'s own body, without the per-class page after it.
    private func sweeperPage() throws -> String {
        let page = try uiSource("SweeperView.swift")
        let start = try #require(page.range(of: "struct SweeperView: View {"))
        let end = try #require(page.range(of: "struct SweeperClassView: View {"))
        return String(page[start.upperBound..<end.lowerBound])
    }

    /// The text of `ContentView`'s `navigationDestination(for: DashRoute.self)`.
    private func destinations(in source: String) throws -> String {
        let start = try #require(source.range(of: ".navigationDestination(for: DashRoute.self) { route in"))
        let end = try #require(source.range(of: "case .ambassador:", range: start.upperBound..<source.endIndex))
        return String(source[start.upperBound..<end.upperBound])
    }

    // MARK: The route

    @Test("the Sweeper is a route on the dashboard's stack, distinct from every other page")
    func routeIsDistinct() {
        let routes: Set<ContentView.DashRoute> = [
            .classes, .reminders, .settings, .sweeper, .grades, .ambassador,
        ]
        #expect(routes.count == 6)
        #expect(routes.contains(.sweeper))
        #expect(ContentView.DashRoute.sweeper != .reminders)
    }

    @Test("the route enum declares the sweeper case beside the other pushed pages")
    func routeDeclared() throws {
        let source = try uiSource("ContentView.swift")
        let start = try #require(source.range(of: "enum DashRoute: Hashable {"))
        let body = String(source[start.upperBound...].prefix(3000))
        #expect(body.contains("case sweeper"))
    }

    // MARK: Ways in

    @Test("the header's alarm button pushes the Sweeper, exactly as the menu pushes reminders and classes")
    func buttonPushes() throws {
        let source = try uiSource("ContentView.swift")
        let alarm = try #require(source.range(of: "private var alarmButton: some View"))
        let alarmBody = String(source[alarm.lowerBound...].prefix(300))
        #expect(alarmBody.contains("Button { path.append(.sweeper) }"))
        #expect(!alarmBody.contains("showSweeper"))
        let menu = try #require(source.range(of: "private var menuButton: some View"))
        let menuBody = String(source[menu.lowerBound...].prefix(500))
        #expect(menuBody.contains("Button(\"Reminders\") { path.append(.reminders) }"))
    }

    @Test("-LHFShowSweeper lands on the pushed page, like -LHFShowSettings")
    func launchArgumentPushes() throws {
        let source = try uiSource("ContentView.swift")
        #expect(source.contains("if args.contains(\"-LHFShowSweeper\") { path = [.sweeper] }"))
        #expect(source.contains("if args.contains(\"-LHFShowSettings\") { path = [.settings] }"))
    }

    @Test("no sheet presents the Sweeper and no file keeps the old flag")
    func noSheetAnywhere() throws {
        let source = try uiSource("ContentView.swift")
        #expect(!source.contains(".sheet(isPresented: $showSweeper)"))
        // Built once, in the stack's destination, never in a presentation.
        #expect(source.components(separatedBy: "SweeperView(items:").count == 2)
        #expect(try destinations(in: source).contains("SweeperView(items: vm.items)"))
        for name in try uiSourceNames() {
            #expect(!(try uiSource(name)).contains("showSweeper"), "\(name) still names showSweeper")
        }
    }

    @Test("the destination hands the page both environment objects, as the other pages get them")
    func destinationEnvironment() throws {
        let source = try uiSource("ContentView.swift")
        let routes = try destinations(in: source)
        let sweeper = try #require(routes.range(of: "case .sweeper:"))
        let next = try #require(routes.range(of: "case .grades:", range: sweeper.upperBound..<routes.endIndex))
        let branch = String(routes[sweeper.upperBound..<next.lowerBound])
        #expect(branch.contains("SweeperView(items: vm.items)"))
        #expect(branch.contains(".environmentObject(state)"))
        #expect(branch.contains(".environmentObject(scheduler)"))
        // The sheet's theme is the page's own now, as RemindersPage's is.
        #expect(!branch.contains(".lhfSheetTheme()"))
    }

    @Test("leaving the Sweeper empties the path, which reloads and replans like every page")
    func popReplans() throws {
        let source = try uiSource("ContentView.swift")
        let start = try #require(source.range(of: ".onChange(of: path) { _, newPath in"))
        let body = String(source[start.upperBound...].prefix(300))
        #expect(body.contains("guard newPath.isEmpty else { return }"))
        #expect(body.contains("vm.reload(preservingEdits: true)"))
        #expect(body.contains("rescheduleNotifications()"))
    }

    // MARK: The page

    @Test("the page owns no stack, no done button and no dismiss: the system's back chevron takes it off")
    func noSheetChrome() throws {
        let page = try sweeperPage()
        #expect(!page.contains("NavigationStack(") && !page.contains("NavigationStack {"))
        #expect(!page.contains("dismiss"))
        #expect(!page.contains("Button(\"done\")"))
        #expect(!page.contains(".toolbar"))
        #expect(!page.contains("presentationDetents"))
        #expect(!page.contains("navigationBarBackButtonHidden"))
        // The class page is pushed on the same stack.
        let classPage = try uiSource("SweeperView.swift")
        let start = try #require(classPage.range(of: "struct SweeperClassView: View {"))
        let classBody = String(classPage[start.upperBound...])
        #expect(!classBody.contains("NavigationStack(") && !classBody.contains("NavigationStack {"))
    }

    @Test("its title treatment and background are the other pushed pages'")
    func pushedChrome() throws {
        let page = try sweeperPage()
        #expect(page.contains("SmoothFormHeader(title: \"Alarm\""))
        #expect(page.contains(".navigationTitle(\"\")"))
        #expect(page.contains(".navigationBarTitleDisplayMode(.inline)"))
        #expect(page.contains(".lhfSheetTheme()"))
        #expect(page.contains(".background(Color.smoothPaper.ignoresSafeArea())"))
        // What the reminders and classes pages do when pushed.
        for name in ["RemindersPage.swift", "ClassesPage.swift"] {
            let other = try uiSource(name)
            #expect(other.contains("SmoothFormHeader("), "\(name)")
            #expect(other.contains(".navigationTitle(\"\")"), "\(name)")
            #expect(other.contains(".navigationBarTitleDisplayMode(.inline)"), "\(name)")
            #expect(other.contains(".lhfSheetTheme()"), "\(name)")
            #expect(!other.contains("NavigationStack(") && !other.contains("NavigationStack {"), "\(name)")
        }
        // The page's paper and the themed pages' background are one colour.
        #expect(try uiSource("RedesignTokens.swift").contains("static let v2Bg          = Color.smoothPaper"))
    }

    @Test("a class row opens its page through the page's own item destination, sharing the sound preview")
    func classRowsPush() throws {
        let page = try sweeperPage()
        #expect(page.contains("@State private var openCourse: String?"))
        #expect(page.contains(".navigationDestination(item: $openCourse) { course in"))
        #expect(page.contains("SweeperClassView(course: course, preview: preview)"))
        #expect(page.components(separatedBy: "Button { openCourse = course } label: {").count == 3)
        #expect(!page.contains("path.append"))
        #expect(!page.contains("navigationDestination(for: String.self)"))
    }

    @Test("a sound preview stops when the page leaves, not when its class page covers it")
    func previewStopsOnLeaving() throws {
        let page = try sweeperPage()
        #expect(page.contains(".onDisappear { if openCourse == nil { preview.stop() } }"))
        // The tile's "new" dot still leaves on the first visit.
        #expect(page.contains(".onAppear { UserDefaults.lhf.set(true, forKey: Self.pageSeenKey) }"))
    }

    @Test("the Sweeper's reads, refresh and notification routing stay on the dashboard, not on the page")
    func readsStayOnTheDashboard() throws {
        let source = try uiSource("ContentView.swift")
        #expect(source.contains("lastHourPoller.start(state: state, scheduler: scheduler, vm: vm, reason: .task)"))
        #expect(source.contains("lastHourPoller.start(state: state, scheduler: scheduler, vm: vm, reason: .active)"))
        #expect(source.contains("state.submissionCanceller = { [weak vm, weak scheduler] ids, source in"))
        #expect(source.contains("scheduler.onSweeperWakeInputOff = { [weak state] in"))
        #expect(source.contains(".onChange(of: actionInbox.queue) { _, queue in"))
        let page = try uiSource("SweeperView.swift")
        for wiring in ["lastHourPoller", "submissionCanceller", "onSweeperWakeInputOff", "actionInbox", "liveItems"] {
            #expect(!page.contains(wiring), "SweeperView took over \(wiring)")
        }
    }
}
