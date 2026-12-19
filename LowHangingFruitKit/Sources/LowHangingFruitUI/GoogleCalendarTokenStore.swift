import Foundation
import LowHangingFruitKit
import Security

/// The student's Google Calendar tokens, kept in the Keychain.
///
/// Same pattern and the same reasons as `SyncKeyStore`: a refresh token lets
/// whoever holds it write to the calendar Smooth made, so it is a credential
/// and never goes in `UserDefaults.lhf` (unencrypted, in backups, shared with
/// the widget), a log line or the repo. `KeychainItem.write` stores it
/// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so it stays out of
/// iCloud Keychain and of a restore onto another phone: a restored phone
/// simply asks the student to connect Google again. The scope Smooth asks for
/// (`calendar.app.created`) already limits what a stolen token could touch to
/// Smooth's own calendar.
///
/// Only the app process uses it; no access group is set. Inert under
/// `swift test` like every Keychain store here, so a test run can never touch
/// a developer's real item (`SharedDefaults.isTestRunner`).
enum GoogleCalendarTokenStore {
    private static let service = "com.lhf.lowhangingfruit.calendar.googleToken"
    private static let account = "googleToken"

    /// Stores `token`, replacing any earlier one. False if the Keychain
    /// refused; the caller must then not tell the student they are connected.
    @discardableResult
    static func save(_ token: GoogleCalendarToken) -> Bool {
        guard !SharedDefaults.isTestRunner, let data = encode(token) else { return false }
        return KeychainItem.write(data, base: baseQuery()) == errSecSuccess
    }

    static func load() -> GoogleCalendarToken? {
        guard !SharedDefaults.isTestRunner else { return nil }
        return KeychainItem.read(baseQuery()).decoded { decode($0) }.value
    }

    static func delete() {
        guard !SharedDefaults.isTestRunner else { return }
        KeychainItem.delete(baseQuery())
    }

    // MARK: Pure codec

    /// Dates are seconds since 1970 so the bytes do not depend on a date
    /// strategy's rounding.
    static func encode(_ token: GoogleCalendarToken) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try? encoder.encode(token)
    }

    static func decode(_ data: Data) -> GoogleCalendarToken? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let token = try? decoder.decode(GoogleCalendarToken.self, from: data),
              !token.accessToken.isEmpty, !token.refreshToken.isEmpty else { return nil }
        return token
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
