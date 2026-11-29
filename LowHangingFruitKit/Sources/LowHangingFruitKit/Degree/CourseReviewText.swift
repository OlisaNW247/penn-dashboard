import Foundation

/// The words under a course and a semester. Penn Course Review's own figures
/// are shown as they are (no "≈"); a sum across a semester is this app's
/// estimate and carries one. Never "average", "recommended" or "hours".
public enum CourseReviewText {
    /// 2.7
    public static func oneDecimal(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    /// "pcr · work 2.7 · difficulty 3.1", leaving out a part that is missing;
    /// nil when both are missing or Penn Course Review knows nothing of it.
    public static func courseLine(_ review: CourseReview) -> String? {
        if review.missing { return nil }
        var parts: [String] = []
        if let work = review.average.workRequired { parts.append("work \(oneDecimal(work))") }
        if let difficulty = review.average.difficulty { parts.append("difficulty \(oneDecimal(difficulty))") }
        if parts.isEmpty { return nil }
        return (["pcr"] + parts).joined(separator: " · ")
    }

    /// The work figures of a semester's courses added up. `total` counts every
    /// code, `rated` those with a work figure.
    public static func semesterWork(
        codes: [String], index: [String: CourseReview]
    ) -> (sum: Double, rated: Int, total: Int) {
        var sum = 0.0
        var rated = 0
        for code in codes {
            if let review = CourseReviewIndex.review(for: code, in: index), !review.missing,
               let work = review.average.workRequired {
                sum += work
                rated += 1
            }
        }
        return (sum, rated, codes.count)
    }

    /// "≈ work 11", or "≈ work 11 · 4 of 5 rated" when some are unrated; nil
    /// when none is rated. Whole number from 10 up, one decimal below.
    public static func workLine(sum: Double, rated: Int, total: Int) -> String? {
        guard rated > 0 else { return nil }
        let figure = sum >= 10 ? String(Int(sum.rounded())) : oneDecimal(sum)
        if rated >= total { return "≈ work \(figure)" }
        return "≈ work \(figure) · \(rated) of \(total) rated"
    }
}
