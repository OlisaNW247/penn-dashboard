// The tidying that runs after scheduling must never break a rule the schedule
// kept. A seeded fuzz of invented requests compares each plan with the same
// plan untidied; the cases below it are the faults that comparison and a code
// review found.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { plan, tidyControl } from "../supabase/functions/_shared/degreePlanner/planner.ts";
import type {
  CatalogCourse,
  CatalogSnapshot,
  PlanRequest,
  PlanResult,
  Slot,
} from "../supabase/functions/_shared/degreePlanner/types.ts";

const season = (t: string) => t.endsWith("10") ? "spring" : t.endsWith("20") ? "summer" : "fall";

const course = (code: string, over: Partial<CatalogCourse> = {}): CatalogCourse => ({
  code, title: `T ${code}`, credits: 1, attributes: [], offered: { fall: true, spring: true, summer: false }, ...over,
});
const slot = (label: string, codes: string[], over: Partial<Slot> = {}): Slot => ({
  id: `d|b|${label}`, degreeId: "d", degreeLabel: "deg", label, blockTitle: "b", blockId: "b", blockType: "MAJOR",
  need: 1, unit: "courses", anyOf: [{ kind: "courses", codes }], exclude: [], group: "other", ...over,
});
const each = (courses: CatalogCourse[]) => courses.map((c) => slot(`Req ${c.code}`, [c.code]));
const snap = (courses: CatalogCourse[]): CatalogSnapshot => ({
  courses: Object.fromEntries(courses.map((c) => [c.code, c])),
  attributeIndex: {}, cisTechElective: {}, semesters: ["2026C", "2027A", "2026B"],
});
const request = (slots: Slot[], extra: Partial<PlanRequest> = {}, degree: Record<string, unknown> = {}): PlanRequest => ({
  degrees: [{ id: "d", label: "deg", college: "EU", slots, applied: [], ...degree }],
  taken: [], history: {}, currentTerm: "202610", ...extra,
});

const codes = (r: PlanResult) => r.schedule.flatMap((t) => t.courses.map((c) => c.code));
const termOf = (r: PlanResult, code: string) => r.schedule.find((t) => t.courses.some((c) => c.code === code))?.term;
const finish = (r: PlanResult) => r.scenarios.find((s) => s.id === r.chosen)!.finishTerm;
const untidied = (req: PlanRequest, cat: CatalogSnapshot): PlanResult => {
  tidyControl.off = true;
  try {
    return plan(structuredClone(req), cat);
  } finally {
    tidyControl.off = false;
  }
};

// ---- the fuzz ------------------------------------------------------------

/** One invented request, the same for a seed every time. */
function make(s: number): { req: PlanRequest; cat: CatalogSnapshot } {
  let seed = s * 7919 + 13;
  const R = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
  for (let i = 0; i < 5; i++) R();
  const I = (n: number) => Math.floor(R() * n);
  const subs = ["ABC", "XYZ", "MATH", "SPAN", "PHYS"];
  const n = 6 + I(34);
  const courses: CatalogCourse[] = [], slots: Slot[] = [], made: string[] = [];
  while (made.length < n) {
    const number = [1000, 1200, 1400, 2000, 3000, 4000, 100, 200, 300][I(9)] + I(5) * 10;
    const c = `${subs[I(subs.length)]} ${String(number).padStart(4, "0")}`;
    if (made.includes(c)) continue;
    const prerequisites = made.length && R() < 0.2 ? made[I(made.length)] : "";
    const title = R() < 0.07 ? `Senior Thesis ${c}` : R() < 0.05 ? `Senior Design ${c}` : `T ${c}`;
    const credits = R() < 0.1 ? 0.5 : R() < 0.1 ? 1.5 : 1;
    const r = R();
    courses.push(course(c, { title, credits, prerequisites, offered: { fall: r < 0.8, spring: r > 0.2, summer: R() < 0.2 } }));
    made.push(c);
    const label = R() < 0.12 ? "Senior Seminar" : R() < 0.08 ? "Capstone" : R() < 0.3 ? `Humanities ${c}` : `Req ${c}`;
    slots.push(slot(label, [c], { id: `d|b|${slots.length}` }));
  }
  if (R() < 0.4) {
    courses.push(course("ABC 4900", { title: "Proj A", offered: { fall: true, spring: false, summer: false } }));
    courses.push(course("ABC 4910", { title: "Proj B", offered: { fall: false, spring: true, summer: false } }));
    slots.push(slot("Senior Project #1", ["ABC 4900"]), slot("Senior Project #2", ["ABC 4910"]));
  }
  if (R() < 0.3) {
    courses.push(course("WRIT 0020", { title: "Craft of Prose" }));
    slots.push(slot("Writing Course", ["WRIT 0020"]));
  }
  const terms = ["202630", "202710", "202720", "202730", "202810", "202820", "202830", "202910"];
  // Two rules under one capstone label, the second course often fall only.
  if (R() < 0.3) {
    const fallOnly = R() < 0.7;
    courses.push(course("XYZ 4800"), course("XYZ 4810", { offered: { fall: true, spring: !fallOnly, summer: false } }));
    slots.push(slot("Capstone", ["XYZ 4800"], { id: "d|b|cap1" }), slot("Capstone", ["XYZ 4810"], { id: "d|b|cap2" }));
    made.push("XYZ 4800", "XYZ 4810");
  }
  const req = request(slots);
  // A second degree that lists some of the same courses.
  if (R() < 0.4) {
    const also = made.filter(() => R() < 0.3).map((c, i) => slot(`Also ${c}`, [c], { id: `e|b|${i}`, degreeId: "e", degreeLabel: "two" }));
    req.degrees.push({ id: "e", label: "two", college: "WU", slots: also, applied: [] });
  }
  if (R() < 0.4) req.maxLoad = [3, 4, 5, 6.5][I(4)];
  if (R() < 0.3) req.allowSummer = R() < 0.5;
  if (R() < 0.4) {
    req.pins = Array.from({ length: 1 + I(3) }, () => ({ code: made[I(made.length)], term: terms[I(terms.length)] }))
      .filter((p, i, all) => all.findIndex((q) => q.code === p.code) === i);
  }
  if (R() < 0.3) req.termMax = [{ term: terms[I(terms.length)], maxCu: 1 + I(4) }];
  if (R() < 0.3) req.registered = { "202630": 1 + I(5) };
  if (R() < 0.4) Object.assign(req.degrees[0], { minCredits: 20 + I(25), creditsSoFar: I(12) });
  if (R() < 0.3) req.targetTerm = terms[I(terms.length)];
  return { req, cat: snap(courses) };
}

/** Every hard rule the schedule breaks. */
function violations(r: PlanResult, req: PlanRequest, cat: CatalogSnapshot): string[] {
  const out: string[] = [];
  const at = new Map(r.schedule.flatMap((t) => t.courses.map((c) => [c.code, t.term] as const)));
  const chosen = r.scenarios.find((s) => s.id === r.chosen)!;
  for (const t of r.schedule) {
    if (!t.courses.length) continue;
    const cu = t.courses.reduce((n, c) => n + c.credits, 0) + (req.registered?.[t.term] ?? 0);
    const summer = season(t.term) === "summer";
    const most = Math.min(
      summer ? (["fullSummer", "best"].includes(r.chosen) ? 4 : 2) : chosen.maxLoad,
      req.termMax?.find((m) => m.term === t.term)?.maxCu ?? Infinity,
      req.maxLoad ?? Infinity,
    );
    if (cu > most + 1e-6) out.push(`load ${t.term} ${cu}>${most}`);
    if (summer && req.allowSummer === false) out.push(`summer ${t.term}`);
    for (const c of t.courses) {
      const m = cat.courses[c.code];
      if (!m.offered[season(t.term)] && Object.values(m.offered).some(Boolean)) out.push(`season ${c.code} ${t.term}`);
      const p = m.prerequisites;
      if (p && at.has(p) && at.get(p)! >= t.term) out.push(`prerequisite ${p} for ${c.code}`);
    }
  }
  const a = at.get("ABC 4900"), b = at.get("ABC 4910");
  if (a && b && (season(a) !== "fall" || b !== `${Number(a.slice(0, 4)) + 1}10`)) out.push(`project pair ${a} ${b}`);
  return out;
}

Deno.test("post-pass fuzz: tidying breaks no rule, loses no course and costs no term", () => {
  const bad: string[] = [];
  for (let s = 1; s <= 1500; s++) {
    const { req, cat } = make(s);
    const plain = untidied(req, cat);
    const r = plan(structuredClone(req), cat);
    for (const v of violations(r, req, cat)) bad.push(`${s}: ${v}`);
    if (r.chosen !== plain.chosen) continue;
    if (!codes(r).length && codes(plain).length) bad.push(`${s}: tidied schedule is empty`);
    const missed = (x: PlanResult) => (req.pins ?? []).filter((p) => termOf(x, p.code) !== p.term).length;
    if (missed(r) > missed(plain)) bad.push(`${s}: tidying missed more pins`);
    const was = finish(plain), is = finish(r);
    if (was && (!is || is > was)) bad.push(`${s}: finish ${was} became ${is}`);
    assertEquals(codes(r).sort(), codes(plain).sort(), `seed ${s}`);
  }
  assertEquals(bad.slice(0, 10), [], `${bad.length} violations`);
});

// ---- the faults, one at a time --------------------------------------------

Deno.test("post-pass: a senior pair stays a fall and the next spring under a tight load", () => {
  const plain = ["ABC 1000", "ABC 1020", "ABC 1040", "ABC 1060", "ABC 1080"].map((c) => course(c));
  const pair = [
    course("ABC 4900", { title: "Senior Design I", offered: { fall: true, spring: false, summer: false } }),
    course("ABC 4910", { title: "Senior Design II", offered: { fall: false, spring: true, summer: false } }),
  ];
  for (const maxLoad of [1, 2, 3]) {
    const r = plan(
      request([...each(plain), slot("Senior Project #1", ["ABC 4900"]), slot("Senior Project #2", ["ABC 4910"])], { maxLoad }),
      snap([...plain, ...pair]),
    );
    const a = termOf(r, "ABC 4900")!, b = termOf(r, "ABC 4910")!;
    assertEquals(season(a), "fall", `load ${maxLoad}`);
    assertEquals(b, `${Number(a.slice(0, 4)) + 1}10`, `load ${maxLoad}`);
  }
});

Deno.test("post-pass: a prerequisite between two senior courses is kept", () => {
  const list = [
    course("ABC 4000", { title: "Senior Thesis A" }),
    course("ABC 4100", { title: "Senior Design Studio", prerequisites: "ABC 4000" }),
    course("ABC 1000"), course("ABC 1020"),
  ];
  const r = plan(request(each(list)), snap(list));
  assert(termOf(r, "ABC 4000")! < termOf(r, "ABC 4100")!, JSON.stringify(r.schedule));
});

Deno.test("post-pass: a course waiting on a project's first half stays after it", () => {
  const list = [
    course("ABC 4900", { title: "Senior Design I", offered: { fall: true, spring: false, summer: false } }),
    course("ABC 4910", { title: "Senior Design II", offered: { fall: false, spring: true, summer: false } }),
    course("XYZ 3000", { prerequisites: "ABC 4900" }),
    ...["ABC 1000", "ABC 1020", "ABC 1040", "ABC 1060"].map((c) => course(c)),
  ];
  const r = plan(
    request(
      [slot("Senior Project #1", ["ABC 4900"]), slot("Senior Project #2", ["ABC 4910"]), ...each(list.slice(2))],
      { maxLoad: 2 },
      { minCredits: 20, creditsSoFar: 0 },
    ),
    snap(list),
  );
  assert(termOf(r, "ABC 4900")! < termOf(r, "XYZ 3000")!, JSON.stringify(r.schedule));
});

Deno.test("post-pass: senior work in a summer does not move if the finish would", () => {
  const list = [
    course("ABC 4500", { title: "Capstone", offered: { fall: true, spring: true, summer: true } }),
    ...["ABC 1000", "ABC 1020", "ABC 1040", "ABC 1060", "ABC 1080"].map((c) => course(c)),
  ];
  const req = request(
    [slot("Capstone", ["ABC 4500"]), ...each(list.slice(1))],
    { maxLoad: 2, allowSummer: true },
    { minCredits: 8, creditsSoFar: 0 },
  );
  const r = plan(structuredClone(req), snap(list)), plain = untidied(req, snap(list));
  assert(finish(r)! <= finish(plain)!, `${finish(plain)} then ${finish(r)}`);
});

Deno.test("held: 1.5 cu on record meets a 1.5 cu need, and 0.5 leaves the rest to plan", () => {
  const rule = (need: number) => slot("cu", ["ABC 1000", "ABC 1100", "ABC 1200"], { unit: "cu", need });
  const plan1 = (credits: number, need: number) =>
    plan(
      request([rule(need)], { taken: ["ABC 1000"] }, { usedByRule: [] }),
      snap([course("ABC 1000", { credits }), course("ABC 1100"), course("ABC 1200")]),
    );
  assertEquals(codes(plan1(1.5, 1.5)), []);
  assertEquals(codes(plan1(0.5, 1)).length, 1);
});

Deno.test("coverage: a requirement left for the advisor is not filled", () => {
  const list = [course("ABC 1000"), course("ABC 2000")];
  const r = plan(request(each(list), { taken: ["ABC 1000"] }, { usedByRule: [] }), snap(list));
  assertEquals([r.coverage![0].slots, r.coverage![0].filled, r.coverage![0].complete], [2, 1, false]);
});

Deno.test("choose 1: the side the record holds is the one taken", () => {
  const side = (alt: string) => ({ choice: [{ group: "g", need: 1, alt, label: "one of" }] });
  const list = [course("ABC 1000"), course("ABC 2000")];
  const r = plan(
    request([slot("A", ["ABC 1000"], side("a")), slot("B", ["ABC 2000"], side("b"))], { taken: ["ABC 2000"] }, { usedByRule: [] }),
    snap(list),
  );
  assertEquals(codes(r), []);
  assert(r.unfilled.some((u) => u.reason.startsWith("ABC 2000 is already on your record")), JSON.stringify(r.unfilled));
});

Deno.test("choose 1: a course only the other side names is not picked as an elective", () => {
  const side = (alt: string) => ({ choice: [{ group: "g", need: 1, alt, label: "one of" }] });
  const list = [course("ABC 3700"), course("ABC 5020"), course("ABC 5500")];
  const elective = slot("Electives", [], { anyOf: [{ kind: "range", subject: "ABC", from: 5000, to: 5999 }] });
  const r = plan(
    request([slot("A", ["ABC 3700"], side("a")), slot("B", ["ABC 5020"], side("b")), elective]),
    snap(list),
  );
  assert(!codes(r).includes("ABC 5020"), codes(r).join());
});

Deno.test("writing: the first-year seminar lands in the first two terms", () => {
  // Upper-level courses, which the seminar may trade places with; early
  // courses of a major never give up their term to it.
  const major = Array.from({ length: 14 }, (_, i) => course(`ABC ${3000 + i * 20}`));
  const seminar = course("WRIT 0020", { title: "Craft of Prose" });
  const r = plan(request([...each(major), slot("Writing Course", ["WRIT 0020"])], { maxLoad: 4 }), snap([...major, seminar]));
  assert(termOf(r, "WRIT 0020")! <= "202710", termOf(r, "WRIT 0020"));
});

Deno.test("capstone: two rules under one label are not a pair the second course cannot keep", () => {
  const list = [course("HIST 4000"), course("HIST 4010", { offered: { fall: true, spring: false, summer: false } })];
  const r = plan(request(list.map((c, i) => slot("Capstone", [c.code], { id: `d|b|${i}` }))), snap(list));
  assertEquals(codes(r).sort(), ["HIST 4000", "HIST 4010"]);
  assert(finish(r) !== null, JSON.stringify(r.notes));
});

Deno.test("pin: a guessed order gives way to it, and no prerequisite is claimed", () => {
  // Two courses a term over five: the plan ends in the same term either way.
  const list = ["ARAB 0100", "ARAB 0200", "ABC 1000", "ABC 1020", "ABC 1040"].map((c) => course(c));
  const r = plan(request(each(list), { pins: [{ code: "ARAB 0200", term: "202630" }], maxLoad: 2 }), snap(list));
  assertEquals(termOf(r, "ARAB 0200"), "202630", JSON.stringify(r.notes));
  assert(!r.notes.some((n) => n.includes("prerequisites")), JSON.stringify(r.notes));
});

Deno.test("pin: a course its requirement does not need is explained, not dropped", () => {
  const list = [course("ABC 1000"), course("ABC 2000")];
  const req = request([slot("either", ["ABC 1000", "ABC 2000"])], { pins: [{ code: "ABC 2000", term: "202710" }] });
  req.degrees.push({
    id: "e", label: "two", college: "WU", applied: [],
    slots: [slot("only", ["ABC 1000"], { id: "e|b|only", degreeId: "e", degreeLabel: "two" })],
  });
  const r = plan(req, snap(list));
  assertEquals(codes(r), ["ABC 1000"]);
  assert(r.notes.some((n) => n.startsWith("could not put ABC 2000") && n.includes("another way")), JSON.stringify(r.notes));
});
