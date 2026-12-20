// "Took it with your professor" (docs/FRIENDS_BACKEND.md, "Same professor").
//
// A friend's past class carries the section number the phone read from
// Canvas. This file turns that, and the caller's own current section, into one
// yes/no per person: did they have a lecture instructor you have now? The
// answer is the single optional flag `sameProfessor: true`; an instructor's
// name or key, a section number, and a `false` never reach a phone. Every
// "I do not know" (no section, a fetch that failed, a course Penn Labs does
// not list for that term) is the key being absent, which is also what a
// different professor looks like, so the flag cannot be used to tell the two
// apart.
//
// Instructors come from Penn Labs' public course API, the same source
// `catalog.ts` reads. They are not read from `catalog_courses`: that table
// drops Penn Labs' instructor ids on purpose (names only), and a key made of
// an id on one side and a name on the other would never intersect. The cache
// here (`friend_course_instructors`) is public course data with no user id.
//
// Nothing in this file throws into a friends answer. Any failure is
// "unknown".
import { academicSemester, catalogCode, fetchPennLabsCourseJSON, primaryActivity } from "./catalog.ts";
import type { FriendsStore, InstructorCacheRow } from "./friendsStore.ts";

export const PROFESSOR_MAX_FETCHES = 6;
/** Per fetch. The overall deadline below is what bounds the answer. */
export const PROFESSOR_FETCH_TIMEOUT_MS = 2500;
/** The longest a friends answer waits for Penn Labs, however many fetches
 *  are running. Those still running at the deadline are unknown this time and
 *  fill the cache for the next request. */
export const PROFESSOR_DEADLINE_MS = 2800;
/** A past semester with an empty cached answer (Penn Labs 404, or a course
 *  with no listed lecture instructor) is asked again after this long. A
 *  past semester with instructors is never asked again: it cannot change. */
export const PROFESSOR_EMPTY_RETRY_MS = 7 * 24 * 60 * 60 * 1000;
/** The current semester's instructors can change (a late reassignment). */
export const PROFESSOR_CURRENT_REFETCH_MS = 24 * 60 * 60 * 1000;

/** Lecture section number -> instructor keys (Penn Labs instructor id, else
 *  the lowercased, whitespace-collapsed name), sorted. A lecture section with
 *  no named instructor has an empty list. */
export type LectureInstructors = Record<string, string[]>;

// --- pure helpers ----------------------------------------------------------------

/** "fall 2025" -> "2025C", "spring 2026" -> "2026A", "summer 2025" -> "2025B";
 *  an already-coded "2025c" is accepted. Anything else is null, and a null
 *  semester is "no professor answer". */
export function termToSemester(term: string | null | undefined): string | null {
  if (typeof term !== "string") return null;
  const t = term.trim().toLowerCase();
  const named = /^(spring|summer|fall)\s+(\d{4})$/.exec(t);
  if (named) {
    const letter = named[1] === "spring" ? "A" : named[1] === "summer" ? "B" : "C";
    return `${named[2]}${letter}`;
  }
  const coded = /^(\d{4})([abc])$/.exec(t);
  if (coded) return `${coded[1]}${coded[2].toUpperCase()}`;
  return null;
}

/** "001", "1" and "0001" are one section. Null when it is not 1 to 4 digits. */
export function sectionKey(section: string | null | undefined): string | null {
  if (typeof section !== "string" || !/^[0-9]{1,4}$/.test(section)) return null;
  return String(parseInt(section, 10));
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function instructorKey(raw: unknown): string | null {
  if (!isRecord(raw)) return null;
  const id = raw["id"];
  if (typeof id === "number" && Number.isFinite(id)) return String(id);
  if (typeof id === "string" && id.trim().length > 0) return id.trim();
  const name = raw["name"];
  if (typeof name !== "string") return null;
  const key = name.trim().toLowerCase().replace(/\s+/g, " ");
  return key.length > 0 ? key : null;
}

/** Reads a Penn Labs course answer into `{ lecture section: keys }`. Lecture
 *  sections only (activity LEC); a course with no LEC section uses its primary
 *  activity as `catalog.ts` orders them. Recitation and lab instructors (the
 *  TAs) are never read. Undefined when the answer is not a course with a
 *  `sections` list, so a malformed answer is "unknown" and not "no lecture
 *  instructors". */
export function instructorsByLecture(json: unknown): LectureInstructors | undefined {
  if (!isRecord(json) || !Array.isArray(json["sections"])) return undefined;
  const sections: Array<{ number: string; activity: string; keys: string[] }> = [];
  for (const item of json["sections"] as unknown[]) {
    if (!isRecord(item)) continue;
    const id = item["id"];
    const activity = item["activity"];
    if (typeof id !== "string" || typeof activity !== "string" || activity.length === 0) continue;
    const number = id.split("-").pop() ?? "";
    if (sectionKey(number) === null) continue;
    const keys = new Set<string>();
    if (Array.isArray(item["instructors"])) {
      for (const inst of item["instructors"] as unknown[]) {
        const k = instructorKey(inst);
        if (k) keys.add(k);
      }
    }
    sections.push({ number, activity, keys: [...keys].sort() });
  }
  const activities = sections.map((s) => s.activity);
  const lecture = activities.includes("LEC") ? "LEC" : primaryActivity(activities);
  const out: LectureInstructors = {};
  if (lecture === undefined) return out;
  for (const s of sections) {
    if (s.activity !== lecture) continue;
    const merged = new Set([...(out[s.number] ?? []), ...s.keys]);
    out[s.number] = [...merged].sort();
  }
  return out;
}

/** The instructor set of someone's class: their own lecture section's when
 *  that section is known and is one of the lecture sections, else the set
 *  every lecture section shares, else undefined (unknown). A section that is
 *  not a lecture (a recitation number) falls back to the shared rule: a
 *  single-instructor course tells us the professor whichever recitation. */
export function instructorsFor(map: LectureInstructors | undefined, section: string | null | undefined): string[] | undefined {
  if (!map) return undefined;
  const lists = Object.entries(map);
  if (lists.length === 0) return undefined;
  const wanted = sectionKey(section);
  if (wanted !== null) {
    const own = lists.find(([n]) => sectionKey(n) === wanted);
    if (own) return own[1].length > 0 ? own[1] : undefined;
  }
  const first = lists[0][1];
  if (first.length === 0) return undefined;
  const same = lists.every(([, keys]) => keys.length === first.length && keys.every((k, i) => k === first[i]));
  return same ? first : undefined;
}

export function sharesInstructor(a: string[] | undefined, b: string[] | undefined): boolean {
  if (!a || !b) return false;
  return a.some((k) => b.includes(k));
}

// --- the per-request resolver ------------------------------------------------------

export interface ProfessorOptions {
  fetchImpl: typeof fetch;
  timeoutMs?: number;
  deadlineMs?: number;
  maxFetches?: number;
}

export interface ProfessorWant {
  /** "CIS 2400" */
  code: string;
  /** "2025C" */
  semester: string;
}

/** Loads what a request needs once (cache first, then at most
 *  `maxFetches` Penn Labs fetches under one deadline) and then answers
 *  synchronously. Built per request, so a map never outlives the request. */
export class ProfessorResolver {
  private readonly known = new Map<string, LectureInstructors>();
  private closed = false;

  constructor(
    private readonly store: FriendsStore,
    private readonly options: ProfessorOptions,
    private readonly now: Date,
    private readonly log?: (line: string) => void,
  ) {}

  private static keyOf(code: string, semester: string): string {
    return `${code}|${semester}`;
  }

  lectures(code: string, semester: string): LectureInstructors | undefined {
    return this.known.get(ProfessorResolver.keyOf(code, semester));
  }

  /** Never throws. */
  async load(wants: ProfessorWant[]): Promise<void> {
    try {
      await this.loadInner(wants);
    } catch {
      // Unknown, never an error in a friends answer.
    }
  }

  private async loadInner(wants: ProfessorWant[]): Promise<void> {
    const distinct = new Map<string, ProfessorWant>();
    for (const w of wants) distinct.set(ProfessorResolver.keyOf(w.code, w.semester), w);
    if (distinct.size === 0) return;

    let cached: InstructorCacheRow[] = [];
    try {
      cached = await this.store.instructorCache([...distinct.values()]);
    } catch {
      cached = [];
    }
    const cacheByKey = new Map(cached.map((r) => [ProfessorResolver.keyOf(r.code, r.semester), r]));

    const currentSemester = academicSemester(this.now);
    const todo: ProfessorWant[] = [];
    for (const [key, want] of distinct) {
      const row = cacheByKey.get(key);
      if (row) this.known.set(key, row.lecture);
      const age = row ? this.now.getTime() - row.fetchedAt.getTime() : Infinity;
      const isCurrent = want.semester >= currentSemester;
      const fresh = row !== undefined &&
        (isCurrent ? age <= PROFESSOR_CURRENT_REFETCH_MS : Object.keys(row.lecture).length > 0 || age <= PROFESSOR_EMPTY_RETRY_MS);
      if (!fresh) todo.push(want);
    }
    const max = this.options.maxFetches ?? PROFESSOR_MAX_FETCHES;
    const batch = todo.slice(0, max);
    if (batch.length === 0) return;

    const tasks = batch.map((want) => this.fetchOne(want));
    let timer: ReturnType<typeof setTimeout> | undefined;
    const deadline = new Promise<void>((resolve) => {
      timer = setTimeout(resolve, this.options.deadlineMs ?? PROFESSOR_DEADLINE_MS);
    });
    try {
      await Promise.race([Promise.all(tasks).then(() => undefined), deadline]);
    } finally {
      clearTimeout(timer);
      // A task still running at the deadline may finish its cache write, but
      // it may not change what this request already used.
      this.closed = true;
    }
    this.log?.(`friends: professors fetched ${batch.length} of ${todo.length}`);
  }

  private async fetchOne(want: ProfessorWant): Promise<void> {
    try {
      const code = catalogCode(want.code);
      if (!code) return;
      const answer = await fetchPennLabsCourseJSON({
        semester: want.semester,
        fetchImpl: this.options.fetchImpl,
        catalogCode: code,
        timeoutMs: this.options.timeoutMs ?? PROFESSOR_FETCH_TIMEOUT_MS,
      });
      // A 404 is a real answer ("not listed that term"): cached empty so the
      // budget is not spent on it every request. Any other failure is not
      // cached and is asked again next time.
      let lecture: LectureInstructors | undefined;
      if (answer.status === 404) lecture = {};
      else if (answer.body !== undefined) lecture = instructorsByLecture(answer.body);
      if (lecture === undefined) return;
      if (!this.closed) this.known.set(ProfessorResolver.keyOf(want.code, want.semester), lecture);
      await this.store.putInstructorCache({ code: want.code, semester: want.semester, lecture, fetchedAt: this.now });
    } catch {
      // Unknown.
    }
  }
}
