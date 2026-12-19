import CryptoKit
import Foundation

/// What the phone tells the `registration` function about the sections the
/// student is registered for (2026-12-20): a course code and a section
/// reference per row, for the current term and the ones ahead, and nothing
/// else. The rules live here, pure, so the same registration always encodes to
/// the same bytes and an unchanged one is recognised without a request.
public enum RegistrationUpload {
    /// The nearest terms sent; the function has no use for a longer horizon.
    public static let maxTerms = 4
    /// Rows kept per term, the page script's own cap.
    public static let maxRowsPerTerm = 40

    /// The terms to send: the current term and later ones only (a finished
    /// term says nothing the function needs, and registration rows of one may
    /// still hold a dropped course), the nearest four, rows deduplicated and
    /// sorted by code then reference. Empty when there is nothing to send.
    public static func payload(
        sections: [String: [RegisteredSectionRef]], now: Date, calendar: Calendar = .current
    ) -> [String: [RegisteredSectionRef]] {
        let current = Term(date: now, calendar: calendar)
        var kept: [(term: Term, code: String, rows: [RegisteredSectionRef])] = []
        for (code, rows) in sections {
            guard let term = Term(code: code), term >= current else { continue }
            let unique = Array(Set(rows)).sorted { ($0.code, $0.ref) < ($1.code, $1.ref) }
            let capped = Array(unique.prefix(maxRowsPerTerm))
            if !capped.isEmpty { kept.append((term, term.code, capped)) }
        }
        kept.sort { $0.term < $1.term }
        var out: [String: [RegisteredSectionRef]] = [:]
        for entry in kept.prefix(maxTerms) { out[entry.code] = entry.rows }
        return out
    }

    /// The canonical JSON of a payload: sorted keys, rows already sorted.
    public static func canonicalJSON(_ terms: [String: [RegisteredSectionRef]]) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(terms)) ?? Data()
    }

    /// SHA-256, lowercase hex, of the canonical JSON.
    public static func fingerprint(_ terms: [String: [RegisteredSectionRef]]) -> String {
        SHA256.hash(data: canonicalJSON(terms)).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether to send: a changed fingerprint, or the last success is older
    /// than a week (a server that lost the rows is repaired within it).
    public static let resendAfter: TimeInterval = 7 * 24 * 3600

    public static func shouldSend(
        fingerprint: String, lastFingerprint: String?, lastSentAt: Date?, now: Date
    ) -> Bool {
        guard let lastFingerprint, let lastSentAt else { return true }
        if fingerprint != lastFingerprint { return true }
        return now.timeIntervalSince(lastSentAt) >= resendAfter
    }

    /// Every gate the pass needs, as one rule.
    public static func gatesPass(
        flag: Bool, degreeAvailable: Bool, hasBackend: Bool, fixture: Bool
    ) -> Bool {
        flag && degreeAvailable && hasBackend && !fixture
    }

    /// Counts for the DEBUG line, never a code or a reference: rows, terms,
    /// and how many references are exactly five digits (the CRN assumption).
    public static func counts(_ terms: [String: [RegisteredSectionRef]]) -> (rows: Int, terms: Int, fiveDigit: Int) {
        let all = terms.values.flatMap { $0 }
        let five = all.filter { $0.ref.utf8.count == 5 && $0.ref.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } }.count
        return (all.count, terms.count, five)
    }
}

/// The body of `POST registration`, exactly these two keys.
public struct RegistrationPutRequest: Encodable, Sendable {
    public let action = "put"
    public let terms: [String: [RegisteredSectionRef]]

    public init(terms: [String: [RegisteredSectionRef]]) { self.terms = terms }

    enum CodingKeys: String, CodingKey { case action, terms }
}

/// What the function answers; the phone uses none of it beyond success.
public struct RegistrationPutResponse: Decodable, Sendable, Equatable {
    public let stored: Int
    public let resolved: Int
    public let termsFetched: Int

    private enum CodingKeys: String, CodingKey { case stored, resolved, termsFetched }

    public init(stored: Int = 0, resolved: Int = 0, termsFetched: Int = 0) {
        self.stored = stored
        self.resolved = resolved
        self.termsFetched = termsFetched
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stored = (try? c.decodeIfPresent(Int.self, forKey: .stored)) ?? 0
        resolved = (try? c.decodeIfPresent(Int.self, forKey: .resolved)) ?? 0
        termsFetched = (try? c.decodeIfPresent(Int.self, forKey: .termsFetched)) ?? 0
    }
}
