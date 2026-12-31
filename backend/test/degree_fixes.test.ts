// One focused test per planner fault the simulator (sim/degree) found. Data is
// invented.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { plan } from "../supabase/functions/_shared/degreePlanner/planner.ts";
import { runEngine, withoutCourses } from "../supabase/functions/_shared/degreePlanner/engine.ts";
import { clearCatalogCache, normalizeCourseCode } from "../supabase/functions/_shared/degreePlanner/catalog.ts";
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
function run(slots: Slot[], catalog: CatalogSnapshot, over: Partial<PlanRequest> = {}): PlanResult {
  const degrees: Degree[] = [{ id: "d", label: "deg", college: "AS", slots, applied: [] }];
  return plan({ degrees, taken: [], history: {}, currentTerm: "202630", ...over }, catalog);
}
const codes = (r: PlanResult) => r.schedule.flatMap((t) => t.courses.map((c) => c.code)).sort();
const termOf = (r: PlanResult, code: string) => r.schedule.find((t) => t.courses.some((c) => c.code === code))?.term;

Deno.test("fix 1: the student's load is a ceiling in every scenario, missed target included", () => {
  const list = Array.from({ length: 12 }, (_, i) => course(`ABC ${2000 + i}`, `Course ${i}`));
  const r = run([slot("twelve", [range("ABC")], 12)], snap(...list), {
    maxLoad: 4, targetTerm: "202730", registered: { "202710": 1 }, assumeApprovals: true,
  });
  assert(r.scenarios.every((s) => s.maxLoad <= 4), JSON.stringify(r.scenarios.map((s) => s.maxLoad)));
  assert(r.schedule.every((t) => t.credits + (t.registeredCredits ?? 0) <= 4));
  assert(r.notes.some((n) => n.startsWith("this does not fit by")));
});

Deno.test("fix 2: letter-suffixed codes are codes, and a suffixed taken course rules out its twin", () => {
  assertEquals(normalizeCourseCode("engr 3300a"), "ENGR 3300A");
  const catalog = snap(
    course("CBE 3300A", "Fluids", { credits: 0.5, crosslistings: ["ENGR 3300A"] }),
    course("CBE 3400", "Heat"),
  );
  const r = run([slot("one", [range("CBE")])], catalog, { taken: ["ENGR 3300A"] });
  assertEquals(codes(r), ["CBE 3400"]);
});

const fx = JSON.parse(Deno.readTextFileSync(new URL("./fixtures/degree-audits-synthetic.json", import.meta.url)));

Deno.test("fix 2: the engine never returns a course it has not checked for cross-listings", async () => {
  clearCatalogCache();
  // Six humanities courses; the first five are each a course the student took
  // under another subject, and each shows that only when its detail is read.
  const humanities = [0, 1, 2, 3, 4, 5].map((i) => `HIST 100${i}`);
  const audits = [{ degreeId: "wh", label: "management", audit: fx.whMgmt }];
  const explicit = degreesFromAudits(audits).degrees.flatMap((d) =>
    d.slots.flatMap((s) => s.anyOf.flatMap((e) => (e.kind === "courses" ? e.codes : [])))
  );
  const slug = (c: string) => c.replace(" ", "-");
  const fetchImpl = (async (input: string | URL | Request) => {
    const url = String(input);
    const json = (v: unknown) => new Response(JSON.stringify(v), { status: 200 });
    let m = url.match(/\/search\/courses\/\?attributes=(\w+)/);
    if (m) return json(m[1] === "WUHM" ? humanities.map((c) => ({ id: slug(c), title: `${c} title`, credits: 1 })) : []);
    if (/\/base\/\w+\/courses\/$/.test(url)) {
      return json([...explicit, ...humanities].map((c) => ({ id: slug(c), title: `${c} title`, credits: 1 })));
    }
    m = url.match(/\/courses\/([A-Z]+-\d{4})\/$/);
    if (m) {
      const n = /^HIST-100([0-4])$/.exec(m[1]);
      return json({ id: m[1], title: `${m[1].replace("-", " ")} title`, credits: 1, crosslistings: n ? [`AFRC-200${n[1]}`] : [] });
    }
    return new Response("nope", { status: 404 });
  }) as typeof fetch;
  const out = await runEngine({
    structured: { audits, history: { "202610": [0, 1, 2, 3, 4].map((i) => `AFRC 200${i}`) }, currentTerm: "202630" },
    intent: { targetTerm: null, maxLoad: null, allowSummer: null, waive: [], avoid: [], prefer: [] },
    fetchImpl, now: new Date("2026-11-15T17:00:00Z"), pennData: null,
  });
  const planned = out.plan.schedule.flatMap((t) => t.courses.map((c) => c.code));
  assertEquals(planned.filter((c) => humanities.slice(0, 5).includes(c)), []);
  assert(planned.includes("HIST 1005"), planned.join(", "));
});

Deno.test("fix 2: a dropped course is reported unfilled and the counts come down", () => {
  const catalog = snap(course("ABC 2000", "One"), course("ABC 2001", "Two"));
  const s = slot("two", [range("ABC")], 2);
  const r = run([s], catalog);
  const out = withoutCourses(r, [{ id: "d", label: "deg", college: "AS", slots: [s], applied: [] }], (c) =>
    c === "ABC 2000" ? "unchecked" : null);
  assertEquals(codes(out), ["ABC 2001"]);
  assertEquals(out.remainingCredits, 1);
  assertEquals(out.unfilled.map((u) => u.slotId), ["d|b|two"]);
  assertEquals(out.coverage[0].complete, false);
});

Deno.test("fix 3: one title and number under two subjects is one course", () => {
  const catalog = snap(
    course("STAT 4760", "Applied Probability"), course("MKTG 4760", "Applied Probability"),
    course("BEPP 2640", "Climate Markets"), course("ACCT 2640", "Climate Markets"),
    course("MKTG 3000", "Other"), course("PHYS 3359", "Machine Learning"), course("CIS 5200", "Machine Learning"),
  );
  assertEquals(codes(run([slot("m", [range("MKTG")])], catalog, { taken: ["STAT 4760"] })), ["MKTG 3000"]);
  const both = run([slot("a", [named("BEPP 2640")]), slot("b", [range("ACCT")])], catalog);
  assertEquals(codes(both), ["BEPP 2640"]);
  assertEquals(codes(run([slot("c", [named("CIS 5200")])], catalog, { taken: ["PHYS 3359"] })), ["CIS 5200"]);
});

Deno.test("fix 4: a cross-listed course is shown under the code the rule names, never the MBA twin", () => {
  const catalog = snap(
    course("FNCE 7210", "Real Estate Investments", { crosslistings: ["REAL 2090"] }),
    course("REAL 2090", "Real Estate Investments", { crosslistings: ["FNCE 7210"] }),
  );
  assertEquals(codes(run([slot("named", [named("REAL 2090")])], catalog)), ["REAL 2090"]);
  assertEquals(codes(run([slot("own", [range("REAL")])], catalog)), ["REAL 2090"]);
  assertEquals(codes(run([slot("swept", [{ kind: "attribute", codes: ["WUFN"] }])], {
    ...catalog, attributeIndex: { WUFN: ["FNCE 7210"] },
  })), ["REAL 2090"]);
  const twice = run([slot("a", [named("REAL 2090")]), slot("b", [named("FNCE 7210")])], catalog);
  assertEquals(codes(twice).length, 1);
});

Deno.test("fix 5: a code the catalogue does not hold is used only when nothing real qualifies", () => {
  const rule = [named("WRIT 0998"), range("WRIT", 0, 991)];
  const catalog = snap(course("WRIT 0020", "Craft of Prose"));
  assertEquals(codes(run([slot("w", rule)], catalog)), ["WRIT 0020"]);
  assertEquals(codes(run([slot("w", rule)], snap(course("ABC 2000", "Other")))), ["WRIT 0998"]);
  assertEquals(codes(run([slot("w", rule)], catalog, { taken: ["WRIT 0940"] })), ["WRIT 0020"]);
});

Deno.test("fix 6: part I comes a term before part II, and never after II is taken", () => {
  const catalog = snap(
    course("CHEM 2410", "Organic Chemistry I"), course("CHEM 2420", "Organic Chemistry II"),
    course("CHEM 2500", "Analysis"),
  );
  const r = run([slot("two", [named("CHEM 2420")]), slot("one", [named("CHEM 2410")])], catalog);
  assert(termOf(r, "CHEM 2410")! < termOf(r, "CHEM 2420")!);
  assertEquals(codes(run([slot("any", [range("CHEM")])], catalog, { taken: ["CHEM 2420"] })), ["CHEM 2500"]);
  const only = run([slot("req", [named("CHEM 2410")])], catalog, { taken: ["CHEM 2420"] });
  assertEquals(codes(only), ["CHEM 2410"]);
});

Deno.test("fix 7: a 1000-level introduction is left out when something else qualifies", () => {
  const catalog = snap(
    course("MGMT 1110", "Intro", { sections: 20 }), course("MGMT 2500", "Upper"),
    course("MGMT 2300", "A"), course("MGMT 2400", "B"),
  );
  const taken = ["MGMT 2300", "MGMT 2400"];
  assertEquals(codes(run([slot("m", [range("MGMT")])], catalog, { taken })), ["MGMT 2500"]);
  assertEquals(codes(run([slot("m", [named("MGMT 1110")])], catalog, { taken })), ["MGMT 1110"]);
});

Deno.test("fix 8: an attribute Penn's search cannot list is reported as that, and detail attributes fill it", () => {
  const s = slot("pre-1800", [{ kind: "attribute", codes: ["AH18"] }]);
  assert(run([s], snap()).unfilled[0].reason.includes("AH18"));
  assertEquals(codes(run([s], snap(course("HIST 0020", "Old World", { attributes: ["AH18"] })))), ["HIST 0020"]);
});
