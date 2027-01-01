// Readable plan summaries for a person to check by eye: invented students
// across programs and stages, one markdown file each, in out/review/.
//
//   node --experimental-transform-types sim/degree/review.ts [directory under out/]

import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { runEngine } from "../../supabase/functions/_shared/degreePlanner/engine.ts";
import { answerKeyCodes, loadPlans } from "./answerKey.ts";
import { graduation } from "./graduation.ts";
import { makeFetch } from "./recordFetch.ts";
import type { AuditRule } from "./catalogIndex.ts";
import { loadSources, makeStudent, type Student } from "./students.ts";

// deno-lint-ignore no-explicit-any
(globalThis as any).Deno ??= { env: { get: () => undefined } };
const HERE = dirname(fileURLToPath(import.meta.url));
const OUT = join(HERE, "out", process.argv[2] ?? "review2");

const rec = makeFetch("replay", join(HERE, "snapshot", "penn-all.json.gz"));
const src = await loadSources(rec.fetch, true);
const keyed = answerKeyCodes(loadPlans(join(HERE, "snapshot", "plans.json.gz"))).filter((c) => src.packAudits[c]);
const all = Object.keys(src.packAudits).sort();

// Eight programs with a published plan of study (brand-new students), sixteen
// others spread over the catalogue at the three stages.
const answer = ["CSCI-BSE-NCON", "BE-BSE-NCON", "EE-BSE-NCON", "CMPE-BSE", "DMD-BSE", "NURS-BSN", "NRSC-BA", "ASCS-BAS"]
  .filter((c) => keyed.includes(c));
const others = ["ACCT-BS", "FNCS-BS", "MGMT-BS-GEN", "MKTG-BS", "ECON-BA", "HIST-BA-GEN", "ENGL-BA-NOV", "PSYC-BA",
  "MATH-BA-GEN", "BIOL-BA", "PHIL-BA-GEN", "MEAM-BSE-NCON", "MSE-BSE-BMBM", "COMM-BA-PPA", "SOCS-BA-SOI", "MUSC-BA"]
  .map((c) => src.packAudits[c] ? c : all.find((x) => x.startsWith(c.split("-")[0] + "-B") && !answer.includes(x))!)
  .filter(Boolean);
if (answer.length + others.length < 24) others.push(...all.filter((c) => c.endsWith("-BA") && !others.includes(c) && !answer.includes(c)).slice(0, 24 - answer.length - others.length));
const picks: { code: string; progress: number; fresh: boolean; seed: number }[] = [
  ...answer.map((code) => ({ code, progress: 0, fresh: true, seed: 200000 + keyed.indexOf(code) })),
  ...others.map((code, i) => ({ code, progress: [0.04, 0.5, 0.9][i % 3], fresh: false, seed: 100000 + all.indexOf(code) * 10 + (i % 3) })),
];

// Every requirement still open, with what is already applied and what is left.
const openRules = (s: Student) => {
  const out: string[] = [];
  for (const a of s.structured.audits) {
    for (const block of a.audit.blocks) {
      const go = (r: AuditRule, depth = 0) => {
        if (r.status === "met" || r.status === "info") return;
        const kids = (r.children ?? []).filter((c) => c.status !== "info");
        const applied = r.applied ?? [];
        const cuRule = r.needCredits != null;
        const need = cuRule ? r.needCredits! : r.needCourses ?? 1;
        const have = cuRule ? r.appliedCredits ?? 0 : applied.length;
        const names = (r.advice ?? []).map((x) => x.code);
        const words = (r.children ?? []).map((c) => c.label).filter((l) => r.children && !/^note/i.test(l));
        const unit = cuRule ? "cu" : "course(s)";
        if (block.type !== "DEGREE" && (kids.length === 0 || names.length)) {
          out.push(
            `${"  ".repeat(depth)}- [${block.title}] ${r.label.trim()}: ${Math.max(0, need - have)} of ${need} ${unit} left` +
              (applied.length ? `; applied: ${applied.map((x) => x.code).join(", ")}` : "") +
              `; ${[...names, ...(kids.length ? [] : words)].join(", ") || "no courses named"}`,
          );
        } else if (kids.length && block.type !== "DEGREE") {
          out.push(`${"  ".repeat(depth)}- [${block.title}] ${r.label.trim()} (group${r.needCourses != null ? `, Penn's count ${r.needCourses} of ${kids.length}` : ""}):`);
        }
        kids.forEach((k) => go(k, depth + 1));
      };
      block.rules.forEach((r) => go(r));
    }
  }
  return out;
};

mkdirSync(OUT, { recursive: true });
for (const [n, p] of picks.entries()) {
  const student = makeStudent(p.seed, src, "pack", { codes: [p.code], progress: p.progress, fresh: p.fresh });
  const out = await runEngine({
    structured: structuredClone(student.structured), intent: student.intent as never, fetchImpl: rec.fetch,
    now: new Date("2026-11-15T12:00:00Z"), clock: () => 0,
  });
  const grade = graduation(student, out, src.catalog, {
    packOf: (degreeId) => src.packs[degreeId.slice(degreeId.indexOf("-") + 1)],
  });
  const history = Object.entries(student.structured.history).sort(([a], [b]) => a.localeCompare(b));
  // The generator's "% along" is a target, not what it produced: say the units.
  const onRecord = [...student.truth.taken, ...student.truth.inProgress, ...Object.values(student.truth.registered).flat()];
  const have = onRecord.reduce((s, c) => s + (src.catalog.courses.get(c)?.credits ?? 1), 0);
  const total = Math.max(0, ...student.structured.audits.map((a) =>
    src.packs[a.degreeId.slice(a.degreeId.indexOf("-") + 1)]?.blocks.find((b) => b.type === "DEGREE")?.minCredits ?? 0));
  const lines = [
    `# ${n + 1}. ${student.description.replace(/, \d+% along/g, "")} (${have}${total ? ` of ${total}` : ""} cu on record)`, "",
    `Invented student (seed ${p.seed}). Current term ${student.structured.currentTerm}. ` +
      `Intent: ${JSON.stringify(student.intent)}.`,
    `Simulator's own check: ${grade.verdict}. Planner's finish term: ${out.plan.scenarios.find((s) => s.id === out.plan.chosen)?.finishTerm ?? "none"}.`, "",
    "## Record", "",
    ...(history.length ? history.map(([t, c]) => `- ${t}: ${c.join(", ")}`) : ["- nothing yet"]), "",
    "## What was left", "", ...openRules(student), "",
    "## Plan", "",
    ...(out.plan.schedule.length ? [] : ["No courses to schedule: every requirement that names courses is done or on the record. What is left is listed below.", ""]),
    ...out.plan.schedule.flatMap((t) => [
      `### ${t.term} (${t.credits} cu${t.registeredCredits ? `, plus ${t.registeredCredits} registered` : ""})`, "",
      ...t.courses.map((c) => `- ${c.code} ${c.title} (${c.credits} cu) for ${c.countsToward.map((x) => x.split(" · ").pop()).join(" + ")}${c.note ? ` [${c.note}]` : ""}`),
      "",
    ]),
    "## Left unfilled", "",
    ...(out.plan.unfilled.length ? out.plan.unfilled.map((u) => `- ${u.label}: ${u.reason}`) : ["- nothing"]), "",
    "## Planner notes", "", ...out.plan.notes.map((x) => `- ${x}`), "",
  ];
  writeFileSync(join(OUT, `${String(n + 1).padStart(2, "0")}-${p.code}.md`), lines.join("\n"));
}
console.log(`${picks.length} summaries in ${OUT}`);
