import Foundation

/// The words and links a student sends to bring a friend into a class, built
/// without a store, a clock or the network so each rule can be tested.
///
/// What a link may carry: a class code and a first name, nothing else. Never a
/// last name, a phone number or an id, because the link is pasted into group
/// chats and read by people who are not on Smooth.
public enum FriendsInvite {
    /// The landing page that explains the invite. UNCONFIRMED: this is where
    /// `docs/site/join.html` would be served if the repository's pages are
    /// published under this account, and nobody has checked that they are.
    /// Until the owner confirms the page answers, `useLandingPage` stays false
    /// and the App Store link below is what is sent. This is the only place
    /// the host is written.
    public static let landingPageBase = "https://olisanw247.github.io/penn-dashboard/site/join.html"

    /// The fallback that always works: Smooth's App Store page.
    public static let appStoreLink = "https://apps.apple.com/app/id6783911002"

    /// Flip to true once the landing page is confirmed hosted. A static var
    /// would trip Swift 6 concurrency, so it is an immutable constant; the
    /// tests exercise both branches through `shareURL(useLandingPage:...)`.
    public static let useLandingPage = false

    /// The longest a code or name may be in a link, and what the landing page
    /// also enforces on its side.
    public static let maxPart = 40

    /// Letters, digits, spaces and hyphens only, capped, so what a link
    /// carries can be shown with `textContent` and nothing else.
    public static func clean(_ raw: String) -> String {
        let kept = raw.unicodeScalars.filter {
            CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) || $0 == " " || $0 == "-"
        }
        let text = String(String.UnicodeScalarView(kept)).trimmingCharacters(in: .whitespaces)
        return String(text.prefix(maxPart)).trimmingCharacters(in: .whitespaces)
    }

    /// The first word of a first name: a last name never rides along even if
    /// the field held a whole name.
    public static func firstWord(_ raw: String) -> String {
        clean(raw.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? "")
    }

    /// The landing-page link, percent-encoded by `URLComponents`.
    public static func link(code: String?, firstName: String?) -> URL {
        var parts = URLComponents(string: landingPageBase)!
        var items: [URLQueryItem] = []
        if let code, case let cleaned = clean(code), !cleaned.isEmpty {
            items.append(URLQueryItem(name: "c", value: cleaned))
        }
        if let firstName, case let cleaned = firstWord(firstName), !cleaned.isEmpty {
            items.append(URLQueryItem(name: "n", value: cleaned))
        }
        if !items.isEmpty { parts.queryItems = items }
        return parts.url ?? URL(string: landingPageBase)!
    }

    /// The link a student actually sends: the landing page once confirmed,
    /// the App Store page until then.
    public static func shareURL(code: String?, firstName: String?, useLandingPage: Bool = FriendsInvite.useLandingPage) -> URL {
        useLandingPage ? link(code: code, firstName: firstName) : URL(string: appStoreLink)!
    }

    /// "i'm in CIS 1210 on smooth. see who else is: <link>", sent by the
    /// student to themself first, then on.
    public static func message(code: String, link: URL) -> String {
        "i'm in \(code) on smooth. see who else is: \(link.absoluteString)"
    }

    /// For a contact who is not tied to one class.
    public static func generalMessage(link: URL) -> String {
        "i'm using smooth to see who's in my classes. see who's in yours: \(link.absoluteString)"
    }

    /// The class group chat's line. `friends` is how many friends are in the
    /// class; the student makes one more.
    public static func classChatMessage(code: String, friends: Int, link: URL) -> String {
        guard friends > 0 else { return "see who's in \(code) with you. \(link.absoluteString)" }
        return "\(friends + 1) of us from \(code) are on smooth. \(link.absoluteString)"
    }
}

/// One contact who is not on Smooth, kept in memory only.
public struct FriendsInviteContact: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    /// The number to open Messages to, as saved on the card.
    public let number: String

    public init(id: String, name: String, number: String) {
        self.id = id
        self.name = name
        self.number = number
    }
}

public enum FriendsNotOnSmooth {
    public static let cap = 300

    /// The contacts to offer an invite to: every card with a name and a usable
    /// number, minus the ones that plausibly are a friend or a waiting
    /// candidate (the same first-name rule the pass confirms with), one row
    /// per number, alphabetical, at most `cap`. Computed from what the last
    /// pass already knows; names are never sent anywhere.
    public static func make(cards: [ContactCard], friends: [FriendsPerson], candidates: [FriendsPerson],
                            cap: Int = FriendsNotOnSmooth.cap) -> [FriendsInviteContact] {
        let known = friends + candidates
        var seenNumbers = Set<String>()
        var out: [FriendsInviteContact] = []
        for card in cards {
            let name = [card.givenName, card.familyName]
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
            guard !name.isEmpty else { continue }
            if known.contains(where: {
                FriendNameCheck.matches(contactGiven: card.givenName, contactFamily: card.familyName,
                                        verifiedFirst: $0.firstName, verifiedLast: $0.lastName)
            }) { continue }
            guard let raw = card.phoneNumbers.first(where: { PhoneE164.normalize($0) != nil }),
                  let e164 = PhoneE164.normalize(raw), seenNumbers.insert(e164).inserted else { continue }
            out.append(FriendsInviteContact(id: e164, name: name, number: raw))
        }
        out.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return Array(out.prefix(cap))
    }
}
