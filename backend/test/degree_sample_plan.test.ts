// Plans of study (planGrid.ts, samplePlan.ts) and the student's pins and term
// limits. All fixtures are invented: the HTML is structural only (class names
// and cell layout of catalog.upenn.edu's Plan of Study grid, read 2026-12-13),
// the courses are "ABC 1000" style codes, nobody's real record.
import { strict as assert } from "node:assert";
import {
  mapTitleToCodes,
  parseCatalogYear,
  parsePlanGrid,
  parseProgramIndex,
  parseProgramTitle,
  planCourseCode,
  type SamplePlan,
  validSamplePlan,
} from "../supabase/functions/_shared/degreePlanner/planGrid.ts";
import { clearPackCache, loadSamplePlans } from "../supabase/functions/_shared/degreePlanner/packData.ts";
import { gridShift } from "../supabase/functions/_shared/degreePlanner/samplePlan.ts";
import { plan } from "../supabase/functions/_shared/degreePlanner/planner.ts";
import { parseDegreeAdvisorBody, readDegreeIntent } from "../supabase/functions/_shared/degreeAdvisor.ts";
import type {
  CatalogCourse,
  CatalogSnapshot,
  Degree,
  PlanRequest,
  PlanResult,
  Slot,
} from "../supabase/functions/_shared/degreePlanner/types.ts";

// ---- the page --------------------------------------------------------------

const a = (code: string) =>
  `<a href="/search/?P=${code.replace(" ", "%20")}" title="${code.replace(" ", "&#160;")}" class="bubblelink code" onclick="return showCourse(this, '${code}');">${code.replace(" ", "&#160;")}</a>`;
const courseRow = (code: string, cu: string, i: number) =>
  `<tr class="${i % 2 ? "odd" : "even"}"><td headers=" x" class="codecol">${a(code)}</td> <td headers=" x" class="titlecol">Title</td> <td headers=" x" class="hourscol">${cu}</td> </tr>`;
const labelRow = (label: string, cu: string) =>
  `<tr class="even"><td headers=" x" colspan="2" class="codecol"><span class="comment">${label}</span></td> <td headers=" x" class="hourscol">${cu}</td> </tr>`;
const orRow = (c1: string, c2: string, cu: string) =>
  `<tr class="odd"><td headers=" x" class="codecol">${a(c1)}<br/><div style="margin-left:20px;" class="blockindent">or ${a(c2)}</div></td> <td class="titlecol">T</td> <td class="hourscol">${cu}</td> </tr>`;
const sum = (cu: string) =>
  `<tr class="plangridsum odd"><td> </td><td class="titlecol">Course Units</td><td class="hourscol">${cu}</td></tr>`;
const year = (label: string) => `<tr class="plangridyear"><th id="y" class="year" colspan="3">${label}</th></tr>`;
const term = (name: string) => `<tr class="plangridterm"><th id="t" colspan="3">${name}</th></tr>`;

const PAGE = `<html><body><h1 class="page-title">Sample Engineering, BSE</h1><div>2026-27 Catalog</div>
<table pdfnorepeatheader="true" class="sc_plangrid"> <caption>Plan of Study Grid</caption><colgroup><col class="codecol"/></colgroup>
${year("First Year")}
<tr class="plangridterm"><th id="t0" colspan="2">Fall</th><th id="hoursheader" scope="col" class="hourscol">Course Units</th></tr>
${courseRow("ABC 1000", "1", 0)}${labelRow("General Elective (e.g., WRIT course)", "1")}${courseRow("ABC 1010", ".5", 2)}${sum("2.50")}
${term("Spring")}
${orRow("ABC 1100", "XYZ 2100", "1")}${labelRow("Technical Elective", "1-2")}${sum("4.00")}
${year("Second Year")}
${term("Fall")}${courseRow("ABC 2000", "1", 0)}${sum("1.00")}
${term("Summer")}${courseRow("ABC 2500", "1", 0)}${sum("1.00")}
<tr class="plangridtotal lastrow even"><td> </td><td>Total Course Units</td><td headers="hoursheader" class="hourscol">8.50</td></tr>
</table></body></html>`;

Deno.test("planGrid: terms, rows, alternatives, labels, subtotals", () => {
  const g = parsePlanGrid(PAGE)!;
  assert.equal(g.terms.length, 4);
  assert.deepEqual(g.terms.map((t) => [t.year, t.season, t.cu]), [[1, "fall", 2.5], [1, "spring", 4], [2, "fall", 1], [2, "summer", 1]]);
  assert.deepEqual(g.terms[0].rows, [
    { codes: ["ABC 1000"], cu: 1 },
    { label: "General Elective (e.g., WRIT course)", cu: 1 },
    { codes: ["ABC 1010"], cu: 0.5 },
  ]);
  assert.deepEqual(g.terms[1].rows[0], { codes: ["ABC 1100", "XYZ 2100"], cu: 1 });
  assert.deepEqual(g.terms[1].rows[1], { label: "Technical Elective", cu: null }, "a range of units is null");
  assert.equal(g.totalCu, 8.5);
});

Deno.test("planGrid: no grid, no term, hostile input", () => {
  assert.equal(parsePlanGrid("<html>no table</html>"), null);
  assert.equal(parsePlanGrid('<table class="sc_plangrid"></table>'), null);
  assert.equal(parsePlanGrid(undefined as unknown as string), null);
  assert.equal(parsePlanGrid('<table class="sc_plangrid">' + "<tr>".repeat(5000)), null);
  // A term row before any year row is ignored, not guessed into year 0.
  assert.equal(parsePlanGrid(`<table class="sc_plangrid">${term("Fall")}${courseRow("ABC 1000", "1", 0)}</table>`), null);
  // A winter or unnamed term is skipped and its rows do not leak into the last term.
  const g = parsePlanGrid(`<table class="sc_plangrid">${year("First Year")}${term("Fall")}${courseRow("ABC 1000", "1", 0)}${term("Winter")}${courseRow("ABC 1001", "1", 0)}</table>`)!;
  assert.equal(g.terms.length, 1);
  assert.deepEqual(g.terms[0].rows, [{ codes: ["ABC 1000"], cu: 1 }]);
});

Deno.test("planGrid: titles, years, index, codes", () => {
  assert.equal(parseProgramTitle(PAGE), "Sample Engineering, BSE");
  assert.equal(parseCatalogYear(PAGE), "2026-27");
  assert.equal(parseProgramTitle("<p>none</p>"), null);
  const idx = parseProgramIndex(
    `<a href="/undergraduate/programs/b-bse/">x</a><a href="/undergraduate/programs/a-ba/">x</a><a href="/undergraduate/programs/a-ba/">dup</a>` +
      `<a href="/undergraduate/programs/z-minor/">m</a><a href="/undergraduate/programs/y-certificate/">c</a><a href="/undergraduate/programs.pdf">p</a>`,
  );
  assert.deepEqual(idx, ["a-ba", "b-bse"]);
  assert.equal(planCourseCode("CIS&#160;1200"), "CIS 1200");
  assert.equal(planCourseCode("cis1200"), "CIS 1200");
  assert.equal(planCourseCode("Elective"), null);
});

Deno.test("planGrid: catalog titles map to program codes only when they agree", () => {
  const progs = [
    { code: "CSCI-BSE-NCON", title: "Computer Science BSE (No Concentration)" },
    { code: "CSCI-BSE-SYS", title: "Computer Science BSE (Systems)" },
    { code: "CSCI-BA", title: "Computer Science BA - College 2nd Major ONLY" },
    { code: "FNCS-BS", title: "Finance BS" },
    { code: "PHIL-BA-GPH", title: "Philosophy BA (General Philosophy)" },
    { code: "PHIL-BA-PMP", title: "Philosophy BA (Moral and Political Philosophy)" },
    { code: "PHIL-MINOR", title: "Minor in Philosophy" },
    { code: "MGMT-BS-GEN", title: "Management BS (General)" },
    { code: "MGMT-BS-ORGS", title: "Management BS (Organizational Effectiveness)" },
  ];
  // The catalog words a Wharton track as "Management, BS: General Track".
  assert.deepEqual(mapTitleToCodes("Management, BS: General Track", progs), ["MGMT-BS-GEN"]);
  assert.deepEqual(mapTitleToCodes("Management, BS", progs), ["MGMT-BS-GEN", "MGMT-BS-ORGS"]);
  assert.deepEqual(mapTitleToCodes("Computer Science, BSE", progs), ["CSCI-BSE-NCON", "CSCI-BSE-SYS"]);
  assert.deepEqual(mapTitleToCodes("Finance, BS", progs), ["FNCS-BS"]);
  assert.deepEqual(mapTitleToCodes("Philosophy: General Philosophy, BA", progs), ["PHIL-BA-GPH"]);
  assert.deepEqual(mapTitleToCodes("Philosophy (Moral and Political Philosophy), BA", progs), ["PHIL-BA-PMP"]);
  // A named track that no program carries is not matched to its siblings.
  assert.deepEqual(mapTitleToCodes("Computer Science (Quantum), BSE", progs), []);
  // The credential must agree; an unknown program maps to nothing.
  assert.deepEqual(mapTitleToCodes("Computer Science, BS", progs), []);
  assert.deepEqual(mapTitleToCodes("Underwater Basket Weaving, BA", progs), []);
  assert.deepEqual(mapTitleToCodes("Nonsense with no credential", progs), []);
});

const SAMPLE: SamplePlan = {
  code: "TEST-BSE", slug: "test-bse", title: "Test, BSE", totalCu: 2,
  terms: [{ year: 1, season: "fall", cu: 1, rows: [{ codes: ["ABC 1000"], cu: 1 }, { label: "Elective", cu: null }] }],
};

Deno.test("planGrid: validSamplePlan accepts what the script writes and refuses the rest", () => {
  assert.ok(validSamplePlan(SAMPLE));
  assert.ok(validSamplePlan(parsePlanGrid(PAGE) && { code: "X", slug: "x", title: "t", ...parsePlanGrid(PAGE)! }));
  assert.ok(!validSamplePlan(null));
  assert.ok(!validSamplePlan({ ...SAMPLE, terms: [] }));
  assert.ok(!validSamplePlan({ ...SAMPLE, terms: [{ year: 1, season: "winter", cu: 1, rows: [] }] }));
  assert.ok(!validSamplePlan({ ...SAMPLE, terms: [{ year: 1, season: "fall", cu: "1", rows: [] }] }));
  assert.ok(!validSamplePlan({ ...SAMPLE, terms: [{ year: 1, season: "fall", cu: 1, rows: [{ codes: "ABC 1000", cu: 1 }] }] }));
  assert.ok(!validSamplePlan({ ...SAMPLE, code: 5 }));
});

// ---- the loader -------------------------------------------------------------

const BASE = "https://example.test/penn-data";
const progs = { cs: { code: "TEST-BSE" }, wh: { code: "OTHER-BS" } };

Deno.test("loadSamplePlans: a plan is read, a missing file is silent, the cache serves the second call", async () => {
  clearPackCache();
  const calls: string[] = [];
  const fetchImpl = (async (input: string | URL | Request) => {
    const url = String(input);
    calls.push(url);
    if (url === `${BASE}/plans/TEST-BSE.json`) return new Response(JSON.stringify(SAMPLE), { status: 200 });
    return new Response("nope", { status: 404 });
  }) as typeof fetch;
  const r = await loadSamplePlans({ baseUrl: BASE + "/", programs: progs, fetchImpl });
  assert.deepEqual(Object.keys(r), ["cs"]);
  assert.equal(r.cs.code, "TEST-BSE");
  assert.equal(calls.length, 2);
  await loadSamplePlans({ baseUrl: BASE, programs: progs, fetchImpl });
  assert.equal(calls.length, 2, "a warm isolate refetches neither the plan nor the miss");
});

Deno.test("loadSamplePlans: bad JSON, wrong shape, a throw, a hang and an aborted caller all read as no plan", async () => {
  const run = (impl: () => Promise<Response>, over: { signal?: AbortSignal; deadline?: number; clock?: () => number } = {}) => {
    clearPackCache();
    return loadSamplePlans({ baseUrl: BASE, programs: { cs: { code: "TEST-BSE" } }, fetchImpl: impl as unknown as typeof fetch, ...over });
  };
  assert.deepEqual(await run(async () => new Response("{not json", { status: 200 })), {});
  assert.deepEqual(await run(async () => new Response(JSON.stringify({ code: "x", terms: "no" }), { status: 200 })), {});
  assert.deepEqual(await run(async () => { throw new Error("boom"); }), {});
  assert.deepEqual(await run(async () => new Response("x".repeat(300_000), { status: 200 })), {});
  const ctl = new AbortController();
  ctl.abort();
  assert.deepEqual(await run(async () => new Response(JSON.stringify(SAMPLE), { status: 200 }), { signal: ctl.signal }), {});
  // Past the deadline nothing is even requested.
  let called = false;
  const late = await run(async () => { called = true; return new Response(JSON.stringify(SAMPLE), { status: 200 }); }, { deadline: 0, clock: () => 10 });
  assert.deepEqual(late, {});
  assert.equal(called, false);
  // A hung request is cut off by the plan ceiling (a short deadline stands in for it).
  const hung = await run(() => new Promise<Response>(() => {}), { deadline: Date.now() + 30 });
  assert.deepEqual(hung, {});
});

// ---- the planner -------------------------------------------------------------

const course = (code: string, offered = "fs", prerequisites?: string, credits = 1): CatalogCourse => ({
  code, title: `${code} title`, credits, attributes: [], prerequisites,
  offered: { fall: offered.includes("f"), spring: offered.includes("s"), summer: offered.includes("u") },
});
const oneSlot = (code: string): Slot => ({
  id: `d|b|${code}`, degreeId: "d", degreeLabel: "test", label: code, blockTitle: "b", blockId: "b", blockType: "OTHER",
  need: 1, unit: "courses", anyOf: [{ kind: "courses", codes: [code] }], exclude: [], group: "other",
});
const setup = (codes: string[], over: Record<string, Partial<CatalogCourse>> = {}) => {
  const degree: Degree = { id: "d", label: "test", college: "EU", slots: codes.map(oneSlot), applied: [] };
  const courses: Record<string, CatalogCourse> = {};
  for (const c of codes) courses[c] = { ...course(c), ...(over[c] ?? {}) };
  const catalog: CatalogSnapshot = { courses, attributeIndex: {}, cisTechElective: {}, semesters: ["2026C", "2027A"] };
  const req = (extra: Partial<PlanRequest> = {}): PlanRequest => ({
    degrees: [degree], taken: [], history: {}, currentTerm: "202610", allowSummer: false, ...extra,
  });
  return { catalog, req };
};
const termOf = (r: PlanResult, code: string) => r.schedule.find((t) => t.courses.some((c) => c.code === code))?.term;
const gridOf = (...terms: { season: "fall" | "spring"; cu: number | null; codes: string[] }[]): SamplePlan => ({
  code: "T", slug: "t", title: "T", totalCu: null,
  terms: terms.map((t, i) => ({
    year: Math.floor(i / 2) + 1, season: t.season, cu: t.cu, rows: t.codes.map((c) => ({ codes: [c], cu: 1 })),
  })),
});
const SIX = ["ABC 1000", "ABC 1010", "ABC 1020", "ABC 1030", "ABC 1040", "ABC 1050"];

Deno.test("sample plan: no plan, an empty one or one that names nothing is exactly today's plan", () => {
  const { catalog, req } = setup(SIX);
  const plain = JSON.stringify(plan(req(), catalog));
  assert.equal(JSON.stringify(plan(req({ samplePlans: [] }), catalog)), plain);
  const blank: SamplePlan = { code: "T", slug: "t", title: "T", totalCu: null, terms: [{ year: 1, season: "fall", cu: null, rows: [{ label: "Elective", cu: null }] }] };
  assert.equal(JSON.stringify(plan(req({ samplePlans: [blank] }), catalog)), plain);
  const stranger = gridOf({ season: "fall", cu: null, codes: ["QQQ 9999"] });
  assert.equal(JSON.stringify(plan(req({ samplePlans: [stranger] }), catalog)), plain);
});

Deno.test("sample plan: the course the grid puts first is scheduled first; without it, code order", () => {
  const { catalog, req } = setup(SIX);
  const plain = plan(req(), catalog);
  assert.equal(termOf(plain, "ABC 1000"), "202630");
  assert.equal(termOf(plain, "ABC 1050"), "202710");
  // The grid lists them backwards, one per term for six terms: the variant
  // that spreads them over six terms would finish four terms later and is
  // refused, so only the order (and, where it costs nothing, the season) is taken.
  const grid = gridOf(
    { season: "fall", cu: 1, codes: ["ABC 1050"] }, { season: "spring", cu: 1, codes: ["ABC 1040"] },
    { season: "fall", cu: 1, codes: ["ABC 1030"] }, { season: "spring", cu: 1, codes: ["ABC 1020"] },
    { season: "fall", cu: 1, codes: ["ABC 1010"] }, { season: "spring", cu: 1, codes: ["ABC 1000"] },
  );
  const shaped = plan(req({ samplePlans: [grid] }), catalog);
  assert.equal(termOf(shaped, "ABC 1050"), "202630");
  assert.equal(termOf(shaped, "ABC 1000"), "202710");
  assert.equal(shaped.chosen, plain.chosen);
  assert.equal(shaped.scenarios.find((s) => s.id === "standard")!.finishTerm, plain.scenarios.find((s) => s.id === "standard")!.finishTerm);
});

Deno.test("sample plan: the grid's term loads are used only when they cost no semester", () => {
  const { catalog, req } = setup(SIX);
  // Plain: five courses in fall, one in spring. The grid's 3 + 3 finishes the
  // same term, so its balanced shape is kept.
  const grid = gridOf(
    { season: "fall", cu: 3, codes: ["ABC 1050", "ABC 1040", "ABC 1030"] },
    { season: "spring", cu: 3, codes: ["ABC 1020", "ABC 1010", "ABC 1000"] },
  );
  const shaped = plan(req({ samplePlans: [grid] }), catalog);
  assert.equal(shaped.schedule.find((t) => t.term === "202630")!.courses.length, 3);
  assert.equal(termOf(shaped, "ABC 1020"), "202710");
  // A student who named a load gets that load, not the grid's.
  const named = plan(req({ samplePlans: [grid], maxLoad: 6 }), catalog);
  assert.equal(named.schedule.find((t) => t.term === "202630")!.courses.length, 6);
});

Deno.test("sample plan: a grid season is followed when the finish does not move", () => {
  const { catalog, req } = setup(["ABC 2000", "ABC 2010", "ABC 2020"], { "ABC 2010": { prerequisites: "ABC 2000" } });
  const plain = plan(req(), catalog);
  assert.equal(termOf(plain, "ABC 2020"), "202630");
  const grid = gridOf({ season: "fall", cu: null, codes: ["ABC 2000"] }, { season: "spring", cu: null, codes: ["ABC 2010", "ABC 2020"] });
  const shaped = plan(req({ samplePlans: [grid] }), catalog);
  assert.equal(termOf(shaped, "ABC 2020"), "202710");
  assert.equal(termOf(shaped, "ABC 2000"), "202630");
  // A lone course the grid takes in spring would finish a term later, so it
  // stays where it was: the grid never costs the student a semester.
  const solo = setup(["ABC 2020"]);
  const spring = gridOf({ season: "spring", cu: null, codes: ["ABC 2020"] });
  assert.equal(termOf(plan(solo.req({ samplePlans: [spring] }), solo.catalog), "ABC 2020"), "202630");
});

Deno.test("sample plan: grid order outranks grid season when both cannot be had", () => {
  // A chain D -> E -> F keeps the plan three terms long, so there is slack to
  // move A into fall. Moving A (the grid's first course) past B (its second)
  // to reach the season would reverse the grid's order; the order wins.
  const codes = ["ABC 3000", "ABC 3010", "ABC 4000", "ABC 4010", "ABC 4020"];
  const { catalog, req } = setup(codes, { "ABC 4010": { prerequisites: "ABC 4000" }, "ABC 4020": { prerequisites: "ABC 4010" } });
  const grid = gridOf({ season: "fall", cu: null, codes: ["ABC 3000"] }, { season: "spring", cu: null, codes: ["ABC 3010"] });
  const r = plan({ ...req({ samplePlans: [grid] }), currentTerm: "202630" }, catalog);
  assert.ok(termOf(r, "ABC 3000")! <= termOf(r, "ABC 3010")!, `A ${termOf(r, "ABC 3000")} B ${termOf(r, "ABC 3010")}`);
});

Deno.test("sample plan: prerequisites and the senior pair still win over the grid", () => {
  const { catalog, req } = setup(["ABC 2000", "ABC 2010"], { "ABC 2010": { prerequisites: "ABC 2000" } });
  const backwards = gridOf({ season: "fall", cu: null, codes: ["ABC 2010"] }, { season: "spring", cu: null, codes: ["ABC 2000"] });
  const r = plan(req({ samplePlans: [backwards] }), catalog);
  assert.ok(termOf(r, "ABC 2000")! < termOf(r, "ABC 2010")!);
});

Deno.test("sample plan: gridShift counts fall and spring terms lived through", () => {
  assert.equal(gridShift({}, "202630"), 0);
  assert.equal(gridShift({ "202530": ["A 1000"], "202610": ["A 1001"], "202620": ["A 1002"], "202630": ["A 1003"], "202710": ["A 1004"] }, "202630"), 3);
});

// ---- pins and per-term limits -----------------------------------------------

Deno.test("pins: a pinned course goes where the student said, and the plan says so", () => {
  const { catalog, req } = setup(SIX);
  const free = plan(req(), catalog);
  assert.equal(termOf(free, "ABC 1030"), "202630");
  const r = plan(req({ pins: [{ code: "abc 1030", term: "202710" }] }), catalog);
  assert.equal(termOf(r, "ABC 1030"), "202710");
  assert.ok(r.notes.includes("ABC 1030 is in spring 2027, as you asked"));
});

Deno.test("pins: the pinned term is held even though other courses rank first", () => {
  // Six one-credit courses, five per term at the standard load: without the
  // reservation the first five by code would fill spring and the pin would miss.
  const { catalog, req } = setup([...SIX, "ABC 1060", "ABC 1070", "ABC 1080", "ABC 1090", "ABC 1100"]);
  const r = plan(req({ pins: [{ code: "ABC 1100", term: "202630" }] }), catalog);
  assert.equal(termOf(r, "ABC 1100"), "202630");
});

Deno.test("pins: what cannot be honoured is reported, never silent", () => {
  const { catalog, req } = setup(["ABC 1000", "ABC 1010", "ABC 1020"], { "ABC 1010": { offered: { fall: true, spring: false, summer: false } } });
  const r = plan(req({
    taken: [],
    pins: [
      { code: "ABC 1010", term: "202710" }, // fall only
      { code: "ABC 9999", term: "202710" }, // not in the catalogue
      { code: "ABC 1020", term: "209910" }, // outside the horizon
    ],
  }), catalog);
  assert.ok(r.notes.some((n) => n.startsWith("could not put ABC 1010 in spring 2027 (it is not offered then)")));
  assert.equal(termOf(r, "ABC 1010"), "202630");
  assert.ok(r.notes.some((n) => n.includes("could not put ABC 9999") && n.includes("not in Penn's course catalogue data")));
  assert.ok(r.notes.some((n) => n.includes("could not put ABC 1020") && n.includes("outside the terms planned")));
  // A taken course cannot be pinned; a course the plan does not need is not added.
  const t = plan(req({ taken: ["ABC 1000"], pins: [{ code: "ABC 1000", term: "202630" }] }), catalog);
  assert.ok(t.notes.some((n) => n.includes("could not put ABC 1000") && n.includes("already taken")));
  const extra = setup(["ABC 1000"]);
  extra.catalog.courses["ZZZ 4000"] = course("ZZZ 4000");
  const u = plan(extra.req({ pins: [{ code: "ZZZ 4000", term: "202630" }] }), extra.catalog);
  assert.equal(termOf(u, "ZZZ 4000"), undefined);
  assert.ok(u.notes.some((n) => n.includes("ZZZ 4000 is not needed for any open requirement")));
});

Deno.test("pins: a pin never breaks a prerequisite", () => {
  const { catalog, req } = setup(["ABC 2000", "ABC 2010"], { "ABC 2010": { prerequisites: "ABC 2000" } });
  const r = plan(req({ pins: [{ code: "ABC 2010", term: "202630" }, { code: "ABC 2000", term: "202710" }] }), catalog);
  assert.ok(termOf(r, "ABC 2000")! < termOf(r, "ABC 2010")!);
  assert.ok(r.notes.some((n) => n.includes("could not put")));
});

Deno.test("term limits: a limited term holds no more than asked, and the plan says so", () => {
  const { catalog, req } = setup(SIX);
  const r = plan(req({ termMax: [{ term: "202630", maxCu: 2 }] }), catalog);
  assert.equal(r.schedule.find((t) => t.term === "202630")!.courses.length, 2);
  assert.ok(r.notes.includes("fall 2026 is held to 2 cu, as you asked"));
  // Registered credits count against the limit.
  const reg = plan(req({ registered: { "202630": 3 }, termMax: [{ term: "202630", maxCu: 2 }] }), catalog);
  assert.ok(reg.notes.some((n) => n.includes("already has 3 cu registered, above your 2 cu limit")));
  assert.equal(termOf(reg, "ABC 1000") === "202630", false);
});

// ---- the first call's reading -----------------------------------------------

const body = () =>
  parseDegreeAdvisorBody({
    question: "q", history: [], context: "c", terms: [{ code: "202730", label: "Fall 2027" }], addable: [], now: "2026-12-13T12:00:00Z",
  })!;

Deno.test("intent: pins and term limits are read strictly and only when present", () => {
  const none = readDegreeIntent(JSON.stringify({ intent: "plan" }), body());
  assert.equal("pins" in none.params, false);
  assert.equal("termLoads" in none.params, false);
  const r = readDegreeIntent(JSON.stringify({
    intent: "plan",
    pins: [
      { code: "cis  3200", term: "202730" }, { code: "CIS 3200", term: "202810" }, // repeat: first wins
      { code: "nonsense", term: "202730" }, { code: "CIS 4710", term: "2027" }, { code: 5, term: "202730" }, "x", null,
    ],
    termLoads: [
      { term: "202710", maxCu: 4 }, { term: "202710", maxCu: 3 }, { term: "202710x", maxCu: 4 },
      { term: "202810", maxCu: 0 }, { term: "202810", maxCu: 40 }, { term: "202810", maxCu: "4" },
    ],
  }), body());
  assert.deepEqual(r.params.pins, [{ code: "CIS 3200", term: "202730" }]);
  assert.deepEqual(r.params.termLoads, [{ term: "202710", maxCu: 4 }]);
});
