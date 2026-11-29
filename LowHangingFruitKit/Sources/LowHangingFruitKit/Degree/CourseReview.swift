import Foundation

// Penn Course Review, course level only (docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md).
// These are Penn Course Review's own numbers, rated 0 to 4, shown as they are.
// Nothing here holds an instructor, a comment, the student's PennKey or name.

/// A decode that never throws on a wrong type: the field reads as nil.
private func pcrLenient<Value: Decodable, Key: CodingKey>(
    _ type: Value.Type, in container: KeyedDecodingContainer<Key>, forKey key: Key
) -> Value? {
    let value: Value? = (try? container.decodeIfPresent(Value.self, forKey: key)) ?? nil
    return value
}

private func pcrFinite(_ value: Double?) -> Double? {
    guard let value, value.isFinite else { return nil }
    return value
}

public struct CourseReviewRatings: Codable, Sendable, Equatable {
    public var courseQuality: Double?
    public var instructorQuality: Double?
    public var difficulty: Double?
    public var workRequired: Double?
    public var amountLearned: Double?

    public init(
        courseQuality: Double? = nil, instructorQuality: Double? = nil, difficulty: Double? = nil,
        workRequired: Double? = nil, amountLearned: Double? = nil
    ) {
        self.courseQuality = courseQuality
        self.instructorQuality = instructorQuality
        self.difficulty = difficulty
        self.workRequired = workRequired
        self.amountLearned = amountLearned
    }

    private enum CodingKeys: String, CodingKey {
        case courseQuality, instructorQuality, difficulty, workRequired, amountLearned
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.courseQuality = pcrFinite(pcrLenient(Double.self, in: c, forKey: .courseQuality))
        self.instructorQuality = pcrFinite(pcrLenient(Double.self, in: c, forKey: .instructorQuality))
        self.difficulty = pcrFinite(pcrLenient(Double.self, in: c, forKey: .difficulty))
        self.workRequired = pcrFinite(pcrLenient(Double.self, in: c, forKey: .workRequired))
        self.amountLearned = pcrFinite(pcrLenient(Double.self, in: c, forKey: .amountLearned))
    }

    public var isEmpty: Bool {
        courseQuality == nil && instructorQuality == nil && difficulty == nil
            && workRequired == nil && amountLearned == nil
    }
}

public struct CourseReviewRegistration: Codable, Sendable, Equatable {
    public var finalEnrollment: Double?
    public var percentOpen: Double?
    public var numOpenings: Double?
    public var filledInAdvReg: Double?
    public var semesterCount: Double?

    public init(
        finalEnrollment: Double? = nil, percentOpen: Double? = nil, numOpenings: Double? = nil,
        filledInAdvReg: Double? = nil, semesterCount: Double? = nil
    ) {
        self.finalEnrollment = finalEnrollment
        self.percentOpen = percentOpen
        self.numOpenings = numOpenings
        self.filledInAdvReg = filledInAdvReg
        self.semesterCount = semesterCount
    }

    private enum CodingKeys: String, CodingKey {
        case finalEnrollment, percentOpen, numOpenings, filledInAdvReg, semesterCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.finalEnrollment = pcrFinite(pcrLenient(Double.self, in: c, forKey: .finalEnrollment))
        self.percentOpen = pcrFinite(pcrLenient(Double.self, in: c, forKey: .percentOpen))
        self.numOpenings = pcrFinite(pcrLenient(Double.self, in: c, forKey: .numOpenings))
        self.filledInAdvReg = pcrFinite(pcrLenient(Double.self, in: c, forKey: .filledInAdvReg))
        self.semesterCount = pcrFinite(pcrLenient(Double.self, in: c, forKey: .semesterCount))
    }
}

/// Two small curves over the add/drop period, each a list of [x, y] pairs.
public struct CourseReviewPlots: Codable, Sendable, Equatable {
    public var percentOpen: [[Double]]?
    public var demand: [[Double]]?

    public init(percentOpen: [[Double]]? = nil, demand: [[Double]]? = nil) {
        self.percentOpen = percentOpen
        self.demand = demand
    }

    private enum CodingKeys: String, CodingKey { case percentOpen, demand }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.percentOpen = Self.pairs(pcrLenient([[Double]].self, in: c, forKey: .percentOpen))
        self.demand = Self.pairs(pcrLenient([[Double]].self, in: c, forKey: .demand))
    }

    /// Keeps only well-formed finite pairs; nil when none remain.
    static func pairs(_ raw: [[Double]]?) -> [[Double]]? {
        guard let raw else { return nil }
        let kept = raw.filter { $0.count == 2 && $0[0].isFinite && $0[1].isFinite }
        return kept.isEmpty ? nil : kept
    }
}

public struct CourseReview: Codable, Sendable, Equatable, Identifiable {
    public var id: String { code }

    /// Penn Course Review's canonical code, "CIS-1200".
    public var code: String
    /// The code that was asked for; differs from `code` for an old or cross-listed code.
    public var requested: String
    public var name: String?
    public var aliases: [String]
    public var latestSemester: String?
    public var numSemesters: Int?
    public var numSections: Int?
    public var numSectionsRecent: Int?
    public var average: CourseReviewRatings
    public var recent: CourseReviewRatings
    public var registration: CourseReviewRegistration?
    public var plots: CourseReviewPlots?
    /// Penn Course Review answered 404: nothing is known for this code.
    public var missing: Bool
    public var fetchedAt: Date?

    public init(
        code: String, requested: String? = nil, name: String? = nil, aliases: [String] = [],
        latestSemester: String? = nil, numSemesters: Int? = nil, numSections: Int? = nil,
        numSectionsRecent: Int? = nil, average: CourseReviewRatings = CourseReviewRatings(),
        recent: CourseReviewRatings = CourseReviewRatings(),
        registration: CourseReviewRegistration? = nil, plots: CourseReviewPlots? = nil,
        missing: Bool = false, fetchedAt: Date? = nil
    ) {
        self.code = code
        self.requested = requested ?? code
        self.name = name
        self.aliases = aliases
        self.latestSemester = latestSemester
        self.numSemesters = numSemesters
        self.numSections = numSections
        self.numSectionsRecent = numSectionsRecent
        self.average = average
        self.recent = recent
        self.registration = registration
        self.plots = plots
        self.missing = missing
        self.fetchedAt = fetchedAt
    }

    private enum CodingKeys: String, CodingKey {
        case code, requested, name, aliases, latestSemester, numSemesters, numSections
        case numSectionsRecent, average, recent, registration, plots, missing, fetchedAt
    }

    /// Only the code is required; everything else reads as absent.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let code = try c.decode(String.self, forKey: .code)
        self.code = code
        self.requested = pcrLenient(String.self, in: c, forKey: .requested) ?? code
        self.name = pcrLenient(String.self, in: c, forKey: .name)
        self.aliases = pcrLenient([String].self, in: c, forKey: .aliases) ?? []
        self.latestSemester = pcrLenient(String.self, in: c, forKey: .latestSemester)
        self.numSemesters = pcrLenient(Int.self, in: c, forKey: .numSemesters)
        self.numSections = pcrLenient(Int.self, in: c, forKey: .numSections)
        self.numSectionsRecent = pcrLenient(Int.self, in: c, forKey: .numSectionsRecent)
        self.average = pcrLenient(CourseReviewRatings.self, in: c, forKey: .average) ?? CourseReviewRatings()
        self.recent = pcrLenient(CourseReviewRatings.self, in: c, forKey: .recent) ?? CourseReviewRatings()
        self.registration = pcrLenient(CourseReviewRegistration.self, in: c, forKey: .registration)
        self.plots = pcrLenient(CourseReviewPlots.self, in: c, forKey: .plots)
        self.missing = pcrLenient(Bool.self, in: c, forKey: .missing) ?? false
        self.fetchedAt = pcrLenient(Date.self, in: c, forKey: .fetchedAt)
    }

    /// What a 404 is stored as, so nobody asks for the code again for a while.
    public static func missingMarker(requested: String, at date: Date? = nil) -> CourseReview {
        CourseReview(code: requested, requested: requested, missing: true, fetchedAt: date)
    }
}

/// Penn Course Review writes "CIS-1200"; the app writes "CIS 1200".
public enum PCRCode {
    /// "CIS 1200", "cis1200" and "CIS-1200" all give "CIS-1200"; nil when the
    /// text is not shaped like a course code (`^[A-Z]{2,5}-[0-9]{3,4}[A-Z]?$`).
    public static func pcr(_ catalogCode: String) -> String? {
        let squeezed = catalogCode.uppercased().filter { $0 != " " && $0 != "-" && $0 != "\u{00A0}" }
        var letters = ""
        var rest = ""
        for ch in squeezed {
            if rest.isEmpty, ch.isASCII, ch.isLetter {
                letters.append(ch)
            } else {
                rest.append(ch)
            }
        }
        guard (2...5).contains(letters.count) else { return nil }
        let chars = Array(rest)
        guard chars.count >= 3, chars.count <= 5 else { return nil }
        let isDigit: (Character) -> Bool = { $0.isASCII && $0.isNumber }
        var digits = 0
        for ch in chars where isDigit(ch) { digits += 1 }
        let tail = chars.count - digits
        guard tail <= 1, (3...4).contains(digits) else { return nil }
        // Digits first, a single trailing letter at most.
        if tail == 1 {
            guard let last = chars.last, last.isASCII, last.isLetter else { return nil }
        }
        return letters + "-" + rest
    }

    /// "CIS-1200" gives "CIS 1200".
    public static func catalog(_ pcr: String) -> String {
        pcr.replacingOccurrences(of: "-", with: " ")
    }
}

/// A lookup of reviews by catalog code ("CIS 1200"), covering each review's
/// canonical code, the code that was asked for and every alias.
public enum CourseReviewIndex {
    public static func build(_ reviews: [CourseReview]) -> [String: CourseReview] {
        var index: [String: CourseReview] = [:]
        // Aliases first, so a canonical code always wins a clash; but a real
        // review always beats a tombstone for the same key, whichever way the
        // key was reached (a poisoned or stale "nothing known" never hides one).
        for review in reviews {
            for name in review.aliases + [review.requested] {
                guard let pcr = PCRCode.pcr(name) else { continue }
                let key = PCRCode.catalog(pcr)
                if let held = index[key] {
                    if held.missing && !review.missing { index[key] = review }
                } else {
                    index[key] = review
                }
            }
        }
        for review in reviews {
            guard let pcr = PCRCode.pcr(review.code) else { continue }
            let key = PCRCode.catalog(pcr)
            if let held = index[key], review.missing, !held.missing { continue }
            index[key] = review
        }
        return index
    }

    public static func review(for catalogCode: String, in index: [String: CourseReview]) -> CourseReview? {
        guard let pcr = PCRCode.pcr(catalogCode) else { return nil }
        return index[PCRCode.catalog(pcr)]
    }
}

/// When a kept row is still good enough not to ask about its code again.
public enum CourseReviewFreshness {
    /// A row with numbers; the server's own staleness (45 days).
    public static let dataTTL: TimeInterval = 45 * 24 * 60 * 60
    /// A "nothing known" marker goes stale sooner (7 days), so a poisoned or
    /// mistaken one is not kept for a month and a half.
    public static let tombstoneTTL: TimeInterval = 7 * 24 * 60 * 60
    /// A code the portal was asked for is not asked for again this soon,
    /// whether it was read, unknown or answered with an error status.
    public static let retryAfter: TimeInterval = 6 * 60 * 60

    public static func isFresh(_ review: CourseReview, now: Date) -> Bool {
        guard let at = review.fetchedAt else { return false }
        let age = now.timeIntervalSince(at)
        if age < 0 { return true }
        return age <= (review.missing ? tombstoneTTL : dataTTL)
    }

    /// The codes ("CIS-1200") the phone has no fresh row for, in order. Only
    /// these are sent to the server's `get`: a run with everything cached
    /// makes no request.
    public static func codesToAsk(_ codes: [String], index: [String: CourseReview], now: Date) -> [String] {
        codes.filter { code in
            guard let held = CourseReviewIndex.review(for: code, in: index) else { return true }
            return !isFresh(held, now: now)
        }
    }

    /// `wanted` without the codes tried within `retryAfter` (`lastTried`).
    public static func readable(_ wanted: [String], lastTried: [String: Date], now: Date) -> [String] {
        wanted.filter { code in
            guard let at = lastTried[code] else { return true }
            return now.timeIntervalSince(at) >= retryAfter || now < at
        }
    }

    /// The portal's one decision about a failed PennKey submission, as a pure
    /// rule: only an attempt that typed the PennKey and ended while still on
    /// Penn's IdP or Duo counts against the shared budget; one that got back
    /// to Penn Course Review proved the PennKey, whatever failed after.
    public enum Standing: Sendable, Equatable { case none, failed, succeeded }
    public enum HostKind: Sendable, Equatable { case other, penn, platform, site }

    public static func credentialStanding(typed: Bool, reachedSite: Bool, endedOn: HostKind) -> Standing {
        guard typed else { return .none }
        if reachedSite { return .succeeded }
        return endedOn == .penn ? .failed : .none
    }
}
