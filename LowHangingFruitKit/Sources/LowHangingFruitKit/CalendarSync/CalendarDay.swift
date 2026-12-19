import CryptoKit
import Foundation

/// "yyyy-MM-dd" days, computed without a `DateFormatter` so no locale or
/// shared formatter state can change a digit. Day arithmetic is done in UTC
/// on the date parts alone (a day is a day), and only `startOfDay` /
/// `string(for:in:)` consult a zone.
public enum CalendarDay {
    private static func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    public static func parts(_ day: String) -> (year: Int, month: Int, day: Int)? {
        let pieces = day.split(separator: "-", omittingEmptySubsequences: false)
        guard pieces.count == 3, pieces[0].count == 4, pieces[1].count == 2, pieces[2].count == 2,
              let y = Int(pieces[0]), let m = Int(pieces[1]), let d = Int(pieces[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        // Reject 2027-02-31: the round trip through a real calendar must agree.
        let calendar = utcCalendar()
        guard let date = calendar.date(from: DateComponents(year: y, month: m, day: d)),
              calendar.component(.day, from: date) == d else { return nil }
        return (y, m, d)
    }

    public static func format(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// The local day `date` falls on in `timeZone`.
    public static func string(for date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return format(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// Midnight starting `day` in `timeZone`.
    public static func startOfDay(_ day: String, in timeZone: TimeZone) -> Date? {
        guard let p = parts(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day))
    }

    public static func adding(days: Int, to day: String) -> String? {
        guard let p = parts(day) else { return nil }
        let calendar = utcCalendar()
        guard let base = calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day)),
              let moved = calendar.date(byAdding: .day, value: days, to: base) else { return nil }
        let c = calendar.dateComponents([.year, .month, .day], from: moved)
        return format(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// `Calendar` convention, 1 = Sunday ... 7 = Saturday.
    public static func weekday(of day: String) -> Int? {
        guard let p = parts(day) else { return nil }
        let calendar = utcCalendar()
        guard let date = calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day)) else { return nil }
        return calendar.component(.weekday, from: date)
    }
}
