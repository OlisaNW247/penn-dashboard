import Foundation

/// The class days of Penn's terms, for the "classes" switch.
///
/// Source: Penn's published academic calendar,
/// https://almanac.upenn.edu/penn-academic-calendar, read 2026-12-19. The page
/// says the calendar is subject to change, and **this table needs a new entry
/// each year** (with no entry for the coming term `current` answers nil and
/// classes are simply not offered, which is the safe failure: guessed dates
/// would put events on days with no class).
///
/// Known limit: on the Tuesday and Wednesday before Thanksgiving Penn runs
/// Thursday's and Friday's classes. The weekly events skip those two days for
/// Tuesday and Wednesday classes (they are in `skippedDays`), but the
/// Thursday and Friday classes that meet on them are NOT added: a one-off
/// extra meeting is not modelled.
public enum PennTermDates {
    public static let terms: [CalendarEventBuilder.TermDates] = [
        // Fall 2026: Tue 2026-08-25 to Mon 2026-12-07. Labor Day, fall break
        // (Thu-Fri), the Thursday-Friday schedule on the Tue-Wed before
        // Thanksgiving, then Thanksgiving itself.
        .init(firstClassDay: "2026-08-25", lastClassDay: "2026-12-07",
              skippedDays: ["2026-09-07", "2026-10-01", "2026-10-02",
                            "2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27"],
              termCode: "202630"),
        // Spring 2027: Wed 2027-01-20 to Tue 2027-05-04; spring break is the
        // weekdays of 2027-03-08.
        .init(firstClassDay: "2027-01-20", lastClassDay: "2027-05-04",
              skippedDays: ["2027-03-08", "2027-03-09", "2027-03-10", "2027-03-11", "2027-03-12"],
              termCode: "202710"),
        // Fall 2027: Tue 2027-08-31 to Mon 2027-12-13.
        .init(firstClassDay: "2027-08-31", lastClassDay: "2027-12-13",
              skippedDays: ["2027-09-06", "2027-10-07", "2027-10-08",
                            "2027-11-23", "2027-11-24", "2027-11-25", "2027-11-26"],
              termCode: "202730"),
    ]

    /// How far ahead of its first class day a term counts as current, so a
    /// student can set up classes in the weeks before the term starts.
    public static let leadDays = 45

    public static func current(now: Date, timeZone: TimeZone) -> CalendarEventBuilder.TermDates? {
        current(in: terms, now: now, timeZone: timeZone)
    }

    /// The same rule over an explicit table, so tests need not edit the real
    /// one: the term whose first to last class day contains today, else the
    /// first one starting within `leadDays`.
    public static func current(in table: [CalendarEventBuilder.TermDates], now: Date, timeZone: TimeZone) -> CalendarEventBuilder.TermDates? {
        let today = CalendarDay.string(for: now, in: timeZone)
        let ordered = table.sorted { $0.firstClassDay < $1.firstClassDay }
        if let running = ordered.first(where: { $0.firstClassDay <= today && today <= $0.lastClassDay }) {
            return running
        }
        guard let horizon = CalendarDay.adding(days: leadDays, to: today) else { return nil }
        return ordered.first { $0.firstClassDay > today && $0.firstClassDay <= horizon }
    }
}
