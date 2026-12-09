import Foundation
import Testing
@testable import LowHangingFruitKit

/// The Registrar's final-exam schedule on the phone: decoding, which sitting
/// is the student's, the FINAL row it becomes, and the syllabus lines that
/// name a final with an information word after it.
@Suite("Registrar finals")
struct RegistrarFinalsTests {

    private static let ny = TimeZone(identifier: "America/New_York")!
    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = ny
        return c
    }
    private static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func entry(json: String) throws -> CourseCatalogEntry {
        try JSONDecoder().decode(CourseCatalogEntry.self, from: Data(json.utf8))
    }

    private static let finalJSON = """
    "finalExams": { "readAt": "2026-11-28T15:00:00Z",
      "sections": [
        { "section": "001", "day": "2026-12-10", "startMinutes": 540, "endMinutes": 660, "rooms": ["CHEM 102","CHEM 109"] },
        { "section": "002", "day": "2026-12-10", "startMinutes": 540, "endMinutes": 660, "rooms": ["CHEM 109", "DRLB A1"] } ],
      "listedNone": [] }
    """

    // MARK: 1. decoding

    @Test("absent finalExams decodes to nil")
    func absent() throws {
        let e = try entry(json: #"{"courseID":"1","catalogCode":"CHEM-101","title":"Chem"}"#)
        #expect(e.finalExams == nil)
    }

    @Test("a valid finalExams decodes and round-trips")
    func valid() throws {
        let e = try entry(json: #"{"courseID":"1","catalogCode":"CHEM-101","title":"Chem", \#(Self.finalJSON)}"#)
        #expect(e.finalExams?.sections.count == 2)
        #expect(e.finalExams?.sections.first?.rooms == ["CHEM 102", "CHEM 109"])
        #expect(e.finalExams?.readAt == "2026-11-28T15:00:00Z")
        let again = try JSONDecoder().decode(CourseCatalogEntry.self, from: JSONEncoder().encode(e))
        #expect(again == e)
    }

    @Test("a malformed finalExams costs only that field")
    func malformed() throws {
        for bad in ["\"soon\"", "42", "[1,2]", "{\"sections\": \"x\"}"] {
            let e = try entry(json: #"{"courseID":"1","catalogCode":"CHEM-101","title":"Chem","finalExams": \#(bad)}"#)
            #expect(e.courseID == "1")
            #expect((e.finalExams?.sections ?? []).isEmpty)
        }
    }

    @Test("one bad sitting is dropped, the rest kept")
    func badSitting() throws {
        let e = try entry(json: """
        {"courseID":"1","catalogCode":"C","title":"T","finalExams":{"sections":[
          {"section":"001","day":"2026-12-10","startMinutes":540,"endMinutes":660},
          {"section":"002","day":7}]}}
        """)
        #expect(e.finalExams?.sections.map(\.section) == ["001"])
    }

    // MARK: 2. the student's sitting

    private func exams() throws -> RegistrarFinalExams {
        try #require(entry(json: #"{"courseID":"1","catalogCode":"C","title":"T", \#(Self.finalJSON)}"#).finalExams)
    }

    @Test("own section picks its own sitting, leading zeros ignored")
    func ownSection() throws {
        let s = try #require(RegistrarFinals.sitting(in: exams(), ownSection: "2"))
        #expect(s.section == "002")
        #expect(RegistrarFinals.roomsText(s) == "CHEM 109 or DRLB A1")
    }

    @Test("unknown section with every section at one time gives the time and no room")
    func unknownSharedTime() throws {
        let s = try #require(RegistrarFinals.sitting(in: exams(), ownSection: nil))
        #expect(s.rooms.isEmpty)
        #expect(RegistrarFinals.roomsText(s) == "room depends on your section")
        #expect(RegistrarFinals.start(of: s) == Self.date(2026, 12, 10, 9, 0))
        #expect(RegistrarFinals.end(of: s) == Self.date(2026, 12, 10, 11, 0))
    }

    @Test("unknown section with different times gives nothing")
    func unknownDifferentTimes() throws {
        let e = RegistrarFinalExams(sections: [
            RegistrarFinalSitting(section: "001", day: "2026-12-10", startMinutes: 540, endMinutes: 660),
            RegistrarFinalSitting(section: "002", day: "2026-12-11", startMinutes: 540, endMinutes: 660),
        ])
        #expect(RegistrarFinals.sitting(in: e, ownSection: nil) == nil)
        #expect(RegistrarFinals.sitting(in: e, ownSection: "003") == nil)
    }

    @Test("a listed-none section never borrows a sibling lecture's sitting")
    func listedNoneNeverBorrows() {
        let e = RegistrarFinalExams(
            sections: [RegistrarFinalSitting(section: "001", day: "2026-12-10", startMinutes: 540, endMinutes: 660, rooms: ["R1"])],
            listedNone: ["002"])
        let lookup: (String) -> String? = { _ in "LEC" }
        #expect(RegistrarFinals.sitting(in: e, ownSection: "002", activityOf: lookup) == nil)
        #expect(RegistrarFinals.sitting(in: e, ownSection: "001", activityOf: lookup)?.rooms == ["R1"])
        // Kind unknown: nothing is borrowed either.
        #expect(RegistrarFinals.sitting(in: e, ownSection: "002") == nil)
    }

    @Test("ECON shape: lectures list none, every recitation shares Friday noon in its own room")
    func econShape() {
        let kinds: (String) -> String? = { Int($0).map { $0 >= 200 ? "REC" : "LEC" } ?? nil }
        let recs = (201...203).map {
            RegistrarFinalSitting(section: "\($0)", day: "2026-12-11", startMinutes: 720, endMinutes: 840, rooms: ["R\($0)"])
        }
        let e = RegistrarFinalExams(sections: recs, listedNone: ["001", "002", "003"])
        // A lecture-site student, and one with no known section, get the time.
        for own in ["001", nil] as [String?] {
            let s = RegistrarFinals.sitting(in: e, ownSection: own, activityOf: kinds)
            #expect(s.map { RegistrarFinals.start(of: $0) } == Self.date(2026, 12, 11, 12, 0))
            #expect(s?.rooms.isEmpty == true)
        }
        // A recitation student gets their own room.
        #expect(RegistrarFinals.sitting(in: e, ownSection: "202", activityOf: kinds)?.rooms == ["R202"])
        // Without knowing the kinds, the lecture student borrows nothing.
        #expect(RegistrarFinals.sitting(in: e, ownSection: "001") == nil)
    }

    @Test("MATH shape: day lectures and an evening section; own section decides, unknown gives nothing")
    func mathShape() {
        let e = RegistrarFinalExams(sections: [
            RegistrarFinalSitting(section: "001", day: "2026-12-14", startMinutes: 720, endMinutes: 840, rooms: ["A"]),
            RegistrarFinalSitting(section: "002", day: "2026-12-14", startMinutes: 720, endMinutes: 840, rooms: ["B"]),
            RegistrarFinalSitting(section: "601", day: "2026-12-14", startMinutes: 1080, endMinutes: 1200, rooms: ["C"]),
        ])
        #expect(RegistrarFinals.sitting(in: e, ownSection: "601")?.startMinutes == 1080)
        #expect(RegistrarFinals.sitting(in: e, ownSection: "001")?.startMinutes == 720)
        #expect(RegistrarFinals.sitting(in: e, ownSection: nil) == nil)
        #expect(RegistrarFinals.sitting(in: e, ownSection: "003") == nil)
    }

    @Test("a lone listed sitting keeps its rooms; no sittings gives nothing")
    func loneAndNone() {
        let one = RegistrarFinalExams(
            sections: [RegistrarFinalSitting(section: "001", day: "2026-12-10", startMinutes: 540, endMinutes: 660, rooms: ["X"])],
            listedNone: ["002"])
        #expect(RegistrarFinals.sitting(in: one, ownSection: "002") == nil)
        #expect(RegistrarFinals.sitting(in: one, ownSection: nil)?.rooms == ["X"])
        #expect(RegistrarFinals.sitting(in: RegistrarFinalExams(listedNone: ["001"]), ownSection: "001") == nil)
    }

    // MARK: 2. the row

    private func catalogEntry() throws -> CourseCatalogEntry {
        try entry(json: #"{"courseID":"77","catalogCode":"CHEM-101","title":"Chem", \#(Self.finalJSON)}"#)
    }

    @Test("the registrar final is a new FINAL row under the syllabus final's id")
    func newRow() throws {
        let rows = SyllabusExamRows.assignments(
            from: [], catalog: [try catalogEntry()], ownSectionsByCourseID: ["77": "001"],
            courseCodesByID: ["77": "CHEM 101"], referenceDate: Self.date(2026, 11, 28), calendar: Self.calendar)
        let row = try #require(rows.first)
        #expect(rows.count == 1)
        #expect(row.sourceID == "syllabus-77-final")
        #expect(row.dueAt == Self.date(2026, 12, 10, 9, 0))
        #expect(row.title == "Final Exam")
        #expect(row.isFoundExam)
        #expect(!AllDayDueMoment.isEndOfDay(row.dueAt!, calendar: Self.calendar))
    }

    @Test("it replaces the syllabus's final in place: one row, the syllabus's title and link")
    func updatesSyllabusFinal() throws {
        let doc = CourseDocument(
            courseID: "77", course: "CHEM 101", kind: .syllabus, sourceID: "s1", title: "Syllabus",
            url: URL(string: "https://canvas.example/courses/77/syllabus"),
            text: "Final Exam: December 15", updatedAt: Self.date(2026, 9, 1))
        let rows = SyllabusExamRows.assignments(
            from: [doc], catalog: [try catalogEntry()], ownSectionsByCourseID: ["77": "001"],
            courseCodesByID: ["77": "CHEM 101"], referenceDate: Self.date(2026, 11, 28), calendar: Self.calendar)
        #expect(rows.count == 1)
        #expect(rows[0].sourceID == "syllabus-77-final")
        #expect(rows[0].dueAt == Self.date(2026, 12, 10, 9, 0))
        #expect(rows[0].url == doc.url)
    }

    @Test("no sitting for the student leaves the syllabus final alone")
    func fallsBack() throws {
        let doc = CourseDocument(
            courseID: "77", course: "CHEM 101", kind: .syllabus, sourceID: "s1", title: "Syllabus", url: nil,
            text: "Final Exam: December 15", updatedAt: Self.date(2026, 9, 1))
        let none = RegistrarFinalExams(listedNone: ["001"])
        let e = CourseCatalogEntry(courseID: "77", catalogCode: "CHEM-101", title: "C", finalExams: none)
        let rows = SyllabusExamRows.assignments(
            from: [doc], catalog: [e], ownSectionsByCourseID: ["77": "001"],
            courseCodesByID: ["77": "CHEM 101"], referenceDate: Self.date(2026, 11, 28), calendar: Self.calendar)
        #expect(rows.count == 1)
        #expect(AllDayDueMoment.isEndOfDay(rows[0].dueAt!, calendar: Self.calendar))
    }

    @Test("the card's lookup finds the sitting only at its exact start")
    func lookup() throws {
        let e = try catalogEntry()
        let start = Self.date(2026, 12, 10, 9, 0)
        #expect(RegistrarFinals.sitting(in: e, ownSection: "001", startingAt: start) != nil)
        #expect(RegistrarFinals.sitting(in: e, ownSection: "001", startingAt: start.addingTimeInterval(60)) == nil)
    }

    // MARK: 4. information words

    private func extract(_ text: String) -> [ExamCandidate] {
        SyllabusExamExtractor.extract(text: text, referenceDate: Self.date(2026, 10, 1), calendar: Self.calendar)
    }

    @Test("a final followed by date/time/location/room and a value makes a card")
    func informationWordsWithValue() {
        #expect(extract("Final Exam Date: Dec 15, 9am").first?.date == Self.date(2026, 12, 15, 9, 0))
        #expect(extract("Final exam: Tuesday, Dec 15").count == 1)
        #expect(extract("Final exam date Dec 15").count == 1)
        #expect(extract("Final Exam Time: Dec 15, 9:00 am").count == 1)
        #expect(extract("Final exam location: Dec 15 in DRLB A1").count == 1)
    }

    @Test("schedule, period, review and a bare date heading stay blocked")
    func informationWordsStillBlocked() {
        #expect(extract("final exam schedule TBA").isEmpty)
        #expect(extract("Final exam schedule: Dec 15").isEmpty)
        #expect(extract("Final exam period Dec 10-17").isEmpty)
        #expect(extract("final exam review Dec 12").isEmpty)
        #expect(extract("Final Exam Dates TBA").isEmpty)
        #expect(extract("Final Exam Date").isEmpty)
        #expect(extract("Final Exam Date: TBA").isEmpty)
        #expect(extract("Final exam location: see syllabus").isEmpty)
        #expect(extract("Final exam time: TBD").isEmpty)
    }
}
