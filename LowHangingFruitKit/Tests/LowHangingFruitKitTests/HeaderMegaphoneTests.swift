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

    @Test("the megaphone is one of the header's three buttons (alarm, megaphone, menu), and not in the control row")
    func placement() throws {
        let source = try GradeWatcherRemovalTests.uiSource("ContentView.swift")
        guard !source.isEmpty else { return }

        let headerStart = try #require(source.range(of: "private var header: some View"))
        let headerEnd = try #require(source.range(of: "private func headerTitle", range: headerStart.upperBound..<source.endIndex))
        let header = String(source[headerStart.lowerBound..<headerEnd.lowerBound])
        let megaphone = try #require(header.range(of: "announcementFindsButton"))
        _ = megaphone
        // Owner, 2026-12-11: the header holds exactly three buttons, alarm,
        // megaphone and menu, in that order (the ambassador and profile
        // buttons went to settings on 2026-12-08, ask to the bottom bar).
        let alarm = try #require(header.range(of: "alarmButton\n"))
        #expect(alarm.lowerBound < megaphone.lowerBound)
        let menu = try #require(header.range(of: "menuButton\n"))
        #expect(megaphone.lowerBound < menu.lowerBound)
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

    @Test("the header's buttons are 42pt with a 17pt glyph, the title block as tall as they are")
    func size() throws {
        // Olisa, 2026-12-11: three buttons (alarm, megaphone, menu) beside
        // the title, so the 52pt of the lone megaphone (Marco, 2026-12-08)
        // gives way to the 42pt this header had when it last held three.
        #expect(ContentView.headerButtonSize == 42)
        #expect(ContentView.headerGlyphSize == 17)
        #expect(ContentView.headerButtonSpacing == 8)
        let source = try GradeWatcherRemovalTests.uiSource("ContentView.swift")
        guard !source.isEmpty else { return }
        let headerStart = try #require(source.range(of: "private var header: some View"))
        let headerEnd = try #require(source.range(of: "private func headerTitle", range: headerStart.upperBound..<source.endIndex))
        let header = String(source[headerStart.lowerBound..<headerEnd.lowerBound])
        // The title block and the buttons' slot are both sized from the
        // button, so they never overhang the row.
        #expect(header.contains(".frame(height: Self.headerButtonSize, alignment: .center)"))
        #expect(header.contains("HStack(spacing: Self.headerButtonSpacing) {"))
        #expect(header.contains("menuButton\n            }\n            .frame(height: Self.headerButtonSize)"))
        #expect(source.contains(".font(.system(size: Self.headerGlyphSize, weight: .semibold))"))
        // The group's right edge is the header's own 20pt inset, level with
        // the control row's +: no extra trailing padding.
        #expect(!header.contains(".padding(.trailing"))
    }
}
