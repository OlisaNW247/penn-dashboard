import Foundation
import Testing
@testable import LowHangingFruitUI

/// Profile's split (2026-12-08). Marco copied ChatGPT's grid page: the more
/// tab's "profile" tile became a "classes" tile and a "reminders" tile, and
/// everything else went behind a gear at the top right, onto a settings page.
/// The rule for the move was that nothing is lost, so every row Profile had is
/// listed here with the page it now lives on, and each page is checked to be
/// reachable from the grid. SwiftUI is not rendered by the package runner, so,
/// like `VisualStructureTests`, this reads the source.
@Suite("Profile split into classes, reminders and settings")
struct ProfileSplitTests {
    private func uiSource(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func repoText(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        return try String(contentsOf: url, encoding: .utf8)
    }

    enum Page: String, CaseIterable {
        case classes = "ClassesPage.swift"
        case reminders = "RemindersPage.swift"
        case settings = "SettingsPage.swift"
    }

    /// Every row of the old Profile page (`SettingsPage` at `ae9e587`, with
    /// the two sections it composed), the text that draws it, the file that
    /// text is in now, and the page that file is shown on. The markers are
    /// the rows' own code, so a row whose copy changed would fail here too.
    static let mapping: [(row: String, marker: String, file: String, page: Page)] = [
        // Classes: "canvas, gradescope and the classes you have selected".
        ("exit preview", "Label(\"exit preview\"", "ClassesPage.swift", .classes),
        ("canvas account", "label: \"canvas\"", "ClassesPage.swift", .classes),
        ("sign in to canvas", "Button(\"sign in to canvas\")", "ClassesPage.swift", .classes),
        ("sign-in health (debug)", "private var signInHealthRows", "ClassesPage.swift", .classes),
        ("gradescope account", "label: \"gradescope\"", "ClassesPage.swift", .classes),
        ("ed discussion status (debug)", "private var edDiscussionStatusRow", "ClassesPage.swift", .classes),
        ("sync summaries (debug)", "private var syncSummaryRows", "ClassesPage.swift", .classes),
        ("pennkey password rejected", "Text(\"pennkey password rejected\")", "ClassesPage.swift", .classes),
        ("update password", "Button(\"update password\")", "ClassesPage.swift", .classes),
        ("save pennkey", "Button(\"save pennkey\")", "ClassesPage.swift", .classes),
        ("laptop", "ProfileLaptopRow()", "ClassesPage.swift", .classes),
        ("server deletion retry", "couldn't reach smooth \\u{00B7} will retry", "ClassesPage.swift", .classes),
        ("disconnect confirmation", "Text(\"disconnect \\(target.label)?\")", "ClassesPage.swift", .classes),
        ("pennkey sheet", "PennKeyCredentialsSheet().environmentObject(state)", "ClassesPage.swift", .classes),
        ("recurring task sheet", "RecurringTaskSheet().environmentObject(state)", "ClassesPage.swift", .classes),
        ("degree row", "Label(\"degree\", systemImage: \"graduationcap\")", "ProfileClassesSection.swift", .classes),
        ("class switch, rename, delete", "Label(\"rename class\"", "ProfileClassesSection.swift", .classes),
        ("deleted classes, restore", "Button(\"restore\")", "ProfileClassesSection.swift", .classes),
        ("add recurring task", "Label(\"add recurring task\"", "ProfileClassesSection.swift", .classes),
        // Reminders: the reminders section and the notifications section.
        ("due-date reminders", "Toggle(\"due-date reminders\"", "RemindersPage.swift", .reminders),
        ("notifications off in system settings", "Label(\"notifications are off in system settings.\"", "RemindersPage.swift", .reminders),
        ("open settings", "Button(\"open settings\")", "RemindersPage.swift", .reminders),
        ("lead times", "ForEach(NotificationScheduler.LeadOffset.offered) { offset in\n                        Toggle(offset.label", "RemindersPage.swift", .reminders),
        ("turned in confirmations", "Toggle(\"\\u{201C}turned in\\u{201D} confirmations\"", "RemindersPage.swift", .reminders),
        ("ai assist opt-out", "Toggle(\"ai assist\"", "ProfileNotificationsSection.swift", .reminders),
        ("reminders are off", "Label(\"reminders are off\"", "ProfileNotificationsSection.swift", .reminders),
        ("announcements on dashboard", "Toggle(\"announcements on dashboard\"", "ProfileNotificationsSection.swift", .reminders),
        ("reminders for this class", "Toggle(\"reminders for this class\"", "ProfileNotificationsSection.swift", .reminders),
        ("per-class lead times", "Toggle(\"use my default times\"", "ProfileNotificationsSection.swift", .reminders),
        ("items with nothing to submit", "Toggle(\"items with nothing to submit\"", "ProfileNotificationsSection.swift", .reminders),
        // Settings: Marco's four, then what has no tile of its own.
        ("appearance", "Picker(\"appearance\"", "SettingsPage.swift", .settings),
        ("ambassador mode", "Text(\"ambassador mode\")", "SettingsPage.swift", .settings),
        ("send feedback", "Text(\"send feedback\")", "SettingsPage.swift", .settings),
        ("privacy policy", "Text(\"privacy policy\")", "SettingsPage.swift", .settings),
        ("your name", "TextField(\"your name\"", "SettingsPage.swift", .settings),
        ("icloud sync", "Toggle(\"sync between my devices\"", "SettingsPage.swift", .settings),
        ("open at login (mac)", "Toggle(\"open at login\"", "SettingsPage.swift", .settings),
        ("couldn't sync", "Self.syncSectionMessage(notice: state.syncNotice, error: state.error)", "SettingsPage.swift", .settings),
        ("connected agent", "ProfileAgentRows()", "SettingsPage.swift", .settings),
        ("simulate canvas logout (debug)", "private var simulateCanvasLogoutRow", "SettingsPage.swift", .settings),
        ("probe ed discussion (debug)", "private var probeEdDiscussionRow", "SettingsPage.swift", .settings),
    ]

    /// The sections each page composes, for the rows whose text sits in a
    /// file of its own.
    static let composedBy: [String: Page] = [
        "ProfileClassesSection.swift": .classes,
        "ProfileNotificationsSection.swift": .reminders,
    ]

    @Test("every row Profile had is on exactly one of the three pages")
    func everyRowHasAHome() throws {
        let pages = try Dictionary(uniqueKeysWithValues: Page.allCases.map { ($0, try uiSource($0.rawValue)) })
        for page in Page.allCases { try #require(!(pages[page] ?? "").isEmpty, "\(page.rawValue) is missing") }
        for entry in Self.mapping {
            let source = try uiSource(entry.file)
            #expect(source.contains(entry.marker), "\(entry.row): not in \(entry.file)")
            // Shown on the page it is mapped to: in its file, or in a section
            // that page composes.
            if let page = Page(rawValue: entry.file) {
                #expect(page == entry.page, "\(entry.row)")
            } else {
                #expect(Self.composedBy[entry.file] == entry.page, "\(entry.row): \(entry.file) is not on \(entry.page)")
            }
            // Never on two pages at once.
            for other in Page.allCases where other.rawValue != entry.file {
                #expect(!(pages[other] ?? "").contains(entry.marker), "\(entry.row) is also on \(other.rawValue)")
            }
        }
        // And the composed sections really are composed by their page, once.
        let classes = pages[.classes] ?? ""
        let reminders = pages[.reminders] ?? ""
        let settings = pages[.settings] ?? ""
        #expect(classes.components(separatedBy: "ProfileClassesSection {").count - 1 == 1)
        #expect(reminders.components(separatedBy: "ProfileNotificationsSection()").count - 1 == 1)
        #expect(!settings.contains("ProfileClassesSection") && !settings.contains("ProfileNotificationsSection"))
        #expect(!classes.contains("ProfileNotificationsSection") && !reminders.contains("ProfileClassesSection"))
        // The page that held all of them is gone.
        #expect(try uiSource("ProfileView.swift").isEmpty)
    }

    /// The opt-out `docs/PRIVACY.md` promises: the announcement "ai assist"
    /// switch, followed from the grid to the toggle.
    @Test("the ai assist opt-out is reachable: grid tile, route, page, section, switch")
    func aiAssistReachable() throws {
        for degree in [false, true] {
            for signedIn in [false, true] {
                #expect(MoreGridView.tiles(degreeAvailable: degree, ambassadorSignedIn: signedIn).contains(.reminders))
            }
        }
        let content = try uiSource("ContentView.swift")
        let open = try #require(content.range(of: "private func openMoreTile(_ tile: MoreTile)"))
        #expect(String(content[open.lowerBound...].prefix(500)).contains("case .reminders: path.append(.reminders)"))
        #expect(content.contains("case .reminders:\n                    RemindersPage()"))
        #expect(try uiSource("RemindersPage.swift").contains("ProfileNotificationsSection()"))
        #expect(try uiSource("ProfileNotificationsSection.swift").contains("Toggle(\"ai assist\", isOn: Binding("))
        #expect(try uiSource("ProfileNotificationsSection.swift").contains("set: { state.setAnnouncementAIEnabled($0) }"))
    }

    @Test("classes and the gear's settings are reachable from the grid, and each page is its own route")
    func pagesReachable() throws {
        let content = try uiSource("ContentView.swift")
        #expect(content.contains("case .classes:\n                    ClassesPage()"))
        #expect(content.contains("case .settings:\n                    SettingsPage()"))
        #expect(content.contains("case .classes: path.append(.classes)"))
        #expect(content.contains("case .settings: path.append(.settings)"))
        #expect(try uiSource("MoreGridView.swift").contains("Button { open(.settings) }"))
        // The old route is gone everywhere it was used.
        #expect(!content.contains("path = [.profile]"))
        #expect(!content.contains("path.append(.profile)"))
        #expect(!content.contains("ProfileView()"))
        // The dashboard's PennKey repair lines open the page with the rows
        // they name ("update password", "save pennkey").
        #expect(content.components(separatedBy: "Button { path.append(.classes) } label: {").count - 1 == 2)
        // The DEBUG screenshot arguments follow.
        #expect(content.contains("if args.contains(\"-LHFShowSettings\") { path = [.settings] }"))
        #expect(content.contains("args.contains(\"-LHFShowProfile\") || args.contains(\"-LHFShowClasses\") { path = [.classes] }"))
        #expect(content.contains("if args.contains(\"-LHFShowReminders\") { path = [.reminders] }"))
    }

    @Test("settings opens ambassador mode the way a reminder tap does, so back lands on the tab")
    func ambassadorFromSettings() throws {
        let settings = try uiSource("SettingsPage.swift")
        #expect(settings.contains("AmbassadorModel.shared.requestOpen()"))
        let content = try uiSource("ContentView.swift")
        let consume = try #require(content.range(of: "private func openAmbassadorIfAsked()"))
        #expect(String(content[consume.lowerBound...].prefix(300)).contains("path = [.ambassador]"))
        #expect(content.contains("case .ambassador:\n                    AmbassadorPage()"))
    }

    @Test("the privacy policy row opens the one policy the app links to")
    func privacyPolicyRow() {
        #expect(SettingsPage.privacyPolicyURL == AgentConnectionCopy.privacyURL)
        #expect(URL(string: SettingsPage.privacyPolicyURL)?.scheme == "https")
    }

    /// `docs/PRIVACY.md` names where a student turns things off; the paths
    /// changed with the split, in the same commit.
    @Test("the privacy policy names the new places, and no Profile path is left")
    func privacyPaths() throws {
        let policy = try repoText("docs/PRIVACY.md")
        #expect(!policy.contains("Profile →"))
        #expect(!policy.contains("in Settings"))
        #expect(policy.contains("it off under More → reminders → notifications)"))
        #expect(policy.contains("**Disconnecting Canvas** (More → classes → accounts → canvas)"))
        #expect(policy.contains("More → settings (the gear at the top right) → sync"))
        #expect(policy.contains("**More → settings → ambassador**"))
        #expect(policy.contains("More → settings has a \"send feedback\" row"))
    }
}
