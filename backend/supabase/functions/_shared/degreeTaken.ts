// What the student has already taken, enforced on the server in every path of
// `degree-advisor`, and the two pure answer rules that ride with it.
//
// Why the server does this and not only the prompt: the model reads a text
// DOCUMENT and, asked for "classes to take", sometimes names a course the
// audit shows as done (or one Penn renumbered: "CIS 120" became "CIS 1200").
// The phone checks again, but a recommendation in prose has no phone-side
// check at all, so the sentence is scrubbed here.
//
// The wrong fix is a longer instruction in the prompt: the model obeys it
// most of the time, and "most" is what students reported.

import type { DegreeAdvisorStructured } from "./degreeAdvisor.ts";
import { degreesFromAudits } from "./degreePlanner/requirements.ts";

const CODE = /^([A-Z&]{2,5})[\s-]*(\d{3,4})([A-Z]?)$/;

/** "cis-1200", "CIS1200", "CIS 1200A" -> "CIS 1200"; anything else is just
 *  trimmed, collapsed and upper-cased. The suffix letter is dropped because a
 *  lettered section ("1200A") is the same course for "taken". */
export function normalizeTakenCode(raw: string): string {
  const t = String(raw).trim().replace(/\s+/g, " ").toUpperCase();
  const m = CODE.exec(t);
  return m ? `${m[1]} ${m[2]}` : t;
}

export interface TakenMatcher {
  /** True when `code` is a course the student already has, however it is
   *  written (legacy three-digit numbers and letter suffixes included). */
  isTaken(code: string): boolean;
  /** The normalized codes the student has, sorted, without the legacy
   *  variants. */
  codes: string[];
  /** Every key `isTaken` answers true for: `codes` plus, for a three-digit
   *  number, the four-digit number Penn's 2022 renumbering usually made of it
   *  (`${subject} ${number}0`). */
  keys: string[];
}

export function buildTakenSet(codes: Iterable<string>): TakenMatcher {
  const base = new Set<string>();
  const keys = new Set<string>();
  for (const raw of codes) {
    if (typeof raw !== "string") continue;
    const code = normalizeTakenCode(raw);
    if (!code) continue;
    base.add(code);
    keys.add(code);
    const m = /^([A-Z&]{2,5}) (\d{3})$/.exec(code);
    if (m) keys.add(`${m[1]} ${m[2]}0`);
  }
  const isTaken = (code: string): boolean => {
    if (typeof code !== "string") return false;
    const c = normalizeTakenCode(code);
    if (keys.has(c)) return true;
    const m = /^([A-Z&]{2,5}) (\d{3})$/.exec(c);
    return m ? keys.has(`${m[1]} ${m[2]}0`) : false;
  };
  return { isTaken, codes: [...base].sort(), keys: [...keys].sort() };
}

/** Everything the phone's structured request says the student has: each course
 *  applied anywhere in any audit (rules, blocks and the audit's own course
 *  list, collected by `degreesFromAudits`) plus every code in every term of
 *  the history (registered terms included: a registered course is not one to
 *  recommend either). Never throws. */
export function takenFromStructured(structured: DegreeAdvisorStructured | undefined): TakenMatcher {
  if (!structured) return buildTakenSet([]);
  const all: string[] = [];
  try {
    all.push(...degreesFromAudits(structured.audits).taken);
  } catch { /* an unreadable audit contributes nothing */ }
  for (const codes of Object.values(structured.history ?? {})) {
    if (Array.isArray(codes)) for (const c of codes) all.push(c);
  }
  return buildTakenSet(all);
}

// ---------------------------------------------------------------------------
// Sentences
// ---------------------------------------------------------------------------

const ABBREVIATIONS = new Set([
  "e.g", "i.e", "etc", "vs", "dr", "mr", "mrs", "ms", "prof", "approx", "cf",
]);

/** Splits plain text into sentences. A terminator ends a sentence only when
 *  whitespace follows, the word before it is not a known abbreviation, and the
 *  next character does not start in lower case. So "5.5 cu" (no whitespace),
 *  "CIS 1200" (no terminator) and "e.g. a minor" never split. */
export function splitSentences(text: string): string[] {
  const t = text.replace(/\s+/g, " ").trim();
  if (!t) return [];
  const out: string[] = [];
  let start = 0;
  for (let i = 0; i < t.length; i++) {
    const ch = t[i];
    if (ch !== "." && ch !== "!" && ch !== "?") continue;
    let end = i;
    // Closing quotes and brackets belong to the sentence they close.
    while (end + 1 < t.length && /["')\]]/.test(t[end + 1])) end++;
    if (end + 1 < t.length && t[end + 1] !== " ") continue;
    if (end + 1 < t.length) {
      const next = t[end + 2];
      if (next !== undefined && /[a-z]/.test(next)) continue;
    }
    if (ch === ".") {
      const before = t.slice(start, i).split(" ").pop()!.toLowerCase();
      if (ABBREVIATIONS.has(before)) continue;
      // A dotted abbreviation ("u.s", "a.m") is not an end either.
      if (/^[a-z](?:\.[a-z])+$/.test(before)) continue;
    }
    out.push(t.slice(start, end + 1).trim());
    start = end + 1;
    i = end;
  }
  const rest = t.slice(start).trim();
  if (rest) out.push(rest);
  return out;
}

export const MAX_ANSWER_SENTENCES = 2;
export const MAX_ANSWER_WORDS = 45;

/** Keeps the first two sentences and at most 45 words: at a sentence end where
 *  possible, else at a word boundary (never mid-word, no ellipsis). The owner's
 *  rule is that every chat answer is one or two sentences, and a prompt alone
 *  does not hold a model to it. Never applied to an email. */
export function clampAnswer(text: string): string {
  let sentences = splitSentences(text);
  if (sentences.length === 0) return "";
  // A short answer written as several small sentences ("Spring: A, B. Summer:
  // C. Fall: D.") is a list, and cutting it at two dropped real content on a
  // phone (2026-12-13: the planned courses, a semester). Under the word cap
  // the extra sentences are joined onto the second with semicolons.
  const wordCount = (s: string) => s.split(" ").filter((w) => w.length > 0).length;
  const labelled = (x: string) => /^[A-Za-z][A-Za-z0-9 ]{1,24}: /.test(x);
  if (
    sentences.length > MAX_ANSWER_SENTENCES && wordCount(sentences.join(" ")) <= MAX_ANSWER_WORDS &&
    sentences.slice(MAX_ANSWER_SENTENCES - 1).every(labelled)
  ) {
    const head = sentences.slice(0, MAX_ANSWER_SENTENCES - 1);
    const tail = sentences.slice(MAX_ANSWER_SENTENCES - 1)
      .map((x, i, all) => (i < all.length - 1 ? x.replace(/[.!?]+["')\]]*$/, "") : x)).join("; ");
    sentences = [...head, tail];
  }
  sentences = sentences.slice(0, MAX_ANSWER_SENTENCES);
  const words = (s: string) => s.split(" ").filter((w) => w.length > 0).length;
  const joined = sentences.join(" ");
  if (words(joined) <= MAX_ANSWER_WORDS) return joined;
  if (words(sentences[0]) <= MAX_ANSWER_WORDS) return sentences[0];
  const cut = sentences[0].split(" ").filter((w) => w.length > 0).slice(0, MAX_ANSWER_WORDS).join(" ");
  const trimmed = cut.replace(/[\s,;:\-–—(]+$/, "");
  return /[.!?]["')\]]*$/.test(trimmed) ? trimmed : `${trimmed}.`;
}

// ---------------------------------------------------------------------------
// The prose scrub
// ---------------------------------------------------------------------------

const COURSE_IN_TEXT = /\b([A-Z]{2,5})[ -]?(\d{3,4})[A-Z]?\b/g;
const HISTORY_WORDS = /\b(took|taken|already|completed|registered|counts|counted|have)\b/i;

/** Words that make a sentence a recommendation. A sentence that only NAMES a
 *  taken course is the truth ("yes, you took CIS 1210", "this term you are in
 *  CIS 2400"); the first version of this scrub removed those too, and on a
 *  phone (2026-12-13) "have I taken CIS 1210" and "what classes am I taking
 *  right now" both came back as the empty-answer fallback. */
const RECOMMEND_WORDS =
  /\b(take|try|add|added|adding|recommend|recommended|suggest|suggested|consider|enroll|enrol|sign up|pick|choose|should|could)\b/i;

/** Removes every sentence that RECOMMENDS a course the student has taken: it
 *  names one, uses a recommending word, and is not plainly about their history
 *  ("you have already taken", "counts toward"). An answer left empty becomes a
 *  short neutral line. */
export function stripTakenRecommendations(
  answer: string,
  isTaken: (code: string) => boolean,
  hasActions = false,
): string {
  const sentences = splitSentences(answer);
  const kept = sentences.filter((s) => {
    let names = false;
    for (const m of s.matchAll(COURSE_IN_TEXT)) {
      if (isTaken(`${m[1]} ${m[2]}`)) { names = true; break; }
    }
    return !names || !RECOMMEND_WORDS.test(s) || HISTORY_WORDS.test(s);
  });
  if (kept.length === sentences.length) return answer;
  if (kept.length === 0) return hasActions ? "Done." : "I couldn't find a class you haven't taken for that.";
  return kept.join(" ");
}

/** The one shaping every answer to the phone goes through: scrub, then clamp.
 *  `isTaken` absent (an old phone sends no audits) only clamps. */
export function shapeAnswer(
  answer: string,
  opts: { isTaken?: (code: string) => boolean; hasActions?: boolean } = {},
): string {
  // A model sometimes leaves a stray markup tag in the text ("…these.</answer>"
  // reached a phone on 2026-12-13); no answer ever needs one.
  answer = answer.replace(/<\/?[a-zA-Z][a-zA-Z0-9_-]{0,24}>/g, " ").replace(/[ \t]{2,}/g, " ").trim();
  // ...or a stray closing brace or bracket from the JSON around it ("Stat I.}").
  answer = answer.replace(/["\s]*[}\]]+["\s}\]]*$/, "").trim();
  const scrubbed = opts.isTaken ? stripTakenRecommendations(answer, opts.isTaken, opts.hasActions === true) : answer;
  const clamped = clampAnswer(scrubbed);
  return clamped.length > 0 ? clamped : scrubbed.trim();
}
