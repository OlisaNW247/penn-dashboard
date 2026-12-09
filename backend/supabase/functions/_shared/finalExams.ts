// Final exam times from Penn's official source: Path@Penn's PUBLIC course
// search API at courses.upenn.edu (no sign-in). Penn Labs' catalog, which
// `catalog.ts` reads, has no exam data, so this is a second, separate read
// of the same course, kept apart so a failure here can never touch the
// section/meeting data `fetchCatalogCourse` produced.
//
// Two requests per section: a `search` for the course's keyword (one call,
// lists every section with its CRN and type) and a `details` per CRN, whose
// `exam_time` field is HTML, one paragraph per room:
//
//   <p>Thursday, December 10, 2026: 9:00am to 11:00am in <a href="...">CHEM 102</a></p>
//
// The registrar usually attaches the exam to the lecture, but not always:
// ECON 0100's lectures are empty and its recitations carry the exam, so every
// section is read, lecture-like ones first. The most important rule in this file: an EMPTY
// `exam_time` means "not on the Registrar's schedule", which covers a
// take-home, a project, a paper, an exam the instructor sets, or no exam at
// all. It is stored as `[]` (listed none) and must never be rendered as "no
// final". A section whose details could not be read is absent from
// `bySection` (unknown), which is a different thing from `[]`.
//
// Everything here is pure or takes an injected `fetchImpl`, and nothing
// throws, so the sync step that calls it can stay best-effort.

import type { CatalogComponent, CatalogCourseRow } from "./catalog.ts";

/** One exam sitting: the same day and clock span, with every room it is
 *  split across (a big lecture is often seated in several rooms at once). */
export interface FinalExamSitting {
  /** Local calendar day, "2026-12-10". */
  day: string;
  /** Minutes after local midnight, like `CatalogMeeting`. */
  startMinutes: number;
  endMinutes: number;
  /** Room codes as the registrar writes them ("CHEM 102"), in the order
   *  listed, deduped. Empty when the registrar names none. */
  rooms: string[];
}

export interface FinalExamsRead {
  /** ISO instant the read finished. */
  readAt: string;
  /** Section number ("001") -> its sittings. `[]` = the registrar lists none;
   *  a missing key = unknown (the details request failed). */
  bySection: Record<string, FinalExamSitting[]>;
}

// ---------------------------------------------------------------------
// srcdb
// ---------------------------------------------------------------------

/** Penn Labs semester code -> Path@Penn's `srcdb`: "2026C" -> "202630"
 *  (A spring 10, B summer 20, C fall 30). `undefined` for anything else. */
export function pathSrcdb(semester: string): string | undefined {
  const match = /^(\d{4})([ABC])$/.exec(semester);
  if (!match) return undefined;
  const term = { A: "10", B: "20", C: "30" }[match[2] as "A" | "B" | "C"];
  return `${match[1]}${term}`;
}

// ---------------------------------------------------------------------
// parseExamTimeHTML
// ---------------------------------------------------------------------

const MONTHS: readonly string[] = [
  "january", "february", "march", "april", "may", "june",
  "july", "august", "september", "october", "november", "december",
];

function decodeEntities(text: string): string {
  return text
    .replace(/&nbsp;/gi, " ")
    .replace(/&#(\d+);/g, (_m, code: string) => {
      const n = Number(code);
      return n > 0 && n < 0x110000 ? String.fromCodePoint(n) : " ";
    })
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, "'")
    // `&amp;` last, so "&amp;lt;" decodes to "&lt;" and no further.
    .replace(/&amp;/gi, "&");
}

function clockMinutes(hourText: string, minuteText: string | undefined, meridiem: string): number | undefined {
  const hour = Number(hourText);
  const minute = minuteText === undefined ? 0 : Number(minuteText);
  if (!(hour >= 1 && hour <= 12) || !(minute >= 0 && minute <= 59)) return undefined;
  const isPM = meridiem.toLowerCase() === "p";
  return ((hour % 12) + (isPM ? 12 : 0)) * 60 + minute;
}

// "Thursday, December 10, 2026: 9:00am to 11:00am in CHEM 102". The weekday
// is optional and never trusted (the date decides); the room is optional.
const PARAGRAPH_PATTERN =
  /^(?:[A-Za-z]+,\s*)?([A-Za-z]+)\s+(\d{1,2}),\s*(\d{4})\s*:\s*(\d{1,2})(?::(\d{2}))?\s*([ap])\.?m\.?\s+to\s+(\d{1,2})(?::(\d{2}))?\s*([ap])\.?m\.?(?:\s+in(?:\s+(.*))?)?$/i;

/**
 * Reads one `exam_time` HTML string into sittings. Pure. Anything that is
 * not a string, is empty, or has a paragraph that does not match the
 * registrar's shape is skipped, never guessed at: a half-parsed exam time is
 * worse than none, because a student would walk into the wrong room. The
 * paragraphs of one sitting (same day, start and end) are folded into one
 * entry holding all its rooms; sittings keep the order they first appear in.
 */
export function parseExamTimeHTML(html: unknown): FinalExamSitting[] {
  if (typeof html !== "string" || html.trim().length === 0) return [];
  const lines = decodeEntities(
    html
      .replace(/<br\s*\/?>/gi, "\n")
      .replace(/<\/p\s*>/gi, "\n")
      .replace(/<[^>]*>/g, " "),
  ).split("\n");

  const sittings: FinalExamSitting[] = [];
  const indexByKey = new Map<string, number>();
  for (const rawLine of lines) {
    const line = rawLine.replace(/\s+/g, " ").trim();
    if (line.length === 0) continue;
    const match = PARAGRAPH_PATTERN.exec(line);
    if (!match) continue;

    const monthIndex = MONTHS.findIndex((name) => name === match[1].toLowerCase() || (match[1].length === 3 && name.startsWith(match[1].toLowerCase())));
    if (monthIndex < 0) continue;
    const year = Number(match[3]);
    const dayOfMonth = Number(match[2]);
    // Round-trip through a UTC date so "February 30" is rejected, not
    // silently turned into March 2.
    const probe = new Date(Date.UTC(year, monthIndex, dayOfMonth));
    if (probe.getUTCFullYear() !== year || probe.getUTCMonth() !== monthIndex || probe.getUTCDate() !== dayOfMonth) continue;

    const start = clockMinutes(match[4], match[5], match[6]);
    const end = clockMinutes(match[7], match[8], match[9]);
    if (start === undefined || end === undefined || end <= start) continue;

    const day = `${String(year).padStart(4, "0")}-${String(monthIndex + 1).padStart(2, "0")}-${String(dayOfMonth).padStart(2, "0")}`;
    const room = (match[10] ?? "").replace(/\s+/g, " ").trim();
    const key = `${day}|${start}|${end}`;
    const existing = indexByKey.get(key);
    if (existing === undefined) {
      indexByKey.set(key, sittings.length);
      sittings.push({ day, startMinutes: start, endMinutes: end, rooms: room.length > 0 ? [room] : [] });
    } else if (room.length > 0 && !sittings[existing].rooms.includes(room)) {
      sittings[existing].rooms.push(room);
    }
  }
  return sittings;
}

// ---------------------------------------------------------------------
// fetchFinalExams
// ---------------------------------------------------------------------

const PATH_API_URL = "https://courses.upenn.edu/api/";
const USER_AGENT = "LowHangingFruit/1 (student dashboard; contact in repo)";
const DETAIL_CONCURRENCY = 4;

/** Registrar section types that usually do not carry a final: recitations,
 *  labs and one-on-one or placement types. They are read AFTER the
 *  lecture-like sections, never skipped: ECON 0100's lectures list nothing
 *  while all 27 of its recitations list the Friday exam, each in its own
 *  room, so leaving recitations out would tell those students nothing. */
const LATE_SECTION_TYPES: ReadonlySet<string> = new Set(["REC", "LAB", "IND", "CLN", "SRT", "DIS"]);

export interface FetchFinalExamsOptions {
  /** Catalog code with the dash ("CIS-2400"). */
  catalogCode: string;
  /** Penn Labs semester code ("2026C"). */
  semester: string;
  fetchImpl: typeof fetch;
  /** Per request, not for the whole read. */
  timeoutMs: number;
  /** Most sections whose details are read, lecture-like first. Defaults to 48. */
  maxSections?: number;
  /** Injected for tests; defaults to the current time. */
  now?: () => Date;
  /** Told why a read came back `undefined` after the search: the request
   *  failed, or it succeeded and listed no exact-code, non-cancelled
   *  section (the caller waits longer before asking again). */
  onMiss?: (reason: "search-failed" | "no-section") => void;
}

async function postPath(
  fetchImpl: typeof fetch,
  route: "search" | "details",
  body: unknown,
  timeoutMs: number,
): Promise<unknown | undefined> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await fetchImpl(`${PATH_API_URL}?page=fose&route=${route}`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "User-Agent": USER_AGENT },
      body: JSON.stringify(body),
      signal: controller.signal,
    });
    if (!response.ok) return undefined;
    return await response.json();
  } catch {
    // A transport failure, a bad body and our own timeout abort all land
    // here; the caller treats them alike (unknown, try again later).
    return undefined;
  } finally {
    clearTimeout(timer);
  }
}

interface SearchSection {
  no: string;
  crn: string;
  schd: string;
}

function readSearchSections(body: unknown, code: string): SearchSection[] {
  if (typeof body !== "object" || body === null) return [];
  const results = (body as Record<string, unknown>)["results"];
  if (!Array.isArray(results)) return [];
  const seen = new Set<string>();
  const sections: SearchSection[] = [];
  for (const entry of results) {
    if (typeof entry !== "object" || entry === null) continue;
    const record = entry as Record<string, unknown>;
    // The keyword search also returns other courses that merely mention the
    // code ("CIS 1905" for "CIS 2400"); only the exact code is ours.
    if (record["code"] !== code) continue;
    const cancelled = record["isCancelled"];
    if (cancelled !== undefined && cancelled !== null && cancelled !== "" && cancelled !== false && cancelled !== 0 && cancelled !== "0") continue;
    const no = record["no"];
    const crn = record["crn"];
    if (typeof no !== "string" || no.length === 0 || typeof crn !== "string" || crn.length === 0) continue;
    if (seen.has(crn)) continue;
    seen.add(crn);
    sections.push({ no, crn, schd: typeof record["schd"] === "string" ? record["schd"].toUpperCase() : "" });
  }
  return sections.sort((a, b) => a.no.localeCompare(b.no) || a.crn.localeCompare(b.crn));
}

/**
 * Reads the final exam times of one course from Path@Penn. Returns
 * `undefined` only when the search itself failed or listed no exact-code,
 * non-cancelled section; a failing details request merely leaves that
 * section out of `bySection` (unknown). Never throws.
 */
export async function fetchFinalExams(options: FetchFinalExamsOptions): Promise<FinalExamsRead | undefined> {
  try {
    const srcdb = pathSrcdb(options.semester);
    if (srcdb === undefined) return undefined;
    const code = options.catalogCode.replace("-", " ");
    const maxSections = Math.max(1, options.maxSections ?? 48);

    const searchBody = await postPath(
      options.fetchImpl,
      "search",
      { other: { srcdb }, criteria: [{ field: "keyword", value: code }] },
      options.timeoutMs,
    );
    const all = readSearchSections(searchBody, code);
    if (all.length === 0) {
      options.onMiss?.(searchBody === undefined ? "search-failed" : "no-section");
      return undefined;
    }
    const lectureLike = all.filter((section) => !LATE_SECTION_TYPES.has(section.schd));
    const rest = all.filter((section) => LATE_SECTION_TYPES.has(section.schd));
    const chosen = [...lectureLike, ...rest].slice(0, maxSections);

    const bySection: Record<string, FinalExamSitting[]> = {};
    let next = 0;
    const worker = async (): Promise<void> => {
      while (next < chosen.length) {
        const section = chosen[next++];
        const detail = await postPath(
          options.fetchImpl,
          "details",
          { group: `code:${code}`, key: `crn:${section.crn}`, srcdb, matched: `crn:${section.crn}` },
          options.timeoutMs,
        );
        if (typeof detail !== "object" || detail === null) continue;
        const record = detail as Record<string, unknown>;
        // `{"fatal":"result is null"}` is how Path@Penn answers a CRN it no
        // longer knows, with HTTP 200.
        if ("fatal" in record) continue;
        if (typeof record["exam_time"] !== "string") continue;
        bySection[section.no] = parseExamTimeHTML(record["exam_time"]);
      }
    };
    await Promise.all(Array.from({ length: Math.min(DETAIL_CONCURRENCY, chosen.length) }, () => worker()));

    return { readAt: (options.now?.() ?? new Date()).toISOString(), bySection };
  } catch {
    return undefined;
  }
}

// ---------------------------------------------------------------------
// finalExamsNeedRefresh
// ---------------------------------------------------------------------

const REFRESH_AFTER_MS = 12 * 60 * 60 * 1000;

/** True inside Penn's exam season, by the New York calendar date: Sep 20 to
 *  Dec 20 and Feb 15 to May 20, inclusive. Wide on purpose: it only has to
 *  cover the weeks in which a time can still change. */
function inExamSeason(now: Date): boolean {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: "America/New_York",
    month: "numeric",
    day: "numeric",
  }).formatToParts(now);
  const month = Number(parts.find((p) => p.type === "month")?.value);
  const day = Number(parts.find((p) => p.type === "day")?.value);
  const ordinal = month * 100 + day;
  return (ordinal >= 920 && ordinal <= 1220) || (ordinal >= 215 && ordinal <= 520);
}

/**
 * Whether sync should read this course's exams now. Never read -> yes.
 * Inside exam season a read older than 12 hours (or one whose timestamp does
 * not parse) is re-read, since rooms are assigned late and moved; outside it
 * the first read is kept, because nothing about a finished or distant term
 * is worth a request per hour. Pure: `now` is a parameter.
 */
export function finalExamsNeedRefresh(read: FinalExamsRead | undefined, now: Date): boolean {
  if (read === undefined) return true;
  if (!inExamSeason(now)) return false;
  const readMs = new Date(read.readAt).getTime();
  if (Number.isNaN(readMs)) return true;
  return now.getTime() - readMs > REFRESH_AFTER_MS;
}

const ATTEMPT_COOLDOWN_NO_SECTIONS_MS = 24 * 60 * 60 * 1000;
const ATTEMPT_COOLDOWN_OTHER_MS = 60 * 60 * 1000;

/** True when a recent failed attempt says not to try this course yet. An
 *  unparseable timestamp blocks nothing. Pure. */
export function finalExamsAttemptBlocks(attempt: FinalExamsAttempt | undefined, now: Date): boolean {
  if (attempt === undefined) return false;
  const atMs = new Date(attempt.at).getTime();
  if (Number.isNaN(atMs)) return false;
  const cooldown = attempt.noSections ? ATTEMPT_COOLDOWN_NO_SECTIONS_MS : ATTEMPT_COOLDOWN_OTHER_MS;
  return now.getTime() - atMs < cooldown;
}

/** Whether sync should try to read this course now: the refresh rule says
 *  so and a past failure is not still cooling down. */
export function finalExamsDue(read: FinalExamsRead | undefined, attempt: FinalExamsAttempt | undefined, now: Date): boolean {
  return finalExamsNeedRefresh(read, now) && !finalExamsAttemptBlocks(attempt, now);
}

function fnv1a(text: string): number {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i += 1) {
    hash ^= text.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193) >>> 0;
  }
  return hash >>> 0;
}

/**
 * Which due courses get the few slots of one manifest call. Never-read
 * courses come first, rotated by a hash of the code and the UTC hour (so the
 * same unreadable few cannot hold every slot forever: the order changes each
 * hour and is the same for every request within it); then read courses,
 * oldest read first. Deterministic for a given `now`. Pure.
 */
export function pickFinalExamReads(
  candidates: readonly { code: string; read: FinalExamsRead | undefined }[],
  now: Date,
  limit: number,
): string[] {
  const hour = Math.floor(now.getTime() / (60 * 60 * 1000));
  const rank = (c: { code: string; read: FinalExamsRead | undefined }): [number, number, string] => {
    if (c.read === undefined) return [0, fnv1a(`${c.code}|${hour}`), c.code];
    const ms = new Date(c.read.readAt).getTime();
    return [1, Number.isNaN(ms) ? 0 : ms, c.code];
  };
  return [...candidates]
    .sort((a, b) => {
      const x = rank(a);
      const y = rank(b);
      return x[0] - y[0] || x[1] - y[1] || x[2].localeCompare(y[2]);
    })
    .slice(0, Math.max(0, limit))
    .map((c) => c.code);
}

// ---------------------------------------------------------------------
// Storage: finalExams rides inside the existing `components` jsonb
// ---------------------------------------------------------------------
//
// `catalog_courses.components` is a jsonb array and the row has no spare
// column, and a migration for one optional blob is not worth the deploy
// ordering it brings (a deploy before the migration would 500 every upsert).
// So each component carries `finalExams` for ITS OWN sections only
// (`{ readAt, bySection }`, the section number as key), and the row-level
// `CatalogCourseRow.finalExams` is derived from the components on read and
// never persisted itself. Consequences, all deliberate:
//  - A row written before this has no such key; its absence is not
//    "legacy" and `componentsLackSectionDetails` is untouched, so nothing
//    refetches Penn Labs because of it.
//  - A Path@Penn section that Penn Labs does not list for the course has no
//    component to live in and is dropped on write.
//  - Penn Labs refetching a row builds fresh components without the key;
//    `sync` carries the old read over with `withFinalExams` first.

function sectionNumber(sectionID: string): string {
  const dash = sectionID.lastIndexOf("-");
  return dash >= 0 ? sectionID.slice(dash + 1) : sectionID;
}

/** Validates an untrusted (jsonb) value into a `FinalExamsRead`, dropping
 *  whatever is malformed; `undefined` when nothing usable remains. */
export function normalizeFinalExamsRead(raw: unknown): FinalExamsRead | undefined {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return undefined;
  const record = raw as Record<string, unknown>;
  const readAt = record["readAt"];
  if (typeof readAt !== "string") return undefined;
  const rawBySection = record["bySection"];
  if (typeof rawBySection !== "object" || rawBySection === null || Array.isArray(rawBySection)) return undefined;
  const bySection: Record<string, FinalExamSitting[]> = {};
  for (const [section, value] of Object.entries(rawBySection as Record<string, unknown>)) {
    if (!Array.isArray(value)) continue;
    const sittings: FinalExamSitting[] = [];
    for (const entry of value) {
      if (typeof entry !== "object" || entry === null) continue;
      const s = entry as Record<string, unknown>;
      const day = s["day"];
      const startMinutes = s["startMinutes"];
      const endMinutes = s["endMinutes"];
      if (
        typeof day !== "string" || typeof startMinutes !== "number" || typeof endMinutes !== "number" ||
        !Number.isFinite(startMinutes) || !Number.isFinite(endMinutes)
      ) continue;
      const rooms = Array.isArray(s["rooms"]) ? s["rooms"].filter((r): r is string => typeof r === "string") : [];
      sittings.push({ day, startMinutes, endMinutes, rooms });
    }
    bySection[section] = sittings;
  }
  if (Object.keys(bySection).length === 0) return undefined;
  return { readAt, bySection };
}

/** Validates a stored attempt; `undefined` when unusable. */
export function normalizeFinalExamsAttempt(raw: unknown): FinalExamsAttempt | undefined {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return undefined;
  const record = raw as Record<string, unknown>;
  const at = record["at"];
  if (typeof at !== "string") return undefined;
  return { at, noSections: record["noSections"] === true };
}

/** The newest attempt any component holds. */
export function finalExamsAttemptFromComponents(components: readonly CatalogComponent[]): FinalExamsAttempt | undefined {
  let newest: FinalExamsAttempt | undefined;
  for (const component of components) {
    const attempt = component.finalExamsAttempt;
    if (attempt !== undefined && (newest === undefined || attempt.at > newest.at)) newest = attempt;
  }
  return newest;
}

/** The row-level view of what the components hold: every component's
 *  sections merged, `readAt` the earliest among them (so a refresh rule
 *  errs toward re-reading). */
export function finalExamsFromComponents(components: readonly CatalogComponent[]): FinalExamsRead | undefined {
  const bySection: Record<string, FinalExamSitting[]> = {};
  let readAt: string | undefined;
  for (const component of components) {
    const read = component.finalExams;
    if (read === undefined) continue;
    Object.assign(bySection, read.bySection);
    if (readAt === undefined || read.readAt < readAt) readAt = read.readAt;
  }
  if (readAt === undefined || Object.keys(bySection).length === 0) return undefined;
  return { readAt, bySection };
}

/** `row` with `read` spread over its components (each keeps only the
 *  sections it lists) and `row.finalExams` set to the derived view. A read
 *  is MERGED over what the row already holds: sections the new read has
 *  overwrite, sections it omitted (their request failed this time) keep
 *  their previous value, and `readAt` is the new read's. Pass `undefined`
 *  to clear. A stored read also clears any remembered failed attempt.
 *  Returns a new row; `row` is untouched. */
export function withFinalExams(row: CatalogCourseRow, read: FinalExamsRead | undefined): CatalogCourseRow {
  const merged: FinalExamsRead | undefined = read === undefined
    ? undefined
    : { readAt: read.readAt, bySection: { ...(row.finalExams?.bySection ?? {}), ...read.bySection } };
  const components = row.components.map((component) => {
    const { finalExams: _dropped, finalExamsAttempt: _attempt, ...rest } = component;
    if (merged === undefined) return rest as CatalogComponent;
    const own: Record<string, FinalExamSitting[]> = {};
    for (const id of component.sectionIDs) {
      const number = sectionNumber(id);
      if (Object.prototype.hasOwnProperty.call(merged.bySection, number)) own[number] = merged.bySection[number];
    }
    return Object.keys(own).length > 0
      ? { ...rest, finalExams: { readAt: merged.readAt, bySection: own } } as CatalogComponent
      : rest as CatalogComponent;
  });
  return { ...row, components, finalExams: finalExamsFromComponents(components), finalExamsAttempt: undefined };
}

/** `row` with a failed attempt remembered beside whatever read it holds
 *  (components keep their `finalExams`). Never changes `row.finalExams`. */
export function withFinalExamsAttempt(row: CatalogCourseRow, attempt: FinalExamsAttempt): CatalogCourseRow {
  const components = row.components.map((component) => ({ ...component, finalExamsAttempt: attempt }));
  return { ...row, components, finalExamsAttempt: attempt };
}
