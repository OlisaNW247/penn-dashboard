// "Two phones in a box": the real `penn-verify` and `friends` handlers on
// 127.0.0.1 with one shared in-memory store, so two simulators can walk the
// friends feature end to end (`scripts/friends-box.sh`). Nothing here is
// deployed and nothing here reaches a real server: it refuses to start beside
// real Supabase settings, stubs the two GoTrue/PostgREST calls `requireUser`
// makes, and throws on any other request that is not loopback.
//
//   deno run --allow-net=127.0.0.1 --allow-env --allow-read --allow-write \
//     scripts/serve-friends.ts [--port 8787] [--codes-file path] [--fixtures dir]
//
// The "inbox" is the codes file: one `{"email","code","at"}` line per code.
// A caller is `Authorization: Bearer local-<name>`.
import { handlePennVerify, type PennVerifyDeps } from "../supabase/functions/penn-verify/index.ts";
import { type FriendsDeps, handleFriends } from "../supabase/functions/friends/index.ts";
import { MemoryFriendsStore } from "../supabase/functions/_shared/friendsStoreMemory.ts";

// Fixed test values, never read from the real environment.
const BOX_PEPPER = "friends-box-pepper-not-a-secret-0123456789";
const AUTH_HOST = "box.invalid";
const STUB_ENV: Record<string, string> = {
  SUPABASE_URL: `http://${AUTH_HOST}`,
  SUPABASE_ANON_KEY: "box-anon",
  SUPABASE_SERVICE_ROLE_KEY: "box-service",
};
const DEMO_COURSE_IDS: Record<string, string> = { "CIS 1210": "900001", "ECON 1": "900002" };

export interface BoxOptions {
  port: number;
  codesFile: string;
  fixtures: string;
  log?: (line: string) => void;
}

export async function userIdFor(name: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`friends-box:${name}`)));
  const hex = Array.from(digest.slice(0, 16), (b) => b.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-8${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

const isLoopback = (host: string) => host === "127.0.0.1" || host === "::1" || host === "localhost" || host === "[::1]";

export function startBox(options: BoxOptions): { port: number; close: () => Promise<void> } {
  if (Deno.env.get("SUPABASE_URL") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")) {
    throw new Error("refusing to start: SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY is set");
  }
  const log = options.log ?? ((line: string) => console.log(line));
  const previousAnon = Deno.env.get("SUPABASE_ANON_KEY");
  for (const [k, v] of Object.entries(STUB_ENV)) Deno.env.set(k, v);

  const realFetch = globalThis.fetch;
  globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const request = new Request(input, init);
    const url = new URL(request.url);
    if (url.hostname === AUTH_HOST) {
      if (url.pathname === "/auth/v1/user") {
        const m = /^Bearer local-([a-z0-9]{1,20})$/.exec(request.headers.get("authorization") ?? "");
        if (!m) return reply(401, { code: 401, error_code: "bad_jwt", msg: "invalid JWT" });
        return reply(200, {
          id: await userIdFor(m[1]),
          aud: "authenticated",
          role: "authenticated",
          app_metadata: {},
          user_metadata: {},
          created_at: "2026-01-01T00:00:00Z",
        });
      }
      // No linked devices in the box.
      if (url.pathname.startsWith("/rest/v1/device_links")) return reply(200, []);
      return reply(404, {});
    }
    if (isLoopback(url.hostname)) return realFetch(request);
    throw new Error("the friends box never uses the network");
  }) as typeof fetch;

  const fixtureFetch = (async (input: string | URL | Request) => {
    const m = /\/(\d{4}[ABC])\/courses\/([A-Z0-9-]+)\/$/.exec(new URL(new Request(input).url).pathname);
    if (!m) return reply(404, {});
    try {
      return reply(200, JSON.parse(await Deno.readTextFile(`${options.fixtures}/${m[1]}-${m[2]}.json`)));
    } catch {
      return reply(404, {});
    }
  }) as typeof fetch;

  let store = new MemoryFriendsStore();
  const env = (k: string) => (k === "LHF_FRIENDS_PEPPER" ? BOX_PEPPER : undefined);
  // No update floor in the box: the manifest is never fetched.
  const version = { fetchFn: (() => Promise.resolve(reply(200, {}))) as typeof fetch };
  const email = {
    async sendCode(to: string, code: string): Promise<boolean> {
      await Deno.writeTextFile(options.codesFile, JSON.stringify({ email: to, code, at: new Date().toISOString() }) + "\n", {
        append: true,
      });
      return true;
    },
  };
  const push = { send: () => Promise.resolve({ gone: [] }) };
  const verifyDeps = (): PennVerifyDeps => ({ store, email, env, version });
  const friendsDeps = (): FriendsDeps => ({ store, push, env, version, fetchImpl: fixtureFetch });

  async function codes(): Promise<unknown[]> {
    try {
      const text = await Deno.readTextFile(options.codesFile);
      return text.split("\n").filter(Boolean).map((l) => JSON.parse(l));
    } catch {
      return [];
    }
  }

  async function box(req: Request, path: string): Promise<Response> {
    if (req.method === "GET" && path === "/_box/state") {
      return reply(200, {
        profiles: store.profiles.size,
        visible: [...store.profiles.values()].filter((p) => p.visible).length,
        pendingCodes: store.codes.size,
        matches: store.matches.size,
        boops: store.boops.size,
        enrollments: store.enrollments.length,
        pastCourses: [...store.past.values()].reduce((n, l) => n + l.length, 0),
        codesSent: (await codes()).length,
      });
    }
    if (req.method === "GET" && path === "/_box/codes") return reply(200, await codes());
    if (req.method === "POST" && path === "/_box/reset") {
      store = new MemoryFriendsStore();
      await Deno.writeTextFile(options.codesFile, "");
      return reply(200, { ok: true });
    }
    if (req.method === "POST" && path === "/_box/enroll") {
      const body = await req.json().catch(() => null);
      const user = body?.user;
      if (typeof user !== "string" || !/^[a-z0-9]{1,20}$/.test(user) || !Array.isArray(body?.courses)) {
        return reply(400, { error: "bad_request" });
      }
      const id = await userIdFor(user);
      for (const c of body.courses) {
        if (typeof c?.code !== "string") return reply(400, { error: "bad_request" });
        const courseId = DEMO_COURSE_IDS[c.code] ?? c.code.replace(/\s+/g, "-");
        store.setEnrollment(id, courseId, c.code, c.title ?? null, null, new Date(), c.section ?? null);
      }
      return reply(200, { ok: true, enrolled: body.courses.length });
    }
    return reply(404, { error: "not_found" });
  }

  const server = Deno.serve({ hostname: "127.0.0.1", port: options.port, onListen: () => {} }, async (req, info) => {
    const started = performance.now();
    const path = new URL(req.url).pathname;
    let action = "-";
    let res: Response;
    try {
      if (path.startsWith("/_box/")) {
        res = isLoopback(info.remoteAddr.hostname) ? await box(req, path) : reply(403, { error: "forbidden" });
      } else if (path === "/functions/v1/penn-verify" || path === "/functions/v1/friends") {
        try {
          const a = (await req.clone().json())?.action;
          if (typeof a === "string" && /^[a-z_]{1,30}$/.test(a)) action = a;
        } catch { /* the handler answers for a bad body */ }
        res = path.endsWith("/friends") ? await handleFriends(req, friendsDeps()) : await handlePennVerify(req, verifyDeps());
      } else {
        res = reply(404, { error: "not_found" });
      }
    } catch (err) {
      console.error("serve-friends error:", err instanceof Error ? err.constructor.name : typeof err);
      res = reply(500, { error: "internal_error" });
    }
    log(`${req.method} ${path} ${action} ${res.status} ${Math.round(performance.now() - started)}ms`);
    return res;
  });

  return {
    port: (server.addr as Deno.NetAddr).port,
    close: async () => {
      await server.shutdown();
      globalThis.fetch = realFetch;
      for (const k of Object.keys(STUB_ENV)) Deno.env.delete(k);
      if (previousAnon !== undefined) Deno.env.set("SUPABASE_ANON_KEY", previousAnon);
    },
  };
}

if (import.meta.main) {
  const arg = (name: string, fallback: string) => {
    const i = Deno.args.indexOf(name);
    return i >= 0 && i + 1 < Deno.args.length ? Deno.args[i + 1] : fallback;
  };
  const { port } = startBox({
    port: Number(arg("--port", "8787")),
    codesFile: arg("--codes-file", "./friends-box-codes.jsonl"),
    fixtures: arg("--fixtures", new URL("../test/fixtures/friends-box/", import.meta.url).pathname),
  });
  console.log(`friends box on http://127.0.0.1:${port}/functions/v1`);
}
