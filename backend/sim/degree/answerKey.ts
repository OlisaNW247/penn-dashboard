// Penn's published plans of study as an answer key: a brand-new first-term
// student of each program whose grid names real courses, planned by the engine,
// compared term by term with what Penn printed.
//
// Two runs per program: as production runs today (no plan files served) and
// with the plan files served where the engine looks for them.
//
// The plan files are built by scripts/penn-catalog/build-plans.ts and bundled
// into snapshot/plans.json.gz (see README.md). Nothing is published.

import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { gunzipSync, gzipSync } from "node:zlib";

import type { SamplePlan } from "../../supabase/functions/_shared/degreePlanner/planGrid.ts";
import { PENN_DATA_BASE } from "../../supabase/functions/_shared/degreePlanner/packData.ts";
import { type AuditRule, type Catalog, norm, readOptions, twins } from "./catalogIndex.ts";
import type { Output } from "./checks.ts";
import { walkAll, type Student } from "./students.ts";

const realCodes = (p: SamplePlan) => p.terms.reduce((n, t) => n + t.rows.reduce((m, r) => m + (r.codes?.length ? 1 : 0), 0), 0);
/** A grid names "real courses" when it has at least this many coded rows. */
const MIN_ROWS = 8;

export function bundlePlans(dir: string, out: string): void {
  const plans: Record<string, SamplePlan> = {};
  for (const f of readdirSync(dir).filter((x) => x.endsWith(".json")).sort()) {
    const p = JSON.parse(readFileSync(join(dir, f), "utf8")) as SamplePlan;
    if (realCodes(p) > 0) plans[p.code] = p;
  }
  writeFileSync(out, gzipSync(JSON.stringify(plans), { level: 9 }));
}

export function loadPlans(file: string): Record<string, SamplePlan> {
  if (!existsSync(file)) return {};
  return JSON.parse(gunzipSync(readFileSync(file)).toString("utf8"));
}

export const answerKeyCodes = (plans: Record<string, SamplePlan>) =>
  Object.keys(plans).filter((c) => realCodes(plans[c]) >= MIN_ROWS).sort();

/** The engine's fetch with the plan files where it looks for them. */
export function servePlans(fetchImpl: typeof fetch, plans: Record<string, SamplePlan>): typeof fetch {
  return (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith(`${PENN_DATA_BASE}/plans/`)) {
      const code = decodeURIComponent(url.slice(url.lastIndexOf("/") + 1).replace(/\.json$/, ""));
      return plans[code]
        ? new Response(JSON.stringify(plans[code]), { status: 200 })
        : new Response("", { status: 404 });
    }
    return fetchImpl(input, init);
  }) as typeof fetch;
}

export interface Agreement {
  code: string;
  /** Grid rows naming courses / of those, rows our plan has a course of. */
  gridRows: number;
  covered: number;
  /** Our courses filling a requirement that only lists courses / of those, ones
   *  the grid names. */
  picks: number;
  picksNamed: number;
  /** Ordered pairs compared / agreeing (same term counts half). */
  pairs: number;
  agreed: number;
  /** Fall and spring semesters: ours, the grid's. */
  semesters: number;
  gridSemesters: number;
  missing: string[];
  extra: string[];
  inverted: string[];
  unfilled: number;
}

const termNo = (t: string) => Number(t.slice(0, 4)) * 2 + (t.endsWith("30") ? 1 : t.endsWith("20") ? 0.5 : 0);

export function compare(code: string, grid: SamplePlan, student: Student, output: Output, catalog: Catalog): Agreement {
  const ours = output.plan.schedule.flatMap((t) => t.courses.map((c) => ({ ...c, code: norm(c.code), term: t.term })));
  const rows: { codes: string[]; g: number; cu: number }[] = [];
  let g = -1;
  let gridSemesters = 0;
  for (const term of grid.terms) {
    const at = term.season === "summer" ? Math.max(g, 0) + 0.5 : (g += 1);
    if (term.season !== "summer") gridSemesters++;
    for (const r of term.rows) if (r.codes?.length) rows.push({ codes: r.codes.map(norm), g: at, cu: r.cu ?? 1 });
  }
  const used = new Set<number>();
  const match: { row: (typeof rows)[number]; at: number; code: string }[] = [];
  const missing: string[] = [];
  for (const row of rows) {
    const set = new Set(row.codes.flatMap((c) => twins(catalog, c)));
    const i = ours.findIndex((p, k) => !used.has(k) && set.has(p.code));
    if (i < 0) missing.push(`${row.codes.join(" or ")} (sem ${row.g + 1})`);
    else {
      used.add(i);
      match.push({ row, at: termNo(ours[i].term), code: ours[i].code });
    }
  }
  const named = new Set(rows.flatMap((r) => r.codes.flatMap((c) => twins(catalog, c))));
  const listOnly = new Set<string>();
  for (const a of student.structured.audits) {
    walkAll(a.audit, (r: AuditRule, b) => {
      const o = readOptions(r);
      if (o.codes.size && !o.patterns.length && !o.attributes.size && !o.ranges.length && !o.subjects.size) {
        listOnly.add(`${a.degreeId}|${b.id}|${r.id}`);
      }
    });
  }
  const picks = ours.filter((p) => p.slotIds.some((id) => listOnly.has(id.split("|").slice(0, 3).join("|"))));
  const extra = picks.filter((p) => !named.has(p.code)).map((p) => `${p.code} "${p.title}" for ${p.countsToward[0]}`);
  let pairs = 0;
  let agreed = 0;
  const inverted: string[] = [];
  for (const a of match) {
    for (const b of match) {
      if (!(a.row.g < b.row.g)) continue;
      pairs++;
      if (a.at < b.at) agreed++;
      else if (a.at === b.at) agreed += 0.5;
      else inverted.push(`${a.code} (grid sem ${a.row.g + 1}) after ${b.code} (grid sem ${b.row.g + 1})`);
    }
  }
  const semesters = output.plan.schedule.filter((t) => t.courses.length && !t.term.endsWith("20")).length;
  return {
    code, gridRows: rows.length, covered: match.length, picks: picks.length, picksNamed: picks.length - extra.length,
    pairs, agreed, semesters, gridSemesters, missing, extra, inverted, unfilled: output.plan.unfilled.length,
  };
}

const pct = (a: number, b: number) => (b ? `${Math.round((100 * a) / b)}%` : "-");
const share = (list: Agreement[], num: (a: Agreement) => number, den: (a: Agreement) => number) => {
  const rs = list.filter((a) => den(a) > 0);
  return rs.length ? rs.reduce((s, a) => s + num(a) / den(a), 0) / rs.length : 0;
};

export function summary(list: Agreement[]) {
  return {
    programs: list.length,
    covered: share(list, (a) => a.covered, (a) => a.gridRows),
    picksNamed: share(list, (a) => a.picksNamed, (a) => a.picks),
    order: share(list, (a) => a.agreed, (a) => a.pairs),
    semesters: list.reduce((s, a) => s + a.semesters, 0) / Math.max(1, list.length),
    gridSemesters: list.reduce((s, a) => s + a.gridSemesters, 0) / Math.max(1, list.length),
    late: list.filter((a) => a.semesters > a.gridSemesters).length,
  };
}

export function answerKeyMarkdown(today: Agreement[], served: Agreement[]): string {
  const row = (name: string, a: ReturnType<typeof summary>) =>
    `| ${name} | ${a.programs} | ${(100 * a.covered).toFixed(1)}% | ${(100 * a.picksNamed).toFixed(1)}% | ${(100 * a.order).toFixed(1)}% | ${a.semesters.toFixed(1)} (grid ${a.gridSemesters.toFixed(1)}) | ${a.late} |`;
  const lines = [
    "", "## answer key: Penn's plans of study, brand-new students", "",
    "Averages over programs. (a) grid courses in our plan, (b) our listed-course picks the grid names,",
    "(c) pairs in the grid's order (same term counts half), (d) fall/spring semesters used.", "",
    "| run | programs | (a) | (b) | (c) | (d) semesters | programs over the grid |", "|---|---|---|---|---|---|---|",
    row("as production (no plan files)", summary(today)),
    row("with plan files", summary(served)),
    "", "| program | (a) | (b) | (c) | semesters | (a) with plans | (c) with plans | semesters with plans |", "|---|---|---|---|---|---|---|---|",
    ...today.map((a) => {
      const b = served.find((x) => x.code === a.code)!;
      return `| ${a.code} | ${pct(a.covered, a.gridRows)} of ${a.gridRows} | ${pct(a.picksNamed, a.picks)} of ${a.picks} | ${pct(a.agreed, a.pairs)} | ${a.semesters}/${a.gridSemesters} | ${pct(b.covered, b.gridRows)} | ${pct(b.agreed, b.pairs)} | ${b.semesters}/${b.gridSemesters} |`;
    }),
  ];
  const score = (a: Agreement) => (a.gridRows ? a.covered / a.gridRows : 1) + (a.pairs ? a.agreed / a.pairs : 1);
  lines.push("", "### worst-agreeing programs (with plan files)", "");
  for (const a of [...served].sort((x, y) => score(x) - score(y)).slice(0, 10)) {
    lines.push(
      `- **${a.code}**: ${a.covered}/${a.gridRows} grid courses, ${a.unfilled} unfilled rows`,
      `  - missing: ${a.missing.slice(0, 10).join("; ") || "none"}`,
      `  - picked though the grid does not name it: ${a.extra.slice(0, 6).join("; ") || "none"}`,
      `  - order: ${a.inverted.slice(0, 5).join("; ") || "none inverted"}`,
    );
  }
  return lines.join("\n") + "\n";
}
