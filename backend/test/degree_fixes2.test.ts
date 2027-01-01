// One focused test per planner fault found by the simulator's graduation check,
// every-program run and answer key (sim/degree). Data is invented.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { plan } from "../supabase/functions/_shared/degreePlanner/planner.ts";
import { degreesFromAudits } from "../supabase/functions/_shared/degreePlanner/requirements.ts";
import type {
  CatalogCourse,
  CatalogSnapshot,
  Degree,
  Eligibility,
  PlanRequest,
  PlanResult,
  Slot,
} from "../supabase/functions/_shared/degreePlanner/types.ts";

function course(code: string, title: string, over: Partial<CatalogCourse> = {}): CatalogCourse {
  return { code, title, credits: 1, attributes: [], offered: { fall: true, spring: true, summer: false }, ...over };
}
const snap = (...list: CatalogCourse[]): CatalogSnapshot => ({
  courses: Object.fromEntries(list.map((c) => [c.code, c])),
  attributeIndex: {},
  cisTechElective: {},
  semesters: ["2026C"],
});
const named = (...codes: string[]): Eligibility => ({ kind: "courses", codes });
const range = (subject: string, from = 1000, to = 4999): Eligibility => ({ kind: "range", subject, from, to });
function slot(label: string, anyOf: Eligibility[], need = 1): Slot {
  return {
    id: `d|b|${label}`, degreeId: "d", degreeLabel: "deg", label, blockTitle: "b", blockId: "b", blockType: "OTHER",
    need, unit: "courses", anyOf, exclude: [], group: "other",
  };
}
function run(slots: Slot[], catalog: CatalogSnapshot, over: Partial<PlanRequest> = {}, degree: Partial<Degree> = {}): PlanResult {
  const degrees: Degree[] = [{ id: "d", label: "deg", college: "AS", slots, applied: [], ...degree }];
  return plan({ degrees, taken: [], history: {}, currentTerm: "202630", ...over }, catalog);
}
const codes = (r: PlanResult) => r.schedule.flatMap((t) => t.courses.map((c) => c.code)).sort();

Deno.test("total: a degree's course units that the requirements do not reach are reported", () => {
  const r = run([slot("one", [range("ABC")])], snap(course("ABC 2000", "A")), {}, { minCredits: 37, creditsSoFar: 4 });
  const row = r.unfilled.find((u) => u.label === "37 cu minimum");
  assert(row, JSON.stringify(r.unfilled));
  assertEquals(row.degreeLabel, "deg");
});

Deno.test("choose N: a rule that wants two of three alternatives plans two, not three", () => {
  const rule = (id: string, code: string) => ({ id, label: `Region ${code}`, status: "open", advice: [{ code }] });
  const audit = {
    goals: { college: "AS", degree: "BA", major: "HIST" },
    blocks: [{
      id: "B", type: "MAJOR", title: "Major", rules: [{
        id: "G", label: "Geographic distribution", status: "open", needCourses: 2, advice: [],
        children: [rule("a", "ABC 2000"), rule("b", "ABC 2001"), rule("c", "ABC 2002")],
      }],
    }],
  };
  const req = degreesFromAudits([{ degreeId: "d", label: "history", audit }]);
  const r = plan(
    { degrees: req.degrees, taken: [], history: {}, currentTerm: "202630" },
    snap(course("ABC 2000", "A"), course("ABC 2001", "B"), course("ABC 2002", "C")),
  );
  assertEquals(codes(r).length, 2);
  assertEquals(r.unfilled.filter((u) => u.label.startsWith("Region")), []);
});

Deno.test("naming: a course is not shown under a cross-listed number the catalogue has no row for", () => {
  const catalog = snap(course("CHEM 2411", "Organic I with lab", { credits: 1.5, crosslistings: ["CHEM 2410"] }));
  const r = run([slot("orgo", [named("CHEM 2411")])], catalog);
  assertEquals(codes(r), ["CHEM 2411"]);
});

Deno.test("level pair: the undergraduate and graduate number of one course are not both planned", () => {
  const catalog = snap(
    course("CIS 4500", "Databases"), course("CIS 5500", "Databases", { sections: 9 }), course("CIS 4600", "Graphics"),
  );
  const r = run([slot("first", [named("CIS 4500")]), slot("second", [named("CIS 5500", "CIS 4600")])], catalog);
  assertEquals(codes(r), ["CIS 4500", "CIS 4600"]);
});

Deno.test("part one: a single course under three numbers is still planned when its second part is done", () => {
  const catalog = snap(
    course("LGIC 3100", "Logic and Computability I", { crosslistings: ["PHIL 4721"] }),
    course("LGIC 3200", "Logic and Computability II"),
  );
  const r = run([slot("one", [named("PHIL 4721", "LGIC 3100")])], catalog, { taken: ["LGIC 3200"] });
  assertEquals(codes(r).length, 1);
  const note = r.schedule.flatMap((t) => t.courses)[0].note;
  assert(note?.includes("ask your advisor"), note);
});

Deno.test("reasons: a taken or refused course is not reported as missing from the catalogue", () => {
  const catalog = snap(course("ABC 2000", "A"), course("ABC 2001", "B"));
  const r = run([slot("had", [named("ABC 2000")]), slot("no", [named("ABC 2001")])], catalog, {
    taken: ["ABC 2000"], avoid: ["ABC 2001"],
  });
  const reason = (label: string) => r.unfilled.find((u) => u.label === label)!.reason;
  assert(reason("had").includes("already on your record"), reason("had"));
  assert(reason("no").includes("asked to leave out"), reason("no"));
});

Deno.test("reasons: courses left out for being below the student's level are said so", () => {
  const catalog = snap(course("VIET 0100", "Elem Vietnamese"), course("VIET 0400", "Interm Vietnamese"));
  const r = run([slot("language", [range("VIET", 100, 4999)], 2)], catalog, { taken: ["VIET 0300"] });
  const row = r.unfilled.find((u) => u.label === "language")!;
  assert(row.reason.includes("lower level"), row.reason);
});

Deno.test("offering: an offered named course beats a named one in none of Penn's semesters", () => {
  const off = { fall: false, spring: false, summer: false };
  const catalog = snap(course("ABC 2000", "Gone", { offered: off }), course("ABC 2001", "Here"));
  const r = run([slot("one", [named("ABC 2000"), range("ABC")])], catalog);
  assertEquals(codes(r), ["ABC 2001"]);
});

Deno.test("order: inside a subject the lower level is moved first when that costs nothing", () => {
  const catalog = snap(
    course("ABC 3000", "Upper", { offered: { fall: true, spring: false, summer: false } }),
    course("ABC 1000", "Intro"),
    course("XYZ 1000", "Other", { offered: { fall: false, spring: true, summer: false } }),
  );
  const slots = [slot("a", [named("ABC 3000")]), slot("b", [named("ABC 1000")]), slot("c", [named("XYZ 1000")])];
  const r = run(slots, catalog, { maxLoad: 1, currentTerm: "202610" });
  assertEquals(r.schedule.flatMap((t) => t.courses.map((c) => c.code)), ["ABC 1000", "XYZ 1000", "ABC 3000"]);
});

Deno.test("order: the level preference never pushes the finish back", () => {
  const catalog = snap(
    course("ABC 3000", "Upper", { offered: { fall: true, spring: false, summer: false } }),
    course("ABC 1000", "Intro"),
  );
  const slots = [slot("upper", [named("ABC 3000")]), slot("intro", [named("ABC 1000")])];
  const r = run(slots, catalog, { maxLoad: 1, currentTerm: "202610" });
  assertEquals(r.schedule.map((t) => `${t.term} ${t.courses.map((c) => c.code)}`), ["202630 ABC 3000", "202710 ABC 1000"]);
});

Deno.test("total: while course units are still owed, a named course is not replaced by a shared elective", () => {
  const catalog = snap(course("ABC 1100", "Intro"), course("ABC 5000", "Networks"));
  const core = { group: "seas.core" as const };
  const slots = [
    { ...slot("intro or elective", [named("ABC 1100"), range("ABC", 1000, 5999)]), ...core },
    { ...slot("Area List - Networking", [named("ABC 5000")]), ...core },
  ];
  // With the degree's total already met, sharing is kept.
  assertEquals(codes(run(slots, catalog)), ["ABC 5000"]);
  const r = run(slots, catalog, {}, { minCredits: 10, creditsSoFar: 0 });
  assertEquals(codes(r), ["ABC 1100", "ABC 5000"]);
});

Deno.test("senior work: a two-semester senior project is planned at the end, not the start", () => {
  const list = Array.from({ length: 6 }, (_, i) => course(`ABC ${1000 + i}`, `Course ${i}`));
  const catalog = snap(...list, course("ABC 4000", "Project One"), course("ABC 4010", "Project Two"));
  const slots = [
    slot("rest", [range("ABC", 1000, 1999)], 6),
    slot("Senior Project #1", [named("ABC 4000")]),
    slot("Senior Project #2", [named("ABC 4010")]),
  ];
  const r = run(slots, catalog, { maxLoad: 2, currentTerm: "202610" });
  const terms = r.schedule.map((t) => t.term);
  const at = (code: string) => terms.indexOf(r.schedule.find((t) => t.courses.some((c) => c.code === code))!.term);
  assertEquals(terms.length, 4, JSON.stringify(r.schedule));
  // The terms start in fall 2026; the pair runs fall to spring, and fall 2027
  // is the latest fall that still finishes in four semesters.
  assertEquals(terms[at("ABC 4000")], "202730", JSON.stringify(r.schedule));
  assertEquals(terms[at("ABC 4010")], "202810");
});

// ---- choose N: only when it is safe to read the parent's count as members ----

const region = (code: string) => ({ id: code, label: `Region ${code}`, status: "open", advice: [{ code }] });
const pairRule = (id: string, a: string, b: string) => ({
  id, label: `Pair ${id}`, status: "open", needCourses: 2, advice: [],
  children: [region(a), region(b)],
});
function chooseAudit(children: unknown[], needCourses = 2) {
  return [{
    degreeId: "d", label: "history",
    audit: {
      goals: { college: "AS", degree: "BA", major: "HIST" },
      blocks: [{
        id: "B", type: "MAJOR", title: "Major",
        rules: [{ id: "G", label: "Distribution", status: "open", needCourses, advice: [], children }],
      }],
    },
  }];
}
const codesNeeded = (audits: ReturnType<typeof chooseAudit>, isGroup?: () => boolean) =>
  degreesFromAudits(audits, isGroup).degrees[0].slots.flatMap((s) => s.anyOf.flatMap((e) => (e.kind === "courses" ? e.codes : []))).sort();

Deno.test("choose N: a Minimum Credits or See row is not a met alternative", () => {
  const rows = [
    region("ABC 2000"), region("ABC 2001"),
    { id: "m", label: "Minimum Credits", status: "met", advice: [] },
    { id: "s", label: "Electives - See Below", status: "met", advice: [] },
  ];
  // Both regions are required: the two extra rows are not alternatives.
  assertEquals(codesNeeded(chooseAudit(rows)), ["ABC 2000", "ABC 2001"]);
  // A met alternative still counts toward the choice.
  const met = [region("ABC 2000"), region("ABC 2001"), { ...region("ABC 2002"), status: "met", advice: [], applied: [{ code: "ABC 2002", credits: 1 }] }];
  assertEquals(codesNeeded(chooseAudit(met)), ["ABC 2000", "ABC 2001"]);
});

Deno.test("choose N: nested groups are all planned unless the program's template says choose", () => {
  const groups = [pairRule("x", "ABC 2000", "ABC 2001"), pairRule("y", "ABC 2002", "ABC 2003"), pairRule("z", "ABC 2004", "ABC 2005")];
  // needCourses 4 may be four courses, not four of the three groups.
  const planned = (isGroup?: () => boolean) => {
    const req = degreesFromAudits(chooseAudit(groups, 2), isGroup);
    const list = [2000, 2001, 2002, 2003, 2004, 2005].map((n) => course(`ABC ${n}`, `C${n}`));
    return codes(plan({ degrees: req.degrees, taken: [], history: {}, currentTerm: "202630" }, snap(...list))).length;
  };
  assertEquals(planned(), 6);
  assertEquals(planned(() => true), 4);
});

// ---- the finish term counts the units still owed --------------------------

Deno.test("total: owed units move the finish term and the degree does not read as covered", () => {
  const catalog = snap(course("ABC 2000", "A"));
  const r = run([slot("one", [named("ABC 2000")])], catalog, { maxLoad: 5, currentTerm: "202610" }, { minCredits: 17, creditsSoFar: 4 });
  const chosen = r.scenarios.find((s) => s.id === r.chosen)!;
  // 13 owed at 5 a semester: fall, spring and the next fall.
  assertEquals(chosen.finishTerm, "202730");
  assertEquals(r.coverage[0].complete, false);
  assert(r.coverage[0].filled < r.coverage[0].slots, JSON.stringify(r.coverage[0]));
  assert(r.unfilled.some((u) => u.label === "17 cu minimum"));
  assert(r.notes.some((n) => n.includes("finish term counts those electives")), r.notes.join("|"));
  assertEquals(codes(r), ["ABC 2000"]);
  const late = run([slot("one", [named("ABC 2000")])], catalog, { maxLoad: 5, currentTerm: "202610", targetTerm: "202630" }, { minCredits: 17, creditsSoFar: 4 });
  assertEquals(late.scenarios.find((s) => s.id === late.chosen)!.meetsTarget, false);
});

// ---- one course under two numbers ------------------------------------------

Deno.test("versions: lab and no-lab listings, and graduate pairs, are one course; other levels are not", () => {
  const pair = (a: CatalogCourse, b: CatalogCourse) =>
    codes(run([slot("a", [named(a.code)]), slot("b", [named(b.code)])], snap(a, b)));
  assertEquals(pair(course("MEAM 2470", "Mechanics Lab I"), course("MEAM 2480", "Mechanics Lab II")).length, 2);
  assertEquals(pair(course("PHYS 0140", "Principles I without Lab"), course("PHYS 0150", "Principles I")), ["PHYS 0140"]);
  assertEquals(pair(course("CHEM 2410", "Organic Chemistry I"), course("CHEM 2411", "Organic Chemistry I w/ lab")), ["CHEM 2410"]);
  assertEquals(pair(course("ABC 1400", "Data Systems"), course("ABC 2400", "Data Systems")), ["ABC 1400", "ABC 2400"]);
  assertEquals(pair(course("ABC 4400", "Data Systems"), course("ABC 5400", "Data Systems")), ["ABC 4400"]);
});

// ---- order inside a subject ------------------------------------------------

const orderOfTerms = (r: PlanResult) => new Map(r.schedule.flatMap((t) => t.courses.map((c) => [c.code, t.term] as const)));

Deno.test("order: a language sequence runs ascending even when the higher course is offered less often", () => {
  const catalog = snap(
    course("LATN 0100", "Elem Latin I"), course("LATN 0200", "Elem Latin II"),
    course("LATN 0300", "Interm Latin", { offered: { fall: true, spring: false, summer: false } }),
  );
  const slots = ["LATN 0300", "LATN 0200", "LATN 0100"].map((c) => slot(c, [named(c)]));
  const r = run(slots, catalog, { maxLoad: 1, currentTerm: "202610" });
  assertEquals(r.schedule.flatMap((t) => t.courses.map((c) => c.code)), ["LATN 0100", "LATN 0200", "LATN 0300"]);
});

Deno.test("order: senior design I comes before II when the labels use roman numerals", () => {
  const catalog = snap(course("ESE 4900", "Sr Design Proj I"), course("ESE 4000", "Sr Design Proj II"));
  const slots = [slot("Senior Design Project II", [named("ESE 4000")]), slot("Senior Design Project I", [named("ESE 4900")])];
  const at = orderOfTerms(run(slots, catalog, { maxLoad: 5, currentTerm: "202610" }));
  assert(at.get("ESE 4900")! < at.get("ESE 4000")!, JSON.stringify([...at]));
});

// ---- picks no advisor would make -------------------------------------------

Deno.test("picks: a Nursing course or a lone lab is passed over when anything else fits", () => {
  const catalog = snap(
    course("NURS 2150", "Culture and Care", { sections: 9 }),
    course("CHEM 1102", "General Chemistry Laboratory", { credits: 0.5, sections: 9 }),
    course("HIST 1000", "History"),
  );
  const slots = [slot("cross cultural", [{ kind: "courses", codes: ["ZZZ 9999"] }, range("NURS", 1000, 4999), range("HIST", 1000, 4999)])];
  assertEquals(codes(run(slots, catalog)), ["HIST 1000"]);
  const lab = [slot("quantitative", [range("CHEM", 1000, 4999), range("HIST", 1000, 4999)])];
  assertEquals(codes(run(lab, catalog)), ["HIST 1000"]);
});

Deno.test("picks: a thesis pair is chosen last, and says it needs a supervisor when it is all there is", () => {
  const catalog = snap(course("ABC 4000", "Senior Thesis", { sections: 9 }), course("ABC 4900", "Design Studio"));
  assertEquals(codes(run([slot("capstone", [named("ABC 4000", "ABC 4900")])], catalog)), ["ABC 4900"]);
  const only = run([slot("Senior Thesis", [named("ABC 4000")])], catalog, { maxLoad: 1, targetTerm: "202730", pins: [{ code: "ABC 4000", term: "202710" }] });
  const c = only.schedule.flatMap((t) => t.courses)[0];
  assert(c.note?.includes("supervisor"), c.note);
  assertEquals(only.schedule[0].term, "202710");
});

// ---- wording ---------------------------------------------------------------

Deno.test("reasons: an avoided course is not the reason while another listed one was not avoided", () => {
  const catalog = snap(course("ABC 2000", "A"), course("ABC 2001", "Same Thing"), course("XYZ 2001", "Same Thing"));
  const r = run([slot("one", [named("ABC 2000", "ABC 2001")])], catalog, { avoid: ["ABC 2000"], taken: ["XYZ 2001"] });
  const reason = r.unfilled.find((u) => u.label === "one")!.reason;
  assert(reason.startsWith("you asked to leave out ABC 2000"), reason);
});

Deno.test("notes: a lower MATH course after a much higher one asks about placement credit", () => {
  const r = run([slot("calc", [named("MATH 1400")])], snap(course("MATH 1400", "Calculus I")), { taken: ["MATH 2410"] });
  const note = r.schedule.flatMap((t) => t.courses)[0].note;
  assert(note?.includes("placement credit"), note);
});

const r3course = (code: string, over: Partial<CatalogCourse> = {}): CatalogCourse => ({
  code, title: code, credits: 1, attributes: [], offered: { fall: true, spring: true, summer: false }, ...over,
});
const r3slot = (label: string, codes: string[], over: Partial<Slot> = {}): Slot => ({
  id: `d|b|${label}`, degreeId: "d", degreeLabel: "test", label, blockTitle: "b", blockId: "b", blockType: "MAJOR",
  need: 1, unit: "courses", anyOf: [{ kind: "courses", codes }], exclude: [], group: "other", ...over,
});
const r3codes = (r: PlanResult) => r.schedule.flatMap((t) => t.courses.map((c) => c.code));

Deno.test("round 3 record: a listed course on the record but unapplied is not replaced by another", () => {
  const catalog: CatalogSnapshot = {
    courses: Object.fromEntries(["ABC 1000", "ABC 1100", "XYZ 1100"].map((c) => [c, r3course(c)])),
    attributeIndex: {}, cisTechElective: {}, semesters: ["2026C", "2027A"],
  };
  const degree = (usedByRule: string[]): Degree => ({
    id: "d", label: "test", college: "EU", applied: usedByRule, usedByRule,
    slots: [r3slot("x", ["ABC 1000", "ABC 1100"])],
  });
  const run = (used: string[]) => plan({ degrees: [degree(used)], taken: ["ABC 1100"], history: {}, currentTerm: "202610", allowSummer: false }, catalog);
  const held = run([]);
  assertEquals(r3codes(held), []);
  assert(held.unfilled.some((u) => /ABC 1100 is already on your record/.test(u.reason)));
  // Penn already counts it under another rule: this one still needs a course.
  assertEquals(r3codes(run(["ABC 1100"])), ["ABC 1000"]);
});

// ---- round 3 --------------------------------------------------------------

const r3plan = (slots: Slot[], courses: CatalogCourse[], extra: Partial<PlanRequest> = {}) =>
  plan(
    { degrees: [{ id: "d", label: "test", college: "EU", slots, applied: [] }], taken: [], history: {}, currentTerm: "202610", allowSummer: false, ...extra },
    { courses: Object.fromEntries(courses.map((c) => [c.code, c])), attributeIndex: {}, cisTechElective: {}, semesters: ["2026C", "2027A"] },
  );
const r3each = (codes: string[]) => codes.map((c) => r3slot(c, [c]));
const r3term = (r: PlanResult, code: string) => r.schedule.find((t) => t.courses.some((c) => c.code === code))?.term;

Deno.test("round 3 senior: the project pair ends the plan, introductory courses open it", () => {
  const codes = Array.from({ length: 16 }, (_, i) => `ABC ${1000 + i * 20}`);
  const project = [
    r3course("ABC 4500", { title: "Senior Design I", offered: { fall: true, spring: false, summer: false } }),
    r3course("ABC 4510", { title: "Senior Design II", offered: { fall: false, spring: true, summer: false } }),
  ];
  const r = r3plan(
    [...r3each(codes), r3slot("Senior Design", ["ABC 4500"]), r3slot("Senior Design II", ["ABC 4510"])],
    [...codes.map((c) => r3course(c)), ...project],
  );
  const terms = r.schedule.map((t) => t.term);
  assertEquals([r3term(r, "ABC 4500"), r3term(r, "ABC 4510")], terms.slice(-2));
});

Deno.test("round 3 order: a named sequence never shares a term", () => {
  const codes = ["CIS 1200", "CIS 1210", "XYZ 1000", "XYZ 1020", "XYZ 1040", "XYZ 1060"];
  const r = r3plan(r3each(codes), codes.map((c) => r3course(c)));
  assert(r3term(r, "CIS 1200")! < r3term(r, "CIS 1210")!);
});

Deno.test("round 3 summer-only: skipped with summers off, and a bare code says why", () => {
  const summer = { offered: { fall: false, spring: false, summer: true } };
  const two = r3plan([r3slot("x", ["ABC 1000", "ABC 1100"])], [r3course("ABC 1000", summer), r3course("ABC 1100")]);
  assertEquals(r3codes(two), ["ABC 1100"]);
  const one = r3plan(r3each(["ABC 1000"]), [r3course("ABC 1000", summer)]);
  assert(one.notes.some((n) => /ABC 1000 could not be placed.*only listed in summer/.test(n)), one.notes.join(" | "));
});

Deno.test("round 3 halves: a second half with no first is passed over", () => {
  const r = r3plan(
    [r3slot("x", ["STAT 1020", "STAT 1100"])],
    [r3course("STAT 1020", { title: "Business Statistics II" }), r3course("STAT 1100", { title: "Statistics" })],
  );
  assertEquals(r3codes(r), ["STAT 1100"]);
});

Deno.test("round 3 placement: a course far below one already taken is passed over", () => {
  const r = r3plan(
    [r3slot("x", ["MATH 1400", "MATH 1500"])],
    [r3course("MATH 1400"), r3course("MATH 1500"), r3course("MATH 2410")],
    { taken: ["MATH 2410"] },
  );
  assert(!r3codes(r).includes("MATH 1400"), r3codes(r).join(","));
});

// ---- round 4 --------------------------------------------------------------

Deno.test("round 5 language: levels keep their order only where that costs no term", () => {
  const codes = ["ARAB 0100", "ARAB 0200", "ARAB 0300"];
  const free = r3plan(r3each(codes), codes.map((c) => r3course(c)));
  assert(r3term(free, "ARAB 0100")! <= r3term(free, "ARAB 0200")!);
  assert(r3term(free, "ARAB 0200")! <= r3term(free, "ARAB 0300")!);
  // Fall, spring, fall in order would end a year on; the finish comes first.
  const fall = { offered: { fall: true, spring: false, summer: false } };
  const spring = { offered: { fall: false, spring: true, summer: false } };
  const tight = r3plan(r3each(codes), [r3course(codes[0], fall), r3course(codes[1], spring), r3course(codes[2], fall)]);
  assert(tight.scenarios.find((x) => x.id === tight.chosen)!.finishTerm === "202710");
});

Deno.test("round 4 labs: a lab is never before its lecture", () => {
  const codes = ["CHEM 1102", "CHEM 1022", "XYZ 1000", "XYZ 1020"];
  const r = r3plan(r3each(codes), codes.map((c) => r3course(c)));
  assert(r3term(r, "CHEM 1022")! <= r3term(r, "CHEM 1102")!);
});

Deno.test("round 4 physics: part II without lab never precedes part I with it", () => {
  const codes = ["PHYS 0151", "PHYS 0140", "XYZ 1000", "XYZ 1020", "XYZ 1040", "XYZ 1060", "XYZ 1080"];
  const r = r3plan(r3each(codes), codes.map((c) => r3course(c)));
  assert(r3term(r, "PHYS 0140")! < r3term(r, "PHYS 0151")!);
});

Deno.test("round 4 halves: ten numbers apart under one title is a second half", () => {
  const algebra = { title: "Abstract Algebra" };
  const r = r3plan(
    [r3slot("x", ["MATH 5030", "MATH 3100", "MATH 3200", "MATH 3300"])],
    [r3course("MATH 5020", algebra), r3course("MATH 5030", algebra), r3course("MATH 3100"), r3course("MATH 3200"), r3course("MATH 3300")],
  );
  assert(!r3codes(r).includes("MATH 5030"), r3codes(r).join(","));
});

Deno.test("round 4 thesis: numbers ten apart run fall then spring", () => {
  const codes = ["XYZ 1000", "XYZ 1020", "XYZ 1040", "XYZ 1060", "XYZ 1080", "XYZ 1100"];
  const r = r3plan(
    [...r3each(codes), r3slot("a", ["BE 4980"]), r3slot("b", ["BE 4970"])],
    [...codes.map((c) => r3course(c)), r3course("BE 4970", { title: "Sr Thesis/Biomed" }), r3course("BE 4980", { title: "Senior Thesis-Biomed" })],
  );
  assert(r3term(r, "BE 4970")! < r3term(r, "BE 4980")!);
});

Deno.test("round 4 balancing: breadth courses give way to the major's introductions", () => {
  const major = Array.from({ length: 6 }, (_, i) => `ZED ${1000 + i * 20}`);
  const breadth = Array.from({ length: 6 }, (_, i) => `ABC ${1000 + i * 20}`);
  const r = r3plan(
    [...r3each(major), ...breadth.map((c) => r3slot(`Humanities ${c}`, [c]))],
    [...major, ...breadth].map((c) => r3course(c)),
  );
  const first = r.schedule[0].courses.map((c) => c.code);
  assert(first.filter((c) => c.startsWith("ZED")).length >= 4, first.join(","));
  assert(Math.min(...r.schedule.map((t) => t.courses.length)) >= 2, "no term is left nearly empty");
});

Deno.test("round 4 notes: a short lookup is only mentioned where a requirement is short", () => {
  const r = r3plan(r3each(["ABC 1000"]), [r3course("ABC 1000")]);
  assert(!r.notes.some((n) => /looked up|took too long|out of order/.test(n)), r.notes.join(" | "));
});
