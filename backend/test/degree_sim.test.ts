// The simulator's checker is what decides whether the planner is wrong, so it
// is tested on tiny hand-built plans. No network.

import assert from "node:assert/strict";

import { addCourse, type Audit, newCatalog } from "../sim/degree/catalogIndex.ts";
import { checkPlan, type Output } from "../sim/degree/checks.ts";
import { makeStudent, mulberry32, type Sources, type Student } from "../sim/degree/students.ts";

function catalog() {
  const cat = newCatalog();
  const add = (code: string, title: string, extra: { attributes?: string[]; crosslistings?: string[] } = {}) => {
    addCourse(cat, { code, title, credits: 1, semester: "2026C", ...extra });
    addCourse(cat, { code, semester: "2027A" });
  };
  add("CIS 1200", "Programming I");
  add("CIS 3200", "Algorithms");
  add("CIS 4500", "Databases", { crosslistings: ["CIS 5500"] });
  add("CIS 5500", "Database Systems", { crosslistings: ["CIS 4500"] });
  add("HIST 1000", "History", { attributes: ["WUHM"] });
  add("ENGL 1000", "Poetry", { attributes: ["WUHM"] });
  return cat;
}

const AUDIT: Audit = {
  goals: { college: "EU", degree: "BSE", majors: ["CSCI"] },
  courses: [],
  blocks: [{
    id: "b", type: "MAJOR", title: "Major",
    rules: [
      { id: "core", label: "Core", status: "open", needCourses: 1, advice: [{ code: "CIS 3200" }, { code: "CIS 1200" }, { code: "CIS 4500" }] },
      {
        id: "hum", label: "Humanities", status: "open", needCredits: 1, advice: [],
        children: [{ id: "i", label: "Any course(s) with attribute WUHM", status: "info" }],
      },
    ],
  }],
};

function student(taken: string[]): Student {
  return {
    id: "s0", seed: 0, tier: "fixture", description: "",
    structured: { audits: [{ degreeId: "d", label: "d", audit: structuredClone(AUDIT) }], history: { "202610": taken }, currentTerm: "202630" },
    intent: { targetTerm: null, maxLoad: null, allowSummer: null, waive: [], avoid: [], prefer: [] },
    truth: { taken, inProgress: [], registered: {}, satisfiedBy: {}, traps: [] },
  };
}

function plan(...courses: [string, string][]): Output {
  return {
    plan: {
      chosen: "standard",
      scenarios: [{ id: "standard", maxLoad: 5.5 }],
      unfilled: [],
      schedule: [{
        term: "202710",
        courses: courses.map(([code, rule]) => ({
          code, title: code, credits: 1, countsToward: [`d · ${rule}`], slotIds: [`d|b|${rule}`],
        })),
      }],
    },
  };
}

const rulesOf = (s: Student, o: Output) => checkPlan(s, o, catalog()).findings.map((f) => f.rule).sort();

Deno.test("sim checker: a clean plan passes", () => {
  assert.deepEqual(rulesOf(student([]), plan(["CIS 3200", "core"], ["HIST 1000", "hum"])), []);
});

Deno.test("sim checker: a taken course planned again is flagged", () => {
  assert.deepEqual(rulesOf(student(["CIS 3200"]), plan(["CIS 3200", "core"])), ["repeat-taken"]);
});

Deno.test("sim checker: a cross-listed twin of a taken course is flagged", () => {
  assert.deepEqual(rulesOf(student(["CIS 5500"]), plan(["CIS 4500", "core"])), ["repeat-taken"]);
});

Deno.test("sim checker: an overfilled slot is flagged", () => {
  assert.deepEqual(rulesOf(student([]), plan(["HIST 1000", "hum"], ["ENGL 1000", "hum"])), ["overfill"]);
});

Deno.test("sim checker: a course the rule does not accept is flagged", () => {
  assert.deepEqual(rulesOf(student([]), plan(["CIS 3200", "hum"])), ["wrong-slot"]);
});

Deno.test("sim: the generator's randomness comes from the seed alone", () => {
  const a = mulberry32(7), b = mulberry32(7);
  assert.deepEqual([a(), a(), a()], [b(), b(), b()]);
  const src: Sources = { catalog: catalog(), fixture: { cs: AUDIT, whMgmt: AUDIT, whUndeclared: AUDIT, whFinance: AUDIT }, packAudits: {} };
  const first = makeStudent(5, src, "fixture");
  const again = makeStudent(5, { ...src, catalog: catalog() }, "fixture");
  assert.deepEqual(first, again);
});

Deno.test("sim checker: a substitute for a course already on the record is flagged", () => {
  assert.ok(rulesOf(student(["CIS 1200"]), plan(["CIS 3200", "core"])).includes("record-has-option"));
});

// The order and load checks, on their own small catalogue.
function judge(courses: [string, string, string][], notes: string[] = [], unfilled: { label: string; reason: string }[] = []) {
  const cat = newCatalog();
  for (const [code, , title] of courses) {
    addCourse(cat, { code, title, credits: 1, semester: "2026C" });
    addCourse(cat, { code, semester: "2027A" });
  }
  const terms = [...new Set(courses.map((c) => c[1]))].sort();
  const out = {
    plan: {
      chosen: "standard",
      scenarios: [{ id: "standard", maxLoad: 5.5 }],
      unfilled,
      notes,
      schedule: terms.map((term) => ({
        term,
        courses: courses.filter((c) => c[1] === term).map(([code, , title]) => ({
          code, title, credits: 1,
          countsToward: [`d · ${code.startsWith("HIST") ? "Humanities" : /Senior/.test(title) ? "Senior Design" : "Core"}`],
          slotIds: [],
        })),
      })),
    },
  } as unknown as Output;
  return checkPlan(student([]), out, cat).findings.map((f) => f.rule);
}

Deno.test("sim checker: a lab before its lecture is flagged", () => {
  assert.ok(judge([["CHEM 1102", "202630", "Lab II"], ["CHEM 1022", "202710", "Chemistry II"]]).includes("halves-order"));
});

Deno.test("sim checker: senior work a year early is flagged", () => {
  const rules = judge([["ABC 4000", "202630", "Senior Design"], ["ABC 1000", "202710", "A"], ["ABC 1100", "202730", "B"], ["ABC 1200", "202810", "C"]]);
  assert.ok(rules.includes("senior-early"));
});

Deno.test("sim checker: an introduction left behind a breadth course is flagged", () => {
  const rules = judge([["HIST 1000", "202630", "History"], ["ABC 1000", "202730", "Intro"]]);
  assert.ok(!rules.includes("foundation-late"));
  const late = judge([["HIST 1000", "202630", "History"], ["XYZ 1000", "202710", "X"], ["ABC 1000", "202730", "Intro"]]);
  assert.ok(late.includes("foundation-late"), late.join());
});

Deno.test("sim checker: too many of one subject in a term is flagged", () => {
  const five = Array.from({ length: 5 }, (_, i): [string, string, string] => [`ABC ${3000 + i}`, "202630", `T${i}`]);
  assert.ok(judge(five).includes("lopsided"));
});

Deno.test("sim checker: a sentence with nothing to act on is flagged", () => {
  assert.ok(judge([["ABC 1000", "202630", "A"]], ["X could not be placed in the next 12 terms"]).includes("vague-wording"));
});

Deno.test("sim checker: a second half told apart by its number alone is flagged", () => {
  const cat = newCatalog();
  for (const code of ["MATH 5020", "MATH 5030"]) addCourse(cat, { code, title: "Abstract Algebra", credits: 1, semester: "2026C" });
  const s = student([]);
  const rules = (s.structured.audits[0].audit as Audit).blocks[0].rules;
  rules[0] = { id: "core", label: "Core", status: "open", needCourses: 2, advice: [{ code: "MATH 5020" }, { code: "MATH 5030" }] };
  const found = (...codes: [string, string][]) => checkPlan(s, plan(...codes), cat).findings.map((f) => f.rule);
  assert.ok(found(["MATH 5030", "core"]).includes("part-without-first"));
  assert.ok(!found(["MATH 5020", "core"], ["MATH 5030", "core"]).includes("part-without-first"));
});
