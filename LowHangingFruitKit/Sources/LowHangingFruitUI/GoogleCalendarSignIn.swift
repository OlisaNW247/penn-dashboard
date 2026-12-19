import Foundation
import LowHangingFruitKit
#if os(iOS)
import AuthenticationServices
import Security
import UIKit
#endif

enum GoogleCalendarSignInResult: Equatable {
    case connected, cancelled, failed
}

/// Google's sign-in: authorization code with PKCE in the system's web
/// authentication sheet, then one token exchange, then the Keychain.
///
/// The code verifier and `state` exist only in memory for the length of the
/// call. The browser session is **not** ephemeral
/// (`prefersEphemeralWebBrowserSession = false`): the student usually has a
/// Google account signed in already, and picking it is fewer taps than typing
/// a password into a fresh browser. iOS only; the Mac build answers `.failed`
/// (there is no Mac connect UI).
enum GoogleCalendarSignIn {
    @MainActor
    static func run(
        config: GoogleCalendarOAuth.Config = GoogleCalendarConfig.oauth,
        transport: @escaping GoogleCalendarBackend.Transport = GoogleCalendarBackend.ephemeralTransport,
        saveToken: @escaping @Sendable (GoogleCalendarToken) -> Bool = { GoogleCalendarTokenStore.save($0) }
    ) async -> GoogleCalendarSignInResult {
        #if os(iOS)
        return await GoogleCalendarSignInSession().run(config: config, transport: transport, saveToken: saveToken)
        #else
        return .failed
        #endif
    }
}

#if os(iOS)
@MainActor
private final class GoogleCalendarSignInSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func run(
        config: GoogleCalendarOAuth.Config, transport: GoogleCalendarBackend.Transport,
        saveToken: @Sendable (GoogleCalendarToken) -> Bool
    ) async -> GoogleCalendarSignInResult {
        guard let scheme = config.redirectScheme,
              let verifierBytes = Self.randomBytes(32), let stateBytes = Self.randomBytes(16) else { return .failed }
        let verifier = GoogleCalendarOAuth.codeVerifier(randomBytes: verifierBytes)
        let state = GoogleCalendarOAuth.codeVerifier(randomBytes: stateBytes)
        guard let url = GoogleCalendarOAuth.authorizationURL(
            config: config, state: state, codeChallenge: GoogleCalendarOAuth.codeChallenge(for: verifier))
        else { return .failed }

        let callback: URL? = await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            // The scheme-string form: the `Callback` one needs iOS 17.4 and this
            // package targets iOS 17.
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callbackURL, _ in
                continuation.resume(returning: callbackURL)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            if !session.start() { continuation.resume(returning: nil) }
        }
        session = nil
        // A closed sheet and a failed start both arrive as no URL; either
        // way nothing was granted, and the student is not scolded.
        guard let callback else { return .cancelled }

        switch GoogleCalendarOAuth.parseCallback(callback, expectedState: state, config: config) {
        case .denied: return .cancelled
        case .invalid: return .failed
        case .code(let code):
            do {
                let (data, response) = try await transport(
                    GoogleCalendarOAuth.tokenExchangeRequest(config: config, code: code, codeVerifier: verifier))
                guard (200...299).contains(response.statusCode),
                      let token = GoogleCalendarOAuth.decodeTokenResponse(data, now: Date(), existingRefreshToken: nil),
                      saveToken(token) else { return .failed }
                return .connected
            } catch {
                return .failed
            }
        }
    }

    private static func randomBytes(_ count: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else { return nil }
        return bytes
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
#endif
