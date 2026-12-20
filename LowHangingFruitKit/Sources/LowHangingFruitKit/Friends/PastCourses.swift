import Foundation

/// Which classes the student took before this term, as `(code, term)` pairs for
/// `past_courses`. Two sources: Canvas site descriptors with their term code,
/// and the degree screen's per-term history (`DegreeSnapshot.history`, term
/// code to course codes). Only names that are real classes survive: a program
/// site ("TAP 2028") is dropped by `NonClassCanvasSite`, and anything whose
/// code does not fit the server's normal form is dropped here, because the
/// server would drop it anyway and it should never leave the phone.
public enum PastCourses {
    /// "202530" is "fall 2025". Summer and spring likewise; nil for anything
    /// that is not a term code.
    public static func termLabel(code: String) -> String? {
        guard let term = Term(code: code) else { return nil }
        return "\(term.season.name.lowercased()) \(term.year)"
    }

    /// From Canvas site names: each descriptor is parsed with `CourseCode`,
    /// its own term code (or `termCode` when the name has none) decides the
    /// term, and only terms strictly before `current` are kept.
    public static func extract(fromCanvas sites: [(descriptor: String, termCode: String?)],
                               before current: Term) -> [PastCourse] {
        var out: [PastCourse] = []
        for site in sites {
            let raw = site.descriptor
            if NonClassCanvasSite.matches(raw) { continue }
            let parsed = CourseCode.parse(raw)
            if NonClassCanvasSite.matches(parsed.code) { continue }
            guard let code = FriendsCourseCode.normalize(parsed.code) else { continue }
            let term = parsed.term ?? site.termCode.flatMap(Term.init(code:))
            guard let term, term < current, let label = termLabel(code: term.code) else { continue }
            out.append(PastCourse(code: code, term: label, section: PastCourse.validSection(parsed.section)))
        }
        return finalize(out)
    }

    /// From the degree history: term code to course codes. Terms before
    /// `current` only (the current and future terms are what the student is in
    /// now or has registered, which Canvas enrollment already tells the server).
    public static func extract(fromTimeline timeline: [String: [String]], before current: Term) -> [PastCourse] {
        var out: [PastCourse] = []
        for (termCode, codes) in timeline {
            guard let term = Term(code: termCode), term < current, let label = termLabel(code: termCode) else { continue }
            for raw in codes {
                if NonClassCanvasSite.matches(raw) { continue }
                guard let code = FriendsCourseCode.normalize(raw) else { continue }
                out.append(PastCourse(code: code, term: label))
            }
        }
        return finalize(out)
    }

    /// Deduplicated by (code, term) and ordered newest term first, then by
    /// code, and capped at the server's 80 (it keeps 80 and drops the rest;
    /// sending fewer is cheaper and the order decides which survive). When the
    /// same class and term arrives from both sources, the copy with a section
    /// wins, so the degree history never erases what Canvas knew.
    public static func finalize(_ courses: [PastCourse], limit: Int = 80) -> [PastCourse] {
        var byKey: [String: PastCourse] = [:]
        var order: [String] = []
        for course in courses {
            let key = "\(course.code)@\(course.term)"
            if let kept = byKey[key] {
                if kept.section == nil, course.section != nil { byKey[key] = course }
            } else {
                byKey[key] = course
                order.append(key)
            }
        }
        let unique = order.compactMap { byKey[$0] }
        let sorted = unique.sorted {
            let a = sortKey($0.term), b = sortKey($1.term)
            return a != b ? a > b : $0.code < $1.code
        }
        return Array(sorted.prefix(limit))
    }

    /// A string that changes exactly when the upload would, to skip a send.
    public static func signature(_ courses: [PastCourse]) -> String {
        finalize(courses).map { "\($0.code)@\($0.term)#\($0.section ?? "")" }.joined(separator: "|")
    }

    private static func sortKey(_ label: String) -> Int {
        let parts = label.split(separator: " ")
        guard parts.count == 2, let year = Int(parts[1]) else { return 0 }
        let season: Int
        switch parts[0] {
        case "spring": season = 1
        case "summer": season = 2
        case "fall": season = 3
        default: season = 0
        }
        return year * 10 + season
    }
}
