import Foundation

/// The class days of Penn's terms, for "classes + exams".
///
/// **The table is empty on purpose.** The app holds no Penn academic
/// calendar, and the owner has not yet chosen a source for one (the
/// registrar's page, a hand-kept list, or a server table), so first and last
/// class day and the no-class days (fall break, Thanksgiving, spring break)
/// are not known. Until a term is added here `current(now:timeZone:)` answers
/// nil, `AppState.calendarClassesAvailable` is false and the page offers only
/// off and exams. Writing weekly classes with guessed term dates would put
/// events on a student's calendar for days with no class, which is worse
/// than not offering them.
public enum PennTermDates {
    public static let terms: [CalendarEventBuilder.TermDates] = []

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
