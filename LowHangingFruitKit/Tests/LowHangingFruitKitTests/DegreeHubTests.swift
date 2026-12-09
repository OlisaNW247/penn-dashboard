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

@Suite("Degree hub: the buttons")
struct DegreeHubRouteTests {
    @Test("four buttons in Marco's order and words")
    func titles() {
        #expect(DegreeHubRoute.allCases.map(\.title) == ["Plan Classes", "What's Left", "Try Another Major", "Ask"])
        #expect(Set(DegreeHubRoute.allCases.map(\.symbol)).count == 4)
    }

    @Test("each button pushes its own page")
    func destinations() throws {
        let page = try uiSource("DegreeProgressView.swift")
        let destination = body(of: ".navigationDestination(item: $route)", in: page)
        let expected: [DegreeHubRoute: String] = [
            .plan: "case .plan: DegreePlanClassesPage()",
            .whatsLeft: "case .whatsLeft: DegreeWhatsLeftPage()",
            .tryMajor: "case .tryMajor: DegreeTryMajorPage()",
            .ask: "case .ask: DegreeAskPage()",
        ]
        for route in DegreeHubRoute.allCases {
            let line = try #require(expected[route])
            #expect(destination.contains(line), "\(route) does not push its page")
        }
        #expect(page.contains("DegreeHubPage(open: { route = $0 })"))
    }

    @Test("the hub draws every route as a tile, and the compact summary's more opens what's left")
    func hub() throws {
        let hub = try uiSource("DegreeHubPage.swift")
        #expect(hub.contains("ForEach(DegreeHubRoute.allCases)"))
        #expect(hub.contains("Button { open(route) }"))
        #expect(hub.contains("more: { open(.whatsLeft) }"))
        #expect(hub.contains("DegreeProgressMath.termTitle(now: Date())"))
        #expect(hub.contains("SmoothFormHeader("))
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

    @Test("the stairs are drawn on what's left and nowhere else")
    func onlyOnWhatsLeft() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let folder = url.appendingPathComponent("Sources/LowHangingFruitUI")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        for file in files {
            let text = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
            if text.contains("StairTilesView(layout: .progress") {
                #expect(file == "DegreeWhatsLeftPage.swift", "\(file) draws the stairs")
            }
        }
        #expect(!files.contains("DegreeStairFootView.swift"))
        for file in ["DegreeConversationView.swift", "DegreeHubPage.swift", "DegreeProgressView.swift",
                     "DegreeStartPage.swift", "DegreePlanClassesPage.swift", "DegreeTryMajorPage.swift"] {
            #expect(!(try uiSource(file)).contains("DegreeStairHeader"), "\(file) has the stair header")
        }
    }
}

@Suite("Degree hub: what was cut")
struct DegreeHubCutTests {
    @Test("no degree page links the official audit")
    func noOfficialAudit() throws {
        for file in ["DegreeProgressView.swift", "DegreeHubPage.swift", "DegreeStartPage.swift",
                     "DegreeWhatsLeftPage.swift", "DegreePlanClassesPage.swift", "DegreeTryMajorPage.swift",
                     "DegreeAskPage.swift", "DegreeConversationView.swift", "DegreeRoadView.swift"] {
            let text = try uiSource(file)
            #expect(!text.contains("officialAuditURL"), "\(file) links the official audit")
            #expect(!text.contains("\"official audit"), "\(file) names the official audit")
        }
    }

    @Test("no hedged figure is printed on the degree pages")
    func noHedgedNumbers() throws {
        for file in ["DegreeProgressView.swift", "DegreeHubPage.swift", "DegreeWhatsLeftPage.swift",
                     "DegreePlanClassesPage.swift", "DegreeRoadView.swift", "DegreeTryMajorPage.swift",
                     "DegreeConversationView.swift"] {
            let text = try uiSource(file)
            for phrase in ["with plan\"", "if approved\"", "≈ work", "would finish", "your plan ends"] {
                #expect(!text.contains(phrase), "\(file) still prints \(phrase)")
            }
        }
    }

    @Test("ask is drawn like the wizard page")
    func askLooksLikeTheWizard() throws {
        let chat = try uiSource("DegreeConversationView.swift")
        for piece in ["Color.v2SpinePurple", "SmoothStarMark(size: 46)", "Color.v2ToggleActiveTx",
                      "DegreeAskPage.greeting", "DegreeAskPage.placeholder", "cornerRadius: 24"] {
            #expect(chat.contains(piece), "ask is missing \(piece)")
        }
        #expect(DegreeAskPage.greeting == "Ask about your degree")
    }
}
