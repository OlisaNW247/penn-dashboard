import Testing
@testable import LowHangingFruitKit

/// A contact saved under a name that does not match its owner's verified name
/// cannot be recognised by the name rule, which is why the student is asked
/// about it. Such a contact must not also be offered an invite: in the
/// two-simulator run it sat under "not on smooth" beside its own question.
@Suite("Friends invite list: contacts on Smooth under another name")
struct FriendsInviteAnsweredTests {
    @Test("a saved name the student was asked about is left out, whatever its case")
    func answeredNameLeftOut() {
        let roomie = ContactCard(givenName: "Roomie", familyName: "", phoneNumbers: ["+1 215 555 0150"])
        let other = ContactCard(givenName: "Jordan", familyName: "Invented", phoneNumbers: ["+1 215 555 0151"])
        #expect(FriendsNotOnSmooth.make(cards: [roomie, other], friends: [], candidates: []).count == 2)
        let left = FriendsNotOnSmooth.make(cards: [roomie, other], friends: [], candidates: [], answeredFor: ["roomie "])
        #expect(left.map(\.name) == ["Jordan Invented"])
    }
}
