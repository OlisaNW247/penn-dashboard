import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// Olisa, 2026-12-11: degree mode's type follows the Alarm page (soft sans for
// values and codes, Space Mono for small labels), and a class code's colour
// means its Penn Course Review difficulty.

private func uiSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

@Suite("Degree difficulty bands")
struct DegreeDifficultyBandTests {
    @Test("every boundary of the four bands")
    func boundaries() {
        let cases: [(Double?, DegreeDifficultyBand)] = [
            (nil, .unknown), (0, .easy), (1.99, .easy), (2.0, .moderate), (2.74, .moderate),
            (2.75, .hard), (3.24, .hard), (3.25, .veryHard), (4, .veryHard), (.nan, .unknown),
        ]
        for (value, band) in cases {
            #expect(DegreeDifficultyBand.band(for: value) == band, "\(String(describing: value))")
        }
    }

    @Test("the key's words, in order")
    func keyWords() {
        #expect(DegreeDifficultyBand.keyOrder.map(\.word) == ["easy", "moderate", "hard", "very hard"])
    }
}

@Suite("Degree type and colour")
struct DegreeTypeStyleTests {
    private let schedule = ["DegreeTermBlock.swift", "DegreeProposalPage.swift", "DegreeSemesterSheet.swift"]

    @Test("the helpers copy the Alarm page's own calls, and the Alarm page still makes them")
    func helpersMatchTheAlarmPage() throws {
        let alarm = try uiSource("SweeperView.swift")
        #expect(alarm.contains(".lhfSans(15, weight: included ? .semibold : .medium)"))
        #expect(alarm.contains(".lhfMono(10, weight: .semibold)"))
        #expect(alarm.contains(".tracking(0.8)"))
        #expect(alarm.contains(".lhfMono(11)"))
        let style = try uiSource("DegreeTypeStyle.swift")
        #expect(style.contains(".lhfSans(size, weight: .semibold)"))
        #expect(style.contains("font(.lhfMono(size, weight: .semibold)).tracking(0.8)"))
        #expect(style.contains("font(.lhfMono(size))"))
    }

    @Test("schedule views draw class codes and term names in the soft sans, never mono")
    func codesAreNotMono() throws {
        for name in schedule + ["DegreePlanView.swift"] {
            let source = try uiSource(name)
            #expect(!source.contains("courseAccentInk"), "\(name) still colours a code by class")
        }
        let block = try uiSource("DegreeTermBlock.swift")
        #expect(!block.contains("lhfMono"))
        #expect(block.contains(".font(.degreeCode(15, planned: planned))"))
        #expect(block.contains(".font(.lhfSerif(26))"))
        let sheet = try uiSource("DegreeSemesterSheet.swift")
        #expect(sheet.contains(".font(.degreeCode(15))"))
        #expect(!sheet.contains(".lhfMono(13)"))
        let add = try uiSource("DegreePlanView.swift")
        #expect(add.contains(".font(.degreeCode(15))"))
    }

    @Test("small captions and tags use the label helpers")
    func captionsAreLabels() throws {
        let block = try uiSource("DegreeTermBlock.swift")
        #expect(block.contains(".degreeLabel(10)"))
        #expect(block.contains(".degreeCaption(10)"))
        let proposal = try uiSource("DegreeProposalPage.swift")
        #expect(proposal.contains(".degreeLabel(11)"))
        #expect(!proposal.contains("lhfMono"))
    }

    @Test("the band ink uses only Ink tokens and the muted ink, four distinct")
    func bandInk() throws {
        let style = try uiSource("DegreeTypeStyle.swift")
        let mapping = style.components(separatedBy: "var ink: Color").dropFirst().first?
            .components(separatedBy: "extension AppState").first ?? ""
        let tokens = mapping.components(separatedBy: "Color.").dropFirst()
            .map { String($0.prefix { $0.isLetter }) }
        #expect(tokens == ["smoothMuted", "smoothTealInk", "smoothLemonInk", "smoothMarigoldInk", "smoothTomatoInk"])
        #expect(Set(tokens).count == 5)
        // The three schedule files keep the "no lemon" rule: the mapping lives here.
        #expect(!mapping.contains("Cobalt") && !mapping.contains("Grape"))
    }

    @Test("no colour key is drawn, and colour has a plain fallback")
    func keyAndFallback() throws {
        let block = try uiSource("DegreeTermBlock.swift")
        // 2026-12-12: the owner had the key removed; the colours stay.
        #expect(!block.contains("DegreeDifficultyKey"))
        // 2026-12-12: "cu" and "difficulty" head their columns once; no row repeats them.
        #expect(block.contains("columnHeads"))
        #expect(block.components(separatedBy: "Text(\"difficulty\")").count == 2)
        #expect(block.contains(".frame(width: Self.difficultyColumn, alignment: .trailing)"))
        #expect(block.contains("showsDifficulty ? DegreeDifficultyBand.band(for: row.difficulty).ink : Color.smoothInk"))
        let style = try uiSource("DegreeTypeStyle.swift")
        #expect(style.contains(": Color.smoothInk"))
        #expect(!style.contains("DegreeDifficultyKey"))
    }

    @Test("VoiceOver hears the band word with the number")
    func voiceOver() throws {
        let block = try uiSource("DegreeTermBlock.swift")
        #expect(block.contains("difficulty \\(CourseReviewText.oneDecimal($0)), \\(DegreeDifficultyBand.band(for: $0).word)"))
    }
}
