// What Penn's calendar says about final examinations, by semester, kept as
// data so `prompt.ts` can render the same bytes for the same semester every
// time (the text sits in the cached prefix, so it must never read a clock
// and never vary between two requests in one term).
//
// Only the semester Smooth is currently serving is filled in. A semester
// with no entry still gets the rules (they are Penn's standing policy, not a
// dated fact) and simply omits the dates, rather than the model being handed
// a neighbouring term's calendar: an old date presented as current is worse
// than none, for the same reason `rowsForSemester` refuses another term's
// catalog row.

export interface FinalExamCalendar {
  /** One sentence naming the finals period, e.g. "Thu Dec 10 to Thu Dec 17, 2026, weekdays only". */
  finalsPeriod: string;
  readingDays: string;
  postponedPeriod: string;
}

/** Keyed by Penn Labs' semester code ("2026C" = Fall 2026).
 *
 *  2026C, read 2026-11-28:
 *  - https://srfs.upenn.edu/registration-catalog-calendar/final-exams
 *    (finals Thursday December 10 through Thursday December 17, 2026,
 *    weekdays; reading days December 8 and 9; the postponed exam period
 *    January 21 to 27, 2027)
 *  - https://almanac.upenn.edu/articles/rules-governing-final-examinations-v71-n16
 *    (the rules text in `finalExamRulesText` below) */
export const FINAL_EXAM_CALENDARS: Readonly<Record<string, FinalExamCalendar>> = {
  "2026C": {
    finalsPeriod: "Thursday, December 10 through Thursday, December 17, 2026 (weekdays only)",
    readingDays: "December 8 and 9, 2026",
    postponedPeriod: "January 21 through 27, 2027",
  },
};

/**
 * The finals rules paragraph for `semester`. Deterministic: a pure function
 * of its argument. The rules are quoted from the Almanac's rules governing
 * final examinations in paraphrase; the number that matters is "more than
 * two finals in one calendar day", which is Penn's rule, and not the
 * "three in 24 hours" that students (and models) tend to assume.
 */
export function finalExamRulesText(semester: string): string {
  const calendar = FINAL_EXAM_CALENDARS[semester];
  const dates = calendar === undefined ? "" : `This semester's final examination period is ${calendar.finalsPeriod}; `
    + `reading days are ${calendar.readingDays}; the postponed examination period is ${calendar.postponedPeriod}. `;
  return `FINAL EXAM RULES (Penn's own policy, not from the professor): ${dates}`
    + `Final examinations and take-home finals happen only inside the finals period. `
    + `A student with more than two final examinations in one calendar day may have the middle exam postponed: `
    + `during the finals period if the instructor and the student agree, otherwise to the postponed period. `
    + `Illness, a death in the family or religious observance can move an exam to the postponed period, `
    + `with the dean's office's permission.`;
}
