// What the two local rigs share: the "two phones in a box" server
// (`serve-friends.ts`) and the simulated campus (`friends-campus.ts`). Both run
// the real handlers against the in-memory store, so both need the same three
// things: a fixed test pepper, a way from a `local-<name>` bearer to a user id,
// and a `fetch` that answers the two GoTrue/PostgREST calls `requireUser`
// makes and refuses to touch the network for anything else.

// Fixed test values, never read from the real environment.
export const BOX_PEPPER = "friends-box-pepper-not-a-secret-0123456789";
export const AUTH_HOST = "box.invalid";
export const STUB_ENV: Record<string, string> = {
  SUPABASE_URL: `http://${AUTH_HOST}`,
  SUPABASE_ANON_KEY: "box-anon",
  SUPABASE_SERVICE_ROLE_KEY: "box-service",
};

export async function userIdFor(name: string): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(`friends-box:${name}`)));
  const hex = Array.from(digest.slice(0, 16), (b) => b.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-8${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

export const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

export const isLoopback = (host: string) => host === "127.0.0.1" || host === "::1" || host === "localhost" || host === "[::1]";

/** Sets the stub environment and replaces `fetch`. Refuses to start beside
 *  real Supabase settings. The returned function puts everything back. */
export function installLocalOnlyFetch(): () => void {
  if (Deno.env.get("SUPABASE_URL") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")) {
    throw new Error("refusing to start: SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY is set");
  }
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

  return () => {
    globalThis.fetch = realFetch;
    for (const k of Object.keys(STUB_ENV)) Deno.env.delete(k);
    if (previousAnon !== undefined) Deno.env.set("SUPABASE_ANON_KEY", previousAnon);
  };
}
