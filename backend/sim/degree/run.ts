// Runs the degree planner over many invented students and scores the plans.
//   node --experimental-strip-types --no-warnings sim/degree/run.ts --replay
// See README.md.

import process from "node:process";
import { mkdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

import { runEngine } from "../../supabase/functions/_shared/degreePlanner/engine.ts";
import { clearCatalogCache } from "../../supabase/functions/_shared/degreePlanner/catalog.ts";
import { clearPackCache } from "../../supabase/functions/_shared/degreePlanner/packData.ts";
import { makeFetch, type Recorder } from "./recordFetch.ts";
import { loadSources, makeStudent, type Sources, type Student } from "./students.ts";
import { ensureDetails, readOptions } from "./catalogIndex.ts";
import { checkPlan, type Finding, type Output, RULES } from "./checks.ts";
import { walkAll } from "./students.ts";

const HERE = fileURLToPath(new URL(".", import.meta.url));
const STORE = join(HERE, "snapshot", "penn.json.gz");
export const NOW = new Date("2026-11-15T12:00:00Z");

function args() {
  const a = process.argv.slice(2);
  const get = (k: string) => (a.includes(k) ? a[a.indexOf(k) + 1] : undefined);
  return {
    mode: a.includes("--record") ? "record" as const : "replay" as const,
    n: Number(get("--n") ?? 300),
    seed: Number(get("--seed") ?? 1),
    tier: (get("--tier") ?? "both") as "fixture" | "pack" | "both",
    only: get("--only"),
    out: get("--out") ?? join(HERE, "out"),
  };
}

/** One engine run. The planner stops its later passes after 450 ms of compute,
 *  which would make the answer depend on how busy this machine is, so the
 *  clock it measures with is frozen for the run; real time is measured here. */
async function engine(student: Student, fetchImpl: typeof fetch) {
  const realNow = performance.now.bind(performance);
  const t0 = process.hrtime.bigint();
  performance.now = () => 0;
  try {
    const out = await runEngine({
      structured: structuredClone(student.structured),
      intent: structuredClone(student.intent),
      fetchImpl,
      now: NOW,
      clock: () => 0,
    });
    return { out, ms: Number(process.hrtime.bigint() - t0) / 1e6 };
  } finally {
    performance.now = realNow;
  }
}

const scheduleKey = (o: Output) =>
  JSON.stringify(o.plan.schedule.map((t) => [t.term, t.courses.map((c) => [c.code, c.slotIds])]));

interface Result {
  student: Student;
  output: Output | null;
  findings: Finding[];
  uncheckable: number;
  ms: number;
}

async function evaluate(student: Student, src: Sources, rec: Recorder): Promise<Result> {
  const fail = (rule: "crash" | "unstable", detail: string): Finding => ({
    rule, severity: "fail", studentId: student.id, tier: student.tier, detail, courses: [],
  });
  let first;
  let second;
  try {
    first = await engine(student, rec.fetch);
    clearCatalogCache();
    clearPackCache();
    second = await engine(student, rec.fetch);
  } catch (e) {
    return { student, output: null, findings: [fail("crash", String((e as Error).stack ?? e).slice(0, 300))], uncheckable: 0, ms: 0 };
  }
  const output = first.out as unknown as Output;
  const codes = new Set<string>([
    ...output.plan.schedule.flatMap((t) => t.courses.map((c) => c.code)),
    ...student.truth.taken, ...student.truth.inProgress, ...Object.values(student.truth.registered).flat(),
    ...student.intent.avoid,
  ]);
  for (const a of student.structured.audits) walkAll(a.audit, (r) => readOptions(r).codes.forEach((c) => codes.add(c)));
  await ensureDetails(src.catalog, rec.fetch, codes);
  const checked = checkPlan(student, output, src.catalog);
  if (scheduleKey(output) !== scheduleKey(second.out as unknown as Output)) {
    checked.findings.push(fail("unstable", "the same student gave two different schedules"));
  }
  const ms = Math.max(first.ms, second.ms);
  if (ms > 5000) {
    checked.findings.push({ rule: "timeout", severity: "warn", studentId: student.id, tier: student.tier, detail: "over 5 s of compute", courses: [] });
  }
  return { student, output, findings: checked.findings, uncheckable: checked.uncheckable, ms };
}

async function pass(opts: ReturnType<typeof args>, rec: Recorder): Promise<Result[]> {
  clearCatalogCache();
  clearPackCache();
  const src = await loadSources(rec.fetch);
  let seeds = Array.from({ length: opts.n }, (_, i) => opts.seed + i);
  if (opts.only) seeds = [Number(opts.only.replace(/^s/, ""))];
  const results: Result[] = [];
  const tier = opts.tier === "both" ? undefined : opts.tier;
  // The checker's catalogue grows as details are read, so students are all
  // made first: who a student is must not depend on who ran before.
  const students = seeds.map((s) => makeStudent(s, src, tier));
  for (const [i, student] of students.entries()) {
    results.push(await evaluate(student, src, rec));
    if ((i + 1) % 25 === 0) console.error(`  ${i + 1}/${students.length}`);
  }
  return results;
}

function scorecard(results: Result[], misses: number) {
  const n = results.length;
  const tiers = ["fixture", "pack"] as const;
  const perTier = Object.fromEntries(tiers.map((t) => [t, results.filter((r) => r.student.tier === t).length]));
  const rules = RULES.map((rule) => {
    const hit = results.filter((r) => r.findings.some((f) => f.rule === rule));
    const count = (tier: string, severity: string) =>
      results.filter((r) => r.student.tier === tier && r.findings.some((f) => f.rule === rule && f.severity === severity)).length;
    const size = (r: Result) => (r.student.truth.taken.length + r.student.truth.inProgress.length) +
      (r.output?.plan.schedule.reduce((s, t) => s + t.courses.length, 0) ?? 0);
    const examples = [...hit].sort((a, b) => size(a) - size(b) || a.student.seed - b.student.seed).slice(0, 5)
      .map((r) => ({
        studentId: r.student.id, seed: r.student.seed, tier: r.student.tier,
        detail: r.findings.find((f) => f.rule === rule)!.detail,
      }));
    return {
      rule, students: hit.length,
      fixtureFail: count("fixture", "fail"), fixtureWarn: count("fixture", "warn"),
      packFail: count("pack", "fail"), packWarn: count("pack", "warn"), examples,
    };
  });
  const withPlan = results.filter((r) => r.output);
  const planned = withPlan.reduce((s, r) => s + r.output!.plan.schedule.reduce((x, t) => x + t.courses.length, 0), 0);
  return {
    totals: {
      students: n, byTier: perTier, plans: withPlan.length,
      averageScheduledCourses: Math.round((planned / Math.max(1, withPlan.length)) * 10) / 10,
      replayMisses: misses, uncheckable: results.reduce((s, r) => s + r.uncheckable, 0),
    },
    rules,
  };
}

function markdown(card: ReturnType<typeof scorecard>): string {
  const t = card.totals;
  const lines = [
    "# Degree planner simulator scorecard", "",
    `${t.students} students (${t.byTier.fixture} fixture, ${t.byTier.pack} pack), ${t.plans} plans, ` +
    `${t.averageScheduledCourses} courses scheduled on average, ${t.replayMisses} replay misses, ${t.uncheckable} uncheckable.`,
    "", "Counts are students with at least one finding.", "",
    "| rule | students | fixture fail | fixture warn | pack fail | pack warn |", "|---|---|---|---|---|---|",
    ...card.rules.map((r) => `| ${r.rule} | ${r.students}/${t.students} | ${r.fixtureFail} | ${r.fixtureWarn} | ${r.packFail} | ${r.packWarn} |`),
  ];
  for (const r of card.rules) {
    if (!r.examples.length) continue;
    lines.push("", `## ${r.rule}`, "");
    for (const e of r.examples) lines.push(`- ${e.studentId} (${e.tier}): ${e.detail}`);
  }
  return lines.join("\n") + "\n";
}

async function main() {
  const opts = args();
  const g = globalThis as { Deno?: unknown };
  g.Deno ??= { env: { get: () => undefined } };

  let rec = makeFetch(opts.mode, STORE);
  if (opts.mode === "record") {
    // A request the planner timed out on is recorded after it gave up, so the
    // students are run again until the store answers everything.
    for (let round = 1; round <= 3; round++) {
      console.error(`record round ${round}`);
      await pass(opts, rec);
      await new Promise((r) => setTimeout(r, 2000));
      rec.save();
      const probe = makeFetch("replay", STORE);
      await pass(opts, probe);
      console.error(`  still missing: ${probe.misses.length}`);
      if (probe.misses.length === 0) break;
    }
    rec = makeFetch("replay", STORE);
  }
  const results = await pass(opts, rec);
  const card = scorecard(results, rec.misses.length);

  mkdirSync(opts.out, { recursive: true });
  rmSync(join(opts.out, "failures"), { recursive: true, force: true });
  mkdirSync(join(opts.out, "failures"), { recursive: true });
  writeFileSync(join(opts.out, "scorecard.json"), JSON.stringify(card, null, 2) + "\n");
  writeFileSync(join(opts.out, "scorecard.md"), markdown(card));
  for (const r of results) {
    if (!r.findings.length && !opts.only) continue;
    writeFileSync(
      join(opts.out, "failures", `${r.student.id}.json`),
      JSON.stringify({ student: r.student, plan: r.output?.plan ?? null, findings: r.findings }, null, 1),
    );
  }
  console.log(markdown(card).split("\n## ")[0]);
  if (opts.only) for (const f of results[0].findings) console.log(`${f.severity} ${f.rule}: ${f.detail}`);
  if (rec.misses.length) console.log(`replay misses:\n  ${rec.misses.slice(0, 20).join("\n  ")}`);
  console.log(`slowest student: ${Math.round(Math.max(...results.map((r) => r.ms)))} ms`);
  console.log(`snapshot: ${(statSync(STORE).size / 1e6).toFixed(1)} MB gzip`);
}

await main();
