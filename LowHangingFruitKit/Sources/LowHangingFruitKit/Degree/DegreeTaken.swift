import Foundation

// One answer to "has the student already taken (or registered for) this
// course?" (2026-12-11; Marco saw degree mode suggest a class he had taken).
//
// Until then every place that offers or writes a class built its own set of
// exact normalized codes (the add sheet's list, the brief's `taken`, the
// brief's addable list, the chat's `apply`), and the one path that writes the
// server planner's whole schedule into the plan (`applyEnginePlan`) checked
// nothing at all but the plan's own earlier terms. Exact codes miss a course
// that is the same course under another name: a cross-listed code (NETS 1500
// taken, CIS 1500 offered) or Penn's 2022 renumbering (CIS 120 on the record,
// CIS 1200 offered). The wrong fix is a fifth and sixth exact-match set, or
// trusting the server because its list was built from the same audit: the
// planner reads codes as Penn Labs spells them today, the audit as Penn spelled
// them the semester the student took the course.
//
// This type is built once from the audits, the history and the cached Penn
// Course Review aliases, and every surface asks it. It only ever WIDENS
// "taken". The cost of a false match is a class that is not suggested, which
// the student can still add by hand; the cost of a miss is the report that
// started this.

/// A course the gate left out, and whether it was only registered.
public struct DegreeTakenDrop: Sendable, Equatable {
    public let code: String
    public let registered: Bool

    public init(code: String, registered: Bool) {
        self.code = code
        self.registered = registered
    }
}

public struct DegreeTaken: Sendable, Equatable {
    /// Variant key (normalized) -> the record's own code (normalized).
    private let index: [String: String]
    /// Record codes (normalized) the audit shows only as registered
    /// ("in progress"), never as finished.
    private let registeredOnly: Set<String>

    public static let empty = DegreeTaken(audits: [], history: [:], reviews: [:])

    /// `reviews` is `state.courseReviews`: keyed by catalog code, each value
    /// naming Penn Course Review's canonical code, the code asked for and the
    /// cross-listed or older aliases. It may be empty; exact codes and the
    /// renumbering rule still apply.
    ///
    /// AP, transfer and substituted credit count when Penn's audit gives the
    /// row a course code: `audit.courses` holds every course applied to any
    /// rule of any block, fall-through blocks included, and the decoder never
    /// sets `isTransfer`. A row with no code is not guessed at.
    public init(audits: [DegreeLabeledAudit], history: [String: [String]], reviews: [String: CourseReview]) {
        var finished = Set<String>()
        var registered = Set<String>()
        for entry in audits {
            for course in entry.audit.courses {
                let code = DegreePlanMath.normalizedCode(course.code)
                guard Self.isCourseCode(code) else { continue }
                if course.isInProgress { registered.insert(code) } else { finished.insert(code) }
            }
        }
        for key in history.keys.sorted() {
            for raw in history[key] ?? [] {
                let code = DegreePlanMath.normalizedCode(raw)
                if Self.isCourseCode(code) { finished.insert(code) }
            }
        }
        let base = finished.union(registered)

        // Alias groups: one review's canonical, requested and alias codes are
        // one course. A group touching a record code adds all its members.
        var groups: [[String]] = []
        var seenGroups = Set<[String]>()
        for review in reviews.values where !review.missing {
            var members: [String] = []
            for name in [review.code, review.requested] + review.aliases {
                let code = Self.catalogForm(name)
                if Self.isCourseCode(code), !members.contains(code) { members.append(code) }
            }
            members.sort()
            if members.count > 1, seenGroups.insert(members).inserted { groups.append(members) }
        }

        var index: [String: String] = [:]
        func add(_ variant: String, for code: String) {
            if index[variant] == nil { index[variant] = code }
        }
        for code in base.sorted() {
            add(code, for: code)
            for variant in Self.renumbered(code) { add(variant, for: code) }
        }
        // Aliases are matched on the group's members, renumbered forms too, so
        // a record's "CIS 120" meets a review group that names "CIS 1200".
        for members in groups {
            var anchor: String?
            for member in members {
                if let hit = index[member] { anchor = hit; break }
            }
            guard let anchor else { continue }
            for member in members {
                add(member, for: anchor)
                for variant in Self.renumbered(member) { add(variant, for: anchor) }
            }
        }
        self.index = index
        // Registered only: no finished copy of the record's code anywhere.
        self.registeredOnly = registered.subtracting(finished)
    }

    /// The record's code that `code` is the same course as, or nil. Wildcards
    /// and empty codes are never taken.
    public func match(_ code: String) -> String? {
        let normalized = DegreePlanMath.normalizedCode(Self.catalogForm(code))
        guard Self.isCourseCode(normalized) else { return nil }
        return index[normalized]
    }

    public func contains(_ code: String) -> Bool { match(code) != nil }

    /// Whether the record shows the course only as registered.
    public func isRegisteredOnly(_ code: String) -> Bool {
        guard let hit = match(code) else { return false }
        return registeredOnly.contains(hit)
    }

    /// The drop to report for a code the gate removed.
    public func drop(_ code: String) -> DegreeTakenDrop? {
        guard let hit = match(code) else { return nil }
        return DegreeTakenDrop(code: DegreePlanMath.normalizedCode(code), registered: registeredOnly.contains(hit))
    }

    // MARK: Pieces

    private static func isCourseCode(_ code: String) -> Bool {
        !code.isEmpty && !code.contains("@")
    }

    /// "CIS-1200" (Penn Course Review's hyphen form) becomes "CIS 1200".
    private static func catalogForm(_ raw: String) -> String {
        PCRCode.catalog(raw)
    }

    /// Penn renumbered courses from three to four digits in 2022 by appending
    /// a zero for most of them ("CIS 120" became "CIS 1200"). This is that
    /// convention, not a verified per-course table: it pairs `SUBJ NNN` with
    /// `SUBJ NNN0` and nothing looser (no trailing letters, no other digit
    /// counts, no other subject).
    static func renumbered(_ code: String) -> [String] {
        let parts = code.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count == 2 else { return [] }
        let digits = String(parts[1])
        guard digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return [] }
        if digits.count == 3 { return ["\(parts[0]) \(digits)0"] }
        if digits.count == 4, digits.hasSuffix("0") { return ["\(parts[0]) \(digits.dropLast())"] }
        return []
    }
}

extension DegreeAdvisor {
    /// The line under a reply when the gate left classes out, e.g. "left out
    /// CIS 1200 · you've taken it". Nil when nothing was left out. A mixed set
    /// reads "already on your record".
    public static func leftOutNote(_ drops: [DegreeTakenDrop]) -> String? {
        var codes: [String] = []
        var registered = 0
        for drop in drops where !codes.contains(drop.code) {
            codes.append(drop.code)
            if drop.registered { registered += 1 }
        }
        guard !codes.isEmpty else { return nil }
        let list = codes.prefix(6).joined(separator: ", ") + (codes.count > 6 ? " +\(codes.count - 6)" : "")
        let reason: String
        if registered == codes.count {
            reason = "you're registered"
        } else if registered > 0 {
            reason = "already on your record"
        } else {
            reason = codes.count == 1 ? "you've taken it" : "you've taken them"
        }
        return "left out \(list) · \(reason)"
    }
}
