import Foundation
import Testing
@testable import LowHangingFruitKit

private let ny = TimeZone(identifier: "America/New_York")!

private func nyCalendar() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = ny
    return c
}

private func nyDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
    nyCalendar().date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

private func exam(
    _ source: String = "s1", course: String = "CIS 2400", title: String = "Final Exam",
    start: Date, allDay: Bool = false, end: Date? = nil, room: String? = nil
) -> CalendarEventBuilder.ExamInput {
    .init(sourceID: source, course: course, title: title, start: start, isAllDay: allDay, end: end, room: room)
}

@Suite("CalendarSync choice")
struct CalendarSyncChoiceTests {
    @Test func optionsAndEffective() {
        #expect(CalendarSyncChoice.options(classesAvailable: true) == [.off, .exams, .classes, .classesAndExams])
        #expect(CalendarSyncChoice.options(classesAvailable: false) == [.off, .exams])
        #expect(CalendarSyncChoice.classesAndExams.effective(classesAvailable: false) == .exams)
        #expect(CalendarSyncChoice.classesAndExams.effective(classesAvailable: true) == .classesAndExams)
        #expect(CalendarSyncChoice.off.effective(classesAvailable: false) == .off)
        #expect(CalendarSyncChoice.classes.effective(classesAvailable: false) == .off)
        #expect(CalendarSyncChoice.classes.effective(classesAvailable: true) == .classes)
        #expect(CalendarSyncChoice.defaultWhenConnecting == .exams)
    }

    @Test func switchesRoundTripAndRawValues() throws {
        for exams in [false, true] {
            for classes in [false, true] {
                let c = CalendarSyncChoice(exams: exams, classes: classes)
                #expect(c.includesExams == exams && c.includesClasses == classes)
            }
        }
        #expect(CalendarSyncChoice.allCases.count == 4)
        #expect(CalendarSyncChoice.off.rawValue == "off")
        #expect(CalendarSyncChoice.exams.rawValue == "exams")
        #expect(CalendarSyncChoice.classesAndExams.rawValue == "classesAndExams")
        #expect(CalendarSyncChoice.classes.rawValue == "classes")
        let stored = try JSONDecoder().decode(CalendarSyncChoice.self, from: Data("\"classesAndExams\"".utf8))
        #expect(stored == .classesAndExams)
    }

    @Test func labelsAndFlags() {
        #expect(CalendarSyncChoice.allCases.map(\.label) == ["off", "exams", "classes", "classes + exams"])
        #expect(!CalendarSyncChoice.off.includesExams && !CalendarSyncChoice.off.includesClasses)
        #expect(CalendarSyncChoice.exams.includesExams && !CalendarSyncChoice.exams.includesClasses)
        #expect(CalendarSyncChoice.classesAndExams.includesExams && CalendarSyncChoice.classesAndExams.includesClasses)
    }
}

@Suite("CalendarSync exam drafts")
struct CalendarSyncExamTests {
    let now = nyDate(2026, 12, 10, 9)

    @Test func titleAndPrefixStrip() {
        let d = CalendarEventBuilder.examDrafts([
            exam(title: "CIS 2400: Final Exam", start: nyDate(2026, 12, 15, 9)),
        ], now: now, timeZone: ny)
        #expect(d.first?.title == "CIS 2400 · final exam")
        let d2 = CalendarEventBuilder.examDrafts([
            exam(title: "cis2400 - Midterm 1", start: nyDate(2026, 12, 15, 9)),
        ], now: now, timeZone: ny)
        #expect(d2.first?.title == "CIS 2400 · midterm 1")
    }

    @Test func allDayVersusTimed() {
        let d = CalendarEventBuilder.examDrafts([
            exam("a", title: "Midterm 1", start: nyDate(2026, 12, 14, 23, 59), allDay: true),
            exam("b", title: "Final Exam", start: nyDate(2026, 12, 15, 9), end: nyDate(2026, 12, 15, 11)),
            exam("c", title: "Midterm 2", start: nyDate(2026, 12, 16, 9)),
        ], now: now, timeZone: ny)
        #expect(d.count == 3)
        let byTitle = Dictionary(grouping: d, by: \.title).mapValues { $0[0] }
        #expect(byTitle["CIS 2400 · midterm 1"]?.timing == .allDay(day: "2026-12-14"))
        #expect(byTitle["CIS 2400 · final exam"]?.timing == .timed(start: nyDate(2026, 12, 15, 9), end: nyDate(2026, 12, 15, 11)))
        #expect(byTitle["CIS 2400 · midterm 2"]?.timing == .timed(start: nyDate(2026, 12, 16, 9), end: nyDate(2026, 12, 16, 10)))
    }

    @Test func roomAndLocation() {
        let d = CalendarEventBuilder.examDrafts([
            exam("a", title: "Midterm 1", start: nyDate(2026, 12, 14, 9), room: "  DRL A1 "),
            exam("b", title: "Midterm 2", start: nyDate(2026, 12, 15, 9), room: "  "),
        ], now: now, timeZone: ny)
        #expect(d[0].location == "DRL A1")
        #expect(d[1].location == nil)
    }

    @Test func pastDroppedTodayKept() {
        let d = CalendarEventBuilder.examDrafts([
            exam("a", title: "Midterm 1", start: nyDate(2026, 12, 9, 20)),
            exam("b", title: "Midterm 2", start: nyDate(2026, 12, 10, 8)),
        ], now: now, timeZone: ny)
        #expect(d.map(\.title) == ["CIS 2400 · midterm 2"])
    }

    @Test func sameSittingSameKey() {
        let a = CalendarEventBuilder.examDrafts([
            exam("syllabus-77-final", title: "Final Exam", start: nyDate(2026, 12, 15, 23, 59), allDay: true),
        ], now: now, timeZone: ny)
        let b = CalendarEventBuilder.examDrafts([
            exam("ann-9", course: "CIS 02400", title: "Final exam", start: nyDate(2026, 12, 17, 13), end: nyDate(2026, 12, 17, 15)),
        ], now: now, timeZone: ny)
        #expect(a[0].key == b[0].key)
        #expect(a[0].contentHash != b[0].contentHash)
        #expect(a[0].key.hasPrefix("exam:"))
    }

    @Test func noIdentityKeysOnSourceID() {
        let d = CalendarEventBuilder.examDrafts([
            exam("row-1", title: "Oral presentation", start: nyDate(2026, 12, 14, 9)),
        ], now: now, timeZone: ny)
        #expect(d[0].key.hasSuffix(":id-row-1"))
    }

    @Test func duplicatesCollapse() {
        let d = CalendarEventBuilder.examDrafts([
            exam("a", title: "Final Exam", start: nyDate(2026, 12, 15, 9)),
            exam("b", title: "Final Exam", start: nyDate(2026, 12, 16, 9), end: nyDate(2026, 12, 16, 11)),
            exam("c", title: "Final Exam", start: nyDate(2026, 12, 14, 9)),
        ], now: now, timeZone: ny)
        #expect(d.count == 1)
        #expect(d[0].timing == .timed(start: nyDate(2026, 12, 16, 9), end: nyDate(2026, 12, 16, 11)))
    }
}

@Suite("CalendarSync class drafts")
struct CalendarSyncClassTests {
    static func meeting(_ section: String = "CIS-2400-001", _ activity: String = "LEC", weekday: Int = 2, start: Int = 615, end: Int = 704, room: String? = "AGH 106") -> ClassMeeting {
        ClassMeeting(sectionID: section, activity: activity, weekday: weekday, startMinutes: start, endMinutes: end, room: room)
    }

    @Test func ownFilter() {
        let ms = [Self.meeting("CIS-2400-001"), Self.meeting("CIS-2400-002")]
        #expect(CalendarEventBuilder.ownMeetings(ms, ownSections: []).isEmpty)
        #expect(CalendarEventBuilder.ownMeetings(ms, ownSections: ["002"]).map(\.sectionID) == ["CIS-2400-002"])
    }

    @Test func firstOccurrenceAndRecurrence() {
        // 2027-01-12 is a Tuesday; a Monday meeting starts 2027-01-18.
        let term = CalendarEventBuilder.TermDates(
            firstClassDay: "2027-01-12", lastClassDay: "2027-04-28",
            skippedDays: ["2027-01-18", "2027-03-08", "2027-03-09", "2027-05-03", "2027-01-11"]
        )
        let d = CalendarEventBuilder.classDrafts([.init(code: "CIS 2400", meetings: [Self.meeting(weekday: 2)])], term: term, timeZone: ny)
        #expect(d.count == 1)
        #expect(d[0].timing == .timed(start: nyDate(2027, 1, 18, 10, 15), end: nyDate(2027, 1, 18, 11, 44)))
        #expect(d[0].recurrence?.lastDay == "2027-04-28")
        // Jan 18 is Monday and the first occurrence (kept); Mar 8 Monday; Mar 9 Tuesday dropped; May 3 after end; Jan 11 before.
        #expect(d[0].recurrence?.skippedDays == ["2027-01-18", "2027-03-08"])
        #expect(d[0].lastDay == "2027-04-28")
        #expect(d[0].location == "AGH 106")
        #expect(d[0].timeZoneID == "America/New_York")
    }

    @Test func titleWordsAndKey() {
        let term = CalendarEventBuilder.TermDates(firstClassDay: "2027-01-12", lastClassDay: "2027-04-28", skippedDays: [])
        let d = CalendarEventBuilder.classDrafts([
            .init(code: "CIS 2400", meetings: [
                Self.meeting("cis-2400-201", "REC", weekday: 4, start: 600, end: 660, room: nil),
                Self.meeting("CIS-2400-001", "XYZ", weekday: 3),
            ]),
        ], term: term, timeZone: ny)
        #expect(d.map(\.key) == ["class:CIS-2400-001:3:615", "class:CIS-2400-201:4:600"])
        #expect(d[0].title == "CIS 2400 · xyz")
        #expect(d[1].title == "CIS 2400 · recitation")
        #expect(d[1].location == nil)
    }

    @Test func invalidMeetingsSkipped() {
        let term = CalendarEventBuilder.TermDates(firstClassDay: "2027-01-12", lastClassDay: "2027-01-13", skippedDays: [])
        let d = CalendarEventBuilder.classDrafts([
            .init(code: "X 1", meetings: [
                Self.meeting(weekday: 0), Self.meeting(weekday: 8), Self.meeting(start: 700, end: 700),
                Self.meeting(weekday: 2), // first Monday is after lastClassDay
            ]),
        ], term: term, timeZone: ny)
        #expect(d.isEmpty)
    }

    @Test func dstSafe() {
        // Tuesday meetings at 10:15; DST began 2027-03-14.
        let before = CalendarEventBuilder.classDrafts(
            [.init(code: "A 1", meetings: [Self.meeting(weekday: 3)])],
            term: .init(firstClassDay: "2027-03-08", lastClassDay: "2027-04-28", skippedDays: []), timeZone: ny)
        let after = CalendarEventBuilder.classDrafts(
            [.init(code: "A 1", meetings: [Self.meeting(weekday: 3)])],
            term: .init(firstClassDay: "2027-03-15", lastClassDay: "2027-04-28", skippedDays: []), timeZone: ny)
        guard case .timed(let s1, _) = before[0].timing, case .timed(let s2, _) = after[0].timing else {
            Issue.record("not timed"); return
        }
        let c = nyCalendar()
        #expect(c.component(.hour, from: s1) == 10 && c.component(.minute, from: s1) == 15)
        #expect(c.component(.hour, from: s2) == 10 && c.component(.minute, from: s2) == 15)
        #expect(ny.secondsFromGMT(for: s1) == -18000)
        #expect(ny.secondsFromGMT(for: s2) == -14400)
    }
}

@Suite("CalendarSync planner")
struct CalendarSyncPlannerTests {
    func draft(_ key: String, _ title: String = "t", day: String = "2026-12-20") -> CalendarEventDraft {
        .init(key: key, title: title, location: nil, timing: .allDay(day: day), recurrence: nil, timeZoneID: "America/New_York")
    }

    @Test func createUpdateDelete() {
        let a = draft("exam:a:final"), b = draft("exam:b:final", "new"), c = draft("class:X:2:600")
        var synced: [String: SyncedCalendarEvent] = [:]
        synced[b.key] = .init(eventID: "B", contentHash: "old", lastDay: "2026-12-20")
        synced[c.key] = .init(eventID: "C", contentHash: c.contentHash, lastDay: "2027-04-01")
        synced["exam:z:final"] = .init(eventID: "Z", contentHash: "h", lastDay: "2026-12-30")
        let plan = CalendarSyncPlanner.plan(desired: [a, b], synced: synced, today: "2026-12-10")
        #expect(plan.creates == [a])
        #expect(plan.updates == [.init(eventID: "B", draft: b)])
        #expect(plan.deletes == [.init(key: "class:X:2:600", eventID: "C"), .init(key: "exam:z:final", eventID: "Z")])
        #expect(!plan.isEmpty)
    }

    @Test func idempotent() {
        let ds = [draft("exam:a:final"), draft("class:X:2:600", "c")]
        let plan = CalendarSyncPlanner.plan(desired: ds, synced: [:], today: "2026-12-10")
        let ids = Dictionary(uniqueKeysWithValues: plan.creates.map { ($0.key, "id-" + $0.key) })
        let synced = CalendarSyncPlanner.applying(plan, createdIDs: ids, failedKeys: [], to: [:])
        #expect(CalendarSyncPlanner.plan(desired: ds, synced: synced, today: "2026-12-10").isEmpty)
    }

    @Test func movedExamIsOneUpdate() {
        let old = draft("exam:a:final", day: "2026-12-15")
        let moved = draft("exam:a:final", day: "2026-12-17")
        let synced = ["exam:a:final": SyncedCalendarEvent(eventID: "E", contentHash: old.contentHash, lastDay: old.lastDay)]
        let plan = CalendarSyncPlanner.plan(desired: [moved], synced: synced, today: "2026-12-10")
        #expect(plan.creates.isEmpty && plan.deletes.isEmpty && plan.updates.count == 1)
        let applied = CalendarSyncPlanner.applying(plan, createdIDs: [:], failedKeys: [], to: synced)
        #expect(applied["exam:a:final"]?.lastDay == "2026-12-17")
        #expect(applied["exam:a:final"]?.eventID == "E")
    }

    @Test func passedExamKeptFutureDeleted() {
        let synced = [
            "exam:past:final": SyncedCalendarEvent(eventID: "P", contentHash: "h", lastDay: "2026-12-09"),
            "exam:today:final": SyncedCalendarEvent(eventID: "T", contentHash: "h", lastDay: "2026-12-10"),
            "exam:future:final": SyncedCalendarEvent(eventID: "F", contentHash: "h", lastDay: "2026-12-20"),
        ]
        let plan = CalendarSyncPlanner.plan(desired: [], synced: synced, today: "2026-12-10")
        #expect(plan.deletes.map(\.eventID) == ["F", "T"])
        let applied = CalendarSyncPlanner.applying(plan, createdIDs: [:], failedKeys: [], to: synced)
        #expect(Set(applied.keys) == ["exam:past:final"])
    }

    @Test func duplicateDesiredKeysFirstWins() {
        let plan = CalendarSyncPlanner.plan(desired: [draft("k", "one"), draft("k", "two")], synced: [:], today: "2026-12-10")
        #expect(plan.creates.count == 1 && plan.creates[0].title == "one")
    }

    @Test func failuresRetried() {
        let a = draft("exam:a:final"), b = draft("exam:b:final")
        let plan = CalendarSyncPlanner.plan(desired: [a, b], synced: [:], today: "2026-12-10")
        let synced = CalendarSyncPlanner.applying(plan, createdIDs: ["exam:a:final": "A"], failedKeys: ["exam:b:final"], to: [:])
        #expect(Set(synced.keys) == ["exam:a:final"])
        let again = CalendarSyncPlanner.plan(desired: [a, b], synced: synced, today: "2026-12-10")
        #expect(again.creates == [b])

        let failedDelete = CalendarSyncPlanner.plan(desired: [], synced: synced, today: "2026-12-10")
        let kept = CalendarSyncPlanner.applying(failedDelete, createdIDs: [:], failedKeys: ["exam:a:final"], to: synced)
        #expect(kept == synced)
    }
}

@Suite("CalendarSync hash")
struct CalendarSyncHashTests {
    func base(title: String = "t", location: String? = nil, timing: CalendarEventDraft.Timing = .allDay(day: "2026-12-20"), recurrence: CalendarEventDraft.WeeklyRecurrence? = nil, key: String = "k") -> CalendarEventDraft {
        .init(key: key, title: title, location: location, timing: timing, recurrence: recurrence, timeZoneID: "America/New_York")
    }

    @Test func equalIgnoringKeyAndSensitiveToFields() {
        let h = base().contentHash
        #expect(base(key: "other").contentHash == h)
        #expect(base(title: "u").contentHash != h)
        #expect(base(location: "r").contentHash != h)
        #expect(base(timing: .allDay(day: "2026-12-21")).contentHash != h)
        #expect(base(recurrence: .init(lastDay: "2027-01-01", skippedDays: [])).contentHash != h)
        let r = base(recurrence: .init(lastDay: "2027-01-01", skippedDays: []))
        #expect(base(recurrence: .init(lastDay: "2027-01-01", skippedDays: ["2026-12-28"])).contentHash != r.contentHash)
    }

    @Test func golden() {
        let d = base(title: "CIS 2400 · final exam", location: "DRL A1",
                     timing: .timed(start: Date(timeIntervalSince1970: 1_800_000_000), end: Date(timeIntervalSince1970: 1_800_003_600)))
        #expect(d.contentHash == "8357dfec2fde36071be22f49815742e163f7f64bc28aad4fa90a94a5b039c510")
    }
}

@Suite("CalendarSync google oauth")
struct CalendarSyncGoogleOAuthTests {
    let config = GoogleCalendarOAuth.Config(clientID: "1234-abcd.apps.googleusercontent.com")

    @Test func pkceVector() {
        #expect(GoogleCalendarOAuth.codeChallenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let v = GoogleCalendarOAuth.codeVerifier(randomBytes: [UInt8](repeating: 0xFB, count: 32))
        #expect(v.count == 43 && !v.contains("=") && !v.contains("+") && !v.contains("/"))
    }

    @Test func redirect() {
        #expect(config.redirectScheme == "com.googleusercontent.apps.1234-abcd")
        #expect(config.redirectURI == "com.googleusercontent.apps.1234-abcd:/oauth2redirect")
        #expect(config.isUsable)
        #expect(!GoogleCalendarOAuth.Config(clientID: "YOUR_CLIENT_ID.apps.googleusercontent.com").isUsable)
        #expect(!GoogleCalendarOAuth.Config(clientID: "nope").isUsable)
        #expect(!GoogleCalendarOAuth.Config(clientID: "").isUsable)
    }

    @Test func authorizationURL() throws {
        let url = try #require(GoogleCalendarOAuth.authorizationURL(config: config, state: "st", codeChallenge: "ch"))
        let c = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(c.host == "accounts.google.com" && c.path == "/o/oauth2/v2/auth")
        let items = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(items == [
            "client_id": "1234-abcd.apps.googleusercontent.com",
            "redirect_uri": "com.googleusercontent.apps.1234-abcd:/oauth2redirect",
            "response_type": "code",
            "scope": "https://www.googleapis.com/auth/calendar.app.created",
            "code_challenge": "ch", "code_challenge_method": "S256", "state": "st",
        ])
        #expect(GoogleCalendarOAuth.authorizationURL(config: .init(clientID: "x"), state: "s", codeChallenge: "c") == nil)
    }

    @Test func callbacks() {
        let r = "com.googleusercontent.apps.1234-abcd:/oauth2redirect"
        func parse(_ s: String) -> GoogleCalendarOAuth.CallbackResult {
            GoogleCalendarOAuth.parseCallback(URL(string: s)!, expectedState: "st", config: config)
        }
        #expect(parse("\(r)?code=4%2Fabc&state=st") == .code("4/abc"))
        #expect(parse("\(r)?error=access_denied&state=st") == .denied)
        #expect(parse("\(r)?code=abc&state=other") == .invalid)
        #expect(parse("\(r)?code=abc") == .invalid)
        #expect(parse("evil.scheme:/oauth2redirect?code=abc&state=st") == .invalid)
        #expect(parse("\(r)?error=server_error&state=st") == .invalid)
    }

    @Test func tokenRequests() throws {
        let ex = GoogleCalendarOAuth.tokenExchangeRequest(config: config, code: "4/a b+c&d", codeVerifier: "ver")
        #expect(ex.httpMethod == "POST" && ex.url?.absoluteString == "https://oauth2.googleapis.com/token")
        #expect(ex.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        let body = String(decoding: ex.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("code=4%2Fa%20b%2Bc%26d"))
        #expect(body.contains("grant_type=authorization_code") && body.contains("code_verifier=ver"))
        #expect(body.contains("redirect_uri=com.googleusercontent.apps.1234-abcd%3A%2Foauth2redirect"))
        #expect(!body.contains("client_secret"))
        let rf = GoogleCalendarOAuth.refreshRequest(config: config, refreshToken: "r/t")
        let rb = String(decoding: rf.httpBody ?? Data(), as: UTF8.self)
        #expect(rb.contains("grant_type=refresh_token") && rb.contains("refresh_token=r%2Ft") && !rb.contains("client_secret"))
        let rv = GoogleCalendarOAuth.revokeRequest(token: "t")
        #expect(rv.url?.absoluteString == "https://oauth2.googleapis.com/revoke" && rv.httpMethod == "POST")
    }

    @Test func tokens() {
        let now = Date(timeIntervalSince1970: 1_000)
        let full = Data(#"{"access_token":"a","refresh_token":"r","expires_in":3600}"#.utf8)
        let t = GoogleCalendarOAuth.decodeTokenResponse(full, now: now, existingRefreshToken: nil)
        #expect(t == GoogleCalendarToken(accessToken: "a", refreshToken: "r", expiresAt: now.addingTimeInterval(3600)))
        let refresh = Data(#"{"access_token":"b","expires_in":3599}"#.utf8)
        #expect(GoogleCalendarOAuth.decodeTokenResponse(refresh, now: now, existingRefreshToken: "old")?.refreshToken == "old")
        #expect(GoogleCalendarOAuth.decodeTokenResponse(refresh, now: now, existingRefreshToken: nil) == nil)
        #expect(GoogleCalendarOAuth.decodeTokenResponse(Data("{}".utf8), now: now, existingRefreshToken: "old") == nil)
        let tok = t!
        #expect(!tok.needsRefresh(now: now))
        #expect(tok.needsRefresh(now: now.addingTimeInterval(3541)))
        #expect(!tok.needsRefresh(now: now.addingTimeInterval(3539)))
    }

    @Test func failures() {
        let grant = Data(#"{"error":"invalid_grant"}"#.utf8)
        #expect(GoogleCalendarOAuth.classifyTokenFailure(status: 400, body: grant) == .revoked)
        #expect(GoogleCalendarOAuth.classifyTokenFailure(status: 401, body: grant) == .revoked)
        #expect(GoogleCalendarOAuth.classifyTokenFailure(status: 500, body: grant) == .transient)
        #expect(GoogleCalendarOAuth.classifyTokenFailure(status: 400, body: Data("x".utf8)) == .transient)
    }
}

@Suite("CalendarSync google requests")
struct CalendarSyncGoogleRequestTests {
    func obj(_ d: [String: Any]) -> [String: Any] { d }

    @Test func allDayBody() {
        let d = CalendarEventDraft(key: "k", title: "T", location: nil, timing: .allDay(day: "2026-12-31"), recurrence: nil, timeZoneID: "America/New_York")
        let b = GoogleCalendarRequests.eventBody(d)
        #expect((b["start"] as? [String: String]) == ["date": "2026-12-31"])
        #expect((b["end"] as? [String: String]) == ["date": "2027-01-01"])
        #expect(b["location"] == nil && b["reminders"] == nil && b["recurrence"] == nil)
        #expect(b["summary"] as? String == "T")
    }

    @Test func timedBody() {
        let s = nyDate(2026, 12, 15, 9), e = nyDate(2026, 12, 15, 11)
        let d = CalendarEventDraft(key: "k", title: "T", location: "R", timing: .timed(start: s, end: e), recurrence: nil, timeZoneID: "America/New_York")
        let b = GoogleCalendarRequests.eventBody(d)
        #expect((b["start"] as? [String: String]) == ["dateTime": "2026-12-15T09:00:00-05:00", "timeZone": "America/New_York"])
        #expect((b["end"] as? [String: String])?["dateTime"] == "2026-12-15T11:00:00-05:00")
        #expect(b["location"] as? String == "R")
    }

    @Test func recurringBody() {
        let s = nyDate(2027, 1, 18, 10, 15), e = nyDate(2027, 1, 18, 11, 44)
        let d = CalendarEventDraft(
            key: "k", title: "T", location: nil, timing: .timed(start: s, end: e),
            recurrence: .init(lastDay: "2027-04-28", skippedDays: ["2027-03-08", "2027-03-15"]), timeZoneID: "America/New_York")
        let lines = GoogleCalendarRequests.eventBody(d)["recurrence"] as? [String]
        // End of Apr 28 EDT (UTC-4) is Apr 29 03:59:59 UTC.
        #expect(lines == ["RRULE:FREQ=WEEKLY;UNTIL=20270429T035959Z", "EXDATE;TZID=America/New_York:20270308T101500,20270315T101500"])
        let noSkip = CalendarEventDraft(key: "k", title: "T", location: nil, timing: .timed(start: s, end: e),
                                        recurrence: .init(lastDay: "2027-04-28", skippedDays: []), timeZoneID: "America/New_York")
        #expect((GoogleCalendarRequests.eventBody(noSkip)["recurrence"] as? [String])?.count == 1)
        // The serialised body parses back.
        let data = GoogleCalendarRequests.eventBodyData(d)
        #expect((try? JSONSerialization.jsonObject(with: data)) != nil)
    }

    @Test func requestsAndIDs() {
        let d = CalendarEventDraft(key: "k", title: "T", location: nil, timing: .allDay(day: "2026-12-31"), recurrence: nil, timeZoneID: "America/New_York")
        let ins = GoogleCalendarRequests.insertEvent(calendarID: "a/b@group", draft: d, accessToken: "tok")
        #expect(ins.url?.absoluteString == "https://www.googleapis.com/calendar/v3/calendars/a%2Fb%40group/events")
        #expect(ins.httpMethod == "POST" && ins.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
        let up = GoogleCalendarRequests.updateEvent(calendarID: "c", eventID: "e v", draft: d, accessToken: "tok")
        #expect(up.url?.absoluteString.hasSuffix("/calendars/c/events/e%20v") == true && up.httpMethod == "PUT")
        #expect(GoogleCalendarRequests.deleteEvent(calendarID: "c", eventID: "e", accessToken: "t").httpMethod == "DELETE")
        let cc = GoogleCalendarRequests.createCalendar(summary: "Smooth", accessToken: "t")
        #expect(cc.httpMethod == "POST" && String(decoding: cc.httpBody ?? Data(), as: UTF8.self) == #"{"summary":"Smooth"}"#)
        #expect(GoogleCalendarRequests.deleteCalendar(id: "c", accessToken: "t").httpMethod == "DELETE")
        #expect(GoogleCalendarRequests.getCalendar(id: "c", accessToken: "t").httpMethod == "GET")
        #expect(GoogleCalendarRequests.decodeID(Data(#"{"id":"abc"}"#.utf8)) == "abc")
        #expect(GoogleCalendarRequests.decodeID(Data("{}".utf8)) == nil)
    }

    @Test func classify() {
        #expect(GoogleCalendarRequests.classify(status: 200) == .ok)
        #expect(GoogleCalendarRequests.classify(status: 204) == .ok)
        #expect(GoogleCalendarRequests.classify(status: 404) == .gone)
        #expect(GoogleCalendarRequests.classify(status: 410) == .gone)
        #expect(GoogleCalendarRequests.classify(status: 401) == .unauthorized)
        #expect(GoogleCalendarRequests.classify(status: 403) == .forbidden)
        #expect(GoogleCalendarRequests.classify(status: 500) == .transient)
        #expect(GoogleCalendarRequests.classify(status: 429) == .transient)
    }
}

@Suite("CalendarSync Penn terms")
struct CalendarSyncPennTermsTests {
    static let tz = TimeZone(identifier: "America/New_York")!
    static func at(_ y: Int, _ m: Int, _ d: Int) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = tz
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    @Test("first and last class days fall on the stated weekdays; skipped days sit inside, sorted")
    func table() {
        // CalendarDay.weekday: 1 = Sunday ... 7 = Saturday.
        let expected: [String: (first: Int, last: Int)] = ["202630": (3, 2), "202710": (4, 3), "202730": (3, 2)]
        #expect(PennTermDates.terms.count == 3)
        for term in PennTermDates.terms {
            let code = term.termCode ?? ""
            #expect(Term(code: code) != nil)
            #expect(CalendarDay.weekday(of: term.firstClassDay) == expected[code]?.first)
            #expect(CalendarDay.weekday(of: term.lastClassDay) == expected[code]?.last)
            #expect(term.skippedDays == term.skippedDays.sorted())
            #expect(term.skippedDays.allSatisfy { $0 >= term.firstClassDay && $0 <= term.lastClassDay })
        }
    }

    @Test("current term on the dates that matter")
    func current() {
        func code(_ y: Int, _ m: Int, _ d: Int) -> String? {
            PennTermDates.current(now: Self.at(y, m, d), timeZone: Self.tz)?.termCode
        }
        #expect(code(2026, 12, 19) == "202710")
        #expect(code(2027, 2, 1) == "202710")
        #expect(code(2027, 6, 15) == nil)
        #expect(code(2027, 8, 1) == "202730")
    }

    @Test("a Tuesday class skips the Tuesday before Thanksgiving, a Monday class Labor Day")
    func skipped() {
        let fall = PennTermDates.terms.first { $0.termCode == "202730" }!
        func skipped(_ weekday: Int) -> [String] {
            let m = ClassMeeting(sectionID: "CIS-2400-001", activity: "LEC", weekday: weekday, startMinutes: 600, endMinutes: 660, room: nil)
            let d = CalendarEventBuilder.classDrafts([.init(code: "CIS 2400", meetings: [m])], term: fall, timeZone: Self.tz)
            return d.first?.recurrence?.skippedDays ?? []
        }
        #expect(skipped(3).contains("2027-11-23"))
        #expect(skipped(2).contains("2027-09-06"))
    }

    @Test("only the right term's sites write classes")
    func courseFilter() {
        let spring = PennTermDates.terms.first { $0.termCode == "202710" }!
        let sites = [(courseID: "1", name: "PSYC 1010-005 202710 Intro"),
                     (courseID: "2", name: "CIS 2400-001 202630 Systems"),
                     (courseID: "3", name: "Sociology")]
        #expect(CalendarEventBuilder.courseIDsForClasses(sites: sites, term: spring, today: "2026-12-19") == ["1"])
        #expect(CalendarEventBuilder.courseIDsForClasses(sites: sites, term: spring, today: "2027-01-20") == ["1", "3"])
        #expect(CalendarEventBuilder.courseIDsForClasses(sites: sites, term: spring, today: "2027-03-01") == ["1", "3"])
        #expect(CalendarEventBuilder.courseIDsForClasses(sites: sites, term: spring, today: "2027-05-05") == ["1"])
    }
}
