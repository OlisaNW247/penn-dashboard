// Runs the degree planner over many invented students and scores the plans.
//   node --experimental-strip-types --no-warnings sim/degree/run.ts --replay
// See README.md.

import process from "node:process";
import { mkdirSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

import { runEngine } from "../../supabase/functions/_shared/degreePlanner/engine.ts";
import { clearCatalogCache } from "../../supabase/functions/_shared/degreePlanner/catalog.ts";
import { clearPackCache } from "../../supabase/functions/_shared/degreePlanner/packData.ts";
import { tidyControl, tidyStats } from "../../supabase/functions/_shared/degreePlanner/planner.ts";
import { makeFetch, type Recorder } from "./recordFetch.ts";
import { loadSources, makeStudent, type Sources, type Student } from "./students.ts";
import { ensureDetails, readOptions } from "./catalogIndex.ts";
import { checkPlan, type Finding, type Output, RULES } from "./checks.ts";
import { walkAll } from "./students.ts";
import { answerKeyCodes, answerKeyMarkdown, type Agreement, compare, loadPlans, servePlans, summary } from "./answerKey.ts";
import { graduation, type Graduation, type RawPack, type Verdict } from "./graduation.ts";

const HERE = fileURLToPath(new URL(".", import.meta.url));
/** Every-program runs need far more of Penn's answers, kept in their own file. */
const STORE = join(HERE, "snapshot", process.argv.includes("--every-program") || process.argv.includes("--answer-key") ? "penn-all.json.gz" : "penn.json.gz");
const PLANS = join(HERE, "snapshot", "plans.json.gz");
export const NOW = new Date("2026-11-15T12:00:00Z");

const VERDICTS: Verdict[] = ["graduates", "honest-gap", "silent-gap", "uncheckable"];
/** The progress stages of an every-program run: fresh, halfway, nearly done. */
const STAGES = [0.04, 0.5, 0.9];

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
    everyProgram: a.includes("--every-program"),
    perProgram: Number(get("--per-program") ?? 3),
    answerKey: a.includes("--answer-key"),
    baseline: get("--baseline"),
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
  /** Compute of one warm run (the second), for the mean. */
  warmMs: number;
  grade: Graduation | null;
  /** Schedules tidied for this student, and tidying steps thrown away. */
  tidy?: { schedules: number; layout: number; defer: number };
}

async function evaluate(student: Student, src: Sources, rec: Recorder): Promise<Result> {
  const fail = (rule: "crash" | "unstable", detail: string): Finding => ({
    rule, severity: "fail", studentId: student.id, tier: student.tier, detail, courses: [],
  });
  let first;
  let second;
  let tidy;
  let untidied;
  try {
    const before = { ...tidyStats };
    first = await engine(student, rec.fetch);
    tidy = {
      schedules: tidyStats.schedules - before.schedules, layout: tidyStats.layout - before.layout,
      defer: tidyStats.defer - before.defer,
    };
    clearCatalogCache();
    clearPackCache();
    tidyControl.off = true;
    try {
      untidied = await engine(student, rec.fetch);
    } finally {
      tidyControl.off = false;
    }
    clearCatalogCache();
    clearPackCache();
    second = await engine(student, rec.fetch);
  } catch (e) {
    return { student, output: null, findings: [fail("crash", String((e as Error).stack ?? e).slice(0, 300))], uncheckable: 0, ms: 0, warmMs: 0, grade: null };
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
  // Tidying must not cost a term: the same student without it is the measure.
  const plain = untidied!.out as unknown as Output;
  const was = finishOf(plain), is = finishOf(output);
  if (plain.plan.chosen === output.plan.chosen && was !== null && (is === null || is > was)) {
    checked.findings.push({ rule: "tidy-later", severity: "fail", studentId: student.id, tier: student.tier, detail: `finish ${was} untidied, ${is} tidied`, courses: [] });
  }
  const ms = Math.max(first.ms, second.ms);
  if (ms > 5000) {
    checked.findings.push({ rule: "timeout", severity: "warn", studentId: student.id, tier: student.tier, detail: "over 5 s of compute", courses: [] });
  }
  const grade = graduation(student, output, src.catalog, { packOf: (id) => packOf(src, student, id) });
  const found = (rule: "silent-gap" | "double-count" | "overfill", list: string[]) => {
    if (list.length) checked.findings.push({ rule, severity: "fail", studentId: student.id, tier: student.tier, detail: list.slice(0, 4).join("; "), courses: [] });
  };
  if (grade.verdict === "silent-gap") found("silent-gap", grade.silent);
  found("double-count", grade.illegalShares);
  found("overfill", grade.overchosen);
  if (grade.early) checked.findings.push({ rule: "finish-early", severity: "fail", studentId: student.id, tier: student.tier, detail: grade.early, courses: [] });
  return { student, output, findings: checked.findings, uncheckable: checked.uncheckable, ms, warmMs: second.ms, grade, tidy };
}

/** Finish term of the chosen scenario, or null. */
const finishOf = (o: Output) =>
  (o.plan.scenarios.find((s) => s.id === o.plan.chosen) as { finishTerm?: string | null } | undefined)?.finishTerm ?? null;

export interface FinishDiff {
  compared: number;
  earlier: number;
  same: number;
  /** Later because units the degree owes are now counted in the finish. */
  laterUnits: number;
  laterOther: string[];
  /** Had a finish term before and has none now, and the reverse. */
  lost: string[];
  gained: number;
  /** The last term holding a course, compared the same way: ordering delays
   *  show here even where owed units move both finish terms. */
  coursesEarlier: number;
  coursesLater: string[];
}

/** Run each student through another copy of the planner (--baseline <its
 *  degreePlanner directory>) and compare the finish terms. */
async function compareFinish(results: Result[], dir: string, rec: Recorder): Promise<FinishDiff> {
  const other = await import(pathToFileURL(join(resolve(dir), "engine.ts")).href);
  const catalog = await import(pathToFileURL(join(resolve(dir), "catalog.ts")).href);
  const packs = await import(pathToFileURL(join(resolve(dir), "packData.ts")).href);
  const d: FinishDiff = { compared: 0, earlier: 0, same: 0, laterUnits: 0, laterOther: [], lost: [], gained: 0, coursesEarlier: 0, coursesLater: [] };
  for (const r of results) {
    if (!r.output) continue;
    catalog.clearCatalogCache();
    packs.clearPackCache();
    const out = await other.runEngine({
      structured: structuredClone(r.student.structured), intent: r.student.intent, fetchImpl: rec.fetch,
      now: NOW, clock: () => 0,
    });
    const was = finishOf(out), is = finishOf(r.output);
    d.compared++;
    const cu = (o: Output) => o.plan.schedule.reduce((s, t) => s + t.courses.reduce((x, c) => x + c.credits, 0), 0);
    const last = (o: Output) => o.plan.schedule.filter((t) => t.courses.length).map((t) => t.term).sort().at(-1) ?? "";
    if (last(r.output) < last(out)) d.coursesEarlier++;
    else if (last(r.output) > last(out)) d.coursesLater.push(`${r.student.id} (${r.student.description}): ${last(out)} -> ${last(r.output)}, ${cu(out)} -> ${cu(r.output)} cu`);
    const tag = `${r.student.id} (${r.student.description}): ${was} -> ${is}`;
    if (was === is) d.same++;
    else if (was === null) d.gained++;
    else if (is === null) d.lost.push(tag);
    else if (is < was) d.earlier++;
    else if (r.output.plan.unfilled.some((u) => u.slotId === "policy|totalFloor")) d.laterUnits++;
    else d.laterOther.push(tag);
  }
  return d;
}

/** The published pack of the program behind one audit. */
function packOf(src: Sources, student: Student, degreeId: string): RawPack | undefined {
  if (student.tier === "pack") return src.packs[degreeId.slice(degreeId.indexOf("-") + 1)];
  const label = student.structured.audits.find((a) => a.degreeId === degreeId)?.label;
  return src.packs[degreeId === "cs" ? "CSCI-BSE-NCON" : label === "finance" ? "FNCS-BS" : "MGMT-BS-GEN"];
}

async function pass(opts: ReturnType<typeof args>, rec: Recorder): Promise<Result[]> {
  clearCatalogCache();
  clearPackCache();
  const src = await loadSources(rec.fetch, opts.everyProgram || opts.answerKey);
  if (opts.answerKey) return await answerKey(rec, src, opts);
  if (opts.everyProgram) return await everyProgram(opts, rec, src);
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

async function everyProgram(opts: ReturnType<typeof args>, rec: Recorder, src: Sources): Promise<Result[]> {
  const students: Student[] = [];
  Object.keys(src.packAudits).sort().forEach((code, i) => {
    for (let k = 0; k < opts.perProgram; k++) {
      const seed = 100000 + i * 10 + k;
      if (opts.only && `s${seed}` !== opts.only) continue;
      students.push(makeStudent(seed, src, "pack", { codes: [code], progress: STAGES[k % STAGES.length] }));
    }
  });
  const results: Result[] = [];
  for (const [i, student] of students.entries()) {
    results.push(await evaluate(student, src, rec));
    if ((i + 1) % 100 === 0) console.error(`  ${i + 1}/${students.length}`);
  }
  return results;
}

/** Filled by an answer-key pass; the scorecard prints it. */
let agreements: { today: Agreement[]; served: Agreement[] } | null = null;

async function answerKey(rec: Recorder, src: Sources, opts: ReturnType<typeof args>): Promise<Result[]> {
  const plans = loadPlans(PLANS);
  const withPlans: Recorder = { ...rec, fetch: servePlans(rec.fetch, plans) };
  agreements = { today: [], served: [] };
  const results: Result[] = [];
  for (const [i, code] of answerKeyCodes(plans).entries()) {
    const seed = 200000 + i;
    if (!src.packAudits[code] || (opts.only && `s${seed}` !== opts.only)) continue;
    const student = makeStudent(seed, src, "pack", { codes: [code], progress: 0, fresh: true });
    for (const [recorder, list] of [[rec, agreements.today], [withPlans, agreements.served]] as const) {
      clearPackCache();
      const r = await evaluate(student, src, recorder);
      if (r.output) list.push(compare(code, plans[code], student, r.output, src.catalog));
      // The findings of the production run are the ones counted.
      if (recorder === rec) results.push(r);
    }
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
  const grades = Object.fromEntries(VERDICTS.map((v) => [v, {
    all: results.filter((r) => r.grade?.verdict === v).length,
    fixture: results.filter((r) => r.grade?.verdict === v && r.student.tier === "fixture").length,
    pack: results.filter((r) => r.grade?.verdict === v && r.student.tier === "pack").length,
  }]));
  const silentExamples = results.filter((r) => r.grade?.verdict === "silent-gap").slice(0, 25)
    .map((r) => `${r.student.id} (${r.student.description}): ${r.grade!.silent.slice(0, 3).join("; ")}`);
  const totalOnly = results.filter((r) =>
    r.grade?.verdict === "honest-gap" && [...r.grade.silent, ...r.grade.reported].every((x) => x.startsWith("total:"))
  ).length;
  const why = new Map<string, { rows: number; example: string }>();
  for (const r of results) {
    for (const u of r.output?.plan.unfilled ?? []) {
      const k = u.reason.replace(/\d+(\.\d+)?/g, "N").replace(/attribute [A-Z0-9, ]+/g, "attribute X").replace(/^N more cu.*/, "N more cu of any courses are needed");
      const e = why.get(k) ?? { rows: 0, example: `${r.student.id} ${r.student.description}: ${u.label}` };
      e.rows++;
      why.set(k, e);
    }
  }
  const unfilledReasons = [...why].sort((a, b) => b[1].rows - a[1].rows).slice(0, 12).map(([reason, v]) => ({ reason, ...v }));
  const sum = (k: "schedules" | "layout" | "defer") => results.reduce((s, r) => s + (r.tidy?.[k] ?? 0), 0);
  return {
    fallbacks: {
      schedules: sum("schedules"), layout: sum("layout"), defer: sum("defer"),
      students: results.filter((r) => r.tidy && r.tidy.layout + r.tidy.defer > 0).length,
    },
    unfilledReasons,
    totalOnly,
    grades,
    silentExamples,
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
    "", `Tidying steps thrown away by the safety check: layout ${card.fallbacks.layout}, senior work ${card.fallbacks.defer}, ` +
      `of ${card.fallbacks.schedules} schedules tidied (${card.fallbacks.students} students).`,
    "", "Counts are students with at least one finding.", "",
    "| rule | students | fixture fail | fixture warn | pack fail | pack warn |", "|---|---|---|---|---|---|",
    ...card.rules.map((r) => `| ${r.rule} | ${r.students}/${t.students} | ${r.fixtureFail} | ${r.fixtureWarn} | ${r.packFail} | ${r.packWarn} |`),
  ];
  lines.push("", "## graduation", "", "| class | students | fixture | pack |", "|---|---|---|---|",
    ...VERDICTS.map((v) => `| ${v} | ${card.grades[v].all} | ${card.grades[v].fixture} | ${card.grades[v].pack} |`), "",
    `Of the honest gaps, ${card.totalOnly} are short of the degree's total course units only (every requirement met).`, "",
    ...card.silentExamples.map((x) => `- ${x}`));
  lines.push("", "Rows the planner reported as unfilled, by reason:", "", "| reason | rows | example |", "|---|---|---|",
    ...card.unfilledReasons.map((u) => `| ${u.reason} | ${u.rows} | ${u.example} |`));
  for (const r of card.rules) {
    if (!r.examples.length) continue;
    lines.push("", `## ${r.rule}`, "");
    for (const e of r.examples) lines.push(`- ${e.studentId} (${e.tier}): ${e.detail}`);
  }
  return lines.join("\n") + "\n";
}

/** One row per program of an every-program run. */
function programMap(results: Result[]): string {
  const by = new Map<string, Result[]>();
  for (const r of results) {
    const code = r.student.structured.audits[0].degreeId.slice(3);
    by.set(code, [...(by.get(code) ?? []), r]);
  }
  const rows = [...by].sort(([a], [b]) => a.localeCompare(b)).map(([code, rs]) => {
    const n = (v: Verdict) => rs.filter((r) => r.grade?.verdict === v).length;
    const rules = new Map<string, number>();
    for (const r of rs) for (const rule of new Set(r.findings.map((f) => f.rule))) rules.set(rule, (rules.get(rule) ?? 0) + 1);
    return `| ${code} | ${rs.length} | ${n("graduates")} | ${n("honest-gap")} | ${n("silent-gap")} | ${n("uncheckable")} | ${[...rules].map(([k, v]) => `${k} ${v}`).join(", ")} |`;
  });
  return ["", "## per program", "", "| program | students | graduates | honest-gap | silent-gap | uncheckable | findings |", "|---|---|---|---|---|---|---|", ...rows, ""].join("\n");
}

const finishMarkdown = (d: FinishDiff) =>
  [
    "", "## finish term against the baseline planner", "",
    `${d.compared} students: ${d.earlier} earlier, ${d.same} same, ${d.laterUnits} later with owed units now counted, ` +
      `${d.laterOther.length} later otherwise, ${d.lost.length} lost, ${d.gained} gained. ` +
      `Last term holding a course: ${d.coursesEarlier} earlier, ${d.coursesLater.length} later.`,
    "", ...d.laterOther.map((x) => `- later: ${x}`), ...d.lost.map((x) => `- lost: ${x}`), ...d.coursesLater.map((x) => `- courses later: ${x}`),
  ].join("\n") + "\n";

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
  const diff = opts.baseline ? await compareFinish(results, opts.baseline, rec) : null;

  mkdirSync(opts.out, { recursive: true });
  rmSync(join(opts.out, "failures"), { recursive: true, force: true });
  mkdirSync(join(opts.out, "failures"), { recursive: true });
  writeFileSync(join(opts.out, "scorecard.json"), JSON.stringify(card, null, 2) + "\n");
  writeFileSync(join(opts.out, "scorecard.md"), markdown(card) + (opts.everyProgram ? programMap(results) : "") +
    (agreements ? answerKeyMarkdown(agreements.today, agreements.served) : "") +
    (diff ? finishMarkdown(diff) : ""));
  if (agreements) console.log(`answer key today ${JSON.stringify(summary(agreements.today))}\nanswer key with plans ${JSON.stringify(summary(agreements.served))}`);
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
  console.log(`graduation: ${VERDICTS.map((v) => `${v} ${card.grades[v].all}`).join(", ")} (honest, total cu only: ${card.totalOnly})`);
  console.log(`fallbacks: ${JSON.stringify(card.fallbacks)}`);
  console.log(`planning time: mean ${(results.reduce((s, r) => s + r.warmMs, 0) / results.length).toFixed(1)} ms, slowest student: ${Math.round(Math.max(...results.map((r) => r.ms)))} ms`);
  if (diff) console.log(`finish vs baseline: ${JSON.stringify({ ...diff, laterOther: diff.laterOther.length, lost: diff.lost.length, coursesLater: diff.coursesLater.length })}`);
  console.log(`snapshot: ${(statSync(STORE).size / 1e6).toFixed(1)} MB gzip`);
}

await main();
