import Foundation
import CoreGraphics
import Testing
@testable import LowHangingFruitUI

/// The ask page as "wizard" (2026-12-08): a goggled pixel owl on a pill at
/// the top, and a way to close the keyboard (Marco: "you can't click off the
/// AI once you start typing"). The owl is data, so its grid is tested
/// directly; layout and gestures are not run by the package runner, so their
/// wiring is pinned by what the source says, as `TabBarTests` does.
@Suite("Wizard page: the goggled owl and the keyboard")
struct WizardPageTests {
    private func uiSource(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// The text from `start` up to (not including) `end`.
    private func section(_ source: String, from start: String, to end: String) throws -> String {
        let a = try #require(source.range(of: start))
        let b = try #require(source.range(of: end, range: a.upperBound..<source.endIndex))
        return String(source[a.lowerBound..<b.lowerBound])
    }

    private static let rows = WizardOwlArt.rows.map(Array.init)

    // MARK: The owl's grid

    @Test("the owl is 24 rows of 24 owl pixels, every row the same width")
    func gridShape() {
        #expect(WizardOwlArt.rows.count == WizardOwlArt.height)
        for (i, row) in WizardOwlArt.rows.enumerated() {
            #expect(row.count == WizardOwlArt.width, "row \(i) is \(row.count) wide")
        }
    }

    @Test("every character is transparent or a palette key, and every palette key is drawn")
    func paletteKeys() {
        let used = Set(WizardOwlArt.rows.joined())
        for ch in used where ch != "." {
            #expect(WizardOwlArt.palette[ch] != nil, "unknown key \(ch)")
        }
        for key in WizardOwlArt.palette.keys {
            #expect(used.contains(key), "palette key \(key) is never drawn")
        }
        #expect(WizardOwlArt.palette["."] == nil, "transparent must not have a colour")
    }

    @Test("the silhouette is symmetric, and the halves differ only in the light")
    func symmetric() {
        // The owl is lit from the upper left, so across the middle a glint
        // may face lens glass and the crown highlight may face plain body,
        // and no other pair may differ.
        let lit: Set<String> = ["wL", "Lw", "ho", "oh"]
        for (i, cells) in Self.rows.enumerated() {
            for c in cells.indices {
                let a = cells[c], b = cells[cells.count - 1 - c]
                #expect((a == ".") == (b == "."), "row \(i) col \(c): silhouette not mirrored")
                if a != b {
                    #expect(lit.contains(String([a, b])), "row \(i) col \(c): \(a) against \(b)")
                }
            }
        }
    }

    @Test("an orange owl: the body is the most drawn colour inside the outline, and it is orange")
    func orange() throws {
        var counts: [Character: Int] = [:]
        for ch in WizardOwlArt.rows.joined() where ch != "." && ch != "O" { counts[ch, default: 0] += 1 }
        let top = try #require(counts.max { $0.value < $1.value })
        #expect(top.key == "o")
        let hex = try #require(WizardOwlArt.palette["o"])
        let r = Int((hex >> 16) & 0xFF), g = Int((hex >> 8) & 0xFF), b = Int(hex & 0xFF)
        #expect(r > g && g > b && r - b > 150, "\(String(hex, radix: 16)) is not orange")
    }

    @Test("it wears goggles: a lens with a pupil and a glint on each side, and a strap to each edge of the head")
    func goggles() {
        for half in [0..<12, 12..<24] {
            var lens = 0, pupil = 0, glint = 0, rim = 0
            for cells in Self.rows {
                for c in half {
                    switch cells[c] {
                    case "L": lens += 1
                    case "p": pupil += 1
                    case "w": glint += 1
                    case "m", "n": rim += 1
                    default: break
                    }
                }
            }
            #expect(lens >= 8, "glass in \(half)")
            #expect(pupil == 4, "a 2x2 pupil behind the glass in \(half)")
            #expect(glint >= 1, "a glint in \(half)")
            #expect(rim >= 16, "a steel rim in \(half)")
        }
        // The strap: wherever it shows, it runs from the head's outline at
        // the edge to the lens rim, on both sides.
        let strapRows = Self.rows.indices.filter { Self.rows[$0].contains("g") }
        #expect(strapRows.count >= 2)
        for r in strapRows {
            let cells = Self.rows[r]
            #expect(cells[0] == "O" && cells[1] == "g" && cells[2] == "g" && cells[3] == "O", "left strap, row \(r)")
            #expect(cells[23] == "O" && cells[22] == "g" && cells[21] == "g" && cells[20] == "O", "right strap, row \(r)")
        }
    }

    @Test("the runs redraw the grid exactly, each cell once, and merge every same-coloured neighbour")
    func runs() {
        var grid = Array(repeating: Array(repeating: Character("."), count: WizardOwlArt.width), count: WizardOwlArt.height)
        for run in WizardOwlArt.runs {
            #expect(run.length >= 1 && run.key != ".")
            for c in run.column..<(run.column + run.length) {
                #expect(grid[run.row][c] == ".", "cell \(run.row),\(c) drawn twice")
                grid[run.row][c] = run.key
            }
        }
        #expect(grid.map { String($0) } == WizardOwlArt.rows)
        for (a, b) in zip(WizardOwlArt.runs, WizardOwlArt.runs.dropFirst()) where a.row == b.row && a.column + a.length == b.column {
            #expect(a.key != b.key, "row \(a.row): two touching runs of \(a.key)")
        }
    }

    // MARK: Drawing

    @Test("an owl pixel is always a whole number of device pixels, and the owl lands near the height asked for")
    func pixelSnap() {
        for scale in [1, 2, 3] as [CGFloat] {
            for h in stride(from: CGFloat(24), through: 96, by: 1) {
                let cell = WizardOwlArt.cellSize(forHeight: h, scale: scale)
                let devicePixels = cell * scale
                #expect(abs(devicePixels - devicePixels.rounded()) < 1e-9, "\(h)pt at \(scale)x")
                #expect(devicePixels >= 1)
                #expect(abs(cell * CGFloat(WizardOwlArt.height) - h) <= 12 / scale + 1e-9, "\(h)pt at \(scale)x")
            }
        }
        // The badge's own size: exactly 56pt at 3x, 7 device pixels an owl pixel.
        #expect(abs(WizardOwlArt.cellSize(forHeight: 56, scale: 3) * 3 - 7) < 1e-9)
        // Never smaller than one device pixel, however small the request.
        #expect(WizardOwlArt.cellSize(forHeight: 1, scale: 3) == 1.0 / 3)
    }

    @Test("the idle bob moves by whole owl pixels, never more than one, and visits up, rest and down")
    func bob() {
        var seen = Set<Int>()
        for i in 0..<640 {
            let v = WizardOwlArt.bob(at: Double(i) * WizardOwlArt.bobPeriod / 640)
            #expect([-1, 0, 1].contains(v))
            seen.insert(v)
        }
        #expect(seen == [-1, 0, 1])
        #expect(WizardOwlArt.bob(at: 0) == 0)
    }

    @Test("the owl is drawn from the grid on a Canvas, crisp, with no image asset and no timer")
    func drawnInCode() throws {
        // Code only: the file's comments quote the `Image("name")` trap.
        let owl = try uiSource("WizardOwl.swift")
            .split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(owl.contains("Canvas {"))
        #expect(owl.contains("FillStyle(antialiased: false)"))
        #expect(owl.contains("TimelineView(.animation"))
        #expect(!owl.contains("Image(\""))
        #expect(!owl.contains("Timer."))
    }

    // MARK: The header

    @Test("the page is called wizard, lowercase, on a pill under the owl")
    func name() throws {
        #expect(WizardBadge.name == "wizard")
        let owl = try uiSource("WizardOwl.swift")
        let badge = try section(owl, from: "struct WizardBadge: View", to: "#if DEBUG")
        let owlAt = try #require(badge.range(of: "WizardOwl(height:"))
        let pillAt = try #require(badge.range(of: "Text(Self.name)"))
        #expect(owlAt.lowerBound < pillAt.lowerBound)
        #expect(badge.contains(".zIndex(1)"), "the owl stands in front of the pill")
        #expect(badge.contains("Capsule()"))
    }

    @Test("the top row is history, the owl, then new chat; new chat keeps its slot on an empty chat")
    func topRow() throws {
        let ask = try uiSource("AssistantView.swift")
        let header = try section(ask, from: "private var header: some View", to: "private static let cornerSize")
        let history = try #require(header.range(of: "\"clock.arrow.circlepath\""))
        let badge = try #require(header.range(of: "WizardBadge("))
        let newChat = try #require(header.range(of: "\"square.and.pencil\""))
        #expect(history.lowerBound < badge.lowerBound && badge.lowerBound < newChat.lowerBound)
        #expect(header.contains("Color.clear.frame(width: Self.cornerSize, height: Self.cornerSize)"))
        #expect(ask.contains(".safeAreaInset(edge: .top, spacing: 0) { header }"))
        // The owl hovers only where the shape cluster did: on an empty chat,
        // never while typing, never under Reduce Motion.
        #expect(header.contains("WizardBadge(hovers: conversation.isFresh && !composerFocused && !reduceMotion)"))
    }

    @Test("the old title and the shape cluster are gone; the greeting stays")
    func redundantCopyGone() throws {
        let ask = try uiSource("AssistantView.swift")
        #expect(!ask.contains("\"Ask about classes\""))
        #expect(!ask.contains("SmoothFormShapes("))
        #expect(ask.contains("AssistantPresentation.greeting(index: greetingIndex"))
    }

    @Test("init only gained nothing: the tab's arguments still exist, all defaulted")
    func initCompatible() throws {
        let ask = try uiSource("AssistantView.swift")
        let initBody = try section(ask, from: "    init(\n", to: ") {")
        for parameter in ["courseCodes: [String] = []", "contextDocument: String = \"\"",
                          "knowledge: CourseKnowledgeBase = .empty", "work: [WorkItem] = []",
                          "userName: String = \"\"", "canvasHost: String? = nil",
                          "allowBackend: Bool = true", "preferScripted: Bool = false",
                          "savesHistory: Bool = false", "embeddedInTab: Bool = false",
                          "onFreshChange: ((Bool) -> Void)? = nil"] {
            #expect(initBody.contains(parameter), "\(parameter)")
        }
    }

    // MARK: The keyboard

    @Test("a tap anywhere above the composer ends editing; the composer is outside it")
    func tapDismisses() throws {
        let ask = try uiSource("AssistantView.swift")
        let body = try section(ask, from: "    var body: some View {", to: "/// New chat (only once")
        let dismiss = try #require(body.range(of: ".modifier(ComposerKeyboardDismissal(focus: $composerFocused))"))
        let composer = try #require(body.range(of: ".safeAreaInset(edge: .bottom) { composer }"))
        #expect(dismiss.lowerBound < composer.lowerBound,
                "applied before the composer's inset, so the composer is not inside it")
        let header = try section(ask, from: "private var header: some View", to: "private static let cornerSize")
        #expect(header.contains(".modifier(ComposerKeyboardDismissal(focus: $composerFocused))"),
                "a tap on the header's empty space closes the keyboard too")
        // The composer itself never carries it.
        let composerView = try section(ask, from: "private var composer: some View", to: "private var composerTrailingInset")
        #expect(!composerView.contains("ComposerKeyboardDismissal"))
    }

    @Test("the dismissal only ever clears the focus, adds to the touched view, and is iOS only")
    func dismissalDoesNothingElse() throws {
        let ask = try uiSource("AssistantView.swift")
        let modifier = try section(ask, from: "private struct ComposerKeyboardDismissal", to: "/// The history/new-chat toolbar")
        #expect(modifier.contains("simultaneousGesture(TapGesture().onEnded { focus.wrappedValue = false }"))
        // Every write to the focus writes false: the tap and the swipe.
        let writes = modifier.components(separatedBy: "focus.wrappedValue = ").dropFirst()
        #expect(writes.count == 2, "the tap and the swipe")
        for write in writes { #expect(write.hasPrefix("false"), "only false is ever written") }
        // Simultaneous, never exclusive: a scroll still scrolls and a source
        // chip still opens its source.
        #expect(!modifier.contains(".gesture("))
        #expect(!modifier.contains("onTapGesture"))
        for forbidden in ["ask(", ".send(", ".clear(", "openURL", "showsHistory", "draft"] {
            #expect(!modifier.contains(forbidden), "\(forbidden)")
        }
        #expect(modifier.contains("#if os(iOS)"))
        // The view never focuses the composer by itself (TabBarTests holds it
        // too): closing is the only thing these gestures may do.
        #expect(!ask.contains("composerFocused = true"))
    }

    @Test("dragging the chat down pulls the keyboard with it; the empty screen takes a swipe down")
    func dragDismisses() throws {
        let ask = try uiSource("AssistantView.swift")
        let transcript = try section(ask, from: "private var transcript: some View", to: "private static let bottomAnchor")
        #expect(transcript.contains(".scrollDismissesKeyboard(.interactively)"))
        #expect(ask.contains(".modifier(ComposerKeyboardDismissal(focus: $composerFocused, tap: false, swipeDown: true))"))
    }

    @Test("a swipe closes the keyboard when it goes mostly down far enough; up, sideways or short does not")
    func swipeRule() {
        #expect(AssistantKeyboard.swipeDismisses(translation: CGSize(width: 0, height: 40)))
        #expect(AssistantKeyboard.swipeDismisses(translation: CGSize(width: 10, height: AssistantKeyboard.swipeDistance)))
        #expect(AssistantKeyboard.swipeDismisses(translation: CGSize(width: -20, height: 120)))
        #expect(!AssistantKeyboard.swipeDismisses(translation: CGSize(width: 0, height: -60)))
        #expect(!AssistantKeyboard.swipeDismisses(translation: CGSize(width: 80, height: 40)))
        #expect(!AssistantKeyboard.swipeDismisses(translation: CGSize(width: 30, height: 30)))
        #expect(!AssistantKeyboard.swipeDismisses(translation: CGSize(width: 0, height: AssistantKeyboard.swipeDistance - 1)))
    }
}
