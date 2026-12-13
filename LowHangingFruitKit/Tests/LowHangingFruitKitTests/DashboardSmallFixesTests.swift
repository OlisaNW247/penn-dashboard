import Foundation
import Testing
@testable import LowHangingFruitUI

/// Small dashboard and settings fixes from the 2026-10-10 review that no pure
/// function carries, so they are pinned the way `VisualStructureTests` pins
/// layout: by what the source says. Each test names the defect it guards.
@Suite("Dashboard small fixes")
struct DashboardSmallFixesTests {

    @Test("the disconnect confirmation is titled in lowercase like the rest of the app")
    func disconnectTitleIsLowercase() {
        #expect(ClassesPage.DisconnectTarget.canvas.label == "canvas")
        #expect(ClassesPage.DisconnectTarget.gradescope.label == "gradescope")
    }

    @Test("the rename prompt is titled in lowercase")
    func renameTitleIsLowercase() throws {
        let source = try uiSource("ProfileClassesSection.swift")
        guard !source.isEmpty else { return }
        #expect(source.contains(".alert(\"rename class\""))
        #expect(!source.contains(".alert(\"Rename class\""))
    }

    @Test("the add button has the same 44pt hit area as the filter button, and the megaphone is the header's 48pt squircle; the control row stays round")
    func controlRowHitAreas() throws {
        let source = try uiSource("ContentView.swift")
        guard !source.isEmpty else { return }
        // The megaphone left this row for the header on 2026-10-18, so only
        // the add button is still a 38pt control with a widened hit area.
        for name in ["addInlineButton"] {
            let start = try #require(source.range(of: "private var \(name): some View"))
            let tail = source[start.lowerBound...]
            let end = tail.dropFirst().range(of: "\n    private ")?.lowerBound ?? tail.endIndex
            let body = String(tail[..<end])
            #expect(body.contains(".frame(width: 38, height: 38)"), "\(name) still draws 38pt")
            #expect(body.contains(".contentShape(Circle().inset(by: -3))"), "\(name) lost its 44pt hit area")
            #expect(!body.contains(".contentShape(Circle())"), "\(name) is back to a 38pt hit area")
        }
        // The megaphone is drawn by the same function as the other header
        // buttons, so its size, fill and stroke cannot drift from theirs.
        let megaphone = try declarationBody("private var announcementFindsButton: some View", in: source)
        #expect(megaphone.contains("headerButton(icon: \"megaphone.fill\""))
        // 42pt from 2026-11-10 while three buttons shared the header; 48pt
        // on 2026-12-08, when the megaphone was left alone there and Marco
        // asked for it larger, then 52pt the same night ("slightly larger");
        // 42pt again from 2026-12-11, when Olisa's layout made it three.
        // Touched 1pt beyond the drawing.
        let squircle = try declarationBody("private func headerButton<Glyph: View>(", in: source)
        #expect(source.contains("static let headerButtonSize: CGFloat = 42"))
        #expect(squircle.contains(".frame(width: Self.headerButtonSize, height: Self.headerButtonSize)"))
        #expect(squircle.contains(".contentShape(Self.headerShape.inset(by: -1))"))
        #expect(source.contains("RoundedRectangle(cornerRadius: headerButtonSize * 0.32, style: .continuous)"))
        // The reference the others copy.
        let controls = try uiSource("DashboardControls.swift")
        #expect(controls.contains(".contentShape(Circle().inset(by: -3))"))
    }

    @Test("the header's alarm button is a tomato alarm that pushes the Sweeper's page, and its dot leaves once the page has been seen")
    func sweeperTile() throws {
        // Marco, 2026-11-11: "the shovel or sweep emoji sucks, and the color's
        // too similar", and the dot "should go away after the first time".
        // On 2026-12-08 the header button became a tile in the more tab; the
        // owner insisted the Sweeper stays red. On 2026-12-11 the tile went
        // back to the header as the alarm button (Olisa's layout request).
        let source = try uiSource("ContentView.swift")
        guard !source.isEmpty else { return }
        #expect(!source.contains("private var sweeperButton"))
        let alarm = try declarationBody("private var alarmButton: some View", in: source)
        // Pushed like the other pages since 2026-12-08, no longer a sheet
        // (Marco: "the sweeper page has a different pop up than the other
        // ones"; SweeperPushTests).
        #expect(alarm.contains("Button { path.append(.sweeper) }"))
        #expect(!source.contains(".sheet(isPresented: $showSweeper)"))
        #expect(alarm.contains("Image(systemName: \"alarm.fill\")"))
        #expect(alarm.contains("headerButton(color: .smoothTomato, fillOpacity: 0.22)"))
        #expect(alarm.contains("if !sweeperPageSeen {"))
        #expect(alarm.contains(".fill(Color.smoothTomatoInk)"))  // the dot stays dark red
        #expect(source.contains("@AppStorage(SweeperView.pageSeenKey, store: UserDefaults.lhf) private var sweeperPageSeen = false"))
        #expect(SweeperView.pageSeenKey == "sweeperPageSeenV1")
        let page = try uiSource("SweeperView.swift")
        #expect(page.contains(".onAppear { UserDefaults.lhf.set(true, forKey: Self.pageSeenKey) }"))
        #expect(!page.contains("struct BroomGlyph"))
    }

    @Test("the control row sits 10pt under the header, 4pt higher than before")
    func controlRowGap() throws {
        // Marco, 2026-11-12: "push the todo, all, prev, that part up a few pixels".
        let source = try uiSource("ContentView.swift")
        guard !source.isEmpty else { return }
        let row = try #require(source.range(of: "DashViewPicker(selection: $filter)"))
        let tail = String(source[row.upperBound...].prefix(500))
        #expect(tail.contains(".padding(.top, 10)"))
        #expect(!tail.contains(".padding(.top, 14)"))
    }

    @Test("the todo empty state does not claim a week, because todo is only overdue plus two days")
    func todoEmptyStateIsNotAWeek() throws {
        let source = try uiSource("ContentView.swift")
        guard !source.isEmpty else { return }
        #expect(!source.contains("nothing due this week"))
        #expect(source.contains("Text(\"nothing due soon\")"))
        #expect(source.contains(".accessibilityLabel(\"nothing due soon. go enjoy life\")"))
    }

    @Test("a failed Canvas connect in onboarding shows the fixed sentence, never a raw sync error")
    func onboardingFailureIsFixedCopy() throws {
        let source = try uiSource("OnboardingView.swift")
        guard !source.isEmpty else { return }
        #expect(source.contains("message = \"couldn't sign in. try again.\""))
        #expect(!source.contains("state.error ?? \"couldn't sign in"))
    }

    @Test("the dashboard shows the not-saving banner below the sync-error banner")
    func notSavingBannerSitsBelowTheSyncErrorBanner() throws {
        let source = try uiSource("ContentView.swift")
        guard !source.isEmpty else { return }
        let sync = try #require(source.range(of: "            syncErrorBanner\n"))
        let banner = try #require(source.range(of: "            notSavingBanner\n"))
        #expect(sync.lowerBound < banner.lowerBound)
        #expect(source.contains("Text(\"not saving on this phone\")"))
        #expect(source.contains("if state.showsNotSavingBanner"))
    }

    /// From `declaration` to the next private member of the view.
    private func declarationBody(_ declaration: String, in source: String) throws -> String {
        let start = try #require(source.range(of: declaration))
        let tail = source[start.lowerBound...]
        let end = tail.dropFirst().range(of: "\n    private ")?.lowerBound ?? tail.endIndex
        return String(tail[..<end])
    }

    private func uiSource(_ filename: String) throws -> String {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI")
        let file = sources.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: file.path) else { return "" }
        return try String(contentsOf: file, encoding: .utf8)
    }
}
