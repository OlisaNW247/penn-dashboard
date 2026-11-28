import Foundation

/// Reading the Registrar's final-exam schedule (`RegistrarFinalExams`, from
/// the sync manifest's catalog entry) for one student. Pure: the app files the
/// result as the course's FINAL exam row (`SyllabusExamRows`), and the card
/// and the visibility rule ask it for the room and the end time.
///
/// **Which sitting is the student's.** A course lists one sitting per lecture
/// section, and the student is in one of them. When the phone knows the
/// student's own section (the site name's section, else the section read from
/// Canvas, `CourseSummary.section`) and the Registrar lists it, that sitting
/// is the answer. Otherwise the sitting is used only if it cannot be wrong:
/// every listed section shares one day and time (rooms then differ by section
/// and are not named). The wrong version is "take the first section", which
/// tells half a lecture hall the wrong room, or the wrong day.
public enum RegistrarFinals {

    /// The Registrar publishes New York local times and the card shows them
    /// as such; the phone never converts a zone to display them.
    static let zone = TimeZone(identifier: "America/New_York") ?? .current

    /// A bare section token compared the way a person would: case ignored and
    /// leading zeros dropped from an all-digit token, so "001" and "1" agree.
    static func normalizedSection(_ section: String?) -> String? {
        guard let trimmed = section?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              !trimmed.isEmpty
        else { return nil }
        if trimmed.allSatisfy(\.isNumber) {
            let stripped = trimmed.drop { $0 == "0" }
            return stripped.isEmpty ? "0" : String(stripped)
        }
        return trimmed
    }

    /// The sitting that applies to a student in `ownSection`, or nil when none
    /// can be named safely. See the type comment for the rule.
    ///
    /// (a) The student's own section lists a sitting: that one, rooms and all.
    /// (b) Otherwise, when every section that lists a sitting shares one day
    /// and time, that date and time, with no room (the result's `section` is
    /// empty and `roomsText` says the room depends on the section). This is
    /// ECON 0100's shape: the lectures list no final and every recitation
    /// lists Friday noon in its own room, so a student whose site is the
    /// lecture's (own section "listed none") still has a final, and the
    /// time is theirs whichever recitation they are in. (c) Several different
    /// sittings and the own section unknown, unlisted or listed none: nil,
    /// because any pick could be a wrong day. `listedNone` therefore only
    /// matters through (c); it never hands a section a sibling's room.
    ///
    /// **A section listed as having none never borrows.** When the own section
    /// is known and in `listedNone`, a sibling lecture's sitting is not its
    /// own (a take-home section would be handed another section's room), so
    /// the answer is nil, unless every section that lists a sitting is a
    /// different kind of section from the student's own (`activityOf`: ECON's
    /// recitations against the student's lecture), which is the one case where
    /// the shared date and time are the student's too. An own kind that cannot
    /// be told is treated as the same kind, so nothing is borrowed.
    public static func sitting(
        in exams: RegistrarFinalExams, ownSection: String?,
        activityOf: (String) -> String? = { _ in nil }
    ) -> RegistrarFinalSitting? {
        let own = normalizedSection(ownSection)
        if let own, let match = exams.sections.first(where: { normalizedSection($0.section) == own }) {
            return match
        }
        if let own, exams.listedNone.contains(where: { normalizedSection($0) == own }) {
            guard let ownKind = activityOf(own)?.uppercased(), !exams.sections.isEmpty,
                  exams.sections.allSatisfy({
                      guard let kind = activityOf($0.section)?.uppercased() else { return false }
                      return kind != ownKind
                  })
            else { return nil }
        }
        guard let first = exams.sections.first else { return nil }
        let sameTime = exams.sections.allSatisfy {
            $0.day == first.day && $0.startMinutes == first.startMinutes && $0.endMinutes == first.endMinutes
        }
        guard sameTime else { return nil }
        if exams.sections.count == 1 { return first }
        return RegistrarFinalSitting(
            section: "", day: first.day, startMinutes: first.startMinutes,
            endMinutes: first.endMinutes, rooms: []
        )
    }

    /// The moment `minutes` after midnight on `sitting.day`, New York time.
    private static func moment(day: String, minutes: Int) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (0...24 * 60).contains(minutes) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let midnight = calendar.date(from: DateComponents(
            timeZone: zone, year: parts[0], month: parts[1], day: parts[2], hour: 0, minute: 0
        ))
        return midnight.map { $0.addingTimeInterval(TimeInterval(minutes * 60)) }
    }

    public static func start(of sitting: RegistrarFinalSitting) -> Date? {
        moment(day: sitting.day, minutes: sitting.startMinutes)
    }

    public static func end(of sitting: RegistrarFinalSitting) -> Date? {
        guard sitting.endMinutes > sitting.startMinutes else { return nil }
        return moment(day: sitting.day, minutes: sitting.endMinutes)
    }

    /// "CHEM 102", "CHEM 102 or CHEM 109" (any one of them: sections are
    /// assigned rooms by the Registrar's own rule), nil with none listed.
    public static func roomsText(_ sitting: RegistrarFinalSitting) -> String? {
        if sitting.section.isEmpty { return "room depends on your section" }
        let rooms = sitting.rooms.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return rooms.isEmpty ? nil : rooms.joined(separator: " or ")
    }

    /// The sitting for `entry` whose start is exactly `dueAt`: what the card
    /// uses to say "from registrar", the room and the end time. Matching the
    /// start is how a row the Registrar wrote is told from one an
    /// announcement moved (an announced new date is a different row anyway,
    /// but a student's own date edit must not borrow the registrar's end).
    public static func sitting(
        in entry: CourseCatalogEntry?, ownSection: String?, startingAt dueAt: Date?
    ) -> RegistrarFinalSitting? {
        guard let entry, let exams = entry.finalExams, let dueAt,
              let sitting = sitting(in: exams, ownSection: ownSection, activityOf: activityLookup(entry)),
              start(of: sitting) == dueAt
        else { return nil }
        return sitting
    }

    /// A section token's activity ("LEC", "REC", ...) from the catalog entry:
    /// its components first (the registrar ids end in "-<section>"), then its
    /// meetings. Nil when the entry does not say.
    public static func activityLookup(_ entry: CourseCatalogEntry) -> (String) -> String? {
        { token in
            guard let want = normalizedSection(token) else { return nil }
            func matches(_ id: String) -> Bool {
                normalizedSection(String(id.split(separator: "-").last ?? "")) == want
            }
            if let c = entry.components.first(where: { $0.sectionIDs.contains(where: matches) }) { return c.activity }
            return entry.meetings.first(where: { matches($0.sectionID) })?.activity
        }
    }

    /// The `sourceID` of a course's final exam row: the one the syllabus's own
    /// final already uses, so the Registrar's sitting updates it in place.
    public static func finalSourceID(courseID: String, courseCode: String) -> String {
        let identity = ExamIdentity(
            course: ExamDetection.normalizedCourse(courseCode), kind: .final, ordinal: nil, modifiers: []
        )
        return AnnouncementRecord.syllabusFindSourceID(courseID: courseID, examKey: identity.sourceKey)
    }
}
