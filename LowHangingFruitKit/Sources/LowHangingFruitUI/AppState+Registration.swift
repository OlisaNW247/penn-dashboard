import Foundation
import LowHangingFruitKit

// The registered sections, to the `registration` function (2026-12-20).
//
// After a degree history read succeeds, the phone sends the course code and the
// section reference of each row of the student's registration record, for the
// current term and the ones ahead (`RegistrationUpload.payload`). Nothing
// about it is shown, and every failure is silent: this is bookkeeping for the
// server, never something a student waits on or is told about. It is sent only
// when the registration changed or a week has passed, so an ordinary degree
// refresh makes no request. The call is foreground-only by construction: its
// only caller is the degree read, and `BackgroundRefresh.swift` never names it.

/// The call as a seam, so a pass can be driven without a network.
struct RegistrationTransport: Sendable {
    var put: @Sendable (_ terms: [String: [RegisteredSectionRef]]) async throws -> RegistrationPutResponse

    static func live(_ client: BackendClient) -> RegistrationTransport {
        RegistrationTransport(put: { terms in
            try await client.post("registration", body: RegistrationPutRequest(terms: terms))
        })
    }
}

extension AppState {
    nonisolated static let registrationSentFingerprintKey = "registrationSentFingerprintV1"
    nonisolated static let registrationSentAtKey = "registrationSentAtV1"

    private var registrationHasBackend: Bool {
        registrationBackendForTesting ?? (BackendServices.client != nil)
    }

    private var registrationTransport: RegistrationTransport? {
        if let seam = registrationTransportForTesting { return seam }
        guard let backend = BackendServices.client else { return nil }
        return .live(backend)
    }

    /// One send of the registration. `generation` is the degree read's, so a
    /// disconnect that lands while the request is in flight does not record
    /// an acknowledgement for data that was just deleted.
    func registrationUploadPass(
        sections: [String: [RegisteredSectionRef]], now: Date = Date(), generation: Int? = nil
    ) async {
        guard RegistrationUpload.gatesPass(
            flag: FeatureFlags.registrationUpload, degreeAvailable: degreeFeatureAvailable,
            hasBackend: registrationHasBackend, fixture: isUsingFixtureData),
            !isRegistrationUploadRunning, let transport = registrationTransport else { return }
        let terms = RegistrationUpload.payload(sections: sections, now: now)
        guard !terms.isEmpty else { return }
        let fingerprint = RegistrationUpload.fingerprint(terms)
        let lastAt = registrationDefaults.object(forKey: Self.registrationSentAtKey) as? Date
        guard RegistrationUpload.shouldSend(
            fingerprint: fingerprint,
            lastFingerprint: registrationDefaults.string(forKey: Self.registrationSentFingerprintKey),
            lastSentAt: lastAt, now: now) else {
            logRegistration("registration: skipped (unchanged)")
            return
        }
        isRegistrationUploadRunning = true
        defer { isRegistrationUploadRunning = false }
        do {
            _ = try await transport.put(terms)
        } catch {
            logRegistration("registration: send failed")
            return
        }
        if let generation, generation != degreeGeneration { return }
        registrationDefaults.set(fingerprint, forKey: Self.registrationSentFingerprintKey)
        registrationDefaults.set(now, forKey: Self.registrationSentAtKey)
        let counts = RegistrationUpload.counts(terms)
        logRegistration("registration: sent \(counts.rows) rows in \(counts.terms) terms")
        logRegistration("registration: refs \(counts.rows) · five-digit \(counts.fiveDigit)")
    }

    /// Counts only, never a code or a reference.
    private func logRegistration(_ line: String) {
        #if DEBUG
        DebugDegreeLog.record(line)
        #endif
    }
}
