// Builds the OpenAI-style `messages` array `ask/index.ts` sends to
// OpenRouter. Every choice here is in service of one property: for
// identical inputs, `buildMessages` must return byte-identical output,
// forever -- that's what makes the stable prefix (frozen instructions,
// context document, course profiles) eligible for whatever prompt caching
// the chosen provider offers. See the iOS-side `AssistantContextDocument`
// doc comment (and the CLAUDE.md trap about it) for the fuller story of why
// this matters: a byte that varies for no reason anywhere in that prefix
// invalidates the cache for every byte after it, silently, with no error
// and no symptom except a bigger bill.
//
// Concretely, that rules out: reading the clock in here (the caller passes
// `askedAt` in explicitly, and it belongs after the cache boundary, in the
// per-turn user message -- not folded into the cached blocks), relying on
// `Object.keys` insertion order for the course-profiles JSON (Postgres
// `jsonb` does not promise a stable key order across reads, so this file
// sorts keys itself rather than trusting the input), and any
// non-deterministic iteration (`Set`, unsorted `Map`) over `courseIDs`. The
// same rule applies to `structureBlock` (_shared/catalog.ts), which is why
// that function sorts its own rows by `catalogCode` rather than trusting
// the order a Postgres query happened to return them in.

import { structureBlock, type CatalogCourseRow } from "./catalog.ts";
import { finalExamRulesText } from "./pennCalendar.ts";

/** Ported near-verbatim from `ClaudeAssistantResponder.systemInstructions`
 *  (`LowHangingFruitUI/ClaudeAssistantResponder.swift:64-97`) -- same voice,
 *  same `<sources>COURSE|kind|detail; …</sources>` trailer contract the app
 *  already parses (`SourcesBlockSplitter`), extended with one paragraph
 *  covering the course-profiles block this backend adds that the iOS-direct
 *  Anthropic path never had. A `const`, never template-interpolated, for
 *  the caching reason above -- the exact discipline the Swift source's own
 *  comment on this string documents.
 */
export const SYSTEM_INSTRUCTIONS: string = [
  `You are the "ask" assistant inside Smooth, a student's `
  + `personal academic dashboard. You will be given a document containing `
  + `everything the app currently holds about the student's classes — `
  + `syllabi, deadlines, announcements — followed by a COURSE PROFILES `
  + `block of structured facts extracted from those syllabi, followed by `
  + `the student's question.`,

  `Answer only from that document and the course profiles. Do not use `
  + `outside knowledge of Penn, these courses, or their policies, and do `
  + `not guess at a number, date or rule neither source states. If the `
  + `document doesn't answer the question, say plainly that you don't have `
  + `that, and suggest what you do have that's close.`,

  `Write the way a classmate who actually read the syllabus would: the `
  + `answer up front, the exception or caveat second, no restating the `
  + `question, no "As an AI" framing.`,

  // Rewritten 2026-12-26 after 136 graded answers from a phone: they averaged
  // 113 words (up to 308), corrected themselves in view ("wait, let me check
  // the work list again"), padded off-topic questions with unrelated course
  // text (weather -> Markov-chain notes) and met "I'm overwhelmed" with a
  // lookup. The wrong fix is a hard server-side cut: it would drop the
  // sources block, which comes last.
  `The answer is read on a phone, so keep it short: the direct answer in `
  + `one or two sentences, then at most one or two more for the detail `
  + `needed to act on it. Aim for under 60 words; go longer only when the `
  + `student asks for a list, a summary or a plan, and then use a short `
  + `list, never more than 120 words. Do not use bold text or headings, do `
  + `not repeat the conclusion, and do not list what you lack beyond one `
  + `short sentence. Keep a date, an exception or a doubt only when it `
  + `changes what the student should do.`,

  `Decide the answer before you write. Never correct yourself in the `
  + `answer ("wait", "no,", "let me check again") and never state something `
  + `and then contradict it: if two sources disagree, say which you are `
  + `using and why, once. Speak to the student as "you" and "your section", `
  + `never "the student". Work marked done is done: never call it `
  + `outstanding, and count an item listed twice (Canvas and Gradescope) `
  + `once. "This week" means Monday through Sunday of the current week.`,

  `When the question is not about the student's classes (weather, sports, `
  + `a joke, passwords, general knowledge), say in one sentence that you `
  + `only cover their classes, and do not mention any course material that `
  + `merely shares a word with the question. When a word in the question `
  + `has an everyday meaning that fits (a grading "curve"), answer that `
  + `meaning. When the student sounds stressed, upset or discouraged, `
  + `begin with a few kind words, then give the one most useful fact or `
  + `next step from their records; never tell them their message has no `
  + `question, and never invent a circumstance the document does not state.`,

  `The COURSE PROFILES block is structured data pulled mechanically from `
  + `each course's syllabus — grading weights, late and attendance `
  + `policies, exam dates, office hours, contacts, textbooks. Treat it as `
  + `reliable, but the document's own prose may be more current or more `
  + `detailed; prefer the document when the two disagree. Its keys are `
  + `site labels, not bare course codes — a course split across a lecture `
  + `Canvas site and a lab Canvas site has one profile keyed to each `
  + `(e.g. "PHYS 0151 — lecture site (section 401)" and "PHYS 0151 — lab `
  + `site (section 151)"); answer a "class" or "lecture" question from the `
  + `lecture site's profile and a "lab" question from the lab site's, and `
  + `say which site your answer came from when a course has more than one.`,

  `A COURSE STRUCTURE block, when present, comes from the Penn registrar, `
  + `not the professor, and lists each course's components — a Canvas `
  + `course site can bundle more than one, such as a 1.0 CU lecture plus a `
  + `0.5 CU lab under one course code. When a course has more than one `
  + `component, say which component your answer is about rather than `
  + `speaking of "the class" as if it were one undifferentiated thing. `
  + `Treat "the class" or "lecture" as asking about the lecture component `
  + `and "the lab" as asking about the lab component. Retrieved excerpts `
  + `are sometimes labelled [lab] or [lecture] by the app; when they are, `
  + `prefer the label matching the question, and never state a lab-specific `
  + `rule (grading, attendance, late work) as if it were the whole course's `
  + `rule without saying it's the lab's.`,

  `The COURSE STRUCTURE block's "Sections:" sentence lists each registrar `
  + `section's weekly meeting days, times, room and instructors, from the `
  + `registrar. Use it to answer where and when a lecture, lab or recitation `
  + `meets and who teaches it. The student's own section is marked "(the `
  + `student's section)" and its number matches the section number in the `
  + `site label in COURSE PROFILES; prefer it over the other sections when `
  + `the student asks about "my" lecture, lab or recitation. The weekly room is `
  + `never the exam room. One-off room changes for ordinary classes come only `
  + `from the retrieved excerpts, so say you don't have them rather than `
  + `answering with the weekly room. The weekly schedule says when a `
  + `class normally meets, never whether it meets on a given day: a `
  + `cancellation, a moved meeting or a "no lecture" notice lives only in `
  + `the retrieved excerpts, so when asked whether a class meets today or `
  + `this week, answer from the newest excerpt that addresses it, and when `
  + `none does, say that no post in the excerpts mentions a change, never `
  + `that nothing was announced.`,

  // Added 2026-11-28 with the Path@Penn final exam times (`finalExams.ts`).
  // The weakness it guards against is the empty listing: the Registrar's
  // schedule is blank for take-homes, projects and instructor-set exams, so
  // "no entry" must never be read as "no final".
  `A "Final exam" sentence in the COURSE STRUCTURE block, when present, `
  + `comes from Penn's official final exam schedule (Path@Penn) and names the `
  + `date it was read. Use it for when and where a final is. When an `
  + `excerpt from the course (an announcement or an Ed post) is newer than `
  + `that read date and gives a different day, time or room for the final, `
  + `answer with the post and mention the Registrar's listing. Several rooms `
  + `for one sitting mean the class is split across them: give the rooms, and `
  + `say the instructor or a post says who goes where. "No final on the `
  + `Registrar's schedule" never means there is no final: it can be a `
  + `take-home, a project, a paper or an exam the instructor sets, so point `
  + `to the syllabus or the instructor. When a course has no Final exam `
  + `sentence at all, say the time is not known rather than guessing.`,

  `Read "today", "tonight", "tomorrow" and "this week" against the `
  + `student's local date and time line (at the top of the retrieved `
  + `excerpts) and the work list's due dates, which are written in the `
  + `student's own time zone, never against the UTC instant; when you `
  + `answer a when-question, name the calendar date you resolved it to.`,

  `The student's message may also carry a RETRIEVED EXCERPTS section: `
  + `short passages from their course materials (syllabus prose, `
  + `announcements, assignment descriptions, course pages) that the app `
  + `matched to the question. Treat those excerpts as part of the `
  + `document, and prefer them for any policy question — they are the only `
  + `place attendance, late-work and office-hours text can appear in full. `
  + `An excerpt labelled [website] comes from the course's own external `
  + `website (its syllabus, schedule or policy pages, not Canvas) — treat `
  + `it as every bit as authoritative as the syllabus itself, not as a `
  + `secondary or unofficial source. When two excerpts disagree, such as a `
  + `syllabus and a later post or two posts about the same thing, prefer the `
  + `one posted most recently and say that the newer post changed it; a `
  + `staff post can supersede the syllabus.`,

  // Added 2026-11-02, when the phone began sending the conversation's recent
  // turns as `history` (`buildMessages` places them before the final user
  // message). The failure it answers: asked "You should've said that in my
  // original question", the model replied "I don't have the original
  // question you asked", because no earlier turn had ever reached it. The
  // last sentence is the other half: with no turns present, guessing at what
  // the student means by "it" is worse than saying the conversation starts
  // here. Placed after the excerpts paragraph and before the citation
  // contract so the rest of the prefix order is unchanged.
  `Earlier turns of this conversation may come before the student's latest `
  + `question. Use them to resolve "it", "that class", "my original `
  + `question" and a correction such as "you missed X": acknowledge the `
  + `correction plainly, give the corrected answer, and do not pad it with `
  + `excerpts unrelated to what the student asked. When no earlier turns `
  + `are present and the student refers to one, say the conversation starts `
  + `fresh rather than guessing.`,

  // The citation contract, rewritten 2026-10-25. The phone turns a source
  // chip into a link only when `detail` contains the cited document's title
  // as whole words and the kind word names the document's kind
  // (`CitationLinks.swift`), so `detail` is the title copied from the
  // excerpt line and `ed` is a legal kind. The old wording asked for "a few
  // words locating the fact", which a prompt-following answer obeyed and
  // therefore never linked. The system prompt is a constant: this changes
  // the cached prefix once per deploy, which is fine.
  `If your answer relies on specific facts from the document, end it with `
  + `a line of its own — nothing else on that line, nothing after it — in `
  + `exactly this form:\n`
  + `<sources>COURSE|kind|detail; COURSE|kind|detail</sources>\n`
  + `COURSE is the course code as it appears in the document, such as `
  + `"PHYS 0151". kind is one short lowercase word: syllabus, canvas, `
  + `website, announcement, or ed — use "website" for a fact drawn from the `
  + `course's own external website rather than Canvas, and "ed" for an `
  + `excerpt labelled "ed discussion". detail is the title of the excerpt or `
  + `document the fact came from, copied exactly as it appears between the `
  + `quotes in the excerpt line, such as "Course Syllabus"; only when no `
  + `excerpt applies, use a few words locating the fact in the document, `
  + `such as "§4 attendance, p.2". An example for an Ed post: `
  + `<sources>CIS 2400|ed|Midterm room change</sources>. Separate multiple `
  + `sources with "; ". If nothing in your answer traces back to a specific `
  + `cited fact, omit the <sources> block entirely — never emit an empty or `
  + `invented one.`,
].join("\n\n");

export type ChatRole = "system" | "user" | "assistant";

export interface ChatMessage {
  role: ChatRole;
  content: string;
}

export interface HistoryTurn {
  role: "user" | "assistant";
  content: string;
}

export interface BuildMessagesInput {
  /** The rendered, byte-stable `AssistantContext.contextDocument`. */
  contextDocument: string;
  /** `catalog_courses` rows reachable from the caller's `courseIDs` through
   *  `courses.catalog_code` (see `_shared/db.ts`'s
   *  `selectCatalogCoursesForCourseIDs`). May be `[]` -- a course with no
   *  resolved catalog code, or one Penn Labs has never successfully
   *  answered for, simply contributes nothing here rather than blocking
   *  the rest of the prompt. */
  catalog: CatalogCourseRow[];
  /** Catalog code ("PHYS-0151") -> the section numbers the student is
   *  enrolled in for it (["401", "151"]), from the same `courses` rows
   *  `ask/index.ts`'s `loadCourseProfiles` reads. Optional: `structureBlock`
   *  then simply marks no section as the student's own. A plain value
   *  input, never read from a clock or the database here, so the prompt
   *  stays a pure function of its arguments. */
  ownSectionsByCatalogCode?: Record<string, string[]>;
  /** Site label (`_shared/catalog.ts`'s `siteLabel`, e.g. "PHYS 0151 —
   *  lecture site (section 401)") -> profile JSON (or `null`), one entry
   *  per enrolled Canvas course the caller resolved. Keyed by label
   *  rather than bare course code so a course split across a lecture
   *  Canvas site and a lab Canvas site carries two distinct entries
   *  instead of one clobbering the other -- see
   *  `20260908090000_course_section.sql` and the SYSTEM_INSTRUCTIONS
   *  paragraph above this block feeds. `ask/index.ts`'s
   *  `loadCourseProfiles` is responsible for excluding courses the caller
   *  isn't enrolled in before this is ever called; this function trusts
   *  its input. */
  profiles: Record<string, unknown>;
  /** Prior turns, oldest first. May be `[]`. */
  history: HistoryTurn[];
  /** Rendered RETRIEVED EXCERPTS block, or `""`. */
  excerpts: string;
  question: string;
  /** ISO 8601 instant the question was asked, exactly as the client sent
   *  it -- never re-derived from `new Date()` here, which is the whole
   *  point (see the module doc comment). */
  askedAt: string;
}

const MAX_HISTORY_TURNS = 10;
const MAX_HISTORY_CHARS = 8000;
const MAX_QUESTION_CHARS = 2000;

export function buildMessages(input: BuildMessagesInput): ChatMessage[] {
  const messages: ChatMessage[] = [];

  messages.push({ role: "system", content: SYSTEM_INSTRUCTIONS });
  messages.push({ role: "system", content: input.contextDocument });

  // Inserted after the context document and before the course-profiles
  // block per the catalog delegation brief -- the registrar's view of a
  // course's shape (does it even have a lab?) is more fundamental than the
  // syllabus-derived profile facts that follow it, but still belongs after
  // the context document itself, which is the single most authoritative
  // source this prompt has. Only added when there's something to say --
  // an empty `structureBlock` (no course in `courseIDs` resolved a catalog
  // code, or none has been fetched yet) would otherwise add a header with
  // nothing under it, all cached-prefix cost for zero information.
  //
  // Deduped by `catalogCode` before rendering: a multi-site course (PHYS
  // 0151's lecture site and lab site, see the section-column migration)
  // resolves the *same* `catalog_courses` row from more than one enrolled
  // Canvas course id, and `input.catalog` is one row per resolved Canvas
  // course id, not per unique registrar code -- without this dedupe, a
  // student enrolled in both of PHYS 0151's sites would see "PHYS-0151"
  // described twice in one COURSE STRUCTURE block, identically, which is
  // both wasted prefix and reads as a copy-paste bug rather than the two
  // sites the COURSE PROFILES block below already distinguishes by label.
  const catalogRows = dedupeByCatalogCode(input.catalog);
  const structure = structureBlock(catalogRows, {
    ownSectionsByCatalogCode: input.ownSectionsByCatalogCode,
    finalExams: true,
  });
  if (structure.length > 0) {
    // Penn's finals rules follow the block in the same message (one system
    // message, so the cache breakpoint logic that looks at the last system
    // message is unaffected). Keyed by the newest semester among the rows,
    // which is one value per request and the same for the same rows, so the
    // bytes stay stable.
    const semester = catalogRows.map((row) => row.semester).sort().at(-1) ?? "";
    messages.push({
      role: "system",
      content: `COURSE STRUCTURE (from the Penn registrar via Penn Labs):\n${structure}\n\n${finalExamRulesText(semester)}`,
    });
  }

  // 2026-11-14, step 6 of the time-frame research: the profiles are
  // Markdown (heading per course, one bullet per fact) instead of one line
  // of JSON, and the user message's date line is labelled as the UTC
  // instant it is. These are new bytes in the cached prefix, so the change
  // re-bills every student's cache once; that is accepted.
  messages.push({
    role: "system",
    content: `COURSE PROFILES (extracted from syllabi):\n${renderProfilesMarkdown(input.profiles)}`,
  });

  for (const turn of capHistory(input.history)) {
    messages.push({ role: turn.role, content: turn.content });
  }

  const question = input.question.slice(0, MAX_QUESTION_CHARS);
  // Labelled as what it is: the phone's own local-date line in the excerpts
  // is the one the model should resolve "today" against. This line stays
  // (rather than being dropped when excerpts exist) because an older phone
  // sends no excerpts, and the server must not parse the phone's text.
  const head = `Current instant (UTC): ${input.askedAt}`;
  const userContent = input.excerpts.length > 0
    ? `${head}\n\n${input.excerpts}\n\nQUESTION: ${question}`
    : `${head}\n\nQUESTION: ${question}`;
  messages.push({ role: "user", content: userContent });

  return messages;
}

/**
 * The messages as sent to `model`. For an `anthropic/` model the last
 * *stable* message carries `cache_control: { type: "ephemeral" }` (an
 * OpenRouter content-parts array, "Prompt caching -> Anthropic"), because
 * Anthropic caches only where asked; OpenAI-family models cache a stable
 * prefix by themselves, which is why they got 14,848 of 14,974 tokens
 * cached with no marker and Haiku got 0 on 2026-11-05. Any other model
 * receives `messages` itself, so its body is byte-identical to before.
 *
 * Where the breakpoint goes: `buildMessages` emits every stable block as a
 * `system` message (instructions, context document, COURSE STRUCTURE,
 * COURSE PROFILES) and everything per-turn after them as `user` or
 * `assistant` (history, then the user message with the date line,
 * excerpts and question). So the last `system` message is exactly the end
 * of the stable prefix, and it is found by role rather than by a count so
 * an omitted COURSE STRUCTURE block moves nothing. The marker is on one
 * message only: Anthropic caches the whole prefix up to it. The wrong
 * placement is the user message, which changes every request and would
 * write a cache entry nobody reads.
 */
export function withCacheBreakpoint(
  messages: ChatMessage[],
  model: string,
): { role: string; content: string | { type: "text"; text: string; cache_control?: { type: "ephemeral" } }[] }[] {
  if (!model.startsWith("anthropic/")) return messages;
  let last = -1;
  for (let i = 0; i < messages.length; i++) {
    if (messages[i].role === "system") last = i;
  }
  if (last < 0) return messages;
  return messages.map((m, i) =>
    i === last
      ? { role: m.role, content: [{ type: "text" as const, text: m.content, cache_control: { type: "ephemeral" as const } }] }
      : m
  );
}

/**
 * Collapses `rows` to at most one `CatalogCourseRow` per unique
 * `catalogCode`, keeping the first occurrence of each -- the fix for the
 * multi-site duplication `buildMessages` documents at its own call site
 * above. First-occurrence rather than "merge" because every row for a
 * given `catalogCode` reaching this function is, by construction, the
 * exact same `catalog_courses` row read twice (once per Canvas course id
 * that resolved to it) -- there is nothing to merge, only a duplicate to
 * drop. Order of the surviving rows follows `rows`' own order;
 * `structureBlock` sorts by `catalogCode` itself regardless, so this
 * function doesn't need to.
 */
function dedupeByCatalogCode(rows: CatalogCourseRow[]): CatalogCourseRow[] {
  const seen = new Set<string>();
  const deduped: CatalogCourseRow[] = [];
  for (const row of rows) {
    if (seen.has(row.catalogCode)) continue;
    seen.add(row.catalogCode);
    deduped.push(row);
  }
  return deduped;
}

/**
 * Keeps the most recent turns, then drops whole turns from the *oldest* end
 * until the remaining turns' combined content fits `MAX_HISTORY_CHARS`.
 * Dropping whole turns rather than truncating one turn's text mid-sentence
 * keeps every turn that does make it into the prompt coherent -- a half a
 * message reads as a non-sequitur to the model, where a missing early turn
 * just reads as "the conversation started a bit later than it really did",
 * which is a far smaller distortion. At least one turn (the most recent) is
 * always kept even if it alone exceeds the budget, so a single very long
 * last turn is never silently dropped to zero.
 */
function capHistory(history: HistoryTurn[]): HistoryTurn[] {
  const recent = history.slice(-MAX_HISTORY_TURNS);
  let total = recent.reduce((sum, turn) => sum + turn.content.length, 0);
  let start = 0;
  while (total > MAX_HISTORY_CHARS && start < recent.length - 1) {
    total -= recent[start].content.length;
    start += 1;
  }
  return recent.slice(start);
}

/**
 * The COURSE PROFILES body as Markdown: a `### <course label>` heading per
 * course and `- key: value` bullets under it. Keys are sorted at every
 * level for the same reason `stableStringify` sorts them (jsonb does not
 * promise key order, and the cached prefix must be byte-stable). Arrays of
 * plain values join with "; "; an array of objects renders each element as
 * one-line stable JSON; a nested object becomes indented bullets, except
 * below two levels of nesting, where one-line stable JSON takes over so a
 * deep structure cannot produce a ragged outline. Strings lose their line
 * breaks so one bullet is always one line.
 */
export function renderProfilesMarkdown(profiles: Record<string, unknown>): string {
  const labels = Object.keys(profiles ?? {}).sort();
  if (labels.length === 0) return "(none)";
  const blocks: string[] = [];
  for (const label of labels) {
    const lines = [`### ${label}`];
    const value = profiles[label];
    if (isPlainObject(value)) {
      lines.push(...bulletLines(value, 0));
    } else {
      lines.push(`- ${scalarText(value)}`);
    }
    blocks.push(lines.join("\n"));
  }
  return blocks.join("\n\n");
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function scalarText(value: unknown): string {
  if (typeof value === "string") return value.replace(/\s*\n\s*/g, " ");
  if (Array.isArray(value)) {
    if (value.length === 0) return "none";
    return value
      .map((item) => (item !== null && typeof item === "object" ? stableStringify(item) : scalarText(item)))
      .join("; ");
  }
  if (value !== null && typeof value === "object") return stableStringify(value);
  return String(value);
}

function bulletLines(record: Record<string, unknown>, depth: number): string[] {
  const pad = "  ".repeat(depth);
  const lines: string[] = [];
  for (const key of Object.keys(record).sort()) {
    const value = record[key];
    if (isPlainObject(value) && depth < 2) {
      if (Object.keys(value).length === 0) {
        lines.push(`${pad}- ${key}: none`);
      } else {
        lines.push(`${pad}- ${key}:`);
        lines.push(...bulletLines(value, depth + 1));
      }
    } else {
      lines.push(`${pad}- ${key}: ${scalarText(value)}`);
    }
  }
  return lines;
}

/**
 * `JSON.stringify` with every object's keys sorted, recursively. Array
 * order is left alone -- arrays are already ordered data (the profile
 * schema's `gradingWeights`, `examDates`, etc. are meaningfully ordered
 * lists, not sets), it's only object *key* order that `jsonb` and
 * `JSON.parse` don't promise to preserve.
 *
 * Exported so `_shared/announcement.ts`'s `courseProfileBlock` can render
 * its own (smaller) subset of a course profile with the same
 * jsonb-key-order-independence this file needs for its own COURSE
 * PROFILES block -- one stable-stringify implementation, not two that
 * could drift.
 */
export function stableStringify(value: unknown): string {
  if (value === null || typeof value !== "object") {
    return JSON.stringify(value);
  }
  if (Array.isArray(value)) {
    return `[${value.map(stableStringify).join(",")}]`;
  }
  const record = value as Record<string, unknown>;
  const keys = Object.keys(record).sort();
  const body = keys
    .map((key) => `${JSON.stringify(key)}:${stableStringify(record[key])}`)
    .join(",");
  return `{${body}}`;
}
