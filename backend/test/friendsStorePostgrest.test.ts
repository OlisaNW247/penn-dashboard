// Pins what `PostgrestFriendsStore` sends: the rpc names and parameters of
// the atomic operations, the mapping of their answers, that empty lists make
// no request, that long `.in()` lists are chunked, that a match upload never
// resets a decision, and that an error is thrown and not swallowed. The real
// client builds the requests; only `fetch` is replaced.
import { strict as assert } from "node:assert";
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.115.0";
import { bytesToPgHex, pgHexToBytes, PostgrestFriendsStore } from "../supabase/functions/_shared/friendsStorePostgrest.ts";

interface Seen {
  method: string;
  path: string;
  query: string;
  body: unknown;
}

/** An answer with a status other than 200. */
class Failure {
  constructor(public readonly status: number, public readonly body: unknown) {}
}

async function withStub<T>(
  answer: (seen: Seen) => unknown,
  run: (store: PostgrestFriendsStore, seen: Seen[]) => Promise<T>,
): Promise<T> {
  const original = globalThis.fetch;
  const seen: Seen[] = [];
  globalThis.fetch = (async (input: Request | URL | string, init?: RequestInit) => {
    const request = input instanceof Request ? input : new Request(String(input), init);
    const url = new URL(request.url);
    const text = await request.clone().text();
    const entry: Seen = {
      method: request.method,
      path: url.pathname.replace("/rest/v1/", ""),
      query: decodeURIComponent(url.search.slice(1)),
      body: text ? JSON.parse(text) : null,
    };
    seen.push(entry);
    const a = answer(entry);
    if (a instanceof Failure) {
      return new Response(JSON.stringify(a.body), { status: a.status, headers: { "content-type": "application/json" } });
    }
    return new Response(JSON.stringify(a), { status: 200, headers: { "content-type": "application/json" } });
  }) as typeof fetch;
  try {
    const client = createClient("http://supabase.test", "service-key", { auth: { persistSession: false, autoRefreshToken: false } });
    return await run(new PostgrestFriendsStore(client as unknown as SupabaseClient), seen);
  } finally {
    globalThis.fetch = original;
  }
}

const NOW = new Date("2026-12-19T12:00:00Z");

Deno.test("friends store: rateCheck and bumpCodeAttempts call their rpc with named parameters", async () => {
  await withStub(
    (s) => (s.path === "rpc/friend_rate_check" ? false : 0),
    async (store, seen) => {
      assert.strictEqual(await store.rateCheck("send:u:abc", 5, 3600), false);
      assert.strictEqual(seen[0].method + " " + seen[0].path, "POST rpc/friend_rate_check");
      assert.deepStrictEqual(seen[0].body, { p_key: "send:u:abc", p_limit: 5, p_window_seconds: 3600 });

      assert.strictEqual(await store.bumpCodeAttempts("u1"), 0);
      assert.strictEqual(seen[1].path, "rpc/friend_bump_code_attempts");
      assert.deepStrictEqual(seen[1].body, { p_user: "u1" });
    },
  );
});

Deno.test("friends store: rateCheck is true only when the rpc says true", async () => {
  await withStub(
    () => true,
    async (store) => {
      assert.strictEqual(await store.rateCheck("k", 1, 60), true);
    },
  );
});

Deno.test("friends store: claimPhone maps the rpc's text answer", async () => {
  let answer = "held";
  await withStub(
    () => answer,
    async (store, seen) => {
      assert.strictEqual(await store.claimPhone("u1", "a".repeat(64), NOW), "held");
      assert.strictEqual(seen[0].path, "rpc/friend_claim_phone");
      assert.deepStrictEqual(seen[0].body, { p_user: "u1", p_hmac: "a".repeat(64) });
      answer = "contested";
      assert.strictEqual(await store.claimPhone("u2", "a".repeat(64), NOW), "contested");
    },
  );
});

Deno.test("friends store: sendBoop passes the ids and the emoji and returns the boolean", async () => {
  let answer = true;
  await withStub(
    () => answer,
    async (store, seen) => {
      assert.strictEqual(await store.sendBoop("u1", "u2", "👋", NOW), true);
      assert.strictEqual(seen[0].path, "rpc/friend_send_boop");
      assert.deepStrictEqual(seen[0].body, { p_from: "u1", p_to: "u2", p_emoji: "👋" });
      answer = false;
      assert.strictEqual(await store.sendBoop("u1", "u2", "👋", NOW), false);
    },
  );
});

Deno.test("friends store: sweep sends only the stale cut-off and returns the count", async () => {
  await withStub(
    () => 7,
    async (store, seen) => {
      assert.strictEqual(await store.sweep(NOW, new Date("2026-09-20T00:00:00Z")), 7);
      assert.strictEqual(seen[0].path, "rpc/friend_sweep");
      assert.deepStrictEqual(seen[0].body, { p_stale_before: "2026-09-20T00:00:00.000Z" });
    },
  );
});

Deno.test("friends store: an empty list makes no request", async () => {
  await withStub(
    () => [],
    async (store, seen) => {
      assert.deepStrictEqual(await store.getProfiles([]), []);
      assert.deepStrictEqual(await store.profilesByPhoneHmacs([]), []);
      assert.deepStrictEqual(await store.matchesTo("u1", []), []);
      assert.deepStrictEqual(await store.pastCourses(["u1"], []), []);
      assert.deepStrictEqual(await store.currentCourses([], NOW), []);
      assert.strictEqual((await store.hiddenCourses([])).size, 0);
      await store.recordMatches("u1", [], NOW);
      await store.markBoopsSeen("u1", [], NOW);
      assert.strictEqual(seen.length, 0);
    },
  );
});

Deno.test("friends store: an in() list over 200 values is chunked", async () => {
  await withStub(
    () => [],
    async (store, seen) => {
      const ids = Array.from({ length: 450 }, (_, i) => `u${i}`);
      await store.getProfiles(ids);
      assert.strictEqual(seen.length, 3);
      const sizes = seen.map((s) => {
        const m = /user_id=in\.\(([^)]*)\)/.exec(s.query);
        assert.ok(m, `no in() list in ${s.query}`);
        return m[1].split(",").length;
      });
      assert.deepStrictEqual(sizes, [200, 200, 50]);
      for (const s of seen) assert.strictEqual(s.method + " " + s.path, "GET friend_profiles");
    },
  );
});

Deno.test("friends store: currentCourses reads enrollments then courses and joins them in code", async () => {
  await withStub(
    (s) => {
      if (s.path === "enrollments") {
        return [
          { user_id: "u1", course_id: 11, last_seen_at: "2026-12-10T00:00:00Z" },
          { user_id: "u2", course_id: 11, last_seen_at: "2026-12-11T00:00:00Z" },
          { user_id: "u2", course_id: 12, last_seen_at: "2026-12-11T00:00:00Z" },
        ];
      }
      if (s.path === "courses") return [{ course_id: 11, code: "CIS 2400", name: "Machine Org", term: "fall 2026" }];
      return [];
    },
    async (store, seen) => {
      const rows = await store.currentCourses(["u1", "u2"], new Date("2026-11-01T00:00:00Z"));
      assert.strictEqual(seen.length, 2);
      assert.strictEqual(seen[0].path, "enrollments");
      assert.match(seen[0].query, /user_id=in\.\(u1,u2\)/);
      assert.match(seen[0].query, /last_seen_at=gte\.2026-11-01T00:00:00\.000Z/);
      assert.strictEqual(seen[1].path, "courses");
      assert.match(seen[1].query, /course_id=in\.\(11,12\)/);
      // Course 12 has no courses row, so it has no code and is left out.
      assert.deepStrictEqual(rows, [
        { userId: "u1", courseId: "11", code: "CIS 2400", name: "Machine Org", term: "fall 2026" },
        { userId: "u2", courseId: "11", code: "CIS 2400", name: "Machine Org", term: "fall 2026" },
      ]);
    },
  );
});

Deno.test("friends store: recordMatches inserts new rows and only moves last_seen_at on existing ones", async () => {
  await withStub(
    (s) => (s.method === "GET" ? [{ other_id: "b" }] : null),
    async (store, seen) => {
      await store.recordMatches("a", ["b", "c"], NOW);
      assert.strictEqual(seen.length, 3);

      assert.strictEqual(seen[0].method + " " + seen[0].path, "GET friend_matches");
      assert.match(seen[0].query, /user_id=eq\.a/);
      assert.match(seen[0].query, /other_id=in\.\(b,c\)/);

      assert.strictEqual(seen[1].method + " " + seen[1].path, "POST friend_matches");
      assert.match(seen[1].query, /on_conflict=user_id,other_id/);
      assert.deepStrictEqual(seen[1].body, [
        { user_id: "a", other_id: "c", matched_at: NOW.toISOString(), last_seen_at: NOW.toISOString() },
      ]);

      assert.strictEqual(seen[2].method + " " + seen[2].path, "PATCH friend_matches");
      assert.match(seen[2].query, /user_id=eq\.a/);
      assert.match(seen[2].query, /other_id=in\.\(b\)/);
      assert.deepStrictEqual(seen[2].body, { last_seen_at: NOW.toISOString() });
      // No write names a decision column, so none can be reset.
      for (const s of seen) assert.ok(!JSON.stringify(s.body).includes("confirmed_at"));
    },
  );
});

Deno.test("friends store: boop rows are addressed by the ordered pair and the receiver's side", async () => {
  await withStub(
    () => [],
    async (store, seen) => {
      await store.deleteBoopsBetween("u9", "u1");
      assert.strictEqual(seen[0].method + " " + seen[0].path, "DELETE friend_boops");
      assert.match(seen[0].query, /user_lo=eq\.u1/);
      assert.match(seen[0].query, /user_hi=eq\.u9/);

      await store.markBoopsSeen("me", ["a", "me", "b"], NOW);
      assert.strictEqual(seen.length, 3);
      assert.match(seen[1].query, /user_lo=eq\.me/);
      assert.match(seen[2].query, /user_hi=eq\.me/);
      for (const s of seen.slice(1)) {
        assert.strictEqual(s.method + " " + s.path, "PATCH friend_boops");
        assert.match(s.query, /last_from=in\.\(a,b\)/);
        assert.match(s.query, /seen_at=is\.null/);
        assert.deepStrictEqual(s.body, { seen_at: NOW.toISOString() });
      }
    },
  );
});

Deno.test("friends store: a PostgREST error is thrown, not swallowed", async () => {
  await withStub(
    () => new Failure(500, { message: "boom", code: "XX000", details: null, hint: null }),
    async (store) => {
      await assert.rejects(() => store.rateCheck("k", 1, 60));
      await assert.rejects(() => store.getProfile("u1"));
      await assert.rejects(() => store.matchesFrom("u1"));
      await assert.rejects(() => store.sendBoop("u1", "u2", "👋", NOW));
    },
  );
});

Deno.test("friends store: phone hashes are chunked at 40, not 200", async () => {
  await withStub(
    () => [],
    async (store, seen) => {
      const hashes = Array.from({ length: 100 }, (_, i) => i.toString(16).padStart(64, "0"));
      await store.profilesByPhoneHmacs(hashes);
      const sizes = seen.map((s) => {
        const m = /phone_hmac=in\.\(([^)]*)\)/.exec(s.query);
        assert.ok(m, `no in() list in ${s.query}`);
        return m[1].split(",").length;
      });
      assert.deepStrictEqual(sizes, [40, 40, 20]);
      // 64 hex characters each: a chunk's URL stays small.
      for (const s of seen) assert.ok(s.query.length < 4000, String(s.query.length));
    },
  );
});

Deno.test("friends store: blocks and boops are paged past 1000 rows", async () => {
  const calls = new Map<string, number>();
  const nth = (key: string) => {
    const n = (calls.get(key) ?? 0) + 1;
    calls.set(key, n);
    return n;
  };
  await withStub(
    (s) => {
      if (s.path === "friend_blocks" && s.query.includes("user_id=eq.me")) {
        return nth("mine") === 1 ? Array.from({ length: 1000 }, (_, i) => ({ blocked_id: `b${i}` })) : [{ blocked_id: "last" }];
      }
      if (s.path === "friend_blocks") return [{ user_id: "x" }];
      if (s.path === "friend_boops" && s.query.includes("user_lo=eq.me")) {
        return nth("lo") === 1
          ? Array.from({ length: 1000 }, (_, i) => ({ user_lo: "me", user_hi: `h${i}`, last_from: "me", emoji: "👋", last_at: "2026-12-19T00:00:00Z", seen_at: null }))
          : [];
      }
      return [];
    },
    async (store, seen) => {
      const b = await store.blocks("me");
      assert.strictEqual(b.blocked.length, 1001);
      assert.strictEqual(b.blocked[1000], "last");
      assert.deepStrictEqual(b.blockedBy, ["x"]);
      assert.strictEqual(seen.length, 3);

      seen.length = 0;
      const boops = await store.boopsOf("me");
      assert.strictEqual(boops.length, 1000);
      // Two reads of the lo side (the second is the short page that ends it) and one of the hi side.
      assert.strictEqual(seen.length, 3);
      for (const s of seen) assert.match(s.query, /order=/);
    },
  );
});

Deno.test("friends store: pictures travel as \\x hex strings and versions are whole seconds", async () => {
  const bytes = new Uint8Array([0xff, 0xd8, 0xff, 0x00, 0x0a]);
  assert.strictEqual(bytesToPgHex(bytes), "\\xffd8ff000a");
  assert.deepStrictEqual(pgHexToBytes("\\xffd8ff000a"), bytes);
  assert.deepStrictEqual(pgHexToBytes("\\xFFD8FF000A"), bytes);
  assert.deepStrictEqual(pgHexToBytes("\\x"), new Uint8Array(0));
  for (const bad of ["ffd8ff", "\\xffd8f", "\\xzz", 5, null]) assert.throws(() => pgHexToBytes(bad));

  await withStub(
    (s) => (s.method === "GET" ? [{ jpeg: "\\xffd8ff000a", updated_at: "2026-12-19T12:00:00.250+00:00" }] : []),
    async (store, seen) => {
      const version = await store.setAvatar("u1", bytes, new Date("2026-12-19T12:00:00.750Z"));
      assert.strictEqual(version, Math.floor(Date.parse("2026-12-19T12:00:00Z") / 1000));
      assert.strictEqual(seen[0].method + " " + seen[0].path, "POST friend_avatars");
      assert.match(seen[0].query, /on_conflict=user_id/);
      assert.deepStrictEqual(seen[0].body, { user_id: "u1", jpeg: "\\xffd8ff000a", updated_at: "2026-12-19T12:00:00.750Z" });

      const got = await store.avatar("u1");
      assert.strictEqual(seen[1].method + " " + seen[1].path, "GET friend_avatars");
      assert.match(seen[1].query, /user_id=eq\.u1/);
      assert.deepStrictEqual(got, { jpeg: bytes, version });

      await store.deleteAvatar("u1");
      assert.strictEqual(seen[2].method + " " + seen[2].path, "DELETE friend_avatars");
      assert.match(seen[2].query, /user_id=eq\.u1/);
    },
  );
});

Deno.test("friends store: avatarVersions never selects the bytes, chunks at 40 and skips an empty list", async () => {
  await withStub(
    (s) => (s.query.includes("u0,") ? [{ user_id: "u0", updated_at: "2026-12-19T12:00:05+00:00" }] : []),
    async (store, seen) => {
      assert.strictEqual((await store.avatarVersions([])).size, 0);
      assert.strictEqual(seen.length, 0);
      const ids = Array.from({ length: 90 }, (_, i) => `u${i}`);
      const versions = await store.avatarVersions(ids);
      assert.strictEqual(seen.length, 3);
      for (const s of seen) {
        assert.strictEqual(s.method + " " + s.path, "GET friend_avatars");
        assert.ok(!s.query.includes("jpeg"), s.query);
      }
      const sizes = seen.map((s) => /user_id=in\.\(([^)]*)\)/.exec(s.query)![1].split(",").length);
      assert.deepStrictEqual(sizes, [40, 40, 10]);
      assert.deepStrictEqual([...versions], [["u0", Math.floor(Date.parse("2026-12-19T12:00:05Z") / 1000)]]);
    },
  );
});

Deno.test("friends store: a missing picture is null and an error is thrown", async () => {
  await withStub(
    () => [],
    async (store) => {
      assert.strictEqual(await store.avatar("u1"), null);
    },
  );
  await withStub(
    () => new Failure(500, { message: "boom", code: "XX000", details: null, hint: null }),
    async (store) => {
      await assert.rejects(() => store.avatar("u1"));
      await assert.rejects(() => store.setAvatar("u1", new Uint8Array([1, 2, 3, 4]), NOW));
      await assert.rejects(() => store.avatarVersions(["u1"]));
    },
  );
});
