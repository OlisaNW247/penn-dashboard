import Foundation

/// The course-code normal form the server uses (`^[A-Z]{2,5} \d{3,4}[A-Z]?$`),
/// so `cis2400`, `CIS-2400` and `CIS 2400` are all `CIS 2400`. A code that does
/// not fit (a club, a program site, "ECON 1") is nil and never reaches a
/// request: the server drops it from every result anyway.
public enum FriendsCourseCode {
    public static func normalize(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !text.isEmpty, text.count <= 12 else { return nil }
        var letters = ""
        var rest = Substring(text)
        while let ch = rest.first, ch.isASCII, ch.isLetter {
            letters.append(ch)
            rest = rest.dropFirst()
        }
        guard (2...5).contains(letters.count) else { return nil }
        rest = rest.drop(while: { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." })
        var digits = ""
        while let ch = rest.first, ch.isASCII, ch.isNumber {
            digits.append(ch)
            rest = rest.dropFirst()
        }
        guard (3...4).contains(digits.count) else { return nil }
        var suffix = ""
        if let ch = rest.first, ch.isASCII, ch.isLetter {
            suffix = String(ch)
            rest = rest.dropFirst()
        }
        guard rest.isEmpty else { return nil }
        return "\(letters) \(digits)\(suffix)"
    }
}
