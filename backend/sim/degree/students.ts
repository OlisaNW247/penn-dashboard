// Invented students. Every value comes from the seed, so a student id is a
// reproduction recipe. No real student's data is used anywhere: the fixture
// tier starts from the synthetic audits in test/fixtures, the pack tier from
// Penn's published program templates, and both invent the record.

import { readFileSync } from "node:fs";

import {
  type Audit, type AuditBlock, type AuditRule, type Catalog, eligibility, ensureDetails, hasOptions, loadAttributes,
  loadLists, newCatalog, norm, numberOf, ODD_TITLE, type Options, readOptions, sequencePart, subjectOf, twins,
} from "./catalogIndex.ts";
import type { RawPack } from "./graduation.ts";

export const CURRENT_TERM = "202630";
const NEXT_TERM = "202710";
const PAST_TERMS = ["202230", "202310", "202330", "202410", "202430", "202510", "202530", "202610"];
export const PENN_DATA =
  "https://raw.githubusercontent.com/OlisaNW247/penn-dashboard/94f31d7f8b991ce7fb2e91be3f588a8e00d5c0df";

export interface Intent {
  targetTerm: string | null;
  maxLoad: number | null;
  allowSummer: boolean | null;
  waive: string[];
  pins?: { code: string; term: string }[];
  termLoads?: { term: string; maxCu: number }[];
  avoid: string[];
  prefer: string[];
}

export interface Truth {
  taken: string[];
  inProgress: string[];
  registered: Record<string, string[]>;
  /** "degreeId|blockId|ruleId" -> the courses that satisfied the rule. */
  satisfiedBy: Record<string, string[]>;
  traps: string[];
}

/** Options for the runs that fix who the student is. */
export interface Forced {
  codes?: string[];
  progress?: number;
  /** A brand-new student: nothing taken, registered or asked for. */
  fresh?: boolean;
}

export interface Student {
  id: string;
  seed: number;
  tier: "fixture" | "pack";
  description: string;
  structured: {
    audits: { degreeId: string; label: string; audit: Audit }[];
    history: Record<string, string[]>;
    currentTerm: string;
  };
  intent: Intent;
  truth: Truth;
}

export function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// ---------------------------------------------------------------------------
// Sources
// ---------------------------------------------------------------------------

export interface Sources {
  catalog: Catalog;
  fixture: Record<string, Audit>;
  /** Pack code -> the audit converted from it, with nothing taken. */
  packAudits: Record<string, { title: string; college: string; audit: PackAudit }>;
  /** The packs as published, for the graduation check's own reading. */
  packs: Record<string, RawPack>;
}

/** An audit converted from a pack keeps each "choose N of these" group, which
 *  the generator resolves per student (the audit shape has no such notion). */
type PackRuleNode = AuditRule & { pickGroups?: number };
type PackAudit = Audit;

interface PCourse {
  subject: string; number: string; numberEnd?: string; attributes?: string[];
  conditions?: unknown[]; historic?: boolean;
}
interface PRule {
  id: string; label: string; type: string; branch?: string; need?: { classes?: number; credits?: number };
  pick?: { groups: number; of: number }; courses?: PCourse[]; except?: PCourse[]; hidden?: boolean;
  children?: PRule[];
}
interface PBlock {
  reqId: string; type: string; code: string; title: string; rules: PRule[];
  overlays: { label?: string; need: number; unit: string; courses: PCourse[] }[];
}
interface Pack { code: string; title: string; goals: Record<string, string>; blocks: PBlock[] }

/** How many programs of each school the pack tier draws from. */
const PACK_PICKS: [string, number][] = [["EU", 7], ["AU", 8], ["WU", 6], ["NU", 2]];
const PACK_ALWAYS = ["CSCI-BSE-NCON", "MGMT-BS-GEN", "FNCS-BS"];

async function getJson(fetchImpl: typeof fetch, url: string): Promise<unknown> {
  const res = await fetchImpl(url);
  if (!res.ok) throw new Error(`no data: ${url} (${res.status})`);
  return await res.json();
}

export async function loadSources(fetchImpl: typeof fetch, everyProgram = false): Promise<Sources> {
  const fixture = JSON.parse(
    readFileSync(new URL("../../test/fixtures/degree-audits-synthetic.json", import.meta.url), "utf8"),
  ) as Record<string, Audit>;
  const catalog = newCatalog();
  await loadLists(catalog, fetchImpl);

  const index = await getJson(fetchImpl, `${PENN_DATA}/programs.json`) as {
    programs: { code: string; goals: Record<string, string> }[];
  };
  const codes = new Set<string>(PACK_ALWAYS);
  if (everyProgram) for (const p of index.programs) codes.add(p.code);
  else for (const [college, n] of PACK_PICKS) {
    // Minors are left out: a minor alone is not a degree anyone audits.
    const list = index.programs.filter((p) => p.goals.college === college && !/MINOR/.test(p.code))
      .map((p) => p.code).sort();
    for (let i = 0; i < n && i < list.length; i++) codes.add(list[Math.floor((i * list.length) / n)]);
  }
  const packs: Pack[] = [];
  for (const code of [...codes].sort()) {
    packs.push(await getJson(fetchImpl, `${PENN_DATA}/packs/${encodeURIComponent(code)}.json`) as Pack);
  }

  // Attributes every rule on either tier names.
  const attrs = new Set<string>();
  for (const audit of Object.values(fixture)) {
    walkAll(audit, (r) => readOptions(r).attributes.forEach((a) => attrs.add(a)));
    walkAll(audit, (r) => readOptions(r).notAttributes.forEach((a) => attrs.add(a)));
  }
  const walkPack = (r: PRule) => {
    for (const c of [...(r.courses ?? []), ...(r.except ?? [])]) c.attributes?.forEach((a) => attrs.add(a));
    r.children?.forEach(walkPack);
  };
  for (const p of packs) p.blocks.forEach((b) => b.rules.forEach(walkPack));
  await loadAttributes(catalog, fetchImpl, [...attrs]);
  // Penn Labs' search answers 400 to attribute codes holding a digit (AH18,
  // AEB7), so their members are only visible in course details. A fixed set of
  // subjects is read, so what the checker knows does not depend on which
  // students ran.
  const digit = [...attrs].filter((a) => /\d/.test(a));
  const subjects = new Set(digit.map((a) => a.startsWith("AH") ? "HIST" : "ENGL"));
  if (subjects.size) {
    await ensureDetails(catalog, fetchImpl, [...catalog.courses.keys()].filter((c) => subjects.has(subjectOf(c))));
  }

  const packAudits: Sources["packAudits"] = {};
  for (const p of packs) {
    const audit = convertPack(p, catalog);
    if (audit) packAudits[p.code] = { title: p.title, college: p.goals.college, audit };
  }

  // Cross-listings of every course an audit names (trap a needs them).
  const named = new Set<string>();
  for (const audit of [...Object.values(fixture), ...Object.values(packAudits).map((p) => p.audit)]) {
    walkAll(audit, (r) => readOptions(r).codes.forEach((c) => named.add(c)));
  }
  await ensureDetails(catalog, fetchImpl, named);
  const raw = Object.fromEntries(packs.map((p) => [p.code, p as unknown as RawPack]));
  return { catalog, fixture, packAudits, packs: raw };
}

export function walkAll(audit: Audit, f: (r: AuditRule, b: AuditBlock) => void): void {
  for (const b of audit.blocks) {
    const go = (r: AuditRule) => {
      f(r, b);
      (r.children ?? []).forEach(go);
    };
    b.rules.forEach(go);
  }
}

// ---------------------------------------------------------------------------
// Pack -> audit
// ---------------------------------------------------------------------------

const info = (id: string, label: string): AuditRule => ({
  id, label, status: "info", needCourses: null, needCredits: null, applied: [], advice: [], children: [],
});

function courseLines(list: PCourse[], cat: Catalog) {
  const codes: string[] = [];
  const ranges: string[] = [];
  const subjects: string[] = [];
  const attrs: string[] = [];
  for (const c of list) {
    if (c.historic) continue;
    if (c.conditions?.length) continue; // a condition the audit text cannot carry
    if (c.attributes?.length) {
      if (c.subject === "@" && /^@+$/.test(c.number)) attrs.push(...c.attributes);
      continue; // an attribute restricted to a subject has no audit sentence
    }
    if (c.numberEnd) {
      if (c.subject !== "@" && /^\d{4}$/.test(c.number) && /^\d{4}$/.test(c.numberEnd)) {
        ranges.push(`${c.subject} ${c.number}-${c.numberEnd}`);
      }
    } else if (c.number === "@") {
      if (c.subject !== "@") subjects.push(c.subject);
    } else if (c.subject !== "@") {
      codes.push(`${c.subject} ${c.number}`);
    }
  }
  return { codes, ranges, subjects, attrs };
}

function exclusionText(except: PCourse[], cat: Catalog): string | null {
  const l = courseLines(except, cat);
  const codes = [...l.codes];
  // The audit wording for an excluded range is unknown here, so it is spelled
  // out as the catalogue's courses inside it.
  for (const r of l.ranges) {
    const [subject, span] = r.split(" ");
    const [from, to] = span.split("-").map(Number);
    for (const c of [...cat.courses.keys()].sort()) {
      if (subjectOf(c) === subject && numberOf(c) >= from && numberOf(c) <= to) codes.push(c);
    }
  }
  const pieces: string[] = [];
  if (codes.length) pieces.push(codes.filter((c) => !c.includes("@")).join(", "));
  for (const a of l.attrs) pieces.push(`any course(s) with attribute ${a}`);
  for (const s of l.subjects) pieces.push(`any ${s} course(s)`);
  const body = pieces.filter(Boolean).join(" or ");
  return body ? `Note: This requirement may not be satisfied with ${body.replace(/^any/, "any")}` : null;
}

function convertRule(r: PRule, cat: Catalog, prefix: string): PackRuleNode | null {
  if (r.hidden || r.branch === "else") return null;
  if (r.type === "noncourse" || r.type === "complete" || r.type === "incomplete") return null;
  const id = `${prefix}-${r.id}`;
  const base: PackRuleNode = {
    id, label: r.label || "Requirement", status: "open", needCourses: null, needCredits: null,
    appliedCount: null, appliedCredits: null, applied: [], advice: [], adviceText: null, children: [],
  };
  if (r.type === "block" || r.type === "blocktype") {
    base.label = `${base.label} - See separate block`;
    return base;
  }
  if (r.type === "course") {
    const l = courseLines(r.courses ?? [], cat);
    base.advice = l.codes.map((code) => ({ code }));
    const kids: AuditRule[] = [];
    let n = 0;
    for (const x of l.ranges) kids.push(info(`${id}-i${n++}`, `Any ${x} course(s)`));
    for (const x of l.subjects) kids.push(info(`${id}-i${n++}`, `Any ${x} course(s)`));
    if (l.attrs.length) {
      kids.push(info(`${id}-i${n++}`, `Any course(s) with attribute ${[...new Set(l.attrs)].join(" or ")}`));
    }
    const not = r.except?.length ? exclusionText(r.except, cat) : null;
    if (not) kids.push(info(`${id}-i${n++}`, not));
    base.children = kids;
    if (r.need?.classes !== undefined) base.needCourses = r.need.classes;
    else if (r.need?.credits !== undefined) base.needCredits = r.need.credits;
    return base;
  }
  base.children = (r.children ?? []).map((c) => convertRule(c, cat, prefix)).filter((c): c is PackRuleNode => c !== null);
  if (base.children.length === 0) return null;
  if (r.type === "group" && r.pick) {
    base.pickGroups = r.pick.groups;
    base.needCourses = r.pick.groups;
  }
  return base;
}

function convertPack(p: Pack, cat: Catalog): PackAudit | null {
  const blocks: AuditBlock[] = [];
  for (const b of p.blocks) {
    if (b.type === "DEGREE") {
      blocks.push({ id: b.reqId, type: "DEGREE", title: b.title, rules: [] });
      continue;
    }
    const rules = b.rules.map((r) => convertRule(r, cat, b.reqId)).filter((r): r is PackRuleNode => r !== null);
    (b.overlays ?? []).forEach((o, i) => {
      const l = courseLines(o.courses ?? [], cat);
      if (!o.label || l.codes.length === 0) return;
      const id = `${b.reqId}-o${i}`;
      rules.push({
        id, label: o.label, status: "open", needCourses: null, needCredits: null, applied: [], advice: [],
        children: [info(`${id}-i`, `A course from the following list is required: ${l.codes.join(", ")}`)],
      });
    });
    blocks.push({ id: b.reqId, type: b.type, title: b.title, rules });
  }
  const g = p.goals;
  return {
    goals: {
      college: g.college, program: g.program ?? "", degree: g.degree, majors: g.major ? [g.major] : [],
      concentrations: g.conc ? [g.conc] : [], minors: g.minor ? [g.minor] : [], catalogYear: "202430",
    },
    blocks,
    courses: [],
  };
}

// ---------------------------------------------------------------------------
// The invented record
// ---------------------------------------------------------------------------

interface Leaf {
  degreeId: string;
  block: AuditBlock;
  rule: AuditRule;
  options: Options;
  /** Set for a rule whose advice courses are each required on their own. */
  perAdvice: boolean;
}

function clone<T>(x: T): T {
  return JSON.parse(JSON.stringify(x)) as T;
}

/** Picks which children of each "choose N" group this student is following.
 *  The others stay in the audit (the planner must choose too); the record is
 *  only invented for the followed ones. */
function resolvePicks(rules: PackRuleNode[], rng: () => number, notFollowed: WeakSet<AuditRule>): void {
  for (const r of rules) {
    const kids = (r.children ?? []) as PackRuleNode[];
    let followed = kids;
    if (r.pickGroups !== undefined) {
      const real = kids.filter((k) => k.status !== "info");
      const chosen = new Set(shuffle(real, rng).slice(0, Math.max(1, r.pickGroups)));
      followed = kids.filter((k) => k.status === "info" || chosen.has(k));
      for (const k of real) if (!chosen.has(k)) notFollowed.add(k);
      delete r.pickGroups;
    }
    resolvePicks(followed, rng, notFollowed);
  }
}

/** A "choose N" group with N followed children met is itself met. */
function settleChoices(rules: AuditRule[]): void {
  for (const r of rules) {
    const real = (r.children ?? []).filter((c) => c.status !== "info");
    settleChoices(real);
    if (r.needCourses != null && (r.advice?.length ?? 0) === 0 && real.length > r.needCourses &&
      real.filter((c) => c.status !== "open").length >= r.needCourses) r.status = "met";
  }
}

function shuffle<T>(list: T[], rng: () => number): T[] {
  const out = [...list];
  for (let i = out.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}
const pick = <T>(list: T[], rng: () => number): T => list[Math.floor(rng() * list.length)];
const int = (rng: () => number, lo: number, hi: number) => lo + Math.floor(rng() * (hi - lo + 1));

function leavesOf(degreeId: string, audit: Audit, notFollowed: WeakSet<AuditRule>): Leaf[] {
  const out: Leaf[] = [];
  for (const block of audit.blocks) {
    if (block.type === "DEGREE" || block.type === "N/A" || block.type === "CL_SYNTHETIC_BLOCK") continue;
    const go = (rule: AuditRule) => {
      if (notFollowed.has(rule)) return;
      if (rule.status === "info" || / - See /.test(rule.label) || /^Minimum Credits/i.test(rule.label)) return;
      if (/^Major Required|^Concentration Undeclared/i.test(rule.label)) return;
      const real = (rule.children ?? []).filter((c) => c.status !== "info");
      const options = readOptions(rule);
      const need = rule.needCourses != null || rule.needCredits != null;
      if (real.length > 0) {
        if ((rule.advice?.length ?? 0) > 0) out.push({ degreeId, block, rule, options, perAdvice: !need });
        real.forEach(go);
        return;
      }
      out.push({ degreeId, block, rule, options, perAdvice: false });
    };
    block.rules.forEach(go);
  }
  return out;
}

export function courseTitle(cat: Catalog, code: string): string {
  return cat.courses.get(code)?.title || code;
}
export function courseCredits(cat: Catalog, code: string): number {
  return cat.courses.get(code)?.credits ?? 1;
}

/** Catalogue courses a rule accepts, Penn's named ones first. */
function candidates(cat: Catalog, o: Options): { explicit: string[]; other: string[] } {
  let cache = candidateCache.get(cat);
  if (!cache) candidateCache.set(cat, cache = new Map());
  const key = JSON.stringify([
    [...o.codes], o.patterns, [...o.attributes], o.ranges, [...o.subjects], [...o.notCodes], [...o.notAttributes],
    [...o.notSubjects], [...o.notNumbers],
  ]);
  const hit = cache.get(key);
  if (hit) return hit;
  const explicit = [...o.codes].filter((c) => cat.courses.has(c)).sort();
  const other: string[] = [];
  if (o.patterns.length || o.attributes.size || o.ranges.length || o.subjects.size) {
    for (const [code, c] of cat.courses) {
      if (o.codes.has(code) || numberOf(code) >= 5000 || c.credits <= 0 || ODD_TITLE.test(c.title)) continue;
      // Nobody takes part II of a sequence without part I; only trap d does.
      if ((sequencePart(c.title)?.[1] ?? 0) > 1) continue;
      if (eligibility(cat, o, code) === "other") other.push(code);
    }
  }
  other.sort();
  const out = { explicit, other };
  cache.set(key, out);
  return out;
}
const candidateCache = new WeakMap<Catalog, Map<string, { explicit: string[]; other: string[] }>>();

export interface Plan0 {
  tier: "fixture" | "pack";
  description: string;
  audits: { degreeId: string; label: string; audit: Audit }[];
}

function baseAudits(tier: "fixture" | "pack", src: Sources, rng: () => number, notFollowed: WeakSet<AuditRule>, forced?: Forced): Plan0 {
  if (tier === "fixture") {
    const cs = { degreeId: "cs", label: "computer science", audit: clone(src.fixture.cs) };
    if (rng() < 0.4) return { tier, description: "BSE computer science", audits: [cs] };
    const roll = rng();
    let wh: Audit;
    let label: string;
    if (roll < 0.55) [wh, label] = [clone(src.fixture.whMgmt), "management"];
    else if (roll < 0.75) [wh, label] = [clone(src.fixture.whUndeclared), "wharton undeclared"];
    else {
      wh = clone(src.fixture.whUndeclared);
      const fin = clone(src.fixture.whFinance);
      wh.goals = fin.goals;
      wh.blocks = wh.blocks.filter((b) => b.type !== "MAJOR").concat(fin.blocks);
      for (const b of wh.blocks) b.rules = b.rules.filter((r) => !/^Major Required/i.test(r.label));
      label = "finance";
    }
    return {
      tier, description: `BSE computer science + Wharton ${label}`,
      audits: [cs, { degreeId: "wh", label, audit: wh }],
    };
  }
  const codes = Object.keys(src.packAudits).sort();
  const first = forced?.codes?.[0] ?? pick(codes, rng);
  const picks = forced?.codes ? [...forced.codes] : [first];
  if (!forced?.codes && rng() < 0.25) {
    const other = codes.filter((c) => src.packAudits[c].college !== src.packAudits[first].college);
    const second = pick(other, rng);
    if (second) picks.push(second);
  }
  return {
    tier,
    description: picks.join(" + "),
    audits: picks.map((code, i) => {
      const audit = clone(src.packAudits[code].audit);
      for (const b of audit.blocks) resolvePicks(b.rules as PackRuleNode[], rng, notFollowed);
      return { degreeId: `d${i}-${code}`, label: src.packAudits[code].title.toLowerCase(), audit };
    }),
  };
}

export function makeStudent(seed: number, src: Sources, forceTier?: "fixture" | "pack", forced?: Forced): Student {
  const rng = mulberry32(seed);
  const cat = src.catalog;
  const tierRoll = rng();
  const tier = forceTier ?? (tierRoll < 0.6 ? "fixture" : "pack");
  const notFollowed = new WeakSet<AuditRule>();
  const base = baseAudits(tier, src, rng, notFollowed, forced);

  const rolledAllMet = rng() < 0.04;
  const rolled = rolledAllMet ? 1 : 0.05 + rng() * 0.9;
  const allMet = forced?.progress === undefined ? rolledAllMet : false;
  const progress = forced?.progress ?? rolled;
  const traps: string[] = [];
  if (allMet) traps.push("f:everything-met");

  const used = new Set<string>(); // courses on the record, with their twins
  const record: string[] = []; // in the order chosen
  const use = (code: string) => {
    if (used.has(code)) return false;
    for (const t of twins(cat, code)) used.add(t);
    record.push(code);
    return true;
  };
  const satisfied: Record<string, string[]> = {};
  const appliedTo: { leaf: Leaf; codes: string[] }[] = [];

  const chooseFor = (leaf: Leaf, o: Options, taken: Set<string>): string | null => {
    const c = candidates(cat, o);
    // Penn counts one course toward both degrees, so reuse one already on the
    // record before inventing another (never twice inside one degree).
    const reuse = record.filter((x) => !taken.has(x) && eligibility(cat, o, x) !== "no");
    if (reuse.length && rng() < 0.6) return pick(reuse, rng);
    const fresh = (l: string[]) => l.filter((x) => !used.has(x));
    const ex = fresh(c.explicit), ot = fresh(c.other);
    if (ex.length && (rng() < 0.75 || !ot.length)) return pick(ex, rng);
    return ot.length ? pick(ot, rng) : null;
  };

  const usedPerDegree = new Map<string, Set<string>>();
  const firstHalf = new Map<string, string>(); // degree -> senior project part 1
  const leaves = base.audits.flatMap((a) => leavesOf(a.degreeId, a.audit, notFollowed));
  for (const leaf of leaves) {
    const { rule } = leaf;
    // Start from nothing: everything the template recorded is regenerated.
    rule.applied = [];
    rule.appliedCount = null;
    rule.appliedCredits = null;
    let taken = usedPerDegree.get(leaf.degreeId);
    if (!taken) usedPerDegree.set(leaf.degreeId, taken = new Set());
    const overlay = /^area list/i.test(rule.label);
    if (leaf.perAdvice) {
      const got: string[] = [];
      for (const a of rule.advice ?? []) {
        if (!(rng() < progress)) continue;
        const code = norm(a.code);
        if (!taken.has(code)) {
          use(code);
          taken.add(code);
          got.push(code);
        }
      }
      rule.advice = (rule.advice ?? []).filter((a) => !got.includes(norm(a.code)));
      rule.status = rule.advice.length ? "open" : "met";
      appliedTo.push({ leaf, codes: got });
      continue;
    }
    const met = rng() < progress;
    if (forced?.fresh) rule.status = "open";
    if (!hasOptions(leaf.options)) {
      // The fixture drops the options of a met rule; keep it met.
      rule.status = met || rule.status === "met" ? "met" : "open";
      continue;
    }
    const needCu = rule.needCredits ?? null;
    const needN = needCu === null ? rule.needCourses ?? 1 : null;
    const partial = !met && ((needN ?? 0) > 1 || (needCu ?? 0) > 1) && rng() < progress;
    const got: string[] = [];
    if (met || partial) {
      const full = needCu ?? needN ?? 1;
      const goal = partial ? Math.max(1, Math.floor(full * rng())) : full;
      let have = 0;
      // A senior project's second half follows its own first half (+10).
      const second = /#\s*2\b/.test(rule.label);
      const first = second ? firstHalf.get(leaf.degreeId) : undefined;
      while (have < goal - 1e-9) {
        const paired = first ? `${subjectOf(first)} ${numberOf(first) + 10}` : null;
        const code = second
          ? paired && !used.has(paired) && cat.courses.has(paired) ? paired : null
          : chooseFor(leaf, leaf.options, overlay ? new Set(got) : new Set([...taken, ...got]));
        if (!code) break;
        use(code);
        got.push(code);
        if (!overlay) taken.add(code);
        have += needCu === null ? 1 : courseCredits(cat, code);
      }
      rule.status = have >= full - 1e-9 ? "met" : "open";
      if (/#\s*1\b/.test(rule.label) && got[0]) firstHalf.set(leaf.degreeId, got[0]);
    } else {
      rule.status = "open";
    }
    appliedTo.push({ leaf, codes: got });
  }

  // A real record does not hold part II without part I, or upper-level CIS
  // without the two courses every CIS course after them requires.
  const prerequisite = (code: string) => {
    if (used.has(code) || !cat.courses.has(code)) return;
    const leaf = leaves.find((l) => l.rule.status === "open" && !l.perAdvice && l.options.codes.has(code));
    use(code);
    const entry = leaf && appliedTo.find((a) => a.leaf === leaf);
    entry?.codes.push(code);
  };
  for (const code of [...record]) {
    const part = sequencePart(courseTitle(cat, code));
    if (part?.[1] !== 2) continue;
    for (const [other, c] of [...cat.courses].sort(([a], [b]) => a.localeCompare(b))) {
      const p = subjectOf(other) === subjectOf(code) && numberOf(other) < numberOf(code) ? sequencePart(c.title) : null;
      if (p && p[1] === 1 && p[0] === part[0]) {
        prerequisite(other);
        break;
      }
    }
  }
  if (record.filter((c) => subjectOf(c) === "CIS" && numberOf(c) >= 2000).length >= 2) {
    prerequisite("CIS 1200");
    prerequisite("CIS 1210");
    prerequisite("CIS 1600");
  }

  // Courses that satisfy nothing: free electives, a change of mind.
  const all = [...cat.courses.keys()].filter((c) => {
    const n = numberOf(c);
    const x = cat.courses.get(c)!;
    return n >= 100 && n < 5000 && x.credits > 0 && x.offered.fall && !ODD_TITLE.test(x.title) &&
      (sequencePart(x.title)?.[1] ?? 0) <= 1;
  }).sort();
  const extras: string[] = [];
  const extraCount = Math.round(rng() * 5 * progress);
  for (let i = 0; i < extraCount; i++) {
    const code = pick(all, rng);
    if (use(code)) extras.push(code);
  }

  // ---- traps ---------------------------------------------------------------
  const historyOnly = new Map<string, string>(); // code -> spelling written
  const openLeaves = () => leaves.filter((l) => l.rule.status === "open" && hasOptions(l.options));
  const openCodes = () =>
    [...new Set(openLeaves().flatMap((l) => candidates(cat, l.options).explicit))].filter((c) => !used.has(c)).sort();
  const anyOpen = () =>
    [...new Set(openLeaves().flatMap((l) => {
      const c = candidates(cat, l.options);
      return [...c.explicit, ...c.other.slice(0, 40)];
    }))].filter((c) => !used.has(c)).sort();
  if (!allMet && !forced?.fresh) {
    if (rng() < 0.2) { // a: a cross-listed twin of an open option is what was taken
      const withTwin = anyOpen().filter((c) => twins(cat, c).length > 1);
      if (withTwin.length) {
        const option = pick(withTwin, rng);
        const others = twins(cat, option).filter((t) => t !== option);
        const other = others.find((t) => numberOf(t) < 5000) ?? others[0];
        if (use(other)) {
          extras.push(other);
          traps.push(`a:crosslisted took ${other}, option ${option}`);
        }
      }
    }
    if (rng() < 0.2) { // b: a variant spelling, in the history alone
      const list = openCodes();
      if (list.length) {
        const code = pick(list, rng);
        const [s, n] = code.split(" ");
        const spelled = pick([`${s}${n}`, `${s.toLowerCase()} ${n}`, `${s}-${n}`], rng);
        if (use(code)) {
          historyOnly.set(code, spelled);
          traps.push(`b:spelling ${spelled}`);
        }
      }
    }
    if (rng() < 0.2) { // d: part II taken while part I is an option
      const pairs: [string, string][] = [];
      for (const one of anyOpen()) {
        const p = sequencePart(courseTitle(cat, one));
        if (!p || p[1] !== 1) continue;
        for (const [code, c] of cat.courses) {
          if (subjectOf(code) !== subjectOf(one) || used.has(code)) continue;
          const q = sequencePart(c.title);
          if (q && q[1] === 2 && q[0] === p[0]) pairs.push([one, code]);
        }
      }
      if (pairs.length) {
        const [one, two] = pick(pairs, rng);
        if (use(two)) {
          extras.push(two);
          traps.push(`d:part-two took ${two}, option ${one}`);
        }
      }
    }
    if (rng() < 0.2) { // e: a half-credit course
      const half = anyOpen().filter((c) => courseCredits(cat, c) === 0.5);
      const pool = half.length ? half : all.filter((c) => courseCredits(cat, c) === 0.5);
      const code = pool.length ? pick(pool, rng) : null;
      if (code && use(code)) {
        extras.push(code);
        traps.push(`e:half-credit ${code}`);
      }
    }
  }

  // ---- when each course was taken -----------------------------------------
  const order = shuffle(record.filter((c) => !historyOnly.has(c)), rng);
  const registeredN = !allMet && rng() < 0.55 ? Math.min(int(rng, 1, 4), order.length) : 0;
  const registered = order.splice(0, registeredN);
  const inProgress = order.splice(0, Math.min(int(rng, 0, 5), order.length));
  // c: a course registered for next term is one of an open rule's options.
  if (!allMet && !forced?.fresh && rng() < 0.2) {
    const open = openLeaves().filter((l) => !l.perAdvice);
    if (open.length) {
      const leaf = pick(open, rng);
      const list = candidates(cat, leaf.options).explicit
        .filter((c) => !used.has(c) && (sequencePart(courseTitle(cat, c))?.[1] ?? 0) <= 1);
      if (list.length) {
        const code = pick(list, rng);
        use(code);
        registered.push(code);
        const entry = appliedTo.find((a) => a.leaf === leaf);
        entry?.codes.push(code);
        traps.push(`c:registered ${code}`);
      }
    }
  }
  for (const code of historyOnly.keys()) order.push(code);

  // Penn applies a course it names for a requirement: no rule stays open while
  // one of its named courses sits unused on the record. (Trap b's course is in
  // the history alone, so it is left out; so is anything a twin only matches.)
  for (const leaf of leaves) {
    if (leaf.perAdvice || leaf.rule.status !== "open" || /#\s*2\b/.test(leaf.rule.label)) continue;
    // A requirement the walk above never reached (a prerequisite added to the
    // record afterwards) still has the course applied to it on a real audit.
    let entry = appliedTo.find((a) => a.leaf === leaf);
    if (!entry) {
      if (!record.some((c) => !historyOnly.has(c) && leaf.options.codes.has(c))) continue;
      appliedTo.push(entry = { leaf, codes: [] });
    }
    const taken = usedPerDegree.get(leaf.degreeId)!;
    const full = leaf.rule.needCredits ?? leaf.rule.needCourses ?? 1;
    let have = entry.codes.reduce((s, c) => s + (leaf.rule.needCredits != null ? courseCredits(cat, c) : 1), 0);
    for (const code of record) {
      if (have >= full - 1e-9) break;
      if (historyOnly.has(code) || !leaf.options.codes.has(code) || entry.codes.includes(code)) continue;
      if (taken.has(code) && !/^area list/i.test(leaf.rule.label)) continue;
      entry.codes.push(code);
      taken.add(code);
      have += leaf.rule.needCredits != null ? courseCredits(cat, code) : 1;
    }
  }

  const history: Record<string, string[]> = {};
  const k = Math.max(2, Math.min(8, Math.round(order.length / 4.5)));
  const pastTerms = PAST_TERMS.slice(-k);
  order.forEach((code, i) => {
    (history[pastTerms[i % pastTerms.length]] ??= []).push(historyOnly.get(code) ?? code);
  });
  if (inProgress.length) history[CURRENT_TERM] = inProgress;
  if (registered.length) history[NEXT_TERM] = registered;

  // ---- write the record into the audits -----------------------------------
  const notDone = new Set([...inProgress, ...registered]);
  const view = (code: string) => ({
    code, title: courseTitle(cat, code), credits: courseCredits(cat, code), isInProgress: notDone.has(code),
  });
  for (const { leaf, codes } of appliedTo) {
    const rule = leaf.rule;
    if (codes.length === 0) continue;
    rule.applied = codes.map(view);
    rule.appliedCount = codes.length;
    rule.appliedCredits = codes.reduce((s, c) => s + courseCredits(cat, c), 0);
    const full = rule.needCredits ?? rule.needCourses ?? 1;
    const have = rule.needCredits != null ? rule.appliedCredits : rule.appliedCount;
    if (!leaf.perAdvice && have >= full - 1e-9) rule.status = "met";
    if (rule.status === "met" && codes.some((c) => notDone.has(c))) rule.status = "inProgress";
    // Penn lists a taken course as applied, not as advice.
    rule.advice = (rule.advice ?? []).filter((a) => !codes.includes(norm(a.code)));
  }
  const onAudit = record.filter((c) => !historyOnly.has(c));
  const totalCu = record.reduce((s, c) => s + courseCredits(cat, c), 0);
  for (const a of base.audits) {
    const mine = new Set(leaves.filter((l) => l.degreeId === a.degreeId).flatMap((l) => (l.rule.applied ?? []).map((x) => x.code)));
    a.audit.courses = onAudit.filter((c) => mine.has(c) || extras.includes(c) || base.audits.length === 1).map(view);
    const degreeBlock = a.audit.blocks.find((b) => b.type === "DEGREE");
    if (degreeBlock) {
      degreeBlock.rules = degreeBlock.rules.filter((r) => !/Minimum Total Credits/i.test(r.label));
      degreeBlock.rules.push({
        id: `${degreeBlock.id}-cu`, label: "Minimum Total Credits Required", status: "open", applied: [], advice: [],
        children: [info(`${degreeBlock.id}-cu1`, `You currently have ${totalCu} CU.`)],
      });
    }
    // Courses applied only under the template's synthetic blocks are stale.
    a.audit.blocks = a.audit.blocks.filter((b) => b.type !== "CL_SYNTHETIC_BLOCK");
  }
  for (const a of base.audits) for (const b of a.audit.blocks) settleChoices(b.rules);
  for (const { leaf, codes } of appliedTo) {
    if (codes.length) satisfied[`${leaf.degreeId}|${leaf.block.id}|${leaf.rule.id}`] = codes;
  }

  // ---- intent -------------------------------------------------------------
  const intent: Intent = { targetTerm: null, maxLoad: null, allowSummer: null, waive: [], avoid: [], prefer: [] };
  if (rng() < 0.25) intent.targetTerm = pick(["202810", "202830", "202910"], rng);
  if (rng() < 0.2) intent.maxLoad = pick([4, 5, 6.5], rng);
  if (rng() < 0.2) intent.allowSummer = rng() < 0.5;
  if (rng() < 0.15) {
    const list = openCodes();
    for (let i = int(rng, 1, 3); i > 0 && list.length; i--) {
      const c = pick(list, rng);
      if (!intent.avoid.includes(c)) intent.avoid.push(c);
    }
  }

  if (forced?.fresh) Object.assign(intent, { targetTerm: null, maxLoad: null, allowSummer: null, waive: [], avoid: [] });
  // Some students pin a course or limit a term. Drawn from its own stream so
  // that nothing else about a seed changes.
  if (!forced?.fresh && (seed % 10 === 3 || seed % 10 === 7)) {
    const own = mulberry32(seed ^ 0x5f5f);
    const codes = openCodes();
    const term = pick(["202710", "202730", "202810", "202830"], own);
    if (seed % 10 === 7) intent.termLoads = [{ term, maxCu: pick([2, 3, 4], own) }];
    else if (codes.length) intent.pins = [{ code: pick([...codes].sort(), own), term }];
  }

  const sorted = (l: string[]) => [...l].sort();
  return {
    id: `s${seed}`,
    seed,
    tier: base.tier,
    description: `${base.description}, ${Math.round(progress * 100)}% along`,
    // A brand-new student's first term is the fall after this "current" summer.
    structured: { audits: base.audits, history, currentTerm: forced?.fresh ? "202620" : CURRENT_TERM },
    intent,
    truth: {
      taken: sorted(order.filter((c) => !notDone.has(c))),
      inProgress: sorted(inProgress),
      registered: registered.length ? { [NEXT_TERM]: sorted(registered) } : {},
      satisfiedBy: satisfied,
      traps,
    },
  };
}
