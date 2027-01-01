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
import { BOX_PEPPER, installLocalOnlyFetch, isLoopback, reply, userIdFor } from "./friends-box-core.ts";

export { userIdFor };

const DEMO_COURSE_IDS: Record<string, string> = { "CIS 1210": "900001", "ECON 1": "900002" };

export interface BoxOptions {
  port: number;
  codesFile: string;
  fixtures: string;
  log?: (line: string) => void;
}

export function startBox(options: BoxOptions): { port: number; close: () => Promise<void> } {
  const log = options.log ?? ((line: string) => console.log(line));
  const restore = installLocalOnlyFetch();

  const fixtureFetch = (async (input: string | URL | Request) => {
    const m = /\/(\d{4}[ABC])\/courses\/([A-Z0-9-]+)\/$/.exec(new URL(new Request(input).url).pathname);
    if (!m) return reply(404, {});
    // The box is a closed world dated by its fixtures, but the handlers ask
    // for the semester the real calendar is in. On 2027-01-01 that became
    // 2027A, which has no file, and "same professor" went quiet in the rig.
    // So a semester later than every fixture of the course is answered with
    // the newest one: the fixtures' latest term stands for "now".
    const candidates = [m[1]];
    try {
      const have: string[] = [];
      for await (const f of Deno.readDir(options.fixtures)) {
        const fm = /^(\d{4}[ABC])-(.+)\.json$/.exec(f.name);
        if (fm && fm[2] === m[2]) have.push(fm[1]);
      }
      have.sort();
      const newest = have[have.length - 1];
      if (newest && m[1] > newest) candidates.push(newest);
    } catch { /* no fixtures folder: the exact name below decides */ }
    for (const sem of candidates) {
      try {
        return reply(200, JSON.parse(await Deno.readTextFile(`${options.fixtures}/${sem}-${m[2]}.json`)));
      } catch { /* try the next */ }
    }
    return reply(404, {});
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
      restore();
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
