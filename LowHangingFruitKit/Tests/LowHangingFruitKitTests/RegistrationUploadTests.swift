import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

private func registrationSource(_ relative: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("Sources/\(relative)"), encoding: .utf8)
}

private func ref(_ code: String, _ ref: String) -> RegisteredSectionRef {
    RegisteredSectionRef(code: code, ref: ref)
}

@Suite("Registration: the history script and its decoder")
struct RegistrationScriptTests {
    @Test("the script returns sections, reads fields 0 and 1 of a row and never the proof")
    func script() {
        let script = PathScripts.history
        #expect(script.contains("sections: sectionsOf(record.getProperty(\"reg\"))"))
        #expect(script.contains("/^[0-9A-Za-z]{1,12}$/"))
        #expect(script.contains("parts[0]"))
        #expect(script.contains("parts[1]"))
        // No other field of a row is indexed: not the letters, not the credit,
        // never the proof string (index 6).
        for index in 2...6 { #expect(!script.contains("parts[\(index)]")) }
        #expect(!script.contains("[6]"))
        #expect(script.contains("list.length >= 40"))
    }

    @Test("sections decode; a missing key is empty; junk entries are skipped")
    func decode() {
        let json = """
        {"completed":{},"registered":{"202710":["CIS 2400"]},
         "sections":{"202710":[{"code":"CIS 2400","ref":"12345"},{"code":"CIS 2400"},
         {"code":"","ref":"1"},{"code":"X","ref":"bad ref!"},5,{"code":"MATH 1410","ref":"A1"}],
         "bad":[{"code":"CIS 1200","ref":"1"}],"202720":"nope"}}
        """
        let found = PathBridgeDecoder.history(json)
        #expect(found?.sections == ["202710": [ref("CIS 2400", "12345"), ref("MATH 1410", "A1")]])
        #expect(found?.registered == ["202710": ["CIS 2400"]])
    }

    @Test("an old history answer with no sections decodes as before")
    func old() {
        let found = PathBridgeDecoder.history("{\"completed\":{\"202430\":[\"AAAA 1010\"]},\"registered\":{}}")
        #expect(found?.sections.isEmpty == true)
        #expect(found?.completed == ["202430": ["AAAA 1010"]])
        #expect(PathBridgeDecoder.history("{}") == PathHistory())
    }

    @Test("sections are not part of the timeline or the stored snapshot")
    func notStored() throws {
        let history = PathHistory(registered: ["202710": ["CIS 2400"]], sections: ["202710": [ref("CIS 2400", "1")]])
        #expect(history.timeline() == ["202710": ["CIS 2400"]])
        let snapshot = try String(
            contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Sources/LowHangingFruitKit/Degree/DegreeAuditStore.swift"),
            encoding: .utf8)
        #expect(!snapshot.contains("RegisteredSectionRef"))
    }
}

@Suite("Registration: the payload")
struct RegistrationPayloadTests {
    // 2026-12-20: Fall 2026 is the current term (202630).
    let now = Date(timeIntervalSince1970: 1_797_724_800)
    let calendar = Calendar(identifier: .gregorian)

    @Test("past terms are dropped, the current and future ones kept")
    func past() {
        let out = RegistrationUpload.payload(
            sections: ["202510": [ref("A 1", "1")].map { _ in ref("CIS 1200", "1") },
                       "202620": [ref("CIS 1200", "2")], "202630": [ref("CIS 1200", "3")],
                       "202710": [ref("CIS 1200", "4")]],
            now: now, calendar: calendar)
        #expect(Set(out.keys) == ["202630", "202710"])
    }

    @Test("at most four terms, the nearest, and forty rows each")
    func caps() {
        var sections: [String: [RegisteredSectionRef]] = [:]
        for term in ["202630", "202710", "202720", "202730", "202810", "202820"] {
            sections[term] = (0..<60).map { ref("CIS \(1000 + $0)", String($0)) }
        }
        let out = RegistrationUpload.payload(sections: sections, now: now, calendar: calendar)
        #expect(Set(out.keys) == ["202630", "202710", "202720", "202730"])
        #expect(out.values.allSatisfy { $0.count == 40 })
    }

    @Test("order and bytes are stable under shuffling and duplicates")
    func stable() {
        let rows = [ref("CIS 2400", "2"), ref("CIS 1200", "9"), ref("CIS 2400", "1"), ref("ACCT 1010", "5")]
        let a = RegistrationUpload.payload(sections: ["202710": rows, "202630": rows], now: now, calendar: calendar)
        let b = RegistrationUpload.payload(
            sections: ["202630": rows.reversed() + [rows[0]], "202710": rows.shuffled()], now: now, calendar: calendar)
        #expect(a == b)
        #expect(RegistrationUpload.canonicalJSON(a) == RegistrationUpload.canonicalJSON(b))
        #expect(RegistrationUpload.fingerprint(a) == RegistrationUpload.fingerprint(b))
        #expect(a["202710"]?.first == ref("ACCT 1010", "5"))
        #expect(RegistrationUpload.fingerprint(a).count == 64)
        let changed = RegistrationUpload.payload(sections: ["202710": [ref("CIS 1200", "1")]], now: now, calendar: calendar)
        #expect(RegistrationUpload.fingerprint(changed) != RegistrationUpload.fingerprint(a))
    }

    @Test("nothing to send is empty")
    func empty() {
        #expect(RegistrationUpload.payload(sections: [:], now: now, calendar: calendar).isEmpty)
        #expect(RegistrationUpload.payload(sections: ["202510": [ref("CIS 1200", "1")]], now: now, calendar: calendar).isEmpty)
        #expect(RegistrationUpload.payload(sections: ["junk": [ref("CIS 1200", "1")]], now: now, calendar: calendar).isEmpty)
    }

    @Test("the gates are all required")
    func gates() {
        #expect(RegistrationUpload.gatesPass(flag: true, degreeAvailable: true, hasBackend: true, fixture: false))
        #expect(!RegistrationUpload.gatesPass(flag: false, degreeAvailable: true, hasBackend: true, fixture: false))
        #expect(!RegistrationUpload.gatesPass(flag: true, degreeAvailable: false, hasBackend: true, fixture: false))
        #expect(!RegistrationUpload.gatesPass(flag: true, degreeAvailable: true, hasBackend: false, fixture: false))
        #expect(!RegistrationUpload.gatesPass(flag: true, degreeAvailable: true, hasBackend: true, fixture: true))
    }

    @Test("the body has exactly action and terms, and each row exactly code and ref")
    func body() throws {
        let data = try BackendJSON.encoder().encode(RegistrationPutRequest(terms: ["202710": [ref("CIS 2400", "12345")]]))
        #expect(String(decoding: data, as: UTF8.self)
            == "{\"action\":\"put\",\"terms\":{\"202710\":[{\"code\":\"CIS 2400\",\"ref\":\"12345\"}]}}")
        let answer = try JSONDecoder().decode(RegistrationPutResponse.self, from: Data("{\"stored\":3}".utf8))
        #expect(answer == RegistrationPutResponse(stored: 3))
    }
}

final class RegistrationSendLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _sent: [[String: [RegisteredSectionRef]]] = []
    var fail = false
    var sent: [[String: [RegisteredSectionRef]]] { lock.withLock { _sent } }
    var transport: RegistrationTransport {
        RegistrationTransport(put: { [self] terms in
            if fail { throw BackendError.transport }
            lock.withLock { _sent.append(terms) }
            return RegistrationPutResponse(stored: terms.values.reduce(0) { $0 + $1.count })
        })
    }
}

@MainActor
@Suite("Registration: the pass", .serialized)
struct RegistrationPassTests {
    let now = Date(timeIntervalSince1970: 1_797_724_800)

    private func rig(backend: Bool = true, fixture: Bool = false) throws
        -> (state: AppState, log: RegistrationSendLog, defaults: UserDefaults, suite: String) {
        let suite = "RegistrationPassTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(fixture)
        state.registrationDefaults = defaults
        state.registrationBackendForTesting = backend
        let log = RegistrationSendLog()
        state.registrationTransportForTesting = log.transport
        return (state, log, defaults, suite)
    }

    private let sections = ["202710": [RegisteredSectionRef(code: "CIS 2400", ref: "12345")]]

    @Test("sends once, not again unchanged, again when changed, and again after a week")
    func cadence() async throws {
        let r = try rig()
        defer { r.defaults.removePersistentDomain(forName: r.suite) }
        #expect(r.state.degreeFeatureAvailable)
        await r.state.registrationUploadPass(sections: sections, now: now)
        await r.state.registrationUploadPass(sections: sections, now: now.addingTimeInterval(3600))
        #expect(r.log.sent.count == 1)
        #expect(r.log.sent.first == sections)
        var changed = sections
        changed["202710"]?.append(RegisteredSectionRef(code: "MATH 1410", ref: "777"))
        await r.state.registrationUploadPass(sections: changed, now: now.addingTimeInterval(7200))
        #expect(r.log.sent.count == 2)
        await r.state.registrationUploadPass(sections: changed, now: now.addingTimeInterval(7200 + 8 * 86400))
        #expect(r.log.sent.count == 3)
    }

    @Test("a failed send records nothing, so the next pass retries")
    func failure() async throws {
        let r = try rig()
        defer { r.defaults.removePersistentDomain(forName: r.suite) }
        #expect(r.state.degreeFeatureAvailable)
        r.log.fail = true
        await r.state.registrationUploadPass(sections: sections, now: now)
        #expect(r.defaults.string(forKey: AppState.registrationSentFingerprintKey) == nil)
        #expect(r.defaults.object(forKey: AppState.registrationSentAtKey) == nil)
        r.log.fail = false
        await r.state.registrationUploadPass(sections: sections, now: now)
        #expect(r.log.sent.count == 1)
        #expect(r.defaults.string(forKey: AppState.registrationSentFingerprintKey)
            == RegistrationUpload.fingerprint(sections))
    }

    @Test("nothing is sent with no backend, on fixture data, or with nothing to send")
    func gatesOff() async throws {
        let noBackend = try rig(backend: false)
        defer { noBackend.defaults.removePersistentDomain(forName: noBackend.suite) }
        await noBackend.state.registrationUploadPass(sections: sections, now: now)
        #expect(noBackend.log.sent.isEmpty)
        let fixture = try rig(fixture: true)
        defer { fixture.defaults.removePersistentDomain(forName: fixture.suite) }
        await fixture.state.registrationUploadPass(sections: sections, now: now)
        #expect(fixture.log.sent.isEmpty)
        let empty = try rig()
        defer { empty.defaults.removePersistentDomain(forName: empty.suite) }
        await empty.state.registrationUploadPass(sections: [:], now: now)
        #expect(empty.log.sent.isEmpty)
    }
}

@Suite("Registration: wiring")
struct RegistrationWiringTests {
    @Test("the background wake never mentions the registration upload")
    func background() throws {
        let text = try registrationSource("LowHangingFruitUI/BackgroundRefresh.swift")
        #expect(!text.contains("registrationUpload"))
        #expect(!text.contains("RegistrationUpload"))
        #expect(!text.contains("registrationSent"))
    }

    @Test("a disconnect clears both keys, and the history read kicks the pass off without awaiting it")
    func clearing() throws {
        let text = try registrationSource("LowHangingFruitUI/AppState+Degree.swift")
        let clear = try #require(text.range(of: "func clearDegreeData()"))
        let tail = String(text[clear.lowerBound...])
        #expect(tail.contains("registrationSentFingerprintKey"))
        #expect(tail.contains("registrationSentAtKey"))
        #expect(text.contains("Task { @MainActor [weak self] in"))
        #expect(!text.contains("await registrationUploadPass"))
        #expect(FeatureFlags.registrationUpload)
        let keys = [AppState.registrationSentFingerprintKey, AppState.registrationSentAtKey]
        #expect(keys == ["registrationSentFingerprintV1", "registrationSentAtV1"])
    }
}
