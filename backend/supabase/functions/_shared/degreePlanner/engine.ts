// Glue between the request and the deterministic planner: reads the audits,
// fetches the public catalogue data they call for, runs `plan`, and runs it a
// second time once prerequisites are known so they can order the schedule.
//
// Only course codes, subjects and attribute codes leave the server (Penn Labs
// and the CIS list are public). Nothing here throws for a data problem: a
// missing catalogue leaves the plan to explicit options and says so in a note.
import type { DegreeAdvisorStructured } from "../degreeAdvisor.ts";
import { buildCatalogSnapshot } from "./catalog.ts";
import { PENN_DATA_BASE, loadPacks, loadSamplePlans } from "./packData.ts";
import type { SamplePlan } from "./planGrid.ts";
import { attachPack, isPackChooseGroup } from "./packJoin.ts";
import { plan, repeatedCodes } from "./planner.ts";
import { buildTakenSet } from "../degreeTaken.ts";
import { pennPolicy } from "./policy.ts";
import { degreesFromAudits } from "./requirements.ts";
import type { CatalogSnapshot, Degree, PlanResult, Slot, Unfilled } from "./types.ts";

export const ENGINE_BUDGET_MS = 25_000;
/** A second catalogue pass needs at least this much of the budget left. */
const SECOND_PASS_MIN_MS = 4_000;
/** Detail passes (prerequisites, cross-listings) after the first plan. */
const MAX_DETAIL_PASSES = 3;
/** Rounds of "read what was just scheduled, plan again if it repeats". */
const MAX_REPEAT_ROUNDS = 6;
/** Soft CPU budget for the synchronous planning work of one request. Edge
 *  Functions allow about 2 s of CPU (wall time while awaiting the network is
 *  free), and a slow isolate runs several times slower than a dev machine, so
 *  once the planner itself has used this much, no further re-plan is started
 *  and the plan so far is returned. plan() is pure compute, so its wall time
 *  is its CPU time. */
export const PLAN_COMPUTE_BUDGET_MS = 450;
/** Work caps. The audits come from the phone, so a hostile or corrupt one
 *  must not be able to make the server fetch or plan without bound. */
export const MAX_ATTRIBUTES = 40;
export const MAX_SUBJECTS = 60;
export const MAX_EXPLICIT_CODES = 150;
export const MAX_SLOTS = 200;
export const MAX_SECOND_PASS_CODES = 60;
const GENERIC_WAIVE_WORDS = new Set([
  "elective", "electives", "requirement", "requirements", "course", "courses", "general",
]);

export interface EngineIntent {
  targetTerm: string | null;
  maxLoad: number | null;
  /** The student says they are already approved for the load they named, or
   *  for 6.5 when they named none. Optional so older callers still compile. */
  loadApproved?: boolean | null;
  /** The student asked for the best case ("assume the approvals"). */
  assumeApprovals?: boolean | null;
  allowSummer: boolean | null;
  waive: string[];
  avoid: string[];
  prefer: string[];
  /** Courses the student pinned to a term this turn or earlier in the chat
   *  ("move CIS 3200 to fall 2027"): hard constraints on the schedule. */
  pins?: { code: string; term: string }[];
  /** Per-term unit limits the student asked for ("spring 2027 at 4 cu"). */
  termLoads?: { term: string; maxCu: number }[];
}

export interface EngineInput {
  structured: DegreeAdvisorStructured;
  intent: EngineIntent;
  fetchImpl: typeof fetch;
  now: Date;
  /** Test seam; defaults to ENGINE_BUDGET_MS. */
  budgetMs?: number;
  /** Test seam for the clock; defaults to Date.now. */
  clock?: () => number;
  /** The caller going away cuts off every catalogue request. */
  signal?: AbortSignal;
  /** Where Penn's published program packs are served; null turns them off and
   *  the hand-written sharing rules decide everything. Default: PENN_DATA_BASE. */
  pennData?: { baseUrl: string } | null;
  /** The student's recorded advisor answers, used for this call only. */
  advisorAnswers?: { id: string; answer: "yes" | "no" }[];
}

export interface EnginePackReport {
  degreeId: string;
  program: string | null;
  exactMajor: boolean;
  matchedSlots: number;
  totalSlots: number;
  exactBlocks: number;
  titleBlocks: number;
  ruleMatched: number;
}

export interface EngineOutput {
  plan: PlanResult;
  unfilled: Unfilled[];
  /** Counts for the log line. */
  slots: number;
  /** Which of Penn's program templates joined each degree, and how well. */
  packs: EnginePackReport[];
  packError?: string;
  /** Codes of the published plans of study that shaped the order, if any. */
  samplePlans?: string[];
}

function normCode(raw: string): string {
  const t = raw.trim().replace(/\s+/g, " ").toUpperCase();
  const m = /^([A-Z]{2,5})[\s-]*(\d{3,4}[A-Z]?)$/.exec(t);
  return m ? `${m[1]} ${m[2]}` : t;
}

function collectNeeds(degrees: Degree[]): { attributes: string[]; subjects: string[]; codes: string[] } {
  const attributes = new Set<string>();
  const subjects = new Set<string>();
  const codes = new Set<string>();
  for (const d of degrees) {
    for (const slot of d.slots) {
      for (const e of slot.anyOf) {
        if (e.kind === "attribute") e.codes.forEach((c) => attributes.add(c));
        else if (e.kind === "range") subjects.add(e.subject.toUpperCase());
        else if (e.kind === "subject") e.subjects.forEach((s) => subjects.add(s.toUpperCase()));
        else if (e.kind === "pattern") {
          const s = e.pattern.trim().split(/\s+/)[0]?.toUpperCase();
          if (s && s !== "@" && /^[A-Z]{2,5}$/.test(s)) subjects.add(s);
        } else if (e.kind === "courses") e.codes.forEach((c) => codes.add(normCode(c)));
      }
    }
  }
  return { attributes: [...attributes].sort(), subjects: [...subjects].sort(), codes: [...codes].sort() };
}

/** Keeps the first MAX_SLOTS slots across all degrees, in audit order. */
export function capSlots(degrees: Degree[]): { degrees: Degree[]; dropped: boolean } {
  let budget = MAX_SLOTS;
  let dropped = false;
  const out = degrees.map((d) => {
    if (d.slots.length <= budget) {
      budget -= d.slots.length;
      return d;
    }
    dropped = true;
    const kept = d.slots.slice(0, budget);
    budget = 0;
    return { ...d, slots: kept };
  });
  return { degrees: out, dropped };
}

/** Caps what the first catalogue pass asks for (inputs are already sorted, so
 *  what is dropped is deterministic). */
/** Whether a scheduled course names, as a prerequisite, another one scheduled
 *  in the same term or later. */
function outOfOrder(result: PlanResult, catalog: CatalogSnapshot): boolean {
  const at = new Map(result.schedule.flatMap((t) => t.courses.map((c) => [c.code, t.term] as const)));
  for (const [code, term] of at) {
    const text = catalog.courses[code]?.prerequisites ?? "";
    for (const m of text.toUpperCase().matchAll(/\b([A-Z]{2,5})[ -](\d{3,4})\b/g)) {
      const pre = at.get(`${m[1]} ${m[2]}`);
      if (pre !== undefined && pre >= term) return true;
    }
  }
  return false;
}

export function capNeeds(
  needs: { attributes: string[]; subjects: string[]; codes: string[] },
): { attributes: string[]; subjects: string[]; codes: string[]; truncated: boolean } {
  return {
    attributes: needs.attributes.slice(0, MAX_ATTRIBUTES),
    subjects: needs.subjects.slice(0, MAX_SUBJECTS),
    codes: needs.codes.slice(0, MAX_EXPLICIT_CODES),
    truncated: needs.attributes.length > MAX_ATTRIBUTES || needs.subjects.length > MAX_SUBJECTS ||
      needs.codes.length > MAX_EXPLICIT_CODES,
  };
}

/** Matches the model's short labels to requirement slots. A label must be
 *  specific (4+ characters, not a generic word) because a loose match once
 *  waived every slot whose label happened to contain "elective". Per label the
 *  exact label wins; otherwise the single slot whose label contains it; two or
 *  more such slots are ambiguous and waive nothing. */
export function waivedSlotIds(
  degrees: Degree[],
  labels: string[],
): { ids: string[]; unmatched: string[]; ambiguous: string[]; waivedLabels: string[] } {
  const ids = new Set<string>();
  const waivedLabels: string[] = [];
  const unmatched: string[] = [];
  const ambiguous: string[] = [];
  const all = degrees.flatMap((d) => d.slots as Slot[]);
  for (const raw of labels) {
    const w = raw.trim().toLowerCase();
    if (!w) continue;
    if (w.length < 4 || GENERIC_WAIVE_WORDS.has(w)) {
      unmatched.push(raw.trim());
      continue;
    }
    const exact = all.filter((s) => s.label.trim().toLowerCase() === w);
    let pool = exact.length > 0 ? exact : all.filter((s) => s.label.toLowerCase().includes(w));
    if (pool.length === 0) {
      // The model's label may be longer than Penn's ("Foreign Language
      // Proficiency (placement exam)"); a slot label that is itself specific
      // and sits inside it counts, under the same one-match rule.
      pool = all.filter((s) => {
        const l = s.label.trim().toLowerCase();
        return l.length >= 4 && !GENERIC_WAIVE_WORDS.has(l) && w.includes(l);
      });
    }
    if (pool.length === 0) {
      unmatched.push(raw.trim());
    } else if (exact.length === 0 && pool.length > 1) {
      ambiguous.push(raw.trim());
    } else {
      for (const s of pool) {
        if (!ids.has(s.id)) waivedLabels.push(s.label);
        ids.add(s.id);
      }
    }
  }
  return { ids: [...ids], unmatched, ambiguous, waivedLabels };
}

/** The plan without the courses `why` gives a reason for, with their slots
 *  reported unfilled and the counts brought down to match. */
export function withoutCourses(
  result: PlanResult,
  degrees: Degree[],
  why: (code: string) => string | null,
): PlanResult {
  const slots = new Map(degrees.flatMap((d) => d.slots).map((s) => [s.id, s] as const));
  const unfilled = [...result.unfilled];
  const lost = new Map<string, number>();
  let credits = 0;
  const notes: string[] = [];
  const schedule = result.schedule.map((t) => {
    const courses = t.courses.filter((c) => {
      const reason = why(c.code);
      if (reason === null) return true;
      credits += c.credits;
      notes.push(`${reason}, so it was left out`);
      for (const id of c.slotIds) {
        const s = slots.get(id);
        if (!s) continue;
        lost.set(s.degreeId, (lost.get(s.degreeId) ?? 0) + 1);
        unfilled.push({ slotId: id, degreeLabel: s.degreeLabel, label: s.label.trim() || s.blockTitle.trim() || "a requirement", reason });
      }
      return false;
    });
    return { ...t, courses, credits: courses.reduce((n, c) => n + c.credits, 0) };
  }).filter((t) => t.courses.length > 0 || t.registeredCredits !== undefined);
  if (notes.length === 0) return result;
  return {
    ...result,
    schedule,
    unfilled,
    remainingCredits: Math.max(0, result.remainingCredits - credits),
    coverage: result.coverage.map((c) => {
      const n = lost.get(c.degreeId);
      if (!n) return c;
      const filled = Math.max(0, c.filled - n);
      return {
        ...c,
        filled,
        complete: false,
        ...(c.filledByTarget !== undefined ? { filledByTarget: Math.min(c.filledByTarget, filled) } : {}),
      };
    }),
    notes: [...result.notes, ...notes],
  };
}

export async function runEngine(input: EngineInput): Promise<EngineOutput> {
  const clock = input.clock ?? Date.now;
  const started = clock();
  const budget = input.budgetMs ?? ENGINE_BUDGET_MS;
  const remaining = () => budget - (clock() - started);

  const { structured, intent } = input;
  let req = degreesFromAudits(structured.audits);
  const extraNotes: string[] = [];
  // At most MAX_SLOTS requirements across all degrees, in audit order; the
  // rest are dropped and the plan says so.
  const capped = capSlots(req.degrees);
  req.degrees = capped.degrees;
  const slotsDropped = capped.dropped;
  if (slotsDropped) extraNotes.push("the audit was too large; some requirements were not planned");
  const taken = new Set(req.taken);
  for (const codes of Object.values(structured.history)) for (const c of codes) taken.add(normCode(c));
  // Also the spellings Penn has used for the same course: "CIS 120" for
  // "CIS 1200", "CIS 1200A" for "CIS 1200". The planner compares exact codes,
  // so without these a renumbered course would look untaken.
  for (const k of buildTakenSet(taken).keys) taken.add(k);

  const capNeed = capNeeds(collectNeeds(req.degrees));
  const needs = capNeed;
  // Said later, and only for a requirement the cut actually left short.
  const all = capNeed.truncated ? collectNeeds(req.degrees) : null;
  const dropped = new Set(
    all ? [...all.codes.slice(capNeed.codes.length), ...all.attributes.slice(capNeed.attributes.length), ...all.subjects.slice(capNeed.subjects.length)] : [],
  );
  const deadline = started + budget;

  // Penn's own sharing rules load beside the catalogue (both are public data;
  // only a program code and course codes leave the server). Never throws.
  const pennData = input.pennData === undefined ? { baseUrl: PENN_DATA_BASE } : input.pennData;
  const packPromise = pennData
    ? loadPacks({
      baseUrl: pennData.baseUrl, degrees: req.degrees, fetchImpl: input.fetchImpl, deadline, signal: input.signal, clock,
    })
    : null;

  let catalog: CatalogSnapshot = { courses: {}, attributeIndex: {}, cisTechElective: {}, semesters: [] };
  try {
    catalog = await buildCatalogSnapshot({
      fetchImpl: input.fetchImpl,
      now: input.now,
      attributes: needs.attributes,
      subjects: needs.subjects,
      codes: needs.codes,
      keep: [...taken],
      timeoutMs: 8000,
      deadline,
      signal: input.signal,
      clock,
    });
  } catch { /* buildCatalogSnapshot does not throw; belt and braces */ }

  const packReports: EnginePackReport[] = [];
  let packError: string | undefined;
  const loadedPacks = packPromise ? await packPromise : null;
  if (loadedPacks?.error) packError = loadedPacks.error;
  // The templates say which rules are "N of these"; read the audits again with
  // that, before anything is attached to the slots.
  if (loadedPacks && Object.keys(loadedPacks.packs).length) {
    const again = degreesFromAudits(structured.audits, (degreeId, block, label, need) => {
      const pack = loadedPacks.packs[degreeId];
      return !!pack && isPackChooseGroup(pack, block, label, need);
    });
    again.degrees = capSlots(again.degrees).degrees;
    req = again;
  }
  for (const d of req.degrees) {
    const pack = loadedPacks?.packs[d.id];
    const prog = loadedPacks?.programs[d.id];
    let report: EnginePackReport | null = null;
    if (pack && prog) {
      try {
        const r = attachPack(d, pack, { exactMajor: prog.exactMajor });
        report = { degreeId: d.id, program: pack.code, exactMajor: prog.exactMajor, ...r };
      } catch {
        // No partial state: the whole degree goes back to the hand policy.
        for (const s of d.slots) delete s.pack;
        packError = packError ? `${packError}; attach failed` : "attach failed";
      }
    }
    // The degree's course units in all: only the program's own template knows,
    // and a school-and-degree fallback match is some other program's.
    if (report && prog?.exactMajor) {
      const cu = pack!.blocks.find((b) => b.type === "DEGREE")?.minCredits;
      if (typeof cu === "number" && cu > 0 && cu <= 60) d.minCredits = cu;
    }
    packReports.push(report ?? {
      degreeId: d.id, program: null, exactMajor: false, matchedSlots: 0, totalSlots: d.slots.length,
      exactBlocks: 0, titleBlocks: 0, ruleMatched: 0,
    });
  }

  // Penn's plan of study for each degree whose program was matched exactly
  // (a school-and-degree fallback names some other major's grid). Silent on
  // every failure: a plan of study is only an ordering preference.
  const samplePlans: SamplePlan[] = [];
  if (pennData && loadedPacks) {
    const exact: Record<string, { code: string }> = {};
    for (const [id, p] of Object.entries(loadedPacks.programs)) if (p.exactMajor) exact[id] = p;
    if (Object.keys(exact).length > 0) {
      const byDegree = await loadSamplePlans({
        baseUrl: pennData.baseUrl, programs: exact, fetchImpl: input.fetchImpl, deadline, signal: input.signal, clock,
      });
      for (const plan of Object.values(byDegree)) if (!samplePlans.some((p) => p.code === plan.code)) samplePlans.push(plan);
    }
  }

  const catalogEmpty = Object.keys(catalog.courses).length === 0;
  if (catalogEmpty) {
    extraNotes.push(
      "Penn's course catalogue could not be read, so only courses named explicitly in the audits were considered",
    );
  }

  const waive = waivedSlotIds(req.degrees, intent.waive);
  for (const label of waive.unmatched) {
    extraNotes.push(`could not match "${label}" to a requirement, so it was not waived`);
  }
  for (const label of waive.ambiguous) {
    extraNotes.push(`"${label}" matches more than one requirement, so it was not waived`);
  }
  if (waive.waivedLabels.length > 0) extraNotes.push(`treated as done: ${waive.waivedLabels.join(", ")}`);

  // Credits already registered in future terms. The history carries those
  // terms beside the past ones; each course is priced from Penn's audits, then
  // the catalogue, then 1.0. The planner seeds each term's load with this, so
  // the plan never stacks new courses onto a full registered term.
  const registered: Record<string, number> = {};
  for (const [term, codes] of Object.entries(structured.history)) {
    if (!(term > structured.currentTerm)) continue;
    let cu = 0;
    for (const raw of new Set(codes.map(normCode))) {
      cu += req.courseCredits[raw] ?? catalog.courses[raw]?.credits ?? 1;
    }
    if (cu > 0) registered[term] = cu;
  }

  const request = {
    degrees: req.degrees,
    ...(Object.keys(registered).length > 0 ? { registered } : {}),
    taken: [...taken].sort(),
    history: structured.history,
    currentTerm: structured.currentTerm,
    ...(intent.targetTerm ? { targetTerm: intent.targetTerm } : {}),
    // "I am approved for 6.5" with no load named plans at the approved load
    // (the student's own scenario), not at 5.5 with the approved case held in
    // reserve; the wrong fix is leaving maxLoad null and letting the planner
    // reach 6.5 only as a scenario that "needs approval".
    ...(intent.maxLoad !== null
      ? { maxLoad: intent.maxLoad }
      : intent.loadApproved === true ? { maxLoad: pennPolicy.loads.approved } : {}),
    ...(intent.loadApproved === true ? { loadApproved: true } : {}),
    ...(intent.assumeApprovals === true ? { assumeApprovals: true } : {}),
    ...(input.advisorAnswers && input.advisorAnswers.length > 0 ? { advisorAnswers: input.advisorAnswers } : {}),
    ...(intent.allowSummer !== null ? { allowSummer: intent.allowSummer } : {}),
    ...(waive.ids.length > 0 ? { waive: waive.ids } : {}),
    ...(intent.avoid.length > 0 ? { avoid: intent.avoid } : {}),
    ...(intent.prefer.length > 0 ? { prefer: intent.prefer } : {}),
    ...(intent.pins && intent.pins.length > 0 ? { pins: intent.pins } : {}),
    ...(intent.termLoads && intent.termLoads.length > 0 ? { termMax: intent.termLoads } : {}),
    ...(samplePlans.length > 0 ? { samplePlans } : {}),
  };

  let computeMs = 0;
  let lastPlanMs = 0;
  const timedPlan = () => {
    const t0 = performance.now();
    const r = plan(request, catalog);
    lastPlanMs = performance.now() - t0;
    computeMs += lastPlanMs;
    return r;
  };
  let result = timedPlan();

  // Further passes: prerequisites and cross-listings of the chosen courses, so
  // they order the schedule and a twin of a course the student took (the same
  // course under another subject) cannot slip in. A re-plan can choose courses
  // whose detail has not been read, so the pass repeats until every chosen
  // course has been read or three passes have run, always inside the budget.
  // Skipped when the budget is nearly spent or nothing was chosen.
  // Codes whose detail request got an answer, so their cross-listings are
  // known (including "none" and "no such course").
  const checked = new Set<string>();
  const scheduled = () => [...new Set(result.schedule.flatMap((t) => t.courses.map((c) => c.code)))];
  const readDetail = async (codes: string[]): Promise<boolean> => {
    const asked = codes.slice(0, MAX_SECOND_PASS_CODES);
    const silent = new Set<string>();
    const detail = await buildCatalogSnapshot({
      onUnanswered: (c) => silent.add(c),
      fetchImpl: input.fetchImpl,
      now: input.now,
      attributes: [],
      subjects: [],
      codes: asked,
      timeoutMs: 4000,
      deadline,
      signal: input.signal,
      clock,
    });
    for (const c of asked) if (!silent.has(c)) checked.add(c);
    let merged = false;
    for (const [code, d] of Object.entries(detail.courses)) {
      const c = catalog.courses[code];
      if (!c) continue;
      if (d.prerequisites && !c.prerequisites) { c.prerequisites = d.prerequisites; merged = true; }
      if (d.crosslistings && !c.crosslistings) { c.crosslistings = d.crosslistings; merged = true; }
      for (const a of d.attributes) if (!c.attributes.includes(a)) { c.attributes.push(a); merged = true; }
    }
    return merged;
  };
  const detailed = new Set<string>();
  for (let pass = 0; pass < MAX_DETAIL_PASSES && !catalogEmpty; pass++) {
    const chosenCodes = scheduled().filter((c) => !detailed.has(c));
    if (chosenCodes.length === 0) break;
    if (computeMs > PLAN_COMPUTE_BUDGET_MS / 2) {
      // Another full plan would risk the request's CPU limit. The details are
      // still worth reading: the student is told only if they show a course
      // planned before something it needs, not merely that time ran short.
      try {
        if (remaining() >= SECOND_PASS_MIN_MS) await readDetail(chosenCodes);
      } catch { /* the plan stands */ }
      if (outOfOrder(result, catalog)) {
        extraNotes.push("a prerequisite may be out of order here; check the course descriptions before registering");
      }
      break;
    }
    if (remaining() < SECOND_PASS_MIN_MS) {
      if (pass === 0) extraNotes.push("prerequisites were not checked because Penn's catalogue was slow");
      break;
    }
    for (const c of chosenCodes.slice(0, MAX_SECOND_PASS_CODES)) detailed.add(c);
    try {
      if (await readDetail(chosenCodes)) result = timedPlan();
    } catch { break; /* keep the plan so far */ }
  }

  // The passes above can end with the last re-plan's own choices never read,
  // and one of them was a taken course under its other subject. So: read
  // whatever is still unread, plan again while that shows a repeat, and at the
  // end drop whatever is a repeat or could not be read at all. An unfilled row
  // is a smaller fault than telling a student to take a course twice.
  const repeats = () => repeatedCodes(catalog, request.taken, scheduled());
  for (let round = 0; round < MAX_REPEAT_ROUNDS && !catalogEmpty; round++) {
    const unread = scheduled().filter((c) => !checked.has(c));
    if (unread.length > 0) {
      if (remaining() <= 0) break;
      try {
        await readDetail(unread);
      } catch { break; }
    }
    if (repeats().length === 0) {
      if (unread.length === 0) break;
      continue;
    }
    if (computeMs + lastPlanMs > PLAN_COMPUTE_BUDGET_MS) break;
    result = timedPlan();
  }
  if (!catalogEmpty) {
    const repeated = new Set(repeats());
    const unread = new Set(scheduled().filter((c) => !checked.has(c)));
    if (repeated.size > 0 || unread.size > 0) {
      result = withoutCourses(result, req.degrees, (code) =>
        repeated.has(code)
          ? `${code} is a course you already have under another code`
          : unread.has(code)
          ? `${code} could not be checked against your courses in time`
          : null);
    }
  }

  const seen = new Set<string>();
  const unfilled: Unfilled[] = [];
  // Where Penn names no course, say what the student does next.
  const nextStep = (u: Unfilled): Unfilled =>
    u.reason === "Penn's audit names no courses for this"
      ? { ...u, reason: `${u.reason}; pick one with your advisor and check it counts in Path@Penn` }
      : u.slotId === "policy|totalFloor"
      ? { ...u, reason: `${u.reason}; they are your choice of electives` }
      : u;
  if (dropped.size) {
    const short = new Set(result.unfilled.map((u) => u.slotId));
    const labels = req.degrees.flatMap((d) => d.slots).filter((s) =>
      short.has(s.id) && s.anyOf.some((e) =>
        (e.kind === "courses" && e.codes.some((c) => dropped.has(c))) ||
        (e.kind === "attribute" && e.codes.some((c) => dropped.has(c))) ||
        (e.kind === "range" && dropped.has(e.subject.toUpperCase()))
      )
    ).map((s) => s.label.trim() || s.blockTitle.trim());
    if (labels.length) {
      extraNotes.push(`not every course that counts for ${[...new Set(labels)].join(", ")} was looked up; see Path@Penn for the full list`);
    }
  }
  for (const u of [...req.unfilled, ...result.unfilled].map(nextStep)) {
    const key = `${u.degreeLabel}|${u.label}`.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    unfilled.push(u);
  }
  // Requirements the audit reader could not turn into slots are not in the
  // planner's counts, so a degree that has such a row is not complete.
  const coverage = result.coverage.map((c) => {
    const label = req.degrees.find((d) => d.id === c.degreeId)?.label;
    const hit = req.unfilled.some((u) => u.degreeLabel === label || u.degreeLabel === "both degrees");
    return hit ? { ...c, complete: false } : c;
  });
  result = { ...result, unfilled, coverage, notes: [...result.notes, ...extraNotes] };
  return {
    plan: result, unfilled, slots: req.degrees.reduce((n, d) => n + d.slots.length, 0), packs: packReports,
    ...(packError ? { packError } : {}),
    ...(samplePlans.length > 0 ? { samplePlans: samplePlans.map((p) => p.code) } : {}),
  };
}
