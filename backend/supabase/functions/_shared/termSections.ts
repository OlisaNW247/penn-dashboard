// Registration and term sections (backend/PROTOCOL.md -> "Registration and
// term sections"). Pure shaping of a student's registered sections, the
// Path@Penn public-search reader that lists a course's sections (with their
// meeting patterns) for ANY term, and the resolver that turns the phone's
// opaque section reference into a section number. Everything here is pure or
// takes an injected `fetchImpl`, and nothing throws on junk input.
//
// Why a table of its own and not `catalog_courses`: that table's primary key
// is the course code, one semester per course, and it follows the semester in
// session by date, so it cannot hold next semester's meeting times.
//
// The shape of FOSE's search results (`meetingTimes` as a JSON string such as
// `[{"meet_day":"1","start_time":"1015","end_time":"1144"}]`, "0" = Monday ..
// "6" = Sunday) comes from CourseLeaf's public responses and is NOT verified
// against Penn's live site. It is parsed leniently: a section whose meeting
// pattern cannot be read is still stored with `meetings: []`, which is enough
// to resolve a CRN to a section number.

import { academicSemester, catalogCode } from "./catalog.ts";
import { pathSrcdb } from "./finalExams.ts";

export const MAX_TERMS = 4;
export const MAX_ROWS_PER_TERM = 40;
export const MAX_FETCHES = 12;
export const FETCH_CONCURRENCY = 4;
export const FETCH_TIMEOUT_MS = 6000;
export const OVERALL_DEADLINE_MS = 20000;
export const SECTIONS_FRESH_MS = 24 * 60 * 60 * 1000;
export const DAILY_PUT_CAP = 50;

const PATH_API_URL = "https://courses.upenn.edu/api/";
const USER_AGENT = "LowHangingFruit/1 (student dashboard; contact in repo)";

export interface TermMeeting {
  /** 1 = Sunday ... 7 = Saturday, like `CatalogMeeting`. */
  weekday: number;
  startMinutes: number;
  endMinutes: number;
  room: string | null;
}

export interface TermSection {
  crn: string;
  no: string;
  activity: string;
  meetings: TermMeeting[];
}

export interface RegisteredRowInput {
  code: string;
  ref: string;
}

export interface RegisteredRow {
  term: string;
  courseCode: string;
  sectionRef: string;
  sectionNo: string | null;
  activity: string | null;
}

// ---------------------------------------------------------------------
// Term codes
// ---------------------------------------------------------------------

const TERM_PATTERN = /^(\d{4})(10|20|30)$/;
const SEMESTER_LETTER: Record<string, string> = { "10": "A", "20": "B", "30": "C" };

/** True for a six-digit Path@Penn term code, `YYYY` + 10, 20 or 30. */
export function isTermCode(value: unknown): value is string {
  return typeof value === "string" && TERM_PATTERN.test(value);
}

/** The reverse of `pathSrcdb`: "202630" -> "2026C"; `undefined` for anything else. */
export function semesterFromSrcdb(term: string): string | undefined {
  const match = TERM_PATTERN.exec(term);
  if (!match) return undefined;
  return `${match[1]}${SEMESTER_LETTER[match[2]]}`;
}

/** Terms in calendar order as consecutive integers (spring, summer, fall). */
export function termOrdinal(term: string): number | undefined {
  const match = TERM_PATTERN.exec(term);
  if (!match) return undefined;
  return Number(match[1]) * 3 + (Number(match[2]) / 10 - 1);
}

/** The by-date current term's code ("202630" in December 2026). */
export function currentTerm(now: Date): string | undefined {
  return pathSrcdb(academicSemester(now));
}

/** A term is kept only when it is not older than the term before the current one. */
export function termIsKept(term: string, now: Date): boolean {
  const ordinal = termOrdinal(term);
  const current = currentTerm(now);
  const currentOrdinal = current === undefined ? undefined : termOrdinal(current);
  if (ordinal === undefined || currentOrdinal === undefined) return false;
  return ordinal >= currentOrdinal - 1;
}

// ---------------------------------------------------------------------
// The put body
// ---------------------------------------------------------------------

const COURSE_CODE_PATTERN = /^[A-Z]{2,5} [0-9]{3,4}[A-Z]?$/;
const REF_PATTERN = /^[0-9A-Za-z]{1,12}$/;

/** A course code in the stored form ("CIS 2400"), or `null`. */
export function normalizeCourseCode(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const code = value.trim().toUpperCase().replace(/\s+/g, " ");
  return COURSE_CODE_PATTERN.test(code) ? code : null;
}

/**
 * Shapes the `terms` object of a put: at most 4 kept terms (in key order,
 * which for these integer-like keys is ascending), old terms ignored, at most
 * 40 rows per term, malformed or repeated rows skipped. Returns `null` when
 * `terms` is not an object at all (the handler answers 400).
 */
export function shapeTerms(raw: unknown, now: Date): Map<string, RegisteredRowInput[]> | null {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) return null;
  const out = new Map<string, RegisteredRowInput[]>();
  for (const [term, list] of Object.entries(raw as Record<string, unknown>)) {
    if (out.size >= MAX_TERMS) break;
    if (!isTermCode(term) || !termIsKept(term, now)) continue;
    if (!Array.isArray(list)) continue;
    const rows: RegisteredRowInput[] = [];
    const seen = new Set<string>();
    for (const item of list) {
      if (rows.length >= MAX_ROWS_PER_TERM) break;
      if (typeof item !== "object" || item === null || Array.isArray(item)) continue;
      const record = item as Record<string, unknown>;
      const code = normalizeCourseCode(record["code"]);
      const ref = record["ref"];
      if (code === null || typeof ref !== "string" || !REF_PATTERN.test(ref)) continue;
      const key = `${code}|${ref}`;
      if (seen.has(key)) continue;
      seen.add(key);
      rows.push({ code, ref });
    }
    out.set(term, rows);
  }
  return out;
}

// ---------------------------------------------------------------------
// Parsing a search result
// ---------------------------------------------------------------------

/** "1015" -> 615, "845" -> 525, "08:45" -> 525; `undefined` for anything else. */
export function parseClock(value: unknown): number | undefined {
  let text: string;
  if (typeof value === "number" && Number.isInteger(value)) text = String(value);
  else if (typeof value === "string") text = value.trim();
  else return undefined;
  let hour: number;
  let minute: number;
  const colon = /^(\d{1,2}):(\d{2})$/.exec(text);
  if (colon) {
    hour = Number(colon[1]);
    minute = Number(colon[2]);
  } else if (/^\d{3,4}$/.test(text)) {
    const padded = text.padStart(4, "0");
    hour = Number(padded.slice(0, 2));
    minute = Number(padded.slice(2));
  } else {
    return undefined;
  }
  if (hour > 23 || minute > 59) return undefined;
  return hour * 60 + minute;
}

/** FOSE's `meet_day` (0 = Monday .. 6 = Sunday) -> 1 = Sunday .. 7 = Saturday. */
export function weekdayFromMeetDay(value: unknown): number | undefined {
  let n: number;
  if (typeof value === "number") n = value;
  else if (typeof value === "string" && /^\d$/.test(value.trim())) n = Number(value.trim());
  else return undefined;
  if (!Number.isInteger(n) || n < 0 || n > 6) return undefined;
  return n === 6 ? 1 : n + 2;
}

/** Reads a `meetingTimes` value (a JSON string or an already-parsed array). Never throws. */
export function parseMeetingTimes(raw: unknown): TermMeeting[] {
  try {
    let value: unknown = raw;
    if (typeof value === "string") {
      if (value.trim().length === 0) return [];
      value = JSON.parse(value);
    }
    if (!Array.isArray(value)) return [];
    const meetings: TermMeeting[] = [];
    const seen = new Set<string>();
    for (const entry of value) {
      if (typeof entry !== "object" || entry === null) continue;
      const record = entry as Record<string, unknown>;
      const weekday = weekdayFromMeetDay(record["meet_day"]);
      const start = parseClock(record["start_time"]);
      const end = parseClock(record["end_time"]);
      if (weekday === undefined || start === undefined || end === undefined || end <= start) continue;
      const key = `${weekday}|${start}|${end}`;
      if (seen.has(key)) continue;
      seen.add(key);
      meetings.push({ weekday, startMinutes: start, endMinutes: end, room: null });
    }
    return meetings;
  } catch {
    return [];
  }
}

/** Every exact-code, non-cancelled section of a search body. Never throws. */
export function readTermSections(body: unknown, code: string): TermSection[] {
  try {
    if (typeof body !== "object" || body === null) return [];
    const results = (body as Record<string, unknown>)["results"];
    if (!Array.isArray(results)) return [];
    const seen = new Set<string>();
    const sections: TermSection[] = [];
    for (const entry of results) {
      if (typeof entry !== "object" || entry === null) continue;
      const record = entry as Record<string, unknown>;
      if (record["code"] !== code) continue;
      const cancelled = record["isCancelled"];
      if (cancelled !== undefined && cancelled !== null && cancelled !== "" && cancelled !== false && cancelled !== 0 && cancelled !== "0") continue;
      const no = record["no"];
      const crn = record["crn"];
      if (typeof no !== "string" || no.length === 0 || typeof crn !== "string" || crn.length === 0) continue;
      if (seen.has(crn)) continue;
      seen.add(crn);
      sections.push({
        crn,
        no,
        activity: typeof record["schd"] === "string" ? record["schd"].toUpperCase() : "",
        meetings: parseMeetingTimes(record["meetingTimes"]),
      });
    }
    return sections.sort((a, b) => a.no.localeCompare(b.no) || a.crn.localeCompare(b.crn));
  } catch {
    return [];
  }
}

/** Validates an untrusted (jsonb) value into a section list, dropping what is malformed. */
export function normalizeStoredSections(raw: unknown): TermSection[] {
  if (!Array.isArray(raw)) return [];
  const out: TermSection[] = [];
  for (const entry of raw) {
    if (typeof entry !== "object" || entry === null) continue;
    const record = entry as Record<string, unknown>;
    if (typeof record["crn"] !== "string" || typeof record["no"] !== "string") continue;
    out.push({
      crn: record["crn"],
      no: record["no"],
      activity: typeof record["activity"] === "string" ? record["activity"] : "",
      meetings: parseStoredMeetings(record["meetings"]),
    });
  }
  return out;
}

function parseStoredMeetings(raw: unknown): TermMeeting[] {
  if (!Array.isArray(raw)) return [];
  const out: TermMeeting[] = [];
  for (const entry of raw) {
    if (typeof entry !== "object" || entry === null) continue;
    const m = entry as Record<string, unknown>;
    if (typeof m["weekday"] !== "number" || typeof m["startMinutes"] !== "number" || typeof m["endMinutes"] !== "number") continue;
    out.push({
      weekday: m["weekday"],
      startMinutes: m["startMinutes"],
      endMinutes: m["endMinutes"],
      room: typeof m["room"] === "string" ? m["room"] : null,
    });
  }
  return out;
}

// ---------------------------------------------------------------------
// Resolving a registration reference
// ---------------------------------------------------------------------

function stripZeros(value: string): string {
  const stripped = value.replace(/^0+/, "");
  return stripped.length === 0 ? "0" : stripped;
}

/** The section a `ref` names: by CRN first, then by section number (leading zeros ignored). */
export function resolveSection(sections: readonly TermSection[], ref: string): TermSection | undefined {
  const byCRN = sections.find((s) => s.crn === ref);
  if (byCRN) return byCRN;
  const wanted = stripZeros(ref);
  return sections.find((s) => s.no === ref || stripZeros(s.no) === wanted);
}

// ---------------------------------------------------------------------
// Fetching
// ---------------------------------------------------------------------

/**
 * One public Path@Penn `search` for a course in a term. `undefined` when the
 * request failed or listed no exact-code, non-cancelled section. Never throws.
 */
export async function fetchTermSections(
  fetchImpl: typeof fetch,
  code: string,
  term: string,
  timeoutMs: number,
): Promise<TermSection[] | undefined> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), Math.max(1, timeoutMs));
  try {
    const response = await fetchImpl(`${PATH_API_URL}?page=fose&route=search`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "User-Agent": USER_AGENT },
      body: JSON.stringify({ other: { srcdb: term }, criteria: [{ field: "keyword", value: code }] }),
      signal: controller.signal,
    });
    if (!response.ok) return undefined;
    const sections = readTermSections(await response.json(), code);
    return sections.length === 0 ? undefined : sections;
  } catch {
    return undefined;
  } finally {
    clearTimeout(timer);
  }
}

export interface TermSectionsStoredRow {
  catalogCode: string;
  term: string;
  sections: TermSection[];
  fetchedAt: string;
}

export interface PickedFetch {
  code: string;
  term: string;
}

/** True when the stored list is missing, unreadable-dated or older than 24 hours. */
export function sectionsNeedFetch(stored: TermSectionsStoredRow | undefined, now: Date): boolean {
  if (stored === undefined) return true;
  const ms = new Date(stored.fetchedAt).getTime();
  if (Number.isNaN(ms)) return true;
  return now.getTime() - ms > SECTIONS_FRESH_MS;
}

/** The distinct (code, term) pairs of an accepted put, in term then code order. */
export function distinctPairs(terms: ReadonlyMap<string, readonly RegisteredRowInput[]>): PickedFetch[] {
  const pairs: PickedFetch[] = [];
  for (const [term, rows] of terms) {
    const codes = [...new Set(rows.map((r) => r.code))].sort();
    for (const code of codes) pairs.push({ code, term });
  }
  return pairs;
}

export function pairKey(code: string, term: string): string {
  return `${catalogCode(code) ?? code}|${term}`;
}

/**
 * Fetches the given pairs: at most 12, 4 at a time, 6 s each, nothing started
 * after the 20 s overall deadline. A failed fetch is simply absent from the
 * answer. Never throws.
 */
export async function fetchPairs(
  fetchImpl: typeof fetch,
  pairs: readonly PickedFetch[],
  nowMs: () => number = () => Date.now(),
): Promise<Map<string, TermSection[]>> {
  const out = new Map<string, TermSection[]>();
  const chosen = pairs.slice(0, MAX_FETCHES);
  const started = nowMs();
  let next = 0;
  const worker = async (): Promise<void> => {
    while (next < chosen.length) {
      const remaining = OVERALL_DEADLINE_MS - (nowMs() - started);
      if (remaining <= 0) return;
      const pair = chosen[next++];
      try {
        const sections = await fetchTermSections(fetchImpl, pair.code, pair.term, Math.min(FETCH_TIMEOUT_MS, remaining));
        if (sections !== undefined) out.set(pairKey(pair.code, pair.term), sections);
      } catch {
        // fetchTermSections does not throw; this keeps a worker alive regardless.
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(FETCH_CONCURRENCY, chosen.length) }, () => worker()));
  return out;
}

/** Resolves every accepted row against the term's section list for its course. */
export function resolveRows(
  terms: ReadonlyMap<string, readonly RegisteredRowInput[]>,
  sectionsFor: (code: string, term: string) => readonly TermSection[],
): RegisteredRow[] {
  const rows: RegisteredRow[] = [];
  for (const [term, list] of terms) {
    for (const input of list) {
      const section = resolveSection(sectionsFor(input.code, term), input.ref);
      rows.push({
        term,
        courseCode: input.code,
        sectionRef: input.ref,
        sectionNo: section ? section.no : null,
        activity: section && section.activity.length > 0 ? section.activity : null,
      });
    }
  }
  return rows;
}
