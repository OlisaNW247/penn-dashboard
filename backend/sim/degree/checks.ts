// Judges one plan against what the generator knows to be true. Eligibility is
// read here (catalogIndex.ts) and never asked of the planner.

import {
  type AuditRule, type Catalog, eligibility, hasOptions, norm, normTitle, numberOf, ODD_TITLE, type Options,
  readOptions, sequencePart, subjectOf, twins,
} from "./catalogIndex.ts";
import type { Student } from "./students.ts";

export const RULES = [
  "equivalent", "language-order", "language-jump", "halves-order", "level-order", "unfit-pick", "bare-title",
  "short-reads-complete", "finish-early",
  "record-has-option", "foundation-late", "part-without-first", "lopsided", "vague-wording",
  "senior-early", "repeat-taken", "duplicate", "not-in-catalog", "not-offered", "wrong-slot", "overfill", "sequence", "below-level",
  "odd-course", "pair-split", "writing-late", "tidy-later", "load", "avoid", "missed-fill", "silent-gap", "double-count", "unstable", "crash", "timeout",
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
    notes?: string[];
    schedule: {
      term: string;
      courses: { code: string; title: string; credits: number; countsToward: string[]; slotIds: string[] }[];
      registeredCredits?: number;
    }[];
    unfilled: { slotId: string; label: string; degreeLabel: string; reason: string }[];
    coverage?: { degreeId: string; slots: number; filled: number; complete: boolean }[];
  };
}

/** Subjects whose numbers under 1000 are a language sequence (this reader's
 *  own list). */
const LANGUAGES = new Set(
  ("AMHR ARAB ARMN BENG CHIN DTCH FILP FREN GREK GRMN GUJR HEBR HIND HUNG IGBO INDO IRIS ITAL JPAN KORN LATN MALG " +
    "MLYM MRTI PERS PLSH PORT PRTG PUNJ QUEC RUSS SKRT SPAN SWAH SWED TAML TELU THAI TIGR TURK UKRN URDU VIET YDSH YORB ZULU")
    .split(" "),
);

/** Sequences reviewers named; the checker's own list. */
const SEQUENCES: [string, string][] = [
  ["CIS 1100", "CIS 1200"], ["CIS 1200", "CIS 1210"], ["CIS 1600", "CIS 1210"], ["CIS 4600", "CIS 4610"],
  ["MATH 1400", "MATH 1410"], ["ACCT 1010", "ACCT 1020"], ["CHEM 1012", "CHEM 1022"], ["BIOL 1101", "BIOL 1102"],
  ["STAT 1010", "STAT 1020"], ["PHYS 0140", "PHYS 0141"], ["PHYS 0150", "PHYS 0151"], ["PHYS 0140", "PHYS 0151"],
  ["PHYS 0150", "PHYS 0141"], ["MATH 3000", "MATH 3600"], ["MATH 3000", "MATH 3700"], ["NURS 1010", "NURS 1020"],
  ["CHEM 2410", "CHEM 2510"],
];

/** A laboratory must not come before its lecture. */
const LABS: [string, string][] = [["CHEM 1012", "CHEM 1101"], ["CHEM 1022", "CHEM 1102"], ["BIOL 1121", "BIOL 1123"]];

const BREADTH =
  /humanities|social science|societ|cultur|gen(eral)? ?ed|sector|exploration|technology in business|free elective|professional elective|engineering elective|natural science|science, or/i;
const HALFLESS = /topic|seminar|stud(y|ies)|special|research|independent|thesis|project|workshop|elective/i;

const isSeniorWork = (p: { code: string; title: string; countsToward: string[] }) =>
  /senior (design|project)|\bthesis\b/i.test(p.title) || p.countsToward.some((x) => /design project i{1,2}\b/i.test(x)) ||
  p.countsToward.some((x) => /senior (design|project|thesis|capstone)|capstone/i.test(x.split(" · ").pop()!));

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
  // A trailing letter marks the halves too (CBE 3300A and CBE 3300B).
  const letterHalf = (c: string) => /^(.*\d)([AB])$/.exec(c);
  const halves = (a: string, b: string) =>
    subjectOf(a) === subjectOf(b) && title(a) === title(b) &&
    (Math.abs(numberOf(a) - numberOf(b)) === 10 ||
      (!!letterHalf(a) && !!letterHalf(b) && letterHalf(a)![1] === letterHalf(b)![1]));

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

  // equivalent: two versions of one course (undergraduate and graduate number,
  // or with and without its lab), both planned or one already on the record.
  const bare = (t: string) => normTitle(t.replace(/\b(with|without|w\/o|w\/)\s*(a\s+)?lab(oratory)?\b\.?/ig, ""));
  const marked = (t: string) => /\b(with|without|w\/o|w\/)\s*(a\s+)?lab/i.test(t);
  const versions = (a: string, b: string) => {
    if (subjectOf(a) !== subjectOf(b) || twins(catalog, a).includes(b) || !title(a) || bare(title(a)) !== bare(title(b))) return false;
    const x = numberOf(a), y = numberOf(b);
    return marked(title(a)) !== marked(title(b)) || (x % 1000 === y % 1000 && (x < 5000) !== (y < 5000));
  };
  for (const [i, p] of planned.entries()) {
    const other = onRecord.find((c) => versions(p.code, c)) ?? planned.slice(0, i).find((q) => versions(p.code, q.code))?.code;
    if (other) add("equivalent", "fail", `${p.code} "${title(p.code)}" planned beside ${other} "${title(other)}"`, [other, p.code]);
  }

  // order inside one subject, between planned courses
  const language = (c: string) => LANGUAGES.has(subjectOf(c)) && numberOf(c) < 1000;
  const stem = (c: string) => normTitle(title(c).replace(/\b(I|II|III|IV)\b/g, ""));
  for (const a of planned) {
    for (const b of planned) {
      if (subjectOf(a.code) !== subjectOf(b.code) || !(numberOf(a.code) < numberOf(b.code))) continue;
      // Levels are a hundred apart within a track: CHIN 0160 (Business Chinese
      // I) beside 0100, or Modern Greek 0180 beside Classical 0100, are not.
      if (language(a.code) && language(b.code) && (numberOf(b.code) - numberOf(a.code)) % 100 === 0 && b.term <= a.term) {
        add("language-order", "warn", `${b.code} in ${b.term}, not after ${a.code} in ${a.term}`, [a.code, b.code]);
      }
      if (numberOf(b.code) - numberOf(a.code) === 10 && stem(a.code) && stem(a.code) === stem(b.code) && b.term <= a.term) {
        add("halves-order", "warn", `${b.code} "${title(b.code)}" in ${b.term}, not after ${a.code} "${title(a.code)}" in ${a.term}`, [a.code, b.code]);
      }
      if (Math.floor(numberOf(a.code) / 1000) < Math.floor(numberOf(b.code) / 1000) && b.term < a.term && !isSeniorWork(a)) {
        add("level-order", "warn", `${b.code} in ${b.term} before ${a.code} in ${a.term}`, [a.code, b.code]);
      }
    }
  }
  for (const [first, second] of SEQUENCES) {
    const a = planned.find((p) => p.code === first), b = planned.find((p) => p.code === second);
    if (a && b && b.term <= a.term) add("halves-order", "warn", `${second} in ${b.term}, not after ${first} in ${a.term}`, [first, second]);
  }
  for (const [lecture, lab] of LABS) {
    const a = planned.find((p) => p.code === lecture), b = planned.find((p) => p.code === lab);
    if (a && b && b.term < a.term) add("halves-order", "warn", `lab ${lab} in ${b.term}, before its lecture ${lecture} in ${a.term}`, [lecture, lab]);
  }
  // senior design: part II before part I, by the requirement each one fills
  const senior = (which: RegExp) => planned.filter((p) => p.countsToward.some((x) => /senior/i.test(x) && which.test(x)));
  for (const one of senior(/(\sI|#\s*1)$/)) {
    for (const two of senior(/(\sII|#\s*2)$/)) {
      if (two.term <= one.term) add("halves-order", "warn", `${two.code} (part II) in ${two.term}, not after ${one.code} (part I) in ${one.term}`, [one.code, two.code]);
    }
  }
  for (const p of planned) {
    if (language(p.code) && numberOf(p.code) >= 200 &&
      !onRecord.some((c) => subjectOf(c) === subjectOf(p.code)) &&
      !planned.some((q) => subjectOf(q.code) === subjectOf(p.code) && numberOf(q.code) < numberOf(p.code))) {
      add("language-jump", "warn", `${p.code} "${title(p.code)}" with no ${subjectOf(p.code)} before it`, [p.code]);
    }
    if ((p.title === p.code && !title(p.code)) || p.title === "(title not listed)") add("bare-title", "warn", `${p.code} has no title`, [p.code]);
    // unfit-pick: a pick the rule does not name that no advisor would make.
    const namedHere = p.slotIds.some((id) => {
      const f = findSlot(student, id);
      return !!f && twins(catalog, p.code).some((t) => readOptions(f.rule).codes.has(t) || f.only === t);
    });
    const colleges = student.structured.audits.map((a) => String(a.audit.goals.college ?? ""));
    const why = subjectOf(p.code) === "NURS" && !colleges.includes("NU") ? "a Nursing school course"
      : cu(p.code) <= 0.5 && /\blab(oratory)?\b/i.test(title(p.code)) && !p.countsToward.some((x) => /lab/i.test(x.split(" · ").pop()!)) ? "a lab on its own"
      : numberOf(p.code) >= 5000 && /\b(thesis|dissertation)\b/i.test(title(p.code)) ? "a graduate thesis"
      : "";
    if (why && !namedHere) add("unfit-pick", "warn", `${p.code} "${title(p.code)}" is ${why}, under ${p.countsToward.join(" + ")}`, [p.code]);
  }

  // short-reads-complete: units still owed, yet a degree reads as covered.
  for (const u of output.plan.unfilled.filter((x) => x.slotId === "policy|totalFloor")) {
    for (const c of output.plan.coverage ?? []) {
      const label = student.structured.audits.find((a) => a.degreeId === c.degreeId)?.label;
      if ((u.degreeLabel === "both degrees" || u.degreeLabel === label) && c.slots > 0 && (c.complete || c.filled >= c.slots)) {
        add("short-reads-complete", "fail", `${label}: ${c.filled} of ${c.slots} covered while "${u.label}" is unfilled`, []);
      }
    }
  }

  // senior-early: senior project, design or thesis anywhere but the last
  // fall and spring the plan covers, counted to its finish term (which owed
  // electives may push past the last course). A year-long pair runs fall to
  // spring, so a plan ending in a fall keeps the year before.
  const long = [...new Set(planned.map((p) => p.term).filter((t) => !t.endsWith("20")))].sort();
  const finish = (output.plan.scenarios.find((x) => x.id === output.plan.chosen) as { finishTerm?: string | null } | undefined)
    ?.finishTerm ?? long[long.length - 1];
  if (long.length > 2 && finish) {
    // The last spring at or before the finish, and the fall before it.
    const year = Number(finish.slice(0, 4));
    const spring = finish.endsWith("10") || finish.endsWith("20") ? `${year}10` : `${year}10`;
    const fall = `${Number(spring.slice(0, 4)) - 1}30`;
    for (const p of planned.filter(isSeniorWork)) {
      if (p.term < fall) add("senior-early", "warn", `${p.code} planned in ${p.term}; the plan finishes ${finish}`, [p.code]);
    }
  }

  // record-has-option: a course planned for a requirement that already lists
  // one on the record which Penn shows under no requirement.
  for (const audit of student.structured.audits) {
    const used = new Set<string>();
    const walk = (r: AuditRule) => {
      (r.applied ?? []).forEach((x) => used.add(x.code));
      (r.children ?? []).forEach(walk);
    };
    audit.audit.blocks.forEach((b) => b.rules.forEach(walk));
    for (const p of planned) {
      for (const id of p.slotIds.filter((x) => x.startsWith(`${audit.degreeId}|`))) {
        const found = findSlot(student, id);
        if (!found || found.only) continue;
        const listed = (found.rule.advice ?? []).map((x) => x.code);
        // One record course answers for one requirement: the one the planner
        // already held it for does not make the next a fault.
        const held = listed.find((c) =>
          !twins(catalog, c).some((t) => used.has(t)) && twins(catalog, c).some((t) => onRecord.includes(t)) &&
          !output.plan.unfilled.some((u) => u.reason.includes(c) && /already on your record/.test(u.reason))
        );
        const { need, unit } = remaining(found.rule);
        if (held && !twins(catalog, held).includes(p.code) && need <= (unit === "cu" ? cu(held) : 1)) {
          add("record-has-option", "fail", `${p.code} planned for "${found.rule.label.trim()}" though ${held} is on the record and unapplied`, [p.code, held]);
        }
      }
    }
  }

  // foundation-late: the major's own introductory course, or a second-year one
  // left to the last two terms, sits two or more fall/spring terms after a
  // breadth course it could have traded places with (both offered in the other's season, both terms still within the load).
  const plannedScenario = output.plan.scenarios.find((s) => s.id === output.plan.chosen);
  const loadOf = new Map(output.plan.schedule.map((t) => [t.term, t.courses.reduce((s, c) => s + c.credits, 0) + (t.registeredCredits ?? 0)]));
  const core = (p: { countsToward: string[] }) => p.countsToward.some((x) => !BREADTH.test(x.split(" · ").pop()!));
  const offeredIn = (code: string, t: string) => {
    const o = catalog.courses.get(code)?.offered;
    return !o || o[t.endsWith("10") ? "spring" : t.endsWith("20") ? "summer" : "fall"];
  };
  for (const p of planned) {
    if (numberOf(p.code) >= 3000 || (numberOf(p.code) >= 2000 && long.indexOf(p.term) < long.length - 2) || language(p.code) || isSeniorWork(p) || !core(p) || !plannedScenario) continue;
    const max = plannedScenario.maxLoad + 1e-9;
    const swap = planned.find((q) =>
      !core(q) && !language(q.code) && !isSeniorWork(q) && subjectOf(q.code) !== "WRIT" &&
      long.indexOf(p.term) - long.indexOf(q.term) >= 2 && long.indexOf(q.term) >= 0 &&
      offeredIn(p.code, q.term) && offeredIn(q.code, p.term) &&
      loadOf.get(q.term)! - cu(q.code) + cu(p.code) <= max && loadOf.get(p.term)! - cu(p.code) + cu(q.code) <= max
    );
    if (swap) add("foundation-late", "warn", `${p.code} in ${p.term} while ${swap.code} holds room in ${swap.term}`, [p.code, swap.code]);
  }

  // part-without-first: a second half with its first neither on the record nor
  // planned, though some requirement lists the first.
  const everywhere = [...onRecord, ...planned.map((p) => p.code)];
  // Codes a still-open requirement names outright (itself, or beside one or two
  // others), planned or not: a planned course is on `everywhere`, so the
  // planned ones alone could never show a missing half, and a first half named
  // only by a met or a long menu rule is not one the student still owes.
  // A rule that names both halves and needs fewer than all of them offers a
  // choice, not a sequence.
  const naming: { codes: Set<string>; all: boolean }[] = [];
  const walk = (rules: AuditRule[]) => {
    for (const r of rules) {
      const codes = readOptions(r).codes;
      if (r.status !== "complete" && codes.size <= 3) naming.push({ codes, all: (r.needCourses ?? 0) >= codes.size });
      walk(r.children ?? []);
    }
  };
  for (const a of student.structured.audits) {
    for (const b of (a.audit as { blocks: { rules: AuditRule[] }[] }).blocks) walk(b.rules);
  }
  for (const p of planned) {
    const auditCodes = new Set(naming.filter((n) => n.all || !n.codes.has(p.code)).flatMap((n) => [...n.codes]));
    const named = SEQUENCES.find(([, second]) => second === p.code)?.[0];
    const part = sequencePart(title(p.code));
    const first = named ?? (part && part[1] === 2
      ? [...auditCodes].find((c) => {
        const o = sequencePart(title(c));
        return subjectOf(c) === subjectOf(p.code) && !!o && o[1] === 1 && o[0] === part[0];
      })
      : undefined);
    // Ten numbers below under the same title: the other half.
    const below = `${subjectOf(p.code)} ${String(numberOf(p.code) - 10).padStart(4, "0")}`;
    if (!first && auditCodes.has(below) && title(below) === title(p.code) && !HALFLESS.test(title(p.code)) &&
      !twins(catalog, below).some((t) => everywhere.includes(t))) {
      add("part-without-first", "warn", `${p.code} "${title(p.code)}" planned with no ${below}`, [p.code, below]);
    }
    // Engineers reach the second physics course through MEAM 1100 as well.
    if (first?.startsWith("PHYS") && everywhere.includes("MEAM 1100")) continue;
    // The first physics course comes with its lab, without it, or as honours.
    if (first?.startsWith("PHYS") && ["PHYS 0140", "PHYS 0150", "PHYS 0170"].some((c) => everywhere.includes(c))) continue;
    if (first && auditCodes.has(first) && !twins(catalog, first).some((t) => everywhere.includes(t))) {
      add("part-without-first", "warn", `${p.code} planned with no ${first} on the record or in the plan`, [p.code, first]);
    }
  }

  // lopsided: more than four courses of one subject in a term, or a term of two
  // units or less before one of five or more while course units are still owed.
  const owed = output.plan.unfilled.some((u) => u.slotId === "policy|totalFloor");
  for (const t of output.plan.schedule) {
    const by = new Map<string, number>();
    for (const c of t.courses) by.set(subjectOf(c.code), (by.get(subjectOf(c.code)) ?? 0) + 1);
    const worst = [...by].find(([, n]) => n > 4);
    if (worst) add("lopsided", "warn", `${worst[1]} ${worst[0]} courses in ${t.term}`, []);
    const small = !t.term.endsWith("20") && (loadOf.get(t.term) ?? 0) <= 2 &&
      output.plan.schedule.some((u) => u.term > t.term && !u.term.endsWith("20") && (loadOf.get(u.term) ?? 0) >= 5);
    if (owed && small) add("lopsided", "warn", `${loadOf.get(t.term)} cu in ${t.term} before a full term`, []);
  }

  // vague-wording: a sentence the student cannot act on.
  for (const note of output.plan.notes ?? []) {
    if (/took too long|than could be looked up/.test(note) || /could not be placed[^:]*$/.test(note)) {
      add("vague-wording", "warn", note.slice(0, 160), []);
    }
  }
  for (const u of output.plan.unfilled) {
    if (/can be filled from Penn's catalogue$/.test(u.reason)) add("vague-wording", "warn", `${u.label}: ${u.reason}`, []);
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
      if (later && later >= p.term && !done.has(pre)) {
        add("sequence", "warn", `${p.code} in ${p.term} names prerequisite ${pre}, planned no earlier, in ${later}`, [p.code, pre]);
      }
    }
  }

  // pair-split: the two halves of senior work are a fall and the spring after.
  const nextLong = (t: string) => t.endsWith("30") ? `${Number(t.slice(0, 4)) + 1}10` : `${t.slice(0, 4)}30`;
  for (const a of planned) {
    if (!isSeniorWork(a)) continue;
    for (const b of planned) {
      const x = sequencePart(title(a.code)), y = sequencePart(title(b.code));
      const halvesOf = subjectOf(a.code) === subjectOf(b.code) && isSeniorWork(b) &&
        (x && y ? x[0] === y[0] && x[1] === 1 && y[1] === 2 : halves(a.code, b.code) && numberOf(a.code) < numberOf(b.code));
      if (halvesOf && (!a.term.endsWith("30") || b.term !== nextLong(a.term))) {
        add("pair-split", "fail", `${a.code} in ${a.term} and ${b.code} in ${b.term} are not a fall and the spring after`, [a.code, b.code]);
      }
    }
  }

  // writing-late: the first-year seminar, outside the first two fall or spring
  // terms that have room for it.
  const seminar = planned.find((p) => subjectOf(p.code) === "WRIT" && numberOf(p.code) < 1000);
  if (seminar) {
    const max = output.plan.scenarios.find((s) => s.id === output.plan.chosen)?.maxLoad ?? 7;
    const roomy: string[] = [];
    let t = nextLong(student.structured.currentTerm);
    for (let i = 0; i < 24 && roomy.length < 2; i++, t = nextLong(t)) {
      const registered = output.plan.schedule.find((x) => x.term === t)?.registeredCredits ?? 0;
      const cap = Math.min(max, student.intent.termLoads?.find((m) => m.term === t)?.maxCu ?? Infinity);
      if (registered + 1 <= cap + 1e-9) roomy.push(t);
    }
    if (seminar.term > roomy[roomy.length - 1]) {
      add("writing-late", "warn", `${seminar.code} in ${seminar.term}, after ${roomy.join(" and ")}`, [seminar.code]);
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
    // Only the fuller scenarios reach Penn's 4 cu a summer.
    let limit = summer ? (["fullSummer", "best"].includes(output.plan.chosen) ? 4 : 2) : scenario?.maxLoad ?? 7;
    limit = Math.min(limit, student.intent.termLoads?.find((m) => m.term === t.term)?.maxCu ?? Infinity);
    if (student.intent.maxLoad !== null) limit = Math.min(limit, student.intent.maxLoad);
    if (added > 0 && added + registered > limit + 1e-9) {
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
