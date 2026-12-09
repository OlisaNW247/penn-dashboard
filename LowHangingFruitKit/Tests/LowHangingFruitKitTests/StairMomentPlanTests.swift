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

    @Test("durations: the formula and the caps")
    func durations() {
        func full(_ c: Int) -> Double { StairMomentPlan.duration(variant: .full, current: c) }
        func short(_ c: Int) -> Double { StairMomentPlan.duration(variant: .short, current: c) }
        #expect(abs(full(5) - (1.3 + 0.48 * 4 + 0.8 + 0.6)) < 1e-9)
        #expect(abs(full(1) - (1.3 + 0.8 + 0.6)) < 1e-9)
        #expect(abs(short(5) - (0.25 + 0.24 * 4 + 0.45 + 0.45)) < 1e-9)
        for c in 1...12 {
            #expect(full(c) <= 5.5 + 1e-9)
            #expect(short(c) <= 2.8 + 1e-9)
        }
        #expect(abs(full(12) - 5.5) < 1e-9)
        #expect(StairMomentPlan.duration(variant: .crossFade, current: 5) == StairMomentPlan.crossFadeDuration)
        #expect(StairMomentPlan.duration(variant: .none, current: 5) == 0)
        #expect(abs(StairMomentPlan.watchdog - 6.3) < 1e-9)
        #expect(StairMomentPlan.watchdog > full(12))
    }

    @Test("the climb: ball at step 1 at the start, at current at the end, goal on landing")
    func climb() {
        for variant in [StairMomentVariant.full, .short] {
            for current in [1, 2, 5, 8, 12] {
                let end = StairMomentPlan.duration(variant: variant, current: current)
                let rise = variant == .full ? StairMomentPlan.fullRise : StairMomentPlan.shortRise
                let hop = variant == .full ? StairMomentPlan.fullHop : StairMomentPlan.shortHop
                #expect(!StairMomentPlan.frame(at: 0, variant: variant, current: current).ballVisible)
                let start = StairMomentPlan.frame(at: rise, variant: variant, current: current)
                #expect(start.ballVisible && start.ballStep == 1)
                let first = StairMomentPlan.frame(at: 0, variant: variant, current: current)
                #expect(!first.finished && first.fade == 1 && first.goal == 0)
                let last = StairMomentPlan.frame(at: end, variant: variant, current: current)
                #expect(last.finished && last.fade == 0 && last.ballStep == Double(current) && last.goal == 1)
                // The whole climb is monotonic; goal and fade only go one way.
                var prev = first
                for i in 1...400 {
                    let f = StairMomentPlan.frame(at: end * Double(i) / 400, variant: variant, current: current)
                    #expect(f.ballStep >= prev.ballStep && f.ballStep >= 1 && f.ballStep <= Double(current))
                    #expect(f.goal >= prev.goal && f.fade <= prev.fade && f.rise >= prev.rise)
                    #expect(f.hop >= 0 && f.hop < 1)
                    prev = f
                }
                // A hop takes at most its nominal time: mid-hop the ball is between steps.
                if current > 1 {
                    let mid = StairMomentPlan.frame(at: rise + min(hop, 0.3) * 0.5, variant: variant, current: current)
                    #expect(mid.ballStep > 1 && mid.ballStep < 2 && mid.hop > 0)
                } else {
                    #expect(StairMomentPlan.frame(at: end * 0.5, variant: variant, current: 1).ballStep == 1)
                    #expect(StairMomentPlan.frame(at: end * 0.5, variant: variant, current: 1).hop == 0)
                }
            }
        }
        // The goal is shown by the time the ball lands, and the overlay is still up then.
        let landing = StairMomentPlan.fullRise + StairMomentPlan.fullHop * 4 + StairMomentPlan.goalFade
        let f = StairMomentPlan.frame(at: landing, variant: .full, current: 5)
        #expect(f.goal == 1 && f.fade == 1)
        // Steps turn solid as the ball lands on them.
        #expect(StairMomentPlan.frame(at: 0.1, variant: .full, current: 5).solidSteps == 0)
        #expect(StairMomentPlan.frame(at: StairMomentPlan.fullRise, variant: .full, current: 5).solidSteps == 1)
        #expect(StairMomentPlan.frame(at: 3.6, variant: .full, current: 5).solidSteps == 5)
    }

    @Test("a cross-fade raises nothing and none is finished at once")
    func otherVariants() {
        let a = StairMomentPlan.frame(at: 0.05, variant: .crossFade, current: 5)
        #expect(a.rise == 0 && !a.ballVisible && a.fade < 1 && a.fade > 0)
        let end = StairMomentPlan.frame(at: StairMomentPlan.crossFadeDuration, variant: .crossFade, current: 5)
        #expect(end.finished && end.fade == 0)
        #expect(StairMomentPlan.frame(at: 0, variant: .none, current: 5).finished)
    }

    @Test("each step's rise: first starts at 0, last lands exactly at the end, evenly staggered")
    func stepRise() {
        for count in [1, 3, 6, 9] {
            #expect(StairMomentPlan.stepRise(step: 0, stepCount: count, rise: 0) == 0)
            #expect(StairMomentPlan.stepRise(step: count - 1, stepCount: count, rise: 1) == 1)
            if count > 1 {
                #expect(StairMomentPlan.stepRise(step: count - 1, stepCount: count, rise: 0.99) < 1)
            }
            for step in 0..<count {
                var prev = 0.0
                for i in 0...100 {
                    let v = StairMomentPlan.stepRise(step: step, stepCount: count, rise: Double(i) / 100)
                    #expect(v >= prev && v >= 0 && v <= 1)
                    prev = v
                }
                // Steps rise bottom-left first: an earlier step is never behind a later one.
                if step > 0 {
                    #expect(StairMomentPlan.stepRise(step: step - 1, stepCount: count, rise: 0.5)
                        >= StairMomentPlan.stepRise(step: step, stepCount: count, rise: 0.5))
                }
            }
        }
    }

    @Test("tiles are deterministic, plain, and shaped as specified")
    func tiles() {
        let a = StairMomentPlan.tiles(stepCount: 6)
        #expect(a == StairMomentPlan.tiles(stepCount: 6))
        #expect(a.count == (1...6).reduce(0) { $0 + $1 * 4 * 3 })
        for step in 0..<6 {
            #expect(a.filter { $0.step == step }.count == (step + 1) * 4 * 3)
        }
        #expect(a.allSatisfy { $0.column < StairMomentPlan.columnsPerStep && $0.row < $0.rows })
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

    @Test("the foot's words: a position and a goal, never a forecast")
    func words() {
        let p = StairPosition(current: 5, total: 8, goalTermCode: "202810")
        #expect(StairFoot.cardLine(p) == "step 5 of 8 · ⚑ spring 2028")
        #expect(StairFoot.quietLine(p) == "⚑ spring 2028 ↑")
        #expect(StairFoot.accessibilityLabel(p) == "degree, step 5 of 8, goal spring 2028")
        #expect(StairFoot.cardLine(nil) == nil)
        #expect(StairFoot.quietLine(nil) == "degree ↑")
        #expect(StairFoot.accessibilityLabel(nil) == "degree")
    }
}

@Suite("Stair position")
struct StairPositionTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    // Fall 2024 is the first term: 202430. Steps: 24F 25S 25F 26S 26F 27S 27F 28S.
    private let history: [String: [String]] = [
        "202420": ["MATH 1400"],           // summer: never the first step
        "202410": [],                       // empty: ignored
        "202430": ["CIS 1200"], "202510": ["CIS 1600"], "202530": ["CIS 2400"], "202610": ["CIS 2620"],
    ]

    private func make(_ now: Date, target: String? = nil, history: [String: [String]]? = nil) -> StairPosition? {
        StairPosition.make(history: history ?? self.history, targetTermCode: target, now: now, calendar: cal)
    }

    @Test("first term ignores summers and empty lists; the default goal is the eighth semester")
    func firstAndGoal() {
        let p = make(date(2026, 11, 28))
        #expect(p == StairPosition(current: 5, total: 8, goalTermCode: "202810"))
        #expect(StairFoot.cardLine(p) == "step 5 of 8 · ⚑ spring 2028")
        #expect(make(date(2024, 10, 1))?.current == 1)
    }

    @Test("a valid target replaces the goal; an invalid or earlier one is ignored")
    func targets() {
        #expect(make(date(2026, 11, 28), target: "202830")?.goalTermCode == "202830")
        #expect(make(date(2026, 11, 28), target: "202830")?.total == 9)
        #expect(make(date(2026, 11, 28), target: "202820")?.total == 8)   // summer
        #expect(make(date(2026, 11, 28), target: "garbage")?.total == 8)
        #expect(make(date(2026, 11, 28), target: "202310")?.total == 8)   // before the first
        // An earlier target than now keeps the ball on the stair.
        let early = make(date(2026, 11, 28), target: "202510")
        #expect(early?.current == 5 && early?.total == 5)
    }

    @Test("a summer counts as the spring before it; current and total are clamped")
    func clamps() {
        #expect(make(date(2026, 7, 10))?.current == 4)     // spring 2026
        #expect(make(date(2026, 8, 20))?.current == 5)     // fall 2026
        // Far past the default goal the ball stays on the stair: total grows to hold it.
        #expect(make(date(2035, 1, 5))?.current == 12)
        #expect(make(date(2035, 1, 5))?.total == 12)
        #expect(make(date(2027, 1, 5))?.current == 6 && make(date(2027, 1, 5))?.total == 8)
        let far = make(date(2026, 11, 28), target: "203430")
        #expect(far?.total == 12 && far?.goalTermCode == "203010")
        for month in 1...12 {
            let p = make(date(2026, month, 15))
            #expect(p != nil && p!.current >= 1 && p!.current <= p!.total && p!.total <= 12)
        }
    }

    @Test("nil with no fall or spring term with courses")
    func none() {
        #expect(make(date(2026, 11, 28), history: [:]) == nil)
        #expect(make(date(2026, 11, 28), history: ["202420": ["X 1"], "202430": []]) == nil)
        #expect(make(date(2026, 11, 28), history: ["nonsense": ["X 1"]]) == nil)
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

    @Test("the foot is not on the dashboard, and never inside timeline(")
    func outsideTimeline() throws {
        let text = try source("ContentView.swift")
        let timeline = body(of: "private func timeline(", in: text)
        #expect(!timeline.isEmpty)
        #expect(!timeline.contains("DegreeStairFootView"))
        #expect(!timeline.contains("stairFoot"))
        // The foot left the dashboard on 2026-12-08: degree mode is reached
        // from the more tab only. The component itself stays.
        #expect(!text.contains("DegreeStairFootView("))
        #expect(!text.contains("stairFoot("))
        #expect(!text.contains("StairScrollHeightKey"))
        #expect(!text.contains("StairPositionKey"))
    }

    @Test("body never reads the road")
    func bodyDoesNotComputeTheRoad() throws {
        let text = try source("ContentView.swift")
        let main = body(of: "var body: some View", in: text)
        #expect(!main.isEmpty)
        #expect(!main.contains("degreeRoad"))
        // ContentView no longer computes the position at all (the foot left
        // the dashboard 2026-12-08); the degree screen reads it.
        #expect(!text.contains("degreeStairPosition("))
        #expect(try source("AppState+DegreeConversation.swift").contains("StairPosition.make("))
    }

    @Test("the credit and its link, and nothing about how he died")
    func credit() throws {
        // Under the stairs on "What's Left" since 2026-12-09, with its sheet
        // in the same file (it moved there when the foot was deleted).
        let text = try source("DegreeWhatsLeftPage.swift")
        #expect(text.contains("stairs after jorge selarón"))
        #expect(text.contains("https://pt.wikipedia.org/wiki/Escadaria_Selar%C3%B3n"))
        for word in ["died", "death", "suicide"] {
            #expect(!text.lowercased().contains(word))
        }
    }

    @Test("the overlay has a watchdog and ends on a tap")
    func overlay() throws {
        let text = try source("StairMomentOverlay.swift")
        #expect(text.contains("Task.sleep"))
        #expect(text.contains("StairMomentPlan.watchdog"))
        #expect(text.contains(".onTapGesture { end() }"))
    }

    @Test("the tiles and the moment are pure yellow: no red, teal or cobalt")
    func pureYellow() throws {
        for name in ["StairTiles.swift", "StairMomentOverlay.swift"] {
            let text = try source(name)
            #expect(!text.contains("smoothTomato"))
            #expect(!text.contains("smoothTeal"))
            #expect(!text.contains("smoothCobalt"))
        }
        #expect(try source("StairTiles.swift").contains("smoothLemon"))
    }

    @Test("no forecast remains in the foot")
    func noForecast() throws {
        let foot = try source("DegreeWhatsLeftPage.swift")
        let moment = try String(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Sources/LowHangingFruitKit/Degree/StairMoment.swift"),
            encoding: .utf8)
        for text in [foot, moment] {
            #expect(!text.contains("would finish"))
            #expect(!text.contains("your plan ends"))
            #expect(!text.contains("semesters ↑"))
        }
        #expect(!(try source("ContentView.swift")).contains("stairHeadline"))
    }

    @Test("the road carries no stair anchors")
    func noAnchors() throws {
        #expect(try !source("DegreeRoadView.swift").contains("StairStopAnchorKey"))
        #expect(try !source("DegreeProgressView.swift").contains("overlayPreferenceValue"))
    }

    @Test("the swipe knows nothing of the stair")
    func swipeUntouched() throws {
        let text = try source("CompletionSwipe.swift").lowercased()
        #expect(!text.contains("stair"))
    }

    // Rewritten 2026-12-09: the dashboard's foot, the only thing that set the
    // hand-off, left with the tab bar on 2026-12-08, and the redesign deleted
    // the flag. The moment plays from the start page's first audit and from
    // the stairs on "What's Left", each from its own state.
    @Test("the dashboard hand-off is gone from every view")
    func handOff() throws {
        for name in ["DegreeProgressView.swift", "AppState.swift", "SettingsPage.swift", "ClassesPage.swift",
                     "ProfileClassesSection.swift", "DegreeWhatsLeftPage.swift"] {
            #expect(try !source(name).contains("pendingStairEntry"), "\(name)")
        }
    }
}
