// Tests for supabase/functions/_shared/finalExams.ts and pennCalendar.ts.
// No network: `fetchFinalExams` is driven by a fake `fetch` that answers
// from the real (trimmed) Path@Penn responses saved in
// test/fixtures/path-final-exams/, read the way the other tests read
// test/fixtures (`deno task test` allows --allow-read=test/fixtures).
import { strict as assert } from "node:assert";
import {
  fetchFinalExams,
  finalExamsAttemptBlocks,
  finalExamsAttemptFromComponents,
  finalExamsDue,
  finalExamsFromComponents,
  finalExamsNeedRefresh,
  normalizeFinalExamsAttempt,
  normalizeFinalExamsRead,
  parseExamTimeHTML,
  pathSrcdb,
  pickFinalExamReads,
  withFinalExams,
  withFinalExamsAttempt,
  type FinalExamsAttempt,
  type FinalExamsRead,
} from "../supabase/functions/_shared/finalExams.ts";
import { finalExamRulesText } from "../supabase/functions/_shared/pennCalendar.ts";
import { finalExamSentence, type CatalogCourseRow } from "../supabase/functions/_shared/catalog.ts";

const FIXTURE_DIR = new URL("./fixtures/path-final-exams/", import.meta.url);

async function loadFixture(name: string): Promise<any> {
  return JSON.parse(await Deno.readTextFile(new URL(name, FIXTURE_DIR)));
}

interface FakePath {
  fetchImpl: typeof fetch;
  calls: { route: string; body: any }[];
  maxInFlight: () => number;
}

/** A fake Path@Penn: `search` answers the saved search for the keyword's
 *  course, `details` answers the saved detail for the CRN (the real API
 *  answers one object; the fixtures aggregate them by CRN), and an unknown
 *  CRN answers the real `{"fatal":"result is null"}` with HTTP 200.
 *  `overrides` swaps the answer for a CRN (a Response, or a thrown error). */
async function fakePath(overrides: Record<string, () => Response | Promise<Response>> = {}): Promise<FakePath> {
  const searches: Record<string, any> = {};
  const details: Record<string, any> = {};
  for (const course of ["CIS-2400", "MATH-1400", "ECON-0100", "CIS-1600"]) {
    searches[course.replace("-", " ")] = await loadFixture(`search-${course}.json`);
    Object.assign(details, await loadFixture(`details-${course}.json`));
  }
  const nullAnswer = await loadFixture("details-null.json");
  const calls: { route: string; body: any }[] = [];
  let inFlight = 0;
  let peak = 0;
  const fetchImpl: typeof fetch = async (input, init) => {
    const url = new URL(String(input));
    assert.equal(url.origin + url.pathname, "https://courses.upenn.edu/api/");
    assert.equal(url.searchParams.get("page"), "fose");
    assert.equal(init?.method, "POST");
    const headers = new Headers(init?.headers);
    assert.equal(headers.get("Content-Type"), "application/json");
    assert.ok(headers.get("User-Agent")?.startsWith("LowHangingFruit/1"));
    const route = url.searchParams.get("route") ?? "";
    const body = JSON.parse(String(init?.body));
    calls.push({ route, body });
    inFlight += 1;
    peak = Math.max(peak, inFlight);
    try {
      // Yield so concurrent workers genuinely overlap.
      await new Promise((resolve) => setTimeout(resolve, 1));
      if (route === "search") {
        const keyword = body.criteria[0].value as string;
        const result = searches[keyword];
        return result === undefined
          ? new Response(JSON.stringify({ srcdb: body.other.srcdb, count: 0, results: [] }))
          : new Response(JSON.stringify(result));
      }
      const crn = String(body.key).replace("crn:", "");
      const override = overrides[crn];
      if (override !== undefined) return await override();
      return new Response(JSON.stringify(details[crn] ?? nullAnswer));
    } finally {
      inFlight -= 1;
    }
  };
  return { fetchImpl, calls, maxInFlight: () => peak };
}

const FIXED_NOW = () => new Date("2026-11-28T15:00:00.000Z");

// ---------------------------------------------------------------------
// pathSrcdb
// ---------------------------------------------------------------------

Deno.test("pathSrcdb: A, B and C map to 10, 20 and 30", () => {
  assert.equal(pathSrcdb("2026C"), "202630");
  assert.equal(pathSrcdb("2027A"), "202710");
  assert.equal(pathSrcdb("2027B"), "202720");
});

Deno.test("pathSrcdb: anything that is not a Penn Labs semester code is undefined", () => {
  assert.equal(pathSrcdb("2026D"), undefined);
  assert.equal(pathSrcdb("current"), undefined);
  assert.equal(pathSrcdb(""), undefined);
  assert.equal(pathSrcdb("202630"), undefined);
});

// ---------------------------------------------------------------------
// parseExamTimeHTML
// ---------------------------------------------------------------------

Deno.test("parseExamTimeHTML: CIS 2400's two paragraphs (two rooms, one time) are one sitting with both rooms", async () => {
  const details = await loadFixture("details-CIS-2400.json");
  const sittings = parseExamTimeHTML(details["61720"].exam_time);
  assert.deepEqual(sittings, [
    { day: "2026-12-10", startMinutes: 9 * 60, endMinutes: 11 * 60, rooms: ["CHEM 102", "CHEM 109"] },
  ]);
});

Deno.test("parseExamTimeHTML: an evening exam parses as pm, 12pm as noon", async () => {
  const details = await loadFixture("details-MATH-1400.json");
  assert.deepEqual(parseExamTimeHTML(details["64925"].exam_time), [
    { day: "2026-12-14", startMinutes: 18 * 60, endMinutes: 20 * 60, rooms: ["DRLB 3C6"] },
  ]);
  assert.deepEqual(parseExamTimeHTML(details["63128"].exam_time), [
    { day: "2026-12-14", startMinutes: 12 * 60, endMinutes: 14 * 60, rooms: ["FAGN AUD"] },
  ]);
});

Deno.test("parseExamTimeHTML: every non-empty exam_time in every fixture parses to at least one sitting", async () => {
  let seen = 0;
  for (const course of ["CIS-2400", "MATH-1400", "ECON-0100", "CIS-1600"]) {
    const details = await loadFixture(`details-${course}.json`);
    for (const entry of Object.values<any>(details)) {
      if (entry.exam_time === "") {
        assert.deepEqual(parseExamTimeHTML(entry.exam_time), []);
        continue;
      }
      seen += 1;
      const sittings = parseExamTimeHTML(entry.exam_time);
      assert.ok(sittings.length >= 1, entry.exam_time);
      for (const sitting of sittings) {
        assert.match(sitting.day, /^2026-12-\d\d$/);
        assert.ok(sitting.endMinutes > sitting.startMinutes);
        assert.ok(sitting.rooms.every((room) => /^[A-Z]{3,5} [A-Z0-9]+$/.test(room)), sitting.rooms.join(","));
      }
    }
  }
  assert.ok(seen > 30);
});

Deno.test("parseExamTimeHTML: a paragraph with a different time is its own sitting; rooms are deduped in order", () => {
  const html = "<p>Monday, December 14, 2026: 9:00am to 11:00am in <a href=\"x\">A 1</a></p>"
    + "<p>Monday, December 14, 2026: 9:00am to 11:00am in <a href=\"x\">B 2</a></p>"
    + "<p>Monday, December 14, 2026: 9:00am to 11:00am in <a href=\"x\">A 1</a></p>"
    + "<p>Tuesday, December 15, 2026: 1:30pm to 3:30pm in C 3</p>";
  assert.deepEqual(parseExamTimeHTML(html), [
    { day: "2026-12-14", startMinutes: 540, endMinutes: 660, rooms: ["A 1", "B 2"] },
    { day: "2026-12-15", startMinutes: 13 * 60 + 30, endMinutes: 15 * 60 + 30, rooms: ["C 3"] },
  ]);
});

Deno.test("parseExamTimeHTML: a paragraph with no room gives rooms []", () => {
  assert.deepEqual(parseExamTimeHTML("<p>Friday, December 11, 2026: 12:00pm to 2:00pm</p>"), [
    { day: "2026-12-11", startMinutes: 720, endMinutes: 840, rooms: [] },
  ]);
});

Deno.test("parseExamTimeHTML: &amp; and &nbsp; are decoded, markup and extra whitespace are dropped", () => {
  const html = "<p>Friday,&nbsp;December 11, 2026:  12:00pm to 2:00pm in <a href=\"x\">COLL&nbsp;200 &amp; 201</a></p>";
  assert.deepEqual(parseExamTimeHTML(html), [
    { day: "2026-12-11", startMinutes: 720, endMinutes: 840, rooms: ["COLL 200 & 201"] },
  ]);
});

Deno.test("parseExamTimeHTML: a paragraph that does not parse is skipped, never guessed; its neighbours still parse", () => {
  const html = "<p>Exam to be announced by the instructor</p>"
    + "<p>Monday, December 14, 2026: 12:00pm to 2:00pm in A 1</p>"
    + "<p>Monday, February 30, 2026: 12:00pm to 2:00pm in B 2</p>"
    + "<p>Monday, December 14, 2026: 2:00pm to 12:00pm in C 3</p>"
    + "<p>Monday, December 14, 2026: 13:00pm to 2:00pm in D 4</p>";
  assert.deepEqual(parseExamTimeHTML(html), [
    { day: "2026-12-14", startMinutes: 720, endMinutes: 840, rooms: ["A 1"] },
  ]);
});

Deno.test("parseExamTimeHTML: empty, whitespace, non-string and fatal-shaped input are []", () => {
  assert.deepEqual(parseExamTimeHTML(""), []);
  assert.deepEqual(parseExamTimeHTML("   "), []);
  assert.deepEqual(parseExamTimeHTML(undefined), []);
  assert.deepEqual(parseExamTimeHTML(null), []);
  assert.deepEqual(parseExamTimeHTML(42), []);
  assert.deepEqual(parseExamTimeHTML({ fatal: "result is null" }), []);
});

// ---------------------------------------------------------------------
// fetchFinalExams
// ---------------------------------------------------------------------

Deno.test("fetchFinalExams: CIS 2400 keeps only the exact code, reads the lecture first, and then its recitations as listed-none", async () => {
  const fake = await fakePath();
  const read = await fetchFinalExams({
    catalogCode: "CIS-2400",
    semester: "2026C",
    fetchImpl: fake.fetchImpl,
    timeoutMs: 1000,
    now: FIXED_NOW,
  });
  assert.ok(read);
  assert.equal(read.readAt, "2026-11-28T15:00:00.000Z");
  // The lecture and its nine recitations; CIS 1905, 4600 and 5710 (other
  // courses the keyword search also returns) are not ours.
  assert.equal(Object.keys(read.bySection).length, 10);
  assert.deepEqual(read.bySection["001"][0].rooms, ["CHEM 102", "CHEM 109"]);
  assert.deepEqual(read.bySection["201"], []);

  const search = fake.calls[0];
  assert.equal(search.route, "search");
  assert.deepEqual(search.body, { other: { srcdb: "202630" }, criteria: [{ field: "keyword", value: "CIS 2400" }] });
  const detailCalls = fake.calls.filter((call) => call.route === "details");
  assert.equal(detailCalls.length, 10);
  assert.deepEqual(detailCalls[0].body, {
    group: "code:CIS 2400",
    key: "crn:61720",
    srcdb: "202630",
    matched: "crn:61720",
  });
});

Deno.test("fetchFinalExams: MATH 1400 reads its six lectures first and then the 22 recitations, four requests at a time at most", async () => {
  const fake = await fakePath();
  const read = await fetchFinalExams({ catalogCode: "MATH-1400", semester: "2026C", fetchImpl: fake.fetchImpl, timeoutMs: 1000 });
  assert.ok(read);
  assert.equal(Object.keys(read.bySection).length, 28);
  assert.deepEqual(read.bySection["002"][0].rooms, ["CHEM 102", "MEYH B1"]);
  assert.equal(read.bySection["601"][0].startMinutes, 18 * 60);
  const detailCalls = fake.calls.filter((call) => call.route === "details");
  assert.equal(detailCalls.length, 28);
  const firstSix = detailCalls.slice(0, 6).map((call) => call.body.key).sort();
  assert.deepEqual(firstSix, ["crn:63128", "crn:63130", "crn:63131", "crn:63132", "crn:64925", "crn:89085"]);
  assert.ok(fake.maxInFlight() <= 4, `peak ${fake.maxInFlight()}`);
});

Deno.test("fetchFinalExams: ECON 0100's lectures list none ([]) while every recitation lists the Friday exam in its own room", async () => {
  const fake = await fakePath();
  const read = await fetchFinalExams({ catalogCode: "ECON-0100", semester: "2026C", fetchImpl: fake.fetchImpl, timeoutMs: 1000 });
  assert.ok(read);
  assert.equal(Object.keys(read.bySection).length, 31);
  for (const lecture of ["001", "002", "003"]) assert.deepEqual(read.bySection[lecture], []);
  assert.equal(read.bySection["601"][0].day, "2026-12-14");
  assert.deepEqual(read.bySection["601"][0].rooms, ["MCNB 150"]);
  const recitations = Object.entries(read.bySection).filter(([section]) => section.startsWith("2"));
  assert.equal(recitations.length, 27);
  for (const [section, sittings] of recitations) {
    assert.equal(sittings.length, 1, section);
    assert.equal(sittings[0].day, "2026-12-11", section);
    assert.equal(sittings[0].startMinutes, 12 * 60, section);
    assert.equal(sittings[0].rooms.length, 1, section);
  }
  assert.deepEqual(read.bySection["201"][0].rooms, ["MEYH B1"]);
  assert.deepEqual(read.bySection["202"][0].rooms, ["LLAB 10"]);
});

Deno.test("ECON 0100 end to end: the sentence for the student's lecture 001 names the recitation sitting and never claims there is no final", async () => {
  const fake = await fakePath();
  const read = await fetchFinalExams({
    catalogCode: "ECON-0100",
    semester: "2026C",
    fetchImpl: fake.fetchImpl,
    timeoutMs: 1000,
    now: FIXED_NOW,
  });
  assert.ok(read);
  const search = await loadFixture("search-ECON-0100.json");
  const ours = search.results.filter((r: any) => r.code === "ECON 0100");
  const component = (activity: string, label: string, schd: string) => {
    const ids = ours.filter((r: any) => r.schd === schd).map((r: any) => `ECON-0100-${r.no}`);
    return { activity, label, sectionCount: ids.length, credits: 1, sectionIDs: ids, meetings: [], instructorsBySection: {} };
  };
  const row = withFinalExams({
    catalogCode: "ECON-0100",
    semester: "2026C",
    title: "Intro Microeconomics",
    description: "",
    credits: 1,
    prerequisites: "",
    crosslistings: [],
    gradeModes: [],
    attributes: [],
    components: [component("LEC", "Lecture", "LEC"), component("REC", "Recitation", "REC")],
    source: "penn-labs",
    fetchedAt: "2026-09-07T00:00:00Z",
  }, read);
  const text = finalExamSentence(row, new Set<string>(["001"]))!;
  assert.ok(text.startsWith("Final exam (Path@Penn, read Nov 28): nothing is listed for the student's lecture section 001, but other sections list exams: "), text);
  assert.ok(text.includes("recitation sections 201, 202, 203, 204, 205, 206, …: Fri Dec 11, 12:00–2:00 PM, with the room set by section ("), text);
  assert.ok(text.includes("(201, 204, 206, 210, 212, 215, …: MEYH B1; 202, 203, 218: LLAB 10; 205, 208, 216, 224, 226, 228: JMHH G06; "), text);
  assert.ok(text.includes("; 209, 213, 214, 217, 222: COHN G17); "), text);
  assert.ok(text.endsWith("(the student's recitation section is not known here)."), text);
  assert.ok(text.includes("lecture section 601: Mon Dec 14, 6:00–8:00 PM in MCNB 150"), text);
  assert.ok(!text.includes("no final"), text);
  assert.ok(text.length < 1200, `${text.length}`);
});

Deno.test("fetchFinalExams: maxSections caps the details requests", async () => {
  const fake = await fakePath();
  const read = await fetchFinalExams({
    catalogCode: "MATH-1400",
    semester: "2026C",
    fetchImpl: fake.fetchImpl,
    timeoutMs: 1000,
    maxSections: 2,
  });
  assert.ok(read);
  assert.deepEqual(Object.keys(read.bySection).sort(), ["001", "002"]);
  assert.equal(fake.calls.filter((call) => call.route === "details").length, 2);
});

Deno.test("fetchFinalExams: a section whose details fail, time out or answer fatal is omitted, an empty one is []", async () => {
  // MATH 1400: 001 answers HTTP 500, 002 answers fatal, 003 never settles,
  // 004 answers a body that is not JSON, 005 answers an empty exam_time.
  const emptyExam = { code: "MATH 1400", section: "005", crn: "89085", exam_time: "" };
  const fake = await fakePath({
    "63128": () => new Response("boom", { status: 500 }),
    "63130": () => new Response(JSON.stringify({ fatal: "result is null" })),
    "63131": () =>
      new Promise<Response>(() => {
        /* never settles; the per-request abort cannot reach it, so the fake below races it */
      }),
    "63132": () => new Response("<html>not json</html>"),
    "89085": () => new Response(JSON.stringify(emptyExam)),
  });
  // The never-settling override ignores the abort signal, so wrap the fake
  // to make an aborted request reject, as a real fetch does.
  const abortable: typeof fetch = (input, init) =>
    new Promise<Response>((resolve, reject) => {
      init?.signal?.addEventListener("abort", () => reject(new DOMException("Aborted", "AbortError")));
      fake.fetchImpl(input, init).then(resolve, reject);
    });
  const read = await fetchFinalExams({ catalogCode: "MATH-1400", semester: "2026C", fetchImpl: abortable, timeoutMs: 50 });
  assert.ok(read);
  for (const omitted of ["001", "002", "003", "004"]) assert.equal(omitted in read.bySection, false, omitted);
  assert.deepEqual(read.bySection["005"], []);
  assert.equal(read.bySection["601"].length, 1);
  assert.deepEqual(read.bySection["201"], []);
});

Deno.test("fetchFinalExams: a thrown details error omits that section and never throws", async () => {
  const fake = await fakePath({
    "89440": () => {
      throw new Error("network down");
    },
  });
  const read = await fetchFinalExams({ catalogCode: "CIS-1600", semester: "2026C", fetchImpl: fake.fetchImpl, timeoutMs: 1000 });
  assert.ok(read);
  assert.equal("001" in read.bySection, false);
  assert.equal(read.bySection["002"].length, 1);
});

Deno.test("fetchFinalExams: undefined when the search fails, finds nothing, or finds only other courses", async () => {
  const failing: typeof fetch = async () => new Response("no", { status: 503 });
  assert.equal(await fetchFinalExams({ catalogCode: "CIS-2400", semester: "2026C", fetchImpl: failing, timeoutMs: 100 }), undefined);

  const throwing: typeof fetch = async () => {
    throw new Error("offline");
  };
  assert.equal(await fetchFinalExams({ catalogCode: "CIS-2400", semester: "2026C", fetchImpl: throwing, timeoutMs: 100 }), undefined);

  const fake = await fakePath();
  // The fake answers an empty result list for a course it has no search for.
  assert.equal(await fetchFinalExams({ catalogCode: "HIST-0001", semester: "2026C", fetchImpl: fake.fetchImpl, timeoutMs: 100 }), undefined);

  const otherCourses: typeof fetch = async () =>
    new Response(JSON.stringify({ results: [{ code: "CIS 1905", crn: "1", no: "001", schd: "LEC", isCancelled: "" }] }));
  assert.equal(await fetchFinalExams({ catalogCode: "CIS-2400", semester: "2026C", fetchImpl: otherCourses, timeoutMs: 100 }), undefined);

  assert.equal(await fetchFinalExams({ catalogCode: "CIS-2400", semester: "bogus", fetchImpl: failing, timeoutMs: 100 }), undefined);
});

Deno.test("fetchFinalExams: a search that never settles times out to undefined", async () => {
  const fetchImpl: typeof fetch = (_input, init) =>
    new Promise((_resolve, reject) => {
      init?.signal?.addEventListener("abort", () => reject(new DOMException("Aborted", "AbortError")));
    });
  assert.equal(await fetchFinalExams({ catalogCode: "CIS-2400", semester: "2026C", fetchImpl, timeoutMs: 10 }), undefined);
});

Deno.test("fetchFinalExams: cancelled sections are skipped, and a course of only recitations falls back to reading them", async () => {
  const bodies: any[] = [];
  const fetchImpl: typeof fetch = async (_input, init) => {
    const body = JSON.parse(String(init?.body));
    bodies.push(body);
    if (body.criteria !== undefined) {
      return new Response(JSON.stringify({
        results: [
          { code: "ABCD 1000", crn: "10", no: "001", schd: "LEC", isCancelled: "1" },
          { code: "ABCD 1000", crn: "11", no: "201", schd: "REC", isCancelled: "" },
          { code: "ABCD 1000", crn: "12", no: "202", schd: "LAB", isCancelled: "" },
        ],
      }));
    }
    return new Response(JSON.stringify({ exam_time: "<p>Monday, December 14, 2026: 12:00pm to 2:00pm in A 1</p>" }));
  };
  const read = await fetchFinalExams({ catalogCode: "ABCD-1000", semester: "2026C", fetchImpl, timeoutMs: 100 });
  assert.ok(read);
  assert.deepEqual(Object.keys(read.bySection).sort(), ["201", "202"]);
});

// ---------------------------------------------------------------------
// finalExamsNeedRefresh
// ---------------------------------------------------------------------

function readAt(iso: string): FinalExamsRead {
  return { readAt: iso, bySection: { "001": [] } };
}

Deno.test("finalExamsNeedRefresh: never read is always true, in or out of season", () => {
  assert.equal(finalExamsNeedRefresh(undefined, new Date("2026-12-01T17:00:00Z")), true);
  assert.equal(finalExamsNeedRefresh(undefined, new Date("2026-07-01T17:00:00Z")), true);
});

Deno.test("finalExamsNeedRefresh: in season, older than 12 hours is true and younger is false", () => {
  const now = new Date("2026-12-01T17:00:00Z");
  assert.equal(finalExamsNeedRefresh(readAt("2026-12-01T05:00:01Z"), now), false);
  assert.equal(finalExamsNeedRefresh(readAt("2026-12-01T04:59:59Z"), now), true);
  assert.equal(finalExamsNeedRefresh(readAt("garbage"), now), true);
});

Deno.test("finalExamsNeedRefresh: out of season, an old read is kept", () => {
  const old = readAt("2026-01-01T00:00:00Z");
  assert.equal(finalExamsNeedRefresh(old, new Date("2026-07-01T17:00:00Z")), false);
  assert.equal(finalExamsNeedRefresh(old, new Date("2027-01-15T17:00:00Z")), false);
});

Deno.test("finalExamsNeedRefresh: the season's edges, by New York date (Sep 20 - Dec 20, Feb 15 - May 20)", () => {
  const old = readAt("2000-01-01T00:00:00Z");
  const at = (iso: string) => finalExamsNeedRefresh(old, new Date(iso));
  assert.equal(at("2026-09-19T16:00:00Z"), false);
  assert.equal(at("2026-09-20T16:00:00Z"), true);
  assert.equal(at("2026-12-20T16:00:00Z"), true);
  assert.equal(at("2026-12-21T16:00:00Z"), false);
  assert.equal(at("2027-02-14T16:00:00Z"), false);
  assert.equal(at("2027-02-15T16:00:00Z"), true);
  assert.equal(at("2027-05-20T16:00:00Z"), true);
  assert.equal(at("2027-05-21T16:00:00Z"), false);
  // 02:00 UTC on Dec 21 is still the evening of Dec 20 in New York.
  assert.equal(at("2026-12-21T02:00:00Z"), true);
});

// ---------------------------------------------------------------------
// Storage helpers: components jsonb
// ---------------------------------------------------------------------

const ROW: CatalogCourseRow = {
  catalogCode: "MATH-1400",
  semester: "2026C",
  title: "Calculus",
  description: "",
  credits: 1,
  prerequisites: "",
  crosslistings: [],
  gradeModes: [],
  attributes: [],
  components: [
    { activity: "LEC", label: "Lecture", sectionCount: 2, credits: 1, sectionIDs: ["MATH-1400-001", "MATH-1400-002"], meetings: [], instructorsBySection: {} },
    { activity: "REC", label: "Recitation", sectionCount: 1, credits: 0, sectionIDs: ["MATH-1400-201"], meetings: [], instructorsBySection: {} },
  ],
  source: "penn-labs",
  fetchedAt: "2026-09-07T00:00:00Z",
};

const READ: FinalExamsRead = {
  readAt: "2026-11-28T15:00:00.000Z",
  bySection: {
    "001": [{ day: "2026-12-14", startMinutes: 720, endMinutes: 840, rooms: ["FAGN AUD"] }],
    "002": [],
    "999": [{ day: "2026-12-14", startMinutes: 720, endMinutes: 840, rooms: ["NOWHERE 1"] }],
  },
};

Deno.test("withFinalExams: each component keeps only its own sections; a section no component lists is dropped", () => {
  const withExams = withFinalExams(ROW, READ);
  assert.deepEqual(Object.keys(withExams.components[0].finalExams!.bySection).sort(), ["001", "002"]);
  assert.equal(withExams.components[1].finalExams, undefined);
  assert.deepEqual(Object.keys(withExams.finalExams!.bySection).sort(), ["001", "002"]);
  assert.equal(withExams.finalExams!.readAt, READ.readAt);
  // The input row is untouched.
  assert.equal(ROW.components[0].finalExams, undefined);
});

Deno.test("withFinalExams: undefined clears, and nothing matching leaves the row without a read", () => {
  const cleared = withFinalExams(withFinalExams(ROW, READ), undefined);
  assert.equal(cleared.finalExams, undefined);
  assert.equal(cleared.components[0].finalExams, undefined);
  const unmatched = withFinalExams(ROW, { readAt: READ.readAt, bySection: { "777": [] } });
  assert.equal(unmatched.finalExams, undefined);
});

Deno.test("finalExamsFromComponents: merges components and takes the earliest readAt", () => {
  const merged = finalExamsFromComponents([
    { ...ROW.components[0], finalExams: { readAt: "2026-11-28T10:00:00Z", bySection: { "001": [] } } },
    { ...ROW.components[1], finalExams: { readAt: "2026-11-27T10:00:00Z", bySection: { "201": [] } } },
  ]);
  assert.equal(merged?.readAt, "2026-11-27T10:00:00Z");
  assert.deepEqual(Object.keys(merged!.bySection).sort(), ["001", "201"]);
  assert.equal(finalExamsFromComponents(ROW.components), undefined);
});

Deno.test("normalizeFinalExamsRead: drops malformed parts, keeps [] sections, and rejects non-objects", () => {
  assert.equal(normalizeFinalExamsRead(undefined), undefined);
  assert.equal(normalizeFinalExamsRead("x"), undefined);
  assert.equal(normalizeFinalExamsRead([]), undefined);
  assert.equal(normalizeFinalExamsRead({ readAt: 5, bySection: {} }), undefined);
  assert.equal(normalizeFinalExamsRead({ readAt: "x", bySection: { a: "nope" } }), undefined);
  const read = normalizeFinalExamsRead({
    readAt: "2026-11-28T15:00:00Z",
    bySection: {
      "001": [{ day: "2026-12-10", startMinutes: 540, endMinutes: 660, rooms: ["A 1", 7] }, { day: 5 }],
      "002": [],
      "003": "bad",
    },
  });
  assert.deepEqual(read, {
    readAt: "2026-11-28T15:00:00Z",
    bySection: { "001": [{ day: "2026-12-10", startMinutes: 540, endMinutes: 660, rooms: ["A 1"] }], "002": [] },
  });
});

// ---------------------------------------------------------------------
// pennCalendar
// ---------------------------------------------------------------------

Deno.test("finalExamRulesText: 2026C carries its dates and the real rule; an unknown semester keeps the rules without dates", () => {
  const fall = finalExamRulesText("2026C");
  assert.ok(fall.includes("December 10"));
  assert.ok(fall.includes("December 17"));
  assert.ok(fall.includes("December 8 and 9"));
  assert.ok(fall.includes("January 21 through 27, 2027"));
  assert.ok(fall.includes("more than two final examinations in one calendar day"));
  assert.ok(!fall.includes("three"));
  const other = finalExamRulesText("2031A");
  assert.ok(!other.includes("December"));
  assert.ok(other.includes("more than two final examinations in one calendar day"));
  assert.equal(finalExamRulesText("2026C"), fall);
});

// ---------------------------------------------------------------------
// Merging a partial read; remembering a failed attempt; fair slots
// ---------------------------------------------------------------------

Deno.test("withFinalExams: a partial read is merged over the previous one; omitted sections keep their value, readAt is the new read's", () => {
  const previous = withFinalExams(ROW, READ);
  const partial: FinalExamsRead = {
    readAt: "2026-11-29T03:00:00.000Z",
    bySection: { "001": [{ day: "2026-12-15", startMinutes: 600, endMinutes: 720, rooms: ["NEW 1"] }] },
  };
  const merged = withFinalExams(previous, partial);
  assert.equal(merged.finalExams!.readAt, "2026-11-29T03:00:00.000Z");
  assert.deepEqual(merged.finalExams!.bySection["001"], partial.bySection["001"]);
  // 002 was not in the new read (its request failed): still the old [].
  assert.deepEqual(merged.finalExams!.bySection["002"], []);
  // Every component that holds sections carries the new readAt.
  assert.equal(merged.components[0].finalExams!.readAt, "2026-11-29T03:00:00.000Z");
});

Deno.test("withFinalExamsAttempt: remembers an attempt without making a read, and a stored read clears it", () => {
  const attempt: FinalExamsAttempt = { at: "2026-11-28T15:00:00.000Z", noSections: true };
  const attempted = withFinalExamsAttempt(ROW, attempt);
  assert.deepEqual(attempted.finalExamsAttempt, attempt);
  assert.equal(attempted.finalExams, undefined);
  assert.equal(finalExamsFromComponents(attempted.components), undefined);
  assert.deepEqual(finalExamsAttemptFromComponents(attempted.components), attempt);
  // An attempt beside an existing read leaves the read alone.
  const both = withFinalExamsAttempt(withFinalExams(ROW, READ), attempt);
  assert.deepEqual(both.finalExams, withFinalExams(ROW, READ).finalExams);
  // A stored read clears the attempt.
  const read = withFinalExams(attempted, READ);
  assert.equal(read.finalExamsAttempt, undefined);
  assert.equal(finalExamsAttemptFromComponents(read.components), undefined);
});

Deno.test("normalizeFinalExamsAttempt: keeps a usable attempt, rejects the rest", () => {
  assert.deepEqual(normalizeFinalExamsAttempt({ at: "2026-11-28T15:00:00Z", noSections: true }), { at: "2026-11-28T15:00:00Z", noSections: true });
  assert.deepEqual(normalizeFinalExamsAttempt({ at: "2026-11-28T15:00:00Z" }), { at: "2026-11-28T15:00:00Z", noSections: false });
  assert.equal(normalizeFinalExamsAttempt({ at: 5 }), undefined);
  assert.equal(normalizeFinalExamsAttempt("x"), undefined);
  assert.equal(normalizeFinalExamsAttempt(undefined), undefined);
});

Deno.test("finalExamsAttemptBlocks: 24 hours after a no-section answer, one hour after any other failure", () => {
  const at = "2026-12-01T12:00:00.000Z";
  const hours = (n: number) => new Date(Date.parse(at) + n * 3600 * 1000);
  assert.equal(finalExamsAttemptBlocks(undefined, hours(0)), false);
  assert.equal(finalExamsAttemptBlocks({ at, noSections: true }, hours(23.9)), true);
  assert.equal(finalExamsAttemptBlocks({ at, noSections: true }, hours(24)), false);
  assert.equal(finalExamsAttemptBlocks({ at, noSections: false }, hours(0.9)), true);
  assert.equal(finalExamsAttemptBlocks({ at, noSections: false }, hours(1)), false);
  assert.equal(finalExamsAttemptBlocks({ at: "garbage", noSections: true }, hours(0)), false);
});

Deno.test("finalExamsDue: the refresh rule and the attempt cooldown both have to allow it", () => {
  const now = new Date("2026-12-01T17:00:00Z");
  const recent: FinalExamsAttempt = { at: "2026-12-01T16:30:00Z", noSections: false };
  assert.equal(finalExamsDue(undefined, undefined, now), true);
  assert.equal(finalExamsDue(undefined, recent, now), false);
  assert.equal(finalExamsDue(readAt("2026-12-01T10:00:00Z"), undefined, now), false);
  assert.equal(finalExamsDue(readAt("2026-11-30T10:00:00Z"), undefined, now), true);
  assert.equal(finalExamsDue(readAt("2026-11-30T10:00:00Z"), recent, now), false);
});

Deno.test("pickFinalExamReads: never-read courses first, then the oldest reads; deterministic within an hour", () => {
  const candidates = [
    { code: "AAAA-0001", read: readAt("2026-12-01T09:00:00Z") },
    { code: "BBBB-0001", read: readAt("2026-11-30T09:00:00Z") },
    { code: "CCCC-0001", read: undefined },
    { code: "DDDD-0001", read: readAt("2026-12-01T01:00:00Z") },
  ];
  const now = new Date("2026-12-01T17:20:00Z");
  assert.deepEqual(pickFinalExamReads(candidates, now, 3), ["CCCC-0001", "BBBB-0001", "DDDD-0001"]);
  assert.deepEqual(pickFinalExamReads(candidates, new Date("2026-12-01T17:55:00Z"), 3), ["CCCC-0001", "BBBB-0001", "DDDD-0001"]);
  assert.deepEqual(pickFinalExamReads(candidates, now, 0), []);
});

Deno.test("pickFinalExamReads: six never-read courses and four slots rotate across hours, so none starves", () => {
  const codes = ["AAAA-0001", "BBBB-0001", "CCCC-0001", "DDDD-0001", "EEEE-0001", "FFFF-0001"];
  const candidates = codes.map((code) => ({ code, read: undefined }));
  const everPicked = new Set<string>();
  const first = pickFinalExamReads(candidates, new Date("2026-12-01T00:00:00Z"), 4);
  let changed = false;
  for (let hour = 0; hour < 48; hour += 1) {
    const picked = pickFinalExamReads(candidates, new Date(Date.UTC(2026, 11, 1, hour)), 4);
    assert.equal(picked.length, 4);
    picked.forEach((code) => everPicked.add(code));
    if (picked.join() !== first.join()) changed = true;
  }
  assert.ok(changed, "the order never changed between hours");
  assert.equal(everPicked.size, 6);
});

Deno.test("fetchFinalExams: onMiss tells a failed search from one that lists no exact-code section", async () => {
  const reasons: string[] = [];
  const failing: typeof fetch = async () => new Response("no", { status: 503 });
  await fetchFinalExams({ catalogCode: "CIS-2400", semester: "2026C", fetchImpl: failing, timeoutMs: 100, onMiss: (r) => reasons.push(r) });
  const empty: typeof fetch = async () => new Response(JSON.stringify({ results: [] }));
  await fetchFinalExams({ catalogCode: "CIS-2400", semester: "2026C", fetchImpl: empty, timeoutMs: 100, onMiss: (r) => reasons.push(r) });
  assert.deepEqual(reasons, ["search-failed", "no-section"]);
});
