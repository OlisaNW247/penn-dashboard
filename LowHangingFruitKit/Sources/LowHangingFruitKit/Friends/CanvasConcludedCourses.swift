import Foundation

/// The student's finished Canvas courses, for the friends feature's "classes I
/// took" list: `GET /api/v1/courses?enrollment_state=completed&include[]=term`.
///
/// Only the descriptor and the term's own name are kept. `PastCourses.extract
/// (fromCanvas:before:)` turns them into `(code, term)` pairs and drops program
/// sites and anything that is not a class, so nothing else about a course (its
/// id, its grades, its dates) is read here.
public enum CanvasConcludedCourses {
    public struct Site: Equatable, Sendable {
        /// `course_code` when it parses to a class code, else `name`.
        public let descriptor: String
        /// A `YYYYTT` term code worked out from `term.name` ("Fall 2025"),
        /// or nil when the term has a name nothing can read ("Default Term").
        public let termCode: String?
        public init(descriptor: String, termCode: String?) {
            self.descriptor = descriptor
            self.termCode = termCode
        }
    }

    /// Decodes one page. Lenient: a course with neither a usable `course_code`
    /// nor a `name` is skipped, a field that is not a string reads as absent. A
    /// body that is not a JSON array is nil, which the caller treats as a
    /// failed read.
    public static func parse(_ data: Data) -> [Site]? {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return nil }
        return array.compactMap { element -> Site? in
            guard let object = element as? [String: Any] else { return nil }
            let code = (object["course_code"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let descriptor: String
            if !code.isEmpty, FriendsCourseCode.normalize(CourseCode.parse(code).code) != nil {
                descriptor = code
            } else if !name.isEmpty {
                descriptor = name
            } else if !code.isEmpty {
                descriptor = code
            } else {
                return nil
            }
            let termName = ((object["term"] as? [String: Any])?["name"] as? String) ?? ""
            return Site(descriptor: descriptor, termCode: termCode(fromName: termName))
        }
    }

    /// "Fall 2025" is "202530", "Spring 2026" "202610", "Summer 2026" "202620";
    /// a name with no season word and a four-digit year is nil.
    public static func termCode(fromName name: String) -> String? {
        let words = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let yearWord = words.first(where: { $0.count == 4 && $0.allSatisfy(\.isNumber) }),
              let year = Int(yearWord) else { return nil }
        let season: Term.Season
        if words.contains("fall") { season = .fall }
        else if words.contains("spring") { season = .spring }
        else if words.contains("summer") { season = .summer }
        else { return nil }
        return "\(year)\(season.rawValue)"
    }

    public typealias Transport = @Sendable (URL) async throws -> (Data, HTTPURLResponse)

    /// Reads the concluded courses with the student's session, at most five
    /// pages of 100. Nil on any failure, so the caller keeps what it has.
    public static func fetch(baseURL: URL, cookies: [HTTPCookie], session: URLSession = .shared) async -> [Site]? {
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

    public static func fetch(baseURL: URL, transport: Transport) async -> [Site]? {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent("api/v1/courses"), resolvingAgainstBaseURL: false
        ) else { return nil }
        components.queryItems = [
            URLQueryItem(name: "enrollment_state", value: "completed"),
            URLQueryItem(name: "include[]", value: "term"),
            URLQueryItem(name: "per_page", value: "100"),
        ]
        var next = components.url
        var sites: [Site] = []
        var pages = 0
        while let url = next, pages < 5 {
            pages += 1
            guard let (data, http) = try? await transport(url), http.statusCode == 200,
                  let page = parse(data) else { return nil }
            sites += page
            next = CanvasGradesClient.nextPageURL(fromLinkHeader: http.value(forHTTPHeaderField: "Link"))
                .flatMap { CanvasGradesClient.isTrustedNextPageURL($0, baseURL: baseURL) ? $0 : nil }
        }
        return sites
    }
}
