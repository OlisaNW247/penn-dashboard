import { strict as assert } from "node:assert";
import { buildMessages, SYSTEM_INSTRUCTIONS } from "../supabase/functions/_shared/prompt.ts";
import type { CatalogCourseRow } from "../supabase/functions/_shared/catalog.ts";

const BASE_INPUT = {
  contextDocument: "PHYS 0151 syllabus text here.",
  catalog: [] as CatalogCourseRow[],
  profiles: { "phys-151": { latePolicy: "24 hour grace" } },
  history: [] as { role: "user" | "assistant"; content: string }[],
  excerpts: "",
  question: "When is the midterm?",
  askedAt: "2026-09-07T12:00:00.000Z",
};

const PHYS_CATALOG_ROW: CatalogCourseRow = {
  catalogCode: "PHYS-0151",
  semester: "2026C",
  title: "Principles II",
  description: "Electric and magnetic fields.",
  credits: 1.5,
  prerequisites: "",
  crosslistings: [],
  gradeModes: [],
  attributes: [],
  components: [
    { activity: "LEC", label: "Lecture", sectionCount: 2, credits: 1.5, sectionIDs: ["a", "b"], meetings: [], instructorsBySection: {} },
    { activity: "LAB", label: "Lab", sectionCount: 3, credits: null, sectionIDs: ["c", "d", "e"], meetings: [], instructorsBySection: {} },
  ],
  source: "penn-labs",
  fetchedAt: "2026-09-07T00:00:00Z",
};

Deno.test("buildMessages orders: instructions, context document, profiles, history, user turn (no catalog)", () => {
  const history = [
    { role: "user" as const, content: "hi" },
    { role: "assistant" as const, content: "hello" },
  ];
  const messages = buildMessages({ ...BASE_INPUT, history });

  assert.equal(messages[0].role, "system");
  assert.equal(messages[0].content, SYSTEM_INSTRUCTIONS);

  assert.equal(messages[1].role, "system");
  assert.equal(messages[1].content, BASE_INPUT.contextDocument);

  assert.equal(messages[2].role, "system");
  assert.ok(messages[2].content.startsWith("COURSE PROFILES (extracted from syllabi):\n"));

  assert.equal(messages[3].role, "user");
  assert.equal(messages[3].content, "hi");
  assert.equal(messages[4].role, "assistant");
  assert.equal(messages[4].content, "hello");

  const last = messages[messages.length - 1];
  assert.equal(last.role, "user");
  assert.ok(last.content.startsWith("Current instant (UTC): 2026-09-07T12:00:00.000Z"));
  assert.ok(last.content.includes("QUESTION: When is the midterm?"));
});

Deno.test("buildMessages omits the COURSE STRUCTURE block when catalog is empty", () => {
  const messages = buildMessages(BASE_INPUT);
  assert.equal(messages.length, 4); // instructions, context, profiles, user turn
  assert.ok(!messages.some((m) => m.content.startsWith("COURSE STRUCTURE")));
});

Deno.test("buildMessages inserts COURSE STRUCTURE after the context document and before COURSE PROFILES", () => {
  const messages = buildMessages({ ...BASE_INPUT, catalog: [PHYS_CATALOG_ROW] });

  assert.equal(messages[0].content, SYSTEM_INSTRUCTIONS);
  assert.equal(messages[1].content, BASE_INPUT.contextDocument);

  assert.equal(messages[2].role, "system");
  assert.ok(messages[2].content.startsWith("COURSE STRUCTURE (from the Penn registrar via Penn Labs):\n"));
  assert.ok(messages[2].content.includes("PHYS-0151"));
  assert.ok(messages[2].content.includes("Lecture (2 sections)"));

  assert.equal(messages[3].role, "system");
  assert.ok(messages[3].content.startsWith("COURSE PROFILES (extracted from syllabi):\n"));
});

Deno.test("buildMessages's COURSE STRUCTURE block is byte-stable for identical input, called twice", () => {
  const input = { ...BASE_INPUT, catalog: [PHYS_CATALOG_ROW] };
  const first = buildMessages(input)[2].content;
  const second = buildMessages(input)[2].content;
  assert.equal(first, second);
});

Deno.test("buildMessages omits the excerpts block from the user turn when excerpts is empty", () => {
  const messages = buildMessages({ ...BASE_INPUT, excerpts: "" });
  const last = messages[messages.length - 1];
  assert.equal(
    last.content,
    "Current instant (UTC): 2026-09-07T12:00:00.000Z\n\nQUESTION: When is the midterm?",
  );
});

Deno.test("buildMessages includes the excerpts block ahead of QUESTION: when non-empty", () => {
  const excerpts = "RETRIEVED EXCERPTS (from the student's synced course materials):\n[1] PHYS 0151 · syllabus · \"Grading\": ...";
  const messages = buildMessages({ ...BASE_INPUT, excerpts });
  const last = messages[messages.length - 1];
  assert.equal(
    last.content,
    `Current instant (UTC): 2026-09-07T12:00:00.000Z\n\n${excerpts}\n\nQUESTION: When is the midterm?`,
  );
});

Deno.test("buildMessages is byte-stable for identical input, called twice", () => {
  const first = JSON.stringify(buildMessages(BASE_INPUT));
  const second = JSON.stringify(buildMessages(BASE_INPUT));
  assert.equal(first, second);
});

Deno.test("buildMessages sorts course-profile object keys regardless of input order", () => {
  const profilesA = { b: { z: 1, a: 2 }, a: { latePolicy: "x" } };
  const profilesB = { a: { latePolicy: "x" }, b: { a: 2, z: 1 } };
  const messagesA = buildMessages({ ...BASE_INPUT, profiles: profilesA });
  const messagesB = buildMessages({ ...BASE_INPUT, profiles: profilesB });
  assert.equal(messagesA[2].content, messagesB[2].content);
});

Deno.test("buildMessages caps the question at 2000 characters", () => {
  const longQuestion = "q".repeat(3000);
  const messages = buildMessages({ ...BASE_INPUT, question: longQuestion });
  const last = messages[messages.length - 1];
  const questionPart = last.content.slice(last.content.indexOf("QUESTION: ") + "QUESTION: ".length);
  assert.equal(questionPart.length, 2000);
});

Deno.test("buildMessages caps history to the last 10 turns", () => {
  const history = Array.from({ length: 15 }, (_, i) => ({
    role: (i % 2 === 0 ? "user" : "assistant") as "user" | "assistant",
    content: `turn-${i}`,
  }));
  const messages = buildMessages({ ...BASE_INPUT, history });
  // messages[0..2] are the three system blocks, the last message is the
  // user turn -- everything between is history.
  const historyMessages = messages.slice(3, messages.length - 1);
  assert.equal(historyMessages.length, 10);
  assert.equal(historyMessages[0].content, "turn-5");
  assert.equal(historyMessages[historyMessages.length - 1].content, "turn-14");
});

Deno.test("buildMessages drops oldest history turns to stay within the 8000 char budget", () => {
  const history = [
    { role: "user" as const, content: "a".repeat(4000) },
    { role: "assistant" as const, content: "b".repeat(4000) },
    { role: "user" as const, content: "c".repeat(4000) },
  ];
  const messages = buildMessages({ ...BASE_INPUT, history });
  const historyMessages = messages.slice(3, messages.length - 1);
  // The oldest ("a") turn should have been dropped to fit under 8000 chars
  // total, leaving the two most recent turns (8000 chars exactly).
  assert.equal(historyMessages.length, 2);
  assert.equal(historyMessages[0].content, "b".repeat(4000));
  assert.equal(historyMessages[1].content, "c".repeat(4000));
});

Deno.test("buildMessages keeps at least the most recent turn even if it alone exceeds the char budget", () => {
  const history = [{ role: "user" as const, content: "x".repeat(9000) }];
  const messages = buildMessages({ ...BASE_INPUT, history });
  const historyMessages = messages.slice(3, messages.length - 1);
  assert.equal(historyMessages.length, 1);
  assert.equal(historyMessages[0].content.length, 9000);
});

Deno.test("SYSTEM_INSTRUCTIONS keeps the exact <sources> trailer contract the app parses", () => {
  assert.ok(SYSTEM_INSTRUCTIONS.includes("<sources>COURSE|kind|detail; COURSE|kind|detail</sources>"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("syllabus, canvas, website, announcement, or ed"));
  // 2026-10-25: detail is the quoted title, so the phone can link the chip.
  assert.ok(SYSTEM_INSTRUCTIONS.includes("copied exactly as it appears between the quotes in the excerpt line"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("<sources>CIS 2400|ed|Midterm room change</sources>"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("never emit an empty or invented one"));
  // The newest-post rule sits in the excerpts paragraph.
  assert.ok(SYSTEM_INSTRUCTIONS.includes("prefer the one posted most recently and say that the newer post changed it"));
});

Deno.test("SYSTEM_INSTRUCTIONS explains the [website] excerpt label", () => {
  assert.ok(SYSTEM_INSTRUCTIONS.includes("[website]"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("as authoritative as the syllabus"));
});

Deno.test("SYSTEM_INSTRUCTIONS explains multi-site course profiles", () => {
  assert.ok(SYSTEM_INSTRUCTIONS.includes("lecture site"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("lab site"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("site labels"));
});

// ---------------------------------------------------------------------
// Multi-site course profiles / structure dedupe
// ---------------------------------------------------------------------

const LAB_CATALOG_ROW: CatalogCourseRow = { ...PHYS_CATALOG_ROW };

Deno.test("buildMessages: COURSE PROFILES block is keyed by site label, not bare course code", () => {
  const profiles = {
    "PHYS 0151 — lecture site (section 401)": { latePolicy: "24 hour grace" },
    "PHYS 0151 — lab site (section 151)": { attendancePolicy: "two absences allowed" },
  };
  const messages = buildMessages({ ...BASE_INPUT, profiles });
  const profileMessage = messages.find((m) => m.content.startsWith("COURSE PROFILES"));
  assert.ok(profileMessage);
  assert.ok(profileMessage.content.includes("PHYS 0151 — lecture site (section 401)"));
  assert.ok(profileMessage.content.includes("PHYS 0151 — lab site (section 151)"));
});

Deno.test("buildMessages: COURSE PROFILES block is byte-stable for identical multi-site input, called twice", () => {
  const profiles = {
    "PHYS 0151 — lecture site (section 401)": { latePolicy: "24 hour grace" },
    "PHYS 0151 — lab site (section 151)": { attendancePolicy: "two absences allowed" },
  };
  const input = { ...BASE_INPUT, profiles };
  const first = buildMessages(input).find((m) => m.content.startsWith("COURSE PROFILES"))?.content;
  const second = buildMessages(input).find((m) => m.content.startsWith("COURSE PROFILES"))?.content;
  assert.equal(first, second);
});

Deno.test("buildMessages: COURSE STRUCTURE block renders a shared catalog code only once, even when two rows (one per site) carry it", () => {
  const messages = buildMessages({ ...BASE_INPUT, catalog: [PHYS_CATALOG_ROW, LAB_CATALOG_ROW] });
  const structureMessage = messages.find((m) => m.content.startsWith("COURSE STRUCTURE"));
  assert.ok(structureMessage);
  const occurrences = structureMessage.content.split("PHYS-0151").length - 1;
  assert.equal(occurrences, 1);
});

Deno.test("buildMessages puts the Sections sentence, with the student's own section marked, inside COURSE STRUCTURE", () => {
  const catalog: CatalogCourseRow[] = [{
    ...PHYS_CATALOG_ROW,
    components: [{
      activity: "LEC",
      label: "Lecture",
      sectionCount: 1,
      credits: 1.5,
      sectionIDs: ["PHYS-0151-401"],
      meetings: [{ sectionID: "PHYS-0151-401", weekday: 2, startMinutes: 10 * 60, endMinutes: 10 * 60 + 59, room: "DRLB A1" }],
      instructorsBySection: { "PHYS-0151-401": ["Diana Van Winkle"] },
    }],
  }];
  const messages = buildMessages({ ...BASE_INPUT, catalog, ownSectionsByCatalogCode: { "PHYS-0151": ["401"] } });
  const structure = messages[2].content;
  assert.ok(structure.startsWith("COURSE STRUCTURE (from the Penn registrar via Penn Labs):\n"));
  assert.ok(
    structure.includes("Sections: 401 Lecture (the student's section) — Mon 10:00–10:59 AM, DRLB A1, Diana Van Winkle."),
    structure,
  );
  // Without the option nothing is marked.
  const plain = buildMessages({ ...BASE_INPUT, catalog })[2].content;
  assert.ok(plain.includes("Sections: 401 Lecture — Mon"), plain);
});

Deno.test("SYSTEM_INSTRUCTIONS says the weekly schedule never settles whether a class meets today", () => {
  // 2026-11-02: the model read "no announcement" off excerpts the phone had
  // not sent and told a student a class met while a staff post said "No
  // lectures this week".
  assert.ok(SYSTEM_INSTRUCTIONS.includes("never whether it meets on a given day"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("no post in the excerpts mentions a change, never that nothing was announced"));
});

Deno.test("SYSTEM_INSTRUCTIONS tells the model to use earlier turns and to admit a fresh conversation", () => {
  assert.ok(SYSTEM_INSTRUCTIONS.includes("Earlier turns of this conversation may come before the student's latest question"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("say the conversation starts fresh rather than guessing"));
});

Deno.test("SYSTEM_INSTRUCTIONS explains the Sections sentence, including that the weekly room is never the exam room", () => {
  // Golden changed on purpose (2026-11-28): the sentence "The block never
  // holds exam rooms or one-off room changes" was true until the Path@Penn
  // final exam times arrived; it now says the weekly room is not the exam
  // room, and one-off room changes still come only from excerpts.
  assert.ok(SYSTEM_INSTRUCTIONS.includes('"Sections:" sentence'));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("The weekly room is never the exam room"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("One-off room changes for ordinary classes come only from the retrieved excerpts"));
  assert.ok(!SYSTEM_INSTRUCTIONS.includes("exam rooms or one-off room changes"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("(the student's section)"));
});

Deno.test("SYSTEM_INSTRUCTIONS explains the Final exam sentence: its source and date, newer posts, split rooms, and that no listing is not no final", () => {
  assert.ok(SYSTEM_INSTRUCTIONS.includes('A "Final exam" sentence'));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("Path@Penn"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("names the date it was read"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("newer than that read date"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("mention the Registrar's listing"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("who goes where"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("never means there is no final"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("say the time is not known rather than guessing"));
});

const EXAM_CATALOG_ROW: CatalogCourseRow = {
  ...PHYS_CATALOG_ROW,
  components: [{
    activity: "LEC",
    label: "Lecture",
    sectionCount: 1,
    credits: 1.5,
    sectionIDs: ["PHYS-0151-401"],
    meetings: [],
    instructorsBySection: {},
  }],
  finalExams: {
    readAt: "2026-11-28T15:00:00.000Z",
    bySection: { "401": [{ day: "2026-12-10", startMinutes: 540, endMinutes: 660, rooms: ["CHEM 102", "CHEM 109"] }] },
  },
};

Deno.test("buildMessages puts the Final exam sentence and the finals rules inside COURSE STRUCTURE", () => {
  const messages = buildMessages({ ...BASE_INPUT, catalog: [EXAM_CATALOG_ROW], ownSectionsByCatalogCode: { "PHYS-0151": ["401"] } });
  const structure = messages[2].content;
  assert.ok(structure.startsWith("COURSE STRUCTURE (from the Penn registrar via Penn Labs):\n"));
  assert.ok(
    structure.includes("Final exam (Path@Penn, read Nov 28): the student's section 401: Thu Dec 10, 9:00–11:00 AM in CHEM 102 or CHEM 109."),
    structure,
  );
  assert.ok(structure.includes("FINAL EXAM RULES"), structure);
  assert.ok(structure.includes("more than two final examinations in one calendar day"), structure);
  assert.ok(structure.includes("January 21 through 27, 2027"), structure);
  // Still one system message for the block, and still byte-stable.
  assert.equal(buildMessages({ ...BASE_INPUT, catalog: [EXAM_CATALOG_ROW] })[2].content, buildMessages({ ...BASE_INPUT, catalog: [EXAM_CATALOG_ROW] })[2].content);
});

Deno.test("buildMessages: a semester with no calendar entry keeps the finals rules and omits the dates", () => {
  const messages = buildMessages({ ...BASE_INPUT, catalog: [{ ...EXAM_CATALOG_ROW, semester: "2031A" }] });
  const structure = messages[2].content;
  assert.ok(structure.includes("more than two final examinations in one calendar day"));
  assert.ok(!structure.includes("January 21"));
});

Deno.test("buildMessages: a course never read has no Final exam sentence", () => {
  const structure = buildMessages({ ...BASE_INPUT, catalog: [PHYS_CATALOG_ROW] })[2].content;
  assert.ok(!structure.includes("Final exam ("));
});

Deno.test("COURSE PROFILES render as Markdown: heading per course, bullets, arrays joined, nesting capped", () => {
  const profiles = {
    "PHYS 0151 — lab site (section 151)": { attendancePolicy: "two absences\nallowed" },
    "PHYS 0151 — lecture site (section 401)": {
      officeHours: ["Mon 3pm", "Wed 4pm"],
      latePolicy: "24 hour grace",
      grading: { homework: 30, exams: { midterm: 25, final: { weight: 45, note: "x" } } },
    },
  };
  const messages = buildMessages({ ...BASE_INPUT, profiles });
  const block = messages.find((m) => m.content.startsWith("COURSE PROFILES"))?.content;
  assert.equal(
    block,
    [
      "COURSE PROFILES (extracted from syllabi):",
      "### PHYS 0151 — lab site (section 151)",
      "- attendancePolicy: two absences allowed",
      "",
      "### PHYS 0151 — lecture site (section 401)",
      "- grading:",
      "  - exams:",
      "    - final: {\"note\":\"x\",\"weight\":45}",
      "    - midterm: 25",
      "  - homework: 30",
      "- latePolicy: 24 hour grace",
      "- officeHours: Mon 3pm; Wed 4pm",
    ].join("\n"),
  );
});

Deno.test("SYSTEM_INSTRUCTIONS tells the model to resolve relative days against the student's local line", () => {
  assert.ok(SYSTEM_INSTRUCTIONS.includes("never against the UTC instant"));
  assert.ok(SYSTEM_INSTRUCTIONS.includes("name the calendar date you resolved it to"));
});
