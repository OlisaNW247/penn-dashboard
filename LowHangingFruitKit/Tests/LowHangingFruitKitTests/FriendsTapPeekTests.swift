import Testing
import Foundation
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

private func src(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

@Suite("Friends tap peek")
struct FriendsTapPeekTests {
    private func tap(_ from: String, _ seconds: Double) -> FriendsBoop {
        FriendsBoop(from: from, emoji: "👋", at: Date(timeIntervalSince1970: seconds))
    }

    @Test("the newest unannounced tap plays")
    func newest() {
        let a = tap("a", 100), b = tap("b", 200)
        #expect(FriendsTapArrival.next(pending: [a, b], announced: [])?.from == "b")
        #expect(FriendsTapArrival.next(pending: [a, b], announced: [FriendsTapArrival.id(of: b)])?.from == "a")
    }

    @Test("nothing plays when every pending tap was announced, or none are pending")
    func none() {
        let a = tap("a", 100)
        #expect(FriendsTapArrival.next(pending: [a], announced: [FriendsTapArrival.id(of: a)]) == nil)
        #expect(FriendsTapArrival.next(pending: [], announced: []) == nil)
    }

    @Test("the same friend tapping again later is a new arrival")
    func again() {
        let first = tap("a", 100), second = tap("a", 500)
        #expect(FriendsTapArrival.id(of: first) != FriendsTapArrival.id(of: second))
        #expect(FriendsTapArrival.next(pending: [second], announced: [FriendsTapArrival.id(of: first)]) != nil)
    }

    @Test("remembered ids are bounded and keep the newest")
    func bounded() {
        let old = (0..<250).map { "id\($0)" }
        let out = FriendsTapArrival.remembered(old, adding: ["new"])
        #expect(out.count == FriendsTapArrival.announcedCap)
        #expect(out.last == "new")
        #expect(!out.contains("id0"))
        #expect(FriendsTapArrival.remembered(["a", "b"], adding: ["a"]) == ["b", "a"])
    }

    @Test("the timing constants match the chosen mock")
    func timing() {
        typealias T = FriendsTapPeekTiming
        #expect(T.slideIn == 0.45 && T.waveDuration == 0.35 && T.waveCount == 3)
        #expect(T.waveAngle == 28 && T.tilt == -8)
        #expect(T.slideOutStart == 1.45 && T.slideOut == 0.35 && T.barAt == 1.55)
        #expect(T.leanPoints == 5 && T.avatarSize == 56 && T.heightFraction == 0.36)
        // The waves finish exactly as the pair starts to leave.
        #expect(abs(T.waveStart + Double(T.waveCount) * T.waveDuration - T.slideOutStart) < 0.06)
    }

    @Test("the overlay takes no touches, hides from accessibility and has a Reduce Motion branch")
    func sourceScans() throws {
        let peek = try src("FriendsTapPeek.swift")
        #expect(peek.contains(".allowsHitTesting(false)"))
        #expect(peek.contains(".accessibilityHidden(true)"))
        #expect(peek.contains("accessibilityReduceMotion") && peek.contains("!reduceMotion"))
        #expect(!peek.contains("\"boop") && !peek.contains(" boop"))
        let overlayLine = peek.components(separatedBy: "\n").first { $0.contains("FriendsTapPeek(play:") } ?? ""
        #expect(!overlayLine.isEmpty)
        let gate = try #require(peek.range(of: "if state.friendsAvailable, let play = playing"))
        let use = try #require(peek.range(of: "FriendsTapPeek(play: play"))
        #expect(gate.lowerBound < use.lowerBound)
        let content = try src("ContentView.swift")
        #expect(content.contains(".modifier(FriendsTapPeekLayer())"))
        #expect(content.contains("state.friendsTapBarMayShow(boop)"))
    }
}
