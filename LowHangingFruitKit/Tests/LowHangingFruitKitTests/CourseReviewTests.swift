import Foundation
import Testing
@testable import LowHangingFruitKit

@Suite("Course review")
struct CourseReviewTests {
    private static func review(
        _ code: String, work: Double? = nil, difficulty: Double? = nil,
        aliases: [String] = [], missing: Bool = false
    ) -> CourseReview {
        CourseReview(
            code: code, aliases: aliases,
            average: CourseReviewRatings(difficulty: difficulty, workRequired: work),
            missing: missing)
    }

    // MARK: codes

    @Test("codes go to Penn Course Review's shape and back")
    func codes() {
        #expect(PCRCode.pcr("CIS 1200") == "CIS-1200")
        #expect(PCRCode.pcr("cis1200") == "CIS-1200")
        #expect(PCRCode.pcr("CIS-1200") == "CIS-1200")
        #expect(PCRCode.pcr("  math 2400 ") == "MATH-2400")
        #expect(PCRCode.pcr("CIS 120") == "CIS-120")
        #expect(PCRCode.pcr("BIOL 1101A") == "BIOL-1101A")
        #expect(PCRCode.catalog("CIS-1200") == "CIS 1200")
    }

    @Test("a string that is not a course code is refused")
    func rejects() {
        for bad in ["", "CIS", "1200", "C 1200", "ABCDEF 1200", "CIS 12", "CIS 12000", "CIS 12AB", "CIS 1A200", "CIS 1200 ext"] {
            #expect(PCRCode.pcr(bad) == nil, "\(bad)")
        }
    }

    @Test("the index finds a review by its code, the code asked for and aliases")
    func index() {
        var old = Self.review("CIS-1200", work: 2.7, aliases: ["CIS-120", "ESE-1200"])
        old.requested = "CIS-120"
        let other = Self.review("MATH-2400")
        let built = CourseReviewIndex.build([old, other])
        #expect(CourseReviewIndex.review(for: "CIS 1200", in: built)?.code == "CIS-1200")
        #expect(CourseReviewIndex.review(for: "cis120", in: built)?.code == "CIS-1200")
        #expect(CourseReviewIndex.review(for: "ESE 1200", in: built)?.code == "CIS-1200")
        #expect(CourseReviewIndex.review(for: "MATH 2400", in: built)?.code == "MATH-2400")
        #expect(CourseReviewIndex.review(for: "CIS 9999", in: built) == nil)
        #expect(CourseReviewIndex.review(for: "nonsense", in: built) == nil)
    }

    @Test("a canonical code wins over another review's alias")
    func canonicalWins() {
        let a = Self.review("CIS-1200", aliases: ["CIS-1210"])
        let b = Self.review("CIS-1210")
        let built = CourseReviewIndex.build([a, b])
        #expect(CourseReviewIndex.review(for: "CIS 1210", in: built)?.code == "CIS-1210")
    }

    @Test("a real review beats a tombstone for the same key, by code or by alias, in either order")
    func realBeatsTombstone() {
        let real = Self.review("CIS-1200", work: 2.7, aliases: ["CIS-120"])
        let tomb = CourseReview.missingMarker(requested: "CIS-120")
        for order in [[real, tomb], [tomb, real]] {
            let built = CourseReviewIndex.build(order)
            #expect(CourseReviewIndex.review(for: "CIS 120", in: built)?.missing == false)
            #expect(CourseReviewIndex.review(for: "CIS 1200", in: built)?.missing == false)
        }
        // A tombstone whose canonical code is a real review's alias does not hide it either.
        let aliasHolder = Self.review("CIS-1210", work: 1.0, aliases: ["ESE-1210"])
        let tombOnAlias = CourseReview.missingMarker(requested: "ESE-1210")
        for order in [[aliasHolder, tombOnAlias], [tombOnAlias, aliasHolder]] {
            let built = CourseReviewIndex.build(order)
            #expect(CourseReviewIndex.review(for: "ESE 1210", in: built)?.missing == false)
        }
    }

    @Test("freshness: data 45 days, a tombstone 7, nothing without a date")
    func freshness() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        var data = Self.review("CIS-1200", work: 2)
        data.fetchedAt = now.addingTimeInterval(-44 * day)
        #expect(CourseReviewFreshness.isFresh(data, now: now))
        data.fetchedAt = now.addingTimeInterval(-46 * day)
        #expect(!CourseReviewFreshness.isFresh(data, now: now))
        var tomb = CourseReview.missingMarker(requested: "CIS-9999")
        tomb.fetchedAt = now.addingTimeInterval(-6 * day)
        #expect(CourseReviewFreshness.isFresh(tomb, now: now))
        tomb.fetchedAt = now.addingTimeInterval(-8 * day)
        #expect(!CourseReviewFreshness.isFresh(tomb, now: now))
        #expect(!CourseReviewFreshness.isFresh(Self.review("CIS-1200"), now: now))
    }

    @Test("only codes with no fresh kept row are asked about; all cached asks nothing")
    func codesToAsk() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var fresh = Self.review("CIS-1200", work: 2)
        fresh.fetchedAt = now.addingTimeInterval(-86_400)
        var stale = Self.review("CIS-1210", work: 2)
        stale.fetchedAt = now.addingTimeInterval(-60 * 86_400)
        let index = CourseReviewIndex.build([fresh, stale])
        #expect(CourseReviewFreshness.codesToAsk(["CIS-1200", "CIS-1210", "MATH-2400"], index: index, now: now)
                == ["CIS-1210", "MATH-2400"])
        #expect(CourseReviewFreshness.codesToAsk(["CIS-1200"], index: index, now: now).isEmpty)
    }

    @Test("a code tried within six hours is not read again")
    func readable() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let tried = ["CIS-1200": now.addingTimeInterval(-3 * 3600), "CIS-1210": now.addingTimeInterval(-7 * 3600)]
        #expect(CourseReviewFreshness.readable(["CIS-1200", "CIS-1210", "MATH-2400"], lastTried: tried, now: now)
                == ["CIS-1210", "MATH-2400"])
    }

    @Test("a failed PennKey submission counts only when typed and still on Penn's sign-in")
    func credentialStanding() {
        typealias F = CourseReviewFreshness
        let kinds: [F.HostKind] = [.other, .penn, .platform, .site]
        for kind in kinds {
            #expect(F.credentialStanding(typed: false, reachedSite: false, endedOn: kind) == .none)
            #expect(F.credentialStanding(typed: false, reachedSite: true, endedOn: kind) == .none)
            // Reaching the site after typing proves the PennKey, wherever it ended.
            #expect(F.credentialStanding(typed: true, reachedSite: true, endedOn: kind) == .succeeded)
        }
        #expect(F.credentialStanding(typed: true, reachedSite: false, endedOn: .penn) == .failed)
        #expect(F.credentialStanding(typed: true, reachedSite: false, endedOn: .platform) == .none)
        #expect(F.credentialStanding(typed: true, reachedSite: false, endedOn: .other) == .none)
        #expect(F.credentialStanding(typed: true, reachedSite: false, endedOn: .site) == .none)
    }

    // MARK: decoder

    private static let sample = """
    {"results": [
      {"requested": "CIS-120", "code": "CIS-1200", "name": "Programming Languages I",
       "aliases": ["ESE-1200"], "historical_codes": ["CIS-120", "CIS-1200"],
       "latest_semester": "2025C", "num_semesters": 9, "num_sections": 31, "num_sections_recent": 4,
       "registration_metrics": true,
       "average": {"courseQuality": 3.1, "instructorQuality": 3.2, "difficulty": 3.0, "workRequired": 2.7,
                   "amountLearned": 3.3, "finalEnrollment": 180.5, "percentOpen": 0.4, "numOpenings": 2,
                   "filledInAdvReg": 0.5, "semesterCount": 9},
       "recent": {"courseQuality": 3.4, "workRequired": 2.9},
       "plots": {"percentOpen": [[0, 0.5], [0.5, 0.2], [1]], "demand": null}},
      {"requested": "XXXX-9999", "missing": true},
      {"requested": "BAD-1000", "error": 500}
    ]}
    """

    @Test("a script answer decodes, with aliases merged and de-duplicated")
    func decodes() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let result = try #require(PCRResultDecoder.decodeCourses(Self.sample, now: now))
        #expect(!result.signedOut)
        #expect(result.missing == ["XXXX-9999"])
        #expect(result.reviews.count == 1)
        let r = result.reviews[0]
        #expect(r.code == "CIS-1200")
        #expect(r.requested == "CIS-120")
        #expect(r.aliases == ["ESE-1200", "CIS-120"])
        #expect(r.name == "Programming Languages I")
        #expect(r.latestSemester == "2025C")
        #expect(r.numSemesters == 9)
        #expect(r.numSections == 31)
        #expect(r.numSectionsRecent == 4)
        #expect(r.average.workRequired == 2.7)
        #expect(r.average.difficulty == 3.0)
        #expect(r.recent.courseQuality == 3.4)
        #expect(r.recent.difficulty == nil)
        #expect(r.registration?.finalEnrollment == 180.5)
        #expect(r.registration?.filledInAdvReg == 0.5)
        #expect(r.plots?.percentOpen == [[0, 0.5], [0.5, 0.2]])
        #expect(r.plots?.demand == nil)
        #expect(r.fetchedAt == now)
        #expect(!r.missing)
    }

    @Test("wrong types read as absent and never throw")
    func lenientDecode() throws {
        let json = """
        {"results": [{"requested": "CIS-1200", "code": "CIS-1200", "name": 7, "aliases": "x",
          "num_semesters": "nine", "average": {"workRequired": "2.7", "difficulty": 3.1}, "recent": 5,
          "plots": {"percentOpen": "no"}}, {"requested": 4}, "junk"]}
        """
        let result = try #require(PCRResultDecoder.decodeCourses(json))
        #expect(result.reviews.count == 1)
        let r = result.reviews[0]
        #expect(r.name == nil)
        #expect(r.aliases.isEmpty)
        #expect(r.numSemesters == nil)
        #expect(r.average.workRequired == nil)
        #expect(r.average.difficulty == 3.1)
        #expect(r.recent.isEmpty)
        #expect(r.plots == nil)
        #expect(PCRResultDecoder.decodeCourses("not json") == nil)
    }

    @Test("a refused session is reported with what was read before it")
    func signedOut() throws {
        let json = #"{"signedOut": true, "results": [{"requested": "CIS-1200", "code": "CIS-1200"}]}"#
        let result = try #require(PCRResultDecoder.decodeCourses(json))
        #expect(result.signedOut)
        #expect(result.reviews.count == 1)
    }

    @Test("the model decodes leniently from its own JSON")
    func modelLenient() throws {
        let json = #"{"code": "CIS-1200", "average": {"workRequired": "x", "difficulty": 2}, "numSections": "many", "missing": 1}"#
        let r = try JSONDecoder().decode(CourseReview.self, from: Data(json.utf8))
        #expect(r.requested == "CIS-1200")
        #expect(r.average.workRequired == nil)
        #expect(r.average.difficulty == 2)
        #expect(r.numSections == nil)
        #expect(!r.missing)
    }

    // MARK: scripts

    @Test("the courses script never names the per-person object, and the sign-in probe never reads a body")
    func scripts() {
        #expect(!PCRScripts.courses.contains("instructors"))
        #expect(!PCRScripts.courses.contains("description"))
        #expect(!PCRScripts.courses.contains("/accounts/"))
        #expect(PCRScripts.courses.contains("/api/review/course/"))
        #expect(PCRScripts.courses.contains("/api/review/course_plots/"))
        #expect(PCRScripts.signedIn.contains("/accounts/me/"))
        #expect(!PCRScripts.signedIn.contains(".json("))
        #expect(!PCRScripts.signedIn.contains(".text("))
        #expect(!PCRScripts.signedIn.contains(".body"))
        #expect(!PCRScripts.signedIn.contains("username"))
    }

    // MARK: text

    @Test("the course line")
    func courseLine() {
        #expect(CourseReviewText.oneDecimal(2.66) == "2.7")
        #expect(CourseReviewText.courseLine(Self.review("A-100", work: 2.7, difficulty: 3.1)) == "pcr · work 2.7 · difficulty 3.1")
        #expect(CourseReviewText.courseLine(Self.review("A-100", work: 2.7)) == "pcr · work 2.7")
        #expect(CourseReviewText.courseLine(Self.review("A-100", difficulty: 3.1)) == "pcr · difficulty 3.1")
        #expect(CourseReviewText.courseLine(Self.review("A-100")) == nil)
        #expect(CourseReviewText.courseLine(Self.review("A-100", work: 2, difficulty: 2, missing: true)) == nil)
    }

    @Test("a semester's work adds the rated courses and counts the rest")
    func semesterWork() {
        let index = CourseReviewIndex.build([
            Self.review("CIS-1200", work: 2.5),
            Self.review("MATH-2400", work: 3.0),
            Self.review("ACCT-1010", work: 9.0, missing: true),
        ])
        let work = CourseReviewText.semesterWork(
            codes: ["CIS 1200", "MATH 2400", "ACCT 1010", "ENGL 1010"], index: index)
        #expect(work.sum == 5.5)
        #expect(work.rated == 2)
        #expect(work.total == 4)
    }

    @Test("the work line")
    func workLine() {
        #expect(CourseReviewText.workLine(sum: 5, rated: 0, total: 3) == nil)
        #expect(CourseReviewText.workLine(sum: 11.2, rated: 5, total: 5) == "≈ work 11")
        #expect(CourseReviewText.workLine(sum: 10.5, rated: 4, total: 5) == "≈ work 11 · 4 of 5 rated")
        #expect(CourseReviewText.workLine(sum: 5.5, rated: 2, total: 2) == "≈ work 5.5")
        for line in [CourseReviewText.workLine(sum: 9, rated: 1, total: 2), CourseReviewText.courseLine(Self.review("A-100", work: 1, difficulty: 1))] {
            let text = (line ?? "").lowercased()
            #expect(!text.contains("average") && !text.contains("recommended") && !text.contains("hours"))
        }
    }

    // MARK: store

    private func scratch() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("course-review-\(UUID().uuidString)", isDirectory: true)
    }

    @Test("the store round trips, quarantines a bad file and clears")
    func store() throws {
        let directory = scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CourseReviewStore(directory: directory)
        #expect(store.load() == .empty)
        let cache = CourseReviewCache(
            reviews: [CourseReview(
                code: "CIS-1200", requested: "CIS-120", name: "Programming", aliases: ["CIS-120"],
                numSemesters: 9, average: CourseReviewRatings(workRequired: 2.7),
                plots: CourseReviewPlots(percentOpen: [[0, 0.5]]),
                fetchedAt: Date(timeIntervalSince1970: 1_800_000_000))],
            savedAt: Date(timeIntervalSince1970: 1_800_000_100))
        try store.save(cache)
        #expect(store.fileURL.lastPathComponent == "course-reviews.json")
        #expect(store.load() == cache)

        try Data("{ nope".utf8).write(to: store.fileURL)
        #expect(store.load(now: Date(timeIntervalSince1970: 1_800_000_000)) == .empty)
        let moved = directory.appendingPathComponent("course-reviews.json.corrupt-1800000000")
        #expect(FileManager.default.fileExists(atPath: moved.path))
        store.clear()
        #expect(!FileManager.default.fileExists(atPath: moved.path))
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }
}
