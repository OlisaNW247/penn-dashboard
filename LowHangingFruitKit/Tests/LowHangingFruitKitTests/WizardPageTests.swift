import Foundation
import CoreGraphics
import Testing
@testable import LowHangingFruitUI

/// The ask page as "wizard" (2026-12-08): a pixel mascot on its name pill at
/// the top (wiz the owl, prof the yak or sage the frog, the student's pick),
/// emoji on the example text, and a way to close the keyboard (Marco: "you
/// can't click off the AI once you start typing"). The mascots are data, so
/// their grids are tested directly; layout, the menu and gestures are not run
/// by the package runner, so their wiring is pinned by what the source says,
/// as `TabBarTests` does.
@Suite("Wizard page: the mascots, the picker, the emoji and the keyboard")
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

    private static let wiz = MascotArt.wiz.rows.map(Array.init)

    private static func grid(_ m: WizardMascot) -> [[Character]] { m.art.rows.map(Array.init) }

    /// The first row a key appears in.
    private static func firstRow(_ rows: [[Character]], _ key: Character) -> Int? {
        rows.firstIndex { $0.contains(key) }
    }

    // MARK: Every mascot's grid

    @Test("each mascot is 32 rows of 32 pixels, every row the same width", arguments: WizardMascot.allCases)
    func gridShape(_ m: WizardMascot) {
        // 32, up from the first owl's 24 (Marco, 2026-12-08: "slightly higher pixels").
        #expect(MascotArt.width == 32 && MascotArt.height == 32)
        #expect(m.art.rows.count == MascotArt.height)
        for (i, row) in m.art.rows.enumerated() {
            #expect(row.count == MascotArt.width, "\(m) row \(i) is \(row.count) wide")
        }
    }

    @Test("every character is transparent or a palette key, and every palette key is drawn", arguments: WizardMascot.allCases)
    func paletteKeys(_ m: WizardMascot) {
        let used = Set(m.art.rows.joined())
        for ch in used where ch != "." {
            #expect(m.art.palette[ch] != nil, "\(m): unknown key \(ch)")
        }
        for key in m.art.palette.keys {
            #expect(used.contains(key), "\(m): palette key \(key) is never drawn")
        }
        #expect(m.art.palette["."] == nil, "transparent must not have a colour")
        #expect(m.art.palette["O"] != nil, "an outline, so it holds its edge on white paper")
    }

    @Test("the runs redraw the grid exactly, each cell once, and merge every same-coloured neighbour", arguments: WizardMascot.allCases)
    func runs(_ m: WizardMascot) {
        var grid = Array(repeating: Array(repeating: Character("."), count: MascotArt.width), count: MascotArt.height)
        for run in m.art.runs {
            #expect(run.length >= 1 && run.key != ".")
            for c in run.column..<(run.column + run.length) {
                #expect(grid[run.row][c] == ".", "\(m): cell \(run.row),\(c) drawn twice")
                grid[run.row][c] = run.key
            }
        }
        #expect(grid.map { String($0) } == m.art.rows)
        for (a, b) in zip(m.art.runs, m.art.runs.dropFirst()) where a.row == b.row && a.column + a.length == b.column {
            #expect(a.key != b.key, "\(m) row \(a.row): two touching runs of \(a.key)")
        }
    }

    @Test("all three stand the same size: each fills the grid from top to bottom", arguments: WizardMascot.allCases)
    func sameSize(_ m: WizardMascot) {
        let rows = Self.grid(m)
        #expect(rows.first?.contains { $0 != "." } == true, "\(m) reaches the top row")
        #expect(rows.last?.contains { $0 != "." } == true, "\(m) reaches the bottom row")
        let widest = rows.map { r in (r.lastIndex { $0 != "." } ?? 0) - (r.firstIndex { $0 != "." } ?? 0) + 1 }.max() ?? 0
        #expect(widest >= 30, "\(m) is \(widest) wide at its widest")
    }

    // MARK: wiz, the owl

    @Test("wiz: below the hat the silhouette is symmetric, and above the chest the halves differ only in the light")
    func wizSymmetric() throws {
        // Lit from the upper left: across the middle a tone may face another
        // tone of the same thing (lit orange against shaded orange, lit strap
        // against strap, a glint against the glass, rim or pupil it sits on),
        // and nothing else may differ. The hat leans right on purpose, and
        // below the chest the book and the wing holding it are on one side
        // (`wizBook`), so only the outline must mirror there.
        let families: [Set<Character>] = [
            ["h", "o", "s", "d"], ["G", "g"], ["m", "n", "w"],
            ["L", "l", "q", "w"], ["p", "w"], ["y", "Y"],
        ]
        let brim = try #require(Self.wiz.lastIndex { $0.contains("J") })
        let chest = try #require(Self.firstRow(Self.wiz, "c"))
        #expect(brim < chest)
        for i in (brim + 1)..<Self.wiz.count {
            let cells = Self.wiz[i]
            for c in cells.indices {
                let a = cells[c], b = cells[cells.count - 1 - c]
                #expect((a == ".") == (b == "."), "row \(i) col \(c): silhouette not mirrored")
                if i < chest && a != b {
                    #expect(families.contains { $0.contains(a) && $0.contains(b) },
                            "row \(i) col \(c): \(a) against \(b)")
                }
            }
        }
    }

    @Test("wiz: an orange owl, the orange tones the most drawn inside the outline")
    func wizOrange() throws {
        var counts: [Character: Int] = [:]
        for ch in MascotArt.wiz.rows.joined() where ch != "." && ch != "O" { counts[ch, default: 0] += 1 }
        let orange = ["h", "o", "s", "d"].reduce(0) { $0 + counts[Character($1), default: 0] }
        for (key, n) in counts where !"hosd".contains(key) {
            #expect(orange > n, "orange \(orange) against \(key) \(n)")
        }
        let hex = try #require(MascotArt.wiz.palette["o"])
        let r = Int((hex >> 16) & 0xFF), g = Int((hex >> 8) & 0xFF), b = Int(hex & 0xFF)
        #expect(r > g && g > b && r - b > 150, "\(String(hex, radix: 16)) is not orange")
    }

    @Test("wiz wears a wizard hat: a cone with a star and a gold band over a brim wider than its head")
    func wizHat() throws {
        let hatKeys: Set<Character> = ["K", "H", "J"]
        let brim = try #require(Self.wiz.lastIndex { $0.contains("J") })
        // The hat is all above the face, and starts in the top row.
        for (r, row) in Self.wiz.enumerated() where row.contains(where: { hatKeys.contains($0) }) {
            #expect(r <= brim, "hat colour on row \(r)")
        }
        #expect(Self.wiz[0].contains("O"))
        // A gold band and a star on the cone.
        let band = try #require(Self.wiz.firstIndex { $0.filter { $0 == "y" }.count >= 6 })
        #expect(band < brim)
        #expect(Self.wiz[..<band].joined().filter { $0 == "y" }.count >= 3, "a star on the cone")
        // The brim reaches past the head on both sides.
        let span: ([Character]) -> Int = { r in (r.lastIndex { $0 != "." } ?? 0) - (r.firstIndex { $0 != "." } ?? 0) }
        let head = Self.wiz[(brim + 1)...(brim + 3)].map(span).max() ?? 0
        #expect(span(Self.wiz[brim]) > head)
    }

    @Test("wiz keeps its goggles: glass, a pupil with a catchlight and a steel rim each side, and a strap to each edge")
    func wizGoggles() {
        for half in [0..<16, 16..<32] {
            var lens = 0, rim = 0
            var pupil: [(row: Int, col: Int)] = []
            for (r, cells) in Self.wiz.enumerated() {
                for c in half {
                    switch cells[c] {
                    case "L", "l", "q": lens += 1
                    case "p": pupil.append((r, c))
                    case "m", "n": rim += 1
                    default: break
                    }
                }
            }
            #expect(lens >= 16, "glass in \(half)")
            #expect(rim >= 14, "a steel rim in \(half)")
            // A 2x2 pupil whose top-left cell is the catchlight: three dark
            // cells, and white where the fourth would be.
            #expect(pupil.count == 3, "three dark pupil cells in \(half)")
            if let top = pupil.map(\.row).min(), let left = pupil.map(\.col).min() {
                #expect(pupil.allSatisfy { $0.row <= top + 1 && $0.col <= left + 1 }, "one 2x2 pupil in \(half)")
                #expect(Self.wiz[top][left] == "w", "a catchlight in the pupil in \(half)")
            }
            // Light caught on the glass itself, beside the rim.
            #expect(Self.wiz.contains { cells in half.contains { $0 + 1 < cells.count && cells[$0] == "w" && cells[$0 + 1] == "q" } },
                    "a glint streak on the glass in \(half)")
        }
        let strap: Set<Character> = ["g", "G"]
        let strapRows = Self.wiz.indices.filter { Self.wiz[$0].contains { strap.contains($0) } }
        #expect(strapRows.count >= 2)
        for r in strapRows {
            let cells = Self.wiz[r]
            #expect(cells[1] == "O" && (2...4).allSatisfy { strap.contains(cells[$0]) } && cells[5] == "O",
                    "left strap, row \(r)")
            #expect(cells[30] == "O" && (27...29).allSatisfy { strap.contains(cells[$0]) } && cells[26] == "O",
                    "right strap, row \(r)")
        }
    }

    @Test("wiz holds a book under one wing: a grape cover with a gold star over a page edge")
    func wizBook() throws {
        // Marco, 2026-12-08: "have it with a book in one of its hands".
        let bookKeys: Set<Character> = ["B", "b", "e", "z"]
        var cells: [(row: Int, col: Int)] = []
        for (r, row) in Self.wiz.enumerated() {
            for (c, ch) in row.enumerated() where bookKeys.contains(ch) { cells.append((r, c)) }
        }
        #expect(MascotArt.wiz.rows.joined().filter { $0 == "B" }.count >= 12, "a cover big enough to read as one")
        // On one side, below the face: the owl's left wing, the viewer's right.
        let chest = try #require(Self.firstRow(Self.wiz, "c"))
        #expect(cells.allSatisfy { $0.col >= MascotArt.width / 2 && $0.row > chest })
        let star = cells.filter { Self.wiz[$0.row][$0.col] == "z" }
        #expect(star.count >= 3)
        let pageRow = try #require(Self.firstRow(Self.wiz, "e"))
        #expect(cells.allSatisfy { $0.row <= pageRow }, "the page edge is the book's lowest row")
        #expect(star.allSatisfy { $0.row < pageRow - 1 })
        #expect(Self.wiz[pageRow - 1].contains("b"), "the cover's shaded edge sits on the pages")
        // Held, not floating: on every row the book shows, the next cell
        // past it is outline and then the wing's dark edge folding over it.
        for r in Set(cells.map(\.row)) {
            let last = try #require(cells.filter { $0.row == r }.map(\.col).max())
            let row = Self.wiz[r]
            #expect(row[last + 1] == "O" && row[last + 2] == "d", "row \(r): the wing holds the book's edge")
        }
    }

    // MARK: prof, the yak

    @Test("prof: a white yak, its coat the most drawn colour, its silhouette symmetric")
    func profCoat() throws {
        let rows = Self.grid(.prof)
        var counts: [Character: Int] = [:]
        for ch in rows.joined() where ch != "." && ch != "O" { counts[ch, default: 0] += 1 }
        let top = try #require(counts.max { $0.value < $1.value })
        #expect(top.key == "W")
        let hex = try #require(MascotArt.prof.palette["W"])
        #expect([16, 8, 0].allSatisfy { (hex >> UInt32($0)) & 0xFF >= 0xE8 }, "the coat is white")
        for (i, cells) in rows.enumerated() {
            for c in cells.indices {
                #expect((cells[c] == ".") == (cells[cells.count - 1 - c] == "."), "row \(i) col \(c)")
            }
        }
        // The coat hangs to the ground: the bottom rows are fringe, more
        // outline-and-fur than one straight edge.
        let hem = rows[rows.count - 3]
        #expect(hem.filter { $0 == "O" }.count >= 6 && hem.filter { "VUW".contains($0) }.count >= 10)
    }

    @Test("prof: black horns curving up to tips in the top row, on both sides")
    func profHorns() throws {
        let rows = Self.grid(.prof)
        let hornRows = rows.indices.filter { rows[$0].contains("K") }
        let firstHorn = try #require(hornRows.first), lastHorn = try #require(hornRows.last)
        #expect(firstHorn <= 2 && lastHorn >= 6, "tall horns")
        #expect(rows[0].filter { $0 == "O" }.count == 2, "two tips")
        for r in hornRows {
            let left = rows[r][..<16].filter { $0 == "K" || $0 == "k" }.count
            let right = rows[r][16...].filter { $0 == "K" || $0 == "k" }.count
            #expect(left == right, "row \(r): the horns pair up")
        }
        let hex = try #require(MascotArt.prof.palette["K"])
        #expect(hex < 0x404040, "the horns are black")
    }

    @Test("prof is scholarly: round gold spectacles over each eye, a dark muzzle, an open book")
    func profScholar() throws {
        let rows = Self.grid(.prof)
        // Spectacles: gold rims around each eye.
        for half in [0..<16, 16..<32] {
            let eyes = rows.indices.flatMap { r in half.filter { rows[r][$0] == "p" }.map { (r, $0) } }
            #expect(eyes.count == 2, "an eye in \(half)")
            for (r, c) in eyes {
                #expect(rows[r][..<c].contains("z") && rows[r][(c + 1)...].contains("z"), "rims either side, row \(r)")
            }
        }
        #expect(rows.joined().filter { $0 == "z" }.count >= 20)
        // The muzzle: dark, with two nostrils, below the spectacles.
        let lastRim = try #require(rows.lastIndex { $0.contains("z") })
        let nose = try #require(Self.firstRow(rows, "N"))
        #expect(nose > lastRim)
        #expect(rows[nose].filter { $0 == "N" }.count == 2)
        // An open book: two pages either side of a spine, lines of text, the cover under them.
        let pages = rows.indices.filter { rows[$0].contains("e") }
        #expect(pages.count >= 4)
        #expect(rows.joined().filter { $0 == "E" }.count >= 8, "lines of text")
        let cover = try #require(Self.firstRow(rows, "R"))
        #expect(pages.allSatisfy { $0 < cover })
        for r in pages {
            let row = String(rows[r])
            #expect(row.contains("eOOe") || row.contains("EOOe") || row.contains("eOOE"), "row \(r): two pages meet at the spine")
        }
    }

    // MARK: sage, the frog

    @Test("sage: a green frog, symmetric, eyes closed, a sage leaf on its head and a lily pad under it")
    func sageFrog() throws {
        let rows = Self.grid(.sage)
        var counts: [Character: Int] = [:]
        for ch in rows.joined() where ch != "." && ch != "O" { counts[ch, default: 0] += 1 }
        let top = try #require(counts.max { $0.value < $1.value })
        #expect(top.key == "G")
        let hex = try #require(MascotArt.sage.palette["G"])
        let r = Int((hex >> 16) & 0xFF), g = Int((hex >> 8) & 0xFF), b = Int(hex & 0xFF)
        #expect(g > r + 60 && g > b + 60, "\(String(hex, radix: 16)) is not green")
        for (i, cells) in rows.enumerated() {
            for c in cells.indices {
                #expect((cells[c] == ".") == (cells[cells.count - 1 - c] == "."), "row \(i) col \(c)")
            }
        }
        // Serene: no pupil and no eye white anywhere; each eye is a closed arc.
        #expect(MascotArt.sage.palette["p"] == nil)
        let leaf = try #require(Self.firstRow(rows, "S"))
        #expect(leaf <= 1, "the leaf, under its outline, is the top of the drawing")
        let pad = try #require(Self.firstRow(rows, "P"))
        #expect(pad >= rows.count - 5, "the pad is at the bottom")
        #expect(rows.joined().filter { $0 == "r" }.count >= 6, "rosy cheeks and a lotus")
    }

    // MARK: The choice

    @Test("three mascots, wiz first and the default, named in lowercase")
    func lineup() {
        #expect(WizardMascot.allCases == [.wiz, .prof, .sage])
        #expect(WizardMascot.allCases.map(\.name) == ["wiz", "prof", "sage"])
        #expect(WizardMascot.default == .wiz)
        for m in WizardMascot.allCases {
            #expect(m.name == m.name.lowercased())
            #expect(m.emoji.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(m)'s emoji")
        }
        #expect(Set(WizardMascot.allCases.map(\.emoji)).count == 3)
    }

    @Test("the stored choice reads back, and anything unknown or missing is wiz")
    func storedChoice() {
        for m in WizardMascot.allCases { #expect(WizardMascot.stored(m.rawValue) == m) }
        #expect(WizardMascot.stored(nil) == .wiz)
        #expect(WizardMascot.stored("") == .wiz)
        #expect(WizardMascot.stored("owl") == .wiz)
        #expect(WizardMascot.stored("Prof") == .wiz, "case matters: the key is what this build wrote")
    }

    @Test("the choice is kept in the app's own preferences, never anywhere shared")
    func storage() throws {
        let ask = try uiSource("AssistantView.swift")
        #expect(ask.contains("@AppStorage(WizardMascot.storageKey, store: UserDefaults.lhf)"))
        #expect(WizardMascot.storageKey == "wizardMascotV1")
        let mascot = try uiSource("WizardMascot.swift")
        for forbidden in ["UserDefaults.standard", "NSUbiquitousKeyValueStore", "Keychain", "URLSession", "BackendServices"] {
            #expect(!mascot.contains(forbidden), "\(forbidden)")
        }
    }

    @Test("tapping the badge opens a menu of the three; a pick sets the mascot and closes it")
    func picker() throws {
        let mascot = try uiSource("WizardMascot.swift")
        let badge = try section(mascot, from: "struct WizardBadge: View", to: "struct WizardMascotPicker: View")
        #expect(badge.contains("Button { choosing = true }"))
        #expect(badge.contains(".popover(isPresented: $choosing"))
        #expect(badge.contains(".presentationCompactAdaptation(.popover)"), "a popover on the phone too, not a sheet")
        #expect(badge.contains("mascot = picked") && badge.contains("choosing = false"))
        let picker = try section(mascot, from: "struct WizardMascotPicker: View", to: "#if DEBUG")
        #expect(picker.contains("ForEach(WizardMascot.allCases)"))
        #expect(picker.contains("MascotSprite(art: option.art"))
        #expect(picker.contains("option == selection"))
    }

    // MARK: Drawing

    @Test("a pixel of the drawing is always a whole number of device pixels, and the mascot lands near the height asked for")
    func pixelSnap() {
        for scale in [1, 2, 3] as [CGFloat] {
            for h in stride(from: CGFloat(24), through: 96, by: 1) {
                let cell = MascotArt.cellSize(forHeight: h, scale: scale)
                let devicePixels = cell * scale
                #expect(abs(devicePixels - devicePixels.rounded()) < 1e-9, "\(h)pt at \(scale)x")
                #expect(devicePixels >= 1)
                // Rounding moves each pixel by at most half a device pixel,
                // so the whole drawing by at most half its height in device
                // pixels.
                #expect(abs(cell * CGFloat(MascotArt.height) - h) <= CGFloat(MascotArt.height) / 2 / scale + 1e-9,
                        "\(h)pt at \(scale)x")
            }
        }
        // The badge's own size: 7 device pixels a pixel at 3x, and on a 2x or
        // 3x phone about 30% over the first owl's 56pt (Marco, 2026-12-08:
        // "slightly larger like 30%").
        #expect(abs(MascotArt.cellSize(forHeight: WizardBadge.mascotHeight, scale: 3) * 3 - 7) < 1e-9)
        for scale in [2, 3] as [CGFloat] {
            let drawn = MascotArt.cellSize(forHeight: WizardBadge.mascotHeight, scale: scale) * CGFloat(MascotArt.height)
            #expect(drawn >= 56 * 1.25 && drawn <= 56 * 1.45, "\(drawn)pt at \(scale)x")
        }
        #expect(MascotArt.cellSize(forHeight: 1, scale: 3) == 1.0 / 3)
    }

    @Test("the idle bob moves by one whole pixel, and only up: a mascot standing on its tag never sinks into it")
    func bob() {
        var seen = Set<Int>()
        for i in 0..<640 {
            let v = MascotArt.bob(at: Double(i) * MascotArt.bobPeriod / 640)
            #expect([-1, 0].contains(v))
            seen.insert(v)
        }
        #expect(seen == [-1, 0])
        #expect(MascotArt.bob(at: 0) == 0)
    }

    @Test("the mascots are drawn from their grids on a Canvas, crisp, with no image asset and no timer")
    func drawnInCode() throws {
        // Code only: the file's comments quote the `Image("name")` trap.
        let code = try uiSource("WizardMascot.swift")
            .split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(code.contains("Canvas {"))
        #expect(code.contains("FillStyle(antialiased: false)"))
        #expect(code.contains("TimelineView(.animation"))
        #expect(!code.contains("Image(\""))
        #expect(!code.contains("Timer."))
    }

    // MARK: The header

    @Test("the tag shows the chosen mascot's name, and the mascot stands on it")
    func name() throws {
        let mascot = try uiSource("WizardMascot.swift")
        let badge = try section(mascot, from: "struct WizardBadge: View", to: "struct WizardMascotPicker: View")
        let spriteAt = try #require(badge.range(of: "MascotSprite(art: mascot.art, height: Self.mascotHeight"))
        let pillAt = try #require(badge.range(of: "Text(mascot.name)"))
        #expect(spriteAt.lowerBound < pillAt.lowerBound)
        #expect(badge.contains("VStack(spacing: 0)"), "the mascot stands on top of its tag, not in it")
        #expect(!badge.contains("spacing: -"))
        #expect(badge.contains("Capsule()"))
        #expect(badge.contains(".accessibilityLabel(mascot.name)"))
    }

    @Test("the top row is new chat, the mascot, then history as three lines in the tabs' shared top-right spot")
    func topRow() throws {
        let ask = try uiSource("AssistantView.swift")
        let header = try section(ask, from: "private var header: some View", to: "/// The stored mascot as a binding")
        let newChat = try #require(header.range(of: "cornerButton(\"square.and.pencil\""))
        let spacer = try #require(header.range(of: "Spacer(minLength: 0)"))
        let history = try #require(header.range(of: "cornerButton(\"line.3.horizontal\", label: \"Chat history\""))
        #expect(newChat.lowerBound < spacer.lowerBound && spacer.lowerBound < history.lowerBound,
                "new chat on the left, history on the right")
        // Marco, 2026-12-08: three lines, not the rewind clock, here and in a pushed screen's toolbar.
        #expect(!ask.contains("clock.arrow.circlepath"))
        // New chat only once there is a chat.
        let fresh = try #require(header.range(of: "if !conversation.isFresh {"))
        #expect(fresh.lowerBound < newChat.lowerBound)
        // The wizard's top-right spot: 52pt, 18pt down, 36pt in.
        #expect(header.contains(".padding(.horizontal, Self.topRightInset)"))
        #expect(header.contains(".padding(.top, Self.cornerTop)"))
        // Its own 36pt since 2026-12-11: the dashboard's header no longer
        // shares the spot (three 42pt buttons flush with the control row).
        #expect(ask.contains("private static let topRightInset: CGFloat = 36"))
        #expect(ask.contains("private static let cornerTop: CGFloat = 18"))
        #expect(ask.contains("private static let cornerSize: CGFloat = 52"))
        // Drawn like the dashboard's header button: a squircle, an 18% wash, no outline.
        let button = try section(ask, from: "private func cornerButton(", to: "    // MARK: Greeting")
        #expect(ask.contains("RoundedRectangle(cornerRadius: cornerSize * 0.32, style: .continuous)"))
        #expect(button.contains(".opacity(0.18)"))
        #expect(!button.contains(".stroke("))
        #expect(!button.contains("Circle()"))
        // The badge has its own layer, so the buttons never move it.
        #expect(header.contains("ZStack(alignment: .top)"))
        #expect(ask.contains(".safeAreaInset(edge: .top, spacing: 0) { header }"))
        // The mascot hovers only where the shape cluster did: on an empty
        // chat, never while typing, never under Reduce Motion.
        #expect(header.contains("WizardBadge(mascot: mascot, hovers: conversation.isFresh && !composerFocused && !reduceMotion)"))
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

    // MARK: The emoji

    @Test("each greeting ends in one emoji, the first the mascot's own; the placeholder has none")
    func emoji() {
        func endsInEmoji(_ s: String) -> Bool {
            guard let last = s.split(separator: " ").last else { return false }
            return last.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.properties.isEmoji && $0.value > 0x2000 }
        }
        // Plain since 2026-12-09: Marco asked for the placeholder's 📅 to go.
        #expect(AssistantFlourish.placeholder == "What’s due this week?")
        #expect(!endsInEmoji(AssistantFlourish.placeholder))
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        for m in WizardMascot.allCases {
            for i in 0..<3 {
                let plain = AssistantPresentation.greeting(index: i, date: date)
                let shown = AssistantFlourish.greeting(plain, index: i, mascot: m)
                #expect(shown.hasPrefix(plain + " "), "the greeting's words are untouched")
                #expect(endsInEmoji(shown), "\(shown)")
            }
            #expect(AssistantFlourish.greeting("Ask about classes", index: 0, mascot: m) == "Ask about classes \(m.emoji)")
        }
    }

    @Test("the emoji are display only: the placeholder and greeting come from the helper, and nothing sent passes through it")
    func emojiNeverSent() throws {
        let ask = try uiSource("AssistantView.swift")
        #expect(ask.contains("TextField(AssistantFlourish.placeholder, text: $draft"))
        #expect(ask.contains("AssistantFlourish.greeting("))
        let send = try section(ask, from: "    private func ask(_ prompt: String) {", to: "private struct PulseModifier")
        #expect(!send.contains("AssistantFlourish"))
        #expect(!send.contains("emoji"))
        #expect(send.contains("conversation.send(\n                trimmed,"), "the question is exactly what was typed")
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
