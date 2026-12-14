// CPU guard for the planner (2026-12: every whole-plan request died with "CPU
// Time exceeded" because the greedy pass scanned every course per step).
// Invented data sized like a dual-degree student: two degrees, about 25 open
// slots, a catalogue of about 2,500 courses with broad attribute lists.
import { strict as assert } from "node:assert";
import { plan } from "../supabase/functions/_shared/degreePlanner/planner.ts";
import type {
  CatalogCourse,
  CatalogSnapshot,
  Degree,
  Eligibility,
  Slot,
  SlotGroup,
} from "../supabase/functions/_shared/degreePlanner/types.ts";

const ATTRS = ["EUCU", "EUNS", "EUMA", "WUHM", "WUCN", "WUCU", "WUGE", "WUTI", "WUFL", "EUSS"];

function bigCatalog(): CatalogSnapshot {
  const courses: Record<string, CatalogCourse> = {};
  const attributeIndex: Record<string, string[]> = {};
  let seed = 12345;
  const rnd = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) / 0x7fffffff;
  const add = (code: string, attrs: string[]) => {
    courses[code] = {
      code, title: `${code} title`, credits: rnd() < 0.1 ? 0.5 : 1, attributes: attrs,
      offered: { fall: rnd() < 0.8, spring: rnd() < 0.8, summer: rnd() < 0.1 },
      sections: Math.floor(rnd() * 6), quality: Math.round(rnd() * 40) / 10,
    };
    for (const a of attrs) (attributeIndex[a] ??= []).push(code);
  };
  const subjects = ["CIS", "MATH", "STAT", "ESE", "MGMT", "ACCT", "FNCE", "OIDD", "BEPP", "MKTG", "LGST", "HIST", "RELS"];
  for (let i = 0; i < 47; i++) subjects.push(`Z${String.fromCharCode(65 + (i % 26))}${String.fromCharCode(65 + ((i * 7) % 26))}`);
  let n = 0;
  while (n < 2500) {
    const subj = subjects[n % subjects.length];
    const num = 1000 + ((n * 37) % 4000) + Math.floor(n / subjects.length);
    const code = `${subj} ${num}`;
    if (courses[code]) { n++; continue; }
    const attrs = ATTRS.filter(() => rnd() < 0.4);
    add(code, attrs);
    n++;
  }
  for (const c of ["CIS 1200", "CIS 1210", "CIS 2400", "CIS 2620", "CIS 3200", "CIS 4000", "CIS 4010", "CIS 3310", "MATH 2400", "ACCT 1020", "OIDD 1010", "MGMT 3010"]) {
    if (!courses[c]) add(c, []);
  }
  return { courses, attributeIndex, cisTechElective: {}, semesters: ["2026C", "2027A"] };
}

const opts = (...codes: string[]): Eligibility[] => [{ kind: "courses", codes }];
const attr = (...codes: string[]): Eligibility[] => [{ kind: "attribute", codes }];
function slot(d: string, label: string, group: SlotGroup, need: number, unit: "cu" | "courses", anyOf: Eligibility[], extra: Partial<Slot> = {}): Slot {
  return { id: `${d}|b|${label}`, degreeId: d, degreeLabel: d, label, blockTitle: "b", blockId: "b", blockType: "OTHER", need, unit, anyOf, exclude: [], group, ...extra };
}
function degrees(): Degree[] {
  const cs = [
    slot("cs", "Core 1200", "seas.core", 1, "courses", opts("CIS 1200")),
    slot("cs", "Core 1210", "seas.core", 1, "courses", opts("CIS 1210")),
    slot("cs", "Core 2400", "seas.core", 1, "courses", opts("CIS 2400")),
    slot("cs", "Core 2620", "seas.core", 1, "courses", opts("CIS 2620")),
    slot("cs", "Core 3200", "seas.core", 1, "courses", opts("CIS 3200")),
    slot("cs", "Senior Project #1", "seas.core", 1, "courses", opts("CIS 4000")),
    slot("cs", "Senior Project #2", "seas.core", 1, "courses", opts("CIS 4010")),
    slot("cs", "CIS Electives", "seas.core", 3, "courses", [{ kind: "range", subject: "CIS", from: 2000, to: 4999 }]),
    slot("cs", "Networking", "seas.core", 1, "courses", opts("CIS 3310")),
    slot("cs", "Calculus III", "seas.math", 1, "courses", opts("MATH 2400")),
    slot("cs", "Math Science Elective", "seas.math", 2, "courses", attr("EUNS", "EUMA")),
    slot("cs", "Technical Electives", "seas.techElective", 4, "cu", attr("EUCU")),
    slot("cs", "Social Science", "seas.general", 2, "cu", attr("EUSS")),
  ];
  const wh = [
    slot("wh", "Accounting II", "wharton.fundamental", 1, "cu", opts("ACCT 1020")),
    slot("wh", "Operations", "wharton.fundamental", 1, "cu", opts("OIDD 1010")),
    slot("wh", "Leadership", "wharton.leadership", 1, "cu", opts("MGMT 3010")),
    slot("wh", "Global Economy", "wharton.flex", 1, "cu", attr("WUGE")),
    slot("wh", "Technology Innovation", "wharton.flex", 1, "cu", attr("WUTI")),
    slot("wh", "Humanities", "wharton.liberal", 1, "cu", attr("WUHM")),
    slot("wh", "Cross-Cultural", "wharton.crossCultural", 3, "cu", attr("WUCN", "WUCU")),
    slot("wh", "Foreign Language", "wharton.language", 1, "cu", attr("WUFL")),
    slot("wh", "Business Breadth", "wharton.breadth", 2, "cu",
      [{ kind: "subject", subjects: ["ACCT", "BEPP", "FNCE", "MKTG", "OIDD", "STAT", "LGST"] }],
      { constraints: { distinctSubjects: true, excludeSubjects: ["MGMT"], minNumber: 2000 } }),
    slot("wh", "General Management Electives", "wharton.concentration", 3, "cu", [{ kind: "range", subject: "MGMT", from: 1011, to: 4180 }]),
    slot("wh", "Free Electives", "wharton.liberal", 4, "cu", [{ kind: "pattern", pattern: "@ @" }]),
  ];
  return [
    { id: "cs", label: "computer science", college: "EU", slots: cs, applied: [] },
    { id: "wh", label: "wharton", college: "WU", slots: wh, applied: [] },
  ];
}

Deno.test("planner: a dual-degree plan over a 2,500-course catalogue stays inside the CPU budget and is deterministic", () => {
  const cat = bigCatalog();
  assert.ok(Object.keys(cat.courses).length >= 2400);
  const run = () => plan({ degrees: degrees(), taken: [], history: {}, currentTerm: "202630" }, cat);
  const t0 = performance.now();
  const a = run();
  const ms = performance.now() - t0;
  // Pure compute, no network. Measured about a tenth of this on a laptop; the
  // bound is only there to catch a return of per-step scans of every course.
  assert.ok(ms < 1500, `planner took ${Math.round(ms)} ms`);
  assert.ok(a.schedule.length > 0);
  assert.equal(JSON.stringify(run()), JSON.stringify(a));
});
