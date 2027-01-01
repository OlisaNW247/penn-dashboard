import Foundation
import LowHangingFruitKit

/// Every word the friends screens show, in one place so a test can pin the
/// register: lowercase, the fewest words, and no sentence that says
/// "anonymous" or "hashed" (the first is untrue of a feature that shows names,
/// the second is jargon for a thing the student cannot act on).
enum FriendsCopy {
    // MARK: Fixed strings of the spec

    static let showMeToContacts = "show me to my contacts"
    static let classNamesOnly = "class names only. never times or rooms."
    static let seeWhosInThisClass = "see who's in this class"
    static let fromYourContacts = "from your contacts. nobody to add."
    static let hereNow = "here now"
    static let tookIt = "took it"
    static let boop = "tap"
    static let boopBack = "tap back"
    static let showMeInThisClass = "show me in this class"
    static let leaveFriends = "leave friends"

    // MARK: Setup (the class sheet before setup, and the Friends page)

    static let title = "friends"
    static let pennEmail = "penn email"
    static let yourNumber = "your number"
    static let contacts = "contacts"
    static let emailPlaceholder = "you@upenn.edu"
    static let sendCode = "send code"
    static let codePlaceholder = "6-digit code"
    static let checkCode = "check"
    static let codeSent = "code sent"
    static let numberPlaceholder = "(215) 555-0142"
    static let firstNamePlaceholder = "first name"
    static let lastNamePlaceholder = "last name"
    static let save = "save"
    static let allowContacts = "allow contacts"
    static let visibleSwitch = "show me to my contacts"
    static let classesYouTook = "classes you took"
    static let friendsHeader = "friends"
    static let blockedHeader = "blocked"
    static let unblock = "unblock"
    static let nobodyYet = "nobody you know yet."
    static let noFriends = "none yet"
    static let isThisThem = "is this them?"
    static let yes = "yes"
    static let no = "no"
    /// `"Roomie" · Ben Carter`: both names as written, never lowercased, since
    /// the first is the student's own and the question is whether they match.
    static func nameQuestion(saved: String, first: String, last: String) -> String {
        "\"\(saved)\" \u{00B7} " + [first, last].filter { !$0.isEmpty }.joined(separator: " ")
    }
    static let leaveConfirmTitle = "leave friends?"
    static let leaveConfirmButton = "leave"
    static let cancel = "cancel"
    static let done = "done"

    // MARK: Class and friend sheets

    static let hereNowHeader = "here now"
    static let tookItHeader = "took it"
    static let withYouNow = "with you now"
    static let tookWhatYouPlan = "took your classes"
    static let seeWhosInYourClasses = "see who's in your classes"
    static let classSheetFallbackTitle = "who's here"
    static let booped = "tapped 👋"
    static let block = "block"
    static let report = "report"
    static let reportTitle = "report"
    static let reportSend = "send report"
    static let notePlaceholder = "add a note (optional)"

    static func reasonLabel(_ reason: FriendsReportReason) -> String {
        switch reason {
        case .impersonation: return "pretending to be someone"
        case .harassment: return "harassment"
        case .notAStudent: return "not a student"
        case .other: return "something else"
        }
    }

    // MARK: Screens (class sheet, friend sheet, tap bar, Friends page)

    static let allow = "allow"
    static let reportAndBlock = "report and block"
    static let dismiss = "dismiss"
    static let close = "close"
    static let classesHeader = "classes · who can see you in each"
    static let menuRow = "Friends"
    static let inYourClasses = "in your classes"
    static let settingsHeader = "settings"
    static let removePhoto = "remove photo"
    static let profilePhoto = "profile photo"
    static let couldntSavePhoto = "couldn't save photo"
    static let usePhoto = "use photo"

    static func boopedYou(name: String, emoji: String) -> String { "\(name.lowercased()) tapped you \(emoji)" }
    static func pennYear(_ year: Int?) -> String { year.map { "penn · \($0)" } ?? "penn" }
    static func reportName(_ name: String) -> String { "report \(name.lowercased())" }
    static func blockTitle(_ name: String) -> String { "block \(name.lowercased())?" }
    static func reportConfirmTitle(_ name: String) -> String { "report and block \(name.lowercased())?" }
    static func shown(_ n: Int) -> String { "\(n) shown" }
    static func switchSubtitle(name: String?, year: Int?) -> String {
        [name?.lowercased(), year.map(String.init), "class names only"].compactMap { $0 }.joined(separator: " · ")
    }
    static func friendsInClass(_ n: Int) -> String { "\(n) \(n == 1 ? "friend" : "friends") in this class" }
    static func friendsTookClass(_ n: Int) -> String { "\(n) \(n == 1 ? "friend" : "friends") took this" }
    static func boopLabel(_ emoji: String) -> String { "tap \(emoji)" }
    static let emoji = ["👋", "🫶", "😂", "🔥", "📚", "☕"]

    // MARK: Invites, locked counts and joins

    static let contactsCanSee = "friends in your contacts can see your classes"
    static let noFriendsHere = "no friends here yet"
    static let invite = "invite"
    static let invited = "invited"
    static let shareToClassChat = "share to class chat"
    static let inviteTitle = "invite friends"
    static let searchContacts = "search contacts"
    static let turnOnToSee = "turn on to see who"
    static let inviteNoContacts = "no one to invite"

    /// "invite someone in CIS 1210": the code stays as the server writes it.
    static func inviteSomeone(in code: String) -> String { "invite someone in \(code)" }
    static func inviteFriends(count: Int) -> String { "invite friends \u{00B7} \(count) not on smooth" }
    static func lockedPeople(_ n: Int) -> String {
        n == 1 ? "1 friend is in your classes" : "\(n) friends are in your classes"
    }

    // MARK: Growth: registration prompt, schedule card, term digest

    static let seeWhoTookYourClasses = "see who took your classes"
    static let shareSchedule = "share schedule"
    static let scheduleTagline = "see who's in your classes \u{00B7} smooth"

    /// "2 friends took classes you're planning · see who".
    static func registrationFriends(_ n: Int) -> String {
        n == 1 ? "1 friend took a class you're planning \u{00B7} see who"
               : "\(n) friends took classes you're planning \u{00B7} see who"
    }
    /// The dashboard's once-a-term line.
    static func termDigest(_ n: Int) -> String {
        n == 1 ? "1 friend is in your classes this term" : "\(n) friends are in your classes this term"
    }
    /// What goes with the picture: the invite link, in the student's words.
    static func scheduleMessage(link: URL) -> String {
        "see who's in your classes: \(link.absoluteString)"
    }

    // MARK: Hints on cards and rows

    /// "CIS 1210 · 2": the muted count after a class code.
    static func cardHint(count: Int) -> String? { count > 0 ? "· \(count)" : nil }

    /// "maya, jordan are in this class", then "+3" past two names.
    static func inThisClass(names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let shown = names.prefix(2).joined(separator: ", ")
        let more = names.count > 2 ? " +\(names.count - 2)" : ""
        return "\(shown)\(more) \(names.count == 1 ? "is" : "are") in this class"
    }

    static let sameProfessor = "same professor"

    /// "maya took this with your professor", "maya, sam took this with your
    /// professor", then "+n" past two names.
    static func tookWithProfessor(names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let shown = names.prefix(2).joined(separator: ", ")
        let more = names.count > 2 ? " +\(names.count - 2)" : ""
        return "\(shown)\(more) took this with your professor"
    }

    /// The opened card's one cobalt line. Friends in the class now win, and
    /// nothing is added to that line; the professor line shows only when
    /// nobody is in the class now.
    static func cardLine(here: [String], professor: [String]) -> String? {
        inThisClass(names: here) ?? tookWithProfessor(names: professor)
    }

    static func hereNowCount(_ n: Int) -> String { "\(hereNow) · \(n)" }
    static func tookCount(_ n: Int) -> String { "\(tookIt) · \(n)" }

    /// The dark bar above the tab bar: "maya tapped you 👋 · CIS 1210 · tap back".
    static func boopBar(name: String, emoji: String, code: String?) -> String {
        [ "\(name.lowercased()) tapped you \(emoji)", code, boopBack ].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Errors, one short line each

    static func message(for error: FriendsError) -> String {
        switch error {
        case .offline: return "no connection"
        case .updateRequired: return "update smooth to use friends"
        case .rateLimited: return "too many tries. try later."
        case .boopCap: return "that's enough taps for today"
        case .invalidCode: return "that code didn't work"
        case .emailFailed: return "couldn't send the code"
        case .badRequest: return "that didn't work"
        case .nameLocked: return "name can change once a month"
        case .notReady: return "add your name and number first"
        case .notVisible: return "turn on show me first"
        case .waiting: return "waiting for a tap back"
        case .notVerified: return "verify your penn email first"
        case .notFound: return "not found"
        case .forbidden: return "not allowed"
        case .disabled: return "friends is off for now"
        case .tooLarge: return "that was too much"
        case .badNumber: return "that number doesn't look right"
        case .needsName: return "add your first and last name"
        case .contactsDenied: return "turn on contacts in settings"
        case .other: return "something went wrong"
        }
    }

    /// Every string a student can read that is built from words and not data
    /// (the functions' output for sample inputs), so the
    /// register test can scan them as well as the fixed ones.
    static var allSamples: [String] {
        allStrings + [
            boopedYou(name: "Maya", emoji: "👋"), boopLabel("👋"), boopBar(name: "Maya", emoji: "👋", code: "CIS 1210"),
            pennYear(2028), reportName("Maya"), blockTitle("Maya"), reportConfirmTitle("Maya"), shown(2),
            switchSubtitle(name: "maya", year: 2028), friendsInClass(2), friendsTookClass(2), hereNowCount(2),
            tookCount(2), inThisClass(names: ["maya", "jordan"]) ?? "",
            registrationFriends(1), registrationFriends(3), termDigest(1), termDigest(3),
            inviteSomeone(in: "CIS 1210"), inviteFriends(count: 3), lockedPeople(1), lockedPeople(2),
        ] + emoji
    }

    /// Every fixed string, for the register pin.
    static var allStrings: [String] {
        [showMeToContacts, classNamesOnly, seeWhosInThisClass, fromYourContacts, hereNow, tookIt, boop, boopBack,
         showMeInThisClass, leaveFriends, title, pennEmail, yourNumber, contacts, emailPlaceholder, sendCode,
         codePlaceholder, checkCode, codeSent, numberPlaceholder, firstNamePlaceholder, lastNamePlaceholder, save,
         allowContacts, visibleSwitch, classesYouTook, friendsHeader, blockedHeader, unblock, nobodyYet, noFriends,
         leaveConfirmTitle, leaveConfirmButton, cancel, done, hereNowHeader, tookItHeader, withYouNow,
         tookWhatYouPlan, booped, block, report, reportTitle, reportSend, notePlaceholder, allow, reportAndBlock,
         dismiss, close, classesHeader, inYourClasses, settingsHeader, removePhoto, profilePhoto,
         couldntSavePhoto, usePhoto, contactsCanSee, noFriendsHere, invite, invited, shareToClassChat, inviteTitle,
         searchContacts, turnOnToSee, seeWhosInYourClasses, inviteNoContacts, seeWhoTookYourClasses, shareSchedule, scheduleTagline,
         isThisThem, yes, no]
            + FriendsReportReason.allCases.map(reasonLabel)
    }
}
