import CryptoKit
import Foundation

/// Google's installed-app OAuth (authorization code + PKCE, no client
/// secret), as pure values. Nothing here sends anything. The scope is
/// `calendar.app.created`: Smooth can see and change only calendars it made,
/// never the student's own.
public enum GoogleCalendarOAuth {
    public static let scope = "https://www.googleapis.com/auth/calendar.app.created"
    static let authorizationEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    static let tokenEndpoint = "https://oauth2.googleapis.com/token"
    static let revokeEndpoint = "https://oauth2.googleapis.com/revoke"
    private static let clientSuffix = ".apps.googleusercontent.com"

    public struct Config: Sendable, Equatable {
        public let clientID: String
        public init(clientID: String) { self.clientID = clientID }

        /// False for an empty, placeholder or malformed client id, so the
        /// UI can hide Google instead of sending a student to an error page.
        public var isUsable: Bool { redirectScheme != nil }

        /// The reversed client id Google requires for an iOS client.
        public var redirectScheme: String? {
            guard clientID.hasSuffix(GoogleCalendarOAuth.clientSuffix) else { return nil }
            let prefix = String(clientID.dropLast(GoogleCalendarOAuth.clientSuffix.count))
            let lower = prefix.lowercased()
            guard !prefix.isEmpty, !lower.contains("placeholder"), !lower.contains("your"),
                  !lower.contains("replace"), !lower.contains("example"), !lower.contains("todo"),
                  prefix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
            else { return nil }
            return "com.googleusercontent.apps.\(prefix)"
        }

        public var redirectURI: String? { redirectScheme.map { "\($0):/oauth2redirect" } }
    }

    // MARK: PKCE

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func codeVerifier(randomBytes: [UInt8]) -> String { base64URL(Data(randomBytes)) }

    public static func codeChallenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    // MARK: Authorization

    public static func authorizationURL(config: Config, state: String, codeChallenge: String) -> URL? {
        guard let redirect = config.redirectURI, var components = URLComponents(string: authorizationEndpoint) else { return nil }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        return components.url
    }

    public enum CallbackResult: Equatable {
        case code(String)
        case denied
        case invalid
    }

    public static func parseCallback(_ url: URL, expectedState: String, config: Config) -> CallbackResult {
        guard let scheme = config.redirectScheme,
              url.scheme?.lowercased() == scheme.lowercased(),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return .invalid }
        let items = components.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard !expectedState.isEmpty, value("state") == expectedState else { return .invalid }
        if let error = value("error") { return error == "access_denied" ? .denied : .invalid }
        if let code = value("code"), !code.isEmpty { return .code(code) }
        return .invalid
    }

    // MARK: Token requests

    /// Strict form encoding: everything but unreserved characters is escaped.
    static func formEncoded(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = pairs.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&")
        return Data(body.utf8)
    }

    private static func post(_ endpoint: String, _ pairs: [(String, String)]) -> URLRequest {
        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formEncoded(pairs)
        return request
    }

    public static func tokenExchangeRequest(config: Config, code: String, codeVerifier: String) -> URLRequest {
        post(tokenEndpoint, [
            ("client_id", config.clientID), ("code", code), ("code_verifier", codeVerifier),
            ("grant_type", "authorization_code"), ("redirect_uri", config.redirectURI ?? ""),
        ])
    }

    public static func refreshRequest(config: Config, refreshToken: String) -> URLRequest {
        post(tokenEndpoint, [
            ("client_id", config.clientID), ("grant_type", "refresh_token"), ("refresh_token", refreshToken),
        ])
    }

    public static func revokeRequest(token: String) -> URLRequest {
        post(revokeEndpoint, [("token", token)])
    }

    // MARK: Tokens

    public struct GoogleCalendarToken: Codable, Sendable, Equatable {
        public var accessToken: String
        public var refreshToken: String
        public var expiresAt: Date

        public init(accessToken: String, refreshToken: String, expiresAt: Date) {
            self.accessToken = accessToken
            self.refreshToken = refreshToken
            self.expiresAt = expiresAt
        }

        /// True within a minute of expiry, so a request never leaves with a
        /// token that dies in flight.
        public func needsRefresh(now: Date) -> Bool { now.addingTimeInterval(60) >= expiresAt }
    }

    /// A refresh response carries no `refresh_token`; the stored one stays.
    public static func decodeTokenResponse(_ data: Data, now: Date, existingRefreshToken: String?) -> GoogleCalendarToken? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let access = object["access_token"] as? String, !access.isEmpty else { return nil }
        let fresh = (object["refresh_token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        guard let refresh = fresh ?? existingRefreshToken, !refresh.isEmpty else { return nil }
        let lifetime = (object["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        return GoogleCalendarToken(accessToken: access, refreshToken: refresh, expiresAt: now.addingTimeInterval(lifetime))
    }

    public enum TokenFailure: Equatable {
        /// The student revoked Smooth in their Google account: sign in again.
        case revoked
        case transient
    }

    public static func classifyTokenFailure(status: Int, body: Data) -> TokenFailure {
        guard status == 400 || status == 401 else { return .transient }
        let error = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["error"] as? String
        return error == "invalid_grant" ? .revoked : .transient
    }
}

/// Top-level alias so callers can say `GoogleCalendarToken`.
public typealias GoogleCalendarToken = GoogleCalendarOAuth.GoogleCalendarToken
