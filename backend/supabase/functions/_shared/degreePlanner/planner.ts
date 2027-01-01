// The degree planner: pure, synchronous, deterministic. No I/O, no clock.
//
// Two stages.
//   1. Choose courses. Each open requirement ("slot") has a set of eligible
//      courses. One course may fill one slot in each degree (and a few
//      sanctioned pairs inside a degree), so the cheapest plan is a small
//      set-cover with sharing: greedy by units covered per credit, then a
//      prune and a swap pass to remove what greed over-bought.
//   2. Schedule them. Terms come after the current one; sequences (senior
//      project), prerequisites among planned courses and the capstone rule
//      are precedence constraints; loads cap each term. A list scheduler
//      places the courses, once per load scenario.
//
// The wrong shortcut would be one model call guessing both; see types.ts.

import type {
  AdvisorQuestion,
  Degree,
  DegreeCoverage,
  Approval,
  CatalogCourse,
  CatalogSnapshot,
  Eligibility,
  PlanRequest,
  PlanResult,
  PlannedCourseOut,
  PlannedTermOut,
  Scenario,
  Season,
  Slot,
  Unfilled,
} from "./types.ts";
import { pennPolicy, type Policy } from "./policy.ts";
import { buildSampleHints, gridShift, type GridSpot } from "./samplePlan.ts";

const EPS = 1e-9;
const HORIZON = 12;

/** Independent study, research, thesis, topics and the like: a course the
 *  planner should never invent for a requirement (Penn names it explicitly when
 *  it is one). Numbers ending 97-99 are Penn's own convention for them. */
const UNSUITABLE_TITLE = /independent study|indep study|thesis|directed (study|research|reading)|special topics|study abroad|internship|practicum/i;
/** A title that marks a later course of a language sequence. */
const LATER_LEVEL_TITLE = /\b(II|III|IV|intermediate|advanced)\b|elementary .* II/i;

function isUnsuitableCourse(c: CourseInfo): boolean {
  if (c.credits <= 0) return true;
  if (Number.isFinite(c.num) && c.num % 100 >= 97) return true;
  return UNSUITABLE_TITLE.test(c.title);
}

/** The same subject at an intro level (below 1000) the student is already
 *  past: a first physics course for someone who took the second-year one. */
function isBelowTaken(c: CourseInfo, takenMax: Map<string, number>): boolean {
  for (const a of c.aliases) {
    if (!(a.num < 1000)) continue;
    const top = takenMax.get(a.subject);
    if (top !== undefined && top > a.num) return true;
  }
  return false;
}

/** A trailing part marker: "Calculus, Part II" is part 2 of "calculus part".
 *  Only trailing, because "A" elsewhere in a title is an article. */
export function partOfTitle(title: string): { base: string; part: number } | null {
  let out = PARTS.get(title);
  if (out === undefined) PARTS.set(bounded(PARTS, title), out = readPart(title));
  return out;
}

// plan() runs many times per request over the same few thousand titles, so the
// two title readings are remembered; recomputing them made planning measurably
// slower.
const PARTS = new Map<string, { base: string; part: number } | null>();
const PLAIN = new Map<string, string>();
function bounded<V>(map: Map<string, V>, key: string): string {
  if (map.size >= 20_000) map.clear();
  return key;
}

function readPart(title: string): { base: string; part: number } | null {
  const m = /^(.*?)[\s,:-]+(IV|III|II|I|A|B|1|2)$/.exec(title.trim());
  if (!m) return null;
  const rank: Record<string, number> = { I: 1, II: 2, III: 3, IV: 4, A: 1, B: 2, "1": 1, "2": 2 };
  const base = plainTitle(m[1]);
  if (!base) return null;
  const kind = /^[0-9]$/.test(m[2]) ? "n" : /^[AB]$/.test(m[2]) ? "l" : "r";
  return { base: `${kind} ${base}`, part: rank[m[2]] };
}

function plainTitle(title: string): string {
  let out = PLAIN.get(title);
  if (out === undefined) {
    out = title.toLowerCase().replace(/&/g, " and ").replace(/[^a-z0-9]+/g, " ").trim();
    PLAIN.set(bounded(PLAIN, title), out);
  }
  return out;
}

/** Titles many departments reuse for unrelated courses. */
const GENERIC_TITLE = /independent|indep|thesis|research|seminar|topics|capstone|senior (design|project)|internship|practicum|directed|reading|study abroad/;

/**
 * "STAT 4760" and "MKTG 4760" with one title are one course even where Penn
 * Labs lists no cross-listing. The key needs BOTH the title and the number:
 * title alone would have merged PHYS 3359 and CIS 5200 ("Machine Learning"),
 * two different courses. These keys only forbid taking the second one; they do
 * not merge the courses, because a guess from titles must never widen which
 * requirement a course can fill.
 */
function twinKey(code: string, title: string): string | null {
  const id = `${code}|${title}`;
  let out = TWINS.get(id);
  if (out === undefined) TWINS.set(bounded(TWINS, id), out = readTwin(code, title));
  return out;
}

const TWINS = new Map<string, string | null>();
function readTwin(code: string, title: string): string | null {
  const t = plainTitle(title);
  const num = /^[A-Z&]+ (\d+[A-Z]?)$/.exec(code)?.[1];
  if (!t || !num || GENERIC_TITLE.test(t) || t === plainTitle(code)) return null;
  return `${t}|${num}`;
}

const LAB_MARKER = /\s*\b(?:with|without|w\/o|w\/)\s*(?:a\s+)?lab(?:oratory)?\b\.?/i;

/** Two versions of one course, which Penn gives credit for once: the
 *  undergraduate and graduate numbers (CIS 4500 and CIS 5500: same subject and
 *  title, same last three digits, one below 5000 and one not), and a lecture
 *  listed with and without its lab (PHYS 0140 and PHYS 0150). Each key ends in
 *  a side; only opposite sides clash (`clashKey`), so ABC 1400 and ABC 2400
 *  under one title stay two courses, and so do halves such as MEAM 2470/2480.
 *  Like the key above, this only forbids the second. */
function versionKeys(code: string, title: string): string[] {
  const m = /^([A-Z&]+) (\d)(\d{3})$/.exec(code);
  const bare = plainTitle(title.replace(LAB_MARKER, ""));
  if (!m || !bare || GENERIC_TITLE.test(bare)) return [];
  const lab = LAB_MARKER.exec(title)?.[0].trim().toLowerCase() ?? "";
  return [
    `level|${m[1]}|${bare}|${m[3]}|${Number(m[2]) >= 5 ? "hi" : "lo"}`,
    `lab|${m[1]}|${bare}|${!lab ? "plain" : /^(without|w\/o)/.test(lab) ? "without" : "with"}`,
  ];
}

const LAB_SIDES = ["plain", "with", "without"];

/** The keys a course clashes with: the other side of a version pair, else the
 *  same key. */
function clashKeys(k: string): string[] {
  const at = k.lastIndexOf("|") + 1;
  const head = k.slice(0, at), side = k.slice(at);
  if (side === "hi") return [`${head}lo`];
  if (side === "lo") return [`${head}hi`];
  return k.startsWith("lab|") ? LAB_SIDES.filter((x) => x !== side).map((x) => head + x) : [k];
}

/** Every key under which a second course is the same one again. */
function twinKeys(code: string, title: string): string[] {
  const id = `${code}|${title}`;
  let out = TWIN_KEYS.get(id);
  if (out === undefined) {
    const same = twinKey(code, title);
    TWIN_KEYS.set(bounded(TWIN_KEYS, id), out = [...(same ? [same] : []), ...versionKeys(code, title)]);
  }
  return out;
}
const TWIN_KEYS = new Map<string, string[]>();

// ---------------------------------------------------------------------------
// Codes and courses
// ---------------------------------------------------------------------------

export function normalizeCode(raw: string): string {
  const s = raw.toUpperCase().replace(/\s+/g, " ").trim();
  const m = /^([A-Z&]+) ?(\d{3,4}[A-Z]?)$/.exec(s);
  return m ? `${m[1]} ${m[2]}` : s;
}

interface Alias {
  code: string;
  subject: string;
  num: number;
}

function parseAlias(code: string): Alias {
  const m = /^([A-Z&]+) (\d+)/.exec(code);
  return { code, subject: m ? m[1] : code, num: m ? parseInt(m[2], 10) : NaN };
}

/** One course, with every code it is cross-listed under folded in. */
const NO_MEMBERS: Map<string, CatalogCourse> = new Map();

interface CourseInfo {
  key: string;
  code: string;
  title: string;
  credits: number;
  attrs: Set<string>;
  offered: { fall: boolean; spring: boolean; summer: boolean };
  prerequisites: string;
  aliases: Alias[];
  subject: string;
  num: number;
  /** Not in the catalogue; named by an explicit option only. */
  synthetic: boolean;
  /** Penn Labs `num_sections`, 0 when unknown. */
  sections: number;
  /** Penn Labs `course_quality`, 0 when unknown. */
  quality: number;
  /** The catalogue's entry for each code of the group that has one. */
  members: Map<string, CatalogCourse>;
  /** Title-and-number keys (`twinKey`). */
  twins: string[];
  /** `partOfTitle(title)`. */
  part: { base: string; part: number } | null;
  /** `drawback`, once asked. */
  odd?: number;
}

function summerOnly(c: CourseInfo): boolean {
  return c.offered.summer && !c.offered.fall && !c.offered.spring;
}

function noOfferingData(c: CourseInfo): boolean {
  return !c.offered.fall && !c.offered.spring && !c.offered.summer;
}

/** Union-find over cross-listings; the smallest code names the group. */
function buildCanon(catalog: CatalogSnapshot): (code: string) => string {
  const parent = new Map<string, string>();
  const find = (x: string): string => {
    let r = x;
    while (parent.has(r) && parent.get(r) !== r) r = parent.get(r)!;
    parent.set(x, r);
    return r;
  };
  const union = (a: string, b: string) => {
    const ra = find(a), rb = find(b);
    if (ra === rb) return;
    if (ra < rb) parent.set(rb, ra); else parent.set(ra, rb);
  };
  for (const raw of Object.keys(catalog.courses).sort()) {
    const code = normalizeCode(raw);
    if (!parent.has(code)) parent.set(code, code);
    for (const x of catalog.courses[raw].crosslistings ?? []) {
      const n = normalizeCode(x);
      if (!parent.has(n)) parent.set(n, n);
      union(code, n);
    }
  }
  return (code) => (parent.has(code) ? find(code) : code);
}

/**
 * The scheduled codes that are a course the student has already, or one that
 * comes earlier in the same list: by cross-listing or by title and number. The
 * engine asks this after its last detail fetch, when there may be no compute
 * budget left to plan again and dropping is the only safe answer.
 */
export function repeatedCodes(catalog: CatalogSnapshot, taken: string[], scheduled: string[]): string[] {
  const canon = buildCanon(catalog);
  const titleOf = new Map<string, string>();
  for (const [raw, c] of Object.entries(catalog.courses)) titleOf.set(normalizeCode(raw), c.title);
  const members = new Map<string, string[]>();
  for (const code of titleOf.keys()) {
    const k = canon(code);
    members.set(k, [...(members.get(k) ?? []), code]);
  }
  const keysOf = (code: string): string[] => {
    const group = canon(normalizeCode(code));
    const out = [group];
    for (const m of [normalizeCode(code), ...(members.get(group) ?? [])]) {
      out.push(...twinKeys(m, titleOf.get(m) ?? ""));
    }
    return out;
  };
  const used = new Set(taken.flatMap(keysOf).flatMap(clashKeys));
  const out: string[] = [];
  for (const code of scheduled) {
    const keys = keysOf(code);
    if (keys.some((k) => used.has(k))) out.push(code);
    else for (const k of keys.flatMap(clashKeys)) used.add(k);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Slots and eligibility
// ---------------------------------------------------------------------------

interface SlotInfo {
  idx: number;
  slot: Slot;
  need: number;
  /** Eligible course indexes, ascending by course code. */
  cands: number[];
  /** Courses left out for being below the student's level, when what remains
   *  cannot fill the slot. */
  behind?: number;
}

type Matcher = (c: CourseInfo) => boolean;

function patternRegex(pattern: string): RegExp {
  const norm = pattern.toUpperCase().replace(/\s+/g, " ").trim();
  const src = norm.split("@").map((p) => p.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join(".*");
  return new RegExp(`^${src}$`);
}

interface Env {
  canon: (code: string) => string;
  attrSets: Map<string, Set<string>>;
}

function compile(e: Eligibility, env: Env): Matcher {
  switch (e.kind) {
    case "courses": {
      const keys = new Set(e.codes.map((c) => env.canon(normalizeCode(c))));
      return (c) => keys.has(c.key);
    }
    case "pattern": {
      const re = patternRegex(e.pattern);
      return (c) => c.aliases.some((a) => re.test(a.code));
    }
    case "attribute": {
      const codes = e.codes.map((x) => x.toUpperCase());
      return (c) =>
        codes.some((k) => c.attrs.has(k) || env.attrSets.get(k)?.has(c.key) === true);
    }
    case "range": {
      const subj = e.subject.toUpperCase();
      return (c) => c.aliases.some((a) => a.subject === subj && a.num >= e.from && a.num <= e.to);
    }
    case "subject": {
      const subs = new Set(e.subjects.map((s) => s.toUpperCase()));
      return (c) => c.aliases.some((a) => subs.has(a.subject));
    }
    case "number": {
      const nums = new Set(e.numbers);
      return (c) => c.aliases.some((a) => nums.has(a.num));
    }
  }
}

/** 0 when matched by an explicit option, 1 by any other rule, -1 not eligible. */
type Kind = 0 | 1 | -1;

function buildMatcher(slot: Slot, env: Env, unrestricted: Set<string>): (c: CourseInfo) => Kind {
  const any = slot.anyOf.map((e) => ({ explicit: e.kind === "courses", fn: compile(e, env) }));
  const excl = slot.exclude.map((e) => compile(e, env));
  const k = slot.constraints ?? {};
  const used = new Set((k.usedSubjects ?? []).map((s) => s.toUpperCase()));
  const banned = new Set((k.excludeSubjects ?? []).map((s) => s.toUpperCase()));
  const minNumber = k.minNumber;
  // A CIS technical elective that Penn lists as "unrestricted" is as good as
  // one carrying the attribute, so it also counts when the slot is EUCU.
  const eucu = slot.group === "seas.techElective" &&
    slot.anyOf.some((e) => e.kind === "attribute" && e.codes.some((x) => x.toUpperCase() === "EUCU"));
  return (c) => {
    let best: Kind = -1;
    for (const m of any) {
      if (c.synthetic && !m.explicit) continue;
      if (m.fn(c)) {
        const kind: Kind = m.explicit ? 0 : 1;
        if (best < 0 || kind < best) best = kind;
      }
    }
    if (best < 0 && eucu && !c.synthetic && unrestricted.has(c.key)) best = 1;
    if (best < 0) return -1;
    // Numbers from 6000 up are graduate courses (FNCE 7210 is an MBA course
    // an attribute list happened to carry). Undergraduates take one only when
    // Penn names it for the requirement; no attribute, range, subject,
    // pattern, number rule or unrestricted list reaches it.
    if (best !== 0 && c.num >= 6000) return -1;
    if (!c.synthetic) for (const x of excl) if (x(c)) return -1;
    if (minNumber !== undefined && !(c.num >= minNumber)) return -1;
    if (used.has(c.subject)) return -1;
    if (banned.size && c.aliases.some((a) => banned.has(a.subject))) return -1;
    return best;
  };
}

// ---------------------------------------------------------------------------
// Choosing courses
// ---------------------------------------------------------------------------

interface Ctx {
  policy: Policy;
  slots: SlotInfo[];
  courses: CourseInfo[];
  /** per course: slot index -> kind */
  kindOf: Map<number, Kind>[];
  /** per course: eligible slot indexes, ascending */
  slotsOf: number[][];
  prefer: Set<string>;
  /** Canonical keys of the courses the student pinned to a term. */
  pinned: Set<string>;
  /** Courses only a side of a "choose 1" not taken names outright. */
  shadowed: Set<string>;
  /** Canonical keys of the courses the student has already taken. */
  taken: Set<string>;
  /** Canonical keys of the courses in Penn's plan of study for the student's
   *  programs; an ordering preference only. */
  grid: Set<string>;
  /** The course level (thousands digit) a student this far along tends to
   *  take: 1 + half the fall and spring terms lived through, clamped to 1..4. */
  targetLevel: number;
  /** per course: the other courses that are the same course under another
   *  subject (`twinKey`); only one of them may be planned. */
  rivals: Map<number, number[]>;
  /** Course units still needed for the degree's total; 0 when unknown. */
  toFloor: number;
}

interface Opts {
  /** false: a course may fill slots in one degree only (the "no overlap" run). */
  crossDegree: boolean;
  /** Within-degree pairs allowed beyond the policy, "i|j" with i < j. */
  extra: Set<string>;
}

const pairKey = (i: number, j: number) => (i < j ? `${i}|${j}` : `${j}|${i}`);

function unit(ctx: Ctx, ci: number, si: number): number {
  return ctx.slots[si].slot.unit === "courses" ? 1 : ctx.courses[ci].credits;
}

/** What each course fills, and the coverage that implies. */
class State {
  byCourse = new Map<number, number[]>();
  cov: number[] = [];
  subj: Set<string>[] = [];
  capUsed = new Map<string, number>();
  constructor(readonly ctx: Ctx, readonly opts: Opts) {
    this.rebuild();
  }
  clone(): State {
    const s = new State(this.ctx, this.opts);
    for (const [k, v] of this.byCourse) s.byCourse.set(k, v.slice());
    s.rebuild();
    return s;
  }
  rebuild() {
    const { ctx } = this;
    this.cov = ctx.slots.map(() => 0);
    this.subj = ctx.slots.map(() => new Set<string>());
    this.capUsed = new Map();
    for (const [ci, sl] of this.byCourse) {
      const c = ctx.courses[ci];
      for (const si of sl) {
        this.cov[si] += unit(ctx, ci, si);
        if (ctx.slots[si].slot.constraints?.distinctSubjects) this.subj[si].add(c.subject);
      }
      for (const key of countedKeys(ctx, sl)) {
        this.capUsed.set(key, (this.capUsed.get(key) ?? 0) + c.credits);
      }
    }
  }
  totalCredits(): number {
    let t = 0;
    for (const ci of this.byCourse.keys()) t += this.ctx.courses[ci].credits;
    return t;
  }
}

/** Keys of the capped within-degree pairs a course's slots form. */
function countedKeys(ctx: Ctx, sl: number[]): Set<string> {
  const out = new Set<string>();
  for (let i = 0; i < sl.length; i++) {
    for (let j = i + 1; j < sl.length; j++) {
      const a = ctx.slots[sl[i]].slot, b = ctx.slots[sl[j]].slot;
      if (a.degreeId !== b.degreeId) continue;
      const cap = ctx.policy.withinDegreeCap(a, b);
      if (cap) out.add(`${a.degreeId}|${cap.key}`);
    }
  }
  return out;
}

interface Selection {
  added: number[];
  gain: number;
  explicit: boolean;
}

/** Which open slots would this course fill, given what it already fills?
 *  Forced slots first, then by units covered. Pure: changes nothing. */
function selectSlots(st: State, ci: number, forced: number[], allowCovered = false): Selection {
  const { ctx, opts } = st;
  const course = ctx.courses[ci];
  if (!st.byCourse.has(ci) && ctx.rivals.get(ci)?.some((other) => st.byCourse.has(other))) {
    return { added: [], gain: 0, explicit: false };
  }
  const picked = (st.byCourse.get(ci) ?? []).slice();
  const counted = countedKeys(ctx, picked);
  const capAdd = new Map<string, number>();
  const added: number[] = [];
  let gain = 0;
  let explicit = false;

  const tryAdd = (si: number): boolean => {
    const s = ctx.slots[si];
    const rem = s.need - st.cov[si];
    if ((rem <= EPS && !allowCovered) || picked.includes(si)) return false;
    if (s.slot.constraints?.distinctSubjects && st.subj[si].has(course.subject)) return false;
    let newKeys: Set<string> | null = null;
    for (const t of picked) {
      const a = s.slot, b = ctx.slots[t].slot;
      if (a.degreeId !== b.degreeId) {
        if (!opts.crossDegree) return false;
        continue;
      }
      if (!(ctx.policy.withinDegree(a, b) || opts.extra.has(pairKey(si, t)))) return false;
      const cap = ctx.policy.withinDegreeCap(a, b);
      if (cap) {
        const key = `${a.degreeId}|${cap.key}`;
        if (!counted.has(key) && !newKeys?.has(key)) {
          const used = (st.capUsed.get(key) ?? 0) + (capAdd.get(key) ?? 0);
          if (used + course.credits > cap.cu + EPS) return false;
          (newKeys ??= new Set()).add(key);
        }
      }
    }
    for (const k of newKeys ?? []) {
      counted.add(k);
      capAdd.set(k, (capAdd.get(k) ?? 0) + course.credits);
    }
    picked.push(si);
    added.push(si);
    gain += Math.min(unit(ctx, ci, si), Math.max(rem, 0));
    if (ctx.kindOf[ci].get(si) === 0) explicit = true;
    return true;
  };

  for (const f of forced) tryAdd(f);
  const rest = ctx.slotsOf[ci]
    .filter((si) => !forced.includes(si))
    .map((si) => ({ si, g: Math.min(unit(ctx, ci, si), ctx.slots[si].need - st.cov[si]) }))
    .filter((x) => allowCovered || x.g > EPS)
    // Equal gain: the slot with fewer eligible courses first, so a course
    // that could fill a scarce slot (networking) is not spent on a roomy one
    // (any CIS elective).
    .sort((a, b) => b.g - a.g || ctx.slots[a.si].cands.length - ctx.slots[b.si].cands.length || a.si - b.si);
  for (const r of rest) tryAdd(r.si);
  return { added, gain, explicit };
}

function applySelection(st: State, ci: number, sel: Selection) {
  const cur = st.byCourse.get(ci) ?? [];
  st.byCourse.set(ci, [...cur, ...sel.added].sort((a, b) => a - b));
  st.rebuild();
}

interface Cand {
  ci: number;
  sel: Selection;
  ratio: number;
}

/** Penn Labs' own measure of whether a course is really on offer: how many
 *  sections it has. Credits are floored here so a half-unit course does not
 *  beat a full one merely by being cheap for a "N courses" requirement. */
const RATIO_CREDIT_FLOOR = 1;

/** The order between two courses that are otherwise equal: Penn's plan of
 *  study, then more sections (a course students can get into), then the level
 *  a student this far along takes, then offered in both terms, then higher
 *  course quality, then the code, so one input always makes one plan. Negative
 *  when a is the better. The old "lowest number wins" is gone on purpose: it
 *  put 0-level courses ahead of the ones a junior needs. */
function compareCourses(ctx: Ctx, ca: CourseInfo, cb: CourseInfo): number {
  const ga = ctx.grid.has(ca.key), gb = ctx.grid.has(cb.key);
  if (ga !== gb) return ga ? -1 : 1;
  if (ca.sections !== cb.sections) return cb.sections - ca.sections;
  const la = levelDistance(ctx, ca), lb = levelDistance(ctx, cb);
  if (la !== lb) return la - lb;
  const ba = ca.offered.fall && ca.offered.spring, bb = cb.offered.fall && cb.offered.spring;
  if (ba !== bb) return ba ? -1 : 1;
  if (ca.quality !== cb.quality) return cb.quality - ca.quality;
  return ca.code < cb.code ? -1 : ca.code > cb.code ? 1 : 0;
}

function levelDistance(ctx: Ctx, c: CourseInfo): number {
  return Number.isNaN(c.num) ? 0 : Math.abs(Math.floor(c.num / 1000) - ctx.targetLevel);
}

/** Is a better than b? Ratio first, then prefer, explicit, `compareCourses`. */
function better(ctx: Ctx, a: Cand, b: Cand): boolean {
  if (Math.abs(a.ratio - b.ratio) > 1e-9) return a.ratio > b.ratio;
  const ca = ctx.courses[a.ci], cb = ctx.courses[b.ci];
  const pa = ctx.prefer.has(ca.key), pb = ctx.prefer.has(cb.key);
  if (pa !== pb) return pa;
  // A course in none of Penn's three semesters is not one to plan on while an
  // offered one does the same job, even if the rule names it.
  // Then a summer-only course, then an odd one (a thesis, a graduate number).
  const xa = ctx.shadowed.has(ca.key), xb = ctx.shadowed.has(cb.key);
  if (xa !== xb) return xb;
  const ua = drawback(ca), ub = drawback(cb);
  if (ua !== ub) return ua < ub;
  if (a.sel.explicit !== b.sel.explicit) return a.sel.explicit;
  const both = ca.offered.fall && ca.offered.spring && cb.offered.fall && cb.offered.spring;
  // Only between two courses offered either semester: the name must never
  // cost the student a term.
  if (both) {
    const ta = titled(ctx, a), tb = titled(ctx, b);
    if (ta !== tb) return ta;
  }
  return compareCourses(ctx, ca, cb) < 0;
}

/** A lab on its own: half a unit or less, and called one. */
const isLoneLab = (c: CourseInfo) => c.credits <= 0.5 && /\blab(oratory)?\b/i.test(c.title);

/** How unlikely an advisor is to suggest a course while another does the same
 *  job, whether or not the rule names it. Lower is better. */
function drawback(c: CourseInfo): number {
  // Compared very many times per request; kept on the course.
  return c.odd ??= (noOfferingData(c) ? 100 : 0) + (summerOnly(c) ? 10 : 0) +
    (/\bthesis\b/i.test(c.title) ? 1 : 0) + (c.num >= 6000 ? 1 : 0) + (isLoneLab(c) ? 1 : 0);
}

/** Whether the course carries the very name of a requirement it would fill
 *  ("General Chemistry I" for a rule that lists it beside a biology course). */
function titled(ctx: Ctx, a: Cand): boolean {
  const t = plainTitle(ctx.courses[a.ci].title);
  return t !== "" && a.sel.added.some((si) => plainTitle(ctx.slots[si].slot.label) === t);
}

/** A science course below one the student has taken far past: placement
 *  credit usually covers it. */
function pastPlacement(c: CourseInfo, taken: Iterable<string>): boolean {
  if (!SCIENCE_SUBJECTS.has(c.subject) || !(c.num < 2000)) return false;
  for (const k of taken) {
    const x = parseAlias(k);
    if (x.subject === c.subject && x.num >= c.num + 1000) return true;
  }
  return false;
}

function solve(ctx: Ctx, opts: Opts): State {
  const st = new State(ctx, opts);

  // (a) A slot with one eligible course gets it.
  for (const s of ctx.slots) {
    if (s.cands.length !== 1) continue;
    const sel = selectSlots(st, s.cands[0], [s.idx]);
    if (sel.added.includes(s.idx)) applySelection(st, s.cands[0], sel);
  }

  // (b) Greedy: most units newly covered per credit. Lazy: a course's gain
  // only ever falls as slots fill, so a cached ratio is an upper bound and a
  // course is re-evaluated only when it reaches the top of the list.
  const cache: (Cand | null)[] = ctx.courses.map(() => null);
  const fresh: boolean[] = ctx.courses.map(() => false);
  const evaluate = (ci: number) => {
    const sel = selectSlots(st, ci, []);
    fresh[ci] = true;
    cache[ci] = sel.gain <= EPS ? null
      : { ci, sel, ratio: sel.gain / Math.max(ctx.courses[ci].credits, RATIO_CREDIT_FLOOR) };
  };
  for (let ci = 0; ci < ctx.courses.length; ci++) {
    if (ctx.slotsOf[ci].length && !st.byCourse.has(ci)) evaluate(ci);
  }
  // A max-heap on `better` with lazy deletion replaces a scan of every course
  // per step (that scan was the request's whole CPU bill): an entry is stale
  // when the cache no longer holds it.
  const heap: Cand[] = [];
  const up = (i: number) => {
    const x = heap[i];
    while (i > 0) {
      const p = (i - 1) >> 1;
      if (!better(ctx, x, heap[p])) break;
      heap[i] = heap[p];
      i = p;
    }
    heap[i] = x;
  };
  const down = (i: number) => {
    const x = heap[i];
    const n = heap.length;
    for (;;) {
      let c = 2 * i + 1;
      if (c >= n) break;
      if (c + 1 < n && better(ctx, heap[c + 1], heap[c])) c++;
      if (!better(ctx, heap[c], x)) break;
      heap[i] = heap[c];
      i = c;
    }
    heap[i] = x;
  };
  const push = (c: Cand) => { heap.push(c); up(heap.length - 1); };
  const pop = () => {
    const top = heap[0];
    const last = heap.pop()!;
    if (heap.length) { heap[0] = last; down(0); }
    return top;
  };
  for (const c of cache) if (c) push(c);
  for (let guard = 0; guard < 2000; guard++) {
    let pick: Cand | null = null;
    while (heap.length) {
      const top = heap[0];
      if (cache[top.ci] !== top) { pop(); continue; }
      if (fresh[top.ci]) { pick = top; break; }
      pop();
      evaluate(top.ci);
      const c = cache[top.ci];
      if (c) push(c);
    }
    if (!pick) break;
    pop();
    applySelection(st, pick.ci, pick.sel);
    cache[pick.ci] = null;
    fresh.fill(false);
  }

  // (c) and (d): drop what is no longer needed, then try cheaper swaps.
  settle(st);
  for (let round = 0; round < 60; round++) {
    if (!swapOnce(st)) break;
    settle(st);
  }
  pairSequences(st);
  unshareNamed(st);
  return st;
}

/** A rule such as "CIS 1100 or CIS Elective" names a course and also accepts a
 *  whole subject, and sharing lets an upper-level elective fill it and one more
 *  rule. While the degree still needs course units anyway, that saves nothing:
 *  give the rule its named course, which is the one a student is meant to take.
 *  The wrong fix is forbidding the sharing, which is right once the degree's
 *  total is met. */
function unshareNamed(st: State) {
  const { ctx } = st;
  let spare = ctx.toFloor - st.totalCredits();
  if (spare <= EPS) return;
  for (const s of ctx.slots) {
    const any = s.slot.anyOf;
    if (!any.some((e) => e.kind === "courses") || !any.some((e) => e.kind !== "courses")) continue;
    const holder = [...st.byCourse].find(([ci, sl]) => sl.length > 1 && sl.includes(s.idx) && ctx.kindOf[ci].get(s.idx) !== 0);
    if (!holder) continue;
    const named = s.cands.filter((ci) =>
      ctx.kindOf[ci].get(s.idx) === 0 && !st.byCourse.has(ci) && !noOfferingData(ctx.courses[ci]) &&
      ctx.courses[ci].credits <= spare + EPS && unit(ctx, ci, s.idx) >= s.need - EPS
    ).sort((a, b) => optionRank(ctx, s.idx, a) - optionRank(ctx, s.idx, b))[0];
    if (named === undefined) continue;
    const [from, filled] = holder;
    st.byCourse.set(from, filled.filter((x) => x !== s.idx));
    st.rebuild();
    const sel = selectSlots(st, named, [s.idx]);
    if (!sel.added.includes(s.idx)) {
      st.byCourse.set(from, filled);
      st.rebuild();
      continue;
    }
    applySelection(st, named, { ...sel, added: [s.idx] });
    spare -= ctx.courses[named].credits;
  }
}

/** Where a course sits in a slot's own (Penn's) explicit option order; a
 *  course that is no explicit option sorts after all of them, by index. */
function optionRank(ctx: Ctx, si: number, ci: number): number {
  const c = ctx.courses[ci];
  let r = 0;
  for (const e of ctx.slots[si].slot.anyOf) {
    if (e.kind !== "courses") continue;
    for (const raw of e.codes) {
      const k = normalizeCode(raw);
      if (c.key === k || c.aliases.some((a) => a.code === k)) return r;
      r++;
    }
  }
  return 1e6 + ci;
}

/**
 * The two halves of a senior project are chosen slot by slot, so nothing made
 * them a matching pair: a real plan came back with CIS 4100 (thesis) for
 * "Senior Project #1" and CIS 4010 for "#2". After the greedy choice, for each
 * linked pair of slots (the same link the scheduler uses) whose courses are
 * not `isSequencePair`, look for a matching pair among the two slots' options,
 * the first in the #1 slot's own option order, and move just those two slots
 * onto it. A half the student already took counts too: if only #2 is open,
 * #2 becomes a course that pairs with a taken one. When no matching pair
 * exists the choice is left as it was (plan() adds a note). The wrong fix is
 * weighting pairs inside the greedy ratio, which would bend every other
 * requirement's choice for a naming rule that touches two slots.
 */
function pairSequences(st: State) {
  const { ctx } = st;
  const seq = ctx.policy.sequences;
  const coverers = (si: number) => [...st.byCourse.entries()].filter(([, sl]) => sl.includes(si)).map(([ci]) => ci).sort((a, b) => a - b);
  const detach = (ci: number, si: number) => {
    const rest = st.byCourse.get(ci)!.filter((x) => x !== si);
    if (rest.length) st.byCourse.set(ci, rest);
    else st.byCourse.delete(ci);
    st.rebuild();
  };
  const attach = (ci: number, si: number): boolean => {
    const sel = selectSlots(st, ci, [si]);
    if (!sel.added.includes(si)) return false;
    applySelection(st, ci, { ...sel, added: [si] });
    return true;
  };
  const ranked = (si: number) => ctx.slots[si].cands.slice().sort((a, b) => optionRank(ctx, si, a) - optionRank(ctx, si, b) || a - b);
  const attempt = (moves: [number, number][], drop: [number, number][]): boolean => {
    const snapshot = new Map([...st.byCourse].map(([k, v]) => [k, v.slice()] as [number, number[]]));
    for (const [ci, si] of drop) detach(ci, si);
    let ok = true;
    for (const [ci, si] of moves) if (!attach(ci, si)) { ok = false; break; }
    if (!ok) { st.byCourse = snapshot; st.rebuild(); }
    return ok;
  };
  const takenCodes = [...ctx.taken];
  for (const A of ctx.slots) {
    for (const B of ctx.slots) {
      if (!seq.immediatelyBefore(A.slot, B.slot)) continue;
      const xs = coverers(A.idx), ys = coverers(B.idx);
      if (xs.length !== 1 || ys.length !== 1) continue;
      const [X, Y] = [xs[0], ys[0]];
      if (seq.isSequencePair(ctx.courses[X].code, ctx.courses[Y].code)) continue;
      let done = false;
      for (const x of ranked(A.idx)) {
        for (const y of ranked(B.idx)) {
          if (x === y || !seq.isSequencePair(ctx.courses[x].code, ctx.courses[y].code)) continue;
          if (attempt([[x, A.idx], [y, B.idx]], [[X, A.idx], [Y, B.idx]])) { done = true; break; }
        }
        if (done) break;
      }
    }
  }
  // Only the second half is open: the first is already on the audit.
  for (const B of ctx.slots) {
    if (!seq.isSecondHalf(B.slot)) continue;
    if (ctx.slots.some((A) => seq.immediatelyBefore(A.slot, B.slot))) continue;
    const ys = coverers(B.idx);
    if (ys.length !== 1) continue;
    const Y = ys[0];
    if (takenCodes.some((t) => seq.isSequencePair(t, ctx.courses[Y].code))) continue;
    for (const y of ranked(B.idx)) {
      if (y === Y || !takenCodes.some((t) => seq.isSequencePair(t, ctx.courses[y].code))) continue;
      if (attempt([[y, B.idx]], [[Y, B.idx]])) break;
    }
  }
}

/** Greed fixes a course's slots when it is picked, so a course picked late
 *  never learns it could also have covered a slot an earlier pick filled.
 *  Let every chosen course join every slot it legally can, drop the courses
 *  that makes redundant, then take the surplus assignments back off so a
 *  slot lists only what it needs. */
function settle(st: State) {
  const { ctx } = st;
  const byCode = (a: number, b: number) => (ctx.courses[a].code < ctx.courses[b].code ? -1 : 1);
  for (const ci of [...st.byCourse.keys()].sort(byCode)) {
    const sel = selectSlots(st, ci, [], true);
    if (sel.added.length) applySelection(st, ci, sel);
  }
  prune(st);
  const order = [...st.byCourse.keys()].sort((a, b) =>
    st.byCourse.get(b)!.length - st.byCourse.get(a)!.length || byCode(a, b)
  );
  for (const ci of order) {
    for (const si of st.byCourse.get(ci)!.slice().reverse()) {
      const sl = st.byCourse.get(ci)!;
      if (sl.length <= 1) break;
      if (st.cov[si] - unit(ctx, ci, si) >= ctx.slots[si].need - EPS) {
        st.byCourse.set(ci, sl.filter((x) => x !== si));
        st.rebuild();
      }
    }
  }
}

/** Remove any course whose slots stay as covered without it. */
function prune(st: State) {
  const { ctx } = st;
  for (let changed = true; changed;) {
    changed = false;
    const order = [...st.byCourse.keys()].sort((a, b) =>
      ctx.courses[b].credits - ctx.courses[a].credits || (ctx.courses[a].code < ctx.courses[b].code ? -1 : 1)
    );
    for (const ci of order) {
      const sl = st.byCourse.get(ci)!;
      const ok = sl.every((si) => {
        const need = ctx.slots[si].need;
        return Math.min(need, st.cov[si] - unit(ctx, ci, si)) >= Math.min(need, st.cov[si]) - EPS;
      });
      if (ok) {
        st.byCourse.delete(ci);
        st.rebuild();
        changed = true;
      }
    }
  }
}

function slotsCanShare(st: State, sl: number[]): boolean {
  const { ctx, opts } = st;
  for (let i = 0; i < sl.length; i++) {
    for (let j = i + 1; j < sl.length; j++) {
      const a = ctx.slots[sl[i]].slot, b = ctx.slots[sl[j]].slot;
      if (a.degreeId !== b.degreeId) {
        if (!opts.crossDegree) return false;
      } else if (!(ctx.policy.withinDegree(a, b) || opts.extra.has(pairKey(sl[i], sl[j])))) {
        return false;
      }
    }
  }
  return true;
}

/** The same order as the greedy step for two replacements of equal total. */
function swapTieBreak(ctx: Ctx, a: number, explicitA: boolean, b: number, explicitB: boolean): number {
  const ca = ctx.courses[a], cb = ctx.courses[b];
  const pa = ctx.prefer.has(ca.key), pb = ctx.prefer.has(cb.key);
  if (pa !== pb) return pa ? -1 : 1;
  if (explicitA !== explicitB) return explicitA ? -1 : 1;
  return compareCourses(ctx, ca, cb);
}

/** Try to replace one chosen course, or two single-slot ones, with a single
 *  cheaper course. Applies the best improvement found; false when none. */
function swapOnce(st: State): boolean {
  const { ctx } = st;
  const chosen = [...st.byCourse.keys()].sort((a, b) => (ctx.courses[a].code < ctx.courses[b].code ? -1 : 1));
  const groups: number[][] = chosen.map((c) => [c]);
  const singles = chosen.filter((c) => st.byCourse.get(c)!.length === 1);
  for (let i = 0; i < singles.length; i++) {
    for (let j = i + 1; j < singles.length; j++) groups.push([singles[i], singles[j]]);
  }
  const base = st.totalCredits();
  for (const R of groups) {
    const removed = R.reduce((t, c) => t + ctx.courses[c].credits, 0);
    const t0 = st.clone();
    for (const r of R) t0.byCourse.delete(r);
    t0.rebuild();
    const lost: number[] = [];
    for (const r of R) {
      for (const si of st.byCourse.get(r)!) {
        const need = ctx.slots[si].need;
        if (Math.min(need, t0.cov[si]) < Math.min(need, st.cov[si]) - EPS && !lost.includes(si)) lost.push(si);
      }
    }
    lost.sort((a, b) => a - b);
    if (!lost.length) {
      st.byCourse = t0.byCourse;
      st.rebuild();
      return true;
    }
    // One course must fill every lost slot, so the slots must be able to
    // share a course at all; checking once per group saves a scan of the
    // catalogue for each hopeless pair.
    if (!slotsCanShare(st, lost)) continue;
    // Cheap rejections first; only the best survivor is built for real.
    let bestTrial: { d: number; sel: Selection; total: number; code: string } | null = null;
    for (const d of ctx.slots[lost[0]].cands) {
      const dc = ctx.courses[d];
      if (t0.byCourse.has(d) || R.includes(d)) continue;
      if (dc.credits >= removed - EPS) continue;
      if (!lost.every((si) => ctx.kindOf[d].has(si))) continue;
      const sel = selectSlots(t0, d, lost);
      const fine = lost.every((si) => {
        if (!sel.added.includes(si)) return false;
        const need = ctx.slots[si].need;
        return Math.min(need, t0.cov[si] + unit(ctx, d, si)) >= Math.min(need, st.cov[si]) - EPS;
      });
      if (!fine) continue;
      const total = base - removed + dc.credits;
      if (total >= base - EPS) continue;
      const tieWins = bestTrial !== null && Math.abs(total - bestTrial.total) <= EPS &&
        swapTieBreak(ctx, d, sel.explicit, bestTrial.d, bestTrial.sel.explicit) < 0;
      if (!bestTrial || total < bestTrial.total - EPS || tieWins) {
        bestTrial = { d, sel, total, code: dc.code };
      }
    }
    if (bestTrial) {
      applySelection(t0, bestTrial.d, bestTrial.sel);
      st.byCourse = t0.byCourse;
      st.rebuild();
      return true;
    }
  }
  return false;
}

// ---------------------------------------------------------------------------
// Scheduling
// ---------------------------------------------------------------------------

interface Item {
  ci: number;
  course: CourseInfo;
  slots: number[];
}

interface Constraints {
  preds: Map<number, Set<number>>;
  /** first -> second, placed in fall then the following spring */
  next: Map<number, number>;
  linkedFrom: Map<number, number>;
  hasCapstoneRule: boolean;
  height: Map<number, number>;
  /** Courses that gate a fixed-season pair (everything before a senior project). */
  urgent: Set<number>;
  /** Orders read off numbers and titles, not named by the audit, a pack or
   *  the policy: kept only where they cost no time. */
  soft: boolean;
  /** "before>after" for the prerequisites a course's own text names. */
  stated: Set<string>;
}

function nextTerm(t: string): string {
  const y = parseInt(t.slice(0, 4), 10);
  const s = t.slice(4);
  if (s === "10") return `${y}20`;
  if (s === "20") return `${y}30`;
  return `${y + 1}10`;
}

function seasonOf(t: string): Season {
  const s = t.slice(4);
  return s === "10" ? "spring" : s === "20" ? "summer" : "fall";
}

export function termLabel(t: string): string {
  return `${seasonOf(t)} ${t.slice(0, 4)}`;
}

function escapeRe(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/** Subjects whose 0100 to 0999 numbers are a language sequence. */
const LANGUAGE_SUBJECTS = new Set(
  ("AMHR ARAB ARMN BENG CHIN DTCH FILP FREN GREK GRMN GUJR HEBR HIND HUNG IGBO INDO IRIS ITAL JPAN KORN LATN MALG " +
    "MLYM MRTI PERS PLSH PORT PRTG PUNJ QUEC RUSS SKRT SPAN SWAH SWED TAML TELU THAI TIGR TURK UKRN URDU VIET YDSH YORB ZULU")
    .split(" "),
);

/** Where a student past a course often holds placement credit for it. */
const SCIENCE_SUBJECTS = new Set(["MATH", "PHYS", "CHEM"]);

const levelOf = (c: CourseInfo) => (Number.isNaN(c.num) ? 0 : Math.floor(c.num / 1000));

/** A title without its part marker, kept: the ordering passes ask it for
 *  every pair of courses, many times. */
const stems = new WeakMap<CourseInfo, string>();
function stemOf(c: CourseInfo): string {
  let s = stems.get(c);
  if (s === undefined) stems.set(c, s = plainTitle(c.title.replace(/\b(I|II|III|IV)\b/g, "")));
  return s;
}

/** Whether `a` should come before `b` where Penn gives no prerequisite text,
 *  and not in the same term: a language sequence, two numbers one or ten apart
 *  under one title (MATH 3600 and 3610), 1100 before 1200, and the pairs named
 *  in the policy. */
function comesBefore(a: CourseInfo, b: CourseInfo, known: [string, string][]): boolean {
  if (known.some(([x, y]) => a.aliases.some((i) => i.code === x) && b.aliases.some((i) => i.code === y))) return true;
  if (a.subject !== b.subject || !(a.num < b.num)) return false;
  if (LANGUAGE_SUBJECTS.has(a.subject) && b.num < 1000) return true;
  if ((b.num - a.num === 10 || b.num - a.num === 1) && stemOf(a) === stemOf(b)) return true;
  return a.num % 1000 === 100 && a.num >= 1000 && a.num < 2000 && b.num - a.num === 100;
}

/** `withSoft` adds the orders guessed from numbers and titles (language
 *  levels, a project in two numbers); the first build only notes that there
 *  are some. */
const fallThenSpring = (first: CourseInfo, second: CourseInfo) =>
  (noOfferingData(first) || first.offered.fall) && (noOfferingData(second) || second.offered.spring);

function buildConstraints(items: Item[], ctx: Ctx, withSoft = false): Constraints {
  const { policy } = ctx;
  const preds = new Map<number, Set<number>>();
  for (const it of items) preds.set(it.ci, new Set());
  const next = new Map<number, number>();
  const linkedFrom = new Map<number, number>();

  // [before, after] edges and [fall, spring] pairs that are only preferred,
  // added last.
  const softPreds: [number, number][] = [], softNext: [number, number][] = [];

  // Sequences: senior project #1 then #2. Held as a pair only where the
  // halves are offered in a fall and the spring after: two "Capstone" rules
  // are not a pair because they share a label, and a pair that cannot be
  // scheduled would leave both courses out.
  for (const a of items) {
    for (const b of items) {
      if (a.ci === b.ci || next.has(a.ci) || linkedFrom.has(b.ci)) continue;
      const hit = a.slots.some((sa) =>
        b.slots.some((sb) => policy.sequences.immediatelyBefore(ctx.slots[sa].slot, ctx.slots[sb].slot))
      );
      // A pair read off course numbers (no "#2" in the label) gives way to a
      // pin on either half.
      const guessed = () =>
        !b.slots.some((sb) => policy.sequences.isSecondHalf(ctx.slots[sb].slot)) &&
        (ctx.pinned.has(a.course.key) || ctx.pinned.has(b.course.key));
      if (hit && (!fallThenSpring(a.course, b.course) || guessed())) softPreds.push([a.ci, b.ci]);
      else if (hit) {
        next.set(a.ci, b.ci);
        linkedFrom.set(b.ci, a.ci);
      }
    }
  }

  // A design project or thesis taken as two numbers ten apart (MEAM 4450 and
  // 4460, BE 4970 and 4980) is one piece of work: fall, then spring.
  const project = (c: CourseInfo) => /thesis|design proj|senior (design|project)/i.test(c.title);
  for (const a of items) {
    for (const b of items) {
      const x = a.course, y = b.course;
      if (x.subject !== y.subject || y.num - x.num !== 10 || !project(x) || !project(y)) continue;
      if (next.has(a.ci) || linkedFrom.has(a.ci) || next.has(b.ci) || linkedFrom.has(b.ci)) continue;
      if (!fallThenSpring(x, y)) continue;
      softNext.push([a.ci, b.ci]);
    }
  }

  // Parts of one course: "Organic Chemistry I" before "II", never the same
  // term. Penn Labs' prerequisite text is usually empty, so without this both
  // halves landed side by side. Titles must be equal apart from the marker;
  // guessing wider (course numbers, "intermediate") would invent prerequisites.
  const parts = items.map((it) => partOfTitle(it.course.title));
  for (let i = 0; i < items.length; i++) {
    for (let j = 0; j < items.length; j++) {
      const a = parts[i], b = parts[j];
      if (i === j || !a || !b || a.base !== b.base || a.part >= b.part) continue;
      const first = items[i], later = items[j];
      if (next.get(first.ci) === later.ci || next.get(later.ci) === first.ci) continue;
      if (!first.course.aliases.some((x) => later.course.aliases.some((y) => x.subject === y.subject))) continue;
      preds.get(later.ci)!.add(first.ci);
    }
  }

  // Language levels run a hundred apart inside one track (0100, 0200, 0300;
  // Modern Greek 0180, 0280), and each one is needed for the next. A gap of
  // another size is a different track, not a level.
  for (const a of items) {
    for (const b of items) {
      const x = a.course, y = b.course, gap = y.num - x.num;
      if (x.subject !== y.subject || !LANGUAGE_SUBJECTS.has(x.subject)) continue;
      if (y.num < 1000 && gap > 0 && gap <= 300 && gap % 100 === 0) {
        softPreds.push([a.ci, b.ci]);
      }
    }
  }

  // Capstone rule.
  let hasCapstoneRule = false;
  const capItems = items.filter((it) => it.slots.some((s) => policy.capstoneRule.isCapstone(ctx.slots[s].slot)));
  for (const cap of capItems) {
    for (const it of items) {
      if (it.ci === cap.ci) continue;
      if (it.slots.some((s) => policy.capstoneRule.mustPrecedeCapstone(ctx.slots[s].slot))) {
        preds.get(cap.ci)!.add(it.ci);
        hasCapstoneRule = true;
      }
    }
  }

  // Prerequisites that name another planned course.
  const stated = new Set<string>();
  if (policy.sequences.prerequisiteOrdering) {
    for (const x of items) {
      const text = x.course.prerequisites.toUpperCase();
      if (!text) continue;
      for (const y of items) {
        if (y.ci === x.ci) continue;
        const re = new RegExp(
          `(^|[^A-Z0-9])(${y.course.aliases.map((a) => escapeRe(a.code).replace(" ", "\\s?")).join("|")})(?![0-9])`,
        );
        if (re.test(text)) {
          preds.get(x.ci)!.add(y.ci);
          stated.add(`${y.ci}>${x.ci}`);
        }
      }
    }
  }

  breakCycles(items, preds, next, ctx);
  for (const [b, a] of [...linkedFrom]) if (next.get(a) !== b) linkedFrom.delete(b);

  // A guess never overrules what the audit, a pack or a prerequisite says.
  const soft = softPreds.length + softNext.length > 0;
  if (withSoft) {
    const waitsOn = (x: number, on: number, seen = new Set<number>()): boolean => {
      if (x === on) return true;
      if (seen.has(x)) return false;
      seen.add(x);
      const before = [...preds.get(x)!, ...(linkedFrom.has(x) ? [linkedFrom.get(x)!] : [])];
      return before.some((p) => waitsOn(p, on, seen));
    };
    for (const [a, b] of softNext) {
      if (next.has(a) || linkedFrom.has(a) || next.has(b) || linkedFrom.has(b) || waitsOn(a, b)) continue;
      next.set(a, b);
      linkedFrom.set(b, a);
    }
    for (const [a, b] of softPreds) if (!waitsOn(a, b)) preds.get(b)!.add(a);
  }

  // Height: the longest chain that depends on a course.
  const succs = new Map<number, number[]>();
  for (const it of items) succs.set(it.ci, []);
  for (const [x, ps] of preds) for (const p of ps) succs.get(p)!.push(x);
  for (const [a, b] of next) succs.get(a)!.push(b);
  const height = new Map<number, number>();
  const h = (x: number): number => {
    const known = height.get(x);
    if (known !== undefined) return known;
    height.set(x, 0);
    let m = 0;
    for (const s of succs.get(x)!) m = Math.max(m, 1 + h(s));
    height.set(x, m);
    return m;
  };
  for (const it of items) h(it.ci);
  const urgent = new Set<number>();
  const mark = (x: number) => {
    for (const p of preds.get(x)!) if (!urgent.has(p)) { urgent.add(p); mark(p); }
  };
  for (const a of next.keys()) mark(a);
  return { preds, next, linkedFrom, hasCapstoneRule, height, urgent, soft, stated };
}

/** "A mentions B and B mentions A" (an "or" in prerequisite text) is not an
 *  order. Drop edges until the graph can be sorted, smallest code first. */
function breakCycles(items: Item[], preds: Map<number, Set<number>>, next: Map<number, number>, ctx: Ctx) {
  const all = (x: number): number[] => {
    const out = [...preds.get(x)!];
    for (const [a, b] of next) if (b === x) out.push(a);
    return out;
  };
  // A fall-then-spring pair whose first half needs its second is not a pair:
  // the prerequisite is what the catalogue states.
  for (const [a, b] of [...next]) {
    const seen = new Set<number>(), stack = [...preds.get(a)!];
    while (stack.length) {
      const x = stack.pop()!;
      if (x === b) { next.delete(a); break; }
      if (!seen.has(x)) { seen.add(x); stack.push(...preds.get(x)!); }
    }
  }
  for (let guard = 0; guard < items.length + 5; guard++) {
    const done = new Set<number>();
    for (let progress = true; progress;) {
      progress = false;
      for (const it of items) {
        if (!done.has(it.ci) && all(it.ci).every((p) => done.has(p))) {
          done.add(it.ci);
          progress = true;
        }
      }
    }
    const left = items.filter((it) => !done.has(it.ci));
    if (!left.length) return;
    left.sort((a, b) => (ctx.courses[a.ci].code < ctx.courses[b.ci].code ? -1 : 1));
    const target = left[0].ci;
    const ps = preds.get(target)!;
    let removedAny = false;
    for (const p of [...ps]) if (!done.has(p)) { ps.delete(p); removedAny = true; }
    if (!removedAny) {
      for (const [a, b] of [...next]) if (b === target) { next.delete(a); removedAny = true; }
    }
    if (!removedAny) return;
  }
}

interface Run {
  placed: Map<number, number>;
  unplaced: number[];
  finishIdx: number;
  /** Pinned courses (by course index) the schedule could not put where the
   *  student asked, with the reason in words. */
  pinMisses: Map<number, string>;
}

/** What a schedule may know beyond the scenario's own loads. The first two are
 *  HARD (the student's words); the rest are the plan-of-study preference and
 *  are offered only to the variants that may be thrown away. */
const SENIOR_LABEL = /senior (design|project|thesis|seminar|capstone)|capstone|design project i{1,2}\b/i;

/** Requirement names that mean breadth or free choice, not the major. */
const GENERAL_LABEL =
  /humanities|social science|societ|cultur|gen(eral)? ?ed|sector|exploration|technology in business|free elective|professional elective|engineering elective|natural science|science, or/i;

/** Titles ten numbers apart that are two offerings, not two halves. */
const NOT_A_HALF = /topic|seminar|stud(y|ies)|special|research|independent|thesis|project|workshop|elective/i;

interface SchedExtras {
  /** course index -> last term index the tidying may leave it in */
  due?: Map<number, number>;
  /** course index -> term index it must be placed in */
  pins?: Map<number, number>;
  /** term index -> most credit units, registered ones included */
  termMax?: Map<number, number>;
  /** course index -> where the grid first names it (orders the courses) */
  grid?: Map<number, GridSpot>;
  /** also steer a course toward the season the grid takes it in */
  seasons?: boolean;
  /** term index -> the grid's load for that term (fall/spring only) */
  softCap?: (number | null)[];
  /** course index -> earliest term index the grid suggests */
  floor?: Map<number, number>;
}

function runSchedule(
  items: Item[],
  cons: Constraints,
  terms: string[],
  params: { maxLoad: number; summer: boolean; summerLoad: number },
  policy: Policy,
  variant: 0 | 1,
  /** Credits already registered in each term (same index as `terms`). A
   *  term's load is registered plus planned, so these seed the load; a term
   *  already at or over its cap simply has no room (never negative). */
  seed: number[],
  extras: SchedExtras = {},
): Run {
  const byCi = new Map(items.map((i) => [i.ci, i]));
  const load = terms.map((_, i) => seed[i] ?? 0);
  const placed = new Map<number, number>();
  const failed = new Set<number>();

  const offeredIn = (it: Item, t: number) => noOfferingData(it.course) || it.course.offered[seasonOf(terms[t])];
  const room = (t: number, credits: number, soft = true): boolean => {
    const hard = extras.termMax?.get(t);
    if (seasonOf(terms[t]) === "summer") {
      // One summer's limit only: Engineering's handbook (Enrollment page,
      // read 2026-11-26) sets no cap across summers, so no running total.
      return params.summer && load[t] + credits <= Math.min(params.summerLoad, hard ?? Infinity) + EPS;
    }
    let limit = Math.min(params.maxLoad, hard ?? Infinity);
    // The grid's load for the term is only a preference: never below one
    // course's worth, and only for the variants that may be discarded.
    const shaped = soft ? extras.softCap?.[t] : null;
    if (shaped !== null && shaped !== undefined) limit = Math.min(limit, Math.max(shaped, 1));
    return load[t] + credits <= limit + EPS;
  };
  const put = (it: Item, t: number) => {
    placed.set(it.ci, t);
    load[t] += it.course.credits;
  };
  const predsOk = (ci: number, t: number, skip: number | undefined): boolean => {
    for (const p of cons.preds.get(ci)!) {
      if (p === skip) continue;
      const pt = placed.get(p);
      if (pt === undefined || pt >= t) return false;
    }
    return true;
  };
  const required = (ci: number): number[] => {
    const out = [...cons.preds.get(ci)!];
    const link = cons.next.get(ci);
    if (link !== undefined) for (const p of cons.preds.get(link)!) if (p !== ci) out.push(p);
    return out;
  };
  const priority = (a: Item, b: Item): number => {
    // Variant 1 puts what gates a fall-to-spring pair first: a fundamental
    // squeezed out of spring pushes the capstone a whole year.
    if (variant === 1) {
      const ua = cons.urgent.has(a.ci), ub = cons.urgent.has(b.ci);
      if (ua !== ub) return ua ? -1 : 1;
    }
    // With a plan of study, the course Penn's grid puts first goes first;
    // courses the grid does not name wait behind the ones it does.
    if (extras.grid) {
      const ga = extras.grid.get(a.ci)?.g, gb = extras.grid.get(b.ci)?.g;
      if (ga !== gb) {
        if (ga === undefined) return 1;
        if (gb === undefined) return -1;
        return ga - gb;
      }
    }
    const ha = cons.height.get(a.ci)!, hb = cons.height.get(b.ci)!;
    if (ha !== hb) return hb - ha;
    const sa = noOfferingData(a.course) ? 3 : Object.values(a.course.offered).filter(Boolean).length;
    const sb = noOfferingData(b.course) ? 3 : Object.values(b.course.offered).filter(Boolean).length;
    if (sa !== sb) return sa - sb;
    return a.course.code < b.course.code ? -1 : 1;
  };
  // A pinned course holds its credits in its term from the start, or a
  // higher-priority course would fill the term first. Pairs (a senior project)
  // are not pinned: their season rule is the rule.
  const reserved = new Map<number, number>();
  const pinMisses = new Map<number, string>();
  for (const [ci, t] of extras.pins ?? []) {
    const it = byCi.get(ci);
    if (!it) continue;
    if (cons.next.has(ci) || cons.linkedFrom.has(ci)) {
      pinMisses.set(ci, "it is tied to the senior project's fall and spring pair");
      continue;
    }
    if (room(t, it.course.credits, false)) {
      load[t] += it.course.credits;
      reserved.set(ci, t);
    }
  }
  const release = (ci: number) => {
    const t = reserved.get(ci);
    if (t === undefined) return;
    load[t] -= byCi.get(ci)!.course.credits;
    reserved.delete(ci);
  };
  const fail = (it: Item) => {
    release(it.ci);
    failed.add(it.ci);
    const link = cons.next.get(it.ci);
    if (link !== undefined) failed.add(link);
  };

  const remaining = new Set(items.filter((i) => !cons.linkedFrom.has(i.ci)).map((i) => i.ci));
  while (remaining.size) {
    // Anything waiting on a course that could not be placed cannot be placed.
    for (const ci of [...remaining]) {
      if (required(ci).some((p) => failed.has(p))) {
        fail(byCi.get(ci)!);
        remaining.delete(ci);
      }
    }
    const ready = [...remaining].map((ci) => byCi.get(ci)!)
      .filter((it) => required(it.ci).every((p) => placed.has(p)))
      .sort(priority);
    if (!ready.length) {
      for (const ci of remaining) fail(byCi.get(ci)!);
      break;
    }
    const it = ready[0];
    remaining.delete(it.ci);
    const link = cons.next.get(it.ci);
    const second = link !== undefined ? byCi.get(link)! : undefined;
    let done = false;
    const pinAt = extras.pins?.get(it.ci);
    if (pinAt !== undefined && !pinMisses.has(it.ci)) {
      release(it.ci);
      const why = !offeredIn(it, pinAt) ? "it is not offered then"
        : !predsOk(it.ci, pinAt, undefined)
        ? [...cons.preds.get(it.ci)!].some((p) => cons.stated.has(`${p}>${it.ci}`) && !(placed.get(p)! < pinAt))
          ? "its prerequisites would not be done by then"
          : "a course the plan takes before it would not be done by then"
        : !room(pinAt, it.course.credits, false) ? "that semester has no room for it"
        : null;
      if (why === null) {
        put(it, pinAt);
        done = true;
      } else pinMisses.set(it.ci, why);
    }
    const low = extras.floor?.get(it.ci) ?? 0;
    const wantSeason = !second && !done && extras.seasons ? extras.grid?.get(it.ci)?.season : undefined;
    if (wantSeason) {
      // The first term that fits, unless the grid's season for this course
      // comes up within the next two terms and fits too.
      const fits = (t: number) => offeredIn(it, t) && predsOk(it.ci, t, undefined) && room(t, it.course.credits);
      let at = -1;
      for (let t = low; t < terms.length; t++) if (fits(t)) { at = t; break; }
      if (at >= 0 && seasonOf(terms[at]) !== wantSeason && seasonOf(terms[at]) !== "summer") {
        for (let t = at + 1; t <= at + 2 && t < terms.length; t++) {
          if (seasonOf(terms[t]) === wantSeason && fits(t)) { at = t; break; }
        }
      }
      if (at >= 0) {
        put(it, at);
        done = true;
      }
    }
    for (let t = low; t < terms.length && !done; t++) {
      if (!offeredIn(it, t) || !predsOk(it.ci, t, undefined) || !room(t, it.course.credits)) continue;
      if (second) {
        if (seasonOf(terms[t]) !== "fall") continue;
        let t2 = t + 1;
        while (t2 < terms.length && seasonOf(terms[t2]) === "summer") t2++;
        if (t2 >= terms.length) continue;
        if (!offeredIn(second, t2) || !predsOk(second.ci, t2, it.ci) || !room(t2, second.course.credits)) continue;
        put(it, t);
        put(second, t2);
      } else {
        put(it, t);
      }
      done = true;
    }
    if (!done) fail(it);
  }

  // A term the student is already registered in is part of the plan's span:
  // with nothing left to place, the finish is the last registered term.
  let finishIdx = -1;
  for (const t of placed.values()) finishIdx = Math.max(finishIdx, t);
  seed.forEach((cu, i) => { if (cu > EPS) finishIdx = Math.max(finishIdx, i); });
  const unplaced = items.filter((i) => !placed.has(i.ci)).map((i) => i.ci);
  return { placed, unplaced, finishIdx, pinMisses };
}

/** Course units that make a full-time semester at Penn. */
const FULL_TIME_CU = 4;

/**
 * The ordering pass for a schedule Penn's plan of study has already shaped: move one course to another term,
 * or swap two, when that leaves strictly fewer courses out of order
 * (`comesBefore`, levels, and Penn's grid). Every move keeps the hard
 * order, the term's season, the load ceiling and the last term, so nothing
 * finishes later. Senior work, linked pairs and pinned courses stay put.
 */
function reorderOnGrid(
  run: Run,
  A: { items: Item[]; ctx: Ctx; cons: Constraints },
  terms: string[],
  params: { maxLoad: number; summer: boolean; summerLoad: number },
  seed: number[],
  extras: SchedExtras,
  grid: Map<number, GridSpot>,
  known: [string, string][],
  upTo: number,
) {
  const { items, cons, ctx } = A;
  const placed = run.placed;
  const fixed = (it: Item) =>
    cons.next.has(it.ci) || cons.linkedFrom.has(it.ci) || !!extras.pins?.has(it.ci) ||
    it.slots.some((s) => SENIOR_LABEL.test(ctx.slots[s].slot.label));
  const here = items.filter((it) => placed.has(it.ci));
  // [earlier, later, weight of the same term, weight of the wrong way round]
  const pairs: [number, number, number, number][] = [];
  for (const a of here) {
    for (const b of here) {
      if (a.ci === b.ci) continue;
      const kind = comesBefore(a.course, b.course, known)
        ? "strict"
        : a.course.subject === b.course.subject && levelOf(a.course) < levelOf(b.course) ? "level" : null;
      const ga = grid.get(a.ci)?.g, gb = grid.get(b.ci)?.g;
      const byGrid = ga !== undefined && gb !== undefined && ga < gb;
      if (!kind && !byGrid) continue;
      pairs.push([a.ci, b.ci, kind === "strict" ? 10 : kind === "level" ? 1 : 0, (kind === "strict" ? 20 : kind === "level" ? 3 : 0) + (byGrid ? 6 : 0)]);
    }
  }
  if (!pairs.length) return;
  const touching = new Map<number, [number, number, number, number][]>();
  for (const p of pairs) {
    for (const ci of [p[0], p[1]]) touching.set(ci, [...(touching.get(ci) ?? []), p]);
  }
  const cost = (p: [number, number, number, number]) => {
    const a = placed.get(p[0])!, b = placed.get(p[1])!;
    return a < b ? 0 : a === b ? p[2] : p[3];
  };
  const costOf = (cis: number[]) => {
    const seen = new Set<[number, number, number, number]>();
    for (const ci of cis) for (const p of touching.get(ci) ?? []) seen.add(p);
    let n = 0;
    for (const p of seen) n += cost(p);
    return n;
  };
  const load = terms.map((_, t) => seed[t] ?? 0);
  for (const it of here) load[placed.get(it.ci)!] += it.course.credits;
  const limit = (t: number) =>
    Math.min(seasonOf(terms[t]) === "summer" ? params.summerLoad : params.maxLoad, extras.termMax?.get(t) ?? Infinity);
  const after = new Map<number, number[]>();
  for (const it of here) {
    for (const p of cons.preds.get(it.ci) ?? []) after.set(p, [...(after.get(p) ?? []), it.ci]);
  }
  const allowed = (it: Item, t: number) => {
    if (t > (extras.due?.get(it.ci) ?? Infinity)) return false;
    if (!noOfferingData(it.course) && !it.course.offered[seasonOf(terms[t])]) return false;
    for (const p of cons.preds.get(it.ci) ?? []) if (!(placed.has(p) && placed.get(p)! < t)) return false;
    for (const q of after.get(it.ci) ?? []) if (!(placed.get(q)! > t)) return false;
    return true;
  };
  // Anything not pinned down may give up its place in a swap.
  const free = here.filter((it) => !fixed(it)).sort((a, b) => (a.course.code < b.course.code ? -1 : 1));
  const movable = free.filter((it) => touching.has(it.ci));
  const used = Math.max(run.finishIdx, 0);
  const last = Math.max(used, upTo);
  for (let pass = 0, changed = true; changed && pass < 6; pass++) {
    changed = false;
    for (const it of movable) {
      const c = it.course.credits;
      for (let t = 0; t <= last; t++) {
        const from = placed.get(it.ci)!;
        if (t === from || seasonOf(terms[t]) === "summer" && seasonOf(terms[from]) !== "summer") continue;
        const before = costOf([it.ci]);
        if (before === 0) break;
        // Terms that only hold electives are opened for a true sequence fault,
        // not to tidy levels.
        if (t > used && before < 10) continue;
        // A plain move into free room.
        if (load[t] + c <= limit(t) + EPS) {
          placed.set(it.ci, t);
          if (allowed(it, t) && costOf([it.ci]) < before) {
            load[from] -= c;
            load[t] += c;
            changed = true;
            continue;
          }
          placed.set(it.ci, from);
        }
        // Else a swap with one course of that term.
        for (const other of free) {
          if (other.ci === it.ci || placed.get(other.ci) !== t) continue;
          // An introductory course is never pushed back to make room for
          // something higher or from another subject.
          const [pushed, pulled] = t > from ? [it.course, other.course] : [other.course, it.course];
          if (levelOf(pushed) < levelOf(pulled)) continue;
          if (levelOf(pushed) < 2 && pushed.subject !== pulled.subject) continue;
          const o = other.course.credits;
          if (load[t] - o + c > limit(t) + EPS || load[from] - c + o > limit(from) + EPS) continue;
          const was = costOf([it.ci, other.ci]);
          placed.set(it.ci, t);
          placed.set(other.ci, from);
          if (allowed(it, t) && allowed(other, from) && costOf([it.ci, other.ci]) < was) {
            load[t] += c - o;
            load[from] += o - c;
            changed = true;
            break;
          }
          placed.set(it.ci, from);
          placed.set(other.ci, t);
        }
      }
    }
  }
  refinish(run, seed);
}

/**
 * Lay a finished schedule out again in the order a student would expect, inside
 * the same last term, so nothing finishes later: the same courses, the same
 * hard order, seasons and ceilings. Senior work is set down first, at the end;
 * then the terms are filled from the first one, writing seminars and courses
 * under 2000 ahead of the higher ones, no more than a few courses of one
 * subject or of the average load in a term while that still fits. If every
 * attempt leaves a course over, the schedule is left as it was.
 *
 * The wrong fix is ranking level inside the scheduler: that pushed graduation
 * back for one student in seven.
 */
/** For tests and the simulator: switch the tidying off, and count how often a
 *  step of it was thrown away. */
export const tidyControl = { off: false };
type TidyStep = "layout" | "defer";
export const tidyStats: { schedules: number; layout: number; defer: number; reasons: Record<string, number> } = {
  schedules: 0, layout: 0, defer: 0, reasons: {},
};

/** Every hard rule a schedule can break, as "what: how badly". The tidying
 *  passes move courses about; nothing they do is kept unless no entry here
 *  got worse. */
function tidyCheck(
  run: Run,
  A: { items: Item[]; ctx: Ctx; cons: Constraints },
  terms: string[],
  params: { maxLoad: number; summer: boolean; summerLoad: number },
  seed: number[],
  extras: SchedExtras,
  known: [string, string][],
  together: [string, string][],
  target: string | undefined,
  /** Courses an order still has to push back; other foundation courses do not
   *  move later. */
  movable: Set<number>,
): () => Map<string, number> {
  const { items, cons, ctx } = A;
  const ordered: [number, number][] = [];
  for (const a of items) {
    for (const b of items) if (a.ci !== b.ci && comesBefore(a.course, b.course, known)) ordered.push([a.ci, b.ci]);
  }
  const has = (i: Item, code: string) => i.course.aliases.some((a) => a.code === code);
  const labs = together.flatMap(([lecture, lab]) => {
    const a = items.find((i) => has(i, lecture)), b = items.find((i) => has(i, lab));
    return a && b ? [[a.ci, b.ci] as const] : [];
  });
  const started = new Set(run.placed.keys());
  return () => {
    const at = run.placed, out = new Map<string, number>();
    const load = terms.map((_, t) => seed[t] ?? 0);
    for (const it of items) {
      const t = at.get(it.ci);
      if (t === undefined) {
        if (started.has(it.ci)) out.set(`unplaced:${it.ci}`, 1);
        continue;
      }
      load[t] += it.course.credits;
      if (started.has(it.ci) && !movable.has(it.ci) && isFoundation(it, A)) out.set(`foundation:${it.ci}`, t);
      if (!noOfferingData(it.course) && !it.course.offered[seasonOf(terms[t])]) out.set(`season:${it.ci}`, 1);
      for (const p of cons.preds.get(it.ci) ?? []) {
        const pt = at.get(p);
        if (pt !== undefined && pt >= t) out.set(`prereq:${p}>${it.ci}`, 1);
      }
      const pin = extras.pins?.get(it.ci);
      if (pin !== undefined && pin !== t) out.set(`pin:${it.ci}`, 1);
    }
    for (const [a, b] of cons.next) {
      const ta = at.get(a), tb = at.get(b);
      if (ta === undefined || tb === undefined) continue;
      let t2 = ta + 1;
      while (t2 < terms.length && seasonOf(terms[t2]) === "summer") t2++;
      if (seasonOf(terms[ta]) !== "fall" || tb !== t2) out.set(`pair:${a}`, 1);
    }
    // Same term is worse than in order; the wrong way round worse still.
    const order = (x: number, y: number) => {
      const a = at.get(x), b = at.get(y);
      return a === undefined || b === undefined || a < b ? 0 : a === b ? 1 : 2;
    };
    for (const [x, y] of ordered) out.set(`order:${x}>${y}`, order(x, y));
    for (const [lecture, lab] of labs) {
      const a = at.get(lecture), b = at.get(lab);
      if (a !== undefined && b !== undefined && b < a) out.set(`lab:${lab}`, 1);
    }
    for (let t = 0; t < terms.length; t++) {
      const summer = seasonOf(terms[t]) === "summer";
      const most = Math.min(summer ? (params.summer ? params.summerLoad : 0) : params.maxLoad, extras.termMax?.get(t) ?? Infinity);
      if (load[t] - most > EPS) out.set(`load:${t}`, load[t] - most);
    }
    // Requirements filled by the student's target must not become fewer.
    if (target !== undefined) {
      const cov = ctx.slots.map(() => 0);
      for (const it of items) {
        const t = at.get(it.ci);
        if (t === undefined || terms[t] > target) continue;
        for (const si of it.slots) cov[si] += unit(ctx, it.ci, si);
      }
      for (const x of ctx.slots) {
        if (!out.has(`target:${x.slot.degreeId}`)) out.set(`target:${x.slot.degreeId}`, 0);
        if (cov[x.idx] >= x.slot.need - EPS) out.set(`target:${x.slot.degreeId}`, out.get(`target:${x.slot.degreeId}`)! - 1);
      }
    }
    return out;
  };
}

/** The first entry of `after` that is worse than it was, or null. */
function worseThan(before: Map<string, number>, after: Map<string, number>): string | null {
  for (const [k, v] of after) if (v > (before.get(k) ?? 0) + EPS) return k;
  return null;
}

/** The last term holding a course, registered ones included. */
function refinish(run: Run, seed: number[]) {
  run.finishIdx = -1;
  for (const t of run.placed.values()) run.finishIdx = Math.max(run.finishIdx, t);
  seed.forEach((cu, i) => { if (cu > EPS) run.finishIdx = Math.max(run.finishIdx, i); });
}

/** First-year maths, physics, chemistry and introductions: later work
 *  waits on them, so tidying never makes one later. */
function isFoundation(it: Item, A: { ctx: Ctx; cons: Constraints }): boolean {
  const c = it.course;
  if (!(c.num < 3000) || LANGUAGE_SUBJECTS.has(c.subject) || c.subject === "WRIT") return false;
  if (A.cons.next.has(it.ci) || A.cons.linkedFrom.has(it.ci)) return false;
  return c.num < 2000 && (/^(MATH|PHYS|CHEM)$/.test(c.subject) || it.slots.some((s) => !GENERAL_LABEL.test(A.ctx.slots[s].slot.label) && !SENIOR_LABEL.test(A.ctx.slots[s].slot.label)));
}

/** Courses that may have to move later so that an order the schedule now
 *  breaks can be kept: the later half of each such pair and all that waits on
 *  it. */
function mayMoveLater(
  run: Run,
  A: { items: Item[]; cons: Constraints },
  known: [string, string][],
): Set<number> {
  const after = (a: Item, b: Item) => a.ci !== b.ci && (A.cons.preds.get(b.ci)?.has(a.ci) || comesBefore(a.course, b.course, known));
  const out = new Set<number>();
  const queue = A.items.filter((b) =>
    A.items.some((a) => after(a, b) && (run.placed.get(a.ci) ?? -1) >= (run.placed.get(b.ci) ?? Infinity))
  );
  while (queue.length) {
    const x = queue.pop()!;
    if (out.has(x.ci)) continue;
    out.add(x.ci);
    queue.push(...A.items.filter((b) => after(x, b)));
  }
  return out;
}

/** The first-year writing seminar belongs in one of the first two fall or
 *  spring terms with room: it moves there, or trades places with a course
 *  there, where that breaks nothing. */
function writingEarly(
  run: Run,
  A: { items: Item[]; ctx: Ctx; cons: Constraints },
  terms: string[],
  params: { maxLoad: number },
  seed: number[],
  extras: SchedExtras,
  /** Where Penn's plan of study puts the seminar, that stands. */
  grid: Map<number, GridSpot>,
  safe: () => boolean,
) {
  const { items } = A;
  const placed = run.placed;
  const first = terms.map((_, t) => t)
    .filter((t) => seasonOf(terms[t]) !== "summer" && (seed[t] ?? 0) + 1 <= Math.min(params.maxLoad, extras.termMax?.get(t) ?? Infinity) + EPS)
    .slice(0, 2);
  const fixed = (it: Item) => extras.pins?.has(it.ci) || A.cons.next.has(it.ci) || A.cons.linkedFrom.has(it.ci);
  const seminar = (it: Item) => it.course.subject === "WRIT" && it.course.num < 1000;
  const major = (it: Item) => it.slots.some((s) => !GENERAL_LABEL.test(A.ctx.slots[s].slot.label));
  const holds = () => {
    refinish(run, seed);
    return safe();
  };
  for (const w of items.filter(seminar)) {
    const from = placed.get(w.ci);
    if (from === undefined || fixed(w) || grid.has(w.ci) || !first.length || from <= first[first.length - 1]) continue;
    const done = first.some((t) => {
      placed.set(w.ci, t);
      if (holds()) return true;
      // Make room: breadth and higher courses give way first.
      // A course Penn's plan of study places does not give up its term.
      const there = items.filter((o) => placed.get(o.ci) === t && o !== w && !fixed(o) && !seminar(o) && !grid.has(o.ci))
        .sort((a, b) => Number(major(a)) - Number(major(b)) || b.course.num - a.course.num || (a.course.code < b.course.code ? -1 : 1));
      for (const o of there) {
        placed.set(o.ci, from);
        if (holds()) return true;
        placed.set(o.ci, t);
      }
      placed.set(w.ci, from);
      return false;
    });
    if (!done) placed.set(w.ci, from);
  }
  refinish(run, seed);
}

/** An early course of the major left two or more fall or spring terms behind
 *  a breadth course trades places with it, where that breaks nothing. */
function foundationEarly(
  run: Run,
  A: { items: Item[]; ctx: Ctx; cons: Constraints },
  terms: string[],
  seed: number[],
  extras: SchedExtras,
  safe: () => boolean,
) {
  const placed = run.placed;
  const long = (t: number) => terms.slice(0, t).filter((x) => seasonOf(x) !== "summer").length;
  const core = (it: Item) => it.slots.some((s) => !GENERAL_LABEL.test(A.ctx.slots[s].slot.label));
  const free = (it: Item) =>
    !extras.pins?.has(it.ci) && !A.cons.next.has(it.ci) && !A.cons.linkedFrom.has(it.ci) &&
    !LANGUAGE_SUBJECTS.has(it.course.subject) && it.course.subject !== "WRIT" &&
    !it.slots.some((s) => SENIOR_LABEL.test(A.ctx.slots[s].slot.label));
  const early = A.items.filter((i) => free(i) && core(i) && i.course.num < 3000)
    .sort((a, b) => a.course.num - b.course.num || (a.course.code < b.course.code ? -1 : 1));
  // Same-subject courses taken with the lower number after the higher one.
  const inverted = () => {
    let n = 0;
    for (const a of A.items) {
      for (const b of A.items) {
        if (a.course.subject !== b.course.subject || !(a.course.num < b.course.num)) continue;
        const x = placed.get(a.ci), y = placed.get(b.ci);
        if (x !== undefined && y !== undefined && x > y) n++;
      }
    }
    return n;
  };
  for (const p of early) {
    const from = placed.get(p.ci);
    if (from === undefined) continue;
    const breadth = A.items.filter((q) => {
      const t = placed.get(q.ci);
      return t !== undefined && free(q) && !core(q) && long(from) - long(t) >= 2;
    }).sort((a, b) => placed.get(a.ci)! - placed.get(b.ci)! || (a.course.code < b.course.code ? -1 : 1));
    for (const q of breadth) {
      const to = placed.get(q.ci)!, was = inverted();
      placed.set(p.ci, to);
      placed.set(q.ci, from);
      refinish(run, seed);
      if (inverted() <= was && safe()) break;
      placed.set(p.ci, from);
      placed.set(q.ci, to);
    }
  }
  refinish(run, seed);
}

/** Senior work belongs at the end of everything the plan covers, the terms
 *  that only owed electives reach included. Those are empty of courses, so the
 *  project moves there as a fall and spring pair and the electives take the
 *  room it leaves. */
function deferSenior(
  run: Run,
  A: { items: Item[]; ctx: Ctx; cons: Constraints },
  terms: string[],
  params: { maxLoad: number },
  seed: number[],
  extras: SchedExtras,
  known: [string, string][],
  upTo: number,
) {
  const { cons, ctx, items } = A;
  const placed = run.placed;
  const end = Math.min(upTo, terms.length - 1);
  const load = terms.map((_, t) => seed[t] ?? 0);
  for (const it of items) if (placed.has(it.ci)) load[placed.get(it.ci)!] += it.course.credits;
  const limit = (t: number) => Math.min(params.maxLoad, extras.termMax?.get(t) ?? Infinity);
  const byCi = new Map(items.map((i) => [i.ci, i]));
  const move = (it: Item, t: number) => {
    load[placed.get(it.ci)!] -= it.course.credits;
    load[t] += it.course.credits;
    placed.set(it.ci, t);
  };
  const open = (it: Item, t: number) =>
    !extras.pins?.has(it.ci) && t <= (extras.due?.get(it.ci) ?? Infinity) && (noOfferingData(it.course) || it.course.offered[seasonOf(terms[t])]) &&
    load[t] + it.course.credits <= limit(t) + EPS;
  /** Nothing that waits on the course would be left behind it. */
  const free = (ci: number, t: number, moving?: number) =>
    items.every((q) =>
      !placed.has(q.ci) || q.ci === moving || placed.get(q.ci)! > t ||
      !(cons.preds.get(q.ci)?.has(ci) || comesBefore(byCi.get(ci)!.course, q.course, known))
    );
  for (const it of items) {
    if (!placed.has(it.ci) || cons.linkedFrom.has(it.ci)) continue;
    const second = byCi.get(cons.next.get(it.ci) ?? -1);
    if (!second && !it.slots.some((s) => SENIOR_LABEL.test(ctx.slots[s].slot.label))) continue;
    if (second && !placed.has(second.ci)) continue;
    // Taken out of a summer it would crowd the terms the owed electives need.
    if ([it, second].some((x) => x && seasonOf(terms[placed.get(x.ci)!]) === "summer")) continue;
    for (let t = end; t > placed.get(it.ci)!; t--) {
      if (seasonOf(terms[t]) === "summer") continue;
      if (!second) {
        if (open(it, t) && free(it.ci, t)) { move(it, t); break; }
        continue;
      }
      let t1 = t - 1;
      while (t1 >= 0 && seasonOf(terms[t1]) === "summer") t1--;
      if (t1 <= placed.get(it.ci)!) break;
      if (seasonOf(terms[t1]) === "fall" && open(it, t1) && open(second, t) && free(second.ci, t) && free(it.ci, t1, second.ci)) {
        move(it, t1);
        move(second, t);
        break;
      }
    }
  }
  refinish(run, seed);
}

function relayout(
  run: Run,
  A: { items: Item[]; ctx: Ctx; cons: Constraints },
  terms: string[],
  params: { maxLoad: number; summer: boolean; summerLoad: number },
  seed: number[],
  extras: SchedExtras,
  grid: Map<number, GridSpot>,
  known: [string, string][],
  together: [string, string][],
  /** The term the plan ends in once owed electives are counted. */
  upTo: number,
) {
  const { cons, ctx } = A;
  const items = A.items.filter((i) => run.placed.has(i.ci)).sort((a, b) => (a.course.code < b.course.code ? -1 : 1));
  if (!items.length) return;
  // Penn's own plan of study, where there is one, has already shaped the
  // schedule's seasons and loads, so only single moves and swaps are made.
  if (grid.size > 0) {
    reorderOnGrid(run, A, terms, params, seed, extras, grid, known, Math.min(upTo, terms.length - 1));
    return;
  }
  let last = 0, summerUsed = new Set<number>();
  for (const [, t] of run.placed) {
    last = Math.max(last, t);
    if (seasonOf(terms[t]) === "summer") summerUsed.add(t);
  }
  // Senior work may move out as far as the plan already runs.
  let end = Math.max(last, Math.min(upTo, terms.length - 1));
  const usable = (t: number) => seasonOf(terms[t]) !== "summer" || (params.summer && summerUsed.has(t));
  const limit = (t: number) =>
    Math.min(seasonOf(terms[t]) === "summer" ? params.summerLoad : params.maxLoad, extras.termMax?.get(t) ?? Infinity);
  const offered = (it: Item, t: number) => usable(t) && (noOfferingData(it.course) || it.course.offered[seasonOf(terms[t])]);
  const byCi = new Map(items.map((i) => [i.ci, i]));
  const seniorWork = new Set(
    items.filter((it) =>
      cons.next.has(it.ci) || cons.linkedFrom.has(it.ci) || /senior (design|project)|\bthesis\b/i.test(it.course.title) ||
      it.slots.some((s) => SENIOR_LABEL.test(ctx.slots[s].slot.label))
    ).map((i) => i.ci),
  );
  const isSenior = (it: Item) => seniorWork.has(it.ci);
  // A course some requirement of the major itself wants, as against one that
  // fills a breadth or free slot.
  const core = new Set(items.filter((i) => i.slots.some((s) => !GENERAL_LABEL.test(ctx.slots[s].slot.label))).map((i) => i.ci));
  const subjectRank = (c: CourseInfo) => (/^(MATH|PHYS|CHEM|CIS)$/.test(c.subject) ? 0 : 1);
  const kindOf = (c: CourseInfo) =>
    c.subject === "WRIT" && c.num < 1000 ? 0 : Number.isNaN(c.num) ? 2 : Math.min(4, Math.max(1, Math.floor(c.num / 1000)));

  // Every tier asks for the same ordered pairs.
  let ordered: [number, number][] | undefined;
  const orderedPairs = () => {
    const loose = items.filter((i) => !cons.next.has(i.ci) && !cons.linkedFrom.has(i.ci));
    return loose.flatMap((a) =>
      loose.filter((b) => a.ci !== b.ci && comesBefore(a.course, b.course, known)).map((b): [number, number] => [a.ci, b.ci])
    );
  };

  interface Tier { strict: boolean; level: boolean; spread: number; senior: boolean; tight?: boolean }
  const attempt = (tier: Tier): Map<number, number> | null => {
    const preds = new Map<number, Set<number>>(
      items.map((i) => [i.ci, new Set([...(cons.preds.get(i.ci) ?? [])].filter((p) => byCi.has(p)))]),
    );
    for (const [a, b] of cons.next) if (byCi.has(a) && byCi.has(b)) preds.get(b)!.add(a);
    const needs = (from: number, on: number, seen = new Set<number>()): boolean => {
      if (from === on) return true;
      if (seen.has(from)) return false;
      seen.add(from);
      return [...preds.get(from)!].some((p) => needs(p, on, seen));
    };
    if (tier.strict) {
      for (const [a, b] of ordered ??= orderedPairs()) {
        if (!needs(a, b)) preds.get(b)!.add(a);
      }
    }
    const placed = new Map<number, number>();
    const load = terms.map((_, t) => seed[t] ?? 0);
    const put = (it: Item, t: number) => {
      placed.set(it.ci, t);
      load[t] += it.course.credits;
    };
    const fits = (it: Item, t: number) => offered(it, t) && load[t] + it.course.credits <= limit(t) + EPS;
    for (const it of items) {
      const pin = extras.pins?.get(it.ci);
      if (pin !== undefined && run.placed.get(it.ci) === pin) put(it, pin);
    }
    // A two-semester pair is set down first in every tier: left to the greedy
    // fill below, its halves drifted apart.
    {
      for (const it of items) {
        if (!(tier.senior && isSenior(it) || cons.next.has(it.ci)) || placed.has(it.ci) || cons.linkedFrom.has(it.ci)) continue;
        const second = byCi.get(cons.next.get(it.ci) ?? -1);
        let done = false;
        for (let t = end; t >= 0 && !done; t--) {
          if (seasonOf(terms[t]) === "summer") continue;
          if (!second) {
            if (fits(it, t)) { put(it, t); done = true; }
            continue;
          }
          let t1 = t - 1;
          while (t1 >= 0 && seasonOf(terms[t1]) === "summer") t1--;
          if (t1 < 0 || seasonOf(terms[t1]) !== "fall" || !fits(it, t1) || !fits(second, t)) continue;
          put(it, t1);
          put(second, t);
          done = true;
        }
        if (!done) return null;
      }
    }
    // The latest term each course can take without stranding what follows it.
    const after = new Map<number, number[]>();
    for (const [ci, ps] of preds) for (const p of ps) after.set(p, [...(after.get(p) ?? []), ci]);
    const latest = new Map<number, number>();
    const latestOf = (ci: number, seen = new Set<number>()): number => {
      const known = latest.get(ci);
      if (known !== undefined) return known;
      if (seen.has(ci)) return -1;
      seen.add(ci);
      let bound = placed.get(ci) ?? Math.min(last, extras.due?.get(ci) ?? last);
      if (!placed.has(ci)) {
        for (const q of after.get(ci) ?? []) bound = Math.min(bound, latestOf(q, seen) - 1);
        while (bound >= 0 && !offered(byCi.get(ci)!, bound)) bound--;
      }
      latest.set(ci, bound);
      return bound;
    };
    for (const it of items) if (latestOf(it.ci) < 0) return null;
    for (let t = 0; t <= last; t++) {
      if (!usable(t)) continue;
      const rest = items.filter((i) => !placed.has(i.ci));
      if (!rest.length) break;
      let n = 0, cu = 0;
      for (let u = t; u <= last; u++) {
        if (usable(u) && seasonOf(terms[u]) !== "summer") n++;
        if (usable(u)) cu += load[u];
      }
      for (const it of rest) cu += it.course.credits;
      const even = tier.level && seasonOf(terms[t]) !== "summer" && n > 0 ? Math.max(FULL_TIME_CU, Math.ceil(cu / n - EPS)) : Infinity;
      const ofSubject = new Map<string, number>();
      for (const i of items) {
        if (placed.get(i.ci) === t) ofSubject.set(i.course.subject, (ofSubject.get(i.course.subject) ?? 0) + 1);
      }
      for (;;) {
        const ready = items.filter((i) =>
          !placed.has(i.ci) && offered(i, t) && latest.get(i.ci)! >= t &&
          [...preds.get(i.ci)!].every((p) => placed.has(p) && placed.get(p)! < t)
        ).map((it) => {
          let must = true;
          for (let u = t + 1; u <= latest.get(it.ci)! && must; u++) if (offered(it, u)) must = false;
          return { it, must };
        }).sort((x, y) => {
          if (x.must !== y.must) return x.must ? -1 : 1;
          const a = x.it, b = y.it;
          // A full schedule leaves no slack: what has the least time goes
          // first, the larger course before the smaller.
          if (tier.tight) {
            const da = latest.get(a.ci)!, db = latest.get(b.ci)!;
            if (da !== db) return da - db;
            if (a.course.credits !== b.course.credits) return b.course.credits - a.course.credits;
          }
          const sa = isSenior(a), sb = isSenior(b);
          if (sa !== sb) return sa ? 1 : -1;
          const rank = (i: Item) => kindOf(i.course) + (kindOf(i.course) && !core.has(i.ci) ? 1.5 : 0);
          const ka = rank(a), kb = rank(b);
          if (ka !== kb) return ka - kb;
          const ha = cons.height.get(a.ci)!, hb = cons.height.get(b.ci)!;
          if (ha !== hb) return hb - ha;
          const ra = subjectRank(a.course), rb = subjectRank(b.course);
          if (ra !== rb) return ra - rb;
          return a.course.code < b.course.code ? -1 : 1;
        });
        const next = ready.find(({ it, must }) =>
          fits(it, t) && (must || load[t] + it.course.credits <= even + EPS &&
              (ofSubject.get(it.course.subject) ?? 0) < tier.spread)
        );
        if (!next) break;
        put(next.it, t);
        ofSubject.set(next.it.course.subject, (ofSubject.get(next.it.course.subject) ?? 0) + 1);
      }
    }
    // Courses set down first (pins, senior work) were never checked against
    // each other.
    if (placed.size !== items.length) return null;
    for (const [ci, t] of placed) if (t > (extras.due?.get(ci) ?? Infinity)) return null;
    for (const [ci, ps] of preds) {
      for (const p of ps) if (cons.preds.get(ci)?.has(p) && !(placed.get(p)! < placed.get(ci)!)) return null;
    }
    return placed;
  };

  const tiers: Tier[] = [];
  for (const senior of [true, false]) {
    tiers.push(
      { strict: true, level: true, spread: 4, senior },
      { strict: true, level: false, spread: 4, senior },
      { strict: true, level: false, spread: 99, senior },
      { strict: false, level: false, spread: 99, senior },
      { strict: true, level: false, spread: 99, senior, tight: true },
      { strict: false, level: false, spread: 99, senior, tight: true },
    );
  }
  // Work taken out of summer would crowd the fall and spring terms the owed
  // electives need, and push the finish back.
  const summerCu = (at: Map<number, number>) =>
    items.reduce((n, i) => n + (seasonOf(terms[at.get(i.ci)!]) === "summer" ? i.course.credits : 0), 0);
  const inSummer = summerCu(run.placed);
  const layOut = () => {
    for (const tier of tiers) {
      const placed = attempt(tier);
      if (!placed || summerCu(placed) < inSummer - EPS) continue;
      for (const [ci, t] of placed) run.placed.set(ci, t);
      return true;
    }
    return false;
  };
  // A layout that needs one term fewer is taken where the load allows it;
  // only plans with nothing owed after their last course can gain from that.
  let shorter = last - 1;
  while (shorter >= 0 && seasonOf(terms[shorter]) === "summer") shorter--;
  const whole = { last, end };
  let shortened = false;
  if (upTo <= last && shorter >= 0) {
    last = end = shorter;
    shortened = layOut();
    if (!shortened) ({ last, end } = whole);
  }
  if (!shortened) layOut();

  // Then move or swap single courses while that improves the order. It starts
  // from a schedule that already works, so it helps even where no fresh layout
  // could pack a full one.
  const placed = run.placed;
  const load = terms.map((_, t) => seed[t] ?? 0);
  for (const it of items) load[placed.get(it.ci)!] += it.course.credits;
  const kind = new Map(items.map((i) => [i.ci, kindOf(i.course)]));
  const senior = new Set(items.filter(isSenior).map((i) => i.ci));
  const strict: [number, number][] = [];
  for (const a of items) {
    for (const b of items) if (a.ci !== b.ci && comesBefore(a.course, b.course, known)) strict.push([a.ci, b.ci]);
  }
  // Lower levels of one subject before higher ones.
  const levels: [number, number][] = [];
  for (const a of items) {
    for (const b of items) {
      if (a.course.subject === b.course.subject && levelOf(a.course) < levelOf(b.course)) levels.push([a.ci, b.ci]);
    }
  }
  // cost() runs for every trial move, so it works from arrays built once.
  const subjects = [...new Set(items.map((i) => i.course.subject))];
  const cluster = new Uint8Array(subjects.length * terms.length);
  const fixedFacts = items.map((i) => ({
    ci: i.ci, subject: subjects.indexOf(i.course.subject), senior: senior.has(i.ci), kind: kind.get(i.ci)!, core: core.has(i.ci),
  }));
  const at = new Int32Array(items.length);
  const index = new Map(items.map((i, n) => [i.ci, n]));
  const pairsOf = (list: [number, number][]) => Int32Array.from(list.flatMap(([a, b]) => [index.get(a)!, index.get(b)!]));
  const strictPairs = pairsOf(strict), levelPairs = pairsOf(levels);
  const has = (i: Item, code: string) => i.course.aliases.some((a) => a.code === code);
  const withLab = together.flatMap(([lecture, lab]) => {
    const a = items.find((i) => has(i, lecture)), b = items.find((i) => has(i, lab));
    return a && b ? [[index.get(a.ci)!, index.get(b.ci)!]] : [];
  });
  const fullTime = terms.map((term, t) => t <= last && seasonOf(term) !== "summer");
  // The last two fall and spring terms, and any from where senior work starts.
  let lastYear = last;
  for (let t = last, seen = 0; t >= 0 && seen < 2; t--) if (seasonOf(terms[t]) !== "summer") { lastYear = t; seen++; }
  for (const i of items) if (senior.has(i.ci)) lastYear = Math.min(lastYear, placed.get(i.ci)!);
  // The second fall or spring term: the writing seminar is not left past it.
  const second = terms.map((_, t) => t).filter((t) => seasonOf(terms[t]) !== "summer" && (seed[t] ?? 0) < limit(t))[1] ?? last;
  const cost = () => {
    let n = 0;
    cluster.fill(0);
    for (let i = 0; i < fixedFacts.length; i++) {
      const it = fixedFacts[i];
      const t = at[i] = placed.get(it.ci)!;
      if (it.senior) n += (end - t) * 20;
      else if (it.kind === 0) n += t * 8 + (t > second ? 120 : 0);
      // The major's own introductory and second-year work opens the plan;
      // breadth courses fill whatever is left.
      else if (it.kind === 1) n += t * (it.core ? 10 : 9);
      else if (it.kind === 2) n += t * (it.core ? 5 : 3);
      else n += end - t;
      // The major's first- and second-year work is not left to senior year.
      if (it.core && !it.senior && it.kind <= 2 && t >= lastYear) n += 14;
      if (++cluster[it.subject * terms.length + t] > 4) n += 40;
    }
    for (let k = 0; k < strictPairs.length; k += 2) if (at[strictPairs[k]] >= at[strictPairs[k + 1]]) n += 60;
    for (let k = 0; k < levelPairs.length; k += 2) if (at[levelPairs[k]] > at[levelPairs[k + 1]]) n += 14;
    for (const [lecture, lab] of withLab) n += at[lab] < at[lecture] ? 60 : at[lab] > at[lecture] ? 8 : 0;
    let summer = 0;
    for (let t = 0; t <= last; t++) if (seasonOf(terms[t]) === "summer") summer += load[t] - (seed[t] ?? 0);
    n += Math.max(0, inSummer - summer) * 200;
    // A term left under a full-time load while others are full.
    for (let t = 0; t <= last; t++) if (fullTime[t] && load[t] < FULL_TIME_CU) n += (FULL_TIME_CU - load[t]) * 3;
    return n;
  };
  const after = new Map<number, number[]>();
  for (const it of items) {
    for (const p of cons.preds.get(it.ci) ?? []) after.set(p, [...(after.get(p) ?? []), it.ci]);
  }
  const legal = (it: Item) => {
    const t = placed.get(it.ci)!;
    if (!offered(it, t) || t > (extras.due?.get(it.ci) ?? Infinity)) return false;
    for (const p of cons.preds.get(it.ci) ?? []) if (byCi.has(p) && !(placed.get(p)! < t)) return false;
    for (const q of after.get(it.ci) ?? []) if (placed.has(q) && !(placed.get(q)! > t)) return false;
    return true;
  };
  const fixed = (it: Item) => cons.next.has(it.ci) || cons.linkedFrom.has(it.ci) || extras.pins?.get(it.ci) === placed.get(it.ci);
  const free = items.filter((i) => !fixed(i));
  const shift = (it: Item, t: number) => {
    load[placed.get(it.ci)!] -= it.course.credits;
    load[t] += it.course.credits;
    placed.set(it.ci, t);
  };
  let now = cost();
  for (let pass = 0, changed = true; changed && pass < 6; pass++) {
    changed = false;
    for (const it of free) {
      for (let t = 0; t <= (senior.has(it.ci) ? end : last); t++) {
        const from = placed.get(it.ci)!;
        if (t === from || !usable(t)) continue;
        if (load[t] + it.course.credits <= limit(t) + EPS) {
          shift(it, t);
          const next = legal(it) ? cost() : Infinity;
          if (next < now - EPS) {
            now = next;
            changed = true;
            continue;
          }
          shift(it, from);
        }
        for (const other of free) {
          if (placed.get(other.ci) !== t) continue;
          const c = it.course.credits, o = other.course.credits;
          if (load[t] - o + c > limit(t) + EPS || load[from] - c + o > limit(from) + EPS) continue;
          shift(it, t);
          shift(other, from);
          const next = legal(it) && legal(other) ? cost() : Infinity;
          if (next < now - EPS) {
            now = next;
            changed = true;
            break;
          }
          shift(other, t);
          shift(it, from);
        }
      }
    }
  }
  // A two-semester project cannot move one half at a time. Where the plan is
  // too full for a fresh layout, move the pair later together, trading places
  // with whatever is in the way.
  /** Every way to get one course into a term: straight in, or swapped. */
  const ways = (it: Item, t: number): { other?: Item }[] => {
    const from = placed.get(it.ci)!;
    if (load[t] + it.course.credits <= limit(t) + EPS) return [{}];
    return free.filter((o) =>
      placed.get(o.ci) === t && load[t] - o.course.credits + it.course.credits <= limit(t) + EPS &&
      load[from] - it.course.credits + o.course.credits <= limit(from) + EPS
    ).map((other) => ({ other }));
  };
  const apply = (it: Item, t: number, way: { other?: Item }, undo: [Item, number][]) => {
    const from = placed.get(it.ci)!;
    undo.push([it, from]);
    shift(it, t);
    if (way.other) {
      undo.push([way.other, t]);
      shift(way.other, from);
    }
  };
  const revert = (undo: [Item, number][]) => {
    for (let i = undo.length - 1; i >= 0; i--) shift(undo[i][0], undo[i][1]);
    undo.length = 0;
  };
  now = cost();
  for (const [x, y] of cons.next) {
    const a = byCi.get(x), b = byCi.get(y);
    if (!a || !b || extras.pins?.has(x) || extras.pins?.has(y)) continue;
    pair: for (let t2 = end; t2 > placed.get(y)!; t2--) {
      let t1 = t2 - 1;
      while (t1 >= 0 && seasonOf(terms[t1]) === "summer") t1--;
      if (t1 < 0 || seasonOf(terms[t1]) !== "fall" || !offered(a, t1) || !offered(b, t2)) continue;
      const undo: [Item, number][] = [];
      // The second half first, so the first never lands after it.
      for (const wb of ways(b, t2)) {
        apply(b, t2, wb, undo);
        const mark = undo.length;
        for (const wa of placed.get(x) === t1 ? [null] : ways(a, t1)) {
          if (wa) apply(a, t1, wa, undo);
          const next = undo.every(([it]) => legal(it)) ? cost() : Infinity;
          if (next < now - EPS) {
            now = next;
            break pair;
          }
          while (undo.length > mark) {
            const [it, t] = undo.pop()!;
            shift(it, t);
          }
        }
        revert(undo);
      }
    }
  }

  refinish(run, seed);
}

// ---------------------------------------------------------------------------
// plan()
// ---------------------------------------------------------------------------

function whoDecidesShort(colleges: (string | undefined)[]): string {
  const eng = colleges.includes("EU"), wh = colleges.includes("WU");
  return eng && wh ? "approval from Engineering and Wharton" : eng ? "approval from Engineering" : wh ? "a petition to Wharton" : "your advisor's approval";
}
function whoDecidesLong(colleges: (string | undefined)[]): string {
  const eng = colleges.includes("EU"), wh = colleges.includes("WU");
  return eng && wh
    ? "Engineering's department and Wharton's Petitions Committee decide"
    : eng ? "Engineering's department decides"
    : wh ? "Wharton's Petitions Committee decides" : "your advisor decides";
}

const fmt = (n: number) => (Number.isInteger(n) ? String(n) : n.toFixed(1));

export function plan(req: PlanRequest, catalog: CatalogSnapshot, policy: Policy = pennPolicy): PlanResult {
  const canon = buildCanon(catalog);

  // ---- courses -----------------------------------------------------------
  const groups = new Map<string, CatalogCourse[]>();
  for (const raw of Object.keys(catalog.courses).sort()) {
    const course = { ...catalog.courses[raw], code: normalizeCode(catalog.courses[raw].code || raw) };
    const key = canon(normalizeCode(raw));
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key)!.push(course);
  }
  const courses: CourseInfo[] = [];
  const byKey = new Map<string, number>();
  const addCourse = (c: CourseInfo) => {
    byKey.set(c.key, courses.length);
    courses.push(c);
  };
  for (const key of [...groups.keys()].sort()) {
    const g = groups.get(key)!;
    const base = g.find((c) => c.code === key) ?? g[0];
    const aliasCodes = new Set<string>();
    const attrs = new Set<string>();
    const offered = { fall: false, spring: false, summer: false };
    for (const c of g) {
      aliasCodes.add(c.code);
      for (const x of c.crosslistings ?? []) aliasCodes.add(normalizeCode(x));
      for (const a of c.attributes) attrs.add(a.toUpperCase());
      offered.fall ||= c.offered.fall;
      offered.spring ||= c.offered.spring;
      offered.summer ||= c.offered.summer;
    }
    aliasCodes.add(key);
    // The group is NAMED by its smallest code, but is judged and shown as its
    // lowest-numbered undergraduate member: naming REAL 2090 / FNCE 7210 after
    // FNCE 7210 printed an MBA number and barred it from every swept rule.
    const members = g.length > 1 ? new Map(g.map((c) => [c.code, c] as const)) : NO_MEMBERS;
    // The group's name can be a code the catalogue never gave a row for (Penn
    // lists CHEM 2410 as a cross-listing of CHEM 2411, and only 2411 was
    // asked for). Showing that name printed 2411's title and 1.5 cu under the
    // 1 cu course the rule does not name.
    let shownCode = g.some((c) => c.code === key) ? key : base.code;
    if (g.length > 1 && !(parseAlias(shownCode).num < 6000)) {
      const undergrad = g.filter((c) => parseAlias(c.code).num < 6000)
        .sort((a, b) => parseAlias(a.code).num - parseAlias(b.code).num || (a.code < b.code ? -1 : 1))[0];
      if (undergrad) shownCode = undergrad.code;
    }
    const p = parseAlias(shownCode);
    addCourse({
      key,
      code: shownCode,
      members,
      twins: g.flatMap((c) => twinKeys(c.code, c.title)),
      part: partOfTitle(base.title),
      title: base.title,
      credits: base.credits,
      attrs,
      offered,
      prerequisites: g.map((c) => c.prerequisites ?? "").find((t) => t) ?? "",
      aliases: [...aliasCodes].sort().map(parseAlias),
      subject: p.subject,
      num: p.num,
      synthetic: false,
      sections: Math.max(0, ...g.map((c) => c.sections ?? 0)),
      quality: Math.max(0, ...g.map((c) => c.quality ?? 0)),
    });
  }

  const taken = new Set(req.taken.map((c) => canon(normalizeCode(c))));
  const avoid = new Set((req.avoid ?? []).map((c) => canon(normalizeCode(c))));
  const prefer = new Set([...(req.prefer ?? []), ...(req.pins ?? []).map((p) => p.code)].map((c) => canon(normalizeCode(c))));
  const pinned = new Set((req.pins ?? []).slice(0, 20).map((p) => canon(normalizeCode(p.code))));
  const waive = new Set(req.waive ?? []);

  // ---- the student's recorded advisor answers ---------------------------
  // Used for this request only. A later answer to the same id wins.
  const answers = new Map<string, "yes" | "no">();
  for (const a of req.advisorAnswers ?? []) answers.set(a.id, a.answer);
  let loadYes: number | null = null;
  let loadNo = false;
  for (const [id, a] of answers) {
    const m = /^load:(\d+(?:\.\d+)?)$/.exec(id);
    if (!m) continue;
    if (a === "yes") loadYes = Math.max(loadYes ?? 0, Number(m[1]));
    else loadNo = true;
  }
  // A recorded "no" beats a chat statement or a yes: the advisor's word is the
  // newest word. (A yes and a no on different loads: the no wins, which is the
  // cautious side.)
  if (loadNo) loadYes = null;

  const attrSets = new Map<string, Set<string>>();
  for (const [attr, codes] of Object.entries(catalog.attributeIndex)) {
    attrSets.set(attr.toUpperCase(), new Set(codes.map((c) => canon(normalizeCode(c)))));
  }
  const unrestricted = new Set<string>();
  for (const [code, status] of Object.entries(catalog.cisTechElective)) {
    if (status === "unrestricted") unrestricted.add(canon(normalizeCode(code)));
  }
  const env: Env = { canon, attrSets };

  // ---- "choose N of these" -----------------------------------------------
  // Keep N alternatives of each such rule: one the catalogue can fill before
  // one it cannot, then the fewest courses, then the widest choice of courses,
  // then Penn's own order. The others are dropped from this plan entirely, so
  // they are neither filled nor reported unfilled. The wrong fix is leaving
  // the choice to the greedy step, which fills every slot it is given.
  const choiceNotes: string[] = [];
  const shadowed = new Set<string>();
  {
    const dropped = new Set<string>();
    const supply = (s: Slot): { ok: boolean; size: number } => {
      if (waive.has(s.id) || s.need <= EPS) return { ok: true, size: 0 };
      const match = buildMatcher(s, env, unrestricted);
      let units = 0, size = 0;
      for (const c of courses) {
        if (taken.has(c.key) || avoid.has(c.key) || match(c) < 0) continue;
        units += s.unit === "courses" ? 1 : c.credits;
        size++;
      }
      return { ok: units >= s.need - EPS, size };
    };
    const all = req.degrees.flatMap((d) => d.slots);
    // Courses of the student's that a slot names and no rule has counted.
    const held = (s: Slot): number => {
      const used = req.degrees.find((d) => d.id === s.degreeId)?.usedByRule;
      if (!used) return 0;
      const counted = new Set(used.map((c) => canon(normalizeCode(c))));
      const codes = s.anyOf.flatMap((e) => (e.kind === "courses" ? e.codes : []));
      return codes.map((c) => canon(normalizeCode(c))).filter((c) => taken.has(c) && !counted.has(c)).length;
    };
    const droppedSlots: Slot[] = [];
    for (let depth = 0; all.some((s) => s.choice?.[depth]); depth++) {
      const groups = new Map<string, Map<string, Slot[]>>();
      for (const s of all) {
        const c = s.choice?.[depth];
        if (!c || dropped.has(s.id)) continue;
        const alts = groups.get(c.group) ?? new Map<string, Slot[]>();
        alts.set(c.alt, [...(alts.get(c.alt) ?? []), s]);
        groups.set(c.group, alts);
      }
      for (const alts of groups.values()) {
        const first = [...alts.values()][0][0];
        const { need, label } = first.choice![depth];
        if (alts.size <= need) continue;
        const ranked = [...alts.values()].map((list, order) => {
          const got = list.map(supply);
          return {
            list,
            order,
            held: list.reduce((n, s) => n + held(s), 0),
            short: got.filter((g) => !g.ok).length,
            cost: list.reduce((n, s) => n + (waive.has(s.id) ? 0 : s.need), 0),
            size: got.reduce((n, g) => n + g.size, 0),
          };
        }).sort((a, b) => b.held - a.held || a.short - b.short || a.cost - b.cost || b.size - a.size || a.order - b.order);
        for (const r of ranked.slice(need)) for (const s of r.list) { dropped.add(s.id); droppedSlots.push(s); }
        const names = ranked.slice(0, need).map((r) => r.list[0].label.trim()).join(", ");
        choiceNotes.push(`${first.degreeLabel}: "${label}" needs ${need} of ${alts.size}; the plan takes ${names}, and the other listed choices count too`);
      }
    }
    // A course named outright (one or two to a rule) by a side not taken is
    // half of that side: as an elective it is the last resort.
    const named = (s: Slot) => s.anyOf.flatMap((e) => (e.kind === "courses" ? e.codes : [])).map((c) => canon(normalizeCode(c)));
    const kept = new Set(all.filter((s) => !dropped.has(s.id)).flatMap(named));
    for (const s of droppedSlots) {
      const codes = named(s);
      if (codes.length <= 2) for (const c of codes) if (!kept.has(c)) shadowed.add(c);
    }
    if (dropped.size > 0) {
      req = { ...req, degrees: req.degrees.map((d) => ({ ...d, slots: d.slots.filter((s) => !dropped.has(s.id)) })) };
    }
  }

  // The language requirement the best case assumes is met by Penn's placement
  // exam, per degree. Judged over every language slot the request did not
  // already waive, so an advisor's "yes" (which waives them below) does not
  // make the question disappear.
  const langAll = req.degrees.flatMap((d) => d.slots).filter((s) => s.group === "wharton.language" && s.need > EPS && !waive.has(s.id));
  const langSubjects = new Set<string>();
  for (const s of langAll) {
    const match = buildMatcher(s, env, unrestricted);
    for (const c of courses) if (match(c) >= 0) langSubjects.add(c.subject);
  }
  const takenSubjectSet = new Set([...taken].map((k) => parseAlias(k).subject));
  const noLanguageHistory = langAll.length > 0 && ![...langSubjects].some((x) => takenSubjectSet.has(x));
  const placementAnswer = (degreeId: string) => answers.get(`placement:language:${degreeId}`) ?? null;
  const placementDegrees = noLanguageHistory ? [...new Set(langAll.map((s) => s.degreeId))] : [];
  const placementConfirmed: string[] = [];
  for (const d of placementDegrees) {
    if (placementAnswer(d) !== "yes") continue;
    placementConfirmed.push(d);
    for (const s of langAll) if (s.degreeId === d) waive.add(s.id);
  }

  // ---- slots -------------------------------------------------------------
  // Wharton counts an Engineering senior design project as the capstone for a
  // Wharton + Engineering student (Senior Capstone page, 2026-11-26), so that
  // slot is left out like a waived one, in every scenario including "best".
  let capstoneBySeniorDesign = false;
  const open = req.degrees.flatMap((d) => d.slots).filter((s) => {
    if (waive.has(s.id) || s.need <= EPS) return false;
    if (policy.capstoneRule.satisfiedBySeniorDesign(s, req.degrees)) {
      capstoneBySeniorDesign = true;
      return false;
    }
    return true;
  });

  // A course the rule itself lists is on the record, and Penn shows it under
  // no rule of this degree: the next step is asking the advisor to apply it,
  // not taking a second course in its place.
  const onRecord: Unfilled[] = [];
  const claimed = new Map<string, Set<string>>();
  for (const d of req.degrees) {
    if (d.usedByRule) claimed.set(d.id, new Set(d.usedByRule.map((c) => canon(normalizeCode(c)))));
  }
  const active: Slot[] = [];
  // "Choose one of these" met by what is on the record takes its other
  // alternatives with it.
  const settled = new Set<string>();
  for (const s of open) {
    const used = claimed.get(s.degreeId);
    const held: string[] = [];
    let covered = 0;
    const single = s.choice?.find((c) => c.need === 1);
    if (used && (!s.choice?.length || single)) {
      for (const raw of s.anyOf.flatMap((e) => (e.kind === "courses" ? e.codes : []))) {
        const key = canon(normalizeCode(raw));
        if (covered >= s.need - EPS || !taken.has(key)) continue;
        // Penn may show it under another of its numbers, which is the same course.
        const same = [key, ...(courses[byKey.get(key) ?? -1]?.aliases.map((a) => canon(`${a.subject} ${a.num}`)) ?? [])];
        if (same.some((k) => used.has(k))) continue;
        used.add(key);
        held.push(normalizeCode(raw));
        covered += s.unit === "cu" ? courses[byKey.get(key) ?? -1]?.credits ?? 1 : 1;
      }
    }
    if (!held.length) {
      active.push(s);
      continue;
    }
    if (single && covered >= s.need - EPS) settled.add(single.group);
    onRecord.push({
      slotId: s.id,
      degreeLabel: s.degreeLabel,
      label: s.label.trim() || s.blockTitle.trim() || "a requirement",
      reason: `${held.join(", ")} is already on your record but your audit has not applied it here; ask your advisor to apply it`,
    });
    if (s.need - covered > EPS) active.push({ ...s, need: s.need - covered });
  }

  // The other side of a choice the record has made: no longer a requirement.
  const overtaken = new Set<string>();
  if (settled.size) {
    for (let i = active.length - 1; i >= 0; i--) {
      if (!active[i].choice?.some((c) => settled.has(c.group))) continue;
      if (!onRecord.some((u) => u.slotId === active[i].id)) overtaken.add(active[i].id);
      active.splice(i, 1);
    }
  }

  // Explicit options the catalogue lacks are possible but unverified.
  for (const s of active) {
    for (const e of s.anyOf) {
      if (e.kind !== "courses") continue;
      for (const raw of e.codes) {
        const key = canon(normalizeCode(raw));
        if (byKey.has(key) || taken.has(key) || avoid.has(key)) continue;
        const p = parseAlias(key);
        addCourse({
          key, code: key, title: "(title not listed)", credits: 1, attrs: new Set(),
          offered: { fall: false, spring: false, summer: false }, prerequisites: "",
          aliases: [p], subject: p.subject, num: p.num, synthetic: true, sections: 0, quality: 0,
          members: NO_MEMBERS, twins: [], part: null,
        });
      }
    }
  }

  // The highest number the student has taken in each subject, for "a lower
  // level of something they are already past".
  const takenMax = new Map<string, number>();
  for (const k of taken) {
    const a = parseAlias(k);
    if (Number.isFinite(a.num) && a.num > (takenMax.get(a.subject) ?? -1)) takenMax.set(a.subject, a.num);
  }
  // What the taken courses rule out beyond themselves: the same course under
  // another subject, the earlier part of a course whose later part is done, and
  // the introductory level of a subject the student is well into.
  const takenTwins = new Set<string>();
  const takenParts = new Map<string, number>();
  const upper = new Map<string, number>();
  for (const k of taken) {
    const i = byKey.get(k);
    const c = i === undefined ? undefined : courses[i];
    for (const t of c?.twins ?? []) for (const k of clashKeys(t)) takenTwins.add(k);
    const part = c?.part;
    if (c && part) {
      for (const a of c.aliases) {
        const key = `${a.subject}|${part.base}`;
        takenParts.set(key, Math.max(part.part, takenParts.get(key) ?? 0));
      }
    }
    const a = parseAlias(k);
    if (a.num >= 2000) upper.set(a.subject, (upper.get(a.subject) ?? 0) + 1);
  }
  // Penn numbers its introductions in the 1000s, so `isBelowTaken`'s "under
  // 1000" alone never fired on four-digit numbering.
  const isIntroBehind = (c: CourseInfo) =>
    upper.size > 0 && c.aliases.some((a) => a.num < 2000 && (upper.get(a.subject) ?? 0) >= 2);
  const byTwin = new Map<string, number[]>();
  courses.forEach((c, i) => {
    for (const t of c.twins) byTwin.set(t, [...(byTwin.get(t) ?? []), i]);
  });
  const rivals = new Map<number, number[]>();
  for (const [key, group] of byTwin) {
    const others = clashKeys(key).flatMap((k) => byTwin.get(k) ?? []);
    for (const i of group) {
      const also = others.filter((j) => j !== i);
      if (also.length) rivals.set(i, [...(rivals.get(i) ?? []), ...also]);
    }
  }
  // "… II" with no "… I" behind the student or named by any requirement.
  // For halves told apart by number alone, only a requirement that leaves
  // little choice counts as naming the first one.
  const namedFirst = new Set<string>();
  const required = new Set<number>();
  for (const s of active) {
    const codes = s.anyOf.flatMap((e) => (e.kind === "courses" ? e.codes : []));
    for (const raw of codes) {
      const i = byKey.get(canon(normalizeCode(raw))) ?? -1;
      const c = courses[i];
      if (!c) continue;
      if (codes.length <= 3) required.add(i);
      if (c.part?.part === 1) for (const a of c.aliases) namedFirst.add(`${a.subject}|${c.part.base}`);
    }
  }
  // MATH 5020 and 5030, both "Abstract Algebra": the numbers are the only sign.
  const halves = new Map<CourseInfo, boolean>();
  const secondOfTen = (c: CourseInfo) => {
    let v = halves.get(c);
    if (v === undefined) halves.set(c, v = findSecondOfTen(c));
    return v;
  };
  const findSecondOfTen = (c: CourseInfo) => {
    if (NOT_A_HALF.test(c.title)) return false;
    return c.aliases.some((a) => {
      const key = canon(`${a.subject} ${a.num - 10}`);
      const i = byKey.get(key);
      if (i === undefined || plainTitle(courses[i].title) !== plainTitle(c.title)) return false;
      return !taken.has(key) && !required.has(i);
    });
  };
  // Mechanics courses outside Physics that Penn's engineers take before the
  // second physics course.
  const hadPhysicsOne = ["MEAM 1100", "PHYS 0140", "PHYS 0150", "PHYS 0170"].some((c) => taken.has(canon(c)));
  const lacksFirstHalf = (c: CourseInfo) =>
    secondOfTen(c) || (
      c.part?.part === 2 && !(c.subject === "PHYS" && hadPhysicsOne) &&
      !c.aliases.some((a) => takenParts.has(`${a.subject}|${c.part!.base}`) || namedFirst.has(`${a.subject}|${c.part!.base}`))
    );
  // Penn's plan of study as an ordering preference (never an eligibility).
  const hints = req.samplePlans && req.samplePlans.length > 0
    ? buildSampleHints(req.samplePlans, (c) => canon(normalizeCode(c)), req.history, req.currentTerm, req.degrees.length)
    : null;
  const grid = new Set<string>(hints ? hints.spots.keys() : []);
  const targetLevel = Math.min(4, Math.max(1, 1 + gridShift(req.history, req.currentTerm) / 2));

  // Course units the degree needs in all, and how many the record has.
  const shared = policy.totalFloor(req.degrees);
  const own = req.degrees.filter((d) => d.minCredits !== undefined).sort((a, b) => b.minCredits! - a.minCredits!)[0];
  const floor = own && own.minCredits! > (shared?.cu ?? 0)
    ? { cu: own.minCredits!, reason: `${own.label} needs at least ${own.minCredits} cu in all`, degree: own.label }
    : shared
    ? { ...shared, degree: "both degrees" }
    : null;
  const sofar = req.degrees.map((d) => d.creditsSoFar).filter((v): v is number => v !== undefined);
  const toFloor = floor && sofar.length ? Math.max(0, floor.cu - Math.max(...sofar)) : 0;

  const makeCtx = (list: Slot[], pol: Policy): Ctx => {
    const kindOf: Map<number, Kind>[] = courses.map(() => new Map());
    const slotsOf: number[][] = courses.map(() => []);
    const slots: SlotInfo[] = list.map((slot, idx) => ({ idx, slot, need: slot.need, cands: [] }));
    for (const s of slots) {
      const match = buildMatcher(s.slot, env, unrestricted);
      const found: { ci: number; k: Kind }[] = [];
      const past: { ci: number; k: Kind }[] = [];
      for (let ci = 0; ci < courses.length; ci++) {
        const c = courses[ci];
        if (taken.has(c.key) || avoid.has(c.key)) continue;
        if (c.twins.some((t) => takenTwins.has(t))) continue;
        const k = match(c);
        if (k < 0) continue;
        // Part I of something whose Part II is done, unless Penn lists only it.
        const part = c.part;
        if (part && c.aliases.some((a) => (takenParts.get(`${a.subject}|${part.base}`) ?? 0) > part.part)) {
          // "Only" means one course, however many numbers it goes by.
          const only = k === 0 && s.slot.anyOf.every((e) =>
            e.kind === "courses" && new Set(e.codes.map((x) => canon(normalizeCode(x)))).size === 1
          );
          if (!only) continue;
        }
        // A course Penn names for this requirement stays eligible whatever its
        // number or title; the filters below judge only what a rule, an
        // attribute or a range happened to sweep in.
        if (k !== 0 && isUnsuitableCourse(c)) continue;
        if (k !== 0 && isBelowTaken(c, takenMax)) {
          past.push({ ci, k });
          continue;
        }
        found.push({ ci, k });
      }
      // Language sequences: with nothing taken in a subject, only its first
      // course(s) are offered, never a second semester with no first. The
      // lowest `ceil(need)` offered numbers stay, so a requirement of several
      // courses can still be filled from one subject's opening sequence. The
      // title trigger ("II", "intermediate") is limited to subjects some
      // language requirement can reach, so "Calculus II" is not mistaken for a
      // second language semester.
      const opening = new Map<string, number[]>();
      for (const f of found) {
        const c = courses[f.ci];
        if (takenSubjectSet.has(c.subject) || noOfferingData(c) || !Number.isFinite(c.num)) continue;
        const list = opening.get(c.subject) ?? [];
        list.push(c.num);
        opening.set(c.subject, list);
      }
      const keep = Math.max(1, Math.ceil(s.slot.need - EPS));
      for (const [subject, nums] of opening) {
        opening.set(subject, [...new Set(nums)].sort((a, b) => a - b).slice(0, keep));
      }
      const isLanguageSlot = s.slot.group === "wharton.language";
      let open = found.filter((f) => {
        const c = courses[f.ci];
        const sequenced = f.k !== 0 && !takenSubjectSet.has(c.subject) && Number.isFinite(c.num) &&
          (isLanguageSlot || (langSubjects.has(c.subject) && LATER_LEVEL_TITLE.test(c.title)));
        return !(sequenced && !noOfferingData(c) && !(opening.get(c.subject) ?? []).includes(c.num));
      });
      // A student with WRIT 0940 is "past" every writing seminar by number. If
      // that leaves only a placeholder code, the real courses are the answer.
      if (open.length && open.every((f) => courses[f.ci].synthetic)) open = [...past, ...open];
      // Both filters below drop candidates only when what is left can still
      // fill the requirement; dropping outright would trade a poor suggestion
      // for an unfilled row.
      const enough = (list: typeof open) =>
        list.reduce((n, f) => n + (s.slot.unit === "courses" ? 1 : courses[f.ci].credits), 0) >= s.need - EPS;
      // Picks no advisor would make for someone who has any other: a course
      // inside the Nursing school for a student outside it, a lab standing
      // alone, the second year of a language the student never started. Only
      // what a rule swept in, never what it names.
      const fitting = open.filter((f) => {
        const c = courses[f.ci];
        if (prefer.has(c.key)) return true;
        // Passed by placement: even a listed one, when others are listed too.
        if (pastPlacement(c, taken) || lacksFirstHalf(c)) return false;
        if (req.allowSummer === false && summerOnly(c)) return false;
        if (f.k === 0) return true;
        if (c.subject === "NURS" && !req.degrees.some((d) => d.college === "NU")) return false;
        if (isLoneLab(c) && !/\blab/i.test(s.slot.label)) return false;
        return !(LANGUAGE_SUBJECTS.has(c.subject) && c.num >= 200 && c.num < 1000 && !takenSubjectSet.has(c.subject) &&
          !isLanguageSlot && !langSubjects.has(c.subject));
      });
      if (fitting.length < open.length && enough(fitting)) open = fitting;
      const notBehind = open.filter((f) => f.k === 0 || !isIntroBehind(courses[f.ci]));
      if (notBehind.length < open.length && enough(notBehind)) open = notBehind;
      // An explicit code the catalogue does not hold (a transfer placeholder
      // such as WRIT 0998) used to beat every real course, because explicit
      // options win ties. It stays only when real, offered courses cannot fill
      // the requirement, or the student asked for it.
      const real = open.filter((f) => !courses[f.ci].synthetic && !noOfferingData(courses[f.ci]));
      if (real.length && enough(real)) {
        open = open.filter((f) => !courses[f.ci].synthetic || prefer.has(courses[f.ci].key));
      }
      if (!enough(open)) s.behind = past.filter((f) => !open.includes(f)).length;
      for (const f of open) {
        s.cands.push(f.ci);
        kindOf[f.ci].set(s.idx, f.k);
        slotsOf[f.ci].push(s.idx);
      }
    }
    return { policy: pol, slots, courses, kindOf, slotsOf, prefer, pinned, shadowed, taken, grid, targetLevel, rivals, toFloor };
  };
  const ctx = makeCtx(active, policy);
  const { slots, kindOf } = ctx;

  // ---- choose ------------------------------------------------------------
  // First the candidate within-degree petitions, judged from the plain solve
  // (no extras), so a question's id and its saving do not move with answers.
  const main0 = solve(ctx, { crossDegree: true, extra: new Set() });
  const remainingCredits = main0.totalCredits();
  const skey = (a: Slot, b: Slot) => [a.id, b.id].sort().join("+");
  interface Candidate { i: number; j: number; code: string; saves: number; fills: boolean; id: string; a: Slot; b: Slot }
  const coveredOf = (st: State) => slots.reduce((n, s) => n + Math.min(s.need, st.cov[s.idx]), 0);
  const candidates: Candidate[] = [];
  let altSolves = 0;
  const MAX_ALT_SOLVES = 60;
  for (let i = 0; i < slots.length; i++) {
    for (let j = i + 1; j < slots.length; j++) {
      const a = slots[i].slot, b = slots[j].slot;
      if (a.degreeId !== b.degreeId) continue;
      if (policy.withinDegree(a, b) || !(policy.petitionPairs(a, b) || policy.petitionPairs(b, a))) continue;
      const shared = slots[i].cands.some((c) => kindOf[c].has(j));
      if (!shared) continue;
      // Bound the work: each candidate pair costs one full solve.
      if (++altSolves > MAX_ALT_SOLVES) break;
      const alt = solve(ctx, { crossDegree: true, extra: new Set([pairKey(i, j)]) });
      const saves = remainingCredits - alt.totalCredits();
      // A pair is worth asking about when it saves credits, or when it lets
      // one course fill a slot the plain solve could not fill at all (two slots
      // that each want the only listed course).
      const fills = coveredOf(alt) > coveredOf(main0) + EPS;
      if (saves <= EPS && !fills) continue;
      let code = "";
      let key = "";
      for (const [ci, sl] of alt.byCourse) {
        if (sl.includes(i) && sl.includes(j)) ({ code, key } = courses[ci]);
      }
      if (!code) continue;
      // The id keeps the group's key, so answers already recorded still match.
      candidates.push({ i, j, code, saves: Math.max(0, Math.round(saves * 1000) / 1000), fills, id: `doubleCount:${a.degreeId}:${key}:${skey(a, b)}`.slice(0, 200), a, b });
    }
  }
  candidates.sort((x, y) => y.saves - x.saves || (x.code < y.code ? -1 : x.code > y.code ? 1 : 0));
  // A "yes" grants that pair to the ordinary scenarios (the solver's own
  // `extra` mechanism, by slot); a "no" takes it away from every scenario,
  // best included. Slot-level, not course-level: the id names the course the
  // plain solve used, and the wrong fix of tracking courses would need the
  // solver to know them. Known limit: another course that could use the same
  // slot pair is refused or granted with it.
  const grantedKeys = new Set<string>();
  const deniedKeys = new Set<string>();
  const grantedExtra = new Set<string>();
  const grantedNotes: string[] = [];
  for (const c of candidates) {
    const a = answers.get(c.id);
    if (a === "yes") {
      grantedKeys.add(skey(c.a, c.b));
      grantedExtra.add(pairKey(c.i, c.j));
      grantedNotes.push(`your advisor approved ${c.code} for both ${c.a.label.trim()} and ${c.b.label.trim()}`);
    } else if (a === "no") deniedKeys.add(skey(c.a, c.b));
  }
  const petitions: PlanResult["petitions"] = candidates
    .filter((c) => c.saves > EPS && !grantedKeys.has(skey(c.a, c.b)) && !deniedKeys.has(skey(c.a, c.b)))
    .map((c) => ({ code: c.code, slots: [`${c.a.degreeLabel} · ${c.a.label}`, `${c.b.degreeLabel} · ${c.b.label}`], savesCredits: c.saves }));

  // The best case: every petition pair not refused counts as if an advisor
  // approved it, and the language requirement is met by the placement exam
  // when the student has taken nothing in a language subject and has not been
  // told no. A separate solve over the same machinery, with a policy that
  // allows the pairs.
  const bestPolicy: Policy = {
    ...policy,
    withinDegree: (a, b) =>
      policy.withinDegree(a, b) ||
      ((policy.petitionPairs(a, b) || policy.petitionPairs(b, a)) && !deniedKeys.has(skey(a, b))),
  };
  const dropForBest = new Set(placementDegrees.filter((d) => placementAnswer(d) !== "no" && !placementConfirmed.includes(d)));
  const bestSlots = active.filter((s) => !(s.group === "wharton.language" && dropForBest.has(s.degreeId)));
  const placesOut = bestSlots.length < active.length;
  // Eligibility does not depend on the policy, so with the same slots the
  // (large) candidate lists are shared instead of built a second time.
  const bestCtx: Ctx = placesOut ? makeCtx(bestSlots, bestPolicy) : { ...ctx, policy: bestPolicy };

  const main = grantedExtra.size ? solve(ctx, { crossDegree: true, extra: grantedExtra }) : main0;
  const flat = solve(ctx, { crossDegree: false, extra: grantedExtra });
  const bestMain = solve(bestCtx, { crossDegree: true, extra: new Set() });
  const remainingCreditsWithoutOverlap = flat.totalCredits();

  // ---- unfilled ----------------------------------------------------------
  // Never an empty label: the phone prints it in a sentence.
  const unfilledOf = (c: Ctx, st: State): Unfilled[] => {
    const out: Unfilled[] = [];
    for (const s of c.slots) {
      const covered = Math.min(s.need, st.cov[s.idx]);
      if (covered >= s.need - EPS) continue;
      const word = s.slot.unit === "cu" ? "cu" : "courses";
      // Say so when the gap is a choice made here.
      const behind = s.behind
        ? " (other courses that count are at a lower level than ones you have already taken; ask your advisor)"
        : "";
      // Say so when the gap is ours: the search cannot list these attributes,
      // and "no eligible course" would tell the student none exists.
      const unlisted = s.slot.anyOf.flatMap((e) => (e.kind === "attribute" ? e.codes : [])).filter((a) => /\d/.test(a));
      // Nor when the rule names courses the student already has or ruled out:
      // Penn does offer them, and the next step is a different one.
      const named = s.slot.anyOf.length && s.slot.anyOf.every((e) => e.kind === "courses")
        ? s.slot.anyOf.flatMap((e) => (e.kind === "courses" ? e.codes : []))
        : [];
      const barred = (set: Set<string>) => named.filter((c) => set.has(canon(normalizeCode(c))));
      const had = barred(taken);
      const refused = barred(avoid);
      // Cross-listed numbers of an avoided course are that course.
      const asked = new Set((req.avoid ?? []).map(normalizeCode));
      const twice = refused.filter((c) => !asked.has(normalizeCode(c)));
      const said = refused.filter((c) => asked.has(normalizeCode(c)));
      const refusedText = said.length && twice.length
        ? `${said.join(", ")}; ${twice.join(", ")} is the same course under another number`
        : refused.join(", ");
      out.push({
        slotId: s.slot.id,
        degreeLabel: s.slot.degreeLabel,
        label: s.slot.label.trim() || s.slot.blockTitle.trim() || "a requirement",
        // "Leave it out" is the reason only when every named course is either
        // taken or ruled out; with another one left, the gap is something else.
        reason: s.cands.length === 0 && had.length && had.length + refused.length === named.length
          ? `${had.join(", ")} is already on your record but your audit has not applied it here; check with your advisor`
          : s.cands.length === 0 && refused.length && had.length + refused.length === named.length
          ? `the course that counts here (${refusedText}) is one you asked to leave out`
          : s.cands.length === 0 && refused.length
          ? `you asked to leave out ${refusedText}, and no other listed course is available; check Path@Penn`
          : s.cands.length === 0
          ? unlisted.length
            ? `Penn's course search cannot list the courses with attribute ${unlisted.join(", ")}; check Path@Penn`
            : `no eligible course found in Penn's catalogue${behind}`
          : `only ${fmt(covered)} of ${fmt(s.need)} ${word} can be filled from Penn's catalogue${
            unlisted.length ? ` (its search cannot list attribute ${unlisted.join(", ")}; check Path@Penn)` : behind || "; pick the rest with your advisor from Path@Penn's list for this requirement"
          }`,
      });
    }
    return out;
  };

  // ---- schedule ----------------------------------------------------------
  interface Assign { ctx: Ctx; st: State; items: Item[]; cons: Constraints }
  // Which of a cross-listed course's codes the student sees: the one a filled
  // requirement names, else one in the requirement's own subject, else the
  // course's lowest undergraduate code.
  const shownFor = (c: Ctx, course: CourseInfo, sl: number[]): CourseInfo => {
    if (course.members.size < 2) return course;
    const as = (code: string): CourseInfo => {
      const m = course.members.get(code)!;
      return { ...course, code, title: m.title || course.title, credits: m.credits };
    };
    const rules = sl.flatMap((si) => c.slots[si].slot.anyOf);
    for (const e of rules) {
      if (e.kind !== "courses") continue;
      const named = e.codes.map(normalizeCode).find((code) => course.members.has(code));
      if (named) return as(named);
    }
    const subjects = new Set(rules.flatMap((e) =>
      e.kind === "range" ? [e.subject.toUpperCase()]
        : e.kind === "subject" ? e.subjects.map((s) => s.toUpperCase())
        : e.kind === "pattern" ? [e.pattern.trim().split(/\s+/)[0].toUpperCase()]
        : []
    ));
    const own = [...course.members.keys()].map(parseAlias)
      .filter((a) => a.num < 6000 && subjects.has(a.subject))
      .sort((a, b) => a.num - b.num || (a.code < b.code ? -1 : 1))[0];
    return own ? as(own.code) : course;
  };
  const mkAssign = (c: Ctx, st: State): Assign => {
    const items: Item[] = [...st.byCourse.entries()]
      .map(([ci, sl]) => {
        const slotList = sl.slice().sort((a, b) => a - b);
        return { ci, course: shownFor(c, courses[ci], slotList), slots: slotList };
      })
      .sort((a, b) => (a.course.code < b.course.code ? -1 : 1));
    return { ctx: c, st, items, cons: buildConstraints(items, c) };
  };
  const mainA = mkAssign(ctx, main);
  const bestA = mkAssign(bestCtx, bestMain);

  const terms: string[] = [];
  for (let t = req.currentTerm, n = 0; n < HORIZON; n++) {
    t = nextTerm(t);
    terms.push(t);
  }

  const seed = terms.map((t) => Math.max(0, req.registered?.[t] ?? 0));

  // ---- the student's pins and per-term limits (hard) -----------------------
  // "Put CIS 3200 in fall 2027" and "keep spring 2027 to 4 cu" are the
  // student's words, not preferences: they reach every scenario's schedule as
  // constraints. A pin only moves a course the plan already needs (a pinned
  // course no open requirement wants is not added, and the plan says so), and
  // one that cannot be honoured is reported, never silently dropped.
  const termIndex = new Map(terms.map((t, i) => [t, i] as const));
  const pinInfo: { code: string; term: string; ci?: number; idx?: number; why?: string }[] = [];
  const hardExtras: SchedExtras = {};
  for (const p of (req.pins ?? []).slice(0, 20)) {
    const key = canon(normalizeCode(p.code));
    const ci = byKey.get(key);
    const idx = termIndex.get(p.term);
    const info: (typeof pinInfo)[number] = { code: normalizeCode(p.code), term: p.term, ci, idx };
    if (taken.has(key)) info.why = "you have already taken or registered for it";
    else if (avoid.has(key)) info.why = "you also asked to leave it out";
    else if (idx === undefined) info.why = "that semester is outside the terms planned";
    else if (ci === undefined) info.why = "it is not in Penn's course catalogue data";
    pinInfo.push(info);
    if (!info.why && ci !== undefined && idx !== undefined) {
      (hardExtras.pins ??= new Map()).set(ci, idx);
    }
  }
  for (const m of (req.termMax ?? []).slice(0, 12)) {
    const idx = termIndex.get(m.term);
    if (idx !== undefined && m.maxCu > 0) (hardExtras.termMax ??= new Map()).set(idx, m.maxCu);
  }

  // ---- Penn's plan of study, as an ordering preference ---------------------
  const gridSpots = new Map<number, GridSpot>();
  const gridFloor = new Map<number, number>();
  let gridShape: (number | null)[] | undefined;
  if (hints) {
    const fallSpring = terms.map((t, i) => (seasonOf(t) === "summer" ? -1 : i)).filter((i) => i >= 0);
    for (const [key, spot] of hints.spots) {
      const ci = byKey.get(key);
      if (ci === undefined) continue;
      gridSpots.set(ci, spot);
      const n = Math.floor(spot.g) - hints.shift;
      if (n > 0 && n < fallSpring.length) gridFloor.set(ci, fallSpring[n]);
    }
    // The grid's load is a shape only when the student named none.
    if (hints.units && req.maxLoad === undefined) {
      let k = 0;
      gridShape = terms.map((t) => (seasonOf(t) === "summer" ? null : (hints.units![hints.shift + k++] ?? null)));
      if (gridShape.every((u) => u === null)) gridShape = undefined;
    }
  }

  // A load the student reports they are already approved for is a fact: no
  // note, label or approval may call it something still to be granted. The
  // figure is the load they named, else Penn's approved load; the wrong fix is
  // treating "approved" as "any load", which would hide a real request for 7.
  const approvedFigure: number | null = loadYes !== null
    ? loadYes
    : !loadNo && req.loadApproved === true ? (req.maxLoad ?? policy.loads.approved) : null;
  // An advisor's "no" on a load: nothing above the standard load is planned.
  const cap = (n: number) => (loadNo ? Math.min(n, policy.loads.standard) : n);
  const loadIsApproved = (n: number) => approvedFigure !== null && n <= approvedFigure + EPS;
  const summerOk = req.allowSummer !== false;
  // `summerLoad` is the most one summer may hold in that scenario. The
  // ordinary scenarios use the planner's cautious default (one course per
  // session); only "best" reaches Penn's own ceiling.
  // A load the student states is a ceiling on EVERY scenario, the fallbacks
  // and the best case included. Capping only the "student" scenario let a
  // missed target hand a 4 cu student a 5.5 cu schedule; the finish is allowed
  // to be late, the load is not allowed to be more than they said.
  const under = (n: number) => (req.maxLoad === undefined ? n : Math.min(n, cap(req.maxLoad)));
  const sl = under(policy.loads.summerPerTerm);
  const standard = under(policy.loads.standard);
  const high = under(cap(policy.loads.approved));
  const ceiling = under(policy.loads.summerCeiling);
  const defs: { id: Scenario["id"]; label: string; maxLoad: number; summer: boolean; summerLoad: number }[] = [
    { id: "standard", label: `${fmt(standard)} cu a semester, no summer`, maxLoad: standard, summer: false, summerLoad: sl },
    { id: "summer", label: `${fmt(standard)} cu a semester, summers at ${fmt(sl)} cu`, maxLoad: standard, summer: summerOk, summerLoad: sl },
    { id: "approved", label: `${fmt(high)} cu a semester, summers at ${fmt(sl)} cu`, maxLoad: high, summer: summerOk, summerLoad: sl },
  ];
  // Penn's own summer limit (4 cu a summer, Engineering's Enrollment page) is a
  // rule, not an approval, so it gets an ordinary scenario: the highest load
  // the student may take without a NEW approval (6.5 only when they said they
  // have it) with summers at the ceiling, no petitions, no placement exam.
  // The wrong fix is leaving the 4 cu summer inside "best", which then looked
  // like it depended on approvals it does not need.
  const freeLoad = under(approvedFigure !== null && approvedFigure > policy.loads.standard + EPS ? approvedFigure : policy.loads.standard);
  if (summerOk) {
    defs.push({
      id: "fullSummer",
      label: `${fmt(freeLoad)} cu a semester, summers at up to ${fmt(ceiling)} cu`,
      maxLoad: freeLoad,
      summer: true,
      summerLoad: ceiling,
    });
  }
  if (req.maxLoad !== undefined) {
    defs.push({
      id: "student",
      label: `${fmt(cap(req.maxLoad))} cu a semester${summerOk ? `, summers at ${fmt(sl)} cu` : ", no summer"}`,
      maxLoad: cap(req.maxLoad),
      summer: summerOk,
      summerLoad: sl,
    });
  }
  defs.push({
    id: "best",
    label: `${fmt(high)} cu${high > policy.loads.standard + EPS && loadIsApproved(high) ? " (already approved)" : ""}${summerOk ? `, summers at up to ${fmt(ceiling)} cu` : ""}, your advisor's approvals and the language placement exam`,
    maxLoad: high,
    summer: summerOk,
    summerLoad: ceiling,
  });
  const runs = defs.map((d) => {
    // "best" schedules its own course set; the others share the main one.
    const A = d.id === "best" ? bestA : mainA;
    // How far a schedule is from Penn's grid: pairs of grid courses taken in
    // the reverse of the grid's order weigh a thousand times a course in a
    // season the grid does not take it in.
    const gridMetric = (r: Run): number => {
      const at = [...r.placed].filter(([ci]) => gridSpots.has(ci)).map(([ci, t]) => ({ g: gridSpots.get(ci)!.g, t, season: gridSpots.get(ci)!.season }));
      let inversions = 0, offSeason = 0;
      for (const a of at) {
        if (seasonOf(terms[a.t]) !== a.season) offSeason++;
        for (const b of at) if (a.g < b.g && a.t > b.t) inversions++;
      }
      return inversions * 1000 + offSeason;
    };
    // A pin is the student's own word: it counts before the finish term.
    const score = (r: Run) => [r.unplaced.length, r.pinMisses.size, r.finishIdx] as const;
    const better = (x: Run, y: Run) => {
      const a = score(x), b = score(y);
      for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return a[i] < b[i];
      return false;
    };
    const lay = (A: Assign): Run => {
    // Two list orders; keep the one that finishes sooner (ties: the first).
    const first = runSchedule(A.items, A.cons, terms, d, policy, 0, seed, hardExtras);
    const second = A.cons.urgent.size ? runSchedule(A.items, A.cons, terms, d, policy, 1, seed, hardExtras) : first;
    let run = better(second, first) ? second : first;
    const late = new Map<number, number>();
    if (!run.unplaced.length && gridSpots.size > 0) {
      for (const it of A.items) {
        const senior = A.cons.next.has(it.ci) ||
          (!A.cons.linkedFrom.has(it.ci) && it.slots.some((s) => SENIOR_LABEL.test(A.ctx.slots[s].slot.label)));
        if (!senior) continue;
        for (let t = run.finishIdx; t > (run.placed.get(it.ci) ?? terms.length); t--) {
          if (seasonOf(terms[t]) === "summer") continue;
          const x = { ...hardExtras, floor: new Map([...late, [it.ci, t]]) };
          const moved = runSchedule(A.items, A.cons, terms, d, policy, 0, seed, x);
          if (better(run, moved)) continue;
          late.set(it.ci, t);
          run = moved;
          break;
        }
      }
    }
    if (gridSpots.size > 0 || gridShape) {
      // The grid-shaped schedules, in the order they are preferred, then the
      // plain one. One is kept only if it places everything the plain one does
      // and finishes no later: the grid never costs the student a semester.
      const shaped: Run[] = [];
      const variants: SchedExtras[] = [];
      if (gridShape || gridFloor.size > 0) {
        variants.push({
          ...hardExtras, grid: gridSpots, seasons: true, softCap: gridShape, floor: new Map([...gridFloor, ...late]),
        });
      }
      variants.push({ ...hardExtras, grid: gridSpots, seasons: true, floor: late });
      variants.push({ ...hardExtras, grid: gridSpots, floor: late });
      for (const x of variants) {
        shaped.push(runSchedule(A.items, A.cons, terms, d, policy, 0, seed, x));
        if (A.cons.urgent.size) shaped.push(runSchedule(A.items, A.cons, terms, d, policy, 1, seed, x));
      }
      // Among the schedules that place everything the plain one does and
      // finish no later, take the one that follows the grid best: fewest pairs
      // of grid courses taken in the reverse of the grid's order, then fewest
      // courses in a season other than the grid's. Ties go to the earlier
      // variant in the list, and the plain schedule is the last resort.
      let best = run;
      let bestMetric = Infinity;
      for (const r of [...shaped, run]) {
        if (better(run, r)) continue;
        const m = gridMetric(r);
        if (m < bestMetric) {
          best = r;
          bestMetric = m;
        }
      }
      run = best;
    }
    return run;
    };
    let run = lay(A);
    // Units the degree still owes after everything a requirement names are the
    // student's own electives. They take room in fall and spring like anything
    // else, so the finish is the term by whose end they fit: earlier terms
    // with space first, then as many more terms as it takes. No course codes
    // are made up for them.
    const fillElectives = () => {
      const electives: { t: number; cu: number }[] = [];
      let owed = toFloor - A.st.totalCredits();
      const electiveTerms: string[] = [];
      if (owed > EPS && !run.unplaced.length) {
        const load = seed.slice();
        for (const it of A.items) {
          const t = run.placed.get(it.ci);
          if (t !== undefined) load[t] += it.course.credits;
        }
        // Past the planned horizon the terms simply go on: a finish a year
        // beyond it is still a truer answer than none.
        for (let t = 0; t < terms.length + 2 * HORIZON && owed > EPS; t++) {
          if (t === terms.length + electiveTerms.length) electiveTerms.push(nextTerm(electiveTerms.at(-1) ?? terms.at(-1)!));
          const term = t < terms.length ? terms[t] : electiveTerms[t - terms.length];
          if (seasonOf(term) === "summer") continue;
          const max = Math.min(d.maxLoad, hardExtras.termMax?.get(t) ?? d.maxLoad);
          const cu = Math.min(owed, max - (load[t] ?? 0));
          if (cu <= EPS) continue;
          electives.push({ t, cu });
          owed -= cu;
        }
      }
      const last = Math.max(run.finishIdx, ...electives.map((e) => e.t));
      return { electives, electiveTerms, owed, last };
    };
    const finishOf = () => {
      const { electives, electiveTerms, owed, last } = fillElectives();
      const finishTerm = run.unplaced.length || (electives.length && owed > EPS)
        ? null
        : last >= terms.length
        ? electiveTerms[last - terms.length]
        : (last >= 0 ? terms[last] : req.currentTerm);
      return { electives, last, finishTerm };
    };
    const meets = (finishTerm: string | null) =>
      finishTerm !== null && (req.targetTerm === undefined || finishTerm <= req.targetTerm);
    // The guessed orders (language levels, a project in two numbers) are
    // taken where a schedule that keeps them ends no later.
    let used = A;
    if (A.cons.soft) {
      const strict = { ...A, cons: buildConstraints(A.items, A.ctx, true) };
      const plain = run, was = finishOf().finishTerm;
      // A schedule that already has the guessed orders needs no second pass.
      const next = (t: number) => {
        let u = t + 1;
        while (u < terms.length && seasonOf(terms[u]) === "summer") u++;
        return u;
      };
      const kept = [...strict.cons.preds].every(([ci, ps]) =>
        [...ps].every((p) => !plain.placed.has(ci) || !plain.placed.has(p) || plain.placed.get(p)! < plain.placed.get(ci)!)
      ) && [...strict.cons.next].every(([a, b]) =>
        !plain.placed.has(a) || !plain.placed.has(b) ||
        (seasonOf(terms[plain.placed.get(a)!]) === "fall" && plain.placed.get(b) === next(plain.placed.get(a)!))
      );
      if (kept) used = strict;
      else {
        run = lay(strict);
        const now = finishOf().finishTerm;
        const pinsKept = [...run.pinMisses.keys()].every((ci) => plain.pinMisses.has(ci));
        if (pinsKept && run.unplaced.length <= plain.unplaced.length && (was === null || (now !== null && now <= was))) used = strict;
        else run = plain;
      }
    }
    const { electives, last, finishTerm } = finishOf();
    const scenario: Scenario = {
      id: d.id, label: d.label, maxLoad: d.maxLoad, summer: d.summer, finishTerm, meetsTarget: meets(finishTerm),
    };
    const out = {
      scenario,
      run,
      electives,
      cons: used.cons,
      // Put the courses in a sensible order, inside the term the plan already
      // ends in. Only the schedules the student is shown pay for it.
      tidy() {
        if (tidyControl.off) return;
        tidyStats.schedules++;
        const known = policy.sequences.knownOrder, together = policy.sequences.knownTogether;
        const movable = mayMoveLater(run, used, known);
        const check = tidyCheck(run, used, terms, d, seed, hardExtras, known, together, req.targetTerm, movable);
        const snapshot = () => ({ placed: new Map(run.placed), finishIdx: run.finishIdx });
        const restore = (s: ReturnType<typeof snapshot>) => {
          run.placed.clear();
          for (const [ci, t] of s.placed) run.placed.set(ci, t);
          run.finishIdx = s.finishIdx;
        };
        const start = check();
        /** Whether the schedule as it stands breaks nothing the untidied one
         *  kept, and ends no later. */
        const safe = (): string | null => {
          const { finishTerm: now } = finishOf();
          if (finishTerm !== null && (now === null || now > finishTerm)) return "finish";
          return worseThan(start, check());
        };
        const step = (name: TidyStep, change: () => void) => {
          const s = snapshot();
          change();
          const why = safe();
          if (why === null) return;
          restore(s);
          tidyStats[name]++;
          const kind = why.split(":")[0];
          tidyStats.reasons[kind] = (tidyStats.reasons[kind] ?? 0) + 1;
        };
        // The passes are told what the check will hold them to: orders now in
        // place stay, and what lands by the student's target stays by it.
        const preds = new Map(used.cons.preds);
        for (const a of used.items) {
          for (const b of used.items) {
            const x = run.placed.get(a.ci), y = run.placed.get(b.ci);
            if (a.ci === b.ci || x === undefined || y === undefined || x >= y || !comesBefore(a.course, b.course, known)) continue;
            preds.set(b.ci, new Set([...(preds.get(b.ci) ?? []), a.ci]));
          }
        }
        const held = { ...used, cons: { ...used.cons, preds } };
        const bounds: SchedExtras = { ...hardExtras };
        bounds.due = new Map();
        if (req.targetTerm !== undefined) {
          const by = terms.filter((t) => t <= req.targetTerm!).length - 1;
          for (const [ci, t] of run.placed) if (t <= by) bounds.due.set(ci, by);
        }
        for (const it of used.items) {
          const t = run.placed.get(it.ci);
          if (t !== undefined && !movable.has(it.ci) && isFoundation(it, used)) bounds.due.set(it.ci, t);
        }
        // Each step is judged alone, so one bad one does not cost the others.
        step("layout", () => relayout(run, held, terms, d, seed, bounds, gridSpots, known, together, last));
        step("defer", () => deferSenior(run, held, terms, d, seed, bounds, known, finishOf().last));
        // Judged against the schedule as the passes left it, so the seminar
        // does not undo what they put right.
        let laid = check();
        const ends = finishOf().finishTerm;
        const kept = () => {
          const { finishTerm: now } = finishOf();
          if (ends !== null && (now === null || now > ends)) return false;
          const now_ = check();
          return worseThan(laid, now_) === null && worseThan(start, now_) === null;
        };
        writingEarly(run, used, terms, d, seed, hardExtras, gridSpots, kept);
        laid = check();
        foundationEarly(run, used, terms, seed, hardExtras, kept);
        const after = finishOf();
        out.electives = after.electives;
        scenario.finishTerm = after.finishTerm;
        scenario.meetsTarget = meets(after.finishTerm);
      },
    };
    return out;
  });

  const byId = (id: Scenario["id"]) => runs.find((r) => r.scenario.id === id);
  // What may be drawn as THE plan. "best" leans on approvals and a placement
  // exam nobody granted, so it is chosen only when the student asks to see it
  // (assumeApprovals). An ordinary scenario is eligible when its load needs no
  // new approval: at most the standard load, a load the student reports they
  // have, or the load they themselves asked for. The "approved" scenario at
  // 6.5 is therefore eligible only when 6.5 is a stated fact. The wrong fix is
  // letting best win whenever it is the only one that meets the target: that
  // wrote a schedule resting on double counts no Penn page supports into the
  // student's table as if it were a plan he could follow.
  const eligible = runs.filter((r) => {
    const id = r.scenario.id;
    if (id === "best") return req.assumeApprovals === true;
    if (id === "student") return true;
    return r.scenario.maxLoad <= policy.loads.standard + EPS || loadIsApproved(r.scenario.maxLoad);
  });
  const order: Scenario["id"][] = ["student", "standard", "summer", "fullSummer", "approved", "best"];
  const inOrder = order.map((id) => eligible.find((r) => r.scenario.id === id)).filter((r): r is NonNullable<typeof r> => !!r);
  const missed = (r: (typeof runs)[number]) => r.run.pinMisses.size;
  // A later scenario that keeps more of the pins is taken where it ends no
  // later than the first one that meets the target.
  const meeting = inOrder.filter((r) => r.scenario.meetsTarget);
  let chosenRun = meeting.filter((r) => r.scenario.finishTerm! <= meeting[0].scenario.finishTerm!)
    .sort((a, b) => missed(a) - missed(b))[0];
  if (!chosenRun) {
    const finished = eligible.filter((r) => r.scenario.finishTerm !== null);
    const pool = finished.length ? finished : eligible;
    chosenRun = pool.slice().sort((a, b) => {
      if (finished.length) {
        const fa = a.scenario.finishTerm!, fb = b.scenario.finishTerm!;
        if (fa !== fb) return fa < fb ? -1 : 1;
        if (missed(a) !== missed(b)) return missed(a) - missed(b);
      } else if (a.run.placed.size !== b.run.placed.size) {
        return b.run.placed.size - a.run.placed.size;
      }
      return a.scenario.maxLoad - b.scenario.maxLoad || order.indexOf(a.scenario.id) - order.indexOf(b.scenario.id);
    })[0];
  }
  chosenRun.tidy();
  // "What could be done by the target" reads the best case's schedule too.
  if (req.targetTerm !== undefined) {
    const best = runs.find((r) => r.scenario.id === "best");
    if (best && best !== chosenRun) best.tidy();
  }
  const chosen = chosenRun.scenario;
  const A = chosen.id === "best" ? bestA : mainA;
  const { items } = A, cons = chosenRun.cons;
  const chosenSlots = A.ctx.slots;
  const chosenCredits = A.st.totalCredits();
  const unfilled = [...unfilledOf(A.ctx, A.st), ...onRecord];

  const label = (si: number) => `${chosenSlots[si].slot.degreeLabel} · ${chosenSlots[si].slot.label}`;
  // A course that fills two slots only a petition pair joins (judged by the
  // standing policy, not the best-case variant) needs an advisor's yes.
  // A pair the advisor granted is no longer a petition; one refused is never
  // planned, so it cannot appear either.
  const petitionPairsOf = (it: Item, slotList: SlotInfo[] = chosenSlots): [number, number][] => {
    const out: [number, number][] = [];
    for (let i = 0; i < it.slots.length; i++) {
      for (let j = i + 1; j < it.slots.length; j++) {
        const a = slotList[it.slots[i]].slot, b = slotList[it.slots[j]].slot;
        if (a.degreeId !== b.degreeId || policy.withinDegree(a, b)) continue;
        if (grantedKeys.has(skey(a, b)) || deniedKeys.has(skey(a, b))) continue;
        if (policy.petitionPairs(a, b) || policy.petitionPairs(b, a)) out.push([it.slots[i], it.slots[j]]);
      }
    }
    return out;
  };
  const outFor = (it: Item): PlannedCourseOut => {
    const check = it.course.synthetic || noOfferingData(it.course);
    const approval: Approval = petitionPairsOf(it).length ? "petition" : check ? "check" : "automatic";
    const out: PlannedCourseOut = {
      code: it.course.code,
      title: it.course.title,
      credits: it.course.credits,
      countsToward: it.slots.map(label),
      slotIds: it.slots.map((si) => chosenSlots[si].slot.id),
      approval,
    };
    if (approval === "petition") out.note = "counting it twice in one degree needs your advisor's approval";
    else if (it.course.synthetic) out.note = "not in the catalogue data; check it is offered";
    else if (check) out.note = "no offering data; the term is a guess";
    // Part I with Part II behind the student: the audit still asks for it, and
    // often an advisor will not. Say so rather than plan it silently.
    const part = it.course.part;
    if (!out.note && part && it.course.aliases.some((a) => (takenParts.get(`${a.subject}|${part.base}`) ?? 0) > part.part)) {
      out.note = "you have already taken the next course in this sequence; ask your advisor whether you still need this one";
    }
    const c = it.course;
    if (!out.note && pastPlacement(c, taken)) {
      out.note = `you have taken higher ${c.subject} courses; ask your advisor whether placement credit covers this one`;
    }
    if (!out.note && /\bthesis\b/i.test(c.title)) out.note = "a senior thesis usually needs a faculty supervisor; confirm before registering";
    if (!out.note && (c.subject === "GREK" || c.subject === "LATN") && c.num >= 2000 && ![...taken].some((k) => k.startsWith(c.subject))) {
      out.note = "this course expects you to read the language already";
    }
    return out;
  };
  const schedule: PlannedTermOut[] = [];
  const termOf = new Map<number, number>();
  for (const [ci, t] of chosenRun.run.placed) termOf.set(ci, t);
  for (let t = 0; t < terms.length; t++) {
    const here = items.filter((i) => termOf.get(i.ci) === t);
    // A term with registered courses and nothing new still appears, so the
    // phone and the explanation see its full load.
    if (!here.length && !(seed[t] > EPS)) continue;
    schedule.push({
      term: terms[t],
      courses: here.map(outFor),
      credits: here.reduce((s, i) => s + i.course.credits, 0),
      ...(seed[t] > EPS ? { registeredCredits: seed[t] } : {}),
    });
  }

  // ---- notes -------------------------------------------------------------
  const notes: string[] = [];
  notes.push(...choiceNotes.slice(0, 4));
  const saved = remainingCreditsWithoutOverlap - chosenCredits;
  if (saved > EPS) notes.push(`counting courses toward both degrees saves ${fmt(Math.round(saved * 100) / 100)} cu`);
  const byCi = new Map(items.map((i) => [i.ci, i]));
  // What "best" leans on, named exactly, so the explanation can say it.
  const bestAssumptions = (): string[] => {
    const out: string[] = high <= policy.loads.standard + EPS || loadIsApproved(high) ? [] : [`${fmt(high)} cu semesters, which need approval`];
    if (chosen.summer) out.push(`summer courses, up to ${fmt(ceiling)} cu a summer${req.degrees.some((d) => d.college === "EU") ? " (Engineering's limit, 2 per session)" : ""}`);
    for (const it of items) {
      for (const [i, j] of petitionPairsOf(it)) {
        out.push(`your advisor approving ${it.course.code} for both ${label(i)} and ${label(j)}`);
      }
    }
    if (placesOut) out.push("you place out of the language requirement with Penn's placement exam");
    return out;
  };
  for (const [a, b] of cons.next) {
    const ta = termOf.get(a), tb = termOf.get(b);
    if (ta === undefined || tb === undefined) continue;
    const sl = byCi.get(a)!.slots.map((s) => chosenSlots[s].slot.label).find((l) => /#\s*1\b/.test(l)) ?? "sequence";
    const name = sl.replace(/#\s*1\b/, "").trim().toLowerCase();
    notes.push(`${byCi.get(a)!.course.code} goes in ${termLabel(terms[ta])} and ${byCi.get(b)!.course.code} in ${termLabel(terms[tb])} (${name} runs fall to spring)`);
    if (!policy.sequences.isSequencePair(byCi.get(a)!.course.code, byCi.get(b)!.course.code)) {
      notes.push(`check with your department that ${byCi.get(a)!.course.code} and ${byCi.get(b)!.course.code} are the two halves of one ${name || "senior project"}`);
    }
  }
  // Within-degree double counts that rest on a template block matched only by
  // title (possibly another catalog year of the same block).
  {
    const loose = new Map<string, string>(); // degree label -> program
    for (const it of items) {
      for (let i = 0; i < it.slots.length; i++) {
        for (let j = i + 1; j < it.slots.length; j++) {
          const a = chosenSlots[it.slots[i]].slot, b = chosenSlots[it.slots[j]].slot;
          if (a.degreeId !== b.degreeId) continue;
          const pa = a.pack, pb = b.pack;
          if (!pa || !pb || (pa.exact && pb.exact)) continue;
          if (!loose.has(a.degreeLabel)) loose.set(a.degreeLabel, (pa.exact ? pb : pa).program);
        }
      }
    }
    if (loose.size > 0) {
      const labels = [...loose.keys()].join(" and ");
      const programs = [...new Set(loose.values())].join("/");
      notes.push(
        `double counting inside ${labels} follows Penn's current template for ${programs}; your catalog year's rules may differ, so confirm with your advisor`,
      );
    }
  }
  if (capstoneBySeniorDesign) {
    notes.push("Wharton counts your engineering senior design project as its senior capstone; if your audit still shows the capstone open, ask your Wharton advisor to record it");
  }
  if (cons.hasCapstoneRule) {
    notes.push("fundamentals and leadership courses are placed before the Wharton capstone (rule for capstones from fall 2027)");
  }
  for (const t of schedule) {
    if (t.registeredCredits === undefined) continue;
    notes.push(`${termLabel(t.term)} already has ${fmt(t.registeredCredits)} cu registered; the plan adds ${fmt(Math.round(t.credits * 100) / 100)} cu there`);
  }
  const noData = items.filter((i) => noOfferingData(i.course)).length;
  if (noData) notes.push(`${noData} course${noData === 1 ? " had" : "s had"} no offering data; their terms are a guess`);
  if (chosenRun.run.unplaced.length) {
    // Never without the reason: a bare "could not be placed" tells the
    // student nothing they can act on.
    const missing = new Set(chosenRun.run.unplaced);
    const why = new Map<string, string[]>();
    for (const ci of chosenRun.run.unplaced) {
      const item = items.find((i) => i.ci === ci);
      const c = item?.course ?? courses[ci];
      const waits = [...(A.cons.preds.get(ci) ?? [])].filter((p) => missing.has(p));
      const reason = summerOnly(c) && !chosen.summer
        ? "it is only listed in summer terms and this plan has no summers"
        : waits.length
        ? `it comes after ${waits.map((p) => courses[p].code).join(" and ")}, which could not be placed`
        : `no semester it is offered in has room at ${fmt(chosen.maxLoad)} cu`;
      why.set(reason, [...(why.get(reason) ?? []), c.code]);
    }
    for (const [reason, codes] of why) {
      notes.push(`${codes.join(", ")} could not be placed in the next ${HORIZON} terms: ${reason}; ask your advisor`);
    }
  }
  for (const p of pinInfo) {
    const where = termLabel(p.term);
    const placedAt = p.ci === undefined ? undefined : chosenRun.run.placed.get(p.ci);
    if (p.why) notes.push(`could not put ${p.code} in ${where}: ${p.why}`);
    else if (p.ci !== undefined && placedAt === p.idx) notes.push(`${p.code} is in ${where}, as you asked`);
    else if (p.ci !== undefined && placedAt === undefined && !chosenRun.run.unplaced.includes(p.ci) && !items.some((i) => i.ci === p.ci)) {
      const listed = chosenSlots.find((x) =>
        x.slot.anyOf.some((e) => e.kind === "courses" && e.codes.some((c) => canon(normalizeCode(c)) === canon(p.code)))
      );
      notes.push(listed
        ? `could not put ${p.code} in ${where}: the plan meets ${listed.slot.label.trim() || listed.slot.blockTitle} another way`
        : `${p.code} is not needed for any open requirement, so it was not scheduled in ${where}`);
    } else if (p.ci !== undefined) {
      const reason = chosenRun.run.pinMisses.get(p.ci) ?? "it did not fit";
      notes.push(`could not put ${p.code} in ${where} (${reason})${placedAt !== undefined ? `; it is in ${termLabel(terms[placedAt])}` : ""}`);
    }
  }
  for (const [idx, cu] of hardExtras.termMax ?? []) {
    const have = seed[idx];
    notes.push(have > cu + EPS
      ? `${termLabel(terms[idx])} already has ${fmt(have)} cu registered, above your ${fmt(cu)} cu limit, so nothing was added there`
      : `${termLabel(terms[idx])} is held to ${fmt(cu)} cu, as you asked`);
  }
  if (req.targetTerm !== undefined) {
    if (chosen.meetsTarget) {
      if (chosen.id === "best") {
        notes.push(`this fits by ${termLabel(req.targetTerm)} only in the best case, whose assumptions follow`);
      } else if (chosen.id === "approved") {
        notes.push(loadIsApproved(chosen.maxLoad)
          ? `this fits by ${termLabel(req.targetTerm)} only with ${fmt(chosen.maxLoad)} cu semesters`
          : `this fits by ${termLabel(req.targetTerm)} only with ${fmt(chosen.maxLoad)} cu semesters, which need approval`);
      }
      else if ((chosen.id === "summer" || chosen.id === "fullSummer") && chosen.summer) notes.push(`this fits by ${termLabel(req.targetTerm)} only with summer courses`);
    } else if (chosen.finishTerm) {
      notes.push(`this does not fit by ${termLabel(req.targetTerm)}; the earliest finish is ${termLabel(chosen.finishTerm)} at ${fmt(chosen.maxLoad)} cu a semester${chosen.summer ? " with summer courses" : ""}`);
    } else {
      notes.push(`this does not fit by ${termLabel(req.targetTerm)} or within ${HORIZON} terms`);
    }
  }
  if (req.maxLoad !== undefined && chosen.id !== "student") {
    const stu = byId("student")!.scenario;
    notes.push(stu.finishTerm
      ? `at ${fmt(req.maxLoad)} cu a semester the plan finishes in ${termLabel(stu.finishTerm)}`
      : `at ${fmt(req.maxLoad)} cu a semester the plan does not fit in ${HORIZON} terms`);
  }
  if (chosen.id === "best") notes.push(`best case assumes ${bestAssumptions().join("; ")}`);
  const used = schedule.some((t) => t.courses.length > 0 && seasonOf(t.term) === "summer");
  if (used) notes.push("summer terms are used");

  // Loads above the standard one are never automatic, whichever scenario was
  // chosen (a student's own "I can do 7" included), so the plan says who has
  // to say yes. Course approvals stay as they are.
  if (approvedFigure !== null) notes.push(loadYes !== null ? `your advisor approved ${fmt(approvedFigure)} cu a semester` : `you said you are approved for ${fmt(approvedFigure)} cu a semester`);
  if (chosen.maxLoad > policy.loads.standard + EPS && !loadIsApproved(chosen.maxLoad)) {
    notes.push(chosen.maxLoad > policy.loads.approved + EPS
      ? `${fmt(chosen.maxLoad)} cu a semester is above Penn's ${fmt(policy.loads.approved)} cu limit for dual-degree students and needs special permission`
      : policy.loads.approvalNote(req.degrees.map((d) => d.college), chosen.maxLoad));
  }

  // The 46 cu floor (Engineering's Dual Degrees page, 2026-11-26). Known
  // limit: no filler courses are added to the schedule, so when the floor
  // binds the finish term can be optimistic; the plan only says how many
  // more cu of any courses are owed.
  if (floor && sofar.length) {
    const have = Math.max(...sofar);
    const short = Math.round((floor.cu - (have + chosenCredits)) * 100) / 100;
    if (short > EPS) {
      unfilled.push({
        slotId: "policy|totalFloor",
        degreeLabel: floor.degree,
        label: `${floor.cu} cu minimum`,
        reason: `${fmt(short)} more cu of any courses are needed: ${floor.reason}`,
      });
      notes.push(`the plan ends at ${fmt(Math.round((have + chosenCredits) * 100) / 100)} cu; ${floor.reason}, so ${fmt(short)} more cu of any courses are needed`);
      if (chosen.finishTerm && chosenRun.electives.length) {
        notes.push(
          `the finish term counts those electives: they go in the room left at ${fmt(chosen.maxLoad)} cu a semester, finishing in ${termLabel(chosen.finishTerm)}`,
        );
      }
    }
  }

  // Penn Labs' prerequisites field is empty for most language courses, so the
  // prerequisite pass cannot tell that SPAN 0200 is not a first course. A
  // course from level 200 up, chosen for the language requirement by a
  // student with nothing in that subject behind them, depends on placement.
  const takenSubjects = new Set([...taken].map((k) => parseAlias(k).subject));
  const langNoted = new Set<string>();
  for (const it of items) {
    if (!termOf.has(it.ci)) continue;
    if (!it.slots.some((si) => chosenSlots[si].slot.group === "wharton.language")) continue;
    const c = it.course;
    if (!Number.isFinite(c.num) || c.num % 1000 < 200 || takenSubjects.has(c.subject)) continue;
    if (langNoted.has(c.code)) continue;
    langNoted.add(c.code);
    notes.push(`${c.code} assumes you place into it with Penn's language placement exam; otherwise start with ${c.subject} 0100 (or the first course in the sequence)`);
  }
  if (!schedule.some((t) => t.courses.length > 0) && chosenCredits <= EPS && unfilled.length === 0) {
    notes.push("nothing is left to plan");
  }

  // What a scenario still depends on someone else granting, or on an
  // assumption, built from the same facts the notes use. Empty when it depends
  // on nothing. A 4 cu summer is Penn's own limit, not an approval, so it is
  // not listed here.
  const colleges = req.degrees.map((d) => d.college);
  const approvalsFor = (sc: Scenario, run: Run, Aa: { items: Item[]; ctx: Ctx }): string[] => {
    const out: string[] = [];
    const add = (text: string) => {
      const t = text.length > 80 ? `${text.slice(0, 79).trimEnd()}…` : text;
      if (!out.includes(t) && out.length < 8) out.push(t);
    };
    if (sc.maxLoad > policy.loads.standard + EPS && !loadIsApproved(sc.maxLoad)) {
      const who = sc.maxLoad > policy.loads.approved + EPS
        ? "special permission"
        : whoDecidesShort(colleges);
      add(`${fmt(sc.maxLoad)} cu semesters need ${who}`);
    }
    for (const it of Aa.items) {
      if (!run.placed.has(it.ci)) continue;
      for (const [i, j] of petitionPairsOf(it, Aa.ctx.slots)) {
        add(`${it.course.code} counted for both ${Aa.ctx.slots[i].slot.label.trim()} and ${Aa.ctx.slots[j].slot.label.trim()}`);
      }
    }
    if (sc.id === "best" && placesOut) add("placing out of the language requirement by Penn's placement exam");
    return out;
  };
  const approvals = approvalsFor(chosen, chosenRun.run, A);
  const bestRun = byId("best")!;
  const bestApprovals = approvalsFor(bestRun.scenario, bestRun.run, bestA);
  let bestCase: PlanResult["bestCase"];
  if (chosen.id !== "best" && bestRun.scenario.finishTerm !== null && bestApprovals.length > 0 &&
      (chosen.finishTerm === null || bestRun.scenario.finishTerm < chosen.finishTerm)) {
    bestCase = { finishTerm: bestRun.scenario.finishTerm, approvals: bestApprovals };
  }
  if (bestCase && req.targetTerm !== undefined && bestRun.scenario.meetsTarget && !chosen.meetsTarget) {
    notes.push(`${termLabel(req.targetTerm)} is reachable only if: ${bestApprovals.join("; ")}; the schedule shown does not assume them. Say "assume the approvals" to see that plan.`);
  }

  // ---- questions for the advisor ----------------------------------------
  // One for everything the best case leans on that nobody has granted, plus
  // every one already answered that still applies, so the phone can show the
  // answer and let it change. Ids are built from degree, course and slot ids
  // only: the same audits give the same ids, with no index or randomness.
  const clip = (t: string, n: number) => (t.length > n ? `${t.slice(0, n - 1).trimEnd()}…` : t);
  const advisorQuestions: AdvisorQuestion[] = [];
  const ask = (q: Omit<AdvisorQuestion, "answer">) => advisorQuestions.push({ ...q, id: q.id.slice(0, 200), answer: answers.get(q.id) ?? null });
  for (const c of candidates) {
    ask({
      id: c.id,
      kind: "doubleCount",
      question: `Can ${c.code} count toward both ${clip(c.a.label.trim(), 60)} and ${clip(c.b.label.trim(), 60)} in my ${clip(c.a.degreeLabel, 40)} degree?`,
      detail: clip(c.saves > EPS ? `saves ${fmt(c.saves)} cu` : "lets one course fill both", 140),
    });
  }
  for (const d of placementDegrees) {
    const need = langAll.filter((s) => s.degreeId === d).reduce((n, s) => n + s.need, 0);
    ask({
      id: `placement:language:${d}`,
      kind: "placement",
      question: "Can I meet the foreign language requirement by Penn's placement exam, and how do I arrange it?",
      detail: clip(`saves ${fmt(need)} ${langAll.some((s) => s.degreeId === d && s.unit === "courses") ? "course" + (need === 1 ? "" : "s") : "cu"}`, 140),
    });
  }
  {
    const loadId = `load:${fmt(policy.loads.approved)}`;
    const freeFinish = runs
      .filter((r) => ["standard", "summer", "fullSummer"].includes(r.scenario.id) && r.scenario.finishTerm !== null)
      .map((r) => r.scenario.finishTerm!).sort()[0] ?? null;
    const appr = byId("approved")?.scenario.finishTerm ?? null;
    // Not asked of a student who said they will take less than that load.
    const helps = !loadIsApproved(policy.loads.approved) && !loadNo && under(policy.loads.approved) >= policy.loads.approved && appr !== null && (freeFinish === null || appr < freeFinish);
    if (helps || answers.has(loadId)) {
      ask({
        id: loadId,
        kind: "load",
        question: `Can I get approval to take ${fmt(policy.loads.approved)} cu a semester, which ${whoDecidesLong(colleges)}?`,
        detail: clip(`lets you take ${fmt(policy.loads.approved)} cu a semester`, 140),
      });
    }
  }
  advisorQuestions.length = Math.min(advisorQuestions.length, 12);
  for (const n of grantedNotes) notes.push(n);
  if (placementConfirmed.length) notes.push("your advisor confirmed you place out of the foreign language requirement");

  // Summer terms are placed from the most recent summer listing Penn Labs
  // published, which is a past summer; say so, because a course can run in
  // summer 2026 and not in summer 2027.
  {
    const plannedSummer = schedule.find((t) => t.courses.length > 0 && seasonOf(t.term) === "summer");
    const listed = catalog.semesters.filter((x) => /B$/.test(x)).sort().pop();
    if (plannedSummer && listed) {
      notes.push(`summer courses are placed from Penn's summer ${listed.slice(0, 4)} listing; check summer ${plannedSummer.term.slice(0, 4)}'s when it is published`);
    }
  }

  // ---- coverage ----------------------------------------------------------
  // Counts only, per degree in request order, for the chosen assignment and
  // the schedule actually returned. A slot is filled by a course that is
  // PLACED (a chosen course the horizon could not place fills nothing), or by
  // a stated fact: a waive (the student's, or an advisor's yes on placement),
  // the capstone met by senior design, or, in the best case, the placement
  // exam it assumes. Slots a registered or in-progress course already meets
  // are not open in the audit, so they are not counted at all. The phone
  // turns these counts into its figure; its own rule-matching cannot reach
  // 100 (several-course rules, credit rows, waived slots, parent rows).
  // `limit` keeps only courses placed in a term <= it (the target). A slot
  // missing from the assignment's own slot list was dropped by the best case
  // because it assumes the placement exam; it counts as filled, so the best
  // case is counted against the SAME slot set (the entry's denominator).
  const filledIn = (Aa: { items: Item[]; ctx: Ctx }, run: Run, d: Degree, limit?: string): number => {
    const cov = Aa.ctx.slots.map(() => 0);
    for (const it of Aa.items) {
      const t = run.placed.get(it.ci);
      if (t === undefined || (limit !== undefined && terms[t] > limit)) continue;
      for (const si of it.slots) cov[si] += unit(Aa.ctx, it.ci, si);
    }
    const idx = new Map(Aa.ctx.slots.map((x) => [x.slot.id, x.idx] as [string, number]));
    let n = 0;
    for (const x of d.slots) {
      if (!(x.need > EPS)) continue;
      const si = idx.get(x.id);
      if (waive.has(x.id) || policy.capstoneRule.satisfiedBySeniorDesign(x, req.degrees)) n++;
      // Missing from the assignment only because the best case assumes the
      // placement exam. A requirement left for the advisor is not filled.
      else if (si === undefined) n += Aa.ctx === bestCtx && x.group === "wharton.language" && dropForBest.has(x.degreeId) ? 1 : 0;
      else if (cov[si] >= x.need - EPS) n++;
    }
    return n;
  };
  const placedAll = chosenRun.run.unplaced.length === 0 && chosen.finishTerm !== null;
  const bestRunForCov = chosen.id === "best" ? chosenRun : byId("best")!;
  const bestAForCov = chosen.id === "best" ? A : bestA;
  const coverage: DegreeCoverage[] = req.degrees.map((d) => {
    const slotCount = d.slots.filter((x) => x.need > EPS && !overtaken.has(x.id)).length;
    // A degree still short of its course units is not covered, whatever its
    // requirements say: one slot is held back so no figure reads as done.
    const short = unfilled.some((u) =>
      u.slotId === "policy|totalFloor" && (u.degreeLabel === d.label || u.degreeLabel === "both degrees")
    );
    const most = short && slotCount > 0 ? slotCount - 1 : slotCount;
    const filled = Math.min(most, filledIn(A, chosenRun.run, d));
    const rowAgainst = unfilled.some((u) => u.degreeLabel === d.label || u.degreeLabel === "both degrees");
    const out: DegreeCoverage = { degreeId: d.id, slots: slotCount, filled, complete: filled === slotCount && !rowAgainst && placedAll };
    if (req.targetTerm !== undefined) {
      out.filledByTarget = Math.min(filled, filledIn(A, chosenRun.run, d, req.targetTerm));
      // Clamped up to the chosen figure so the two stay comparable.
      out.bestFilledByTarget = Math.min(most, Math.max(out.filledByTarget, filledIn(bestAForCov, bestRunForCov.run, d, req.targetTerm)));
    }
    return out;
  });

  return {
    ...(req.targetTerm !== undefined ? { targetTerm: req.targetTerm } : {}),
    coverage,
    remainingCredits: chosenCredits,
    remainingCreditsWithoutOverlap,
    scenarios: runs.map((r) => r.scenario),
    chosen: chosen.id,
    schedule,
    unfilled,
    petitions,
    approvals,
    ...(bestCase ? { bestCase } : {}),
    advisorQuestions,
    notes,
  };
}
