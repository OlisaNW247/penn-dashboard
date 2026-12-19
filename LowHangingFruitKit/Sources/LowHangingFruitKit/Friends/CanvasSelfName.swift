import Foundation

/// The student's own name as Canvas shows it, read from
/// `GET /api/v1/users/self/profile`.
///
/// Why Canvas and not what the student typed: the friends server's name source
/// is "the name Canvas shows", and a classmate compares that name with a
/// contact card, so the name has to be the one a classmate would see in a class
/// list. The app's own `userName` is a greeting name ("Maya") that may be a
/// nickname or a single word.
///
/// Canvas gives three fields. `sortable_name` is "Last, First" and is the most
/// reliable split, so it is tried first; `name` is the display name and is split
/// on its first space only when there is no usable `sortable_name`. A name that
/// leaves either part empty is nil, never half a name: the server wants both.
/// The name is never logged, and this type has no description that prints it.
public enum CanvasSelfName {
    public struct Name: Equatable, Sendable {
        public let first: String
        public let last: String
        public init(first: String, last: String) {
            self.first = first
            self.last = last
        }
    }

    /// Decodes the profile body. Lenient: a field that is missing or not a
    /// string reads as absent, and a body that is not a JSON object is nil.
    public static func parse(_ data: Data) -> Name? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let sortable = object["sortable_name"] as? String, let name = fromSortable(sortable) { return name }
        if let display = object["name"] as? String { return fromDisplay(display) }
        return nil
    }

    /// "Chen, Maya" is Maya Chen. No comma, or a comma with nothing on one
    /// side, settles nothing.
    static func fromSortable(_ raw: String) -> Name? {
        guard let comma = raw.firstIndex(of: ",") else { return nil }
        let last = collapse(String(raw[raw.startIndex..<comma]))
        let first = collapse(String(raw[raw.index(after: comma)...]))
        return build(first: first, last: last)
    }

    /// "Maya Chen" is Maya Chen; "Maya van der Berg" keeps the rest as the last
    /// name; one word has no last name and is nil.
    static func fromDisplay(_ raw: String) -> Name? {
        let words = collapse(raw).split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard words.count == 2 else { return nil }
        return build(first: String(words[0]), last: String(words[1]))
    }

    private static func build(first: String, last: String) -> Name? {
        first.isEmpty || last.isEmpty ? nil : Name(first: first, last: last)
    }

    /// Trims and folds every run of whitespace to one space.
    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// One HTTP exchange: the seam tests replace.
    public typealias Transport = @Sendable (URL) async throws -> (Data, HTTPURLResponse)

    /// Reads the name with the student's Canvas session, the same request shape
    /// as `CanvasOwnSections.fetch`. Nil on any failure (a sign-out, a non-200,
    /// a body with no usable name), so the caller falls back to the name it was
    /// given.
    public static func fetch(baseURL: URL, cookies: [HTTPCookie], session: URLSession = .shared) async -> Name? {
        await fetch(baseURL: baseURL) { url in
            var request = URLRequest(url: url)
            request.httpShouldHandleCookies = false
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            CanvasAuth.apply(to: &request, cookies: cookies, accessToken: nil)
            let (data, response) = try await session.credentialSafeData(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, http)
        }
    }

    public static func fetch(baseURL: URL, transport: Transport) async -> Name? {
        let url = baseURL.appendingPathComponent("api/v1/users/self/profile")
        guard let (data, http) = try? await transport(url), http.statusCode == 200 else { return nil }
        return parse(data)
    }
}
