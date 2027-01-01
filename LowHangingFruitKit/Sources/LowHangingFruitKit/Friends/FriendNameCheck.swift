import Foundation

/// The phone's half of the anti-impersonation rule. The server hands back a
/// candidate's first and last name as the candidate typed them and compares
/// nothing; this decides, against the name on the student's own contact card,
/// whether to `confirm` at once or to ask the student (`FriendsNameQuestion`).
///
/// What it compares is the first name. Contacts are saved however people save
/// them ("maya econ", "Maya (CIS 1200)", "Maxwell"), so the last name says
/// nothing: comparing it is the wrong version of this rule and would reject
/// most real friends. A card with no name at all never matches, because
/// nothing is not evidence.
public enum FriendNameCheck {
    /// True when the contact card is plausibly the verified student.
    ///
    /// - The card's first name equals the verified first name, or
    /// - one is a prefix of the other and the shorter is 3+ letters
    ///   ("Max" / "Maxwell"), or
    /// - the card's whole name holds the verified first name as a word
    ///   ("econ maya", "Maya (econ)").
    ///
    /// Case, diacritics and punctuation are folded away first. `verifiedLast`
    /// is accepted so the call reads like the wire and is deliberately unused.
    public static func matches(contactGiven: String, contactFamily: String,
                               verifiedFirst: String, verifiedLast: String) -> Bool {
        let verifiedWords = words(verifiedFirst)
        guard let verified = verifiedWords.first else { return false }
        let givenWords = words(contactGiven)
        let allWords = givenWords + words(contactFamily)
        guard !allWords.isEmpty else { return false }

        if let given = givenWords.first ?? allWords.first {
            if given == verified { return true }
            let (short, long) = given.count <= verified.count ? (given, verified) : (verified, given)
            if short.count >= 3, long.hasPrefix(short) { return true }
        }
        return allWords.contains(verified)
    }

    /// Lowercase words with diacritics and punctuation removed.
    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out: [String] = []
        var current = ""
        // An apostrophe joins ("D'Angelo" is one word), every other mark splits.
        for ch in folded.lowercased() where ch != "'" && ch != "\u{2019}" {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                out.append(current)
                current = ""
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}
