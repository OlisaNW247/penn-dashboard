import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// Degree mode as Marco redesigned it on 2026-12-09: a start page with one
// button, the intro once, a hub of four large buttons, the stairs only on
// "What's Left" (where a tap is Jorge Selarón's easter egg), and no official
// audit link.

private func uiSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

/// The text of the brace-balanced body that starts at the first `marker`.
private func body(of marker: String, in text: String) -> String {
    guard let start = text.range(of: marker),
          let open = text[start.upperBound...].firstIndex(of: "{") else { return "" }
    var depth = 0
    var end = open
    for i in text[open...].indices {
        if text[i] == "{" { depth += 1 }
        if text[i] == "}" { depth -= 1; if depth == 0 { end = i; break } }
    }
    return String(text[open...end])
}

@Suite("Degree hub: the intro plays once")
struct DegreeIntroTests {
    @Test("only for the audit the button asked for, only once")
    func shouldPlay() {
        #expect(DegreeIntro.shouldPlay(requested: true, alreadyPlayed: false, hasAudit: true))
        // Played before: never again, whatever else is true.
        #expect(!DegreeIntro.shouldPlay(requested: true, alreadyPlayed: true, hasAudit: true))
        // An audit that arrives without the button (a returning student, a
        // background read) does not play it.
        #expect(!DegreeIntro.shouldPlay(requested: false, alreadyPlayed: false, hasAudit: true))
        // The button was tapped but Penn has not answered.
        #expect(!DegreeIntro.shouldPlay(requested: true, alreadyPlayed: false, hasAudit: false))
    }

    @Test("full, a cross-fade under Reduce Motion, nothing under VoiceOver, never the short form")
    func variant() {
        #expect(DegreeIntro.variant(voiceOver: false, reduceMotion: false) == .full)
        #expect(DegreeIntro.variant(voiceOver: false, reduceMotion: true) == .crossFade)
        #expect(DegreeIntro.variant(voiceOver: true, reduceMotion: false) == .none)
        #expect(DegreeIntro.variant(voiceOver: true, reduceMotion: true) == .none)
    }

    @Test("the flag is kept in defaults once played")
    func flag() throws {
        let suite = "DegreeIntroTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!DegreeIntro.hasPlayed(defaults))
        DegreeIntro.markPlayed(defaults)
        #expect(DegreeIntro.hasPlayed(defaults))
        #expect(defaults.bool(forKey: "degreeIntroPlayedV1"))
    }

    @Test("the start page's button asks for the audit; only the audit landing can start the intro")
    func wiring() throws {
        let page = try uiSource("DegreeProgressView.swift")
        let start = body(of: "private func startFirstAudit()", in: page)
        #expect(start.contains("introRequested = true"))
        #expect(start.contains("refreshDegreeAudit(force: true, userInitiated: true)"))
        // The one call to playIntro sits behind the rule, in the audit's onChange.
        #expect(page.components(separatedBy: "playIntro()").count - 1 == 2)  // the call and the definition
        let change = body(of: ".onChange(of: hasAudit)", in: page)
        #expect(change.contains("DegreeIntro.shouldPlay("))
        #expect(change.contains("playIntro()"))
        let play = body(of: "private func playIntro()", in: page)
        #expect(play.contains("DegreeIntro.markPlayed("))
        #expect(page.contains("StairMomentOverlay(variant: intro"))
        // Nothing is read from Penn before the button: the reads wait for an audit.
        let reads = body(of: ".task(id: hasAudit)", in: page)
        #expect(reads.contains("guard hasAudit else { return }"))
        let startPage = try uiSource("DegreeStartPage.swift")
        #expect(startPage.contains("Button(action: onAudit)"))
        #expect(!startPage.contains("refreshDegreeAudit("))
    }

    @Test("Marco's words for the button")
    func words() {
        #expect(DegreeStartPage.buttonTitle == "Audit my degree")
        #expect(DegreeStartPage.title == "Degree")
    }
}

@Suite("Degree hub: the links")
struct DegreeHubRouteTests {
    // Rewritten 2026-12-11 (Olisa): the four tiles and "Ask" are gone; three
    // pages stay reachable, two of them from quiet links under the schedule
    // and "Plan Classes" from the edit sheet.
    @Test("three pages in Marco's words; there is no ask route and no tile art")
    func titles() throws {
        #expect(DegreeHubRoute.allCases.map(\.title) == ["Plan Classes", "What's Left", "Sandbox"])
        let hub = try uiSource("DegreeHubPage.swift")
        #expect(!hub.contains("case ask"))
        #expect(!hub.contains("var symbol"))
        #expect(!hub.contains("ForEach(DegreeHubRoute.allCases)"))
        #expect(!hub.contains("private func tile("))
    }

    @Test("each route pushes its own page, and the ask page is gone")
    func destinations() throws {
        let page = try uiSource("DegreeProgressView.swift")
        let destination = body(of: ".navigationDestination(item: $route)", in: page)
        let expected: [DegreeHubRoute: String] = [
            .plan: "case .plan: DegreePlanClassesPage()",
            .whatsLeft: "case .whatsLeft: DegreeWhatsLeftPage()",
            .sandbox: "case .sandbox: DegreeSandboxPage()",
        ]
        for route in DegreeHubRoute.allCases {
            let line = try #require(expected[route])
            #expect(destination.contains(line), "\(route) does not push its page")
        }
        #expect(page.contains("DegreeHubPage(open: { route = $0 }, openTerm: { termRoute = DegreeTermRoute(termCode: $0) },"))
        #expect(!FileManager.default.fileExists(
            atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Sources/LowHangingFruitUI/DegreeAskPage.swift").path))
    }

    @Test("the hub is titled Schedule, with the what's-left and sandbox header buttons in that order, one small edit button, and no link row, tiles or what's-left card")
    func hub() throws {
        let hub = try uiSource("DegreeHubPage.swift")
        #expect(DegreeHubPage.title == "Schedule")
        #expect(!hub.contains("SmoothFormHeader("))
        #expect(!hub.contains("SmoothFormShapes"))
        #expect(hub.contains("Text(DegreeHubPage.title)"))
        #expect(!hub.contains("termTitle("))
        #expect(!hub.contains("quietLink("))
        #expect(!hub.contains("what's left ›"))
        let left = try #require(hub.range(of: "Button { open(.whatsLeft) }"))
        let sandbox = try #require(hub.range(of: "sandboxButton\n"))
        #expect(left.lowerBound < sandbox.lowerBound)
        #expect(hub.contains("Image(systemName: \"checklist\")"))
        #expect(hub.contains(".accessibilityLabel(\"what's left\")"))
        #expect(hub.contains("HStack(spacing: 4)"))
        #expect(!hub.contains("try another major"))
        #expect(hub.contains("DegreeEditButton { openEdit(editTermCode) }"))
        #expect(!hub.contains("DegreeLeftSummary"))
        #expect(!hub.contains("DegreePressStyle"))
        // The chat fills the rest of the page: the hub is built inside it.
        #expect(hub.contains("DegreeConversationView("))
    }

    @Test("the edit sheet is the semester sheet in editing mode, opened for the term shown, and offers plan the rest")
    func editSheet() throws {
        let page = try uiSource("DegreeProgressView.swift")
        #expect(page.contains("DegreeSemesterSheet(termCode: target.termCode, editing: true, onPlanTheRest:"))
        #expect(page.contains("route = .plan"))
        let hub = try uiSource("DegreeHubPage.swift")
        let term = body(of: "private var editTermCode: String", in: hub)
        #expect(term.contains("case .nextSem: return board.next.termCode"))
        #expect(term.contains("case .currentSem, .fullSchedule: return board.current.termCode"))
        let sheet = try uiSource("DegreeSemesterSheet.swift")
        #expect(sheet.contains("type a class to add"))
        #expect(sheet.contains("plan the rest ›"))
        #expect(sheet.contains("ensureDegreePlanTerm("))
        // Adds for a term that has begun go to the next fall or spring.
        #expect(sheet.contains("DegreePlanMath.firstPlanTermCode(now: Date())"))
        #expect(sheet.contains("this term is penn's record"))
        let button = try uiSource("DegreeTermBlock.swift")
        #expect(button.contains("struct DegreeEditButton"))
        #expect(button.contains("frame(width: 30, height: 30)"))
        #expect(button.contains("Image(systemName: \"pencil\")"))
        #expect(button.contains(".accessibilityLabel(\"edit\")"))
    }

    @Test("the title is the term the date is in")
    func termTitle() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        func on(_ y: Int, _ m: Int, _ d: Int) -> String {
            DegreeProgressMath.termTitle(
                now: calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!, calendar: calendar)
        }
        #expect(on(2026, 12, 9) == "Fall 2026")
        #expect(on(2026, 8, 25) == "Fall 2026")
        #expect(on(2027, 3, 1) == "Spring 2027")
        #expect(on(2027, 7, 1) == "Summer 2027")
    }

    @Test("one figure in course units, Penn's percent only when the audit states no credits")
    func leftLine() {
        func audit(_ blocks: [AuditBlock], percent: Double?) -> DegreeAudit {
            DegreeAudit(goals: DegreeGoals(), isWhatIf: false, percentComplete: percent,
                        degreeLabel: nil, catalogYearLabel: nil, blocks: blocks, courses: [],
                        fetchedAt: Date(timeIntervalSince1970: 0))
        }
        let sentence = AuditRule(
            id: "r", label: "40 CU are required. You currently have 31, you still need 9 more CU.",
            ruleType: "Credits", percentComplete: nil, status: .open, needCourses: nil, needCredits: nil,
            appliedCount: nil, appliedCredits: nil, applied: [], advice: [], adviceText: nil, children: [])
        let degree = AuditBlock(id: "D", type: "DEGREE", value: "D", title: "Degree", percentComplete: nil,
                                rules: [sentence])
        #expect(DegreeProgressMath.leftLine(for: audit([degree], percent: 77)) == "9 cu left")
        #expect(DegreeProgressMath.leftLine(for: audit([], percent: 53.4)) == "53% done")
        #expect(DegreeProgressMath.leftLine(for: audit([], percent: nil)) == nil)
    }
}

@Suite("Degree hub: the stairs")
struct DegreeStairsTests {
    @Test("a tap plays the moment; under VoiceOver or Reduce Motion it opens the credit")
    func response() {
        #expect(DegreeStairsEasterEgg.response(voiceOver: false, reduceMotion: false) == .moment(.full))
        #expect(DegreeStairsEasterEgg.response(voiceOver: false, reduceMotion: true) == .credit)
        #expect(DegreeStairsEasterEgg.response(voiceOver: true, reduceMotion: false) == .credit)
    }

    @Test("the stairs on what's left are a button that opens the easter egg")
    func tapOpensTheEgg() throws {
        let page = try uiSource("DegreeWhatsLeftPage.swift")
        let stairs = body(of: "private var stairs: some View", in: page)
        #expect(stairs.contains("Button(action: playEasterEgg)"))
        #expect(stairs.contains("StairTilesView(layout: .progress(position"))
        let play = body(of: "private func playEasterEgg()", in: page)
        #expect(play.contains("DegreeStairsEasterEgg.response("))
        #expect(play.contains("moment = variant"))
        #expect(play.contains("showCredit = true"))
        #expect(page.contains("StairMomentOverlay(variant: moment"))
        #expect(page.contains("SelaronCreditSheet()"))
    }

    @Test("the stairs are drawn on what's left and, in sand, at the foot of the degree page")
    func onlyOnWhatsLeft() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let folder = url.appendingPathComponent("Sources/LowHangingFruitUI")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        for file in files {
            let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
            if text.contains("StairTilesView(layout: .progress") {
                #expect(["DegreeWhatsLeftPage.swift", "DegreeHubStairs.swift"].contains(file), "\(file) draws the stairs")
            }
        }
        // 2026-12-13: the foot of the degree page, above the chat field, in
        // the page's sand, gone once the conversation has a message.
        let foot = try uiSource("DegreeHubStairs.swift")
        #expect(foot.contains("tint: .smoothRule"))
        #expect(foot.contains(".allowsHitTesting(false)"))
        let conversation = try uiSource("DegreeConversationView.swift")
        #expect(conversation.contains("if messages.isEmpty && !waiting && !composerFocused {"))
        #expect(conversation.contains("DegreeHubStairs()"))
        #expect(!files.contains("DegreeStairFootView.swift"))
        for file in ["DegreeConversationView.swift", "DegreeHubPage.swift", "DegreeProgressView.swift",
                     "DegreeStartPage.swift", "DegreePlanClassesPage.swift", "DegreeSandboxPage.swift"] {
            #expect(!(try uiSource(file)).contains("DegreeStairHeader"), "\(file) has the stair header")
        }
    }
}

@Suite("Degree hub: what was cut")
struct DegreeHubCutTests {
    @Test("no degree page links the official audit")
    func noOfficialAudit() throws {
        for file in ["DegreeProgressView.swift", "DegreeHubPage.swift", "DegreeStartPage.swift",
                     "DegreeWhatsLeftPage.swift", "DegreePlanClassesPage.swift", "DegreeSandboxPage.swift",
                     "DegreeProposalPage.swift", "DegreeConversationView.swift", "DegreeRoadView.swift"] {
            let text = try uiSource(file)
            #expect(!text.contains("officialAuditURL"), "\(file) links the official audit")
            #expect(!text.contains("\"official audit"), "\(file) names the official audit")
        }
    }

    @Test("no hedged figure is printed on the degree pages")
    func noHedgedNumbers() throws {
        for file in ["DegreeProgressView.swift", "DegreeHubPage.swift", "DegreeWhatsLeftPage.swift",
                     "DegreePlanClassesPage.swift", "DegreeRoadView.swift", "DegreeSandboxPage.swift",
                     "DegreeConversationView.swift"] {
            let text = try uiSource(file)
            for phrase in ["with plan\"", "if approved\"", "≈ work", "would finish", "your plan ends"] {
                #expect(!text.contains(phrase), "\(file) still prints \(phrase)")
            }
        }
    }

    @Test("the chat is drawn like the wizard page, under the schedule")
    func askLooksLikeTheWizard() throws {
        // 2026-12-12: the composer's drawing is the shared `DegreeComposerBar`.
        let chat = try uiSource("DegreeConversationView.swift") + uiSource("DegreeComposerBar.swift")
        // 2026-12-12: the owner had the star (the rainbow circle) removed; a plain
        // arrow inside the field sends, and only while there is text.
        #expect(!chat.contains("SmoothStarMark"))
        #expect(chat.contains("if canSend {"))
        #expect(chat.contains("Image(systemName: \"arrow.up\")"))
        for piece in ["Color.v2SpinePurple", "Color.v2ToggleActiveTx",
                      "DegreeAsk.placeholder", "cornerRadius: 24"] {
            #expect(chat.contains(piece), "the chat is missing \(piece)")
        }
        // 2026-12-12: the headline went; the composer's placeholder carries its words.
        #expect(DegreeAsk.placeholder == "talk through your degree")
        #expect(!chat.contains("DegreeAsk.greeting"))
    }
}
