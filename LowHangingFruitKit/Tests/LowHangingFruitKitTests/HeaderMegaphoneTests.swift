import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

/// The announcements megaphone moved from the control row into the header on
/// 2026-10-18, taking the place of the grades button (see
/// `GradeWatcherRemovalTests`), and now always shows.
@Suite("Header megaphone")
struct HeaderMegaphoneTests {

    @Test("the badge counts up to 99 and then says 99+")
    func badgeText() {
        #expect(AnnouncementSheetCopy.badgeText(1) == "1")
        #expect(AnnouncementSheetCopy.badgeText(12) == "12")
        #expect(AnnouncementSheetCopy.badgeText(99) == "99")
        #expect(AnnouncementSheetCopy.badgeText(100) == "99+")
        #expect(AnnouncementSheetCopy.badgeText(412) == "99+")
    }

    @Test("an empty list still has one short lowercase line to say")
    func emptyStateIsShortAndLowercase() {
        let line = AnnouncementSheetCopy.emptyState
        #expect(line == line.lowercased())
        #expect(line.split(separator: " ").count <= 3)
    }

    @Test("the megaphone is the header's only button, and not in the control row")
    func placement() throws {
        let source = try GradeWatcherRemovalTests.uiSource("ContentView.swift")
        guard !source.isEmpty else { return }

        let headerStart = try #require(source.range(of: "private var header: some View"))
        let headerEnd = try #require(source.range(of: "private func headerTitle", range: headerStart.upperBound..<source.endIndex))
        let header = String(source[headerStart.lowerBound..<headerEnd.lowerBound])
        let megaphone = try #require(header.range(of: "announcementFindsButton"))
        _ = megaphone
        // Owner, 2026-12-08: every other header button moved (Sweeper,
        // ambassador and profile to the more tab), ask to the bottom bar.
        #expect(!header.contains("navButton"))
        #expect(!header.contains("sweeperButton"))
        #expect(!header.contains("ambassadorBadgeSymbol"))
        #expect(!header.contains("NavigationLink"))
        #expect(header.components(separatedBy: "Button {").count == 1)
        #expect(!source.contains("assistantButton"))
        #expect(!source.contains("case assistant\n"))

        // The control row: switch, class filter, add. Nothing else.
        let rowStart = try #require(source.range(of: "DashViewPicker(selection:"))
        let rowEnd = try #require(source.range(of: ".padding(.top, 10)", range: rowStart.upperBound..<source.endIndex))
        let row = String(source[rowStart.lowerBound..<rowEnd.lowerBound])
        #expect(row.contains("ClassFilterMenu"))
        #expect(row.contains("addInlineButton"))
        #expect(!row.contains("announcementFindsButton"))

        // And nothing hides it any more.
        #expect(!source.contains("if state.showsAnnouncementsButton"))
    }

    @Test("the lone megaphone is 52pt, top right, the title block as tall as it, with a 22pt glyph")
    func size() throws {
        // Marco, 2026-12-08: "make the announcements button larger". It was
        // 42pt while it shared the header with two other buttons, 48pt for
        // an evening, then 52 ("slightly larger and just stay in the top
        // right").
        #expect(ContentView.headerButtonSize == 52)
        #expect(ContentView.headerGlyphSize == 22)
        let source = try GradeWatcherRemovalTests.uiSource("ContentView.swift")
        guard !source.isEmpty else { return }
        let headerStart = try #require(source.range(of: "private var header: some View"))
        let headerEnd = try #require(source.range(of: "private func headerTitle", range: headerStart.upperBound..<source.endIndex))
        let header = String(source[headerStart.lowerBound..<headerEnd.lowerBound])
        // The title block and the button's slot are both sized from the
        // button, so it never overhangs the row.
        #expect(header.contains(".frame(height: Self.headerButtonSize, alignment: .center)"))
        #expect(header.contains("announcementFindsButton\n                .frame(height: Self.headerButtonSize)"))
        #expect(source.contains(".font(.system(size: Self.headerGlyphSize, weight: .semibold))"))
        // Centred over the filter and + (2026-12-09): right edge 36pt in,
        // the spot the wizard page's history and the more tab's gear share.
        #expect(header.contains(".padding(.trailing, Self.topRightInset - 20)"))
        #expect(ContentView.topRightInset == 36)
    }
}
