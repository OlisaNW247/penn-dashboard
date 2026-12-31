// The local "two phones in a box" server (`scripts/serve-friends.ts`), walked
// over real HTTP by two callers from a fresh start to a boop.
import { strict as assert } from "node:assert";
import { startBox } from "../scripts/serve-friends.ts";

// The box writes its codes to a file, and the CI job grants no write access
// and reads only test/fixtures (the 2026-12-31 run failed here with
// NotCapable). So this runs where the rig itself runs, on a Mac, and is
// skipped under the runner's narrower permissions.
const canWrite = Deno.permissions.querySync({ name: "write" }).state === "granted";

Deno.test({ name: "friends box: two users verify, match, confirm and boop over HTTP", ignore: !canWrite, fn: async () => {
  const dir = await Deno.makeTempDir();
  const codesFile = `${dir}/codes.jsonl`;
  const lines: string[] = [];
  const quiet = console.log;
  const quietError = console.error;
  console.log = () => {};
  console.error = () => {};
  const box = startBox({
    port: 0,
    codesFile,
    fixtures: new URL("./fixtures/friends-box/", import.meta.url).pathname,
    log: (l) => lines.push(l),
  });
  const base = `http://127.0.0.1:${box.port}`;
  const post = async (path: string, body: unknown, who?: string) => {
    const res = await fetch(`${base}${path}`, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-smooth-version": "3.5.0",
        ...(who ? { authorization: `Bearer ${who}` } : {}),
      },
      body: JSON.stringify(body),
    });
    return { status: res.status, body: await res.json() };
  };
  const call = async (fn: string, who: string, body: unknown) => {
    const r = await post(`/functions/v1/${fn}`, body, `local-${who}`);
    assert.strictEqual(r.status, 200, `${fn} ${JSON.stringify(body)} ${JSON.stringify(r.body)}`);
    return r.body;
  };
  const hash = async (s: string) =>
    Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s))), (b) =>
      b.toString(16).padStart(2, "0")).join("");

  try {
    assert.strictEqual((await post("/functions/v1/friends", { action: "list" }, "somebody")).status, 401);
    assert.strictEqual((await post("/functions/v1/friends", { action: "list" })).status, 401);

    const users = [
      { name: "alice", first: "Alice", last: "Nguyen", phone: "+12155550101", section: "001" },
      { name: "ben", first: "Ben", last: "Carter", phone: "+12155550102", section: "001" },
    ];
    for (const u of users) {
      const email = `${u.name}@seas.upenn.edu`;
      await call("penn-verify", u.name, { action: "send", email });
      const sent = (await Deno.readTextFile(codesFile)).trim().split("\n").map((l) => JSON.parse(l));
      const code = sent.filter((c) => c.email === email).at(-1).code;
      assert.deepStrictEqual(await call("penn-verify", u.name, { action: "check", email, code }), { verified: true });
      await call("penn-verify", u.name, { action: "profile", firstName: u.first, lastName: u.last, phoneHash: await hash(u.phone) });
      assert.deepStrictEqual(await call("friends", u.name, { action: "settings", visible: true }), { visible: true, hiddenCourses: [] });
      assert.deepStrictEqual(await call("friends", u.name, { action: "settings" }), { visible: true, hiddenCourses: [] });
      const enrolled = await post("/_box/enroll", { user: u.name, courses: [{ code: "CIS 1210", section: u.section }] });
      assert.strictEqual(enrolled.status, 200);
    }
    await call("friends", "ben", { action: "past_courses", courses: [{ code: "CIS 1210", term: "fall 2025", section: "001" }] });

    await call("friends", "alice", { action: "match", hashes: [await hash(users[1].phone)] });
    const second = await call("friends", "ben", { action: "match", hashes: [await hash(users[0].phone)] });
    assert.strictEqual(second.candidates.length, 1);
    const aliceId = second.candidates[0].id;
    const first = await call("friends", "alice", { action: "list" });
    const benId = first.candidates[0].id;
    await call("friends", "alice", { action: "confirm", userId: benId });
    await call("friends", "ben", { action: "confirm", userId: aliceId });

    const aliceList = await call("friends", "alice", { action: "list" });
    const benList = await call("friends", "ben", { action: "list" });
    assert.deepStrictEqual(aliceList.friends.map((f: { firstName: string }) => f.firstName), ["Ben"]);
    assert.deepStrictEqual(benList.friends.map((f: { firstName: string }) => f.firstName), ["Alice"]);

    const took = await call("friends", "alice", { action: "took", codes: ["CIS 1210"] });
    assert.strictEqual(took.courses[0].took[0].sameProfessor, true);

    await call("friends", "alice", { action: "boop", userId: benId, emoji: "👋" });
    assert.strictEqual((await call("friends", "ben", { action: "list" })).boops.length, 1);

    const state = await (await fetch(`${base}/_box/state`)).json();
    assert.strictEqual(state.profiles, 2);
    assert.strictEqual(state.boops, 1);
    assert.ok(lines.some((l) => /^POST \/functions\/v1\/friends boop 200 \d+ms$/.test(l)));
    assert.ok(!lines.some((l) => l.includes("@") || l.includes("Nguyen")));
    assert.strictEqual((await post("/_box/reset", {})).status, 200);
    assert.strictEqual((await (await fetch(`${base}/_box/state`)).json()).profiles, 0);
  } finally {
    await box.close();
    console.log = quiet;
    console.error = quietError;
    await Deno.remove(dir, { recursive: true });
  }
} });
