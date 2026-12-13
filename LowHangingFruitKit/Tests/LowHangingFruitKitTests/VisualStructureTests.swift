import Foundation
import Testing
@testable import LowHangingFruitUI

/// SwiftUI is not rendered by the package test runner, so these tests pin the
/// few source-level layout contracts that have regressed during merges.
@MainActor
@Suite("V7 visual structure")
struct VisualStructureTests {
    @Test("dashboard title chooses one lockstep responsive size")
    func balancedDashboardTitle() throws {
        #expect(ContentView.dashboardTitlePointSizes == Array(stride(from: 29, through: 18, by: -1)))

        let source = try uiSource("ContentView.swift")
        #expect(source.contains("ViewThatFits(in: .horizontal)"))
        #expect(source.contains("private func headerTitle(weekday: String, pointSize: CGFloat)"))
        #expect(source.contains(".font(.lhfWordmark(pointSize))"))
        #expect(source.contains(".font(.lhfHeaderTitle(pointSize))"))

        let headerStart = try #require(source.range(of: "// MARK: Header"))
        let headerEnd = try #require(source.range(of: "private func headerTitle", range: headerStart.upperBound..<source.endIndex))
        let header = String(source[headerStart.lowerBound..<headerEnd.lowerBound])
        #expect(!header.contains("minimumScaleFactor"))
    }

    /// Profile was one page until 2026-12-08, when Marco split it into
    /// "classes" and "reminders" pages and a settings page (tiles and a gear
    /// on the more tab then; items of home's header menu since 2026-12-11). Each page's sections are pinned in order, from the page's own
    /// `body`, so a merge cannot shuffle them or drop one.
    @Test("the three pages Profile became keep their sections, in order, and stay concise")
    func profileOrderAndCopy() throws {
        let pages: [(file: String, markers: [String])] = [
            ("ClassesPage.swift", [
                "SmoothFormHeader(",
                "title: \"Classes\"",
                "label: \"canvas\"",
                "label: \"gradescope\"",
                "SmoothSectionHeader(\"accounts\"",
                "ProfileClassesSection",
            ]),
            ("RemindersPage.swift", [
                "title: \"Reminders\"",
                "remindersSection",
                "ProfileNotificationsSection",
            ]),
            ("SettingsPage.swift", [
                "title: \"Settings\"",
                // Marco's four, in his order.
                "SmoothSectionHeader(\"appearance\"",
                "ambassadorSection",
                "SmoothSectionHeader(\"feedback\"",
                "Text(\"privacy policy\")",
                // Then what has no tile of its own.
                "SmoothSectionHeader(\"your name\"",
                "iCloudSyncSection",
                "ProfileAgentRows()",
                "simulateCanvasLogoutRow",
            ]),
        ]
        for page in pages {
            let source = try uiSource(page.file)
            try #require(!source.isEmpty, "\(page.file) is missing")
            let bodyStart = try #require(source.range(of: "var body: some View"))
            let bodyEnd = try #require(source.range(of: ".formStyle(.grouped)", range: bodyStart.upperBound..<source.endIndex))
            let body = String(source[bodyStart.lowerBound..<bodyEnd.upperBound])
            let positions = try page.markers.map { marker in
                try #require(body.range(of: marker)?.lowerBound, "\(page.file): \(marker)")
            }
            #expect(zip(positions, positions.dropFirst()).allSatisfy(<), "\(page.file) is out of order")
            // `ProfileSemesterSection` (rollover, add a class) is still kept
            // out of every page; its text has never shipped.
            #expect(!body.localizedCaseInsensitiveContains("semester"), "\(page.file)")
            #expect(!source.contains("smooth keeps your pennkey password"), "\(page.file)")
            #expect(!source.contains("Sync is on. Changes appear"), "\(page.file)")
        }
        // The page that was Profile is gone, not left as a second copy.
        #expect(try uiSource("ProfileView.swift").isEmpty)
    }

    @Test("announcement and calendar quick actions have distinct accents")
    func distinctQuickActionAccents() throws {
        let source = try uiSource("ContentView.swift")
        let add = try functionBody(named: "addInlineButton", in: source)
        let announcements = try functionBody(named: "announcementFindsButton", in: source)

        // Lemon since 2026-11-11, when tomato went to the Sweeper.
        #expect(add.contains("smoothLemon"))
        #expect(!add.contains("smoothTomato"))
        #expect(!add.contains("smoothTeal") && !add.contains("smoothCobalt") && !add.contains("smoothGrape"))
        #expect(!add.contains("smoothAnnouncement"))
        // The megaphone is drawn by the header's shared 48pt circle
        // (2026-10-18), which tints with the colour it is handed instead of
        // using the 38pt button's separate `smoothAnnouncementFill`. The owner
        // made that colour marigold the same day; the sheet's own teal accent
        // was left alone.
        #expect(announcements.contains("smoothMarigold"))
        #expect(!announcements.contains("smoothAnnouncement"))
        #expect(!announcements.contains("smoothGrape"))
        #expect(!add.contains("smoothMarigold"))
    }

    @Test("backend deletion failure is visible without restoring sync clutter")
    func backendDeletionFeedback() throws {
        // On the classes page since 2026-12-08, with the canvas row whose
        // disconnect it reports on.
        let source = try uiSource("ClassesPage.swift")
        try #require(!source.isEmpty)

        #expect(source.contains("@State private var backendDataDeletionError: String?"))
        #expect(source.contains("if !(await state.deleteBackendData())"))
        #expect(source.contains("if let backendDataDeletionError"))
        // The line says what the app will do (it retries by itself,
        // `PendingBackendDeletion`), asks nothing of the student, and shows only
        // while the retry is pending.
        #expect(source.contains("couldn't reach smooth \\u{00B7} will retry"))
        #expect(!source.contains("reconnect, then disconnect again"))
        #expect(source.contains("PendingBackendDeletion.isPending()"))
        #expect(!source.contains("private var courseKnowledgeSummary"))
        #expect(!source.contains("if let notice = state.courseKnowledgeNotice"))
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

    private func functionBody(named name: String, in source: String) throws -> String {
        let start = try #require(source.range(of: "private var \(name): some View"))
        let tail = source[start.lowerBound...]
        let next = try #require(tail.dropFirst().range(of: "\n    private "))
        return String(tail[..<next.lowerBound])
    }
}
