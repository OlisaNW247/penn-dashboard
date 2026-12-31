// The simulator's own reading of Penn's course data and of an audit rule's
// options. It is used by the generator (to choose courses a rule accepts) and
// by the checker (to judge the planner). It imports NOTHING from the planner on
// purpose: a checker that asked the planner "is this eligible?" would agree
// with every mistake the planner makes.

export const SEMESTERS = ["2026C", "2027A", "2026B"];
export const API = "https://penncoursereview.com/api/base";

export interface Course {
  code: string;
  title: string;
  credits: number;
  attributes: Set<string>;
  crosslistings: Set<string>;
  prerequisites: string;
  offered: { fall: boolean; spring: boolean; summer: boolean };
}

export interface Catalog {
  courses: Map<string, Course>;
  /** CIS technical-elective list: code -> status. */
  cisTechElective: Map<string, string>;
  detailed: Set<string>;
}

export function norm(raw: unknown): string {
  const t = String(raw ?? "").trim().replace(/\s+/g, " ").toUpperCase();
  const m = /^([A-Z&]{2,5})[\s-]*(\d{3,4}[A-Z]?)$/.exec(t);
  return m ? `${m[1]} ${m[2]}` : t;
}
export function normTitle(t: string): string {
  return t.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
}
export const subjectOf = (code: string) => code.split(" ")[0];
export const numberOf = (code: string) => parseInt(code.split(" ")[1] ?? "", 10);

export function newCatalog(): Catalog {
  return { courses: new Map(), cisTechElective: new Map(), detailed: new Set() };
}

export function addCourse(cat: Catalog, partial: {
  code: string; title?: string; credits?: number; attributes?: string[]; crosslistings?: string[];
  prerequisites?: string; semester?: string;
}): Course {
  const code = norm(partial.code);
  let c = cat.courses.get(code);
  if (!c) {
    c = {
      code, title: "", credits: 1, attributes: new Set(), crosslistings: new Set(), prerequisites: "",
      offered: { fall: false, spring: false, summer: false },
    };
    cat.courses.set(code, c);
  }
  if (partial.title && !c.title) c.title = partial.title;
  if (partial.credits !== undefined && Number.isFinite(partial.credits)) c.credits = partial.credits;
  for (const a of partial.attributes ?? []) c.attributes.add(a.toUpperCase());
  for (const x of partial.crosslistings ?? []) {
    const n = norm(x);
    if (n !== code) c.crosslistings.add(n);
  }
  if (partial.prerequisites) c.prerequisites = partial.prerequisites;
  const s = partial.semester?.slice(-1);
  if (s === "A") c.offered.spring = true;
  if (s === "B") c.offered.summer = true;
  if (s === "C") c.offered.fall = true;
  return c;
}

/** The code and every code it is cross-listed with, either direction. */
export function twins(cat: Catalog, code: string): string[] {
  const out = new Set([norm(code)]);
  const queue = [...out];
  if (!cat.reverse || cat.reverseSize !== cat.courses.size + cat.detailed.size) buildReverse(cat);
  while (queue.length) {
    const c = queue.pop()!;
    for (const x of [...(cat.courses.get(c)?.crosslistings ?? []), ...(cat.reverse!.get(c) ?? [])]) {
      if (!out.has(x)) {
        out.add(x);
        queue.push(x);
      }
    }
  }
  return [...out].sort();
}
export interface Catalog {
  reverse?: Map<string, string[]>;
  reverseSize?: number;
}
function buildReverse(cat: Catalog): void {
  const r = new Map<string, string[]>();
  for (const c of cat.courses.values()) {
    for (const x of c.crosslistings) r.set(x, [...(r.get(x) ?? []), c.code]);
  }
  cat.reverse = r;
  cat.reverseSize = cat.courses.size + cat.detailed.size;
}

async function json(fetchImpl: typeof fetch, url: string): Promise<unknown> {
  const res = await fetchImpl(url);
  if (!res.ok) return undefined;
  try {
    return await res.json();
  } catch {
    return undefined;
  }
}

type Row = Record<string, unknown>;
function fold(cat: Catalog, r: Row, semester: string, extraAttr?: string): void {
  const code = norm(r.id ?? r.code);
  if (!/^[A-Z&]{2,5} \d{3,4}[A-Z]?$/.test(code)) return;
  const attributes = Array.isArray(r.attributes)
    ? r.attributes.map((a) => String((a as Row)?.code ?? a))
    : [];
  if (extraAttr) attributes.push(extraAttr);
  const crosslistings = Array.isArray(r.crosslistings)
    ? r.crosslistings.map((x) => String((x as Row)?.id ?? (x as Row)?.code ?? x))
    : [];
  addCourse(cat, {
    code,
    title: typeof r.title === "string" ? r.title : "",
    credits: r.credits === null || r.credits === undefined ? undefined : Number(r.credits),
    attributes,
    crosslistings,
    prerequisites: typeof r.prerequisites === "string" ? r.prerequisites : "",
    semester,
  });
}

export async function loadLists(cat: Catalog, fetchImpl: typeof fetch): Promise<void> {
  for (const sem of SEMESTERS) {
    const rows = await json(fetchImpl, `${API}/${sem}/courses/`);
    if (Array.isArray(rows)) for (const r of rows as Row[]) fold(cat, r, sem);
  }
  const cis = await json(fetchImpl, "https://advising.cis.upenn.edu/assets/json/37cu_csci_tech_elective_list.json");
  if (Array.isArray(cis)) {
    for (const r of cis as Row[]) cat.cisTechElective.set(norm(r.course4d), String(r.status ?? ""));
  }
}

export async function loadAttributes(cat: Catalog, fetchImpl: typeof fetch, attrs: string[]): Promise<void> {
  for (const attr of [...new Set(attrs)].sort()) {
    for (const sem of SEMESTERS.filter((s) => !s.endsWith("B"))) {
      const rows = await json(fetchImpl, `${API}/${sem}/search/courses/?attributes=${encodeURIComponent(attr)}`);
      if (Array.isArray(rows)) for (const r of rows as Row[]) fold(cat, r, sem, attr);
    }
  }
}

/** Per-course detail: the only place cross-listings and prerequisites are. */
export async function ensureDetails(cat: Catalog, fetchImpl: typeof fetch, codes: Iterable<string>): Promise<void> {
  const wanted = [...new Set([...codes].map(norm))]
    .filter((c) => /^[A-Z]{2,5} \d{3,4}[A-Z]?$/.test(c) && !cat.detailed.has(c)).sort();
  let next = 0;
  await Promise.all(Array.from({ length: 4 }, async () => {
    while (next < wanted.length) {
      const code = wanted[next++];
      for (const sem of SEMESTERS) {
        const r = await json(fetchImpl, `${API}/${sem}/courses/${code.replace(" ", "-")}/`) as Row | undefined;
        if (r) {
          fold(cat, { ...r, id: code }, sem);
          break;
        }
      }
      cat.detailed.add(code);
    }
  }));
  cat.reverse = undefined;
}

// ---------------------------------------------------------------------------
// Audit rules
// ---------------------------------------------------------------------------

export interface AuditRule {
  id: string;
  label: string;
  status: string;
  needCourses?: number | null;
  needCredits?: number | null;
  appliedCount?: number | null;
  appliedCredits?: number | null;
  applied?: { code: string; credits?: number; title?: string; isInProgress?: boolean }[];
  advice?: { code: string }[];
  adviceText?: string | null;
  children?: AuditRule[];
  [k: string]: unknown;
}
export interface AuditBlock {
  id: string;
  type: string;
  title: string;
  rules: AuditRule[];
  [k: string]: unknown;
}
export interface Audit {
  goals: Record<string, unknown>;
  blocks: AuditBlock[];
  courses: { code: string; title?: string; credits?: number; isInProgress?: boolean }[];
  [k: string]: unknown;
}

export interface Options {
  codes: Set<string>;
  patterns: string[];
  attributes: Set<string>;
  ranges: { subject: string; from: number; to: number }[];
  subjects: Set<string>;
  notCodes: Set<string>;
  notAttributes: Set<string>;
  notSubjects: Set<string>;
  notNumbers: Set<number>;
  /** An info line this reader does not understand. */
  unread: string[];
}

const CODES = /[A-Z]{2,5}\s*\d{3,4}/g;
const ATTR_LIST = /attribute\s+([A-Z0-9]{3,6}(?:(?:\s*,\s*|\s+or\s+)[A-Z0-9]{3,6}\b)*)/gi;
const splitAttrs = (s: string) => s.split(/\s*,\s*|\s+or\s+/i).map((x) => x.trim().toUpperCase()).filter(Boolean);

export function readOptions(rule: AuditRule): Options {
  const o: Options = {
    codes: new Set(), patterns: [], attributes: new Set(), ranges: [], subjects: new Set(),
    notCodes: new Set(), notAttributes: new Set(), notSubjects: new Set(), notNumbers: new Set(), unread: [],
  };
  for (const a of rule.advice ?? []) {
    const c = norm(a.code);
    if (c.includes("@")) o.patterns.push(c);
    else if (c) o.codes.add(c);
  }
  for (const child of rule.children ?? []) {
    if (child.status !== "info") continue;
    const t = child.label.trim();
    let m: RegExpExecArray | null;
    const not = /may not be satisfied with (.+)$/i.exec(t);
    if (not) {
      for (const piece of not[1].split(/\s+or\s+(?=any\b)/i)) {
        const attr = [...piece.matchAll(ATTR_LIST)];
        if (attr.length) attr.forEach((x) => splitAttrs(x[1]).forEach((a) => o.notAttributes.add(a)));
        else if ((m = /any (\d{4}) course/i.exec(piece))) o.notNumbers.add(Number(m[1]));
        else if ((m = /any ([A-Z]{2,5}) course/.exec(piece))) o.notSubjects.add(m[1]);
        else (piece.match(CODES) ?? []).forEach((c) => o.notCodes.add(norm(c)));
      }
    } else if (/^Any course\(s\) with attribute/i.test(t)) {
      [...t.matchAll(ATTR_LIST)].forEach((x) => splitAttrs(x[1]).forEach((a) => o.attributes.add(a)));
    } else if ((m = /^Any ([A-Z]{2,5}) (\d{4})-(\d{4}) course/.exec(t))) {
      o.ranges.push({ subject: m[1], from: Number(m[2]), to: Number(m[3]) });
    } else if ((m = /^Any ([A-Z]{2,5}) course/.exec(t))) {
      o.subjects.add(m[1]);
    } else if ((m = /following list is required:(.+)$/i.exec(t))) {
      (m[1].match(CODES) ?? []).forEach((c) => o.codes.add(norm(c)));
    } else {
      o.unread.push(t);
    }
  }
  return o;
}

export function hasOptions(o: Options): boolean {
  return o.codes.size + o.patterns.length + o.attributes.size + o.ranges.length + o.subjects.size > 0;
}

function patternMatches(pattern: string, code: string): boolean {
  const esc = pattern.replace(/\s+/g, " ").split("@").map((p) => p.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join(".*");
  return new RegExp(`^${esc}$`).test(code);
}

/** `explicit`: Penn names the course; `other`: a rule sweeps it in; `no`. */
export function eligibility(cat: Catalog, o: Options, code: string): "explicit" | "other" | "no" {
  const codes = twins(cat, code);
  const attrs = new Set(codes.flatMap((c) => [...(cat.courses.get(c)?.attributes ?? [])]));
  const explicit = codes.some((c) => o.codes.has(c));
  const other = codes.some((c) =>
    o.patterns.some((p) => patternMatches(p, c)) ||
    o.ranges.some((r) => subjectOf(c) === r.subject && numberOf(c) >= r.from && numberOf(c) <= r.to) ||
    o.subjects.has(subjectOf(c))
  ) || [...o.attributes].some((a) => attrs.has(a));
  if (!explicit && !other) return "no";
  if (codes.some((c) => o.notCodes.has(c) || o.notSubjects.has(subjectOf(c)) || o.notNumbers.has(numberOf(c)))) {
    return "no";
  }
  if ([...o.notAttributes].some((a) => attrs.has(a))) return "no";
  return explicit ? "explicit" : "other";
}

export const ODD_TITLE = /independent study|indep study|thesis|directed (study|research|reading)|\bresearch\b|internship|practicum|seminar for majors|majors? seminar|study abroad/i;

/** "Accounting I" -> ["accounting", 1]; null when the title carries no part. */
export function sequencePart(title: string): [string, number] | null {
  const m = /^(.*?)[\s,:-]+(iii|ii|i|iv|a|b|1|2)$/i.exec(title.trim());
  if (!m) return null;
  const rank = { i: 1, ii: 2, iii: 3, iv: 4, a: 1, b: 2, "1": 1, "2": 2 }[m[2].toLowerCase()]!;
  return [normTitle(m[1]), rank];
}
