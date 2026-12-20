// Pure logic for the course-catalog layer described in PROTOCOL.md's
// "Catalog" section: turning a Canvas course code into the code Penn Labs'
// public Penn Courses API keys on, fetching and parsing that API's
// response, and rendering the result into the byte-stable text block
// `ask/index.ts` inserts into the prompt. Nothing here touches Supabase --
// `sync/index.ts` calls `fetchCatalogCourse` and hands the result to
// `_shared/db.ts` for the snake_case upsert, and `ask/index.ts` does the
// mirror-image read through `db.ts` and passes the rows here to
// `structureBlock`. Keeping the parsing and rendering pure is what lets
// `catalog.test.ts` exercise every branch (including the malformed-input
// ones) without a network call or a live Postgres.
//
// The problem this whole file exists to solve: a single Canvas course site
// can bundle more than one registrar course component (PHYS 0151 is one
// Canvas site containing a 1.0 CU lecture and a 0.5 CU lab), and nothing
// before this told the assistant that -- so a question about "the class"
// could get answered from whichever component's syllabus text happened to
// be retrieved. `components` below is the fact that fixes that.

import type { FinalExamsAttempt, FinalExamsRead, FinalExamSitting } from "./finalExams.ts";

/** One weekly meeting of one section, resolved from Penn Labs' own
 *  per-section `meetings` array (see `parseMeetings` below). `weekday`
 *  uses the same convention `Foundation`'s `Calendar` does on the iOS side
 *  (1 = Sunday .. 7 = Saturday) rather than Penn Labs' own letter, so the
 *  app and the Announcement Watcher's date math never have to carry a
 *  second day-of-week encoding. `startMinutes`/`endMinutes` are minutes
 *  after local midnight -- see `parseMeetings` for how Penn Labs' decimal
 *  `HH.MM` times are converted. */
export interface CatalogMeeting {
  sectionID: string;
  weekday: number;
  startMinutes: number;
  endMinutes: number;
  /** Penn Labs' own `room` string for this meeting ("DRLB LAB"), or `null`
   *  when the registrar states none -- an online section, or a meeting
   *  whose room is not yet assigned. Penn Labs sends both `null` and `""`
   *  for that case and they mean the same thing, so `parseMeetings`
   *  collapses both to `null`; a `null` here is therefore a *fact* ("no
   *  room is listed"), never "this row predates the field" -- see
   *  `componentsLackSectionDetails` on `CatalogCourseRow` for how the
   *  second case is told apart (by the key being absent from the stored
   *  json, not by the value being null). Rides on `CatalogEntryMeetingWire`
   *  since 2026-11-14 (the phone's weekly-schedule line needs it);
   *  instructors still do not. */
  room: string | null;
}

/** One registrar activity group -- every section of a given `activity`
 *  code (Penn Labs' short strings: "LEC", "LAB", "REC", ...) folded into a
 *  single entry. `credits` is the *component's* credit units: Penn Labs
 *  states credits per section, not per component, so this is the max
 *  across the group's sections (a component is never partially worth
 *  credit depending which of its own sections you're in) -- and `null`
 *  when no section in the group states a credits value at all, which
 *  `structureBlock` below is careful never to paper over with an assumed
 *  number. `meetings` is every section's own meetings flattened into one
 *  list, in section-then-original-meeting order (the same convention
 *  `sectionIDs` already follows) -- this is the fact that lets the
 *  Announcement Watcher resolve "before class Thursday" to an actual class
 *  start time instead of defaulting to 11:59 PM. */
export interface CatalogComponent {
  activity: string;
  label: string;
  sectionCount: number;
  credits: number | null;
  sectionIDs: string[];
  meetings: CatalogMeeting[];
  /** Section id (`"PHYS-0151-151"`, the same ids `sectionIDs` holds) -> the
   *  instructor names Penn Labs lists for it, each list deduped and sorted
   *  alphabetically so that two fetches of an unchanged section store (and
   *  later render) the same bytes whatever order Penn Labs happened to
   *  return its `instructors` array in. A section with no named
   *  instructor ("Staff" is a name, but an empty list is not) simply has no
   *  key. A record keyed by section rather than a field on each meeting
   *  because instructors teach a *section*, not a weekly slot; repeating
   *  them on every `CatalogMeeting` would store a MWF lecture's professor
   *  three times. */
  instructorsBySection: Record<string, string[]>;
  /** Path@Penn's final exam times for THIS component's own sections
   *  (`_shared/finalExams.ts`), keyed by bare section number ("001"). Lives
   *  here, inside the `components` jsonb, because that column is the only
   *  free-form storage the row has and a migration for one optional blob is
   *  not worth its deploy ordering. Absent until read; its absence is NOT a
   *  legacy row (see `componentsLackSectionDetails`) and never triggers a
   *  Penn Labs refetch. The row-level view is `CatalogCourseRow.finalExams`. */
  finalExams?: FinalExamsRead;
  /** A remembered failed read (`_shared/finalExams.ts`), kept on every
   *  component so it survives in the same jsonb. Never a read, never rendered. */
  finalExamsAttempt?: FinalExamsAttempt;
}

/** Mirrors `catalog_courses` (see the `20260907120000_catalog.sql`
 *  migration) but in the camelCase this codebase's pure modules use
 *  throughout -- `_shared/db.ts` does the snake_case mapping on the way in
 *  and out of Postgres, the same split it already keeps for
 *  `CourseDocumentWire`/`CourseDocumentRow`. Review scores
 *  (course_quality, instructor_quality, difficulty, work_required) are
 *  Penn Labs' aggregated Penn Course Review data, not the registrar's, and
 *  are deliberately absent from this type -- there is no field to
 *  accidentally carry them through. */
export interface CatalogCourseRow {
  catalogCode: string;
  semester: string;
  title: string;
  description: string;
  credits: number | null;
  prerequisites: string;
  crosslistings: string[];
  gradeModes: string[];
  attributes: unknown[];
  components: CatalogComponent[];
  source: string;
  fetchedAt: string;
  /** Penn Labs' own `syllabus_url` field -- often `null` (most course
   *  responses don't carry one), so `undefined` rather than a required
   *  string here, matching this file's usual "the source didn't state it"
   *  posture. When present, `discover-websites/index.ts` treats it as one
   *  more website candidate (`source: 'penn-labs-syllabus'` in
   *  `course_websites`) alongside a Canvas-page link, a CIS Advising
   *  Handbook entry, and the guessed `~courseN/current/` convention --
   *  see PROTOCOL.md's course-website section. */
  syllabusURL?: string;
  /** True when this row was normalized (by `_shared/db.ts`'s
   *  `dbRowToCatalogRow`) from a `catalog_courses` record written before
   *  `meetings` existed on `CatalogComponent` (the first catalog commit,
   *  2026-09-07, predates 6104d86 which added it) -- i.e. `components` in
   *  Postgres is missing the field entirely on at least one component, not
   *  merely empty. Derived at read time, never itself persisted (see
   *  `catalogRowToDBRow`, which has no column for it): a legacy row answers
   *  `ask`'s COURSE STRUCTURE block and `sync`'s manifest response just
   *  fine except for the schedule, so it needs to be distinguishable from
   *  "no Penn Labs data yet" only so `refreshCatalog` can tell the two
   *  apart and re-fetch the former even when it isn't otherwise stale --
   *  see the trap this fixes in CLAUDE.md/PROTOCOL.md. Optional and
   *  defaults to false so every other construction site in this file
   *  (`parsePennLabsCourse`, fixtures in `catalog.test.ts`) is unaffected. */
  componentsLackMeetings?: boolean;
  /** Same idea as `componentsLackMeetings`, one shape change later: true
   *  when at least one stored meeting has no `room` key, or at least one
   *  stored component has no `instructorsBySection` key -- a row written
   *  before rooms and instructors were kept. The test is the *presence of
   *  the key*, never the value: `room: null` is a real, permanent answer
   *  for an online section, and `instructorsBySection: {}` is a real answer
   *  for a course Penn Labs lists no instructor for, so testing for
   *  null/empty would make every such course look legacy and refetch on
   *  every manifest call forever. Derived at read time by
   *  `_shared/db.ts`'s `dbRowToCatalogRow`, never persisted. */
  componentsLackSectionDetails?: boolean;
  /** Every component's `finalExams` merged (earliest `readAt`), derived at
   *  read time by `db.ts` and by `withFinalExams`; never persisted as a
   *  field of its own. See `_shared/finalExams.ts` for what absent, `[]`
   *  and a listed sitting each mean. */
  finalExams?: FinalExamsRead;
  /** The newest `finalExamsAttempt` any component holds; derived like `finalExams`. */
  finalExamsAttempt?: FinalExamsAttempt;
}

// ---------------------------------------------------------------------
// catalogCode: Canvas course code -> Penn Labs course code
// ---------------------------------------------------------------------

// Deliberately permissive on the department-code length (2-5 letters --
// Penn has both short ones like "CIS" and longer ones like "URBS") and on
// whether the input separates department from number with a space (what
// `CourseCode.parse` on the iOS side produces, e.g. "PHYS 0151") or a dash
// (what a caller re-normalizing an already-dashed code would pass), so this
// function is safe to call on either shape. A trailing letter suffix
// ("PHYS 0151A") is allowed since some Penn courses use one, but is not
// itself replaced -- only the department/number separator is.
const CATALOG_CODE_PATTERN = /^[A-Z]{2,5}[ -]\d{3,4}[A-Z]?$/;

/**
 * "PHYS 0151" -> "PHYS-0151", matching the path segment Penn Labs' course
 * endpoint expects. Trims surrounding whitespace, collapses internal
 * whitespace runs to a single separator, and uppercases before matching --
 * a Canvas course code's casing and spacing are not guaranteed uniform
 * (see `CourseCode.parse`'s own tolerance for the same reason). Returns
 * `undefined` for anything that doesn't look like a Penn course code at
 * all (a raw Canvas descriptor that failed to parse into a code, a lab
 * section's own free-text title, ...) rather than guessing -- exactly the
 * "a failed parse falls back to the raw descriptor rather than a key
 * nothing else agrees with" discipline `CourseCode.parse` already follows
 * on the client.
 */
export function catalogCode(fromCourseCode: string): string | undefined {
  const normalized = fromCourseCode.trim().toUpperCase().replace(/\s+/g, " ");
  if (!CATALOG_CODE_PATTERN.test(normalized)) return undefined;
  return normalized.replace(/[ -]/, "-");
}

// ---------------------------------------------------------------------
// parsePennLabsCourse
// ---------------------------------------------------------------------

interface RawSection {
  id: string;
  activity: string;
  credits: number | null;
  meetings: CatalogMeeting[];
  instructors: string[];
}

/** Penn Labs' letter for each day of the week, mapped to the `Calendar`
 *  weekday convention `CatalogMeeting.weekday` uses (1 = Sunday .. 7 =
 *  Saturday) -- see the doc comment on `CatalogMeeting`. A letter not in
 *  this table (a Penn Labs schema surprise, or a typo'd fixture) is simply
 *  not looked up, which `parseMeetings` treats as "skip this one day of a
 *  possibly-multi-day meeting" rather than failing the whole meeting. */
const WEEKDAY_LETTERS: ReadonlyMap<string, number> = new Map([
  ["U", 1],
  ["M", 2],
  ["T", 3],
  ["W", 4],
  ["R", 5],
  ["F", 6],
  ["S", 7],
]);

/** Penn Labs encodes a clock time as a decimal `HH.MM` -- the digits after
 *  the point are literally minutes, not a fraction of an hour, so `15.3`
 *  is 15:30 and `13.45` is 13:45, not 15:18 or 13:27. `Math.round` (rather
 *  than truncation) on the fractional part times 100 is what keeps this
 *  correct in the face of ordinary floating-point noise -- `15.3 - 15` is
 *  actually `0.29999999999999982` in IEEE 754, and `Math.floor` of that
 *  times 100 would silently produce :29 instead of :30. Returns minutes
 *  after local midnight, or `undefined` for a non-finite or missing input
 *  (the caller treats that as "this meeting is malformed, skip it" rather
 *  than guessing a time). */
function pennLabsTimeToMinutes(value: unknown): number | undefined {
  if (typeof value !== "number" || !Number.isFinite(value)) return undefined;
  const hours = Math.floor(value);
  const minutes = Math.round((value - hours) * 100);
  return hours * 60 + minutes;
}

/** Reads one section's raw `meetings` array into `CatalogMeeting`s. A
 *  meeting whose `day` is missing/non-string, or whose `start`/`end`
 *  doesn't parse as a Penn Labs decimal time, is skipped in its entirety
 *  without affecting any other meeting on this section or any other --
 *  one garbled meeting is exactly as recoverable as one garbled section
 *  elsewhere in this file's existing tolerance (see `readSections`'s own
 *  comment). `day` is a string of one or more weekday letters concatenated
 *  -- Penn Labs represents a lecture that meets Monday/Wednesday/Friday at
 *  the same time as a single meeting object with `day: "MWF"`, not three
 *  separate objects -- so each letter in `day` becomes its own
 *  `CatalogMeeting` sharing this meeting's `sectionID`/start/end; an
 *  unrecognized letter within an otherwise-valid multi-letter string is
 *  skipped on its own, leaving the recognized letters intact. */
function parseMeetings(sectionID: string, value: unknown): CatalogMeeting[] {
  if (!Array.isArray(value)) return [];
  const meetings: CatalogMeeting[] = [];
  for (const item of value) {
    if (!isRecord(item)) continue;
    const day = item["day"];
    if (typeof day !== "string" || day.length === 0) continue;
    const startMinutes = pennLabsTimeToMinutes(item["start"]);
    const endMinutes = pennLabsTimeToMinutes(item["end"]);
    if (startMinutes === undefined || endMinutes === undefined) continue;
    // A blank room is "none listed", the same as null: Penn Labs sends
    // either for an online section, and storing `""` would make
    // `structureBlock` print an empty clause. Never fall back to a guessed
    // room -- a wrong room sends a student to the wrong building.
    const roomValue = item["room"];
    const room = typeof roomValue === "string" && roomValue.trim().length > 0 ? roomValue.trim() : null;
    for (const letter of day) {
      const weekday = WEEKDAY_LETTERS.get(letter);
      if (weekday === undefined) continue;
      meetings.push({ sectionID, weekday, startMinutes, endMinutes, room });
    }
  }
  return meetings;
}

/** Penn Labs' short activity codes mapped to the human word this file's
 *  `structureBlock` and the stored `components` use, in the display order
 *  a course's components are rendered in -- lecture first, then lab, is
 *  the order a student thinks of "the class", matching the example in the
 *  catalog delegation brief. An activity code not in this table (Penn
 *  Labs has a long tail of rarely-used ones) falls back to the raw code
 *  itself as its label and sorts after every known one, alphabetically. */
const ACTIVITY_LABELS: ReadonlyMap<string, string> = new Map([
  ["LEC", "Lecture"],
  ["LAB", "Lab"],
  ["REC", "Recitation"],
  ["SEM", "Seminar"],
  ["STU", "Studio"],
  ["IND", "Independent Study"],
  ["ONL", "Online"],
  ["HYB", "Hybrid"],
  ["CLN", "Clinic"],
  ["FLD", "Field Work"],
  ["PRC", "Practicum"],
]);

const ACTIVITY_ORDER: readonly string[] = [...ACTIVITY_LABELS.keys()];

function activityLabel(activity: string): string {
  return ACTIVITY_LABELS.get(activity) ?? activity;
}

function activitySortKey(activity: string): string {
  const index = ACTIVITY_ORDER.indexOf(activity);
  // Known activities sort by their table position (zero-padded so it
  // precedes every unknown one lexically); unknown activities fall back to
  // sorting alphabetically by their own code, after every known activity.
  return index >= 0 ? `0${String(index).padStart(3, "0")}` : `1${activity}`;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function asString(value: unknown, fallback = ""): string {
  return typeof value === "string" ? value : fallback;
}

function asNumberOrNull(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function asStringArray(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value.filter((item): item is string => typeof item === "string");
}

/** Unlike `asString`, an absent or non-string (including Penn Labs' own
 *  `null`) value comes back `undefined` rather than `""` -- an empty
 *  string would read as "this course states an empty syllabus URL", which
 *  is a different, false claim from "Penn Labs simply doesn't have one". */
function asOptionalString(value: unknown): string | undefined {
  return typeof value === "string" && value.length > 0 ? value : undefined;
}

/** Instructor names from one section's raw `instructors` array
 *  (`[{ id, name }]`), non-empty trimmed strings only, deduped and sorted so
 *  the stored list is byte-stable. An entry without a usable `name` is
 *  skipped rather than rendered as "undefined"; the numeric `id` is Penn
 *  Labs' own and is deliberately not kept. */
function readInstructorNames(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  const names = new Set<string>();
  for (const item of value) {
    if (!isRecord(item)) continue;
    const name = item["name"];
    if (typeof name !== "string") continue;
    const trimmed = name.trim();
    if (trimmed.length > 0) names.add(trimmed);
  }
  return [...names].sort();
}

/** Reads `raw.sections` (an array of Penn Labs section objects) down to
 *  just the fields component grouping needs, dropping anything malformed
 *  rather than failing the whole course -- a single garbled section in an
 *  otherwise-fine response shouldn't take out the course's other, valid
 *  components. */
function readSections(value: unknown): RawSection[] {
  if (!Array.isArray(value)) return [];
  const sections: RawSection[] = [];
  for (const item of value) {
    if (!isRecord(item)) continue;
    const id = item["id"];
    const activity = item["activity"];
    if (typeof id !== "string" || id.length === 0) continue;
    if (typeof activity !== "string" || activity.length === 0) continue;
    sections.push({
      id,
      activity,
      credits: asNumberOrNull(item["credits"]),
      meetings: parseMeetings(id, item["meetings"]),
      instructors: readInstructorNames(item["instructors"]),
    });
  }
  return sections;
}

/** Groups sections by `activity` into the `components` this table exists
 *  to capture. A component's `credits` is the max of its sections'
 *  credits (Penn Labs states credits per section; a component with no
 *  section stating a value comes back `null` rather than a guessed
 *  number), and `sectionIDs` preserves each section's own id list order
 *  as it appeared in the response. */
function buildComponents(sections: RawSection[]): CatalogComponent[] {
  const byActivity = new Map<string, RawSection[]>();
  for (const section of sections) {
    const group = byActivity.get(section.activity);
    if (group) {
      group.push(section);
    } else {
      byActivity.set(section.activity, [section]);
    }
  }

  const components: CatalogComponent[] = [];
  for (const [activity, group] of byActivity) {
    const credits = group.reduce<number | null>((max, section) => {
      if (section.credits === null) return max;
      return max === null ? section.credits : Math.max(max, section.credits);
    }, null);
    components.push({
      activity,
      label: activityLabel(activity),
      sectionCount: group.length,
      credits,
      sectionIDs: group.map((section) => section.id),
      meetings: group.flatMap((section) => section.meetings),
      instructorsBySection: Object.fromEntries(
        group.filter((section) => section.instructors.length > 0).map((section) => [section.id, section.instructors]),
      ),
    });
  }

  return components.sort((a, b) => activitySortKey(a.activity).localeCompare(activitySortKey(b.activity)));
}

/** `MODE`-school attributes are Penn's own encoding of a course's offered
 *  grade modes (e.g. `{ code: "QS", school: "MODE", description: "Grade
 *  Mode: Standard Lettr Grd" }`); this strips the constant "Grade Mode: "
 *  prefix so `grade_modes` holds the plain human phrase both
 *  `structureBlock` and any future direct display of it can use as-is. An
 *  attribute whose description doesn't actually carry the prefix (a Penn
 *  Labs schema change, or a stray MODE attribute that isn't grade-mode
 *  after all) is kept verbatim rather than dropped -- better to show an
 *  odd-looking entry than to silently lose a grade mode the registrar did
 *  state. */
const GRADE_MODE_PREFIX = "Grade Mode: ";

/** The registrar abbreviates inside a fixed-width field ("Standard Lettr
 *  Grd"); the model reads better English. Unknown modes pass through
 *  unchanged rather than being dropped. */
const GRADE_MODE_SPELLINGS: Record<string, string> = {
  "Standard Lettr Grd": "Standard Letter Grade",
  "Pass/Fail": "Pass/Fail",
};

function gradeModesFromAttributes(attributes: unknown[]): string[] {
  const modes: string[] = [];
  for (const attribute of attributes) {
    if (!isRecord(attribute)) continue;
    if (attribute["school"] !== "MODE") continue;
    const description = attribute["description"];
    if (typeof description !== "string" || description.length === 0) continue;
    const mode = description.startsWith(GRADE_MODE_PREFIX) ? description.slice(GRADE_MODE_PREFIX.length) : description;
    modes.push(GRADE_MODE_SPELLINGS[mode] ?? mode);
  }
  return modes;
}

/**
 * Validates and maps one Penn Labs course response
 * (`GET .../api/base/{semester}/courses/{DEPT-NNNN}/`) into a
 * `CatalogCourseRow`. Returns `undefined` for anything that doesn't even
 * have the two fields this whole table is keyed and gated on (`id`,
 * `semester`) -- everything else (`description`, `prerequisites`,
 * `crosslistings`, ...) has a safe empty default per the migration's
 * column defaults, matching "the source material doesn't state it" being a
 * normal, expected case rather than an error, the same posture
 * `parseProfile` takes toward a model response missing an optional key.
 *
 * Review-score fields present on the real response (`course_quality`,
 * `instructor_quality`, `difficulty`, `work_required`, and the same four
 * per section) are read by nothing here and so never make it into the
 * returned row -- see the migration's and this file's own comments on why
 * that line is drawn where it is.
 */
export function parsePennLabsCourse(json: unknown): CatalogCourseRow | undefined {
  if (!isRecord(json)) return undefined;

  const catalogCodeValue = json["id"];
  const semester = json["semester"];
  if (typeof catalogCodeValue !== "string" || catalogCodeValue.length === 0) return undefined;
  if (typeof semester !== "string" || semester.length === 0) return undefined;

  const attributesRaw = Array.isArray(json["attributes"]) ? (json["attributes"] as unknown[]) : [];
  const sections = readSections(json["sections"]);

  return {
    catalogCode: catalogCodeValue,
    semester,
    title: asString(json["title"]),
    description: asString(json["description"]),
    credits: asNumberOrNull(json["credits"]),
    prerequisites: asString(json["prerequisites"]),
    crosslistings: asStringArray(json["crosslistings"]),
    gradeModes: gradeModesFromAttributes(attributesRaw),
    attributes: attributesRaw,
    components: buildComponents(sections),
    syllabusURL: asOptionalString(json["syllabus_url"]),
    source: "penn-labs",
    fetchedAt: new Date().toISOString(),
  };
}

// ---------------------------------------------------------------------
// academicSemester / rowsForSemester
// ---------------------------------------------------------------------

/**
 * Penn's semester code for the calendar date `now` falls on in
 * America/New_York: `YYYYA` spring (Jan 1 - May 20), `YYYYB` summer
 * (May 21 - Aug 15), `YYYYC` fall (Aug 16 - Dec 31).
 *
 * The date decides it because nothing better is available here: the app does
 * not send the Canvas term (`courses.term` is null for every row), and Penn
 * Labs' own `current` semester is whatever a person there has opened for
 * registration, not what is in session. Around 2026-10-15 they flipped
 * `current` to `2027A` (Spring 2027, advance registration) while students
 * were still in Fall 2026, and every refetch since stored next semester's
 * rooms, times and instructors; a fall-only course such as CIS 2620 simply
 * 404ed and kept its stale row. So this asks for the semester explicitly
 * (`fetchCatalogCourse`) and never trusts `current`.
 *
 * The boundaries are approximate on purpose (Penn's real term dates move a
 * few days a year); they only need to fall in the gaps between terms. `now`
 * is a parameter, never read internally, like `catalogIsStale`. The local
 * date is taken in New York, not UTC: 23:30 on Dec 31 there is already
 * January 1 in UTC, and must still be `YYYYC`.
 */
export function academicSemester(now: Date): string {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: "America/New_York",
    year: "numeric",
    month: "numeric",
    day: "numeric",
  }).formatToParts(now);
  const part = (type: string): number => Number(parts.find((p) => p.type === type)?.value);
  const year = part("year");
  const month = part("month");
  const day = part("day");
  if (month < 5 || (month === 5 && day <= 20)) return `${year}A`;
  if (month < 8 || (month === 8 && day <= 15)) return `${year}B`;
  return `${year}C`;
}

/** Only the rows stored for `semester`. A row from another semester is worse
 *  than a missing one: it answers, with next (or last) semester's rooms, so
 *  neither `ask` nor the manifest's `catalog` may hand it out. Shared by
 *  both call sites and the tests. */
export function rowsForSemester(rows: CatalogCourseRow[], semester: string): CatalogCourseRow[] {
  return rows.filter((row) => row.semester === semester);
}

// ---------------------------------------------------------------------
// fetchCatalogCourse
// ---------------------------------------------------------------------

export interface FetchCatalogCourseOptions {
  /** Penn's semester code to ask for ("2026C"), from `academicSemester`.
   *  Required, with no fallback to Penn Labs' `current`: see the doc comment
   *  on `academicSemester` for why `current` is the wrong semester to trust,
   *  and note that a fallback would bring that wrong answer back silently. */
  semester: string;
  /** Injected, never the global `fetch`, so `catalog.test.ts` can exercise
   *  every branch (404, timeout, malformed JSON, network failure) with a
   *  fake -- the same discipline `openrouter.ts` holds itself to and for
   *  the same reason: this container has no real network access to Penn
   *  Labs to test against. */
  fetchImpl: typeof fetch;
  catalogCode: string;
  timeoutMs: number;
}

const PENN_LABS_BASE_URL = "https://penncoursereview.com/api/base";

/** Identifies this app to Penn Labs' operators the way any well-behaved
 *  anonymous API consumer should, per the brief -- the endpoint takes no
 *  auth and no key, but a nameless default `fetch` user agent gives Penn
 *  Labs nothing to go on if this ever needs to be throttled or contacted. */
const USER_AGENT = "LowHangingFruit/1 (student dashboard; contact in repo)";

/**
 * Fetches and parses one course from Penn Labs. Never throws -- a 404 (the
 * course code Penn Labs doesn't recognize, or isn't offered this
 * semester), a timeout, a network failure, or a response that parses as
 * JSON but not as a course all come back as `undefined`, and the caller
 * (`sync/index.ts`'s catalog refresh step) treats every one of those
 * identically: skip this course's catalog row for now, try again on the
 * next sync. That is a deliberate simplification -- a 404 and a network
 * blip are different failures with different next steps in principle, but
 * both are already tolerated by "refresh piggybacks on sync, which runs at
 * least hourly for every enrolled course" (see the migration and the sync
 * wiring), so distinguishing them here would add complexity with no
 * behavior actually depending on the distinction.
 */
export async function fetchCatalogCourse(
  options: FetchCatalogCourseOptions,
): Promise<CatalogCourseRow | undefined> {
  const answer = await fetchPennLabsCourseJSON(options);
  if (answer.body === undefined) return undefined;
  return parsePennLabsCourse(answer.body);
}

/** What Penn Labs answered for one course, before any parsing. `status` is 0
 *  when nothing answered (a network failure or the timeout), so a caller can
 *  tell "Penn Labs has no such course that term" (404) from "could not ask".
 *  `body` is the parsed JSON of an OK answer and absent otherwise, or when the
 *  answer was not JSON. */
export interface PennLabsCourseAnswer {
  status: number;
  body?: unknown;
}

/**
 * The one place a Penn Labs course is fetched: `fetchCatalogCourse` parses its
 * answer into a catalog row, and the friends feature reads the instructors
 * out of the same answer (`friendProfessors.ts`; the row drops instructor ids
 * on purpose, so it cannot be built from the parsed row). Never throws, and
 * the timeout, headers and abort handling are exactly what
 * `fetchCatalogCourse` always had.
 */
export async function fetchPennLabsCourseJSON(options: FetchCatalogCourseOptions): Promise<PennLabsCourseAnswer> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), options.timeoutMs);
  try {
    const response = await options.fetchImpl(`${PENN_LABS_BASE_URL}/${options.semester}/courses/${options.catalogCode}/`, {
      method: "GET",
      headers: { "User-Agent": USER_AGENT },
      signal: controller.signal,
    });
    if (!response.ok) return { status: response.status };

    let body: unknown;
    try {
      body = await response.json();
    } catch {
      return { status: response.status };
    }
    return { status: response.status, body };
  } catch {
    // Covers both a transport-level failure and the abort this function
    // itself triggers on timeout -- `AbortController.abort()` makes the
    // in-flight `fetch` reject, which lands here rather than needing its
    // own branch.
    return { status: 0 };
  } finally {
    clearTimeout(timer);
  }
}

/** The activity a course's "main" meeting is: lecture when there is one,
 *  else the first of the known activities in this file's display order
 *  (seminar, studio, ...), else the alphabetically first unknown code.
 *  Undefined for an empty list. The same ordering `buildComponents` sorts
 *  components by, so "primary" means what the first component means. */
export function primaryActivity(activities: readonly string[]): string | undefined {
  const sorted = [...new Set(activities)].sort((a, b) => activitySortKey(a).localeCompare(activitySortKey(b)));
  return sorted[0];
}

// ---------------------------------------------------------------------
// catalogIsStale
// ---------------------------------------------------------------------

const DEFAULT_MAX_AGE_DAYS = 7;

/**
 * Whether a `catalog_courses` row fetched at `fetchedAt` is old enough that
 * sync's refresh step should re-fetch it. `now` is a parameter, never
 * `new Date()` read internally, for the same testability-and-determinism
 * reason every other clock-reading function in this codebase takes `now`
 * as an argument (see `manifest.ts`'s `freshCourses`). An unparseable
 * `fetchedAt` counts as stale rather than fresh -- a corrupt timestamp
 * should trigger a re-fetch, not silently pin a row as permanently
 * up-to-date.
 */
export function catalogIsStale(
  fetchedAt: string | Date,
  now: Date,
  maxAgeDays: number = DEFAULT_MAX_AGE_DAYS,
): boolean {
  const fetchedMs = new Date(fetchedAt).getTime();
  if (Number.isNaN(fetchedMs)) return true;
  const ageMs = now.getTime() - fetchedMs;
  return ageMs > maxAgeDays * 24 * 60 * 60 * 1000;
}

// ---------------------------------------------------------------------
// structureBlock
// ---------------------------------------------------------------------

const DESCRIPTION_MAX_CHARS = 600;

function collapseWhitespace(text: string): string {
  return text.replace(/\s+/g, " ").trim();
}

/** Per-component credits are stated only when they tell the model
 *  something the course total does not. The registrar hangs the whole
 *  course's credit on the lecture section and reports 0 for an attached
 *  lab (PHYS 0151: lecture 1.5, lab 0.0, course 1.5), so echoing "0 CU
 *  each" would have the model tell a student their lab is worth nothing. */
function componentPhrase(component: CatalogComponent, courseCredits: number | null): string {
  const noun = component.sectionCount === 1 ? "section" : "sections";
  const stateCredits = component.credits !== null && component.credits > 0 && component.credits !== courseCredits;
  const creditsPhrase = stateCredits ? `, ${component.credits} CU each` : "";
  return `${component.label} (${component.sectionCount} ${noun}${creditsPhrase})`;
}

// ---------------------------------------------------------------------
// The "Sections:" sentence: where and when each registrar section meets,
// and who teaches it.
// ---------------------------------------------------------------------

/** The most sections one component lists before the rest collapse into
 *  "and N more sections". A big lecture course can have dozens of
 *  recitations; naming all of them would put hundreds of bytes of mostly
 *  irrelevant rooms into the cached prefix of every question. The student's
 *  own sections are exempt from the cap (see `sectionsSentence`), because a
 *  cap that could cut the one section the student asked about would make the
 *  sentence worse than not having it. */
const MAX_SECTIONS_PER_COMPONENT = 8;

const WEEKDAY_ABBREVIATIONS: readonly string[] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];

/** The number a student calls a section by -- the last dash-separated token
 *  of the registrar id ("PHYS-0151-151" -> "151"). It is the same number
 *  `courses.section` stores and `siteLabel` prints as "(section 151)", which
 *  is what lets the model join the Sections sentence to the profile labels. */
function sectionDisplayNumber(sectionID: string): string {
  const dash = sectionID.lastIndexOf("-");
  return dash >= 0 ? sectionID.slice(dash + 1) : sectionID;
}

/** Minutes after local midnight -> "3:30 PM"-style parts. Returned split so
 *  a range can print one AM/PM when both ends share it. Pure arithmetic, no
 *  `Date`: a clock or a locale would make the cached prefix drift. */
function clockParts(minutes: number): { text: string; period: "AM" | "PM" } {
  const wrapped = ((Math.round(minutes) % 1440) + 1440) % 1440;
  const hour24 = Math.floor(wrapped / 60);
  const minute = wrapped % 60;
  const hour12 = hour24 % 12 === 0 ? 12 : hour24 % 12;
  return { text: `${hour12}:${String(minute).padStart(2, "0")}`, period: hour24 < 12 ? "AM" : "PM" };
}

function timeRange(startMinutes: number, endMinutes: number): string {
  const start = clockParts(startMinutes);
  const end = clockParts(endMinutes);
  return start.period === end.period
    ? `${start.text}–${end.text} ${end.period}`
    : `${start.text} ${start.period}–${end.text} ${end.period}`;
}

/** One section's schedule text: "Mon, Wed, Fri 10:00–10:59 AM, DRLB A1,
 *  Diana Van Winkle". Meetings with the same start, end and room merge into
 *  one day list (Penn Labs already sends `MWF` as one meeting, but a section
 *  can also list the same slot as separate rows); different spans are
 *  joined with " and ". The room is printed once at the end when every span
 *  is in the same room (the overwhelmingly common case, and the shape the
 *  prompt promises); only when spans genuinely differ in room does each span
 *  carry its own, because attaching one room to a section whose Monday and
 *  Wednesday are in different buildings would be a wrong answer to "where is
 *  it". */
function sectionScheduleText(
  meetings: CatalogMeeting[],
  instructors: string[],
): string {
  const parts: string[] = [];
  if (meetings.length === 0) {
    parts.push("time not listed");
  } else {
    const groups = new Map<string, { days: Set<number>; start: number; end: number; room: string | null }>();
    for (const meeting of meetings) {
      const key = `${meeting.startMinutes}|${meeting.endMinutes}|${meeting.room ?? ""}`;
      const group = groups.get(key);
      if (group) {
        group.days.add(meeting.weekday);
      } else {
        groups.set(key, {
          days: new Set([meeting.weekday]),
          start: meeting.startMinutes,
          end: meeting.endMinutes,
          room: meeting.room ?? null,
        });
      }
    }
    const ordered = [...groups.values()]
      .map((group) => ({ ...group, dayList: [...group.days].sort((a, b) => a - b) }))
      .sort((a, b) =>
        a.dayList[0] - b.dayList[0] || a.start - b.start || a.end - b.end || (a.room ?? "").localeCompare(b.room ?? "")
      );
    const sameRoomEverywhere = ordered.every((group) => group.room === ordered[0].room);
    const spans = ordered.map((group) => {
      const days = group.dayList.map((day) => WEEKDAY_ABBREVIATIONS[day - 1] ?? `day ${day}`).join(", ");
      const span = `${days} ${timeRange(group.start, group.end)}`;
      return !sameRoomEverywhere && group.room !== null ? `${span}, ${group.room}` : span;
    });
    parts.push(spans.join(" and "));
    if (sameRoomEverywhere && ordered[0].room !== null) parts.push(ordered[0].room);
  }
  if (instructors.length > 0) parts.push(instructors.join(", "));
  return parts.join(", ");
}

/** The "Sections: ..." sentence for one course, or `undefined` when no
 *  component lists a section (nothing to say). Components follow the same
 *  activity order `buildComponents` stores (lecture, then lab, ...), sorted
 *  again here so the text does not depend on the order a jsonb array came
 *  back in; sections within a component are sorted by id, and the student's
 *  own sections (`ownSections`, bare numbers like "401") are always listed,
 *  first, ahead of the others in id order up to `MAX_SECTIONS_PER_COMPONENT`. */
function sectionsSentence(row: CatalogCourseRow, ownSections: ReadonlySet<string>): string | undefined {
  const components = [...row.components].sort((a, b) =>
    activitySortKey(a.activity).localeCompare(activitySortKey(b.activity))
  );
  const items: string[] = [];
  for (const component of components) {
    const ids = [...new Set(component.sectionIDs)].sort();
    if (ids.length === 0) continue;
    const label = component.label.length > 0 ? component.label : component.activity;
    const own = ids.filter((id) => ownSections.has(sectionDisplayNumber(id)));
    const others = ids.filter((id) => !ownSections.has(sectionDisplayNumber(id)));
    const room = Math.max(0, MAX_SECTIONS_PER_COMPONENT - own.length);
    const shown = [...own, ...others.slice(0, room)];
    const cut = others.length - Math.min(others.length, room);
    for (const id of shown) {
      const number = sectionDisplayNumber(id);
      const mark = ownSections.has(number) ? " (the student's section)" : "";
      const meetings = (component.meetings ?? []).filter((meeting) => meeting.sectionID === id);
      items.push(`${number} ${label}${mark} — ${sectionScheduleText(meetings, component.instructorsBySection?.[id] ?? [])}`);
    }
    if (cut > 0) items.push(`and ${cut} more ${cut === 1 ? "section" : "sections"}`);
  }
  return items.length > 0 ? `Sections: ${items.join("; ")}.` : undefined;
}

// ---------------------------------------------------------------------
// The "Final exam" sentence (Path@Penn, `_shared/finalExams.ts`)
// ---------------------------------------------------------------------

/** Most distinct sittings the sentence lists before "and N more": a course
 *  split into many rooms by section would otherwise spend the cached prefix
 *  on a list nobody asked for. */
const MAX_FINAL_EXAM_SITTINGS = 6;

const MONTH_ABBREVIATIONS: readonly string[] = [
  "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];

/** "2026-12-10" -> "Thu Dec 10". Arithmetic on a UTC date made from the
 *  parts, never a locale or a zone: the day is a calendar day, and any
 *  conversion could move it. `undefined` for a day that is not that shape,
 *  so a corrupt stored value is skipped instead of printed. */
function examDayLabel(day: string): string | undefined {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(day);
  if (!match) return undefined;
  const date = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  if (Number.isNaN(date.getTime())) return undefined;
  return `${WEEKDAY_ABBREVIATIONS[date.getUTCDay()]} ${MONTH_ABBREVIATIONS[date.getUTCMonth()]} ${date.getUTCDate()}`;
}

/** "read Nov 28": the New York calendar date of the read, so a read at 9 pm
 *  Eastern is not dated tomorrow. */
function readDateLabel(readAt: string): string | undefined {
  const date = new Date(readAt);
  if (Number.isNaN(date.getTime())) return undefined;
  const parts = new Intl.DateTimeFormat("en-US", { timeZone: "America/New_York", month: "numeric", day: "numeric" })
    .formatToParts(date);
  const month = Number(parts.find((p) => p.type === "month")?.value);
  const day = Number(parts.find((p) => p.type === "day")?.value);
  if (!(month >= 1 && month <= 12) || !(day >= 1)) return undefined;
  return `${MONTH_ABBREVIATIONS[month - 1]} ${day}`;
}

/** One sitting as prose: "Thu Dec 10, 9:00–11:00 AM in CHEM 102 or CHEM 109".
 *  `undefined` when the day is unreadable. */
function sittingText(sitting: FinalExamSitting): string | undefined {
  const day = examDayLabel(sitting.day);
  if (day === undefined) return undefined;
  const rooms = sitting.rooms.length > 0 ? ` in ${sitting.rooms.join(" or ")}` : "";
  return `${day}, ${timeRange(sitting.startMinutes, sitting.endMinutes)}${rooms}`;
}

function sittingsText(sittings: readonly FinalExamSitting[]): string | undefined {
  const texts = sittings.map(sittingText).filter((text): text is string => text !== undefined);
  return texts.length > 0 ? texts.join(" and ") : undefined;
}

const MAX_SECTION_LIST = 6;
const MAX_ROOM_GROUPS = 8;

/** "001, 002, 003, 004, 005, 006, …": a list of section numbers cut at six. */
function sectionList(keys: readonly string[]): string {
  return keys.length > MAX_SECTION_LIST ? `${keys.slice(0, MAX_SECTION_LIST).join(", ")}, …` : keys.join(", ");
}

/** Section number -> its component's lowercase label ("lecture",
 *  "recitation"), from the row's own components, so a list of sections can
 *  say what kind they are. A section no component lists has no entry. */
function sectionKinds(row: CatalogCourseRow): Map<string, string> {
  const kinds = new Map<string, string>();
  for (const component of row.components) {
    const label = (component.label.length > 0 ? component.label : component.activity).toLowerCase();
    for (const id of component.sectionIDs) kinds.set(sectionDisplayNumber(id), label);
  }
  return kinds;
}

/** "recitation sections 201, 202" / "lecture section 001" / "sections ..."
 *  (no kind when the sections are of mixed or unknown kinds). */
function sectionsNoun(keys: readonly string[], kinds: ReadonlyMap<string, string>): string {
  const distinct = new Set(keys.map((key) => kinds.get(key) ?? ""));
  const kind = distinct.size === 1 ? [...distinct][0] : "";
  return `${kind.length > 0 ? `${kind} ` : ""}${keys.length === 1 ? "section" : "sections"} ${sectionList(keys)}`;
}

function sectionRooms(sittings: readonly FinalExamSitting[]): string {
  const rooms: string[] = [];
  for (const sitting of sittings) for (const room of sitting.rooms) if (!rooms.includes(room)) rooms.push(room);
  return rooms.join(" or ");
}

/** The day-and-time of a section's sittings with no rooms: the grouping key
 *  and the words. Rooms are grouped separately UNDER a shared sitting, and
 *  two different days or times are never merged. */
function whenText(sittings: readonly FinalExamSitting[]): string | undefined {
  const texts = sittings.map((sitting) => {
    const day = examDayLabel(sitting.day);
    return day === undefined ? undefined : `${day}, ${timeRange(sitting.startMinutes, sitting.endMinutes)}`;
  }).filter((text): text is string => text !== undefined);
  return texts.length > 0 ? texts.join(" and ") : undefined;
}

/** One part per distinct day-and-time among `keys` (all of which list a
 *  sitting): the sections sharing it, then the rooms, grouped by room set
 *  when sections differ ("with the room set by section (201, 204: MEYH B1;
 *  202: LLAB 10)"). At most six sittings, eight room groups each and six
 *  section numbers per list, each cut marked with "…". */
function sittingParts(
  keys: readonly string[],
  read: FinalExamsRead,
  kinds: ReadonlyMap<string, string>,
): string[] {
  const groups = new Map<string, { when: string; sections: string[]; sortKey: string }>();
  for (const key of keys) {
    const sittings = read.bySection[key];
    const when = whenText(sittings);
    if (when === undefined) continue;
    const existing = groups.get(when);
    if (existing) existing.sections.push(key);
    else {
      const first = sittings[0];
      groups.set(when, { when, sections: [key], sortKey: `${first.day} ${String(first.startMinutes).padStart(4, "0")} ${key}` });
    }
  }
  const ordered = [...groups.values()].sort((a, b) => a.sortKey.localeCompare(b.sortKey));
  const parts = ordered.slice(0, MAX_FINAL_EXAM_SITTINGS).map((group) => {
    const byRooms = new Map<string, string[]>();
    for (const section of group.sections) {
      const rooms = sectionRooms(read.bySection[section]);
      byRooms.set(rooms, [...(byRooms.get(rooms) ?? []), section]);
    }
    const head = `${sectionsNoun(group.sections, kinds)}: ${group.when}`;
    if (byRooms.size === 1) {
      const [rooms] = [...byRooms.keys()];
      return rooms.length > 0 ? `${head} in ${rooms}` : head;
    }
    const shown = [...byRooms.entries()].slice(0, MAX_ROOM_GROUPS).map(([rooms, sections]) =>
      `${sectionList(sections)}: ${rooms.length > 0 ? rooms : "room not listed"}`
    );
    if (byRooms.size > MAX_ROOM_GROUPS) shown.push("…");
    return `${head}, with the room set by section (${shown.join("; ")})`;
  });
  const cut = ordered.length - MAX_FINAL_EXAM_SITTINGS;
  if (cut > 0) parts.push(`and ${cut} more ${cut === 1 ? "sitting" : "sittings"}`);
  return parts;
}

/**
 * The "Final exam (Path@Penn, read Nov 28): ..." sentence, or `undefined`
 * when the row was never read (then the model is told, in the system
 * instructions, to say the time is not known). Shapes:
 *
 * 1. a section of the student's own lists a sitting: those sections with
 *    their sittings ("the student's section 001: Thu Dec 10, ...");
 * 2. the student's own sections list nothing but OTHER sections do (ECON
 *    0100: the lectures list none, the recitations all list the Friday
 *    exam): say nothing is listed for theirs, then what the other sections
 *    list, grouped by day and time and, under it, by room set, and that
 *    which of those the student is in is not known here;
 * 3. no own section known: every sitting with its sections, then the
 *    sections that list nothing;
 * 4. NO section of the course lists anything: "no final is on the
 *    Registrar's schedule for ...". This is the only place that phrase
 *    appears, and even then it is the Registrar's schedule that has none:
 *    an empty listing also covers a take-home, a project or an exam the
 *    instructor sets.
 *
 * Sorted throughout, so identical input is byte-identical in the cached
 * prefix.
 */
export function finalExamSentence(row: CatalogCourseRow, ownSections: ReadonlySet<string>): string | undefined {
  const read = row.finalExams;
  if (read === undefined) return undefined;
  const readLabel = readDateLabel(read.readAt);
  if (readLabel === undefined) return undefined;
  const head = `Final exam (Path@Penn, read ${readLabel}): `;

  const sectionKeys = Object.keys(read.bySection).sort();
  if (sectionKeys.length === 0) return undefined;
  const kinds = sectionKinds(row);
  const listsSitting = (key: string): boolean => whenText(read.bySection[key]) !== undefined;
  const withSitting = sectionKeys.filter(listsSitting);
  const ownListed = sectionKeys.filter((key) => ownSections.has(key));

  if (withSitting.length === 0) {
    const subject = ownListed.length > 0
      ? `the student's ${sectionsNoun(ownListed, kinds)}`
      : `${sectionKeys.length === 1 ? "section" : "sections"} ${sectionList(sectionKeys)}`;
    return `${head}no final is on the Registrar's schedule for ${subject}.`;
  }

  const ownWith = ownListed.filter(listsSitting);
  if (ownWith.length > 0) {
    const parts = ownWith.map((key) => `the student's section ${key}: ${sittingsText(read.bySection[key])}`);
    const ownNone = ownListed.filter((key) => !listsSitting(key));
    if (ownNone.length > 0) {
      parts.push(`nothing is listed on the Registrar's schedule for the student's ${sectionsNoun(ownNone, kinds)}`);
    }
    return `${head}${parts.join("; ")}.`;
  }

  const parts = sittingParts(withSitting, read, kinds);
  if (ownListed.length > 0) {
    // The kinds of section that list an exam and are not the kind the student
    // already named: when exactly one, say that the student's section of it
    // is not known here (`courses.section` holds one number, so the student's other sections are not recorded).
    const ownKinds = new Set(ownListed.map((key) => kinds.get(key) ?? ""));
    const missingKinds = [...new Set(withSitting.map((key) => kinds.get(key) ?? ""))].filter((kind) =>
      kind.length > 0 && !ownKinds.has(kind)
    );
    const note = missingKinds.length === 1 ? ` (the student's ${missingKinds[0]} section is not known here)` : "";
    return `${head}nothing is listed for the student's ${sectionsNoun(ownListed, kinds)}, but other sections list exams: `
      + `${parts.join("; ")}${note}.`;
  }

  const none = sectionKeys.filter((key) => !listsSitting(key));
  if (none.length > 0) {
    const noneKinds = new Map<string, string[]>();
    for (const key of none) {
      const kind = kinds.get(key) ?? "";
      noneKinds.set(kind, [...(noneKinds.get(kind) ?? []), key]);
    }
    for (const kind of [...noneKinds.keys()].sort()) {
      parts.push(`nothing is listed on the Registrar's schedule for ${sectionsNoun(noneKinds.get(kind)!, kinds)}`);
    }
  }
  return `${head}${parts.join("; ")}.`;
}

export interface StructureBlockOptions {
  /** Catalog code ("PHYS-0151") -> the student's own section numbers in it
   *  (["401", "151"]), as `courses.section` stores them. Marks those
   *  sections "(the student's section)" and exempts them from the
   *  per-component cap. Absent for a course the student has no section
   *  recorded for; nothing is then marked. */
  ownSectionsByCatalogCode?: Record<string, string[]>;
  /** Adds the "Final exam" sentence for every row that was read from
   *  Path@Penn. Only `ask` passes it: the Announcement Watcher's extraction
   *  prompt shares `structureBlock` and must not see exam rooms. */
  finalExams?: boolean;
}

/**
 * Renders `rows` into the fixed-format text block `ask/index.ts` splices
 * into the prompt as "COURSE STRUCTURE (from the Penn registrar via Penn
 * Labs)". Byte-stable for identical input -- same discipline as
 * `prompt.ts`'s `buildMessages` and for the identical reason: this text
 * sits ahead of the per-turn user message in the cached prefix, so
 * `AssistantContextDocument`'s "never read a clock, always sort" rules
 * apply here too. Rows are sorted by `catalogCode` regardless of the
 * order the caller's Postgres query returned them in, for exactly that
 * reason.
 *
 * One paragraph per course, in this fixed field order: title and overall
 * credits, then the components sentence (omitted entirely when a course
 * has no section data at all -- there's nothing to say), then the
 * "Sections:" sentence (each section's weekly days, times, room and
 * instructors; omitted on the same condition), then grade modes
 * (omitted when none), then prerequisites (omitted when empty, per the
 * brief), then a whitespace-collapsed, 600-character-capped description
 * (omitted when empty). A course with only a title and nothing else still
 * gets a one-sentence paragraph rather than being dropped, so its presence
 * in `courseIDs` is never silently invisible to the model.
 */
export function structureBlock(rows: CatalogCourseRow[], options: StructureBlockOptions = {}): string {
  if (rows.length === 0) return "";

  const sorted = [...rows].sort((a, b) => a.catalogCode.localeCompare(b.catalogCode));

  const paragraphs = sorted.map((row) => {
    const sentences: string[] = [];

    const creditsClause = row.credits !== null ? ` — ${row.credits} CU.` : ".";
    sentences.push(`${row.catalogCode} "${row.title}"${creditsClause}`);

    if (row.components.length > 0) {
      const phrases = row.components.map((component) => componentPhrase(component, row.credits)).join(", ");
      sentences.push(`Components: ${phrases}.`);
    }

    const sections = sectionsSentence(row, new Set(options.ownSectionsByCatalogCode?.[row.catalogCode] ?? []));
    if (sections !== undefined) sentences.push(sections);

    if (options.finalExams === true) {
      const finalExam = finalExamSentence(row, new Set(options.ownSectionsByCatalogCode?.[row.catalogCode] ?? []));
      if (finalExam !== undefined) sentences.push(finalExam);
    }

    if (row.gradeModes.length > 0) {
      sentences.push(`Grade modes offered: ${row.gradeModes.join(", ")}.`);
    }

    if (row.prerequisites.trim().length > 0) {
      sentences.push(`Prerequisites: ${collapseWhitespace(row.prerequisites)}.`);
    }

    const description = collapseWhitespace(row.description).slice(0, DESCRIPTION_MAX_CHARS);
    if (description.length > 0) {
      sentences.push(`Description: ${description}${description.endsWith(".") ? "" : "."}`);
    }

    return sentences.join(" ");
  });

  return paragraphs.join("\n\n");
}

// ---------------------------------------------------------------------
// CatalogEntryWire: the per-course wire shape `sync`'s manifest response
// hands the client, distinct from `CatalogCourseRow`/`structureBlock`
// (which serve `ask`'s prompt). Where `structureBlock` renders prose meant
// for a model to read, this is meant for the *app* to read: the
// Announcement Watcher resolves a phrase like "before class Thursday"
// against `meetings` to find the actual class start time, rather than
// falling back to a fixed end-of-day default.
// ---------------------------------------------------------------------

export interface CatalogEntryMeetingWire {
  sectionID: string;
  activity: string;
  weekday: number;
  startMinutes: number;
  endMinutes: number;
  /** The meeting's room, or null for an online or unlisted section. Sent
   *  since 2026-11-14 so the phone can compute a weekly-schedule line for
   *  ask; an older phone ignores the key. */
  room: string | null;
}

/** One registrar component (lecture, lab, ...) as the *app* needs it for
 *  Grade Watcher -- distinct from `CatalogComponent` above (which also
 *  carries the human `label`, `sectionCount` and `meetings`, none of which
 *  Grade Watcher needs) and from `structureBlock`'s prose. The problem this
 *  solves: a zero-credit component (PHYS 0151's lab) is a *separate* Canvas
 *  course site, and Grade Watcher must not read that site's assignments as
 *  belonging to "the class" the student thinks of when they see the
 *  lecture's credit total -- the app decides that by looking up its own
 *  site's `section` against `sectionIDs` here (the same join
 *  `activityForSection` already does server-side for `ask`) and reading
 *  that component's `credits`. */
export interface CatalogEntryComponentWire {
  activity: string;
  credits: number | null;
  sectionIDs: string[];
}

export interface CatalogEntryWire {
  courseID: string;
  catalogCode: string;
  title: string;
  credits: number | null;
  meetings: CatalogEntryMeetingWire[];
  components: CatalogEntryComponentWire[];
  /** Path@Penn's final exam times, present only when the server has read
   *  them. One entry per (section, sitting), sorted; `listedNone` is the
   *  sections the Registrar lists no exam for, which is NOT "no final"
   *  (take-homes and instructor-set exams are empty there too). Additive:
   *  older clients ignore the key. */
  finalExams?: {
    readAt: string;
    sections: { section: string; day: string; startMinutes: number; endMinutes: number; rooms: string[] }[];
    listedNone: string[];
  };
}

/**
 * Flattens one `CatalogCourseRow`'s per-component meetings into the single
 * list `CatalogEntryWire` carries, tagging each with its component's
 * `activity` code (a `CatalogMeeting` on its own doesn't know which
 * component it belongs to -- that's only implicit in which
 * `CatalogComponent.meetings` array it lives in). `courseID` is the
 * caller's Canvas course id, not `row.catalogCode` -- the same row can
 * back more than one Canvas course id in principle (a cross-listed
 * course), so the caller (`db.ts`'s `selectCatalogEntriesForCourses`)
 * passes the specific course id this wire entry is *for*. No sorting is
 * done here: `row.components` is already in `buildComponents`'s fixed
 * activity order, and each component's `meetings` is already in
 * section-then-original-meeting order, so the result is already
 * deterministic for identical input.
 *
 * `components` on the returned wire is a straight `activity`/`credits`/
 * `sectionIDs` passthrough of `row.components` -- the app-facing fact
 * Grade Watcher needs (see `CatalogEntryComponentWire`'s doc comment), not
 * derived from the flattened `meetings` loop above. It relies on the same
 * legacy-row normalization `db.ts`'s `dbRowToCatalogRow` already performs
 * on `row.components` before this function ever sees it (defaulting a
 * missing `sectionIDs` to `[]`), so there is nothing further to guard here.
 */
export function catalogEntryWire(row: CatalogCourseRow, courseID: string): CatalogEntryWire {
  const meetings: CatalogEntryMeetingWire[] = [];
  for (const component of row.components) {
    // `?? []` rather than trusting the `CatalogComponent` type's own
    // `meetings: CatalogMeeting[]` field: `db.ts`'s `dbRowToCatalogRow`
    // already normalizes a legacy (pre-meetings) Postgres row so this
    // should never actually be missing, but that normalization is the
    // *second* line of defense, not the only one -- a future shape change
    // reaching this function some other way (a new caller, a schema
    // migration that goes out before the normalization code does) should
    // degrade to "no meetings" rather than a 500 on every manifest call
    // naming the course, which is exactly the failure this whole change
    // fixes.
    for (const meeting of component.meetings ?? []) {
      meetings.push({
        sectionID: meeting.sectionID,
        activity: component.activity,
        weekday: meeting.weekday,
        startMinutes: meeting.startMinutes,
        endMinutes: meeting.endMinutes,
        // `?? null`: a stored row written before rooms existed has no key.
        room: meeting.room ?? null,
      });
    }
  }
  const components: CatalogEntryComponentWire[] = row.components.map((component) => ({
    activity: component.activity,
    credits: component.credits,
    sectionIDs: component.sectionIDs,
  }));

  const wire: CatalogEntryWire = {
    courseID,
    catalogCode: row.catalogCode,
    title: row.title,
    credits: row.credits,
    meetings,
    components,
  };

  if (row.finalExams !== undefined) {
    const sections: NonNullable<CatalogEntryWire["finalExams"]>["sections"] = [];
    const listedNone: string[] = [];
    for (const section of Object.keys(row.finalExams.bySection).sort()) {
      const sittings = row.finalExams.bySection[section];
      if (sittings.length === 0) {
        listedNone.push(section);
        continue;
      }
      for (const sitting of sittings) {
        sections.push({
          section,
          day: sitting.day,
          startMinutes: sitting.startMinutes,
          endMinutes: sitting.endMinutes,
          rooms: sitting.rooms,
        });
      }
    }
    wire.finalExams = { readAt: row.finalExams.readAt, sections, listedNone };
  }
  return wire;
}

// ---------------------------------------------------------------------
// activityForSection / siteLabel: resolving which Canvas *site* a
// `courses` row is, for ask's per-site course-profile labeling.
// ---------------------------------------------------------------------

/**
 * Which registrar component (`"LEC"`, `"LAB"`, ...) a Canvas course site's
 * own SIS `section` belongs to, found by matching against `row`'s
 * components' `sectionIDs` -- each id is `{catalogCode}-{section}`
 * (`PHYS-0151-401`), so "ends with `-${section}`" is the match, not an
 * exact-equals, since `sectionIDs` carries the full id, not the bare
 * section suffix `courses.section` stores. Returns `undefined` when no
 * component's section list contains this section at all: a stale
 * registrar snapshot, a section from a semester the fetched
 * `catalog_courses` row isn't for, or simply a section number that came
 * from somewhere other than Penn Labs. Never throws and never guesses --
 * the same "missing is not an error" posture this whole file takes
 * toward absent registrar data elsewhere (see `parsePennLabsCourse`'s doc
 * comment).
 */
export function activityForSection(row: CatalogCourseRow, section: string): string | undefined {
  const suffix = `-${section}`;
  for (const component of row.components) {
    if (component.sectionIDs.some((sectionID) => sectionID.endsWith(suffix))) {
      return component.activity;
    }
  }
  return undefined;
}

/** Same activity-code -> word table `structureBlock`'s `componentPhrase`
 *  reads through `activityLabel` above, but lowercase for use inline in a
 *  sentence fragment ("lecture site", not "Lecture site") -- kept as its
 *  own small map here rather than lowercasing `activityLabel`'s output,
 *  because `activityLabel`'s fallback for an unknown code is the raw code
 *  itself (`"STU"`), and `siteLabel` below wants that fallback lowercased
 *  too (`"stu"`), which lowercasing after the fact handles fine, but
 *  keeping the two call sites' intent explicit (one renders prose, one
 *  renders a label) reads clearer than sharing a helper that both then
 *  have to lowercase around. */
const SITE_ACTIVITY_WORDS: ReadonlyMap<string, string> = new Map([
  ["LEC", "lecture"],
  ["LAB", "lab"],
  ["REC", "recitation"],
  ["SEM", "seminar"],
]);

function siteActivityWord(activity: string): string {
  return SITE_ACTIVITY_WORDS.get(activity) ?? activity.toLowerCase();
}

/**
 * The human label `ask/index.ts`'s `loadCourseProfiles` keys a course's
 * profile by in the COURSE PROFILES prompt block, so the model can tell
 * two Canvas sites sharing one course code apart -- see
 * `20260908090000_course_section.sql` and PROTOCOL.md's multi-site
 * paragraph for the PHYS 0151 lecture-site/lab-site story this exists to
 * fix. Four shapes, in the order a caller resolves less and less
 * information:
 *
 * - no `section` at all (an older client, or a course `catalogCode`
 *   never resolved a code for): just `code` -- there's only one site to
 *   talk about, so no parenthetical is needed.
 * - `section` present but `activity` unresolved (no catalog row yet, or
 *   the section doesn't match any of the row's components): `code
 *   (section NNN)` -- enough to disambiguate two sites even without
 *   knowing which is which.
 * - `section` present and `activity` is one of the four common ones this
 *   file already gives a word to (`activityForSection` returning "LEC",
 *   "LAB", "REC", "SEM"): `code — {word} site (section NNN)`.
 * - `section` present and `activity` is some other Penn Labs code: same
 *   shape, with the code itself lowercased as the word (matching
 *   `activityLabel`'s own "fall back to the raw code" posture for an
 *   activity this table doesn't otherwise name).
 */
export function siteLabel(code: string, section: string | undefined, activity: string | undefined): string {
  if (!section) return code;
  if (!activity) return `${code} (section ${section})`;
  return `${code} — ${siteActivityWord(activity)} site (section ${section})`;
}
