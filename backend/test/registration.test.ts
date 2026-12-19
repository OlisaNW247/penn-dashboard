// `registration`: term codes, bounds, search parsing, resolving, and the handler against a memory store.
import { strict as assert } from "node:assert";
import { handleRegistration } from "../supabase/functions/registration/index.ts";
import {
  fetchPairs,
  parseClock,
  parseMeetingTimes,
  readTermSections,
  resolveSection,
  semesterFromSrcdb,
  shapeTerms,
  termIsKept,
  type TermSection,
} from "../supabase/functions/_shared/termSections.ts";
import { pathSrcdb } from "../supabase/functions/_shared/finalExams.ts";
import { MemoryRegistrationStore } from "../supabase/functions/_shared/registrationStore.ts";
import { resetVersionCache } from "../supabase/functions/_shared/version.ts";
import { GRANTED, installStub, USER_ID } from "./support/edgeStub.ts";

// December 2026: the by-date current term is 2026C = 202630.
const NOW = new Date("2026-12-20T12:00:00.000Z");
const MANIFEST = () => Promise.resolve(new Response(JSON.stringify({ minimumVersion: "3.4.1" })));

const searchBody = (extra: unknown[] = []) => ({
  results: [
    { code: "CIS 2400", no: "001", crn: "12345", schd: "lec", isCancelled: "", meetingTimes: '[{"meet_day":"1","start_time":"1015","end_time":"1144"},{"meet_day":"3","start_time":"1015","end_time":"1144"}]' },
    { code: "CIS 2400", no: "201", crn: "12377", schd: "REC", isCancelled: "", meetingTimes: [{ meet_day: "6", start_time: "845", end_time: "945" }] },
    { code: "CIS 2400", no: "002", crn: "12999", schd: "LEC", isCancelled: "1", meetingTimes: "[]" },
    { code: "CIS 1905", no: "001", crn: "55555", schd: "LEC", isCancelled: "", meetingTimes: "[]" },
    ...extra,
  ],
});

const stubFetch = (calls: string[], body: unknown = searchBody()): typeof fetch =>
  ((_url: unknown, init?: RequestInit) => {
    calls.push(String(init?.body ?? ""));
    return Promise.resolve(new Response(JSON.stringify(body)));
  }) as unknown as typeof fetch;

async function withHandler(
  fetchImpl: typeof fetch,
  run: (ctx: { call: (body: unknown, headers?: Record<string, string>) => Promise<Response>; store: MemoryRegistrationStore }) => Promise<void>,
) {
  const stub = installStub({ reserve: () => GRANTED, openrouter: { kind: "fail", status: 500 } });
  resetVersionCache();
  try {
    const store = new MemoryRegistrationStore();
    const call = (body: unknown, headers: Record<string, string> = { "x-smooth-version": "3.5.0" }) =>
      handleRegistration(
        new Request("http://edge.test/functions/v1/registration", {
          method: "POST",
          headers: { authorization: "Bearer user-jwt", "content-type": "application/json", ...headers },
          body: typeof body === "string" ? body : JSON.stringify(body),
        }),
        { store, now: () => NOW, fetchImpl, env: () => undefined, version: { fetchFn: MANIFEST as unknown as typeof fetch } },
      );
    await run({ call, store });
  } finally {
    resetVersionCache();
    stub.restore();
  }
}

Deno.test("terms: reverse of pathSrcdb, and old terms are dropped relative to now", () => {
  assert.strictEqual(semesterFromSrcdb("202630"), "2026C");
  assert.strictEqual(semesterFromSrcdb("202710"), "2027A");
  assert.strictEqual(semesterFromSrcdb("202620"), "2026B");
  assert.strictEqual(semesterFromSrcdb("202640"), undefined);
  assert.strictEqual(semesterFromSrcdb("2026C"), undefined);
  for (const s of ["2026A", "2026B", "2026C", "2027A"]) assert.strictEqual(semesterFromSrcdb(pathSrcdb(s)!), s);
  assert.ok(termIsKept("202630", NOW));
  assert.ok(termIsKept("202710", NOW));
  assert.ok(termIsKept("202620", NOW)); // the term before the current one
  assert.ok(!termIsKept("202610", NOW));
  assert.ok(!termIsKept("202530", NOW));
});

Deno.test("shapeTerms: bounds, malformed rows, old terms", () => {
  assert.strictEqual(shapeTerms("x", NOW), null);
  assert.strictEqual(shapeTerms([1], NOW), null);
  assert.strictEqual(shapeTerms(null, NOW), null);
  const rows = Array.from({ length: 45 }, (_, i) => ({ code: "CIS 2400", ref: `r${i}` }));
  const shaped = shapeTerms(
    {
      "202610": [{ code: "CIS 2400", ref: "1" }], // old
      "202630": [...rows, { code: "bad", ref: "1" }, { code: "CIS 2400", ref: "bad ref" }, null, 5],
      "202710": [{ code: "cis 2400", ref: "1" }, { code: "CIS 2400", ref: "1" }, { code: "CIS 2400" }],
      "202720": [],
      "202730": [],
      "202810": [{ code: "MATH 1400", ref: "2" }], // the 5th kept term
      "2027": [{ code: "MATH 1400", ref: "2" }], // not a term
    },
    NOW,
  )!;
  assert.deepStrictEqual([...shaped.keys()], ["202630", "202710", "202720", "202730"]);
  assert.strictEqual(shaped.get("202630")!.length, 40);
  assert.deepStrictEqual(shaped.get("202710"), [{ code: "CIS 2400", ref: "1" }]);
});

Deno.test("parsing: sections of the exact code, cancelled and other codes dropped", () => {
  const sections = readTermSections(searchBody(), "CIS 2400");
  assert.deepStrictEqual(sections.map((s) => s.crn), ["12345", "12377"]);
  assert.strictEqual(sections[0].activity, "LEC");
  assert.deepStrictEqual(sections[0].meetings, [
    { weekday: 3, startMinutes: 615, endMinutes: 704, room: null },
    { weekday: 5, startMinutes: 615, endMinutes: 704, room: null },
  ]);
  assert.deepStrictEqual(sections[1].meetings, [{ weekday: 1, startMinutes: 525, endMinutes: 585, room: null }]);
});

Deno.test("parsing: clock, weekday mapping, string and array meetingTimes, junk", () => {
  assert.strictEqual(parseClock("845"), 525);
  assert.strictEqual(parseClock("1015"), 615);
  assert.strictEqual(parseClock("08:45"), 525);
  assert.strictEqual(parseClock("2460"), undefined);
  assert.strictEqual(parseClock("x"), undefined);
  assert.strictEqual(parseClock(null), undefined);
  const days = [0, 1, 2, 3, 4, 5, 6].map((d) => parseMeetingTimes([{ meet_day: String(d), start_time: "900", end_time: "1000" }])[0].weekday);
  assert.deepStrictEqual(days, [2, 3, 4, 5, 6, 7, 1]);
  assert.deepStrictEqual(parseMeetingTimes('[{"meet_day":"6","start_time":"845","end_time":"945"}]'), [
    { weekday: 1, startMinutes: 525, endMinutes: 585, room: null },
  ]);
  for (const junk of [null, undefined, 5, "", "not json", "{}", [null, 5, "x", { meet_day: "9" }], { a: 1 }, [[[]]], [{ meet_day: "1", start_time: "1000", end_time: "900" }]]) {
    assert.deepStrictEqual(parseMeetingTimes(junk), []);
  }
  for (const junk of [null, 5, "x", [], { results: 5 }, { results: [null, 7, { code: "CIS 2400" }, { code: "CIS 2400", no: 1, crn: 2 }] }]) {
    assert.deepStrictEqual(readTermSections(junk, "CIS 2400"), []);
  }
  // An unreadable meetingTimes keeps the section, with no meetings.
  const kept = readTermSections({ results: [{ code: "CIS 2400", no: "001", crn: "1", schd: "LEC", meetingTimes: "garbage" }] }, "CIS 2400");
  assert.deepStrictEqual(kept[0].meetings, []);
});

Deno.test("resolveSection: by crn, by number with and without leading zeros, else unresolved", () => {
  const sections: TermSection[] = [
    { crn: "12345", no: "001", activity: "LEC", meetings: [] },
    { crn: "12377", no: "201", activity: "REC", meetings: [] },
  ];
  assert.strictEqual(resolveSection(sections, "12377")?.no, "201");
  assert.strictEqual(resolveSection(sections, "001")?.crn, "12345");
  assert.strictEqual(resolveSection(sections, "1")?.crn, "12345");
  assert.strictEqual(resolveSection(sections, "0201")?.crn, "12377");
  assert.strictEqual(resolveSection(sections, "99999"), undefined);
  assert.strictEqual(resolveSection([], "001"), undefined);
});

Deno.test("fetchPairs: at most 12 fetches", async () => {
  const calls: string[] = [];
  const pairs = Array.from({ length: 20 }, (_, i) => ({ code: `CIS ${2000 + i}`, term: "202710" }));
  await fetchPairs(stubFetch(calls, { results: [] }), pairs);
  assert.strictEqual(calls.length, 12);
});

Deno.test("put: stores, resolves, replaces, and reuses a fresh stored list", async () => {
  const calls: string[] = [];
  await withHandler(stubFetch(calls), async ({ call, store }) => {
    const res = await call({
      action: "put",
      terms: { "202710": [{ code: "CIS 2400", ref: "12345" }, { code: "CIS 2400", ref: "201" }, { code: "CIS 2400", ref: "nope" }] },
    });
    assert.strictEqual(res.status, 200);
    assert.deepStrictEqual(await res.json(), { stored: 3, resolved: 2, termsFetched: 1 });
    assert.strictEqual(calls.length, 1);
    assert.ok(calls[0].includes('"srcdb":"202710"') && calls[0].includes("CIS 2400"));
    assert.strictEqual(store.rows.get(USER_ID)!.length, 3);
    assert.strictEqual(store.sections.get("CIS-2400|202710")!.sections.length, 2);
    // Second put, fewer rows, list still fresh: no fetch, and only those rows remain.
    const again = await call({ action: "put", terms: { "202710": [{ code: "CIS 2400", ref: "12345" }] } });
    assert.deepStrictEqual(await again.json(), { stored: 1, resolved: 1, termsFetched: 0 });
    assert.strictEqual(calls.length, 1);
    assert.strictEqual(store.rows.get(USER_ID)!.length, 1);
    // A stored list older than 24 hours is fetched again.
    store.sections.get("CIS-2400|202710")!.fetchedAt = new Date(NOW.getTime() - 25 * 3600 * 1000).toISOString();
    await call({ action: "put", terms: { "202710": [{ code: "CIS 2400", ref: "12345" }] } });
    assert.strictEqual(calls.length, 2);
  });
});

Deno.test("put: a failing fetch does not fail the put; rows stay unresolved", async () => {
  const failing = (() => Promise.reject(new Error("down"))) as unknown as typeof fetch;
  await withHandler(failing, async ({ call, store }) => {
    const res = await call({ action: "put", terms: { "202630": [{ code: "ACCT 1010", ref: "23456" }] } });
    assert.strictEqual(res.status, 200);
    assert.deepStrictEqual(await res.json(), { stored: 1, resolved: 0, termsFetched: 0 });
    assert.strictEqual(store.rows.get(USER_ID)![0].sectionNo, null);
  });
});

Deno.test("put: no more than 12 section lists are fetched in one call", async () => {
  const calls: string[] = [];
  await withHandler(stubFetch(calls, { results: [] }), async ({ call }) => {
    const rows = Array.from({ length: 20 }, (_, i) => ({ code: `CIS ${2000 + i}`, ref: "001" }));
    const res = await call({ action: "put", terms: { "202710": rows } });
    assert.strictEqual(res.status, 200);
    assert.strictEqual(calls.length, 12);
  });
});

Deno.test("delete removes the user's rows", async () => {
  await withHandler(stubFetch([]), async ({ call, store }) => {
    await call({ action: "put", terms: { "202630": [{ code: "ACCT 1010", ref: "23456" }] } });
    assert.strictEqual(store.rows.get(USER_ID)!.length, 1);
    const res = await call({ action: "delete" });
    assert.strictEqual(res.status, 200);
    assert.strictEqual(store.rows.has(USER_ID), false);
  });
});

Deno.test("put: the 50 a day cap is 429, and a new day starts again", async () => {
  await withHandler(stubFetch([]), async ({ call, store }) => {
    store.counts.set(`${USER_ID}|2026-12-20`, 49);
    assert.strictEqual((await call({ action: "put", terms: {} })).status, 200);
    assert.strictEqual((await call({ action: "put", terms: {} })).status, 429);
    store.counts.clear();
    assert.strictEqual((await call({ action: "put", terms: {} })).status, 200);
  });
});

Deno.test("bad bodies are 400; auth and version are enforced", async () => {
  await withHandler(stubFetch([]), async ({ call }) => {
    assert.strictEqual((await call("{nope")).status, 400);
    assert.strictEqual((await call([1])).status, 400);
    assert.strictEqual((await call({ action: "nope" })).status, 400);
    assert.strictEqual((await call({ action: "put" })).status, 400);
    assert.strictEqual((await call({ action: "put", terms: "x" })).status, 400);
    assert.strictEqual((await call({ action: "delete" }, {})).status, 426);
    const none = await handleRegistration(
      new Request("http://edge.test/x", { method: "POST", headers: { "x-smooth-version": "3.5.0" }, body: "{}" }),
      { store: new MemoryRegistrationStore(), env: () => undefined, version: { fetchFn: MANIFEST as unknown as typeof fetch } },
    );
    assert.strictEqual(none.status, 401);
    const get = await handleRegistration(new Request("http://edge.test/x", { method: "GET" }), { store: new MemoryRegistrationStore() });
    assert.strictEqual(get.status, 405);
  });
});
