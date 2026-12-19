import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

/// Source-level pins (the package runner does not run SwiftUI): where the
/// pass is called from and where it must never be, and the strings and
/// plists the feature depends on.
@Suite("CalendarSync wiring")
struct CalendarSyncWiringTests {
    private static let package = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func ui(_ name: String) throws -> String {
        try String(contentsOf: package.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
    }

    private static func root(_ path: String) throws -> String {
        try String(contentsOf: package.deletingLastPathComponent().appendingPathComponent(path), encoding: .utf8)
    }

    private static func codeOnly(_ source: String) -> String {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
    }

    @Test("the background wake never names calendar sync")
    func backgroundClean() throws {
        let source = try Self.ui("BackgroundRefresh.swift")
        for word in ["calendarSync", "CalendarBackend", "EventKit", "GoogleCalendar", "connectCalendar"] {
            #expect(!source.contains(word), "BackgroundRefresh.swift names \(word)")
        }
    }

    @Test("the pass is the last line of settleAfterFetch and foreground only")
    func lastAndForeground() throws {
        let source = Self.codeOnly(try Self.ui("ContentView.swift"))
        let fn = try #require(source.range(of: "private func settleAfterFetch() async {"))
        let body = String(source[fn.upperBound...])
        let end = try #require(body.range(of: "\n    }\n"))
        let lines = body[..<end.lowerBound].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.last == "if scenePhase == .active { await state.calendarSyncPass(items: vm.items) }")
    }

    @Test("both plists carry the full-access usage string")
    func plists() throws {
        for file in ["project.yml", "App/Info.plist"] {
            #expect(try Self.root(file).contains("NSCalendarsFullAccessUsageDescription"), "\(file)")
        }
    }

    @Test("the page has an exams and a classes switch, not the segmented picker")
    func twoToggles() throws {
        let source = Self.codeOnly(try Self.ui("CalendarSyncPage.swift"))
        #expect(source.components(separatedBy: "Toggle(").count - 1 == 2)
        #expect(!source.contains("CalendarChoicePicker"))
        #expect(source.contains("if state.calendarClassesAvailable"))
        #expect(CalendarSyncCopy.examsToggle == "exams")
        #expect(CalendarSyncCopy.classesToggle == "classes")
    }

    @Test("the menu row, the route and the page exist, the row hidden in demo")
    func menu() throws {
        let source = try Self.ui("ContentView.swift")
        #expect(source.contains("case calendar"))
        #expect(source.contains("if state.calendarSyncAvailable {\n                Button(CalendarSyncCopy.menuRow) { path.append(.calendar) }"))
        let reminders = try #require(source.range(of: "Button(\"Reminders\")"))
        let calendar = try #require(source.range(of: "CalendarSyncCopy.menuRow"))
        let settings = try #require(source.range(of: "Button(\"Settings\")"))
        #expect(reminders.lowerBound < calendar.lowerBound && calendar.lowerBound < settings.lowerBound)
    }

    @Test("no token is ever written to UserDefaults, and the state has no token field")
    func noTokenInDefaults() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.package.appendingPathComponent("Sources/LowHangingFruitUI").path)
        for name in files where name.contains("Calendar") && name.hasSuffix(".swift") {
            let source = Self.codeOnly(try Self.ui(name))
            #expect(!source.contains("UserDefaults.standard"), "\(name)")
            if name != "CalendarSyncState.swift" && name != "AppState+CalendarSync.swift" {
                #expect(!source.contains("defaults.set"), "\(name)")
            }
        }
        let state = try Self.ui("CalendarSyncState.swift")
        #expect(!state.lowercased().contains("token") || state.contains("No token, ever"))
        let fields = Mirror(reflecting: CalendarSyncState()).children.compactMap(\.label)
        #expect(fields.allSatisfy { !$0.lowercased().contains("token") })
    }

    // Until 2026-12-19 this pinned Google off behind a placeholder id. The
    // owner created the client that day and asked for Google, so it now pins
    // the opposite, and that a placeholder is still refused.
    @Test("Google is on with a real client id, and a placeholder id is refused")
    func googleOn() {
        #expect(FeatureFlags.googleCalendar)
        #expect(GoogleCalendarConfig.oauth.isUsable)
        #expect(GoogleCalendarConfig.isReady)
        #expect(GoogleCalendarConfig.oauth.redirectScheme
                == "com.googleusercontent.apps.1062137742552-so4i8heq8rmlffg8ho0g523e2uvu00m5")
        #expect(!GoogleCalendarOAuth.Config(clientID: "REPLACE-WITH-CLIENT-ID.apps.googleusercontent.com").isUsable)
        #expect(FeatureFlags.calendarSync)
    }

    @Test("every word on the page is lowercase and unpadded")
    func copy() {
        for line in CalendarSyncCopy.all {
            #expect(line == line.lowercased(), "\(line)")
            // The one sentence is the Canvas alert's added clause.
            if line != CalendarSyncCopy.canvasDisconnectAddition { #expect(line.hasSuffix(".") == false, "\(line)") }
        }
        #expect(CalendarSyncCopy.canvasDisconnectAddition == "also removes smooth's calendar.")
        #expect(CalendarSyncCopy.name(of: .apple) == "apple calendar")
    }

    @Test("the Canvas disconnect confirmation gains the calendar words only while connected")
    func canvasAlert() throws {
        let source = try Self.ui("ClassesPage.swift")
        #expect(source.contains("state.calendarSync.provider != nil"))
        #expect(source.contains("CalendarSyncCopy.canvasDisconnectAddition"))
        let appState = try Self.ui("AppState.swift")
        #expect(appState.contains("await self?.disconnectCalendar(removingEvents: true)"))
    }

    @Test("the onboarding block is skippable and leaves the footer alone")
    func onboarding() throws {
        let source = try Self.ui("OnboardingView.swift")
        let steps = try #require(source.range(of: "sweeperSection\n                    calendarSection"))
        let footer = try #require(source.range(of: "remindersFooter\n        }"))
        #expect(steps.lowerBound < footer.lowerBound)
        #expect(source.contains("if state.calendarSyncAvailable {"))
    }

    @Test("nothing in the calendar files talks to Smooth's backend")
    func noBackend() throws {
        let files = try FileManager.default.contentsOfDirectory(atPath: Self.package.appendingPathComponent("Sources/LowHangingFruitUI").path)
        for name in files where name.contains("Calendar") && name.hasSuffix(".swift") {
            let source = Self.codeOnly(try Self.ui(name))
            #expect(!source.contains("BackendServices"), "\(name)")
        }
    }
}

@Suite("CalendarSync kit additions")
struct CalendarSyncKitAdditionTests {
    @Test("an update that got a new id stores the new id")
    func updatedIDs() {
        let old = SyncedCalendarEvent(eventID: "old", contentHash: "h0", lastDay: "2026-12-15")
        let draft = CalendarEventDraft(key: "exam:x", title: "t", location: nil, timing: .allDay(day: "2026-12-16"),
                                       recurrence: nil, timeZoneID: "America/New_York")
        let plan = CalendarSyncPlanner.plan(desired: [draft], synced: ["exam:x": old], today: "2026-12-01")
        let kept = CalendarSyncPlanner.applying(plan, createdIDs: [:], failedKeys: [], to: ["exam:x": old])
        #expect(kept["exam:x"]?.eventID == "old")
        let moved = CalendarSyncPlanner.applying(plan, createdIDs: [:], failedKeys: [], updatedIDs: ["exam:x": "new"], to: ["exam:x": old])
        #expect(moved["exam:x"]?.eventID == "new")
        #expect(moved["exam:x"]?.contentHash == draft.contentHash)
    }

    @Test("the current term is the running one, else one starting within 45 days")
    func termRule() {
        let tz = TimeZone(identifier: "America/New_York")!
        let spring = CalendarEventBuilder.TermDates(firstClassDay: "2027-01-12", lastClassDay: "2027-04-28", skippedDays: [])
        let fall = CalendarEventBuilder.TermDates(firstClassDay: "2026-08-26", lastClassDay: "2026-12-10", skippedDays: [])
        func at(_ y: Int, _ m: Int, _ d: Int) -> Date {
            var c = Calendar(identifier: .gregorian); c.timeZone = tz
            return c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
        }
        #expect(PennTermDates.current(in: [spring, fall], now: at(2026, 10, 1), timeZone: tz) == fall)
        #expect(PennTermDates.current(in: [spring, fall], now: at(2026, 12, 20), timeZone: tz) == spring)
        #expect(PennTermDates.current(in: [spring, fall], now: at(2026, 12, 1), timeZone: tz) == fall)
        #expect(PennTermDates.current(in: [spring], now: at(2026, 10, 1), timeZone: tz) == nil)
        #expect(PennTermDates.current(in: [spring], now: at(2027, 5, 1), timeZone: tz) == nil)
    }
}
