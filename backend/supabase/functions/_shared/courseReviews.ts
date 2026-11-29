// Pure validation and shaping for `course-reviews` (docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md).
//
// The phone uploads what Penn Course Review answered for a course, and every
// byte of it passes through here before it can be stored. The rule is an
// allowlist, not a blocklist: the response also carries `instructors` (names,
// ids and per-instructor ratings) and a description, and the wrong fix would
// be to strip those two and trust the rest. Only the keys named below are ever
// copied; an unknown key, `instructors` above all, is dropped silently and
// never stored, whatever the phone sent.

export const CODE_PATTERN = /^[A-Z]{2,5}-[0-9]{3,4}[A-Z]?$/;
export const SEMESTER_PATTERN = /^[0-9]{4}[ABC]$/;
export const MAX_NAME_CHARS = 200;
export const MAX_PLOT_POINTS = 120;
export const MAX_ALIASES = 20;

/** Accepts "CIS 1200", "cis-1200", "CIS1200"; answers "CIS-1200" or null. */
export function normalizeCode(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const m = /^([A-Za-z]{2,5})[\s-]*([0-9]{3,4}[A-Za-z]?)$/.exec(raw.trim());
  if (!m) return null;
  const code = `${m[1]}-${m[2]}`.toUpperCase();
  return CODE_PATTERN.test(code) ? code : null;
}

export type Ratings = Partial<Record<"courseQuality" | "instructorQuality" | "difficulty" | "workRequired" | "amountLearned", number>>;
export interface Registration {
  finalEnrollment?: number;
  percentOpen?: number;
  numOpenings?: number;
  filledInAdvReg?: number;
  semesterCount?: number;
}
export interface Plots {
  percentOpen?: Array<[number, number]>;
  demand?: Array<[number, number]>;
}

const RATING_KEYS = ["courseQuality", "instructorQuality", "difficulty", "workRequired", "amountLearned"] as const;
const REGISTRATION_RANGES: Record<keyof Registration, [number, number]> = {
  finalEnrollment: [0, 2000],
  percentOpen: [0, 1],
  numOpenings: [0, 1000],
  filledInAdvReg: [0, 1],
  semesterCount: [0, 200],
};

function isObject(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}
function finiteIn(v: unknown, lo: number, hi: number): v is number {
  return typeof v === "number" && Number.isFinite(v) && v >= lo && v <= hi;
}

/** Ratings: the five allowed keys, each finite 0..4; null when nothing is left. */
export function shapeRatings(raw: unknown): Ratings | null {
  if (!isObject(raw)) return null;
  const out: Ratings = {};
  for (const k of RATING_KEYS) if (finiteIn(raw[k], 0, 4)) out[k] = raw[k] as number;
  return Object.keys(out).length > 0 ? out : null;
}

export function shapeRegistration(raw: unknown): Registration | null {
  if (!isObject(raw)) return null;
  const out: Registration = {};
  for (const k of Object.keys(REGISTRATION_RANGES) as Array<keyof Registration>) {
    const [lo, hi] = REGISTRATION_RANGES[k];
    if (finiteIn(raw[k], lo, hi)) out[k] = raw[k] as number;
  }
  return Object.keys(out).length > 0 ? out : null;
}

function shapePoints(raw: unknown): Array<[number, number]> | null {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > MAX_PLOT_POINTS) return null;
  const out: Array<[number, number]> = [];
  for (const p of raw) {
    if (!Array.isArray(p) || p.length !== 2) return null;
    const [x, y] = p;
    if (typeof x !== "number" || typeof y !== "number" || !Number.isFinite(x) || !Number.isFinite(y)) return null;
    out.push([x, y]);
  }
  return out;
}

export function shapePlots(raw: unknown): Plots | null {
  if (!isObject(raw)) return null;
  const out: Plots = {};
  const percentOpen = shapePoints(raw.percentOpen);
  if (percentOpen) out.percentOpen = percentOpen;
  const demand = shapePoints(raw.demand);
  if (demand) out.demand = demand;
  return Object.keys(out).length > 0 ? out : null;
}

function boundedInt(v: unknown): number | null {
  return typeof v === "number" && Number.isInteger(v) && v >= 0 && v <= 100000 ? v : null;
}

/** What the phone may upload, after shaping. `code` is canonical; `aliases` includes the requested code. */
export interface ReviewUpload {
  code: string;
  aliases: string[];
  missing: boolean;
  name: string | null;
  latestSemester: string | null;
  numSemesters: number | null;
  numSections: number | null;
  numSectionsRecent: number | null;
  average: Ratings | null;
  recent: Ratings | null;
  registration: Registration | null;
  plots: Plots | null;
}

export type ShapeResult = { ok: true; value: ReviewUpload } | { ok: false; reason: string };

export function shapeUpload(raw: unknown): ShapeResult {
  if (!isObject(raw)) return { ok: false, reason: "not_an_object" };
  const code = normalizeCode(raw.code);
  if (!code) return { ok: false, reason: "bad_code" };
  const aliases = new Set<string>();
  const requested = normalizeCode(raw.requested);
  if (requested && requested !== code) aliases.add(requested);
  if (Array.isArray(raw.aliases)) {
    for (const a of raw.aliases.slice(0, MAX_ALIASES * 2)) {
      const n = normalizeCode(a);
      if (n && n !== code && aliases.size < MAX_ALIASES) aliases.add(n);
    }
  }
  const aliasList = [...aliases].sort();

  if (raw.missing === true) {
    // A tombstone carries no numbers, whatever else the phone sent.
    return {
      ok: true,
      value: {
        code, aliases: aliasList, missing: true, name: null, latestSemester: null, numSemesters: null,
        numSections: null, numSectionsRecent: null, average: null, recent: null, registration: null, plots: null,
      },
    };
  }
  const name = typeof raw.name === "string" && raw.name.trim() ? raw.name.trim().slice(0, MAX_NAME_CHARS) : null;
  const latestSemester = typeof raw.latestSemester === "string" && SEMESTER_PATTERN.test(raw.latestSemester) ? raw.latestSemester : null;
  return {
    ok: true,
    value: {
      code, aliases: aliasList, missing: false, name, latestSemester,
      numSemesters: boundedInt(raw.numSemesters),
      numSections: boundedInt(raw.numSections),
      numSectionsRecent: boundedInt(raw.numSectionsRecent),
      average: shapeRatings(raw.average),
      recent: shapeRatings(raw.recent),
      registration: shapeRegistration(raw.registration),
      plots: shapePlots(raw.plots),
    },
  };
}

/** A stored row, as the database holds it (snake_case). */
export interface ReviewRow {
  code: string;
  aliases: string[];
  missing: boolean;
  name: string | null;
  latest_semester: string | null;
  num_semesters: number | null;
  num_sections: number | null;
  num_sections_recent: number | null;
  average: Ratings | null;
  recent: Ratings | null;
  registration: Registration | null;
  plots: Plots | null;
  fetched_at: string;
  uploads: number;
}

/** The row as the phone receives it (camelCase). */
export function rowToWire(r: ReviewRow) {
  return {
    code: r.code,
    aliases: r.aliases,
    missing: r.missing,
    name: r.name,
    latestSemester: r.latest_semester,
    numSemesters: r.num_semesters,
    numSections: r.num_sections,
    numSectionsRecent: r.num_sections_recent,
    average: r.average,
    recent: r.recent,
    registration: r.registration,
    plots: r.plots,
    fetchedAt: r.fetched_at,
  };
}

export const STALE_AFTER_MS = 45 * 24 * 60 * 60 * 1000;
/** A "nothing known" row goes stale sooner, so a mistaken one is not kept for 45 days. */
export const TOMBSTONE_STALE_AFTER_MS = 7 * 24 * 60 * 60 * 1000;
export const MAX_WANTED = 15;
export const MAX_GET_CODES = 150;
export const MAX_PUT_REVIEWS = 15;
export const DAILY_UPLOAD_CAP = 300;

export function rowMatches(row: ReviewRow, code: string): boolean {
  return row.code === code || row.aliases.includes(code);
}

/** Merges an upload into an existing row (or none): aliases union, uploads + 1, fetched_at now. */
export function mergeUpload(existing: ReviewRow | null, up: ReviewUpload, now: Date): ReviewRow {
  const aliases = new Set([...(existing?.aliases ?? []), ...up.aliases]);
  aliases.delete(up.code);
  return {
    code: up.code,
    aliases: [...aliases].sort(),
    missing: up.missing,
    name: up.name,
    latest_semester: up.latestSemester,
    num_semesters: up.numSemesters,
    num_sections: up.numSections,
    num_sections_recent: up.numSectionsRecent,
    average: up.average,
    recent: up.recent,
    registration: up.registration,
    plots: up.plots,
    fetched_at: now.toISOString(),
    uploads: (existing?.uploads ?? 0) + 1,
  };
}

/** Whether a stored row is past its time: data after 45 days, a tombstone after 7. */
export function isStale(row: ReviewRow, now: Date): boolean {
  const limit = row.missing ? TOMBSTONE_STALE_AFTER_MS : STALE_AFTER_MS;
  return now.getTime() - new Date(row.fetched_at).getTime() > limit;
}

/**
 * Whether an upload must be refused because the stored row is better than
 * anything the upload could add. Data only fills a missing or stale row: a
 * non-missing upload never overwrites a data row fresher than 45 days, and a
 * tombstone never replaces a data row at all. This is what stops one phone
 * from rewriting numbers every classmate is shown.
 */
export function shouldKeepExisting(existing: ReviewRow | null, up: ReviewUpload, now: Date): boolean {
  if (!existing || existing.missing) return false;
  if (up.missing) return true;
  return !isStale(existing, now);
}

/** The requested codes with no row or a stale one, in request order, at most 15. */
export function wantedCodes(codes: string[], rows: ReviewRow[], now: Date): string[] {
  const out: string[] = [];
  for (const code of codes) {
    const row = rows.find((r) => rowMatches(r, code));
    if (!row || isStale(row, now)) out.push(code);
    if (out.length >= MAX_WANTED) break;
  }
  return out;
}
