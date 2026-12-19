import Foundation
import LowHangingFruitKit
#if canImport(Contacts)
import Contacts
#endif

/// The phone's address book, behind a seam so the pass is tested against a
/// fake and never against a real contact. Names are read only to be compared
/// with a friend's verified name (`FriendNameCheck`) and are never put in a
/// request; only a hash of a number leaves.
enum ContactsAuthorization: Equatable, Sendable {
    case notDetermined
    case denied
    case authorized
}

protocol ContactsReading: Sendable {
    var authorization: ContactsAuthorization { get }
    /// Shows the system prompt (once; afterwards it only answers). Called only
    /// from the setup step, never at launch.
    func requestAccess() async -> Bool
    func readContacts() async throws -> [ContactCard]
}

#if canImport(Contacts)
/// `CNContactStore`. `limited` access (iOS 18) counts as authorised: the pass
/// simply sees the contacts the student chose to share.
struct SystemContactsReader: ContactsReading {
    var authorization: ContactsAuthorization {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        default:
            // `.limited` exists from iOS 18 and macOS 15; matching it by raw
            // value keeps this compiling on the older SDKs the package allows.
            return CNContactStore.authorizationStatus(for: .contacts).rawValue == 3 ? .authorized : .denied
        }
    }

    func requestAccess() async -> Bool {
        (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// The enumeration is synchronous and can take a while on a big address
    /// book, so it runs off the caller's actor.
    func readContacts() async throws -> [ContactCard] {
        try await Task.detached(priority: .utility) {
            let store = CNContactStore()
            let keys: [CNKeyDescriptor] = [
                CNContactGivenNameKey as CNKeyDescriptor,
                CNContactFamilyNameKey as CNKeyDescriptor,
                CNContactPhoneNumbersKey as CNKeyDescriptor,
            ]
            let request = CNContactFetchRequest(keysToFetch: keys)
            var cards: [ContactCard] = []
            try store.enumerateContacts(with: request) { contact, _ in
                let numbers = contact.phoneNumbers.map { $0.value.stringValue }
                guard !numbers.isEmpty else { return }
                cards.append(ContactCard(givenName: contact.givenName, familyName: contact.familyName,
                                         phoneNumbers: numbers))
            }
            return cards
        }.value
    }
}
#else
struct SystemContactsReader: ContactsReading {
    var authorization: ContactsAuthorization { .denied }
    func requestAccess() async -> Bool { false }
    func readContacts() async throws -> [ContactCard] { [] }
}
#endif
