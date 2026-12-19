// `penn-verify` and `friends` through their handlers with `fetch` stubbed
// (see `support/edgeStub.ts`): the version floor, the bearer, the kill switch,
// the body caps, two different callers completing a whole friendship, and
// that the logs of a full flow hold none of the private things.
import { strict as assert } from "node:assert";
import { handlePennVerify, type PennVerifyDeps } from "../supabase/functions/penn-verify/index.ts";
import { type FriendsDeps, handleFriends } from "../supabase/functions/friends/index.ts";
import { MemoryFriendsStore } from "../supabase/functions/_shared/friendsStoreMemory.ts";
import { MemoryEmailSender } from "../supabase/functions/_shared/email.ts";
import { resetVersionCache } from "../supabase/functions/_shared/version.ts";
import { GRANTED, installStub } from "./support/edgeStub.ts";
import { PEPPER, phoneHashOf, RecordingPusher } from "./support/friendsHarness.ts";

const NOW = new Date("2026-12-19T15:00:00.000Z");
const IDS: Record<string, string> = {
  maya: "00000000-0000-4000-8000-000000000001",
  noor: "00000000-0000-4000-8000-000000000002",
  linked: "00000000-0000-4000-8000-000000000003",
};
const MANIFEST = () => Promise.resolve(new Response(JSON.stringify({ minimumVersion: "3.4.1" })));
const OK_VERSION = { "x-smooth-version": "3.5.0" };

const jsonResponse = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

interface Server {
  store: MemoryFriendsStore;
  email: MemoryEmailSender;
  push: RecordingPusher;
  vars: Record<string, string | undefined>;
  verify: (who: string | null, body: unknown, headers?: Record<string, string>) => Promise<Response>;
  friends: (who: string | null, body: unknown, headers?: Record<string, string>) => Promise<Response>;
}

async function withServer(run: (s: Server) => Promise<void>): Promise<void> {
  // `route` answers GoTrue by bearer ("Bearer user-maya"), so two callers are two users.
  const stub = installStub({
    reserve: () => GRANTED,
    openrouter: { kind: "fail", status: 500 },
    route: (r) => {
      if (r.url.pathname === "/auth/v1/user") {
        const m = /^Bearer user-(\w+)$/i.exec(r.headers.get("authorization") ?? "");
        const id = m ? IDS[m[1]] : undefined;
        if (!id) return jsonResponse(401, { code: 401, error_code: "bad_jwt", msg: "invalid JWT" });
        return jsonResponse(200, { id, aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: {}, created_at: "2026-01-01T00:00:00Z" });
      }
      if (r.url.pathname.startsWith("/rest/v1/device_links") && r.method === "GET") {
        const linked = r.url.searchParams.get("device_user_id") === `eq.${IDS.linked}`;
        return jsonResponse(200, linked ? [{ owner_user_id: IDS.maya }] : []);
      }
      return undefined;
    },
  });
  resetVersionCache();
  try {
    const store = new MemoryFriendsStore(() => NOW.getTime());
    const email = new MemoryEmailSender();
    const push = new RecordingPusher();
    const vars: Record<string, string | undefined> = { LHF_FRIENDS_PEPPER: PEPPER };
    const common = { now: () => NOW, env: (k: string) => vars[k], version: { fetchFn: MANIFEST as unknown as typeof fetch } };
    const verifyDeps: PennVerifyDeps = { store, email, randomCode: () => "424242", ...common };
    const friendsDeps: FriendsDeps = { store, push, ...common };
    const request = (who: string | null, body: unknown, headers: Record<string, string>) =>
      new Request("http://edge.test/functions/v1/x", {
        method: "POST",
        headers: { "content-type": "application/json", ...(who ? { authorization: `Bearer user-${who}` } : {}), ...headers },
        body: typeof body === "string" ? body : JSON.stringify(body),
      });
    await run({
      store,
      email,
      push,
      vars,
      verify: (who, body, headers = OK_VERSION) => handlePennVerify(request(who, body, headers), verifyDeps),
      friends: (who, body, headers = OK_VERSION) => handleFriends(request(who, body, headers), friendsDeps),
    });
  } finally {
    resetVersionCache();
    stub.restore();
  }
}

async function signUp(s: Server, who: string, email: string, first: string, last: string, phone: string): Promise<void> {
  assert.strictEqual((await s.verify(who, { action: "send", email })).status, 200);
  const checked = await s.verify(who, { action: "check", email, code: "424242" });
  assert.deepStrictEqual(await checked.json(), { verified: true });
  const profile = await s.verify(who, { action: "profile", firstName: first, lastName: last, phoneHash: phone });
  assert.deepStrictEqual(await profile.json(), { ok: true });
  const visible = await s.friends(who, { action: "settings", visible: true });
  assert.deepStrictEqual(await visible.json(), { visible: true, hiddenCourses: [] });
}

async function captureLogs<T>(run: () => Promise<T>): Promise<{ result: T; lines: string[] }> {
  const lines: string[] = [];
  const log = console.log;
  const error = console.error;
  console.log = (...args: unknown[]) => void lines.push(args.map(String).join(" "));
  console.error = (...args: unknown[]) => void lines.push(args.map(String).join(" "));
  try {
    return { result: await run(), lines };
  } finally {
    console.log = log;
    console.error = error;
  }
}

Deno.test("friends handler: two bearers are two users and complete a whole friendship, logging nothing private", async () => {
  await withServer(async (s) => {
    const mayaPhone = await phoneHashOf("maya");
    const noorPhone = await phoneHashOf("noor");
    const { lines } = await captureLogs(async () => {
      await signUp(s, "maya", "maya1@upenn.edu", "Maya", "Rao", mayaPhone);
      await signUp(s, "noor", "noor1@upenn.edu", "Noor", "Khan", noorPhone);
      assert.strictEqual(s.store.profiles.size, 2);
      assert.ok(s.store.profiles.has(IDS.maya) && s.store.profiles.has(IDS.noor));

      const first = await (await s.friends("maya", { action: "match", hashes: [noorPhone] })).json();
      assert.deepStrictEqual(first, { candidates: [], friends: [], boops: [] });
      const second = await (await s.friends("noor", { action: "match", hashes: [mayaPhone] })).json();
      assert.deepStrictEqual(second.candidates, [{ id: IDS.maya, firstName: "Maya", lastName: "Rao", hash: mayaPhone }]);

      assert.deepStrictEqual(await (await s.friends("maya", { action: "confirm", userId: IDS.noor })).json(), { ok: true });
      assert.deepStrictEqual(await (await s.friends("noor", { action: "confirm", userId: IDS.maya })).json(), { ok: true });
      const list = await (await s.friends("maya", { action: "list" })).json();
      assert.strictEqual(list.friends.length, 1);
      assert.strictEqual(list.friends[0].id, IDS.noor);
      assert.strictEqual(list.friends[0].firstName, "Noor");
      assert.strictEqual(list.friends[0].boop, "can_send");

      assert.deepStrictEqual(await (await s.friends("maya", { action: "boop", userId: IDS.noor, emoji: "👋" })).json(), { sent: true });
      const status = await (await s.verify("maya", { action: "status" })).json();
      assert.strictEqual(status.verified, true);
      assert.strictEqual(status.email, "m•••@upenn.edu");
      assert.strictEqual(status.hasPhone, true);
      assert.strictEqual(status.visible, true);
    });

    const text = lines.join("\n");
    assert.ok(lines.length > 0);
    const secrets = [
      "maya1@upenn.edu",
      "noor1@upenn.edu",
      "424242",
      mayaPhone,
      noorPhone,
      IDS.maya,
      IDS.noor,
      "Maya",
      "Noor",
      "Rao",
      "Khan",
      "👋",
    ];
    for (const secret of secrets) assert.ok(!text.includes(secret), `a log line holds ${secret.slice(0, 6)}`);
    assert.ok(!/[0-9a-f]{64}/.test(text));
    assert.ok(!text.includes("@upenn"));
    assert.ok(text.includes("friends: match hashes=1 matched=1"));
  });
});

Deno.test("friends handler: avatar_set, avatar and avatar_delete are routed and log no picture data", async () => {
  await withServer(async (s) => {
    const mayaPhone = await phoneHashOf("maya");
    const noorPhone = await phoneHashOf("noor");
    const bytes = new Uint8Array(64).fill(0x41);
    bytes.set([0xff, 0xd8, 0xff], 0);
    const jpeg = btoa(String.fromCharCode(...bytes));
    const { lines } = await captureLogs(async () => {
      await signUp(s, "maya", "maya1@upenn.edu", "Maya", "Rao", mayaPhone);
      await signUp(s, "noor", "noor1@upenn.edu", "Noor", "Khan", noorPhone);
      await s.friends("maya", { action: "match", hashes: [noorPhone] });
      await s.friends("noor", { action: "match", hashes: [mayaPhone] });
      await s.friends("maya", { action: "confirm", userId: IDS.noor });
      await s.friends("noor", { action: "confirm", userId: IDS.maya });

      const set = await (await s.friends("maya", { action: "avatar_set", jpeg })).json();
      assert.strictEqual(set.ok, true);
      assert.strictEqual(typeof set.avatar, "number");
      const bad = await s.friends("maya", { action: "avatar_set", jpeg: "AAAA" });
      assert.strictEqual(bad.status, 400);
      assert.strictEqual((await bad.json()).error, "invalid_image");

      assert.deepStrictEqual(await (await s.friends("noor", { action: "avatar", id: IDS.maya })).json(), { jpeg, avatar: set.avatar });
      assert.deepStrictEqual(await (await s.friends("noor", { action: "avatar", id: "no-such-user" })).json(), { jpeg: null });
      const list = await (await s.friends("noor", { action: "list" })).json();
      assert.strictEqual(list.friends[0].avatar, set.avatar);
      assert.strictEqual((await (await s.verify("maya", { action: "status" })).json()).avatar, set.avatar);

      assert.deepStrictEqual(await (await s.friends("maya", { action: "avatar_delete" })).json(), { ok: true });
      assert.deepStrictEqual(await (await s.friends("noor", { action: "avatar", id: IDS.maya })).json(), { jpeg: null });
    });
    const text = lines.join("\n");
    assert.ok(!text.includes(jpeg));
    assert.ok(!text.includes("/9j/"));
  });
});

Deno.test("friends handler: the version header is required and the floor is enforced, but leave always works", async () => {
  await withServer(async (s) => {
    assert.strictEqual((await s.friends("maya", { action: "list" }, {})).status, 426);
    assert.strictEqual((await s.verify("maya", { action: "status" }, {})).status, 426);
    assert.strictEqual((await s.friends("maya", { action: "list" }, { "x-smooth-version": "3.4.0" })).status, 426);
    assert.strictEqual((await s.verify("maya", { action: "send", email: "maya1@upenn.edu" }, { "x-smooth-version": "3.4.0" })).status, 426);
    assert.strictEqual((await s.friends("maya", { action: "list" }, { "x-smooth-version": "3.4.1" })).status, 200);

    for (const headers of [{}, { "x-smooth-version": "3.4.0" }]) {
      const friendsLeave = await s.friends("maya", { action: "leave" }, headers);
      assert.strictEqual(friendsLeave.status, 200);
      assert.deepStrictEqual(await friendsLeave.json(), { left: true });
      assert.strictEqual((await s.verify("maya", { action: "leave" }, headers)).status, 200);
    }
  });
});

Deno.test("friends handler: no bearer is 401 and a bad token is 401", async () => {
  await withServer(async (s) => {
    assert.strictEqual((await s.friends(null, { action: "list" })).status, 401);
    assert.strictEqual((await s.verify(null, { action: "status" })).status, 401);
    assert.strictEqual((await s.friends("stranger", { action: "list" })).status, 401);
  });
});

Deno.test("friends handler: a linked device is refused", async () => {
  await withServer(async (s) => {
    const a = await s.friends("linked", { action: "list" });
    assert.strictEqual(a.status, 403);
    assert.strictEqual((await a.json()).error, "forbidden");
    assert.strictEqual((await s.verify("linked", { action: "status" })).status, 403);
    assert.strictEqual((await s.friends("linked", { action: "leave" })).status, 403);
  });
});

Deno.test("friends handler: the kill switch is a 503, except leave (and status on penn-verify)", async () => {
  await withServer(async (s) => {
    s.vars.LHF_FRIENDS_DISABLED = "1";
    const list = await s.friends("maya", { action: "list" });
    assert.strictEqual(list.status, 503);
    assert.strictEqual((await list.json()).error, "disabled");
    assert.strictEqual((await s.verify("maya", { action: "send", email: "maya1@upenn.edu" })).status, 503);
    assert.strictEqual((await s.verify("maya", { action: "status" })).status, 200);
    assert.strictEqual((await s.friends("maya", { action: "leave" })).status, 200);
    assert.strictEqual((await s.verify("maya", { action: "leave" })).status, 200);
    assert.strictEqual(s.email.sent.length, 0);
  });
});

Deno.test("friends handler: unknown action 400, bad JSON 400, oversized 413, wrong method 405, OPTIONS 204", async () => {
  await withServer(async (s) => {
    const unknown = await s.friends("maya", { action: "dance" });
    assert.strictEqual(unknown.status, 400);
    assert.strictEqual((await s.friends("maya", { nope: true })).status, 400);
    assert.strictEqual((await s.friends("maya", "{not json")).status, 400);
    assert.strictEqual((await s.friends("maya", "[1,2]")).status, 400);
    assert.strictEqual((await s.verify("maya", { action: "dance" })).status, 400);

    const bigFriends = await s.friends("maya", JSON.stringify({ action: "list", pad: "x".repeat(300 * 1024) }));
    assert.strictEqual(bigFriends.status, 413);
    const bigVerify = await s.verify("maya", JSON.stringify({ action: "status", pad: "x".repeat(20 * 1024) }));
    assert.strictEqual(bigVerify.status, 413);
    // 20 KB is fine for `friends` (cap 256 KB) but not for penn-verify (cap 16 KB).
    const smallEnough = await s.friends("maya", JSON.stringify({ action: "list", pad: "x".repeat(20 * 1024) }));
    assert.strictEqual(smallEnough.status, 200);

    const deps: FriendsDeps = { store: s.store, push: s.push, env: () => undefined };
    assert.strictEqual((await handleFriends(new Request("http://edge.test/friends"), deps)).status, 405);
    assert.strictEqual((await handleFriends(new Request("http://edge.test/friends", { method: "OPTIONS" }), deps)).status, 204);
    const verifyDeps: PennVerifyDeps = { store: s.store, email: s.email, env: () => undefined };
    assert.strictEqual((await handlePennVerify(new Request("http://edge.test/penn-verify", { method: "OPTIONS" }), verifyDeps)).status, 204);
    assert.strictEqual((await handlePennVerify(new Request("http://edge.test/penn-verify"), verifyDeps)).status, 405);
  });
});

Deno.test("friends handler: a missing or short pepper is a 500 and nothing is stored", async () => {
  await withServer(async (s) => {
    s.vars.LHF_FRIENDS_PEPPER = undefined;
    const missing = await s.verify("maya", { action: "send", email: "maya1@upenn.edu" });
    assert.strictEqual(missing.status, 500);
    assert.strictEqual((await missing.json()).error, "server_misconfigured");
    s.vars.LHF_FRIENDS_PEPPER = "short";
    assert.strictEqual((await s.friends("maya", { action: "list" })).status, 500);
    assert.strictEqual(s.email.sent.length, 0);
    assert.strictEqual(s.store.codes.size, 0);
  });
});

Deno.test("friends handler: every code failure over the wire is the same response", async () => {
  await withServer(async (s) => {
    const bodies: string[] = [];
    // No code at all.
    const none = await s.verify("maya", { action: "check", email: "maya1@upenn.edu", code: "424242" });
    bodies.push(`${none.status} ${await none.text()}`);
    // A wrong code.
    await s.verify("maya", { action: "send", email: "maya1@upenn.edu" });
    const wrong = await s.verify("maya", { action: "check", email: "maya1@upenn.edu", code: "000000" });
    bodies.push(`${wrong.status} ${await wrong.text()}`);
    // The wrong address.
    const other = await s.verify("maya", { action: "check", email: "noor1@upenn.edu", code: "424242" });
    bodies.push(`${other.status} ${await other.text()}`);
    for (const b of bodies) assert.strictEqual(b, bodies[0]);
    assert.ok(bodies[0].startsWith("400 "));
    assert.ok(bodies[0].includes("invalid_code"));
  });
});

Deno.test("friends handler: a send to a non-Penn address is a 400 and the provider failing is a 502", async () => {
  await withServer(async (s) => {
    assert.strictEqual((await s.verify("maya", { action: "send", email: "maya1@gmail.com" })).status, 400);
    s.email.ok = false;
    const failed = await s.verify("maya", { action: "send", email: "maya1@upenn.edu" });
    assert.strictEqual(failed.status, 502);
    assert.strictEqual((await failed.json()).error, "email_failed");
  });
});
