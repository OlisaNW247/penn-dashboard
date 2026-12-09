// Unit tests for the pure catalog logic in
// supabase/functions/_shared/catalog.ts. Run with `deno task test` (see
// backend/deno.json). No network, no database -- `fetchCatalogCourse`'s
// tests inject a fake `fetch` rather than reaching the real Penn Labs API,
// which this container's network cannot reach anyway.
import { strict as assert } from "node:assert";
import {
  activityForSection,
  catalogCode,
  catalogEntryWire,
  academicSemester,
  catalogIsStale,
  rowsForSemester,
  fetchCatalogCourse,
  finalExamSentence,
  parsePennLabsCourse,
  siteLabel,
  structureBlock,
  type CatalogCourseRow,
} from "../supabase/functions/_shared/catalog.ts";
import { dbRowToCatalogRow, type CatalogCourseDBRow } from "../supabase/functions/_shared/db.ts";
import { withFinalExams, withFinalExamsAttempt, type FinalExamSitting, type FinalExamsRead } from "../supabase/functions/_shared/finalExams.ts";

const FIXTURE_PATH = new URL("./fixtures/penn-labs-phys-0151.json", import.meta.url);

async function loadFixture(): Promise<unknown> {
  const text = await Deno.readTextFile(FIXTURE_PATH);
  return JSON.parse(text);
}

// ---------------------------------------------------------------------
// catalogCode
// ---------------------------------------------------------------------

Deno.test("catalogCode: converts a space-separated course code to Penn Labs' dashed form", () => {
  assert.equal(catalogCode("PHYS 0151"), "PHYS-0151");
});

Deno.test("catalogCode: leaves an already-dashed code as-is", () => {
  assert.equal(catalogCode("PHYS-0151"), "PHYS-0151");
});

Deno.test("catalogCode: uppercases and trims", () => {
  assert.equal(catalogCode("  phys 0151  "), "PHYS-0151");
});

Deno.test("catalogCode: collapses internal whitespace runs before matching", () => {
  assert.equal(catalogCode("PHYS    0151"), "PHYS-0151");
});

Deno.test("catalogCode: allows a trailing letter suffix", () => {
  assert.equal(catalogCode("PHYS 0151A"), "PHYS-0151A");
});

Deno.test("catalogCode: allows a short (3-digit) course number", () => {
  assert.equal(catalogCode("CIS 121"), "CIS-121");
});

Deno.test("catalogCode: returns undefined for a raw Canvas descriptor that isn't a course code", () => {
  assert.equal(catalogCode("PSYC 1010-005 202430 Intro to Psych"), undefined);
});

Deno.test("catalogCode: returns undefined for empty input", () => {
  assert.equal(catalogCode(""), undefined);
});

Deno.test("catalogCode: returns undefined for a department code with too many letters", () => {
  assert.equal(catalogCode("ABCDEF 101"), undefined);
});

// ---------------------------------------------------------------------
// parsePennLabsCourse
// ---------------------------------------------------------------------

Deno.test("parsePennLabsCourse: maps top-level fields from the PHYS 0151 fixture", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  assert.equal(row.catalogCode, "PHYS-0151");
  assert.equal(row.semester, "2026C");
  assert.equal(row.title, "Principles II");
  assert.equal(row.credits, 1.5);
  assert.equal(row.prerequisites, "");
  assert.deepEqual(row.crosslistings, []);
  assert.equal(row.source, "penn-labs");
  assert.ok(row.description.startsWith("The topics of this calculus-based course"));
});

Deno.test("parsePennLabsCourse: groups the fixture's 5 sections into a Lecture and a Lab component, lecture first", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  assert.equal(row.components.length, 2);

  const [lecture, lab] = row.components;
  assert.equal(lecture.activity, "LEC");
  assert.equal(lecture.label, "Lecture");
  assert.equal(lecture.sectionCount, 2);
  assert.deepEqual(lecture.sectionIDs, ["PHYS-0151-401", "PHYS-0151-402"]);

  assert.equal(lab.activity, "LAB");
  assert.equal(lab.label, "Lab");
  assert.equal(lab.sectionCount, 3);
  assert.deepEqual(lab.sectionIDs, ["PHYS-0151-151", "PHYS-0151-152", "PHYS-0151-153"]);
});

Deno.test("parsePennLabsCourse: a component's credits is the max across its own sections, not the course's", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const lecture = row.components.find((c) => c.activity === "LEC");
  const lab = row.components.find((c) => c.activity === "LAB");
  // Fixture: LEC-401 states 1.5 credits, LEC-402 states 0.0 -- max is 1.5.
  assert.equal(lecture?.credits, 1.5);
  // Fixture: every LAB section states 0.0 credits (a real, stated value,
  // not an absence) -- max is 0, not null.
  assert.equal(lab?.credits, 0);
});

Deno.test("parsePennLabsCourse: derives grade modes from MODE-school attributes, stripping the prefix", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  assert.deepEqual(row.gradeModes, ["Standard Letter Grade", "Pass/Fail"]);
});

Deno.test("parsePennLabsCourse: never carries review-score fields through", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const keys = Object.keys(row);
  for (const forbidden of ["course_quality", "instructor_quality", "difficulty", "work_required"]) {
    assert.ok(!keys.includes(forbidden), `row must not carry ${forbidden}`);
  }
});

Deno.test("parsePennLabsCourse: returns undefined when the response is missing \"id\"", () => {
  const withoutID = { semester: "2026C", title: "No id" };
  assert.equal(parsePennLabsCourse(withoutID), undefined);
});

Deno.test("parsePennLabsCourse: returns undefined when the response is missing \"semester\"", () => {
  const withoutSemester = { id: "PHYS-0151", title: "No semester" };
  assert.equal(parsePennLabsCourse(withoutSemester), undefined);
});

Deno.test("parsePennLabsCourse: returns undefined for non-object input", () => {
  assert.equal(parsePennLabsCourse(null), undefined);
  assert.equal(parsePennLabsCourse("PHYS-0151"), undefined);
  assert.equal(parsePennLabsCourse([1, 2, 3]), undefined);
});

Deno.test("parsePennLabsCourse: defaults missing optional fields rather than failing", () => {
  const minimal = { id: "CIS-121", semester: "2026C" };
  const row = parsePennLabsCourse(minimal);
  assert.ok(row);
  assert.equal(row.title, "");
  assert.equal(row.description, "");
  assert.equal(row.credits, null);
  assert.deepEqual(row.crosslistings, []);
  assert.deepEqual(row.gradeModes, []);
  assert.deepEqual(row.components, []);
});

// ---------------------------------------------------------------------
// fetchCatalogCourse
// ---------------------------------------------------------------------

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status });
}

Deno.test("fetchCatalogCourse: parses a successful response and sends the required User-Agent", async () => {
  const fixture = await loadFixture();
  let capturedHeaders: Headers | undefined;
  const fetchImpl: typeof fetch = async (input, init) => {
    capturedHeaders = new Headers(init?.headers);
    assert.equal(String(input), "https://penncoursereview.com/api/base/2026C/courses/PHYS-0151/");
    return jsonResponse(fixture);
  };

  const row = await fetchCatalogCourse({ fetchImpl, catalogCode: "PHYS-0151", semester: "2026C", timeoutMs: 2500 });
  assert.ok(row);
  assert.equal(row.catalogCode, "PHYS-0151");
  assert.ok(capturedHeaders?.get("User-Agent")?.startsWith("LowHangingFruit/1"));
});

Deno.test("fetchCatalogCourse: asks Penn Labs for the explicit semester, never `current`", async () => {
  let url = "";
  const fetchImpl: typeof fetch = async (input) => {
    url = String(input);
    return new Response("not found", { status: 404 });
  };
  const row = await fetchCatalogCourse({ fetchImpl, catalogCode: "CIS-2620", semester: "2026C", timeoutMs: 2500 });
  assert.equal(row, undefined);
  assert.equal(url, "https://penncoursereview.com/api/base/2026C/courses/CIS-2620/");
});

Deno.test("fetchCatalogCourse: a 404 comes back as undefined, never throws", async () => {
  const fetchImpl: typeof fetch = async () => new Response("not found", { status: 404 });
  const row = await fetchCatalogCourse({ fetchImpl, catalogCode: "ZZZZ-9999", semester: "2026C", timeoutMs: 2500 });
  assert.equal(row, undefined);
});

Deno.test("fetchCatalogCourse: a thrown network error comes back as undefined, never throws", async () => {
  const fetchImpl: typeof fetch = async () => {
    throw new TypeError("network down");
  };
  const row = await fetchCatalogCourse({ fetchImpl, catalogCode: "PHYS-0151", semester: "2026C", timeoutMs: 2500 });
  assert.equal(row, undefined);
});

Deno.test("fetchCatalogCourse: a request that never settles times out to undefined", async () => {
  const fetchImpl: typeof fetch = (_input, init) =>
    new Promise((_resolve, reject) => {
      init?.signal?.addEventListener("abort", () => reject(new DOMException("Aborted", "AbortError")));
    });
  const row = await fetchCatalogCourse({ fetchImpl, catalogCode: "PHYS-0151", semester: "2026C", timeoutMs: 10 });
  assert.equal(row, undefined);
});

Deno.test("fetchCatalogCourse: a 200 with a non-JSON body comes back as undefined", async () => {
  const fetchImpl: typeof fetch = async () => new Response("<html>not json</html>", { status: 200 });
  const row = await fetchCatalogCourse({ fetchImpl, catalogCode: "PHYS-0151", semester: "2026C", timeoutMs: 2500 });
  assert.equal(row, undefined);
});

Deno.test("fetchCatalogCourse: a 200 with JSON that isn't a course comes back as undefined", async () => {
  const fetchImpl: typeof fetch = async () => jsonResponse({ nothing: "useful" });
  const row = await fetchCatalogCourse({ fetchImpl, catalogCode: "PHYS-0151", semester: "2026C", timeoutMs: 2500 });
  assert.equal(row, undefined);
});

// ---------------------------------------------------------------------
// catalogIsStale
// ---------------------------------------------------------------------

Deno.test("catalogIsStale: false for a row fetched moments ago", () => {
  const now = new Date("2026-09-07T12:00:00Z");
  const fetchedAt = new Date("2026-09-07T11:00:00Z");
  assert.equal(catalogIsStale(fetchedAt, now), false);
});

Deno.test("catalogIsStale: true once the default 7-day window has elapsed", () => {
  const now = new Date("2026-09-15T00:00:01Z");
  const fetchedAt = new Date("2026-09-08T00:00:00Z");
  assert.equal(catalogIsStale(fetchedAt, now), true);
});

Deno.test("catalogIsStale: honors a custom maxAgeDays", () => {
  const now = new Date("2026-09-09T00:00:01Z");
  const fetchedAt = new Date("2026-09-08T00:00:00Z");
  assert.equal(catalogIsStale(fetchedAt, now, 2), false);
  assert.equal(catalogIsStale(fetchedAt, now, 1), true);
});

Deno.test("catalogIsStale: an unparseable timestamp counts as stale", () => {
  assert.equal(catalogIsStale("not-a-date", new Date("2026-09-07T00:00:00Z")), true);
});

// ---------------------------------------------------------------------
// structureBlock
// ---------------------------------------------------------------------

const PHYS_ROW: CatalogCourseRow = {
  catalogCode: "PHYS-0151",
  semester: "2026C",
  title: "Principles II",
  description: "  Electric  and\nmagnetic   fields.  ",
  credits: 1.5,
  prerequisites: "MATH 1410 or equivalent",
  crosslistings: [],
  gradeModes: ["Standard Letter Grade", "Pass/Fail"],
  attributes: [],
  components: [
    { activity: "LEC", label: "Lecture", sectionCount: 2, credits: 1.5, sectionIDs: ["PHYS-0151-401", "PHYS-0151-402"], meetings: [], instructorsBySection: {} },
    { activity: "LAB", label: "Lab", sectionCount: 3, credits: null, sectionIDs: ["PHYS-0151-151", "PHYS-0151-152", "PHYS-0151-153"], meetings: [], instructorsBySection: {} },
  ],
  source: "penn-labs",
  fetchedAt: "2026-09-07T12:00:00Z",
};

Deno.test("structureBlock: empty input is the empty string", () => {
  assert.equal(structureBlock([]), "");
});

Deno.test("structureBlock: renders the fixed field order, collapsing whitespace and omitting a null component credits phrase", () => {
  const block = structureBlock([PHYS_ROW]);
  assert.equal(
    block,
    `PHYS-0151 "Principles II" — 1.5 CU. Components: Lecture (2 sections), Lab (3 sections). `
    + `Sections: 401 Lecture — time not listed; 402 Lecture — time not listed; `
    + `151 Lab — time not listed; 152 Lab — time not listed; 153 Lab — time not listed. `
    + `Grade modes offered: Standard Letter Grade, Pass/Fail. Prerequisites: MATH 1410 or equivalent. `
    + `Description: Electric and magnetic fields.`,
  );
});

Deno.test("structureBlock: omits prerequisites and grade-mode sentences when empty", () => {
  const row: CatalogCourseRow = {
    ...PHYS_ROW,
    prerequisites: "",
    gradeModes: [],
    components: [],
    description: "",
  };
  assert.equal(structureBlock([row]), `PHYS-0151 "Principles II" — 1.5 CU.`);
});

Deno.test("structureBlock: sorts multiple courses by catalogCode regardless of input order", () => {
  const cis: CatalogCourseRow = { ...PHYS_ROW, catalogCode: "CIS-1200", title: "Programming Languages" };
  const block = structureBlock([PHYS_ROW, cis]);
  assert.ok(block.indexOf("CIS-1200") < block.indexOf("PHYS-0151"));
});

Deno.test("structureBlock: truncates a long description to 600 characters", () => {
  const row: CatalogCourseRow = { ...PHYS_ROW, description: "x".repeat(1000), prerequisites: "", gradeModes: [], components: [] };
  const block = structureBlock([row]);
  const marker = "Description: ";
  const start = block.indexOf(marker) + marker.length;
  const described = block.slice(start, block.length - 1); // drop trailing "."
  assert.equal(described.length, 600);
});

Deno.test("structureBlock: byte-stable for identical input, called twice", () => {
  const first = structureBlock([PHYS_ROW]);
  const second = structureBlock([PHYS_ROW]);
  assert.equal(first, second);
});


Deno.test("structureBlock: states component credits only when they differ from the course total and are non-zero", () => {
  const row = {
    ...PHYS_ROW,
    components: [
      { activity: "LEC", label: "Lecture", sectionCount: 1, credits: 1.5, sectionIDs: ["X-1"], meetings: [], instructorsBySection: {} },
      { activity: "LAB", label: "Lab", sectionCount: 1, credits: 0, sectionIDs: ["X-2"], meetings: [], instructorsBySection: {} },
      { activity: "REC", label: "Recitation", sectionCount: 1, credits: 0.5, sectionIDs: ["X-3"], meetings: [], instructorsBySection: {} },
    ],
  };
  const block = structureBlock([row]);
  assert.ok(block.includes("Lecture (1 section), Lab (1 section), Recitation (1 section, 0.5 CU each)"), block);
  assert.ok(!block.includes("0 CU"), block);
});

// ---------------------------------------------------------------------
// meetings (parsePennLabsCourse)
// ---------------------------------------------------------------------

Deno.test("parsePennLabsCourse: parses the fixture's LAB-151 Monday meeting to weekday 2, 15:30-17:29", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const lab = row.components.find((c) => c.activity === "LAB");
  assert.ok(lab);
  const meeting = lab.meetings.find((m) => m.sectionID === "PHYS-0151-151");
  assert.ok(meeting);
  assert.equal(meeting.weekday, 2); // Monday
  assert.equal(meeting.startMinutes, 15 * 60 + 30);
  assert.equal(meeting.endMinutes, 17 * 60 + 29);
});

Deno.test("parsePennLabsCourse: parses the fixture's LAB-152 Tuesday meeting to weekday 3, 13:45-15:44", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const lab = row.components.find((c) => c.activity === "LAB");
  assert.ok(lab);
  const meeting = lab.meetings.find((m) => m.sectionID === "PHYS-0151-152");
  assert.ok(meeting);
  assert.equal(meeting.weekday, 3); // Tuesday
  assert.equal(meeting.startMinutes, 13 * 60 + 45);
  assert.equal(meeting.endMinutes, 15 * 60 + 44);
});

Deno.test("parsePennLabsCourse: rounds a decimal HH.MM time correctly despite floating-point noise", () => {
  const raw = {
    id: "TEST-0001",
    semester: "2026C",
    sections: [
      {
        id: "TEST-0001-001",
        activity: "LEC",
        credits: 1.0,
        meetings: [{ day: "M", start: 9.05, end: 9.55, room: "X" }],
      },
    ],
  };
  const row = parsePennLabsCourse(raw);
  assert.ok(row);
  const [component] = row.components;
  const [meeting] = component.meetings;
  assert.equal(meeting.startMinutes, 9 * 60 + 5);
  assert.equal(meeting.endMinutes, 9 * 60 + 55);
});

Deno.test("parsePennLabsCourse: splits a multi-letter day (\"MWF\") into one meeting per weekday", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const lecture = row.components.find((c) => c.activity === "LEC");
  assert.ok(lecture);
  const section401Meetings = lecture.meetings.filter((m) => m.sectionID === "PHYS-0151-401");
  assert.equal(section401Meetings.length, 3);
  assert.deepEqual(section401Meetings.map((m) => m.weekday).sort((a, b) => a - b), [2, 4, 6]); // Mon, Wed, Fri
  for (const meeting of section401Meetings) {
    assert.equal(meeting.startMinutes, 10 * 60);
    assert.equal(meeting.endMinutes, 10 * 60 + 99);
  }
});

Deno.test("parsePennLabsCourse: an unknown day letter is skipped without affecting a valid letter in the same string", () => {
  const raw = {
    id: "TEST-0002",
    semester: "2026C",
    sections: [
      {
        id: "TEST-0002-001",
        activity: "LEC",
        credits: 1.0,
        meetings: [{ day: "MX", start: 10.0, end: 10.5, room: "X" }],
      },
    ],
  };
  const row = parsePennLabsCourse(raw);
  assert.ok(row);
  const [component] = row.components;
  assert.equal(component.meetings.length, 1);
  assert.equal(component.meetings[0].weekday, 2); // Monday only -- "X" contributed nothing
});

Deno.test("parsePennLabsCourse: a malformed meeting (missing start) is skipped, other meetings on the same section still parse", () => {
  const raw = {
    id: "TEST-0003",
    semester: "2026C",
    sections: [
      {
        id: "TEST-0003-001",
        activity: "LEC",
        credits: 1.0,
        meetings: [
          { day: "M", room: "X" }, // missing start/end -- malformed, skipped
          { day: "W", start: 10.0, end: 10.5, room: "X" },
        ],
      },
    ],
  };
  const row = parsePennLabsCourse(raw);
  assert.ok(row);
  const [component] = row.components;
  assert.equal(component.meetings.length, 1);
  assert.equal(component.meetings[0].weekday, 4); // Wednesday, the well-formed one
});

// ---------------------------------------------------------------------
// catalogEntryWire
// ---------------------------------------------------------------------

Deno.test("catalogEntryWire: flattens every component's meetings, tagging each with its activity", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const wire = catalogEntryWire(row, "canvas-course-123");
  assert.equal(wire.courseID, "canvas-course-123");
  assert.equal(wire.catalogCode, "PHYS-0151");
  assert.equal(wire.title, "Principles II");
  assert.equal(wire.credits, 1.5);

  const labMeeting = wire.meetings.find((m) => m.sectionID === "PHYS-0151-151");
  assert.ok(labMeeting);
  assert.equal(labMeeting.activity, "LAB");
  assert.equal(labMeeting.weekday, 2);

  const lecMeetings = wire.meetings.filter((m) => m.sectionID === "PHYS-0151-401");
  assert.equal(lecMeetings.length, 3);
  for (const meeting of lecMeetings) {
    assert.equal(meeting.activity, "LEC");
  }
});

Deno.test("catalogEntryWire: a meeting's room passes through, and a missing room is null", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const wire = catalogEntryWire(row, "canvas-course-123");
  const lab = wire.meetings.find((m) => m.sectionID === "PHYS-0151-151");
  assert.ok(lab);
  assert.equal(lab.room, "DRLB LAB");
  const withNull = {
    ...row,
    components: [{
      ...row.components[0],
      meetings: [
        { sectionID: "A", weekday: 2, startMinutes: 540, endMinutes: 590, room: null },
        // A row stored before rooms existed has no key at all.
        { sectionID: "B", weekday: 3, startMinutes: 540, endMinutes: 590 },
      ],
    }],
  } as unknown as typeof row;
  const out = catalogEntryWire(withNull, "x");
  assert.equal(out.meetings[0].room, null);
  assert.equal(out.meetings[1].room, null);
});

Deno.test("catalogEntryWire: courseID is the passed-in id, not the catalog code", () => {
  const wire = catalogEntryWire(PHYS_ROW, "some-canvas-id");
  assert.equal(wire.courseID, "some-canvas-id");
  assert.notEqual(wire.courseID, wire.catalogCode);
});

Deno.test("catalogEntryWire: a row with no meetings produces an empty meetings array", () => {
  const row: CatalogCourseRow = { ...PHYS_ROW, components: [] };
  const wire = catalogEntryWire(row, "some-canvas-id");
  assert.deepEqual(wire.meetings, []);
});

Deno.test("catalogEntryWire: a legacy-shaped row (component missing meetings entirely) does not throw and yields no meetings for it", () => {
  // In practice `_shared/db.ts`'s `dbRowToCatalogRow` normalizes this away
  // before a `CatalogCourseRow` ever reaches `catalogEntryWire` -- this
  // test is the second line of defense the `meetings ?? []` in
  // `catalogEntryWire` itself is for, exercised directly so a future
  // caller that skips that normalization degrades instead of 500ing (the
  // live bug this whole change fixes: a pre-6104d86 `catalog_courses` row
  // had components shaped without `meetings` at all, and the old
  // unconditional `for (const meeting of component.meetings)` threw).
  const legacyRow = {
    ...PHYS_ROW,
    components: [
      { activity: "LEC", label: "Lecture", sectionCount: 1, credits: 1.5, sectionIDs: ["PHYS-0151-401"] },
    ],
  } as unknown as CatalogCourseRow;

  const wire = catalogEntryWire(legacyRow, "some-canvas-id");
  assert.deepEqual(wire.meetings, []);
});

Deno.test("catalogEntryWire: components carries activity/credits/sectionIDs straight from the row's own components", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const wire = catalogEntryWire(row, "canvas-course-123");
  assert.equal(wire.components.length, 2);

  const [lecture, lab] = wire.components;
  assert.equal(lecture.activity, "LEC");
  assert.equal(lecture.credits, 1.5);
  assert.deepEqual(lecture.sectionIDs, ["PHYS-0151-401", "PHYS-0151-402"]);

  assert.equal(lab.activity, "LAB");
  // Fixture: every LAB section states 0.0 credits -- a real, stated zero,
  // not an absence -- see the equivalent parsePennLabsCourse test above.
  assert.equal(lab.credits, 0);
  assert.deepEqual(lab.sectionIDs, ["PHYS-0151-151", "PHYS-0151-152", "PHYS-0151-153"]);
});

Deno.test("catalogEntryWire: a legacy row (component missing credits entirely) normalizes via dbRowToCatalogRow to credits: null", () => {
  // Shaped like a Postgres row whose component never had a credits value
  // recorded -- distinct from a component that explicitly states 0 -- so
  // `wire.components[].credits` must come back `null`, not `0` or
  // `undefined`.
  const legacyComponents = [
    { activity: "LAB", label: "Lab", sectionCount: 1, sectionIDs: ["PHYS-0151-151"] },
  ] as unknown as CatalogCourseDBRow["components"];

  const dbRow: CatalogCourseDBRow = {
    catalog_code: "PHYS-0151",
    semester: "2026C",
    title: "Principles II",
    description: "",
    credits: 1.5,
    prerequisites: "",
    crosslistings: [],
    grade_modes: [],
    attributes: [],
    components: legacyComponents,
    source: "penn-labs",
    fetched_at: "2026-09-07T12:00:00Z",
    syllabus_url: null,
  };

  const row = dbRowToCatalogRow(dbRow);
  const wire = catalogEntryWire(row, "canvas-course-123");
  assert.equal(wire.components.length, 1);
  assert.equal(wire.components[0].credits, null);
  assert.deepEqual(wire.components[0].sectionIDs, ["PHYS-0151-151"]);
});

// ---------------------------------------------------------------------
// activityForSection
// ---------------------------------------------------------------------

Deno.test("activityForSection: 401 resolves to LEC on the PHYS 0151 fixture", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  assert.equal(activityForSection(row, "401"), "LEC");
});

Deno.test("activityForSection: 151 resolves to LAB on the PHYS 0151 fixture", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  assert.equal(activityForSection(row, "151"), "LAB");
});

Deno.test("activityForSection: a section absent from every component's sectionIDs is undefined", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  assert.equal(activityForSection(row, "999"), undefined);
});

Deno.test("activityForSection: matches the suffix, not a substring anywhere in the id", () => {
  // "01" is a substring of "PHYS-0151-401" but is not the section suffix --
  // must not false-match.
  assert.equal(activityForSection(PHYS_ROW, "01"), undefined);
});

// ---------------------------------------------------------------------
// siteLabel
// ---------------------------------------------------------------------

Deno.test("siteLabel: no section is just the code", () => {
  assert.equal(siteLabel("PHYS 0151", undefined, undefined), "PHYS 0151");
});

Deno.test("siteLabel: lecture site", () => {
  assert.equal(siteLabel("PHYS 0151", "401", "LEC"), "PHYS 0151 — lecture site (section 401)");
});

Deno.test("siteLabel: lab site", () => {
  assert.equal(siteLabel("PHYS 0151", "151", "LAB"), "PHYS 0151 — lab site (section 151)");
});

Deno.test("siteLabel: recitation and seminar site words", () => {
  assert.equal(siteLabel("CIS 1200", "201", "REC"), "CIS 1200 — recitation site (section 201)");
  assert.equal(siteLabel("ENGL 1010", "301", "SEM"), "ENGL 1010 — seminar site (section 301)");
});

Deno.test("siteLabel: section present but activity unknown/unresolved omits the site word", () => {
  assert.equal(siteLabel("PHYS 0151", "002", undefined), "PHYS 0151 (section 002)");
});

Deno.test("siteLabel: an activity code with no named word lowercases the raw code", () => {
  assert.equal(siteLabel("CIS 1200", "501", "STU"), "CIS 1200 — stu site (section 501)");
});

// ---------------------------------------------------------------------
// rooms and instructors (parsePennLabsCourse) and the Sections sentence
// ---------------------------------------------------------------------

Deno.test("parsePennLabsCourse: keeps the fixture's room and instructor for LAB-151", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const lab = row.components.find((c) => c.activity === "LAB");
  assert.ok(lab);
  const meeting = lab.meetings.find((m) => m.sectionID === "PHYS-0151-151");
  assert.ok(meeting);
  assert.equal(meeting.room, "DRLB LAB");
  assert.deepEqual(lab.instructorsBySection["PHYS-0151-151"], ["Peter Harnish"]);
  const lec = row.components.find((c) => c.activity === "LEC");
  assert.ok(lec);
  assert.deepEqual(lec.instructorsBySection["PHYS-0151-401"], ["Diana Van Winkle"]);
});

Deno.test("parsePennLabsCourse: a blank, whitespace or missing room is null; instructors are trimmed, deduped and sorted", () => {
  const row = parsePennLabsCourse({
    id: "TEST-0001",
    semester: "2026C",
    sections: [
      {
        id: "TEST-0001-001",
        activity: "REC",
        meetings: [
          { day: "M", start: 9.0, end: 9.5, room: "" },
          { day: "T", start: 9.0, end: 9.5, room: "   " },
          { day: "W", start: 9.0, end: 9.5 },
          { day: "R", start: 9.0, end: 9.5, room: null },
          { day: "F", start: 9.0, end: 9.5, room: " Towne 100 " },
        ],
        instructors: [{ id: 1, name: "Zed Last" }, { id: 2, name: "Amy First" }, { id: 3, name: "Zed Last" }, { id: 4, name: "" }, { id: 5 }],
      },
    ],
  });
  assert.ok(row);
  const rooms = row.components[0].meetings.map((m) => m.room);
  assert.deepEqual(rooms, [null, null, null, null, "Towne 100"]);
  assert.deepEqual(row.components[0].instructorsBySection["TEST-0001-001"], ["Amy First", "Zed Last"]);
});

Deno.test("parsePennLabsCourse: a section with no instructors has no instructorsBySection key", () => {
  const row = parsePennLabsCourse({
    id: "TEST-0001",
    semester: "2026C",
    sections: [{ id: "TEST-0001-001", activity: "LEC", meetings: [], instructors: [] }, { id: "TEST-0001-002", activity: "LEC" }],
  });
  assert.ok(row);
  assert.deepEqual(row.components[0].instructorsBySection, {});
});

Deno.test("structureBlock: renders the fixture's lab lines with day, time, room and instructor", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const block = structureBlock([row]);
  assert.ok(block.includes("151 Lab — Mon 3:30–5:29 PM, DRLB LAB, Peter Harnish"), block);
  assert.ok(block.includes("152 Lab — Tue 1:45–3:44 PM, DRLB LAB, Peter Harnish"), block);
  assert.ok(block.includes("Sections: "), block);
  // Merged MWF lecture days, one room, one instructor.
  // The fixture's lecture end is the (synthetic) decimal 10.99, which
  // `pennLabsTimeToMinutes` reads as 10h99m = 11:39; real Penn Labs data
  // never has minutes above 59, so this pins the merge and formatting only.
  assert.ok(block.includes("401 Lecture — Mon, Wed, Fri 10:00–11:39 AM, DRLB A1, Diana Van Winkle"), block);
});

function sectionedRow(sectionNumbers: string[], overrides: Partial<CatalogCourseRow> = {}): CatalogCourseRow {
  const ids = sectionNumbers.map((n) => `TEST-0001-${n}`);
  return {
    catalogCode: "TEST-0001",
    semester: "2026C",
    title: "Test",
    description: "",
    credits: 1,
    prerequisites: "",
    crosslistings: [],
    gradeModes: [],
    attributes: [],
    components: [{
      activity: "REC",
      label: "Recitation",
      sectionCount: ids.length,
      credits: null,
      sectionIDs: ids,
      meetings: ids.map((id) => ({ sectionID: id, weekday: 3, startMinutes: 600, endMinutes: 650, room: null })),
      instructorsBySection: {},
    }],
    source: "penn-labs",
    fetchedAt: "2026-09-07T00:00:00Z",
    ...overrides,
  };
}

Deno.test("structureBlock: marks the student's own sections", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const block = structureBlock([row], { ownSectionsByCatalogCode: { "PHYS-0151": ["401", "151"] } });
  assert.ok(block.includes("401 Lecture (the student's section) — "), block);
  assert.ok(block.includes("151 Lab (the student's section) — "), block);
  assert.ok(!block.includes("152 Lab (the student's section)"), block);
  assert.ok(!block.includes("402 Lecture (the student's section)"), block);
});

Deno.test("structureBlock: caps a component at 8 sections but always keeps the student's own, and says how many were cut", () => {
  const numbers = Array.from({ length: 12 }, (_, i) => String(201 + i)); // 201..212
  const block = structureBlock([sectionedRow(numbers)], { ownSectionsByCatalogCode: { "TEST-0001": ["212"] } });
  assert.ok(block.includes("212 Recitation (the student's section) — "), block);
  // own first, then 201..207 (8 total), then the remainder summary.
  assert.ok(block.indexOf("212 Recitation") < block.indexOf("201 Recitation"), block);
  assert.ok(block.includes("207 Recitation"), block);
  assert.ok(!block.includes("208 Recitation"), block);
  assert.ok(block.includes("; and 4 more sections."), block);

  const uncapped = structureBlock([sectionedRow(numbers.slice(0, 8))]);
  assert.ok(!uncapped.includes("more section"), uncapped);
});

Deno.test("structureBlock: omits the room clause for a null room and the instructors clause when none", () => {
  const block = structureBlock([sectionedRow(["201"])]);
  assert.ok(block.includes("Sections: 201 Recitation — Tue 10:00–10:50 AM."), block);
});

Deno.test("structureBlock: a section with no meetings is listed as time not listed", () => {
  const row = sectionedRow(["201"]);
  row.components[0].meetings = [];
  assert.ok(structureBlock([row]).includes("201 Recitation — time not listed."));
});

Deno.test("structureBlock: formats times across noon and midnight, merging same-span days in weekday order and splitting different spans", () => {
  const row = sectionedRow(["201"]);
  row.components[0].meetings = [
    { sectionID: "TEST-0001-201", weekday: 6, startMinutes: 10 * 60, endMinutes: 12 * 60 + 29, room: "Hall" },
    { sectionID: "TEST-0001-201", weekday: 2, startMinutes: 10 * 60, endMinutes: 12 * 60 + 29, room: "Hall" },
    { sectionID: "TEST-0001-201", weekday: 4, startMinutes: 0, endMinutes: 59, room: "Hall" },
  ];
  assert.ok(
    structureBlock([row]).includes("201 Recitation — Mon, Fri 10:00 AM–12:29 PM and Wed 12:00–12:59 AM, Hall."),
    structureBlock([row]),
  );
});

Deno.test("structureBlock: byte-stable whatever order sections, meetings and components arrive in", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const shuffled: CatalogCourseRow = {
    ...row,
    components: [...row.components].reverse().map((c) => ({
      ...c,
      sectionIDs: [...c.sectionIDs].reverse(),
      meetings: [...c.meetings].reverse(),
    })),
  };
  const options = { ownSectionsByCatalogCode: { "PHYS-0151": ["401", "151"] } };
  const a = structureBlock([row], options);
  assert.equal(structureBlock([row], options), a);
  const b = structureBlock([shuffled], options);
  // The Components sentence follows stored order by design; the Sections
  // sentence must not.
  assert.equal(b.slice(b.indexOf("Sections: ")), a.slice(a.indexOf("Sections: ")));
});

Deno.test("catalogEntryWire: output carries rooms (since 2026-11-14) but never instructors", async () => {
  const row = parsePennLabsCourse(await loadFixture());
  assert.ok(row);
  const wire = catalogEntryWire(row, "c1");
  assert.ok(JSON.stringify(wire).includes("DRLB"));
  assert.ok(!JSON.stringify(wire).includes("Harnish"));
  assert.deepEqual(Object.keys(wire.meetings[0]).sort(), ["activity", "endMinutes", "room", "sectionID", "startMinutes", "weekday"]);
});

// ---------------------------------------------------------------------
// academicSemester / rowsForSemester
// ---------------------------------------------------------------------

Deno.test("academicSemester: fall, spring, summer by New York calendar date", () => {
  assert.equal(academicSemester(new Date("2026-10-20T14:00:00Z")), "2026C");
  assert.equal(academicSemester(new Date("2026-01-15T17:00:00Z")), "2026A");
  // 2026-05-20 23:00 New York (EDT, UTC-4) is already 03:00Z on the 21st.
  assert.equal(academicSemester(new Date("2026-05-21T03:00:00Z")), "2026A");
  assert.equal(academicSemester(new Date("2026-05-21T16:00:00Z")), "2026B");
  assert.equal(academicSemester(new Date("2026-08-15T16:00:00Z")), "2026B");
  assert.equal(academicSemester(new Date("2026-08-16T16:00:00Z")), "2026C");
  // 2026-12-31 23:30 New York (EST) is 2027-01-01 04:30Z: still fall 2026.
  assert.equal(academicSemester(new Date("2027-01-01T04:30:00Z")), "2026C");
  assert.equal(academicSemester(new Date("2027-01-01T05:30:00Z")), "2027A");
});

Deno.test("rowsForSemester: keeps the asked semester and drops every other", () => {
  const base = parsePennLabsCourse({ id: "CIS-2620", semester: "2026C" })!;
  const rows: CatalogCourseRow[] = [
    base,
    { ...base, catalogCode: "CIS-1200", semester: "2027A" },
    { ...base, catalogCode: "PHYS-0151", semester: "2026C" },
  ];
  assert.deepEqual(rowsForSemester(rows, "2026C").map((r) => r.catalogCode), ["CIS-2620", "PHYS-0151"]);
  assert.deepEqual(rowsForSemester(rows, "2027A").map((r) => r.catalogCode), ["CIS-1200"]);
  assert.deepEqual(rowsForSemester(rows, "2026B"), []);
});

// ---------------------------------------------------------------------
// The "Final exam" sentence (Path@Penn), and where it is stored
// ---------------------------------------------------------------------

const READ_AT = "2026-11-28T15:00:00.000Z"; // 10:00 AM in New York: "read Nov 28"

function sitting(day: string, startHour: number, endHour: number, rooms: string[]): FinalExamSitting {
  return { day, startMinutes: startHour * 60, endMinutes: endHour * 60, rooms };
}

function examRow(catalogCode: string, lectures: string[], bySection: FinalExamsRead["bySection"]): CatalogCourseRow {
  const row: CatalogCourseRow = {
    catalogCode,
    semester: "2026C",
    title: "Course",
    description: "",
    credits: 1,
    prerequisites: "",
    crosslistings: [],
    gradeModes: [],
    attributes: [],
    components: [
      {
        activity: "LEC",
        label: "Lecture",
        sectionCount: lectures.length,
        credits: 1,
        sectionIDs: lectures.map((n) => `${catalogCode}-${n}`),
        meetings: [],
        instructorsBySection: {},
      },
    ],
    source: "penn-labs",
    fetchedAt: "2026-09-07T00:00:00Z",
  };
  return { ...row, finalExams: { readAt: READ_AT, bySection } };
}

const CIS_2400 = examRow("CIS-2400", ["001"], {
  "001": [sitting("2026-12-10", 9, 11, ["CHEM 102", "CHEM 109"])],
});

const MATH_1400 = examRow("MATH-1400", ["001", "002", "003", "004", "005", "601"], {
  "001": [sitting("2026-12-14", 12, 14, ["FAGN AUD"])],
  "002": [sitting("2026-12-14", 12, 14, ["CHEM 102", "MEYH B1"])],
  "003": [sitting("2026-12-14", 12, 14, ["CHEM 102", "MEYH B1"])],
  "004": [sitting("2026-12-14", 12, 14, ["JMHH F85", "JMHH F95"])],
  "005": [sitting("2026-12-14", 12, 14, ["DRLB A1"])],
  "601": [sitting("2026-12-14", 18, 20, ["DRLB 3C6"])],
});

const ECON_0100 = examRow("ECON-0100", ["001", "002", "003", "601"], {
  "001": [],
  "002": [],
  "003": [],
  "601": [sitting("2026-12-14", 18, 20, ["MCNB 150"])],
});

Deno.test("finalExamSentence: the student's own listed section, two rooms joined with 'or'", () => {
  assert.equal(
    finalExamSentence(CIS_2400, new Set<string>(["001", "201"])),
    "Final exam (Path@Penn, read Nov 28): the student's section 001: Thu Dec 10, 9:00–11:00 AM in CHEM 102 or CHEM 109.",
  );
});

Deno.test("finalExamSentence: with no own section, sections sharing a day and time are one sitting with the rooms grouped under it; times are never merged", () => {
  assert.equal(
    finalExamSentence(MATH_1400, new Set<string>()),
    "Final exam (Path@Penn, read Nov 28): "
      + "lecture sections 001, 002, 003, 004, 005: Mon Dec 14, 12:00–2:00 PM, with the room set by section "
      + "(001: FAGN AUD; 002, 003: CHEM 102 or MEYH B1; 004: JMHH F85 or JMHH F95; 005: DRLB A1); "
      + "lecture section 601: Mon Dec 14, 6:00–8:00 PM in DRLB 3C6.",
  );
});

const NOTHING_LISTED = examRow("ECON-0100", ["001", "002"], { "001": [], "002": [] });

Deno.test("finalExamSentence: when the student's lecture lists none but another section lists a sitting, it says so and names that sitting", () => {
  assert.equal(
    finalExamSentence(ECON_0100, new Set<string>(["001"])),
    "Final exam (Path@Penn, read Nov 28): nothing is listed for the student's lecture section 001, "
      + "but other sections list exams: lecture section 601: Mon Dec 14, 6:00–8:00 PM in MCNB 150.",
  );
});

Deno.test("finalExamSentence: 'no final on the Registrar's schedule' only when no section of the course lists anything", () => {
  assert.equal(
    finalExamSentence(NOTHING_LISTED, new Set<string>(["001"])),
    "Final exam (Path@Penn, read Nov 28): no final is on the Registrar's schedule for the student's lecture section 001.",
  );
  assert.equal(
    finalExamSentence(NOTHING_LISTED, new Set<string>()),
    "Final exam (Path@Penn, read Nov 28): no final is on the Registrar's schedule for sections 001, 002.",
  );
  for (const own of [["001"], [], ["601"], ["002", "601"]]) {
    const text = finalExamSentence(ECON_0100, new Set<string>(own))!;
    assert.ok(!text.includes("no final"), text);
  }
});

Deno.test("finalExamSentence: without an own section, the sections listing none follow the sittings as 'nothing is listed'", () => {
  assert.equal(
    finalExamSentence(ECON_0100, new Set<string>()),
    "Final exam (Path@Penn, read Nov 28): lecture section 601: Mon Dec 14, 6:00–8:00 PM in MCNB 150; "
      + "nothing is listed on the Registrar's schedule for lecture sections 001, 002, 003.",
  );
});

Deno.test("finalExamSentence: an own section with a sitting and one with none are both said", () => {
  assert.equal(
    finalExamSentence(ECON_0100, new Set<string>(["002", "601"])),
    "Final exam (Path@Penn, read Nov 28): the student's section 601: Mon Dec 14, 6:00–8:00 PM in MCNB 150; "
      + "nothing is listed on the Registrar's schedule for the student's lecture section 002.",
  );
});

Deno.test("finalExamSentence: an own section the read does not hold falls through to the whole list", () => {
  const text = finalExamSentence(CIS_2400, new Set(["201"]))!;
  assert.ok(text.includes("section 001: Thu Dec 10"), text);
});

Deno.test("finalExamSentence: byte-stable whatever order the sections were stored in, and undefined when never read", () => {
  const reversed: CatalogCourseRow = {
    ...MATH_1400,
    finalExams: {
      readAt: READ_AT,
      bySection: Object.fromEntries(Object.entries(MATH_1400.finalExams!.bySection).reverse()),
    },
  };
  assert.equal(finalExamSentence(reversed, new Set()), finalExamSentence(MATH_1400, new Set<string>()));
  assert.equal(finalExamSentence({ ...MATH_1400, finalExams: undefined }, new Set()), undefined);
});

Deno.test("finalExamSentence: at most six sittings, then 'and N more sittings'", () => {
  const bySection: FinalExamsRead["bySection"] = {};
  for (let i = 1; i <= 8; i += 1) {
    bySection[String(i).padStart(3, "0")] = [sitting(`2026-12-${String(10 + i).padStart(2, "0")}`, 12, 14, [`ROOM ${i}`])];
  }
  const text = finalExamSentence(examRow("ABCD-1000", Object.keys(bySection), bySection), new Set<string>())!;
  assert.ok(text.includes("section 006:"), text);
  assert.ok(!text.includes("section 007:"), text);
  assert.ok(text.includes("and 2 more sittings"), text);
});

Deno.test("finalExamSentence: room groups under one sitting are capped at eight and section lists at six, each cut marked", () => {
  const bySection: FinalExamsRead["bySection"] = {};
  for (let i = 1; i <= 10; i += 1) {
    bySection[String(i).padStart(3, "0")] = [sitting("2026-12-14", 12, 14, [`ROOM ${i}`])];
  }
  const text = finalExamSentence(examRow("ABCD-1000", Object.keys(bySection), bySection), new Set<string>())!;
  assert.ok(text.startsWith("Final exam (Path@Penn, read Nov 28): lecture sections 001, 002, 003, 004, 005, 006, …: Mon Dec 14, 12:00–2:00 PM, with the room set by section ("), text);
  assert.ok(text.includes("008: ROOM 8; …)"), text);
  assert.ok(!text.includes("ROOM 9"), text);
});

Deno.test("structureBlock: the Final exam sentence appears only with finalExams: true", () => {
  const without = structureBlock([CIS_2400]);
  assert.ok(!without.includes("Final exam"), without);
  const withOption = structureBlock([CIS_2400], { finalExams: true, ownSectionsByCatalogCode: { "CIS-2400": ["001"] } });
  assert.ok(withOption.includes("Final exam (Path@Penn, read Nov 28): the student's section 001:"), withOption);
  // A row that was never read adds nothing, with the option on.
  assert.ok(!structureBlock([{ ...CIS_2400, finalExams: undefined }], { finalExams: true }).includes("Final exam"));
  // Byte-stable.
  assert.equal(structureBlock([MATH_1400], { finalExams: true }), structureBlock([MATH_1400], { finalExams: true }));
});

Deno.test("final exams survive the jsonb round trip, and their absence is not a legacy row", () => {
  const stored = withFinalExams({ ...CIS_2400, finalExams: undefined }, CIS_2400.finalExams);
  assert.deepEqual(stored.finalExams, CIS_2400.finalExams);
  // What Postgres hands back: the components as plain json.
  const dbRow: CatalogCourseDBRow = {
    catalog_code: "CIS-2400",
    semester: "2026C",
    title: "Course",
    description: "",
    credits: 1,
    prerequisites: "",
    crosslistings: [],
    grade_modes: [],
    attributes: [],
    components: JSON.parse(JSON.stringify(stored.components)),
    source: "penn-labs",
    fetched_at: "2026-09-07T00:00:00Z",
    syllabus_url: null,
  };
  const row = dbRowToCatalogRow(dbRow);
  assert.deepEqual(row.finalExams, CIS_2400.finalExams);
  assert.equal(row.componentsLackMeetings, false);
  assert.equal(row.componentsLackSectionDetails, false);

  // A row written before any exam read: no key anywhere, still not legacy.
  const plain = dbRowToCatalogRow({ ...dbRow, components: JSON.parse(JSON.stringify(CIS_2400.components)) });
  assert.equal(plain.finalExams, undefined);
  assert.equal(plain.componentsLackSectionDetails, false);

  // Garbage in the stored key is dropped, not thrown on.
  const garbage = dbRowToCatalogRow({
    ...dbRow,
    components: [{ ...JSON.parse(JSON.stringify(CIS_2400.components[0])), finalExams: { readAt: 7, bySection: "x" } }],
  });
  assert.equal(garbage.finalExams, undefined);
});

Deno.test("catalogEntryWire: finalExams is added only when read, one entry per sitting, listed-none apart", () => {
  assert.equal(catalogEntryWire({ ...ECON_0100, finalExams: undefined }, "c1").finalExams, undefined);
  const wire = catalogEntryWire(ECON_0100, "c1");
  assert.deepEqual(wire.finalExams, {
    readAt: READ_AT,
    sections: [{ section: "601", day: "2026-12-14", startMinutes: 18 * 60, endMinutes: 20 * 60, rooms: ["MCNB 150"] }],
    listedNone: ["001", "002", "003"],
  });
  // The existing wire fields are unchanged.
  assert.equal(wire.courseID, "c1");
  assert.equal(wire.catalogCode, "ECON-0100");
});

Deno.test("a remembered failed attempt survives the jsonb round trip, is not a read, and renders nothing", () => {
  const attempted = withFinalExamsAttempt({ ...CIS_2400, finalExams: undefined }, { at: "2026-11-28T15:00:00.000Z", noSections: true });
  const row = dbRowToCatalogRow({
    catalog_code: "CIS-2400",
    semester: "2026C",
    title: "Course",
    description: "",
    credits: 1,
    prerequisites: "",
    crosslistings: [],
    grade_modes: [],
    attributes: [],
    components: JSON.parse(JSON.stringify(attempted.components)),
    source: "penn-labs",
    fetched_at: "2026-09-07T00:00:00Z",
    syllabus_url: null,
  });
  assert.deepEqual(row.finalExamsAttempt, { at: "2026-11-28T15:00:00.000Z", noSections: true });
  assert.equal(row.finalExams, undefined);
  assert.equal(row.componentsLackSectionDetails, false);
  assert.ok(!structureBlock([row], { finalExams: true }).includes("Final exam"));
});
