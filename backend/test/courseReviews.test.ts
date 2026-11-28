// `course-reviews`: the pure shaping rules and the handler against a memory store.
import { strict as assert } from "node:assert";
import { handleCourseReviews } from "../supabase/functions/course-reviews/index.ts";
import { normalizeCode, shapeUpload, STALE_AFTER_MS, TOMBSTONE_STALE_AFTER_MS } from "../supabase/functions/_shared/courseReviews.ts";
import { MemoryCourseReviewStore } from "../supabase/functions/_shared/courseReviewsStore.ts";
import { resetVersionCache } from "../supabase/functions/_shared/version.ts";
import { GRANTED, installStub, USER_ID } from "./support/edgeStub.ts";

const NOW = new Date("2026-11-28T12:00:00.000Z");
const MANIFEST = () => Promise.resolve(new Response(JSON.stringify({ minimumVersion: "3.4.1" })));

async function withHandler(run: (ctx: { call: (body: unknown, headers?: Record<string, string>) => Promise<Response>; store: MemoryCourseReviewStore }) => Promise<void>) {
  const stub = installStub({ reserve: () => GRANTED, openrouter: { kind: "fail", status: 500 } });
  resetVersionCache();
  try {
    const store = new MemoryCourseReviewStore();
    const call = (body: unknown, headers: Record<string, string> = { "x-smooth-version": "3.5.0" }) =>
      handleCourseReviews(
        new Request("http://edge.test/functions/v1/course-reviews", {
          method: "POST",
          headers: { authorization: "Bearer user-jwt", "content-type": "application/json", ...headers },
          body: typeof body === "string" ? body : JSON.stringify(body),
        }),
        { store, now: () => NOW, env: () => undefined, version: { fetchFn: MANIFEST as unknown as typeof fetch } },
      );
    await run({ call, store });
  } finally {
    resetVersionCache();
    stub.restore();
  }
}

const upload = (over: Record<string, unknown> = {}) => ({
  code: "CIS-1200",
  requested: "CIS-120",
  name: "Programming Languages and Techniques I",
  aliases: ["ESE-1200"],
  latestSemester: "2025C",
  numSemesters: 12,
  numSections: 40,
  numSectionsRecent: 3,
  average: { courseQuality: 3.1, workRequired: 2.7, difficulty: 3.2 },
  recent: { courseQuality: 3.3 },
  registration: { finalEnrollment: 400, percentOpen: 0.4 },
  plots: { percentOpen: [[0, 0.1], [1, 0.2]], demand: [[0, 1]] },
  ...over,
});

Deno.test("normalizeCode: spaces, case, no separator; rejects junk", () => {
  assert.strictEqual(normalizeCode("CIS 1200"), "CIS-1200");
  assert.strictEqual(normalizeCode("cis-1200"), "CIS-1200");
  assert.strictEqual(normalizeCode("CIS1200"), "CIS-1200");
  assert.strictEqual(normalizeCode(" math-1410a "), "MATH-1410A");
  assert.strictEqual(normalizeCode("CIS-12"), null);
  assert.strictEqual(normalizeCode("C-1200"), null);
  assert.strictEqual(normalizeCode("CIS-1200;drop"), null);
  assert.strictEqual(normalizeCode(1200), null);
});

Deno.test("shapeUpload: allowlist drops instructors, unknown keys and out-of-range numbers", () => {
  const r = shapeUpload(upload({
    instructors: { "1": { name: "Someone" } },
    average: { courseQuality: 3.1, rTaQuality: 2, difficulty: 4.5, workRequired: Infinity, amountLearned: "3", instructorQuality: -1, instructors: 1 },
    registration: { finalEnrollment: 5000, percentOpen: 0.5, numOpenings: 3, filledInAdvReg: 2, semesterCount: 10, extra: 1 },
    plots: { percentOpen: Array.from({ length: 121 }, (_, i) => [i, 0]), demand: [[0, 1], [1, Number.NaN]], other: [[1, 1]] },
    name: "x".repeat(500),
    latestSemester: "2025Z",
  }));
  assert.ok(r.ok);
  if (!r.ok) return;
  assert.deepStrictEqual(r.value.average, { courseQuality: 3.1 });
  assert.deepStrictEqual(r.value.registration, { percentOpen: 0.5, numOpenings: 3, semesterCount: 10 });
  assert.strictEqual(r.value.plots, null);
  assert.strictEqual(r.value.name!.length, 200);
  assert.strictEqual(r.value.latestSemester, null);
  assert.ok(!JSON.stringify(r.value).includes("instructors"));
  assert.deepStrictEqual(r.value.aliases, ["CIS-120", "ESE-1200"]);
});

Deno.test("put: stores, then a second put merges aliases and counts uploads", async () => {
  await withHandler(async ({ call, store }) => {
    const res = await call({ action: "put", reviews: [upload(), { code: "bad" }] });
    assert.strictEqual(res.status, 200);
    assert.deepStrictEqual(await res.json(), { stored: 1, rejected: [{ code: "bad", reason: "bad_code" }] });
    // Data only fills a missing or stale row: age the first one past 45 days.
    store.rows.get("CIS-1200")!.fetched_at = new Date(NOW.getTime() - STALE_AFTER_MS - 1000).toISOString();
    await call({ action: "put", reviews: [upload({ requested: "ESE 1200", aliases: ["CIS-1201"] })] });
    const row = store.rows.get("CIS-1200")!;
    assert.deepStrictEqual(row.aliases, ["CIS-120", "CIS-1201", "ESE-1200"]);
    assert.strictEqual(row.uploads, 2);
    assert.strictEqual(row.fetched_at, NOW.toISOString());
    assert.ok(!("user_id" in row));
    assert.ok(!JSON.stringify(row).includes("instructors"));
  });
});

Deno.test("put: the 300 a day cap is 429, and a new day starts again", async () => {
  await withHandler(async ({ call, store }) => {
    store.counts.set(`${USER_ID}|2026-11-28`, 295);
    const ok = await call({ action: "put", reviews: [upload()] });
    assert.strictEqual(ok.status, 200);
    const over = await call({ action: "put", reviews: Array.from({ length: 5 }, () => upload()) });
    assert.strictEqual(over.status, 429);
    store.counts.clear();
    assert.strictEqual((await call({ action: "put", reviews: [upload()] })).status, 200);
  });
});

Deno.test("put: a missing upload is a tombstone with no ratings, and never replaces real data", async () => {
  await withHandler(async ({ call, store }) => {
    await call({ action: "put", reviews: [upload({ code: "ZZZZ-9999", requested: "ZZZZ-9999", missing: true })] });
    const t = store.rows.get("ZZZZ-9999")!;
    assert.strictEqual(t.missing, true);
    assert.strictEqual(t.average, null);
    await call({ action: "put", reviews: [upload()] });
    const res = await call({ action: "put", reviews: [upload({ missing: true })] });
    assert.deepStrictEqual(await res.json(), { stored: 0, rejected: [{ code: "CIS-1200", reason: "has_data" }] });
    assert.strictEqual(store.rows.get("CIS-1200")!.missing, false);
  });
});

Deno.test("get: matches by alias, camelCase, and wanted covers missing and stale codes in order", async () => {
  await withHandler(async ({ call, store }) => {
    await call({ action: "put", reviews: [upload()] });
    const res = await call({ action: "get", codes: ["cis 120", "MATH-1410", "CIS-1200", "bogus", "STAT-4310"] });
    const body = await res.json();
    assert.strictEqual(body.reviews.length, 1);
    assert.strictEqual(body.reviews[0].code, "CIS-1200");
    assert.strictEqual(body.reviews[0].workRequired, undefined);
    assert.strictEqual(body.reviews[0].average.workRequired, 2.7);
    assert.strictEqual(body.reviews[0].latestSemester, "2025C");
    assert.deepStrictEqual(body.wanted, ["MATH-1410", "STAT-4310"]);
    store.rows.get("CIS-1200")!.fetched_at = new Date(NOW.getTime() - STALE_AFTER_MS - 1000).toISOString();
    const stale = await (await call({ action: "get", codes: ["CIS-120"] })).json();
    assert.deepStrictEqual(stale.wanted, ["CIS-120"]);
  });
});

Deno.test("get: wanted is capped at 15", async () => {
  await withHandler(async ({ call }) => {
    const codes = Array.from({ length: 40 }, (_, i) => `MATH-${1000 + i}`);
    const body = await (await call({ action: "get", codes })).json();
    assert.strictEqual(body.wanted.length, 15);
    assert.strictEqual(body.wanted[0], "MATH-1000");
  });
});

Deno.test("bad bodies are 400; too many is 400; auth and version are enforced", async () => {
  await withHandler(async ({ call }) => {
    assert.strictEqual((await call("{nope")).status, 400);
    assert.strictEqual((await call([1])).status, 400);
    assert.strictEqual((await call({ action: "nope" })).status, 400);
    assert.strictEqual((await call({ action: "get", codes: "CIS-1200" })).status, 400);
    assert.strictEqual((await call({ action: "get", codes: Array.from({ length: 151 }, () => "CIS-1200") })).status, 400);
    assert.strictEqual((await call({ action: "put", reviews: Array.from({ length: 16 }, () => upload()) })).status, 400);
    assert.strictEqual((await call({ action: "put" })).status, 400);
    assert.strictEqual((await call({ action: "get", codes: [] }, {})).status, 426);
    const get = await handleCourseReviews(new Request("http://edge.test/x", { method: "GET" }), { store: new MemoryCourseReviewStore() });
    assert.strictEqual(get.status, 405);
    const none = await handleCourseReviews(
      new Request("http://edge.test/x", { method: "POST", headers: { "x-smooth-version": "3.5.0" }, body: "{}" }),
      { store: new MemoryCourseReviewStore(), env: () => undefined, version: { fetchFn: MANIFEST as unknown as typeof fetch } },
    );
    assert.strictEqual(none.status, 401);
  });
});

Deno.test("put: data never overwrites a data row fresher than 45 days, but fills a stale or missing one", async () => {
  await withHandler(async ({ call, store }) => {
    await call({ action: "put", reviews: [upload()] });
    const poison = upload({ average: { workRequired: 0.1 } });
    const res = await call({ action: "put", reviews: [poison] });
    assert.deepStrictEqual(await res.json(), { stored: 0, rejected: [{ code: "CIS-1200", reason: "has_data" }] });
    assert.strictEqual(store.rows.get("CIS-1200")!.average!.workRequired, 2.7);
    assert.strictEqual(store.rows.get("CIS-1200")!.uploads, 1);
    // Stale: replaced.
    store.rows.get("CIS-1200")!.fetched_at = new Date(NOW.getTime() - STALE_AFTER_MS - 1000).toISOString();
    assert.strictEqual((await (await call({ action: "put", reviews: [poison] })).json()).stored, 1);
    assert.strictEqual(store.rows.get("CIS-1200")!.average!.workRequired, 0.1);
    // A tombstone row is filled by data at once.
    await call({ action: "put", reviews: [upload({ code: "ZZZZ-9999", requested: "ZZZZ-9999", missing: true })] });
    const filled = await call({ action: "put", reviews: [upload({ code: "ZZZZ-9999", requested: "ZZZZ-9999" })] });
    assert.strictEqual((await filled.json()).stored, 1);
    assert.strictEqual(store.rows.get("ZZZZ-9999")!.missing, false);
  });
});

Deno.test("get: a tombstone is wanted again after 7 days, a data row only after 45", async () => {
  await withHandler(async ({ call, store }) => {
    await call({ action: "put", reviews: [upload(), upload({ code: "ZZZZ-9999", requested: "ZZZZ-9999", missing: true })] });
    const ask = async () => (await (await call({ action: "get", codes: ["CIS-1200", "ZZZZ-9999"] })).json()).wanted;
    assert.deepStrictEqual(await ask(), []);
    const age = (code: string, ms: number) => { store.rows.get(code)!.fetched_at = new Date(NOW.getTime() - ms).toISOString(); };
    age("ZZZZ-9999", TOMBSTONE_STALE_AFTER_MS - 1000);
    age("CIS-1200", TOMBSTONE_STALE_AFTER_MS + 1000);
    assert.deepStrictEqual(await ask(), []);
    age("ZZZZ-9999", TOMBSTONE_STALE_AFTER_MS + 1000);
    assert.deepStrictEqual(await ask(), ["ZZZZ-9999"]);
  });
});

Deno.test("the body limit counts bytes, not characters", async () => {
  await withHandler(async ({ call }) => {
    // 140,000 two-byte characters: under 256 KiB as characters, over it as bytes.
    const body = JSON.stringify({ action: "get", codes: [], pad: "é".repeat(140_000) });
    assert.ok(body.length < 256 * 1024);
    assert.strictEqual((await call(body)).status, 413);
  });
});
