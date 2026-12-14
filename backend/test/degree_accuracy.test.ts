// Accuracy rules for `degree-advisor` (2026-12): short answers, taken courses
// never recommended, and a planner that does not pick odd classes. All data is
// invented.
import { assert, assertEquals } from "jsr:@std/assert@1";
import {
  buildDegreeAdvice,
  buildDegreeAdvisorMessages,
  buildDegreeExplainMessages,
  DEGREE_ADVISOR_EXPLAIN_INSTRUCTIONS,
  DEGREE_ADVISOR_INSTRUCTIONS,
  type DegreeAdvisorBody,
} from "../supabase/functions/_shared/degreeAdvisor.ts";
import {
  buildTakenSet,
  clampAnswer,
  normalizeTakenCode,
  shapeAnswer,
  splitSentences,
  stripTakenRecommendations,
  takenFromStructured,
} from "../supabase/functions/_shared/degreeTaken.ts";
import { plan } from "../supabase/functions/_shared/degreePlanner/planner.ts";
import type {
  CatalogCourse,
  CatalogSnapshot,
  Degree,
  Eligibility,
  PlanRequest,
  Slot,
} from "../supabase/functions/_shared/degreePlanner/types.ts";

const words = (s: string) => s.split(/\s+/).filter(Boolean).length;

// ---- A. clampAnswer ---------------------------------------------------------

Deno.test("clampAnswer: keeps at most two sentences", () => {
  assertEquals(clampAnswer("One. Two. Three. Four."), "One. Two.");
  assertEquals(clampAnswer("Only one sentence here."), "Only one sentence here.");
  assertEquals(clampAnswer("  Spaced \n\n out.  Second  line. Third."), "Spaced out. Second line.");
  assertEquals(clampAnswer(""), "");
  assertEquals(clampAnswer("   "), "");
});

Deno.test("clampAnswer: never splits on decimals, codes or abbreviations", () => {
  const a = "At 5.5 cu a semester it finishes fall 2028. CIS 1200 and e.g. a minor are fine. Dropped sentence.";
  assertEquals(clampAnswer(a), "At 5.5 cu a semester it finishes fall 2028. CIS 1200 and e.g. a minor are fine.");
  assertEquals(splitSentences("It takes 6.5 cu. Next."), ["It takes 6.5 cu.", "Next."]);
  assertEquals(splitSentences("Take CIS 1200 (e.g. in fall) first. Then more."), ["Take CIS 1200 (e.g. in fall) first.", "Then more."]);
});

Deno.test("clampAnswer: caps at 45 words at a sentence end, else a word boundary, no ellipsis", () => {
  const long1 = Array.from({ length: 30 }, (_, i) => `Alpha${i}`).join(" ") + ".";
  const long2 = Array.from({ length: 30 }, (_, i) => `Beta${i}`).join(" ") + ".";
  // Two sentences are 60 words: only the first survives, whole.
  assertEquals(clampAnswer(`${long1} ${long2}`), long1);
  // One sentence of 60 words is cut on a word boundary.
  const huge = Array.from({ length: 60 }, (_, i) => `word${i}`).join(" ");
  const out = clampAnswer(huge);
  assert(words(out) <= 45, out);
  assert(out.endsWith("word44."), out);
  assert(!out.includes("…") && !out.includes("..."));
  // A cut that lands before a comma does not leave the comma.
  const commas = Array.from({ length: 60 }, (_, i) => `a${i},`).join(" ");
  assert(!/,\.$|,$/.test(clampAnswer(commas)));
});

Deno.test("shapeAnswer: scrubs then clamps; clamps alone without audits", () => {
  assertEquals(shapeAnswer("One. Two. Three."), "One. Two.");
  const t = buildTakenSet(["CIS 1200"]);
  assertEquals(
    shapeAnswer("Take CIS 1200 next. It ends in fall 2028. Done.", { isTaken: t.isTaken }),
    "It ends in fall 2028. Done.",
  );
});

Deno.test("prompts: one or two sentences, 40 words, and no forced extras", () => {
  assert(DEGREE_ADVISOR_INSTRUCTIONS.includes("one or two short sentences, 40 words at most"));
  assert(DEGREE_ADVISOR_EXPLAIN_INSTRUCTIONS.includes("one or two short sentences, 40 words at most"));
  assert(!DEGREE_ADVISOR_INSTRUCTIONS.includes("at most 150 words"));
  assert(!DEGREE_ADVISOR_EXPLAIN_INSTRUCTIONS.includes("170 words"));
  assert(!DEGREE_ADVISOR_EXPLAIN_INSTRUCTIONS.includes("ask your advisor:"));
  assert(!DEGREE_ADVISOR_INSTRUCTIONS.includes("say once, briefly, that the student should run the plan"));
  // The email stays a separate, longer field.
  assert(DEGREE_ADVISOR_EXPLAIN_INSTRUCTIONS.includes("under 300 words"));
});

// ---- B. taken ---------------------------------------------------------------

Deno.test("taken: codes are normalized, suffixes stripped, legacy numbers matched", () => {
  assertEquals(normalizeTakenCode("cis1200"), "CIS 1200");
  assertEquals(normalizeTakenCode("CIS-1200"), "CIS 1200");
  assertEquals(normalizeTakenCode("  cis   1200a "), "CIS 1200");
  const t = buildTakenSet(["CIS 1200A", "MATH 104", "stat-1010"]);
  assert(t.isTaken("CIS 1200"));
  assert(t.isTaken("cis1200"));
  assert(t.isTaken("CIS 1200A"));
  assert(t.isTaken("MATH 104"));
  assert(t.isTaken("MATH 1040"), "3-digit taken matches the renumbered 4-digit");
  assert(t.isTaken("STAT 1010"));
  assert(!t.isTaken("CIS 1210"));
  assert(!t.isTaken("MATH 1400"));
  // The other direction: a 3-digit candidate for a taken 4-digit course.
  const u = buildTakenSet(["CIS 1200"]);
  assert(u.isTaken("CIS 120"));
  assert(!u.isTaken("CIS 121"));
  assertEquals(buildTakenSet(["MATH 104"]).keys, ["MATH 104", "MATH 1040"]);
  assertEquals(buildTakenSet(["MATH 104"]).codes, ["MATH 104"]);
});

const fx = JSON.parse(Deno.readTextFileSync(new URL("./fixtures/degree-audits-synthetic.json", import.meta.url)));
const structured = (history: Record<string, string[]> = {}) => ({
  audits: [
    { degreeId: "cs", label: "computer science", audit: fx.cs },
    { degreeId: "wh", label: "management", audit: fx.whMgmt },
  ],
  history,
  currentTerm: "202630",
});

Deno.test("taken: structured request yields audit courses plus every history term", () => {
  const none = takenFromStructured(undefined);
  assertEquals(none.codes, []);
  const t = takenFromStructured(structured({ "202530": ["ZZZZ 1000"], "202710": ["yyyy 2000"] }));
  assert(t.isTaken("ZZZZ 1000"));
  assert(t.isTaken("YYYY 2000"), "a future registered term counts");
  assert(t.codes.length > 2, "applied audit courses are included");
});

const body = (over: Partial<DegreeAdvisorBody> = {}): DegreeAdvisorBody => ({
  question: "what should I add?",
  history: [],
  context: "AUDIT",
  terms: [{ code: "202730", label: "Fall 2027" }, { code: "202810", label: "Spring 2028" }],
  addable: ["CIS 1200", "CIS 4710", "MATH 1400", "MATH 104"],
  programs: [],
  requirements: [],
  now: "2026-12-01T12:00:00Z",
  round: 1,
  ...over,
});
const reply = (actions: unknown[], answer = "ok") => JSON.stringify({ actions, whatIf: null, planning: false, answer });
const add = (code: string, term = "202730") => ({ op: "add", code, term, toTerm: null, for: null });

Deno.test("old path: an add of a taken code is dropped, including legacy and suffixed spellings", () => {
  const taken = buildTakenSet(["CIS 1200", "MATH 140"]);
  const r = buildDegreeAdvice(reply([add("CIS 1200"), add("cis  4710"), add("MATH 1400"), add("MATH 104")]), body(), taken);
  assertEquals(r.actions.map((a) => a.code), ["CIS 4710", "MATH 104"]);
});

Deno.test("old path: a duplicate add in another term is dropped, the first kept; remove and move untouched", () => {
  const r = buildDegreeAdvice(reply([
    add("CIS 4710", "202730"), add("CIS 4710", "202810"),
    { op: "remove", code: "CIS 1200", term: "202730", toTerm: null, for: null },
    { op: "move", code: "CIS 1200", term: "202730", toTerm: "202810", for: null },
  ]), body());
  assertEquals(r.actions.map((a) => `${a.op}|${a.code}|${a.term}`), [
    "add|CIS 4710|202730", "remove|CIS 1200|202730", "move|CIS 1200|202730",
  ]);
});

Deno.test("old path: without a taken set nothing is dropped for being taken", () => {
  const r = buildDegreeAdvice(reply([add("CIS 1200")]), body());
  assertEquals(r.actions.map((a) => a.code), ["CIS 1200"]);
});

Deno.test("stripTakenRecommendations: removes a sentence recommending a taken course", () => {
  const t = buildTakenSet(["CIS 1200", "MATH 104"]);
  assertEquals(
    stripTakenRecommendations("I added CIS 1210 to fall. Also take CIS 1200 next term. That finishes spring 2028.", t.isTaken),
    "I added CIS 1210 to fall. That finishes spring 2028.",
  );
  assertEquals(stripTakenRecommendations("Try MATH 1040 for the math requirement.", t.isTaken, true), "Done.");
  assertEquals(stripTakenRecommendations("Try MATH 1040 for the math requirement.", t.isTaken, false),
    "I couldn't find a class you haven't taken for that.");
});

Deno.test("stripTakenRecommendations: keeps history sentences and untouched answers", () => {
  const t = buildTakenSet(["CIS 1200"]);
  const hist = "You already took CIS 1200. Add CIS 1210 in fall.";
  assertEquals(stripTakenRecommendations(hist, t.isTaken), hist);
  const counted = "CIS 1200 counts toward the core. Fall 2028 finishes it.";
  assertEquals(stripTakenRecommendations(counted, t.isTaken), counted);
  const clean = "Nothing to scrub here, 5.5 cu a term.";
  assertEquals(stripTakenRecommendations(clean, t.isTaken), clean);
  // A code that is not taken is not scrubbed.
  assertEquals(stripTakenRecommendations("Take CIS 4710.", t.isTaken), "Take CIS 4710.");
});

Deno.test("prompts carry a compact TAKEN line only for structured phones; the cached prefix is unchanged", () => {
  const plain = buildDegreeAdvisorMessages(body());
  assert(!plain[plain.length - 1].content.includes("TAKEN"));
  const b = body({ structured: structured({ "202530": ["ZZZZ 1000"] }) });
  const m = buildDegreeAdvisorMessages(b);
  const last = m[m.length - 1].content;
  assert(last.includes("TAKEN (never suggest):") && last.includes("ZZZZ 1000"));
  assert(!m[0].content.includes("ZZZZ 1000") && !m[1].content.includes("ZZZZ 1000"), "the prefix does not carry it");
  const many = Array.from({ length: 400 }, (_, i) => `ABC ${1000 + i}`);
  const big = buildDegreeAdvisorMessages(body({ structured: structured({ "202530": many }) }));
  const line = big[big.length - 1].content.split("\n").find((l) => l.startsWith("TAKEN"))!;
  assert(line.split(", ").length <= 150, "capped");
});

Deno.test("explain prompt lists what is taken", () => {
  const b = body({ structured: structured({ "202530": ["ZZZZ 1000"] }) });
  // A plan is only read as JSON, so the smallest legal one is enough.
  const empty = { remainingCredits: 0, remainingCreditsWithoutOverlap: 0, scenarios: [], chosen: "standard", schedule: [], unfilled: [], petitions: [], approvals: [], coverage: [], advisorQuestions: [], notes: [] };
  const m = buildDegreeExplainMessages(b, empty as never, { targetTerm: null, maxLoad: null, loadApproved: null, assumeApprovals: null, allowSummer: null, waive: [], avoid: [], prefer: [] }, false);
  assert(m[1].content.includes("TAKEN (never suggest):") && m[1].content.includes("ZZZZ 1000"));
  assert(m[1].content.includes("EMAIL REQUESTED\nno"));
});

// ---- C and D. planner -------------------------------------------------------

function course(code: string, over: Partial<CatalogCourse> = {}): CatalogCourse {
  return {
    code, title: `${code} title`, credits: 1, attributes: [], offered: { fall: true, spring: true, summer: false }, ...over,
  };
}
function snapshot(list: CatalogCourse[]): CatalogSnapshot {
  const courses: Record<string, CatalogCourse> = {};
  const attributeIndex: Record<string, string[]> = {};
  for (const c of list) {
    courses[c.code] = c;
    for (const a of c.attributes) (attributeIndex[a] ??= []).push(c.code);
  }
  return { courses, attributeIndex, cisTechElective: {}, semesters: ["2026C"] };
}
const attr = (...codes: string[]): Eligibility[] => [{ kind: "attribute", codes }];
function oneSlot(anyOf: Eligibility[], over: Partial<Slot> = {}): Degree[] {
  const s: Slot = {
    id: "d|b|elective", degreeId: "d", degreeLabel: "x", label: "elective", blockTitle: "b", blockId: "b", blockType: "OTHER",
    need: 1, unit: "courses", anyOf, exclude: [], group: "other", ...over,
  };
  return [{ id: "d", label: "x", college: "AS", slots: [s], applied: [] }];
}
const request = (degrees: Degree[], over: Partial<PlanRequest> = {}): PlanRequest => ({
  degrees, taken: [], history: {}, currentTerm: "202630", ...over,
});
const codesOf = (r: ReturnType<typeof plan>) => r.schedule.flatMap((t) => t.courses.map((c) => c.code));

Deno.test("planner: independent study, thesis, research and special topics are never chosen from a sweep", () => {
  const cat = snapshot([
    course("HIST 1998", { attributes: ["XHUM"], title: "Misc" }),
    course("HIST 2010", { attributes: ["XHUM"], title: "Independent Study in History" }),
    course("HIST 2020", { attributes: ["XHUM"], title: "Senior Thesis" }),
    course("HIST 2030", { attributes: ["XHUM"], title: "Directed Research" }),
    course("HIST 2040", { attributes: ["XHUM"], title: "Special Topics: Ghosts" }),
    course("HIST 2050", { attributes: ["XHUM"], title: "Study Abroad Seminar" }),
    course("HIST 2060", { attributes: ["XHUM"], title: "Ancient Rome" }),
  ]);
  const r = plan(request(oneSlot(attr("XHUM"))), cat);
  assertEquals(codesOf(r), ["HIST 2060"]);
});

Deno.test("planner: a course Penn names for the requirement stays eligible whatever its title or number", () => {
  const cat = snapshot([course("HIST 1999", { title: "Independent Study" })]);
  const r = plan(request(oneSlot([{ kind: "courses", codes: ["HIST 1999"] }])), cat);
  assertEquals(codesOf(r), ["HIST 1999"]);
});

Deno.test("planner: an intro course below one the student took is not chosen", () => {
  const cat = snapshot([
    course("PHYS 0050", { attributes: ["XNS"] }),
    course("PHYS 0051", { attributes: ["XNS"] }),
    course("ASTR 0001", { attributes: ["XNS"] }),
  ]);
  const r = plan(request(oneSlot(attr("XNS")), { taken: ["PHYS 0150", "PHYS 0151"] }), cat);
  assertEquals(codesOf(r), ["ASTR 0001"]);
  // Named explicitly by Penn, the lower course is still allowed.
  const named = plan(request(oneSlot([{ kind: "courses", codes: ["PHYS 0050"] }]), { taken: ["PHYS 0150"] }), cat);
  assertEquals(codesOf(named), ["PHYS 0050"]);
  // Not past it: a different subject, or a 1000-level candidate, is untouched.
  const other = plan(request(oneSlot(attr("XNS")), { taken: ["CHEM 0150"] }), cat);
  assertEquals(codesOf(other).length, 1);
});

Deno.test("planner: no second-semester language course without the first", () => {
  const cat = snapshot([
    course("KORN 0110", { attributes: ["WUFL"], title: "Elementary Korean I" }),
    course("KORN 0120", { attributes: ["WUFL"], title: "Elementary Korean II" }),
    course("KORN 0210", { attributes: ["WUFL"], title: "Intermediate Korean I" }),
  ]);
  const lang = oneSlot(attr("WUFL"), { group: "wharton.language", unit: "cu" });
  const r = plan(request(lang), cat);
  assertEquals(codesOf(r), ["KORN 0110"]);
  // A student who already took Korean may continue the sequence.
  const cont = plan(request(lang, { taken: ["KORN 0110"] }), cat);
  assertEquals(codesOf(cont).length, 1);
  assert(codesOf(cont)[0] !== "KORN 0110");
  // A two-course language need keeps the opening of the sequence, not a bare second semester.
  const two = plan(request(oneSlot(attr("WUFL"), { group: "wharton.language", unit: "cu", need: 2 })), cat);
  assertEquals(codesOf(two).sort(), ["KORN 0110", "KORN 0120"]);
});

Deno.test("planner: a later-level title is excluded only in a subject a language requirement can reach", () => {
  const cat = snapshot([
    course("MATH 1410", { attributes: ["XMA"], title: "Calculus II" }),
  ]);
  const r = plan(request(oneSlot(attr("XMA"))), cat);
  assertEquals(codesOf(r), ["MATH 1410"]);
});

Deno.test("planner: a zero-credit course never fills a requirement unless Penn names it", () => {
  const cat = snapshot([
    course("COMM 0010", { attributes: ["XHUM"], credits: 0 }),
    course("COMM 1010", { attributes: ["XHUM"], credits: 1 }),
  ]);
  assertEquals(codesOf(plan(request(oneSlot(attr("XHUM"))), cat)), ["COMM 1010"]);
  const named = plan(request(oneSlot([{ kind: "courses", codes: ["COMM 0010"] }])), cat);
  assertEquals(codesOf(named), ["COMM 0010"]);
});

Deno.test("ranking: more sections beat a lower number", () => {
  const cat = snapshot([
    course("ECON 1000", { attributes: ["XSS"], sections: 1 }),
    course("ECON 1100", { attributes: ["XSS"], sections: 6 }),
  ]);
  assertEquals(codesOf(plan(request(oneSlot(attr("XSS"))), cat)), ["ECON 1100"]);
  // Missing sections read as zero, so equal-nothing falls through to level then code.
  const bare = snapshot([course("ECON 1100", { attributes: ["XSS"] }), course("ECON 1000", { attributes: ["XSS"] })]);
  assertEquals(codesOf(plan(request(oneSlot(attr("XSS"))), bare)), ["ECON 1000"]);
});

Deno.test("ranking: level fit follows how far along the student is", () => {
  const cat = snapshot([
    course("SOCI 1000", { attributes: ["XSS"] }),
    course("SOCI 3000", { attributes: ["XSS"] }),
  ]);
  const early = plan(request(oneSlot(attr("XSS"))), cat);
  assertEquals(codesOf(early), ["SOCI 1000"]);
  const history = { "202310": ["A 1"], "202330": ["A 1"], "202410": ["A 1"], "202430": ["A 1"], "202510": ["A 1"], "202530": ["A 1"], "202610": ["A 1"], "202630": ["A 1"] };
  const late = plan(request(oneSlot(attr("XSS")), { history }), cat);
  assertEquals(codesOf(late), ["SOCI 3000"]);
});

Deno.test("ranking: a course covering two requirements still beats one covering one", () => {
  const a: Slot = {
    id: "d|b|one", degreeId: "d", degreeLabel: "x", label: "one", blockTitle: "b", blockId: "b", blockType: "OTHER",
    need: 1, unit: "courses", anyOf: attr("XA"), exclude: [], group: "other",
  };
  const b: Slot = { ...a, id: "e|b|two", degreeId: "e", degreeLabel: "y", label: "two", anyOf: attr("XB") };
  const degrees: Degree[] = [
    { id: "d", label: "x", college: "AS", slots: [a], applied: [] },
    { id: "e", label: "y", college: "AS", slots: [b], applied: [] },
  ];
  const cat = snapshot([
    course("AAAA 1000", { attributes: ["XA"], sections: 9 }),
    course("BBBB 1000", { attributes: ["XB"], sections: 9 }),
    course("BOTH 3000", { attributes: ["XA", "XB"], sections: 1 }),
  ]);
  assertEquals(codesOf(plan(request(degrees), cat)), ["BOTH 3000"]);
});

Deno.test("ranking: the plan is deterministic", () => {
  const cat = snapshot([
    course("ECON 1000", { attributes: ["XSS"], sections: 3, quality: 3 }),
    course("ECON 1100", { attributes: ["XSS"], sections: 3, quality: 3 }),
  ]);
  const one = JSON.stringify(plan(request(oneSlot(attr("XSS"))), cat));
  for (let i = 0; i < 3; i++) assertEquals(JSON.stringify(plan(request(oneSlot(attr("XSS"))), cat)), one);
});

Deno.test("ranking: Penn's plan of study breaks a tie before sections", () => {
  const cat = snapshot([
    course("ECON 1000", { attributes: ["XSS"], sections: 9 }),
    course("ECON 1100", { attributes: ["XSS"], sections: 1 }),
  ]);
  const grid = {
    code: "X-BS", title: "X", totalCu: 1,
    terms: [{ season: "fall", cu: 1, rows: [{ codes: ["ECON 1100"] }] }],
  };
  const r = plan(request(oneSlot(attr("XSS")), { samplePlans: [grid as never] }), cat);
  assertEquals(codesOf(r), ["ECON 1100"]);
});

Deno.test("the scrub keeps a true statement that only names a taken course", () => {
  const t = buildTakenSet(["CIS 1210", "CIS 2400"]);
  for (const a of ["Yes, CIS 1210 was in fall 2025.", "This term you are in CIS 2400.", "CIS 1210 is done."]) {
    assertEquals(stripTakenRecommendations(a, t.isTaken), a);
  }
  assertEquals(stripTakenRecommendations("You could take CIS 1210 next.", t.isTaken),
    "I couldn't find a class you haven't taken for that.");
});

Deno.test("shapeAnswer drops a stray markup tag", () => {
  assertEquals(shapeAnswer("Your plan would count toward some of these.</answer>"),
    "Your plan would count toward some of these.");
  assertEquals(shapeAnswer("<answer>Spring 2027 is 6.5 cu.</answer>"), "Spring 2027 is 6.5 cu.");
});

Deno.test("clampAnswer joins a short list of small sentences rather than cutting it", () => {
  assertEquals(clampAnswer("Spring 2027: CIS 4120, FNCE 2190. Summer 2027: CIS 3200. Fall 2027: CIS 4000."),
    "Spring 2027: CIS 4120, FNCE 2190. Summer 2027: CIS 3200; Fall 2027: CIS 4000.");
});

Deno.test("shapeAnswer drops a stray closing brace", () => {
  assertEquals(shapeAnswer("It shows as met for Intro Business Stat I.}"), "It shows as met for Intro Business Stat I.");
});

Deno.test("shapeAnswer drops a quote and brace left from the JSON around the answer", () => {
  assertEquals(shapeAnswer('Your plan would count toward some of these."}'), "Your plan would count toward some of these.");
  assertEquals(shapeAnswer('He said "fine".'), 'He said "fine".');
});
