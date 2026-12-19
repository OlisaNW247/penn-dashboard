import Foundation
import CryptoKit

/// The phone's half of how a contact's number becomes something the server can
/// match without reading it (`backend/PROTOCOL.md` → Friends → "What the phone
/// computes"). A number is normalised to E.164, then hashed with SHA-256 and
/// written as 64 lowercase hex characters; the server keys that hash again with
/// its own secret, so the raw number never leaves the phone.
///
/// US-first on purpose: this is a Penn feature and a contact card with ten
/// digits is a US number. No phone-number library, because one more dependency
/// buys nothing for the numbers that can match anyway: both sides have to
/// produce the same string, and a rule this small is easy to keep equal on the
/// server's tests and here. The wrong fix for a number that does not match is a
/// cleverer parser on one side only; the same vector is pinned in both suites.
public enum PhoneE164 {
    /// "+12155550142" from whatever a contact card holds, or nil when it is not
    /// a number this rule can stand behind.
    ///
    /// - Letters make it nil ("1-800-FLOWERS" is a vanity number, not a line
    ///   anyone texts), so does a lead of `+0`.
    /// - A leading `+` is kept; the rest is digits, 8 to 15 of them.
    /// - Without a `+`: ten digits get `+1`, eleven starting with `1` get `+`,
    ///   a `00` prefix is the international form of `+`, and any other length
    ///   from 8 to 15 is taken as already carrying its country code.
    public static func normalize(_ raw: String, defaultRegion: String = "US") -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: { $0.isLetter }) else { return nil }
        let hasPlus = trimmed.hasPrefix("+")
        var digits = trimmed.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return nil }

        if hasPlus {
            return valid(digits) ? "+" + digits : nil
        }
        if digits.hasPrefix("00") {
            digits.removeFirst(2)
            return valid(digits) ? "+" + digits : nil
        }
        switch digits.count {
        case 10 where defaultRegion == "US":
            return "+1" + digits
        case 11 where digits.hasPrefix("1"):
            return "+" + digits
        default:
            return valid(digits) ? "+" + digits : nil
        }
    }

    /// Lowercase hex SHA-256 of the E.164 string, exactly as given.
    public static func hash(_ e164: String) -> String {
        SHA256.hash(data: Data(e164.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Normalise, then hash; nil when the number is not usable.
    public static func hashOfRaw(_ raw: String) -> String? {
        normalize(raw).map(hash)
    }

    private static func valid(_ digits: String) -> Bool {
        (8...15).contains(digits.count) && !digits.hasPrefix("0")
    }
}
