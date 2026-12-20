// "Took it with your professor": the `sameProfessor` flag on a friend's past
// class (docs/FRIENDS_BACKEND.md, "Same professor"). Penn Labs is a fake
// `fetch`, so nothing here reaches the network. The rules under test: the
// flag appears only when both instructor sets are KNOWN and intersect, every
// doubt is the key being absent, and nothing but `sameProfessor: true` ever
// leaves the server.
import { strict as assert } from "node:assert";
import { type FriendsContext, friendDetail, putPastCourses, tookCourses } from "../supabase/functions/_shared/friends.ts";
import {
  instructorsByLecture,
  instructorsFor,
  PROFESSOR_DEADLINE_MS,
  PROFESSOR_MAX_FETCHES,
  sharesInstructor,
  termToSemester,
} from "../supabase/functions/_shared/friendProfessors.ts";
import { befriend, DAY, keys, onboard, type U, World } from "./support/friendsHarness.ts";

// --- a fake Penn Labs ----------------------------------------------------------------

interface SectionSpec {
  id: string;
  activity: string;
  instructors: Array<{ id?: number; name: string }>;
}

function pennCourse(semester: string, code: string, sections: SectionSpec[]): unknown {
  return { id: code, semester, title: "A course", description: "", credits: 1, sections };
}

class FakePennLabs {
  /** "2025C/CIS-2400" of every request, in order. */
  calls: string[] = [];
  /** A course body, a status number, "down" (network error) or "hang". */
  answers = new Map<string, unknown>();

  set(semester: string, catalogCode: string, answer: unknown): void {
    this.answers.set(`${semester}/${catalogCode}`, answer);
  }

  fetch: typeof fetch = ((input: Request | URL | string, init?: RequestInit) => {
    const url = String(input instanceof Request ? input.url : input);
    const m = /\/base\/([0-9]{4}[ABC])\/courses\/([A-Z]+-[0-9A-Z]+)\/$/.exec(url);
    if (!m) return Promise.resolve(new Response("", { status: 400 }));
    const key = `${m[1]}/${m[2]}`;
    this.calls.push(key);
    const answer = this.answers.get(key);
    if (answer === "down") return Promise.reject(new Error("network"));
    if (answer === "hang") {
      return new Promise<Response>((_resolve, reject) => {
        init?.signal?.addEventListener("abort", () => reject(new Error("aborted")));
      });
    }
    if (answer === "garbage") return Promise.resolve(new Response("not json", { status: 200 }));
    if (typeof answer === "number") return Promise.resolve(new Response("", { status: answer }));
    if (answer === undefined) return Promise.resolve(new Response("", { status: 404 }));
    return Promise.resolve(new Response(JSON.stringify(answer), { status: 200 }));
  }) as typeof fetch;
}

const ADA = { id: 7, name: "Ada Lovelace" };
const GRACE = { id: 8, name: "Grace Hopper" };
const TA = { id: 99, name: "Some Student" };

function lec(n: string, ...instructors: Array<{ id?: number; name: string }>): SectionSpec {
  return { id: `CIS-2400-${n}`, activity: "LEC", instructors };
}
function rec(n: string, ...instructors: Array<{ id?: number; name: string }>): SectionSpec {
  return { id: `CIS-2400-${n}`, activity: "REC", instructors };
}

function withProfessors(w: World, fake: FakePennLabs, extra: { timeoutMs?: number; deadlineMs?: number } = {}): FriendsContext {
  return { ...w.friends(), professors: { fetchImpl: fake.fetch, ...extra } };
}

async function scene(): Promise<{ w: World; maya: U; noor: U; fake: FakePennLabs }> {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const noor = await onboard(w, "noor1", "Noor", "Khan");
  await befriend(w, maya, noor);
  return { w, maya, noor, fake: new FakePennLabs() };
}

function callerTakes(w: World, who: U, code: string, section: string | null, courseId = "c1"): void {
  w.store.setEnrollment(who.id, courseId, code, "A class", "fall 2026", w.at, section);
}

async function friendTook(w: World, friend: U, code: string, term: string, section?: string): Promise<void> {
  await putPastCourses(w.friends(), friend.id, { courses: [{ code, term, ...(section === undefined ? {} : { section }) }] });
}

async function flagFor(w: World, fake: FakePennLabs, caller: U, friend: U, code = "CIS 2400"): Promise<boolean | undefined> {
  const out = await tookCourses(withProfessors(w, fake), caller.id, { codes: [code] });
  const entry = out.courses.find((c) => c.code === code)!;
  const item = entry.took.find((t) => t.id === friend.id)!;
  return item.sameProfessor;
}

// --- the pure parts --------------------------------------------------------------------

Deno.test("professors: a term becomes Penn's semester code, and anything else is unknown", () => {
  assert.strictEqual(termToSemester("fall 2025"), "2025C");
  assert.strictEqual(termToSemester("Spring 2026"), "2026A");
  assert.strictEqual(termToSemester("summer 2025"), "2025B");
  assert.strictEqual(termToSemester("2025c"), "2025C");
  assert.strictEqual(termToSemester("2025 fall"), null);
  assert.strictEqual(termToSemester("fall"), null);
  assert.strictEqual(termToSemester("winter 2025"), null);
  assert.strictEqual(termToSemester(null), null);
});

Deno.test("professors: only lecture instructors are read, by id when there is one and else by name", () => {
  const map = instructorsByLecture(pennCourse("2025C", "CIS-2400", [
    lec("001", ADA),
    lec("002", { name: "  Grace   HOPPER " }),
    rec("201", TA),
    { id: "CIS-2400-301", activity: "LAB", instructors: [TA] },
  ]));
  assert.deepStrictEqual(map, { "001": ["7"], "002": ["grace hopper"] });
});

Deno.test("professors: a course with no LEC section uses its primary activity", () => {
  const map = instructorsByLecture(pennCourse("2025C", "CIS-2400", [
    { id: "CIS-2400-001", activity: "SEM", instructors: [ADA] },
    { id: "CIS-2400-401", activity: "STU", instructors: [TA] },
  ]));
  assert.deepStrictEqual(map, { "001": ["7"] });
  assert.deepStrictEqual(instructorsByLecture(pennCourse("2025C", "CIS-2400", [])), {});
  assert.strictEqual(instructorsByLecture({ id: "x" }), undefined);
  assert.strictEqual(instructorsByLecture(null), undefined);
});

Deno.test("professors: an instructor set is the section's own, else the one every lecture shares", () => {
  const two = { "001": ["7"], "002": ["8"] };
  assert.deepStrictEqual(instructorsFor(two, "001"), ["7"]);
  assert.deepStrictEqual(instructorsFor(two, "1"), ["7"]);
  assert.strictEqual(instructorsFor(two, undefined), undefined);
  assert.strictEqual(instructorsFor(two, "201"), undefined);
  const same = { "001": ["7"], "002": ["7"] };
  assert.deepStrictEqual(instructorsFor(same, undefined), ["7"]);
  assert.deepStrictEqual(instructorsFor(same, "201"), ["7"]);
  assert.strictEqual(instructorsFor({ "001": [] }, "001"), undefined);
  assert.strictEqual(instructorsFor({}, "001"), undefined);
  assert.strictEqual(instructorsFor(undefined, "001"), undefined);
  assert.strictEqual(sharesInstructor(["7", "9"], ["9"]), true);
  assert.strictEqual(sharesInstructor(["7"], ["8"]), false);
  assert.strictEqual(sharesInstructor(undefined, ["8"]), false);
});

// --- the upload ----------------------------------------------------------------------------

Deno.test("professors: a section of 1 to 4 digits is kept and anything else is dropped without refusing the class", async () => {
  const { w, noor } = await scene();
  const out = await putPastCourses(w.friends(), noor.id, {
    courses: [
      { code: "CIS 2400", term: "Fall 2025", section: "001" },
      { code: "CIS 1200", term: "Fall 2025", section: "12345" },
      { code: "MATH 1400", term: "Fall 2025", section: "ab1" },
      { code: "PHYS 0150", term: "Fall 2025", section: 7 },
      { code: "CHEM 1011", term: "Fall 2025" },
      { code: "BIOL 1101", term: "Fall 2025", section: "9999" },
    ],
  });
  assert.deepStrictEqual(out, { stored: 6 });
  assert.deepStrictEqual(w.store.past.get(noor.id), [
    { code: "CIS 2400", term: "fall 2025", section: "001" },
    { code: "CIS 1200", term: "fall 2025" },
    { code: "MATH 1400", term: "fall 2025" },
    { code: "PHYS 0150", term: "fall 2025" },
    { code: "CHEM 1011", term: "fall 2025" },
    { code: "BIOL 1101", term: "fall 2025", section: "9999" },
  ]);
});

// --- the flag -------------------------------------------------------------------------------

Deno.test("professors: the flag is present for the same instructor by id, whatever the section numbers", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "002");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA), lec("002", GRACE), rec("201", TA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", GRACE), lec("002", ADA), rec("201", TA)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), true);
});

Deno.test("professors: the flag is present for the same instructor by name when Penn Labs gives no id", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", { name: "Ada  Lovelace" })]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", { name: "ada lovelace" })]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), true);
});

Deno.test("professors: a different instructor leaves the key out, never false", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", GRACE)]));
  const out = await tookCourses(withProfessors(w, fake), maya.id, { codes: ["CIS 2400"] });
  assert.deepStrictEqual(keys(out.courses[0].took[0]), ["firstName", "id", "lastName", "term"]);
});

Deno.test("professors: an unknown caller section with differing sections is unknown", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", null);
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA), lec("002", GRACE)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), undefined);
});

Deno.test("professors: an unknown friend section with differing sections is unknown", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA), lec("002", GRACE)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), undefined);
});

Deno.test("professors: when every section shared the instructor, no section is needed", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", null);
  await friendTook(w, noor, "CIS 2400", "Fall 2025");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA), lec("002", ADA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), true);
});

Deno.test("professors: recitation TAs never count", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA), rec("201", TA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", GRACE), rec("201", TA)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), undefined);
});

Deno.test("professors: a caller who is not in the class now gets no flag and Penn Labs is not asked", async () => {
  const { w, maya, noor, fake } = await scene();
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), undefined);
  assert.deepStrictEqual(fake.calls, []);
});

Deno.test("professors: a term that is not a semester gets no flag and no past fetch", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "2025 fall", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), undefined);
  assert.deepStrictEqual(fake.calls, []);
});

Deno.test("professors: Penn Labs failing is no flag and no error", async () => {
  for (const failure of ["down", 500, "garbage", 404, "hang"] as const) {
    const { w, maya, noor, fake } = await scene();
    callerTakes(w, maya, "CIS 2400", "001");
    await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
    fake.set("2026C", "CIS-2400", failure);
    fake.set("2025C", "CIS-2400", failure);
    const ctx = withProfessors(w, fake, { timeoutMs: 40, deadlineMs: 80 });
    const out = await tookCourses(ctx, maya.id, { codes: ["CIS 2400"] });
    assert.deepStrictEqual(keys(out.courses[0].took[0]), ["firstName", "id", "lastName", "term"], String(failure));
    assert.strictEqual(out.courses[0].took.length, 1);
  }
  await new Promise((resolve) => setTimeout(resolve, 100));
});

Deno.test("professors: a store that fails is no flag and no error", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA)]));
  w.store.instructorCache = () => Promise.reject(new Error("db down"));
  w.store.putInstructorCache = () => Promise.reject(new Error("db down"));
  // The cache is unreadable and unwritable; Penn Labs still answers, so the
  // flag still comes out and the request still succeeds.
  assert.strictEqual(await flagFor(w, fake, maya, noor), true);
});

// --- the cache and the budget -----------------------------------------------------------------

Deno.test("professors: a fetched past semester is cached and never asked again, the current one daily", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA)]));
  assert.strictEqual(await flagFor(w, fake, maya, noor), true);
  assert.deepStrictEqual([...fake.calls].sort(), ["2025C/CIS-2400", "2026C/CIS-2400"]);
  assert.deepStrictEqual(w.store.instructors.get("CIS 2400|2025C")!.lecture, { "001": ["7"] });

  assert.strictEqual(await flagFor(w, fake, maya, noor), true);
  assert.strictEqual(fake.calls.length, 2);

  // Half a day later the current semester is still fresh; two days later it
  // is asked again and the past one still is not.
  w.advance(DAY / 2);
  await flagFor(w, fake, maya, noor);
  assert.strictEqual(fake.calls.length, 2);
  w.advance(2 * DAY);
  callerTakes(w, maya, "CIS 2400", "001");
  await flagFor(w, fake, maya, noor);
  assert.strictEqual(fake.calls.length, 3);
  assert.strictEqual(fake.calls[2], "2026C/CIS-2400");
});

Deno.test("professors: an empty past row is asked again only after a week, a 404 included", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA)]));
  // 2025C is not set: Penn Labs answers 404.
  assert.strictEqual(await flagFor(w, fake, maya, noor), undefined);
  assert.deepStrictEqual(w.store.instructors.get("CIS 2400|2025C")!.lecture, {});
  assert.strictEqual(fake.calls.filter((c) => c === "2025C/CIS-2400").length, 1);

  await flagFor(w, fake, maya, noor);
  assert.strictEqual(fake.calls.filter((c) => c === "2025C/CIS-2400").length, 1);

  w.advance(8 * DAY);
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA)]));
  callerTakes(w, maya, "CIS 2400", "001");
  assert.strictEqual(await flagFor(w, fake, maya, noor), true);
  assert.strictEqual(fake.calls.filter((c) => c === "2025C/CIS-2400").length, 2);
});

Deno.test("professors: at most six uncached fetches per request, the rest resolve on later requests", async () => {
  assert.strictEqual(PROFESSOR_MAX_FETCHES, 6);
  const { w, maya, noor, fake } = await scene();
  const codes = Array.from({ length: 8 }, (_, i) => `CIS 100${i}`);
  const courses = codes.map((code) => ({ code, term: "Fall 2025", section: "001" }));
  await putPastCourses(w.friends(), noor.id, { courses });
  codes.forEach((code, i) => {
    callerTakes(w, maya, code, "001", `c${i}`);
    const catalog = code.replace(" ", "-");
    const sections = [{ id: `${catalog}-001`, activity: "LEC", instructors: [ADA] }];
    fake.set("2026C", catalog, pennCourse("2026C", catalog, sections));
    fake.set("2025C", catalog, pennCourse("2025C", catalog, sections));
  });
  const flagged = async () => {
    const out = await tookCourses(withProfessors(w, fake), maya.id, { codes });
    return out.courses.filter((c) => c.took[0].sameProfessor === true).length;
  };
  assert.strictEqual(await flagged(), 0);
  assert.strictEqual(fake.calls.length, 6);
  assert.strictEqual(await flagged(), 4);
  assert.strictEqual(fake.calls.length, 12);
  assert.strictEqual(await flagged(), 8);
  assert.strictEqual(fake.calls.length, 16);
  assert.strictEqual(await flagged(), 8);
  assert.strictEqual(fake.calls.length, 16);
});

Deno.test("professors: the fetches run together under one deadline", async () => {
  const { w, maya, noor, fake } = await scene();
  assert.ok(PROFESSOR_DEADLINE_MS <= 3000);
  const codes = Array.from({ length: 6 }, (_, i) => `CIS 100${i}`);
  await putPastCourses(w.friends(), noor.id, { courses: codes.map((code) => ({ code, term: "Fall 2025", section: "001" })) });
  codes.forEach((code, i) => {
    callerTakes(w, maya, code, "001", `c${i}`);
    fake.set("2026C", code.replace(" ", "-"), "hang");
    fake.set("2025C", code.replace(" ", "-"), "hang");
  });
  const started = Date.now();
  const out = await tookCourses(withProfessors(w, fake, { timeoutMs: 300, deadlineMs: 120 }), maya.id, { codes });
  const elapsed = Date.now() - started;
  // Six hanging fetches in series would take 6 * 300 ms; together, one deadline.
  assert.ok(elapsed < 280, `took ${elapsed} ms`);
  assert.strictEqual(out.courses.length, 6);
  for (const c of out.courses) assert.strictEqual(c.took[0].sameProfessor, undefined);
  await new Promise((resolve) => setTimeout(resolve, 350));
});

// --- what leaves the server -----------------------------------------------------------------

Deno.test("professors: nothing but sameProfessor leaks, in took and in the friend detail", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA), rec("201", TA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA), rec("201", TA)]));
  const ctx = withProfessors(w, fake);
  const took = await tookCourses(ctx, maya.id, { codes: ["CIS 2400"] });
  assert.deepStrictEqual(keys(took), ["courses"]);
  assert.deepStrictEqual(keys(took.courses[0]), ["code", "taking", "took"]);
  assert.deepStrictEqual(keys(took.courses[0].took[0]), ["firstName", "id", "lastName", "sameProfessor", "term"]);
  assert.strictEqual(took.courses[0].took[0].sameProfessor, true);

  const detail = await friendDetail(ctx, maya.id, { userId: noor.id });
  assert.deepStrictEqual(keys(detail), ["boop", "bothTook", "classYear", "firstName", "id", "lastName", "sharedNow", "tookYours"]);
  assert.deepStrictEqual(detail.tookYours, [{ code: "CIS 2400", term: "fall 2025", sameProfessor: true }]);
  assert.deepStrictEqual(keys(detail.tookYours[0]), ["code", "sameProfessor", "term"]);

  const everything = JSON.stringify([took, detail]);
  for (const word of ["section", "instructor", "lovelace", "ada", "\"7\"", "99", "false", "professor\""]) {
    assert.ok(!everything.includes(word), word);
  }
});

Deno.test("professors: without the option nothing is computed and nothing is fetched", async () => {
  const { w, maya, noor, fake } = await scene();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, noor, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA)]));
  const out = await tookCourses(w.friends(), maya.id, { codes: ["CIS 2400"] });
  assert.deepStrictEqual(keys(out.courses[0].took[0]), ["firstName", "id", "lastName", "term"]);
  const detail = await friendDetail(w.friends(), maya.id, { userId: noor.id });
  assert.deepStrictEqual(detail.tookYours, [{ code: "CIS 2400", term: "fall 2025" }]);
  assert.deepStrictEqual(fake.calls, []);
});

Deno.test("professors: people with the flag sort first and the rest keep their order", async () => {
  const w = new World();
  const maya = await onboard(w, "maya1", "Maya", "Rao");
  const adam = await onboard(w, "adam1", "Adam", "Ng");
  const bea = await onboard(w, "bea1", "Bea", "Ng");
  const zoe = await onboard(w, "zoe1", "Zoe", "Ng");
  await befriend(w, maya, adam);
  await befriend(w, maya, bea);
  await befriend(w, maya, zoe);
  const fake = new FakePennLabs();
  callerTakes(w, maya, "CIS 2400", "001");
  await friendTook(w, adam, "CIS 2400", "Fall 2025", "002");
  await friendTook(w, bea, "CIS 2400", "Fall 2025", "002");
  await friendTook(w, zoe, "CIS 2400", "Fall 2025", "001");
  fake.set("2026C", "CIS-2400", pennCourse("2026C", "CIS-2400", [lec("001", ADA), lec("002", GRACE)]));
  fake.set("2025C", "CIS-2400", pennCourse("2025C", "CIS-2400", [lec("001", ADA), lec("002", GRACE)]));
  const out = await tookCourses(withProfessors(w, fake), maya.id, { codes: ["CIS 2400"] });
  assert.deepStrictEqual(out.courses[0].took.map((t) => t.id), [zoe.id, adam.id, bea.id]);
  assert.deepStrictEqual(out.courses[0].took.map((t) => t.sameProfessor), [true, undefined, undefined]);
});
