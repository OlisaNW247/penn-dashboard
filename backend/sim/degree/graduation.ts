// Would the student graduate if they took everything the plan schedules?
//
// An independent reading: its own walk of the audit, its own eligibility
// (catalogIndex.ts) and its own reading of Penn's sharing rules from the raw
// program pack. It never asks the planner's matcher or uses the planner's
// filings as proof: a filing counts only when this reader agrees with it, and a
// planned course the planner filed elsewhere still counts here when it fits.
//
// A requirement left unmet is only a failure when the planner also claimed a
// finish term and did not say it was unmet: the student would believe they
// graduate and would not.

import { type AuditBlock, type AuditRule, type Catalog, eligibility, hasOptions, norm, type Options, readOptions } from "./catalogIndex.ts";
import type { Output } from "./checks.ts";
import type { Student } from "./students.ts";

export type Verdict = "graduates" | "honest-gap" | "silent-gap" | "uncheckable";

export interface Graduation {
  verdict: Verdict;
  /** Unmet requirements the planner said nothing about. */
  silent: string[];
  /** Unmet requirements the planner reported. */
  reported: string[];
  /** Courses filed under two requirements of one degree that may not share. */
  illegalShares: string[];
  /** "Choose N" groups where more than N alternatives got their own courses. */
  overchosen: string[];
  uncheckable: number;
  /** Why the finish term is sooner than the units still owed allow. */
  early: string | null;
}

/** What the raw pack says about one requirement, for the sharing decision. */
export interface PackInfo {
  reqId: string;
  type: string;
  code: string;
  share: { scope: string; type?: string; code?: string }[];
  exclusive: boolean;
  overlay: boolean;
}

export interface RawPack {
  blocks: {
    reqId: string; type: string; code: string; title: string; minCredits?: number;
    share?: PackInfo["share"]; exclusive?: boolean;
    overlays?: { label?: string }[];
    rules: RawRule[];
  }[];
}
interface RawRule { label: string; share?: PackInfo["share"]; exclusive?: boolean; children?: RawRule[] }

const plain = (s: string) => s.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
const bare = (s: string) => plain(s.replace(/\s*\(\s*[A-Za-z]{2,5}\s*\d{3,4}\s*\)\s*$/, ""));

export function packInfo(pack: RawPack | undefined, block: AuditBlock, label: string): PackInfo | null {
  if (!pack) return null;
  const b = pack.blocks.find((x) => x.reqId === block.id) ??
    pack.blocks.find((x) => x.type === block.type && plain(x.title) === plain(block.title));
  if (!b) return null;
  const want = [plain(label), bare(label)];
  let found: PackInfo["share"] | null = null;
  let exclusive = b.exclusive === true;
  const go = (rules: RawRule[], share: PackInfo["share"], excl: boolean): boolean =>
    rules.some((r) => {
      const s = [...share, ...(r.share ?? [])];
      const e = excl || r.exclusive === true;
      if (want.includes(plain(r.label))) {
        found = s;
        exclusive = exclusive || e;
        return true;
      }
      return go(r.children ?? [], s, e);
    });
  go(b.rules, [], false);
  const overlay = !found && (b.overlays ?? []).some((o) => o.label && want.includes(plain(o.label)));
  return {
    reqId: b.reqId, type: b.type, code: b.code, share: [...(b.share ?? []), ...(found ?? [])], exclusive, overlay,
  };
}

interface Req {
  slotId: string;
  label: string;
  block: AuditBlock;
  rule: AuditRule;
  only?: string;
  need: number;
  unit: "cu" | "courses";
  options: Options;
  info: PackInfo | null;
  overlay: boolean;
  got: { code: string; amount: number }[];
}

type Node = { kind: "req"; req: Req } | { kind: "all"; kids: Node[] } | { kind: "choose"; need: number; label: string; kids: Node[] };

const isSkipped = (label: string) =>
  / - See /.test(label) || /^Minimum Credits/i.test(label);

function walk(degreeId: string, block: AuditBlock, rule: AuditRule, pack: RawPack | undefined): Node | null {
  if (rule.status === "met" || rule.status === "info" || isSkipped(rule.label.trim())) return null;
  // A unit minimum or a pointer row is nobody's alternative.
  const real = (rule.children ?? []).filter((c) => c.status !== "info" && !isSkipped(c.label.trim()));
  const mk = (only?: string): Node | null => {
    const label = only ? `${rule.label.trim()} (${only})` : rule.label.trim();
    const applied = rule.applied ?? [];
    let need = 1;
    let unit: "cu" | "courses" = "courses";
    if (only) need = 1;
    else if (rule.needCredits != null) {
      unit = "cu";
      need = rule.needCredits - (rule.appliedCredits ?? applied.reduce((s, a) => s + (a.credits ?? 0), 0));
    } else if (rule.needCourses != null) need = rule.needCourses - (rule.appliedCount ?? applied.length);
    else {
      if (rule.status === "inProgress") return null;
      const m = /choose\s+(\d+(?:\.\d+)?)\s*(cu|credit|unit)?/i.exec(rule.adviceText ?? "");
      if (m) {
        need = Number(m[1]);
        unit = m[2] ? "cu" : "courses";
      }
    }
    if (!(need > 1e-9)) return null;
    const info = packInfo(pack, block, label);
    return {
      kind: "req",
      req: {
        slotId: `${degreeId}|${block.id}|${rule.id}${only ? `|${only}` : ""}`, label, block, rule, only, need, unit,
        options: only ? readOptions({ id: "", label: "", status: "open", advice: [{ code: only }] }) : readOptions(rule),
        info, overlay: info?.overlay === true || /^area list/i.test(label), got: [],
      },
    };
  };
  if (real.length === 0) return mk();
  const kids = real.map((c) => walk(degreeId, block, c, pack));
  const advice = rule.advice ?? [];
  if (advice.length === 0 && rule.needCourses != null && rule.needCourses < real.length) {
    const done = kids.filter((k) => k === null).length;
    const need = rule.needCourses - done;
    if (need <= 0) return null;
    return { kind: "choose", need, label: rule.label.trim(), kids: kids.filter((k): k is Node => k !== null) };
  }
  const own: (Node | null)[] = [];
  if (advice.length > 0) {
    if (rule.needCourses != null || rule.needCredits != null) own.push(mk());
    else for (const a of advice) own.push(mk(norm(a.code)));
  }
  const all = [...own, ...kids].filter((k): k is Node => k !== null);
  return all.length ? { kind: "all", kids: all } : null;
}

const reqsOf = (n: Node): Req[] => (n.kind === "req" ? [n.req] : n.kids.flatMap(reqsOf));
const amountOf = (r: Req) => r.got.reduce((s, g) => s + g.amount, 0);
const met = (n: Node): boolean =>
  n.kind === "req" ? amountOf(n.req) >= n.req.need - 1e-9
  : n.kind === "all" ? n.kids.every(met)
  : n.kids.filter(met).length >= n.need;

/** May one course count for both, inside one degree? */
function mayShare(a: Req, b: Req, college: string): boolean {
  if (a.slotId === b.slotId) return false;
  if (a.block.id === b.block.id && (a.overlay || b.overlay)) return !(a.overlay && b.overlay);
  const x = a.info, y = b.info;
  if (x && y) {
    if (x.exclusive || y.exclusive) return false;
    const reaches = (from: PackInfo, to: PackInfo) =>
      from.share.some((s) =>
        s.scope === "thisBlock" ? from.reqId === to.reqId
        : from.reqId !== to.reqId && s.type === to.type && (s.scope === "type" || s.code === to.code));
    return reaches(x, y) || reaches(y, x);
  }
  // No pack for this pair: the two hand rules Penn's pages state.
  const t = (r: Req) => `${r.block.title} ${r.label}`.toLowerCase();
  if (college === "WU") {
    const other = (r: Req) => /cross-cultural|foreign language/.test(t(r));
    const liberal = (r: Req) => /liberal arts/.test(t(r)) && !other(r);
    return (other(a) && liberal(b)) || (other(b) && liberal(a));
  }
  return false;
}

export interface GradeInput {
  /** Per audit: the raw pack of its program, and the program's total CU. */
  packOf: (degreeId: string) => RawPack | undefined;
}

const next = (t: string) => {
  const y = Number(t.slice(0, 4));
  return t.endsWith("10") ? `${y}20` : t.endsWith("20") ? `${y}30` : `${y + 1}10`;
};

export function graduation(student: Student, output: Output, catalog: Catalog, input: GradeInput): Graduation {
  const planned = output.plan.schedule.flatMap((t) => t.courses.map((c) => ({ ...c, code: norm(c.code) })));
  const rows = output.plan.unfilled;
  const scenario = output.plan.scenarios.find((s) => s.id === output.plan.chosen) as { finishTerm?: string | null } | undefined;
  const claimsFinish = scenario?.finishTerm != null;
  const cu = (code: string) => catalog.courses.get(code)?.credits ?? planned.find((p) => p.code === code)?.credits ?? 1;
  const silent: string[] = [];
  const reported: string[] = [];
  const illegal: string[] = [];
  let uncheckable = 0;
  const overchosen: string[] = [];
  const colleges = student.structured.audits.map((a) => String(a.audit.goals.college ?? ""));

  for (const a of student.structured.audits) {
    const pack = input.packOf(a.degreeId);
    const college = String(a.audit.goals.college ?? "");
    const roots: Node[] = [];
    for (const block of a.audit.blocks) {
      if (block.type === "DEGREE" || block.type === "N/A" || block.type === "CL_SYNTHETIC_BLOCK") continue;
      for (const rule of block.rules) {
        const n = walk(a.degreeId, block, rule, pack);
        if (n) roots.push(n);
      }
    }
    const reqs = roots.flatMap(reqsOf);
    // Wharton counts an Engineering senior design project as the capstone.
    if (college === "WU" && colleges.includes("EU")) {
      for (const r of reqs) if (/capstone/i.test(r.label)) r.got.push({ code: "", amount: r.need });
    }
    const uses = new Map<string, Req[]>();
    const give = (r: Req, code: string) => {
      r.got.push({ code, amount: r.unit === "cu" ? cu(code) : 1 });
      uses.set(code, [...(uses.get(code) ?? []), r]);
    };
    const judgeable = (r: Req) => hasOptions(r.options);
    const fits = (r: Req, code: string) => judgeable(r) && (r.options.unread.length > 0 || eligibility(catalog, r.options, code) !== "no" ||
      // CIS's own list: "unrestricted" counts as a technical elective.
      (/technical elective/i.test(`${r.block.title} ${r.label}`) && r.options.attributes.has("EUCU") &&
        catalog.cisTechElective.get(code) === "unrestricted"));
    // What the planner filed, where this reader agrees.
    for (const p of planned) {
      for (const id of p.slotIds) {
        const r = reqs.find((x) => x.slotId === id);
        if (!r || !fits(r, p.code)) continue;
        const clash = (uses.get(p.code) ?? []).find((o) => !mayShare(o, r, college));
        if (clash) {
          illegal.push(`${p.code} under both "${clash.label}" and "${r.label}" in ${a.label}`);
          continue;
        }
        give(r, p.code);
      }
    }
    // Penn applies a course wherever it fits: any planned course not yet used.
    const scarce = [...reqs].sort((x, y) => x.options.codes.size - y.options.codes.size);
    for (const r of scarce) {
      for (const p of planned) {
        if (amountOf(r) >= r.need - 1e-9) break;
        if (r.got.some((g) => g.code === p.code) || !fits(r, p.code)) continue;
        if ((uses.get(p.code) ?? []).some((o) => !mayShare(o, r, college))) continue;
        give(r, p.code);
      }
    }

    const said = (r: Req) =>
      rows.some((u) =>
        u.slotId === r.slotId || u.slotId.startsWith(`${r.slotId}|`) || r.slotId.startsWith(`${u.slotId}|`) ||
        (u.degreeLabel.toLowerCase() === a.label.toLowerCase() && plain(u.label) === plain(r.label || r.block.title)));
    const visit = (n: Node) => {
      if (met(n)) return;
      if (n.kind === "all") return n.kids.forEach(visit);
      if (n.kind === "choose") {
        const row = `${a.label}: choose ${n.need} of "${n.label}"`;
        if (n.kids.some((k) => reqsOf(k).some(said))) reported.push(row);
        else silent.push(row);
        return;
      }
      const r = n.req;
      const row = `${a.label} · ${r.block.title} · ${r.label} (${amountOf(r)} of ${r.need} ${r.unit})`;
      if (said(r)) reported.push(row);
      else if (!judgeable(r) && planned.some((p) => p.slotIds.includes(r.slotId))) uncheckable++;
      else silent.push(row);
    };
    roots.forEach(visit);

    // A course counts against a choice only when it is in the plan for that
    // alternative and nothing else.
    const choices = (n: Node) => {
      if (n.kind === "req") return;
      n.kids.forEach(choices);
      if (n.kind !== "choose") return;
      const inside = new Set(n.kids.flatMap(reqsOf).map((r) => r.slotId));
      const own = planned.filter((p) => p.slotIds.length && p.slotIds.every((id) => inside.has(id)));
      const used = n.kids.filter((k) => {
        const ids = new Set(reqsOf(k).map((r) => r.slotId));
        return own.some((p) => p.slotIds.some((id) => ids.has(id)));
      });
      if (used.length > n.need) overchosen.push(`${a.label}: "${n.label}" needs ${n.need} of its parts, the plan fills ${used.length} (${own.map((p) => p.code).join(", ")})`);
    };
    roots.forEach(choices);
  }

  // The degree's credit total.
  // A minor alone is not a degree: its template's DEGREE block is the parent
  // degree's, which this audit does not otherwise describe.
  const degrees = student.structured.audits.filter((a) => !a.degreeId.endsWith("-MINOR"));
  const need = Math.max(0, ...degrees.map((a) =>
    input.packOf(a.degreeId)?.blocks.find((b) => b.type === "DEGREE")?.minCredits ?? 0));
  const dual46 = colleges.length >= 2 && colleges.includes("EU") && colleges.some((c) => c !== "EU") ? 46 : 0;
  const required = Math.max(need, dual46);
  const onRecord = new Set([
    ...student.truth.taken, ...student.truth.inProgress, ...Object.values(student.truth.registered).flat(),
  ]);
  const have = [...onRecord].reduce((s, c) => s + cu(c), 0) + planned.reduce((s, p) => s + p.credits, 0);
  if (required && have < required - 1e-9) {
    const row = `total: ${Math.round(have * 10) / 10} of ${required} cu`;
    if (rows.some((u) => / cu (minimum|total)/i.test(u.label))) reported.push(row);
    else silent.push(row);
  }

  // A finish term has to leave room for the units still owed: fall and spring
  // only, at the chosen load, counting what each term already holds.
  let early: string | null = null;
  const finish = scenario?.finishTerm;
  const load = (scenario as { maxLoad?: number } | undefined)?.maxLoad;
  if (required && have < required - 1e-9 && finish && load) {
    const terms = new Map(output.plan.schedule.map((t) => [t.term, t.courses.reduce((s, c) => s + c.credits, 0) + (t.registeredCredits ?? 0)]));
    let room = 0;
    for (let t = next(student.structured.currentTerm); t <= finish; t = next(t)) {
      if (!t.endsWith("20")) room += Math.max(0, load - (terms.get(t) ?? 0));
    }
    const owed = required - have;
    if (room < owed - 1e-9) early = `finish ${finish} leaves room for ${Math.round(room * 10) / 10} of the ${Math.round(owed * 10) / 10} cu still owed`;
  }

  const verdict: Verdict = silent.length && claimsFinish ? "silent-gap"
    : silent.length || reported.length ? "honest-gap"
    : uncheckable ? "uncheckable"
    : "graduates";
  return { verdict, silent, reported, illegalShares: illegal, overchosen, uncheckable, early };
}
