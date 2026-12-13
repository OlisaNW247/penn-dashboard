// Penn's published "Plan of Study" grids, read into plain JSON.
//
// catalog.upenn.edu gives every degree program page a `table.sc_plangrid`: for
// the Engineering BSEs and Nursing it names real courses term by term, for
// Wharton a few fixed codes among placeholders, for most College BA pages only
// the course units of each term (docs/research/degree-data/SAMPLE-PLANS.md).
// The planner uses a grid as an ORDERING PREFERENCE (samplePlan.ts), never as a
// requirement, so this module only has to read what the page says and keep
// what it does not say as `label` rows.
//
// Pure: no I/O and no clock, like pack.ts, so the same code runs in the fetch
// script, in a test against a hand-written fixture and, for the validator, in
// the Edge Function. HTML is read with regular expressions on purpose: the
// grid is CourseLeaf's fixed markup (no nesting inside a row except anchors
// and spans), and a DOM library is a dependency the Edge Function does not
// have. The markup was read from live pages on 2026-12-13 (the research note
// describes a `tbody` and a "Course Units" row that the real pages do not
// have: the real rows are `tr.plangridyear`, `tr.plangridterm`, `tr.even|odd`,
// `tr.plangridsum` and `tr.plangridtotal`, directly under the table).
//
// Nothing here throws on odd input: a page without a grid, a row that reads
// oddly or a number that is a range gives null or a null `cu`, never an
// exception, because one strange page must not stop the other 200.

export interface SamplePlanRow {
  /** Real course codes, "CIS 1200". More than one means "A or B". */
  codes?: string[];
  /** Penn's placeholder text ("Technical Elective"), when there is no code. */
  label?: string;
  /** The row's course units; null when the page gives a range or nothing. */
  cu: number | null;
}

export interface SamplePlanTerm {
  /** 1 = First Year ... in the order the page lists them. */
  year: number;
  season: "fall" | "spring" | "summer";
  /** The page's own subtotal for the term, null when absent. */
  cu: number | null;
  rows: SamplePlanRow[];
}

export interface SamplePlan {
  /** Path@Penn program code this grid is filed under ("CSCI-BSE-NCON"). */
  code: string;
  /** The catalog's own slug ("computer-science-bse"). */
  slug: string;
  title: string;
  /** "2026-27" when the page says so, else omitted. */
  catalogYear?: string;
  terms: SamplePlanTerm[];
  totalCu: number | null;
}

export type ParsedGrid = Pick<SamplePlan, "terms" | "totalCu">;

const MAX_TERMS = 16;
const MAX_ROWS = 60;
const MAX_CODES_PER_ROW = 12;

const ENTITIES: Record<string, string> = {
  amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " ",
};
function decode(s: string): string {
  return s.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (m, e: string) => {
    if (e[0] === "#") {
      const n = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      return Number.isFinite(n) && n > 0 && n < 0x110000 ? String.fromCodePoint(n) : m;
    }
    return ENTITIES[e.toLowerCase()] ?? m;
  }).replace(/ /g, " ");
}
function text(html: string): string {
  return decode(html.replace(/<[^>]*>/g, " ")).replace(/\s+/g, " ").trim();
}

/** "CIS 1200", "cis1200" and "CIS&#160;1200" are all "CIS 1200". */
export function planCourseCode(raw: string): string | null {
  const m = /([A-Za-z]{2,5})\s*-?\s*(\d{3,4})(?![\d])/.exec(decode(raw).toUpperCase());
  return m ? `${m[1]} ${m[2]}` : null;
}

function cuOf(raw: string): number | null {
  const t = text(raw);
  if (!/^\d*\.?\d+$/.test(t)) return null;
  const n = Number(t);
  return Number.isFinite(n) && n >= 0 && n <= 20 ? n : null;
}

function cellOf(row: string, cls: string): string | null {
  const m = new RegExp(`<td\\b[^>]*class="[^"]*\\b${cls}\\b[^"]*"[^>]*>([\\s\\S]*?)</td>`, "i").exec(row);
  return m ? m[1] : null;
}

/** Reads the first `table.sc_plangrid` in a program page. Null when the page
 *  has none (7 degree pages, every minor) or it holds no term. */
export function parsePlanGrid(html: string): ParsedGrid | null {
  if (typeof html !== "string") return null;
  const table = /<table\b[^>]*sc_plangrid[^>]*>([\s\S]*?)<\/table>/i.exec(html);
  if (!table) return null;
  const terms: SamplePlanTerm[] = [];
  let totalCu: number | null = null;
  let year = 0;
  let current: SamplePlanTerm | null = null;
  const rowRe = /<tr\b([^>]*)>([\s\S]*?)<\/tr>/gi;
  for (let m = rowRe.exec(table[1]); m; m = rowRe.exec(table[1])) {
    const cls = (/class="([^"]*)"/i.exec(m[1])?.[1] ?? "").toLowerCase();
    const body = m[2];
    if (cls.includes("plangridyear")) {
      year += 1;
      current = null;
    } else if (cls.includes("plangridterm")) {
      const head = text(/<th\b[^>]*>([\s\S]*?)<\/th>/i.exec(body)?.[1] ?? "").toLowerCase();
      const season = head.startsWith("fall") ? "fall" : head.startsWith("spring") ? "spring"
        : head.startsWith("summer") ? "summer" : null;
      if (!season || year === 0 || terms.length >= MAX_TERMS) {
        current = null;
        continue;
      }
      current = { year, season, cu: null, rows: [] };
      terms.push(current);
    } else if (cls.includes("plangridsum")) {
      if (current) current.cu = cuOf(cellOf(body, "hourscol") ?? "");
    } else if (cls.includes("plangridtotal")) {
      totalCu = cuOf(cellOf(body, "hourscol") ?? "");
    } else if (current && current.rows.length < MAX_ROWS) {
      const code = cellOf(body, "codecol");
      if (code === null) continue;
      const codes: string[] = [];
      const anchorRe = /<a\b[^>]*>([\s\S]*?)<\/a>/gi;
      for (let a = anchorRe.exec(code); a; a = anchorRe.exec(code)) {
        const c = planCourseCode(text(a[1]));
        if (c && !codes.includes(c) && codes.length < MAX_CODES_PER_ROW) codes.push(c);
      }
      const cu = cuOf(cellOf(body, "hourscol") ?? "");
      if (codes.length > 0) current.rows.push({ codes, cu });
      else {
        const label = text(code).slice(0, 120);
        if (label) current.rows.push({ label, cu });
      }
    }
  }
  return terms.length > 0 ? { terms, totalCu } : null;
}

/** The program page's title ("Computer Science, BSE"), from its h1. */
export function parseProgramTitle(html: string): string | null {
  const m = /<h1\b[^>]*>([\s\S]*?)<\/h1>/i.exec(html);
  const t = m ? text(m[1]) : "";
  return t || null;
}

/** "2026-27" from the page's catalog-year line, when there is one. */
export function parseCatalogYear(html: string): string | undefined {
  const m = /\b(20\d{2})\s*[-–]\s*(\d{2})\b/.exec(text(html.slice(0, 20000)));
  return m ? `${m[1]}-${m[2]}` : undefined;
}

/** Slugs of the degree-program pages on the catalog's program index. Minors
 *  and certificates carry no grid, so they are left out here. */
export function parseProgramIndex(html: string): string[] {
  const out = new Set<string>();
  const re = /href="\/undergraduate\/programs\/([a-z0-9-]+)\/"/gi;
  for (let m = re.exec(html); m; m = re.exec(html)) {
    const slug = m[1].toLowerCase();
    if (/-(minor|certificate)$/.test(slug)) continue;
    out.add(slug);
  }
  return [...out].sort();
}

// ---------------------------------------------------------------------------
// Which Path@Penn program is this page?
// ---------------------------------------------------------------------------

const CREDENTIALS = new Set(["ba", "bs", "bse", "bas", "bsn", "baas", "bfa"]);
const norm = (s: string) => s.toLowerCase().replace(/&/g, " and ").replace(/[^a-z0-9]+/g, " ").replace(/\s+/g, " ").trim();

/** A title as a credential plus a set of words: "Computer Science, BSE",
 *  "Computer Science BSE (Systems)" and "BSE in Computer Science (Systems)" all
 *  keep their words and lose their order and punctuation. `base` is the same
 *  without a parenthetical, which Path@Penn adds for a concentration. */
function titleKey(title: string): { cred: string; words: string; base: string } | null {
  const paren = /\(([^)]*)\)/.exec(title);
  const stripped = title.replace(/\([^)]*\)/g, " ");
  const toks = (s: string) => norm(s).split(" ").filter((w) => w && w !== "in" && w !== "of" && w !== "and" && w !== "track");
  const all = toks(stripped);
  const cred = all.filter((w) => CREDENTIALS.has(w));
  if (cred.length !== 1) return null;
  const base = all.filter((w) => !CREDENTIALS.has(w));
  const extra = paren ? toks(paren[1]) : [];
  return { cred: cred[0], words: [...base, ...extra].sort().join(" "), base: [...base].sort().join(" ") };
}

/** Path@Penn program codes (from programs.json) whose title says the same
 *  program as this catalog title. Exact word-set match first; failing that, a
 *  title with no parenthetical matches every program of the same base name and
 *  credential (the concentrations of one major share one grid on the catalog).
 *  Anything else is NOT mapped: an unmapped page is better than a guess. */
export function mapTitleToCodes(title: string, programs: { code: string; title: string }[]): string[] {
  const t = titleKey(title);
  if (!t) return [];
  const keyed = programs.map((p) => ({ code: p.code, k: titleKey(p.title) })).filter((p) => p.k !== null);
  const exact = keyed.filter((p) => p.k!.cred === t.cred && p.k!.words === t.words).map((p) => p.code);
  if (exact.length > 0) return exact.sort();
  if (/\(/.test(title)) return [];
  return keyed.filter((p) => p.k!.cred === t.cred && p.k!.base === t.base).map((p) => p.code).sort();
}

// ---------------------------------------------------------------------------
// Shape check for the Edge Function
// ---------------------------------------------------------------------------

const isObj = (v: unknown): v is Record<string, unknown> => !!v && typeof v === "object" && !Array.isArray(v);

/** True when `v` is a SamplePlan the planner may read. Strict about shape and
 *  size because the file comes from a public branch the function does not
 *  control; a plan that fails is treated as absent. */
export function validSamplePlan(v: unknown): v is SamplePlan {
  if (!isObj(v) || typeof v.code !== "string" || !Array.isArray(v.terms)) return false;
  if (v.terms.length < 1 || v.terms.length > MAX_TERMS) return false;
  return v.terms.every((t) =>
    isObj(t) && typeof t.year === "number" && t.year >= 1 && t.year <= 8 &&
    (t.season === "fall" || t.season === "spring" || t.season === "summer") &&
    (t.cu === null || typeof t.cu === "number") &&
    Array.isArray(t.rows) && t.rows.length <= MAX_ROWS &&
    t.rows.every((r) =>
      isObj(r) && (r.cu === null || typeof r.cu === "number") &&
      (r.codes === undefined || (Array.isArray(r.codes) && r.codes.length <= MAX_CODES_PER_ROW &&
        r.codes.every((c) => typeof c === "string" && c.length <= 12))) &&
      (r.label === undefined || typeof r.label === "string")
    )
  );
}
