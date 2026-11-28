import Foundation
import LowHangingFruitKit

/// What `course-reviews` answers to a `get`: the stored rows, and the codes it
/// wants this phone to read from Penn Course Review next (at most 15).
struct CourseReviewsGetResponse: Decodable, Equatable, Sendable {
    let reviews: [CourseReview]
    let wanted: [String]

    private enum CodingKeys: String, CodingKey { case reviews, wanted }

    init(reviews: [CourseReview], wanted: [String]) {
        self.reviews = reviews
        self.wanted = wanted
    }

    /// Lenient: a row that does not decode is skipped, never the whole answer.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var rows: [CourseReview] = []
        if var list = try? container.nestedUnkeyedContainer(forKey: .reviews) {
            while !list.isAtEnd {
                if let row = try? list.decode(CourseReview.self) {
                    rows.append(row)
                } else {
                    _ = try? list.decode(CourseReviewSkip.self)
                }
            }
        }
        self.reviews = rows
        self.wanted = (try? container.decodeIfPresent([String].self, forKey: .wanted)) ?? []
    }
}

/// Consumes one array element that failed to decode, so the loop moves on.
private struct CourseReviewSkip: Decodable {}

/// What `course-reviews` answers to a `put`.
struct CourseReviewsPutResponse: Decodable, Equatable, Sendable {
    struct Rejection: Decodable, Equatable, Sendable {
        let code: String
        let reason: String
    }

    let stored: Int
    let rejected: [Rejection]

    private enum CodingKeys: String, CodingKey { case stored, rejected }

    init(stored: Int, rejected: [Rejection] = []) {
        self.stored = stored
        self.rejected = rejected
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.stored = (try? container.decodeIfPresent(Int.self, forKey: .stored)) ?? 0
        self.rejected = (try? container.decodeIfPresent([Rejection].self, forKey: .rejected)) ?? []
    }
}

/// The request bodies, with exactly the keys the function reads.
struct CourseReviewsGetRequest: Encodable, Equatable, Sendable {
    let action = "get"
    let codes: [String]

    enum CodingKeys: String, CodingKey { case action, codes }
}

struct CourseReviewsPutRequest: Encodable, Sendable {
    let action = "put"
    let reviews: [CourseReview]

    enum CodingKeys: String, CodingKey { case action, reviews }
}

/// The phone's side of the `course-reviews` function (`backend/PROTOCOL.md` →
/// "Course reviews"). The HTTP mechanics, the auth header, the version header
/// and the 401 retry are `BackendClient.post`'s. A put carries only
/// `CourseReview` values, which hold course-level numbers and no student.
struct CourseReviewsClient: Sendable {
    let client: BackendClient

    /// Seconds a call may take; the default is 60, and a put of fifteen
    /// reviews with plots is the larger body.
    static let timeout: TimeInterval = 45

    init(client: BackendClient) { self.client = client }

    func get(codes: [String]) async throws -> CourseReviewsGetResponse {
        try await client.post("course-reviews", body: CourseReviewsGetRequest(codes: codes), timeout: Self.timeout)
    }

    func put(reviews: [CourseReview]) async throws -> CourseReviewsPutResponse {
        try await client.post("course-reviews", body: CourseReviewsPutRequest(reviews: reviews), timeout: Self.timeout)
    }
}

/// The two calls as a seam, so a pass can be driven without a network.
struct CourseReviewsTransport: Sendable {
    var get: @Sendable (_ codes: [String]) async throws -> CourseReviewsGetResponse
    var put: @Sendable (_ reviews: [CourseReview]) async throws -> CourseReviewsPutResponse

    static func live(_ client: CourseReviewsClient) -> CourseReviewsTransport {
        CourseReviewsTransport(
            get: { codes in try await client.get(codes: codes) },
            put: { reviews in try await client.put(reviews: reviews) })
    }
}
