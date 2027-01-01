import Foundation
import LowHangingFruitKit

/// Invented friends for preview mode, the DEBUG demo and App Review, who
/// cannot receive a Penn code. Names are made up (maya chen, jordan lee, alex
/// kim, priya shah, sam ortiz) and the classes are the sample courses' real
/// codes, so a count shows on the sample cards. No request is ever made for
/// these (`AppState+Friends`, fixture mode).
extension SampleData {
    private static let cis = FriendsSharedClass(code: "CIS 1210", name: "Algorithms", term: "fall 2026")
    private static let mgmt = FriendsSharedClass(code: "MGMT 1010", name: "Management", term: "fall 2026")
    private static let meam = FriendsSharedClass(code: "MEAM 1010", name: "Mechanics", term: "fall 2026")

    static func friendsSnapshot(now: Date = Date()) -> FriendsSnapshot {
        FriendsSnapshot(
            candidates: [FriendsPerson(id: "demo-priya", firstName: "Priya", lastName: "Shah")],
            friends: [
                FriendsFriend(id: "demo-maya", firstName: "Maya", lastName: "Chen", classYear: 2028,
                              shared: [cis, mgmt], boop: .canReply),
                FriendsFriend(id: "demo-jordan", firstName: "Jordan", lastName: "Lee", classYear: 2027,
                              shared: [cis, meam], boop: .canSend),
                FriendsFriend(id: "demo-alex", firstName: "Alex", lastName: "Kim", classYear: 2028,
                              shared: [mgmt], boop: .waiting),
                FriendsFriend(id: "demo-sam", firstName: "Sam", lastName: "Ortiz", classYear: 2026,
                              shared: [], boop: .canSend),
            ],
            boops: [FriendsBoop(from: "demo-maya", emoji: "👋", at: now.addingTimeInterval(-600))],
            updatedAt: now)
    }

    /// `-LHFFriendsAskDemo`: one person saved under a name that is not theirs.
    static func addFriendsQuestion(to snapshot: inout FriendsSnapshot) {
        snapshot.candidates.append(FriendsPerson(id: "demo-ben", firstName: "Ben", lastName: "Carter"))
        snapshot.questions.append(FriendsNameQuestion(id: "demo-ben", firstName: "Ben", lastName: "Carter",
                                                      savedName: "Roomie"))
    }

    /// The friend a "yes" in the demo turns into.
    static func friendsAnswered(_ question: FriendsNameQuestion) -> FriendsFriend {
        FriendsFriend(id: question.id, firstName: question.firstName, lastName: question.lastName,
                      shared: [cis], boop: .canSend)
    }

    static func friendsSetup(visible: Bool = true) -> FriendsSetup {
        FriendsSetup(loaded: true, verified: true, email: "m•••@upenn.edu", firstName: "Marco", lastName: "Sample",
                     hasPhone: true, visible: visible, contactsAllowed: true, hiddenCourses: [])
    }

    /// The switch-off demo: counts and nothing else, as the server sends them.
    static func friendsLockedSnapshot() -> FriendsSnapshot {
        FriendsSnapshot(locked: ["CIS 1210": 2, "MGMT 1010": 2, "MEAM 1010": 1])
    }

    /// Three invented people for the invite list. Nothing is sent to them.
    static func friendsInvitable() -> [FriendsInviteContact] {
        [FriendsInviteContact(id: "demo-contact-1", name: "Dana Whitfield", number: "(215) 555-0101"),
         FriendsInviteContact(id: "demo-contact-2", name: "Eli Park", number: "(215) 555-0102"),
         FriendsInviteContact(id: "demo-contact-3", name: "Zoe Marsh", number: "(215) 555-0103")]
    }

    /// `took` for the demo: friends who took a class and who is in it now.
    static func friendsTook(codes: [String]) -> [FriendsTookCourse] {
        codes.compactMap { raw in
            guard let code = FriendsCourseCode.normalize(raw) else { return nil }
            switch code {
            case "CIS 1200":
                return FriendsTookCourse(code: code, took: [
                    FriendsTook(id: "demo-alex", firstName: "Alex", lastName: "Kim", term: "fall 2025"),
                    FriendsTook(id: "demo-sam", firstName: "Sam", lastName: "Ortiz", term: "fall 2025"),
                ])
            case "CIS 1210":
                return FriendsTookCourse(code: code, took: [
                    FriendsTook(id: "demo-sam", firstName: "Sam", lastName: "Ortiz", term: "spring 2026",
                                sameProfessor: true),
                ], taking: [
                    FriendsPerson(id: "demo-maya", firstName: "Maya", lastName: "Chen"),
                    FriendsPerson(id: "demo-jordan", firstName: "Jordan", lastName: "Lee"),
                ])
            case "MGMT 1010":
                return FriendsTookCourse(code: code, taking: [
                    FriendsPerson(id: "demo-maya", firstName: "Maya", lastName: "Chen"),
                    FriendsPerson(id: "demo-alex", firstName: "Alex", lastName: "Kim"),
                ])
            default:
                return nil
            }
        }
    }

    static func friendsDetail(id: String) -> FriendsDetail? {
        guard let friend = friendsSnapshot().friend(id: id) else { return nil }
        return FriendsDetail(id: friend.id, firstName: friend.firstName, lastName: friend.lastName,
                             classYear: friend.classYear, sharedNow: friend.shared,
                             tookYours: [PastCourse(code: "CIS 1200", term: "fall 2025"),
                                        PastCourse(code: "CIS 1210", term: "spring 2026", sameProfessor: true)],
                             bothTook: [PastCourse(code: "MATH 1400", term: "spring 2026")], boop: friend.boop)
    }
}
