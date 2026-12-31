// "Lookup then answer" for degree-advisor's question path.
//
// A requirement Penn describes only by an attribute ("any course with
// attribute EUNS") or a subject pattern lists no courses in the audit, so a
// model reading the DOCUMENT can only say "check Path@Penn". Here the model
// names the attribute or subject (its `lookup`), the server fetches the real
// course list from Penn Labs' public API, drops what the student cannot or
// should not take, and hands the model a short CANDIDATES block to answer
// from. The model never invents a code: it chooses among rows Penn returned.
//
// `catalog.ts` keeps its fetch helper private and never returns the raw
// search rows (it folds them into a snapshot), so this file has its own small
// GET with the same URLs, the same semester choice (`catalogSemesters`) and
// the same user agent. It never throws.
import { catalogSemesters, normalizeCourseCode } from "./degreePlanner/catalog.ts";
import { normalizeTakenCode } from "./degreeTaken.ts";
import type { DegreeLookup } from "./degreeAdvisor.ts";

const BASE = "https://penncoursereview.com/api/base";
const USER_AGENT = "LowHangingFruit/1 (student dashboard; contact in repo)";
const CACHE_TTL_MS = 6 * 60 * 60 * 1000;
const MAX_CACHE = 200;
export const LOOKUP_WALL_MS = 6000;
const PER_FETCH_MS = 4500;
export const MAX_CANDIDATES = 8;

export interface CandidateRow {
  code: string;
  title: string;
  credits: number;
  sections: number;
  quality: number;
  crosslistings: string[];
}

export interface Candidate {
  code: string;
  title: string;
  credits: number;
  sections: number;
}

export interface SuggestDeps {
  fetchImpl: typeof fetch;
  signal?: AbortSignal;
  /** Overall wall budget in ms (default 6000). */
  wallMs?: number;
}

const cache = new Map<string, { at: number; rows: unknown[] }>();

export function clearSuggestCache(): void {
  cache.clear();
}

/** "202730" -> "2027C" (Penn Labs' semester codes). */
export function semesterOfTerm(term: string): string | null {
  const m = /^(\d{4})(10|20|30)$/.exec(term);
  if (!m) return null;
  return `${m[1]}${m[2] === "10" ? "A" : m[2] === "20" ? "B" : "C"}`;
}

function asRecord(v: unknown): Record<string, unknown> | null {
  return v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : null;
}

function num(v: unknown): number | undefined {
  const n = typeof v === "number" ? v : typeof v === "string" ? Number(v) : NaN;
  return Number.isFinite(n) ? n : undefined;
}

/** One GET, cut off at `deadlineAt` or `PER_FETCH_MS`, whichever is first.
 *  Resolves to the rows of an array answer, else undefined. */
async function getRows(
  url: string,
  now: number,
  deadlineAt: number,
  deps: SuggestDeps,
): Promise<unknown[] | undefined> {
  const hit = cache.get(url);
  if (hit && now - hit.at < CACHE_TTL_MS && now >= hit.at) return hit.rows;
  const left = deadlineAt - Date.now();
  if (left <= 0 || deps.signal?.aborted) return undefined;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), Math.min(PER_FETCH_MS, left));
  const onAbort = () => controller.abort();
  deps.signal?.addEventListener("abort", onAbort, { once: true });
  const aborted = new Promise<undefined>((resolve) => {
    controller.signal.addEventListener("abort", () => resolve(undefined), { once: true });
  });
  try {
    const work = (async () => {
      const res = await deps.fetchImpl(url, {
        method: "GET",
        headers: { "User-Agent": USER_AGENT, Accept: "application/json" },
        signal: controller.signal,
      });
      if (!res.ok) {
        try { await res.body?.cancel(); } catch { /* ignore */ }
        return undefined;
      }
      const body = await res.json();
      if (!Array.isArray(body)) return undefined;
      cache.delete(url);
      cache.set(url, { at: now, rows: body });
      while (cache.size > MAX_CACHE) {
        const oldest = cache.keys().next().value;
        if (oldest === undefined) break;
        cache.delete(oldest);
      }
      return body as unknown[];
    })();
    work.catch(() => {});
    return await Promise.race([work, aborted]);
  } catch {
    return undefined;
  } finally {
    clearTimeout(timer);
    deps.signal?.removeEventListener("abort", onAbort);
  }
}

/** Semesters to read: the asked term's when given, else this and the next
 *  fall/spring one (what `catalogSemesters` chooses, summer left out). */
export function lookupSemesters(lookup: DegreeLookup, now: Date): string[] {
  const asked = lookup.term ? semesterOfTerm(lookup.term) : null;
  if (asked) return [asked];
  return catalogSemesters(now).filter((s) => !s.endsWith("B"));
}

/** Rows Penn lists for the attributes and subjects, merged by course code
 *  across the semesters read (most sections kept). Never throws; [] on
 *  failure. */
export async function fetchCandidates(
  lookup: DegreeLookup,
  now: Date,
  deps: SuggestDeps,
): Promise<CandidateRow[]> {
  try {
    const deadlineAt = Date.now() + (deps.wallMs ?? LOOKUP_WALL_MS);
    const semesters = lookupSemesters(lookup, now);
    const subjects = new Set(lookup.subjects.map((s) => s.toUpperCase()));
    const jobs: Promise<unknown[]>[] = [];
    for (const sem of semesters) {
      for (const attr of lookup.attributes) {
        jobs.push(
          getRows(`${BASE}/${sem}/search/courses/?attributes=${encodeURIComponent(attr)}`, now.getTime(), deadlineAt, deps)
            .then((r) => r ?? []),
        );
      }
      if (subjects.size > 0) {
        jobs.push(
          getRows(`${BASE}/${sem}/courses/`, now.getTime(), deadlineAt, deps).then((r) =>
            (r ?? []).filter((row) => {
              const rec = asRecord(row);
              const code = rec ? normalizeCourseCode(rec.id ?? rec.code) : null;
              return code !== null && subjects.has(code.split(" ")[0]);
            })
          ),
        );
      }
    }
    const lists = await Promise.all(jobs);
    const byCode = new Map<string, CandidateRow>();
    for (const rows of lists) {
      for (const row of rows) {
        const r = asRecord(row);
        const code = r ? normalizeCourseCode(r.id ?? r.code) : null;
        if (!r || !code) continue;
        const sections = num(r.num_sections) ?? 0;
        const prev = byCode.get(code);
        if (prev && prev.sections >= sections) continue;
        const xs: string[] = [];
        if (Array.isArray(r.crosslistings)) {
          for (const x of r.crosslistings) {
            const xr = asRecord(x);
            const xc = normalizeCourseCode(xr ? xr.id ?? xr.code : x);
            if (xc && xc !== code) xs.push(xc);
          }
        }
        byCode.set(code, {
          code,
          title: typeof r.title === "string" ? r.title.trim() : "",
          credits: num(r.credits) ?? 0,
          sections,
          quality: num(r.course_quality) ?? 0,
          crosslistings: xs,
        });
      }
    }
    return [...byCode.values()];
  } catch {
    return [];
  }
}

const NOT_A_COURSE_TITLE =
  /\b(independent study|thesis|research|special topics?|internship|directed (study|reading)|reading and research|practicum|capstone project|senior project)\b/i;

function numberOf(code: string): number {
  return Number(code.split(" ")[1]);
}

/** Drops what a student should not be told to take and keeps the eight most
 *  widely offered. Deterministic: sections, then quality, then code. */
export function rankCandidates(
  rows: CandidateRow[],
  isTaken: (code: string) => boolean,
  takenCodes: Iterable<string>,
): Candidate[] {
  const highest = new Map<string, number>();
  for (const raw of takenCodes) {
    const c = normalizeTakenCode(raw);
    const m = /^([A-Z&]{2,5}) (\d{3,4})$/.exec(c);
    if (!m) continue;
    highest.set(m[1], Math.max(highest.get(m[1]) ?? 0, Number(m[2])));
  }
  const kept = rows.filter((row) => {
    const n = numberOf(row.code);
    if (!Number.isFinite(n) || n >= 5000) return false;
    if ([97, 98, 99].includes(n % 100)) return false;
    if (NOT_A_COURSE_TITLE.test(row.title)) return false;
    if (!(row.credits > 0)) return false;
    if (row.sections === 0) return false;
    if (isTaken(row.code) || row.crosslistings.some((x) => isTaken(x))) return false;
    const subject = row.code.split(" ")[0];
    if (n < 1000 && (highest.get(subject) ?? 0) > n) return false;
    return true;
  });
  kept.sort((a, b) =>
    b.sections - a.sections || b.quality - a.quality || a.code.localeCompare(b.code)
  );
  return kept.slice(0, MAX_CANDIDATES).map((r) => ({
    code: r.code,
    title: r.title,
    credits: r.credits,
    sections: r.sections,
  }));
}

export function candidatesBlock(cands: Candidate[]): string {
  const lines = cands.map((c) =>
    `${c.code} | ${c.title} | ${c.credits} cu | ${c.sections} section${c.sections === 1 ? "" : "s"}`
  );
  return `CANDIDATES (real Penn courses offered soon that the student has not taken; pick from these only):\n${lines.join("\n")}`;
}

/** The final message of the second model call. */
export function lookupFollowUp(cands: Candidate[]): string {
  return `${candidatesBlock(cands)}\n\nAnswer the student's question now in one or two short sentences, 40 words at most: name two or three of the CANDIDATES by code and title (the most widely offered first), say plainly that they "would count toward" the requirement (the CANDIDATES came from Penn's own list for exactly that attribute or subject, so do not hedge with "if they carry the attribute"), two CANDIDATES with the same title are one cross-listed course, so name only one of them, and prefer an introductory course over one that plainly needs an earlier course first (part II before part I, organic chemistry), set lookup to null, no actions unless the student asked you to add one (then add at most one, only from CANDIDATES or ADDABLE).`;
}

export const LOOKUP_FAILED_ANSWER = "I couldn't load Penn's course list for that just now. Try again in a minute.";
