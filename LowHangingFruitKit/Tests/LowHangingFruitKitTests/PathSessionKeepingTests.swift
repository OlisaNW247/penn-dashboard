import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

private func uiSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

@Suite("Path@Penn session keeping: the rule")
struct PathSessionKeepingRuleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }

    private func act(
        obtained: TimeInterval? = nil, keep: TimeInterval? = nil, warm: TimeInterval? = nil,
        trust: Bool = true, auto: Bool = true, down: TimeInterval? = nil
    ) -> PathSessionKeeping.Action {
        PathSessionKeeping.action(
            now: now, tokenObtainedAt: obtained.map(ago), lastKeepAlive: keep.map(ago),
            lastWarmAttempt: warm.map(ago), duoTrustLive: trust, autoLoginUsable: auto,
            serviceDownUntil: down.map { now.addingTimeInterval($0) })
    }

    @Test("a service marked down means nothing, until its time passes")
    func down() {
        #expect(act(obtained: 100, down: 60) == .none)
        #expect(act(down: 60) == .none)
        #expect(act(obtained: 100, down: -1) == .keepAlive)
    }

    @Test("no token date: sign in only with trust, usable auto-login and spacing")
    func noToken() {
        #expect(act() == .signIn)
        #expect(act(trust: false) == .none)
        #expect(act(auto: false) == .none)
        #expect(act(warm: 29 * 60) == .none)
        #expect(act(warm: 30 * 60) == .signIn)
        #expect(act(obtained: 23 * 3600) == .signIn)
        #expect(act(obtained: 23 * 3600 - 1) == .renew)
        #expect(act(obtained: 23 * 3600 - 1, warm: 60) == .keepAlive)
    }

    @Test("an old token renews under trust, else keeps alive")
    func renew() {
        #expect(act(obtained: 20 * 3600) == .renew)
        #expect(act(obtained: 20 * 3600 - 1) == .keepAlive)
        #expect(act(obtained: 21 * 3600, trust: false) == .keepAlive)
        #expect(act(obtained: 21 * 3600, warm: 10 * 60) == .keepAlive)
        #expect(act(obtained: 21 * 3600, keep: 10 * 60, trust: false) == .none)
    }

    @Test("keepalive spacing boundary")
    func keepAlive() {
        #expect(act(obtained: 3600) == .keepAlive)
        #expect(act(obtained: 3600, keep: 30 * 60 - 1) == .none)
        #expect(act(obtained: 3600, keep: 30 * 60) == .keepAlive)
    }
}

@Suite("Path@Penn session keeping: scripts and wiring")
struct PathSessionKeepingWiringTests {
    private let scripts = [
        PathScripts.keepToken, PathScripts.restoreToken,
        PathScripts.forgetToken, PathScripts.keepAlive,
    ]

    @Test("the scripts say what they must")
    func pins() {
        for needle in ["max-age=82800", "path=/", "secure"] {
            #expect(PathScripts.keepToken.contains(needle))
        }
        #expect(PathScripts.restoreToken.contains("restoreToken"))
        #expect(PathScripts.forgetToken.contains("clearToken"))
        #expect(PathScripts.forgetToken.contains("samauthtoken=; expires="))
        #expect(PathScripts.keepAlive.contains("source: 'keepAlive'"))
        #expect(PathScripts.keepAlive.contains("await "))
    }

    @Test("no script returns the token")
    func neverReturnsToken() {
        for script in scripts {
            #expect(!script.contains("JSON.stringify(sam.auth.token"))
            #expect(!script.contains("return sam.auth.token;"))
            #expect(!script.contains("return sam.auth.token\n"))
            #expect(!script.contains("return token"))
        }
    }

    @Test("the portal forgets before the reload, clears on reset and sees a 5xx")
    func portal() throws {
        let text = try uiSource("PathPortal.swift")
        let forget = try #require(text.range(of: "PathScripts.forgetToken"))
        let load = try #require(text.range(of: "log(\"loading home\")"))
        #expect(forget.lowerBound < load.lowerBound)
        let reset = try #require(text.range(of: "    func reset() {"))
        #expect(text[reset.lowerBound...].prefix(2500).contains("deleteTokenCookies"))
        #expect(text.contains("\"samauthtoken\""))
        #expect(text.contains("decidePolicyFor navigationResponse"))
        #expect(text.contains("case serviceDown"))
        let conclude = try #require(text.range(of: "private func concludeAttempt"))
        let tail = String(text[conclude.lowerBound...].prefix(900))
        let down = try #require(tail.range(of: "result == .serviceDown"))
        let failed = try #require(tail.range(of: "onCredentialFailed"))
        #expect(down.lowerBound < failed.lowerBound)
    }

    @Test("only the foreground pass keeps the session")
    func callers() throws {
        #expect(try uiSource("ContentView.swift").contains("keepPathSessionIfDue"))
        #expect(!(try uiSource("BackgroundRefresh.swift").contains("keepPathSessionIfDue")))
    }
}
