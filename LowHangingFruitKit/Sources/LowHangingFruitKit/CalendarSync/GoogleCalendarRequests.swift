import Foundation

/// Calendar API v3 requests as values. Nothing here sends anything, and no
/// reminders key is ever written: the student's own default applies.
public enum GoogleCalendarRequests {
    static let base = "https://www.googleapis.com/calendar/v3"

    static func pathComponent(_ id: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return id.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private static func request(_ method: String, _ path: String, token: String, body: Data? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: base + path) ?? URL(string: base)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    public static func createCalendar(summary: String, accessToken: String) -> URLRequest {
        request("POST", "/calendars", token: accessToken, body: json(["summary": summary]))
    }

    public static func deleteCalendar(id: String, accessToken: String) -> URLRequest {
        request("DELETE", "/calendars/\(pathComponent(id))", token: accessToken)
    }

    public static func getCalendar(id: String, accessToken: String) -> URLRequest {
        request("GET", "/calendars/\(pathComponent(id))", token: accessToken)
    }

    public static func insertEvent(calendarID: String, draft: CalendarEventDraft, accessToken: String) -> URLRequest {
        request("POST", "/calendars/\(pathComponent(calendarID))/events", token: accessToken, body: eventBodyData(draft))
    }

    public static func updateEvent(calendarID: String, eventID: String, draft: CalendarEventDraft, accessToken: String) -> URLRequest {
        request("PUT", "/calendars/\(pathComponent(calendarID))/events/\(pathComponent(eventID))", token: accessToken, body: eventBodyData(draft))
    }

    public static func deleteEvent(calendarID: String, eventID: String, accessToken: String) -> URLRequest {
        request("DELETE", "/calendars/\(pathComponent(calendarID))/events/\(pathComponent(eventID))", token: accessToken)
    }

    // MARK: Event body

    public static func eventBodyData(_ draft: CalendarEventDraft) -> Data { json(eventBody(draft)) }

    public static func eventBody(_ draft: CalendarEventDraft) -> [String: Any] {
        let zone = TimeZone(identifier: draft.timeZoneID) ?? .current
        var body: [String: Any] = ["summary": draft.title]
        if let location = draft.location, !location.isEmpty { body["location"] = location }
        switch draft.timing {
        case .allDay(let day):
            // Google's all-day end date is exclusive.
            body["start"] = ["date": day]
            body["end"] = ["date": CalendarDay.adding(days: 1, to: day) ?? day]
        case .timed(let start, let end):
            body["start"] = ["dateTime": rfc3339(start, zone), "timeZone": zone.identifier]
            body["end"] = ["dateTime": rfc3339(end, zone), "timeZone": zone.identifier]
            if let recurrence = draft.recurrence {
                body["recurrence"] = recurrenceLines(recurrence, start: start, zone: zone)
            }
        }
        return body
    }

    private static func gregorian(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private static func formatter(_ format: String, _ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = zone
        f.dateFormat = format
        return f
    }

    static func rfc3339(_ date: Date, _ zone: TimeZone) -> String {
        formatter("yyyy-MM-dd'T'HH:mm:ssXXXXX", zone).string(from: date)
    }

    static func recurrenceLines(_ recurrence: CalendarEventDraft.WeeklyRecurrence, start: Date, zone: TimeZone) -> [String] {
        // UNTIL is the end of the last local day, written in UTC.
        let utc = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!
        var until = "\(recurrence.lastDay.replacingOccurrences(of: "-", with: ""))T235959Z"
        if let midnight = CalendarDay.startOfDay(recurrence.lastDay, in: zone),
           let next = gregorian(zone).date(byAdding: .day, value: 1, to: midnight) {
            until = formatter("yyyyMMdd'T'HHmmss'Z'", utc).string(from: next.addingTimeInterval(-1))
        }
        var lines = ["RRULE:FREQ=WEEKLY;UNTIL=\(until)"]
        if !recurrence.skippedDays.isEmpty {
            let c = gregorian(zone).dateComponents([.hour, .minute, .second], from: start)
            let clock = String(format: "T%02d%02d%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
            let days = recurrence.skippedDays.map { $0.replacingOccurrences(of: "-", with: "") + clock }
            lines.append("EXDATE;TZID=\(zone.identifier):" + days.joined(separator: ","))
        }
        return lines
    }

    public static func decodeID(_ data: Data) -> String? {
        let id = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["id"] as? String
        return (id?.isEmpty ?? true) ? nil : id
    }

    public enum Outcome: Equatable {
        case ok, gone, unauthorized, forbidden, transient
    }

    public static func classify(status: Int) -> Outcome {
        switch status {
        case 200...299: .ok
        case 404, 410: .gone
        case 401: .unauthorized
        case 403: .forbidden
        default: .transient
        }
    }
}
