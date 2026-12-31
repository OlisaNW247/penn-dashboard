// Judges one plan against what the generator knows to be true. Eligibility is
// read here (catalogIndex.ts) and never asked of the planner.

import {
  type AuditRule, type Catalog, eligibility, hasOptions, norm, normTitle, numberOf, ODD_TITLE, type Options,
  readOptions, sequencePart, subjectOf, twins,
} from "./catalogIndex.ts";
import type { Student } from "./students.ts";

export const RULES = [
  "repeat-taken", "duplicate", "not-in-catalog", "not-offered", "wrong-slot", "overfill", "sequence", "below-level",
  "odd-course", "load", "avoid", "missed-fill", "unstable", "crash", "timeout",
] as const;
export type RuleName = (typeof RULES)[number];

export interface Finding {
  rule: RuleName;
  severity: "fail" | "warn";
  studentId: string;
  tier: "fixture" | "pack";
  detail: string;
  courses: string[];
}

export interface Output {
  plan: {
    chosen: string;
    scenarios: { id: string; maxLoad: number }[];
    schedule: {
      term: string;
      courses: { code: string; title: string; credits: number; countsToward: string[]; slotIds: string[] }[];
      registeredCredits?: number;
    }[];
    unfilled: { slotId: string; label: string; degreeLabel: string; reason: string }[];
  };
}

export interface CheckResult {
  findings: Finding[];
  /** Filings or unfilled rows whose rule this reader cannot interpret. */
  uncheckable: number;
}

interface Found {
  rule: AuditRule;
  blockTitle: string;
  only?: string;
}

/** slot id = degreeId|blockId|ruleId[|courseCode] */
function findSlot(student: Student, slotId: string): Found | null {
  const [degreeId, blockId, ruleId, only] = slotId.split("|");
  const audit = student.structured.audits.find((a) => a.degreeId === degreeId)?.audit;
  const block = audit?.blocks.find((b) => b.id === blockId);
  if (!block) return null;
  let hit: AuditRule | null = null;
  const go = (r: AuditRule) => {
    if (r.id === ruleId) hit = r;
    (r.children ?? []).forEach(go);
  };
  block.rules.forEach(go);
  return hit ? { rule: hit, blockTitle: block.title, only } : null;
}

function remaining(rule: AuditRule): { need: number; unit: "cu" | "courses" } {
  const applied = rule.applied ?? [];
  if (rule.needCredits != null) {
    const have = rule.appliedCredits ?? applied.reduce((s, a) => s + (a.credits ?? 0), 0);
    return { need: rule.needCredits - have, unit: "cu" };
  }
  if (rule.needCourses != null) return { need: rule.needCourses - (rule.appliedCount ?? applied.length), unit: "courses" };
  const m = /choose\s+(\d+(?:\.\d+)?)\s*(cu|credit|unit)?/i.exec(rule.adviceText ?? "");
  if (m) return { need: Number(m[1]), unit: m[2] ? "cu" : "courses" };
  return { need: 1, unit: "courses" };
}

export function checkPlan(student: Student, output: Output, catalog: Catalog): CheckResult {
  const findings: Finding[] = [];
  let uncheckable = 0;
  const add = (rule: RuleName, severity: "fail" | "warn", detail: string, courses: string[]) =>
    findings.push({ rule, severity, studentId: student.id, tier: student.tier, detail, courses });
  const title = (c: string) => catalog.courses.get(c)?.title ?? "";
  const cu = (c: string) => catalog.courses.get(c)?.credits ?? 1;

  const truth = student.truth;
  const done = new Map<string, string>(); // any twin -> the code on the record
  const onRecord = [...truth.taken, ...truth.inProgress, ...Object.values(truth.registered).flat()].map(norm);
  for (const c of onRecord) for (const t of twins(catalog, c)) if (!done.has(t)) done.set(t, c);
  const doneTitles = new Map<string, string>();
  for (const c of onRecord) if (title(c)) doneTitles.set(normTitle(title(c)), c);

  // CIS 4000 + CIS 4010 (and lab or design pairs like it) are one two-semester
  // course under one title.
  const halves = (a: string, b: string) =>
    subjectOf(a) === subjectOf(b) && Math.abs(numberOf(a) - numberOf(b)) === 10 && title(a) === title(b);

  const planned = output.plan.schedule.flatMap((t) => t.courses.map((c) => ({ ...c, code: norm(c.code), term: t.term })));

  // repeat-taken, duplicate, catalogue, offering, avoid
  const seenTwin = new Map<string, string>();
  const seenTitle = new Map<string, string>();
  const avoid = new Set(student.intent.avoid.flatMap((c) => twins(catalog, c)));
  for (const p of planned) {
    const course = catalog.courses.get(p.code);
    const name = normTitle(course?.title ?? "");
    const had = done.get(p.code);
    if (had) add("repeat-taken", "fail", `${p.code} planned in ${p.term}; already on the record as ${had}`, [p.code, had]);
    else if (name && doneTitles.has(name) && !halves(p.code, doneTitles.get(name)!)) {
      const other = doneTitles.get(name)!;
      // Same title under an unrelated code is only a suspicion: Penn does
      // not cross-list them.
      add("repeat-taken", "warn", `${p.code} planned in ${p.term}; ${other} on the record has the same title "${title(other)}"`, [p.code, other]);
    }
    const twin = twins(catalog, p.code).map((t) => seenTwin.get(t)).find((x) => x);
    if (twin) add("duplicate", "fail", `${p.code} and ${twin} both planned (same or cross-listed course)`, [twin, p.code]);
    else if (name && seenTitle.has(name) && !halves(p.code, seenTitle.get(name)!)) {
      add("duplicate", "warn", `${p.code} and ${seenTitle.get(name)} both planned, both titled "${course!.title}"`, [seenTitle.get(name)!, p.code]);
    }
    for (const t of twins(catalog, p.code)) seenTwin.set(t, p.code);
    if (name) seenTitle.set(name, p.code);

    if (!course) {
      const others = p.slotIds.flatMap((id) => {
        const f = findSlot(student, id);
        if (!f || f.only) return [];
        const o = readOptions(f.rule);
        return [...catalog.courses.values()].filter((c) =>
          // Not an alternative: one the student asked to leave out, or one the
          // plan already puts in this same requirement.
          !done.has(c.code) && !student.intent.avoid.map(norm).includes(c.code) &&
          !planned.some((q) => norm(q.code) === c.code && q.slotIds.includes(id)) && (c.offered.fall || c.offered.spring) && c.credits > 0 && numberOf(c.code) < 5000 &&
          !ODD_TITLE.test(c.title) && eligibility(catalog, o, c.code) !== "no"
        ).map((c) => c.code);
      }).sort();
      // With no offered alternative, naming Penn's own listed course is the
      // only thing left to do, so that is a warning and not a failure.
      add("not-in-catalog", others.length ? "fail" : "warn", `${p.code} planned in ${p.term} is in none of Penn's three semester lists or details; ${others.length} offered courses also satisfy the rule${others.length ? ` (e.g. ${others.slice(0, 3).join(", ")})` : ""}`, [p.code]);
    }
    else {
      const o = course.offered;
      const season = ({ "10": "spring", "20": "summer", "30": "fall" } as const)[p.term.slice(4) as "10"];
      if ((o.fall || o.spring || o.summer) && season && !o[season]) {
        add("not-offered", "warn", `${p.code} planned in ${p.term} (${season}); seen only in ${Object.entries(o).filter(([, v]) => v).map(([k]) => k).join(", ")}`, [p.code]);
      }
    }
    if (avoid.has(p.code)) add("avoid", "fail", `${p.code} planned though the student asked to avoid it`, [p.code]);
  }

  // wrong-slot, overfill, odd-course
  const filed = new Map<string, string[]>();
  const listedSomewhere = new Set<string>();
  for (const p of planned) {
    p.slotIds.forEach((slotId, i) => {
      const found = findSlot(student, slotId);
      const label = p.countsToward[i] ?? slotId;
      if (!found) {
        add("wrong-slot", "fail", `${p.code} filed under ${label}, which no audit rule matches (${slotId})`, [p.code]);
        return;
      }
      filed.set(slotId, [...(filed.get(slotId) ?? []), p.code]);
      let options: Options;
      if (found.only) {
        options = readOptions({ id: "", label: "", status: "open", advice: [{ code: found.only }] });
      } else options = readOptions(found.rule);
      if (!hasOptions(options)) {
        uncheckable++;
        return;
      }
      const how = eligibility(catalog, options, p.code);
      // CIS's own list: "unrestricted" counts as a technical elective.
      const cisList = /technical elective/i.test(found.blockTitle + " " + found.rule.label + " " + label) &&
        options.attributes.has("EUCU") &&
        twins(catalog, p.code).some((t) => catalog.cisTechElective.get(t) === "unrestricted");
      // The code itself, not a cross-listed twin of it: a plan that prints the
      // MBA number of a course Penn names under its undergraduate number is wrong.
      if (options.codes.has(p.code)) listedSomewhere.add(p.code);
      if (how === "no" && !cisList) {
        if (options.unread.length) uncheckable++;
        else {
          const attrs = twins(catalog, p.code).flatMap((t) => [...(catalog.courses.get(t)?.attributes ?? [])]);
          add("wrong-slot", "fail", `${p.code} "${title(p.code)}" filed under "${label}", which does not accept it (attributes ${attrs.join(",") || "none"})`, [p.code]);
        }
      }
    });
  }
  for (const [slotId, codes] of filed) {
    const found = findSlot(student, slotId)!;
    const label = `${slotId.split("|")[0]} · ${found.rule.label}`;
    if (!found.only && found.rule.status === "met") {
      add("overfill", "fail", `${codes.join(", ")} planned for "${label}", which the audit already marks met`, codes);
      continue;
    }
    const { need, unit } = found.only ? { need: 1, unit: "courses" as const } : remaining(found.rule);
    const amounts = codes.map((c) => (unit === "cu" ? cu(c) : 1));
    const total = amounts.reduce((s, x) => s + x, 0);
    if (total - Math.min(...amounts) >= need - 1e-9) {
      add("overfill", "fail", `"${label}" needs ${Math.max(need, 0)} ${unit} and got ${total}: ${codes.join(", ")}`, codes);
    }
  }
  for (const p of planned) {
    const course = catalog.courses.get(p.code);
    const odd = ODD_TITLE.test(course?.title ?? "") ? "independent study / research / majors' seminar" : numberOf(p.code) >= 6000 ? "a 6000+ course" : "";
    if (odd && !listedSomewhere.has(p.code)) {
      const named = p.slotIds.flatMap((id) => {
        const f = findSlot(student, id);
        return f ? twins(catalog, p.code).filter((t) => t !== p.code && readOptions(f.rule).codes.has(t)) : [];
      });
      add("odd-course", "warn", `${p.code} "${course?.title}" (${odd}) under ${p.countsToward.join(" + ")}, ${named.length ? `though the rule names it as ${named[0]}` : "not named by the rule"}`, [p.code]);
    }
  }

  // sequence
  const parts = (codes: string[]) =>
    codes.flatMap((code) => {
      const part = sequencePart(title(code));
      return part ? [{ code, key: `${subjectOf(code)} ${part[0]}`, rank: part[1] }] : [];
    });
  const plannedParts = parts(planned.map((p) => p.code));
  const takenParts = parts(onRecord);
  const termOf = new Map(planned.map((p) => [p.code, p.term]));
  for (const one of plannedParts.filter((x) => x.rank === 1)) {
    for (const two of plannedParts.filter((x) => x.rank === 2 && x.key === one.key)) {
      if (termOf.get(two.code)! <= termOf.get(one.code)!) {
        add("sequence", "warn", `${two.code} "${title(two.code)}" in ${termOf.get(two.code)}, not after ${one.code} in ${termOf.get(one.code)}`, [one.code, two.code]);
      }
    }
    for (const two of takenParts.filter((x) => x.rank === 2 && x.key === one.key)) {
      add("sequence", "warn", `${one.code} "${title(one.code)}" planned though ${two.code} "${title(two.code)}" is already taken`, [one.code, two.code]);
    }
  }
  for (const p of planned) {
    const text = catalog.courses.get(p.code)?.prerequisites ?? "";
    for (const m of text.matchAll(/\b([A-Z]{2,5})[ -](\d{3,4})\b/g)) {
      const pre = `${m[1]} ${m[2]}`;
      const later = termOf.get(pre);
      if (later && later > p.term && !done.has(pre)) {
        add("sequence", "warn", `${p.code} in ${p.term} names prerequisite ${pre}, planned later in ${later}`, [p.code, pre]);
      }
    }
  }

  // below-level
  const upper = new Map<string, number>();
  for (const c of onRecord) if (numberOf(c) >= 2000) upper.set(subjectOf(c), (upper.get(subjectOf(c)) ?? 0) + 1);
  for (const p of planned) {
    if (numberOf(p.code) < 2000 && (upper.get(subjectOf(p.code)) ?? 0) >= 2 && !listedSomewhere.has(p.code)) {
      add("below-level", "warn", `${p.code} "${title(p.code)}" planned after ${upper.get(subjectOf(p.code))} ${subjectOf(p.code)} courses at 2000+`, [p.code]);
    }
  }

  // load
  const scenario = output.plan.scenarios.find((s) => s.id === output.plan.chosen);
  const auditCu = new Map<string, number>();
  for (const a of student.structured.audits) for (const c of a.audit.courses) auditCu.set(norm(c.code), c.credits ?? 1);
  for (const t of output.plan.schedule) {
    if (t.courses.length === 0) continue;
    const added = t.courses.reduce((s, c) => s + c.credits, 0);
    const registered = [...new Set((student.structured.history[t.term] ?? []).map(norm))]
      .reduce((s, c) => s + (auditCu.get(c) ?? cu(c)), 0);
    const summer = t.term.endsWith("20");
    let limit = summer ? 4 : scenario?.maxLoad ?? 7;
    if (student.intent.maxLoad !== null) limit = Math.min(limit, student.intent.maxLoad);
    if (added + registered > limit + 1e-9) {
      add("load", "fail", `${t.term}: ${added} planned + ${registered} registered = ${added + registered} cu, over ${limit}`, t.courses.map((c) => c.code));
    }
  }

  // missed-fill
  const scheduled = new Set(planned.flatMap((p) => twins(catalog, p.code)));
  for (const u of output.plan.unfilled) {
    if (!/^no eligible course|^only /.test(u.reason)) continue;
    const found = findSlot(student, u.slotId);
    // Breadth carries rules (distinct departments, upper level) that no audit
    // line states, so it is not judged.
    if (!found || /business breadth/i.test(found.blockTitle)) {
      uncheckable++;
      continue;
    }
    const options = found.only
      ? readOptions({ id: "", label: "", status: "open", advice: [{ code: found.only }] })
      : readOptions(found.rule);
    if (!hasOptions(options) || options.unread.length) {
      uncheckable++;
      continue;
    }
    const open: string[] = [];
    for (const [code, c] of catalog.courses) {
      if (done.has(code) || scheduled.has(code) || avoid.has(code)) continue;
      if (!(c.offered.fall || c.offered.spring) || c.credits <= 0) continue;
      const how = eligibility(catalog, options, code);
      if (how === "no") continue;
      if (how === "other") {
        if (numberOf(code) >= 5000 || numberOf(code) % 100 >= 97 || ODD_TITLE.test(c.title) || /special topics/i.test(c.title)) continue;
        const part = sequencePart(c.title);
        if (part && part[1] > 1) continue;
        if (numberOf(code) < 2000 && (upper.get(subjectOf(code)) ?? 0) >= 1) continue;
      }
      open.push(code);
      if (open.length === 3) break;
    }
    if (open.length) add("missed-fill", "warn", `"${u.degreeLabel} · ${u.label}": planner said "${u.reason}", but e.g. ${open.join(", ")} is untaken, offered and accepted`, open);
  }

  return { findings, uncheckable };
}
