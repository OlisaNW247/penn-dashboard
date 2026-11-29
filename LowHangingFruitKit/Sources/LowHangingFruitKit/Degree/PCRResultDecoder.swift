import Foundation

/// What the `courses` page script found: reviews, codes Penn Course Review does
/// not know (404), and whether the session was refused (403) before the end.
public struct PCRCoursesResult: Sendable, Equatable {
    public var reviews: [CourseReview]
    public var missing: [String]
    public var signedOut: Bool

    public init(reviews: [CourseReview] = [], missing: [String] = [], signedOut: Bool = false) {
        self.reviews = reviews
        self.missing = missing
        self.signedOut = signedOut
    }
}

/// Decodes the JSON string `PCRScripts.courses` returns. Lenient: an entry with
/// no usable code is skipped, a wrong-typed field reads as absent, and a reply
/// that is not JSON at all is nil.
public enum PCRResultDecoder {
    public static func decodeCourses(_ json: String, now: Date = Date()) -> PCRCoursesResult? {
        guard let data = json.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data),
              let root = parsed as? [String: Any] else { return nil }
        var result = PCRCoursesResult()
        result.signedOut = (root["signedOut"] as? Bool) == true
        let entries = root["results"] as? [Any] ?? []
        for entry in entries {
            guard let item = entry as? [String: Any],
                  let requested = string(item["requested"]), !requested.isEmpty else { continue }
            if (item["missing"] as? Bool) == true {
                if !result.missing.contains(requested) { result.missing.append(requested) }
                continue
            }
            if item["error"] != nil { continue }
            guard let code = string(item["code"]), !code.isEmpty else { continue }

            var aliases: [String] = []
            for name in strings(item["aliases"]) + strings(item["historical_codes"]) + [requested] {
                if name != code && !aliases.contains(name) { aliases.append(name) }
            }
            let average = dictionary(item["average"])
            let recent = dictionary(item["recent"])
            let registration = CourseReviewRegistration(
                finalEnrollment: number(average["finalEnrollment"]),
                percentOpen: number(average["percentOpen"]),
                numOpenings: number(average["numOpenings"]),
                filledInAdvReg: number(average["filledInAdvReg"]),
                semesterCount: number(average["semesterCount"]))
            let hasRegistration = registration != CourseReviewRegistration()

            var plots: CourseReviewPlots?
            if let raw = item["plots"] as? [String: Any] {
                let built = CourseReviewPlots(
                    percentOpen: CourseReviewPlots.pairs(curve(raw["percentOpen"])),
                    demand: CourseReviewPlots.pairs(curve(raw["demand"])))
                if built.percentOpen != nil || built.demand != nil { plots = built }
            }

            result.reviews.append(CourseReview(
                code: code, requested: requested, name: string(item["name"]), aliases: aliases,
                latestSemester: string(item["latest_semester"]),
                numSemesters: whole(item["num_semesters"]),
                numSections: whole(item["num_sections"]),
                numSectionsRecent: whole(item["num_sections_recent"]),
                average: ratings(average), recent: ratings(recent),
                registration: hasRegistration ? registration : nil,
                plots: plots, missing: false, fetchedAt: now))
        }
        return result
    }

    private static func ratings(_ d: [String: Any]) -> CourseReviewRatings {
        CourseReviewRatings(
            courseQuality: number(d["courseQuality"]),
            instructorQuality: number(d["instructorQuality"]),
            difficulty: number(d["difficulty"]),
            workRequired: number(d["workRequired"]),
            amountLearned: number(d["amountLearned"]))
    }

    private static func dictionary(_ value: Any?) -> [String: Any] {
        value as? [String: Any] ?? [:]
    }

    private static func string(_ value: Any?) -> String? {
        value as? String
    }

    private static func strings(_ value: Any?) -> [String] {
        (value as? [Any] ?? []).compactMap { $0 as? String }
    }

    private static func number(_ value: Any?) -> Double? {
        guard let d = value as? Double, d.isFinite else { return nil }
        return d
    }

    private static func whole(_ value: Any?) -> Int? {
        guard let d = number(value), abs(d) < 1_000_000_000 else { return nil }
        return Int(d)
    }

    private static func curve(_ value: Any?) -> [[Double]]? {
        guard let rows = value as? [Any] else { return nil }
        return rows.compactMap { row -> [Double]? in
            guard let pair = row as? [Any], pair.count == 2,
                  let x = number(pair[0]), let y = number(pair[1]) else { return nil }
            return [x, y]
        }
    }
}
