import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// "Took it with your professor": the section on a past class, the flag on a
// took row, the card line's rule, and source pins for the two sheets.

private func uiSrc(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(
        contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func json(_ course: PastCourse) throws -> [String: Any] {
    let data = try JSONEncoder().encode(course)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite("Friends: same professor")
struct FriendsProfessorTests {
    @Test("a section is one to four digits, else nil")
    func validate() {
        #expect(PastCourse.validSection("001") == "001")
        #expect(PastCourse.validSection(" 401 ") == "401")
        #expect(PastCourse.validSection("12345") == nil)
        #expect(PastCourse.validSection("") == nil)
        #expect(PastCourse.validSection("A01") == nil)
        #expect(PastCourse.validSection(nil) == nil)
        #expect(PastCourse(code: "CIS 1210", term: "fall 2025", section: "bad!").section == nil)
    }

    @Test("a Canvas descriptor's section reaches the past course")
    func parse() {
        let out = PastCourses.extract(fromCanvas: [
            (descriptor: "CIS 1210-001 202530 Algorithms", termCode: nil),
            (descriptor: "MATH 1400 202530 Calculus", termCode: nil),
        ], before: Term(code: "202610")!)
        #expect(out.first { $0.code == "CIS 1210" }?.section == "001")
        #expect(out.first { $0.code == "MATH 1400" }?.section == nil)
    }

    @Test("the same class and term from both sources keeps the section")
    func merge() {
        let degree = PastCourse(code: "CIS 1210", term: "fall 2025")
        let canvas = PastCourse(code: "CIS 1210", term: "fall 2025", section: "002")
        #expect(PastCourses.finalize([degree, canvas]) == [canvas])
        #expect(PastCourses.finalize([canvas, degree]) == [canvas])
        #expect(PastCourses.signature([degree]) != PastCourses.signature([canvas]))
    }

    @Test("the upload omits the section key when nil and never sends the flag")
    func encoding() throws {
        let plain = try json(PastCourse(code: "CIS 1210", term: "fall 2025"))
        #expect(plain["section"] == nil)
        #expect(plain["sameProfessor"] == nil)
        let sectioned = try json(PastCourse(code: "CIS 1210", term: "fall 2025", section: "001", sameProfessor: true))
        #expect(sectioned["section"] as? String == "001")
        #expect(sectioned["sameProfessor"] == nil)
    }

    @Test("sameProfessor decodes leniently")
    func lenient() throws {
        let rows = #"""
        {"code":"CIS 1210","took":[
          {"id":"a","firstName":"Sam","sameProfessor":true},
          {"id":"b","firstName":"Maya"},
          {"id":"c","firstName":"Jo","sameProfessor":"yes"}]}
        """#
        let course = try JSONDecoder().decode(FriendsTookCourse.self, from: Data(rows.utf8))
        #expect(course.took.map(\.sameProfessor) == [true, false, false])
        let old = try JSONDecoder().decode(PastCourse.self, from: Data(#"{"code":"CIS 1210","term":"fall 2025"}"#.utf8))
        #expect(old.section == nil && !old.sameProfessor)
        let detail = try JSONDecoder().decode(PastCourse.self,
            from: Data(#"{"code":"CIS 1210","term":"x","section":"9999999","sameProfessor":true}"#.utf8))
        #expect(detail.section == nil && detail.sameProfessor)
    }

    @Test("an old cached snapshot still loads, with no professor data")
    func oldCache() throws {
        let data = Data(#"{"candidates":[],"friends":[],"boops":[]}"#.utf8)
        let snapshot = try JSONDecoder().decode(FriendsSnapshot.self, from: data)
        #expect(snapshot.tookWithProfessor.isEmpty)
    }

    @Test("names come from flagged rows, in the server's order, once each")
    func names() {
        let answer = [FriendsTookCourse(code: "cis 1210", took: [
            FriendsTook(id: "s", firstName: "Sam", sameProfessor: true),
            FriendsTook(id: "s", firstName: "Sam", sameProfessor: true),
            FriendsTook(id: "m", firstName: "Maya"),
            FriendsTook(id: "j", firstName: "Jo", sameProfessor: true)])]
        let map = FriendsSnapshot.empty.professorNames(from: answer)
        #expect(map == ["CIS 1210": ["sam", "jo"]])
        #expect(FriendsSnapshot.empty.professorNames(from: [FriendsTookCourse(code: "CIS 1200",
            took: [FriendsTook(id: "m", firstName: "Maya")])]).isEmpty)
    }

    @Test("the card line: friends now win, else names then +n")
    func cardLine() {
        #expect(FriendsCopy.cardLine(here: ["maya"], professor: ["sam"]) == "maya is in this class")
        #expect(FriendsCopy.cardLine(here: [], professor: ["maya"]) == "maya took this with your professor")
        #expect(FriendsCopy.cardLine(here: [], professor: ["maya", "sam"]) == "maya, sam took this with your professor")
        #expect(FriendsCopy.cardLine(here: [], professor: ["a", "b", "c", "d"]) == "a, b +2 took this with your professor")
        #expect(FriendsCopy.cardLine(here: [], professor: []) == nil)
        let snapshot = FriendsSnapshot(tookWithProfessor: ["CIS 1210": ["sam"]])
        #expect(FriendsCardIndex.make(from: snapshot).cardLine(for: "cis1210") == "sam took this with your professor")
    }

    @Test("both sheets carry the tag and no took call sits in a body")
    func source() throws {
        let classSheet = try uiSrc("ClassSheet.swift")
        let friendSheet = try uiSrc("FriendSheet.swift")
        #expect(classSheet.contains("sameProfessor: person.sameProfessor"))
        #expect(friendSheet.contains("sameProfessor: item.sameProfessor"))
        #expect(try uiSrc("FriendsUIContext.swift").contains("SameProfessorTag()"))
        #expect(try uiSrc("AssignmentCardView.swift").contains("friendsUI.index.cardLine("))
        for name in ["AssignmentCardView.swift", "FriendSheet.swift", "FriendsUIContext.swift"] {
            #expect(!(try uiSrc(name)).contains("friendsWhoTook("))
        }
        let state = try uiSrc("AppState+Friends.swift")
        #expect(state.contains("refreshFriendsProfessorLine(generation: generation)"))
    }
}
