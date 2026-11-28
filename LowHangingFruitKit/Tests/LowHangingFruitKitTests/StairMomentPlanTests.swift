import Foundation
import Testing
@testable import LowHangingFruitKit

@Suite("Stair moment plan")
struct StairMomentPlanTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    @Test("the variant table: VoiceOver, then Reduce Motion, then the term rule")
    func variants() {
        let now = date(2026, 11, 28)
        let key = StairMomentPlan.termKey(for: now, calendar: cal)
        func v(_ vo: Bool, _ rm: Bool, _ k: String?) -> StairMomentVariant {
            StairMomentPlan.variant(voiceOver: vo, reduceMotion: rm, lastFullTermKey: k, now: now, calendar: cal)
        }
        #expect(v(true, true, nil) == .none)
        #expect(v(true, false, key) == .none)
        #expect(v(false, true, nil) == .crossFade)
        #expect(v(false, true, key) == .crossFade)
        #expect(v(false, false, nil) == .full)
        #expect(v(false, false, key) == .short)
        #expect(v(false, false, "2026-spring") == .full)
    }

    @Test("term keys at the boundaries")
    func termKeys() {
        func k(_ y: Int, _ m: Int, _ d: Int) -> String { StairMomentPlan.termKey(for: date(y, m, d), calendar: cal) }
        #expect(k(2026, 5, 31) == "2026-spring")
        #expect(k(2026, 6, 1) == "2026-summer")
        #expect(k(2026, 7, 31) == "2026-summer")
        #expect(k(2026, 8, 1) == "2026-fall")
        #expect(k(2026, 12, 31) == "2026-fall")
        #expect(k(2027, 1, 1) == "2027-spring")
    }

    @Test("frames at the ends of each variant")
    func frameEnds() {
        for variant in [StairMomentVariant.full, .short, .crossFade] {
            let end = StairMomentPlan.duration(of: variant)
            let first = StairMomentPlan.frame(at: 0, variant: variant)
            let last = StairMomentPlan.frame(at: end, variant: variant)
            #expect(!first.finished)
            #expect(first.road == 0)
            #expect(last.finished)
            #expect(last.road == 1)
            #expect(last.tiles == 0)
        }
        #expect(StairMomentPlan.frame(at: 0, variant: .full).tiles == 1)
        #expect(StairMomentPlan.frame(at: 0, variant: .short).assemble == 1)
        #expect(StairMomentPlan.frame(at: 0, variant: .none).finished)
        // A cross-fade draws no tiles at all.
        #expect(StairMomentPlan.frame(at: 0.05, variant: .crossFade).tiles == 0)
    }

    @Test("phases only move forward, and tiles only fade")
    func monotonic() {
        for variant in [StairMomentVariant.full, .short, .crossFade] {
            let end = StairMomentPlan.duration(of: variant)
            var prev = StairMomentPlan.frame(at: 0, variant: variant)
            for i in 1...100 {
                let f = StairMomentPlan.frame(at: end * Double(i) / 100, variant: variant)
                #expect(f.assemble >= prev.assemble)
                #expect(f.turn >= prev.turn)
                #expect(f.lie >= prev.lie)
                #expect(f.road >= prev.road)
                #expect(f.tiles <= prev.tiles || variant == .crossFade)
                prev = f
            }
        }
    }

    @Test("tiles are deterministic and shaped as specified")
    func tiles() {
        let a = StairMomentPlan.tiles(stepCount: 6)
        #expect(a == StairMomentPlan.tiles(stepCount: 6))
        #expect(a.count == (1...6).reduce(0) { $0 + $1 * 4 * 3 })
        for step in 0..<6 {
            #expect(a.filter { $0.step == step && $0.kind == .state }.count == 1)
        }
        #expect(a.filter { $0.column == 0 }.allSatisfy { $0.kind == .side || $0.kind == .field })
        let side = a.filter { $0.kind == .side }.count
        let field = a.filter { $0.kind == .field }.count
        #expect(field > side)
        for tile in StairMomentPlan.tiles(stepCount: 9) {
            if case .motif(let i) = tile.kind { #expect((0..<8).contains(i)) }
        }
        #expect(StairMomentPlan.tiles(stepCount: 0).isEmpty)
    }

    @Test("where the foot may show")
    func placement() {
        func p(on: Bool = true, tab: StairFoot.Tab = .todo, empty: Bool,
               status: StairFoot.Status = .caughtUp, awaiting: Bool = false) -> StairFootPlacement {
            StairFoot.placement(featureAvailable: on, tab: tab, sectionsEmpty: empty, status: status,
                                awaitingCanvasCheck: awaiting)
        }
        #expect(p(empty: false) == .underList)
        #expect(p(tab: .all, empty: false) == .underList)
        #expect(p(empty: false, status: .loading) == .underList)
        #expect(p(empty: true) == .quietUnderCelebration)
        #expect(p(tab: .all, empty: true) == .quietUnderCelebration)
        #expect(p(on: false, empty: false) == .none)
        #expect(p(on: false, empty: true) == .none)
        #expect(p(tab: .prev, empty: false) == .none)
        #expect(p(tab: .prev, empty: true) == .none)
        #expect(p(empty: true, status: .loading) == .none)
        #expect(p(empty: true, status: .error) == .none)
        #expect(p(empty: true, awaiting: true) == .none)
    }

    @Test("the foot's words")
    func words() {
        let checked = DegreeRoadHeadline.finish(termCode: "202930", semestersToGo: 5, checked: true)
        let guess = DegreeRoadHeadline.finish(termCode: "202910", semestersToGo: 1, checked: false)
        #expect(StairFoot.line(checked) == "would finish \(DegreePlanMath.termLabel("202930"))")
        #expect(StairFoot.line(guess) == "your plan ends \(DegreePlanMath.termLabel("202910"))")
        #expect(StairFoot.line(.noPlan) == nil)
        #expect(StairFoot.line(nil) == nil)
        #expect(StairFoot.trailing(checked) == "5 semesters ↑")
        #expect(StairFoot.trailing(guess) == "1 semester ↑")
        #expect(StairFoot.trailing(.noPlan) == "degree ↑")
        #expect(StairFoot.trailing(nil) == "degree ↑")
        #expect(StairFoot.quietLine(checked) == "\(DegreePlanMath.termLabel("202930")) ↑")
        #expect(StairFoot.quietLine(nil) == "degree ↑")
    }
}

@Suite("Stair foot wiring")
struct StairFootWiringTests {
    private func source(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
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

    @Test("the foot is placed outside timeline(")
    func outsideTimeline() throws {
        let text = try source("ContentView.swift")
        let timeline = body(of: "private func timeline(", in: text)
        #expect(!timeline.isEmpty)
        #expect(!timeline.contains("DegreeStairFootView"))
        #expect(!timeline.contains("stairFoot"))
        #expect(text.contains("DegreeStairFootView("))
    }

    @Test("body never reads the road")
    func bodyDoesNotComputeTheRoad() throws {
        let text = try source("ContentView.swift")
        let main = body(of: "var body: some View", in: text)
        #expect(!main.isEmpty)
        #expect(!main.contains("degreeRoad"))
        #expect(text.contains("state.degreeRoad.headline"))
    }

    @Test("the credit and its link, and nothing about how he died")
    func credit() throws {
        let text = try source("DegreeProgressView.swift")
        #expect(text.contains("stairs after jorge selarón, rio ›"))
        let sheet = try source("DegreeStairFootView.swift")
        #expect(sheet.contains("https://pt.wikipedia.org/wiki/Escadaria_Selar%C3%B3n"))
        for word in ["died", "death", "suicide"] {
            #expect(!text.lowercased().contains(word))
            #expect(!sheet.lowercased().contains(word))
        }
    }

    @Test("the overlay has a watchdog and ends on a tap")
    func overlay() throws {
        let text = try source("StairMomentOverlay.swift")
        #expect(text.contains("Task.sleep"))
        #expect(text.contains("StairMomentPlan.watchdog"))
        #expect(text.contains(".onTapGesture { end() }"))
    }

    @Test("the swipe knows nothing of the stair")
    func swipeUntouched() throws {
        let text = try source("CompletionSwipe.swift").lowercased()
        #expect(!text.contains("stair"))
    }

    @Test("the hand-off is cleared on read and Profile never sets it")
    func handOff() throws {
        let progress = try source("DegreeProgressView.swift")
        #expect(progress.contains("state.pendingStairEntry = false"))
        #expect(try !source("SettingsPage.swift").contains("pendingStairEntry"))
    }
}
