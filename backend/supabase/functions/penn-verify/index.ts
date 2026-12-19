// The `penn-verify` edge function (docs/FRIENDS_BACKEND.md): proves that an
// anonymous Smooth account belongs to a Penn student by mailing a six-digit
// code to a Penn address, then holds the student's friends profile (name,
// phone claim, class year). The rules are in `_shared/friends.ts`; this file
// is the doorway: the version floor, the bearer, the kill switch, the body
// size and the single catch that turns an HttpError into a response.
//
// `leave` and `status` are never behind the kill switch, and `leave` is not
// behind the version floor either: a student must always be able to take
// their data off the server, the way `delete-account` is never gated.
//
// Logs the action and nothing else: never an address, a code, a name or an id.
import { createClient } from "npm:@supabase/supabase-js@2.115.0";
import { corsHeaders, errorResponse, HttpError, json } from "../_shared/http.ts";
import { enforceMinimumVersion, type VersionOptions } from "../_shared/version.ts";
import { requireUser } from "../_shared/auth.ts";
import { type EmailSender, ResendEmailSender } from "../_shared/email.ts";
import type { FriendsStore } from "../_shared/friendsStore.ts";
import { PostgrestFriendsStore } from "../_shared/friendsStorePostgrest.ts";
import { checkEmailCode, leaveFriends, requirePepper, sendEmailCode, setProfile, statusOf } from "../_shared/friends.ts";

const MAX_BODY_BYTES = 16 * 1024;

export interface PennVerifyDeps {
  store: FriendsStore;
  email: EmailSender;
  now?: () => Date;
  /** Environment lookup; defaults to `Deno.env`. Tests pass their own. */
  env?: (key: string) => string | undefined;
  /** Passed through to the version check (tests inject a manifest). */
  version?: Partial<VersionOptions>;
  /** Tests give a fixed code. */
  randomCode?: () => string;
}

export async function handlePennVerify(req: Request, deps: PennVerifyDeps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  const env = deps.env ?? ((k: string) => Deno.env.get(k));
  try {
    if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "penn-verify only accepts POST");

    const raw = await req.text();
    if (raw.length > MAX_BODY_BYTES) throw new HttpError(413, "payload_too_large", "body is larger than 16 KB");
    let body: unknown = undefined;
    let parsed = true;
    try {
      body = JSON.parse(raw);
    } catch {
      parsed = false;
    }
    const record = typeof body === "object" && body !== null && !Array.isArray(body) ? (body as Record<string, unknown>) : null;
    const action = typeof record?.action === "string" ? record.action : "";

    if (action !== "leave") {
      // The header is required (a new function has no old callers).
      await enforceMinimumVersion(req, {
        headerOptional: false,
        ...deps.version,
        env: (k) => (k === "LHF_REQUIRE_VERSION_HEADER" ? "true" : env(k)),
      });
    }
    const { userId, deviceOwnerLinked } = await requireUser(req);
    // A linked Chrome extension resolves to its owner's id; letting it verify
    // or leave as the owner would be acting as the student.
    if (deviceOwnerLinked) throw new HttpError(403, "forbidden", "this device cannot use friends");
    if (!parsed || !record) throw new HttpError(400, "bad_request", "body is not valid JSON");

    const store = deps.store;
    const now = (deps.now ?? (() => new Date()))();

    if (action === "leave") {
      const result = await leaveFriends(store, userId);
      console.log("penn-verify: leave");
      return json(200, result);
    }
    if (env("LHF_FRIENDS_DISABLED") === "1" && action !== "status") {
      throw new HttpError(503, "disabled", "friends is switched off");
    }
    const pepper = requirePepper(env);

    let result: unknown;
    switch (action) {
      case "send":
        result = await sendEmailCode({ store, pepper, now, email: deps.email, randomCode: deps.randomCode }, userId, record);
        break;
      case "check":
        result = await checkEmailCode({ store, pepper, now, email: deps.email }, userId, record);
        break;
      case "profile":
        result = await setProfile({ store, pepper, now }, userId, record);
        break;
      case "status":
        result = await statusOf({ store, now }, userId);
        break;
      default:
        throw new HttpError(400, "bad_request", "unknown action");
    }
    console.log(`penn-verify: ${action}`);
    return json(200, result);
  } catch (err) {
    if (err instanceof HttpError) {
      console.error(`penn-verify error: ${err.code} (${err.status})`);
      return errorResponse(err.code, err.message, err.status);
    }
    console.error("penn-verify error: unexpected", err instanceof Error ? err.constructor.name : typeof err);
    return errorResponse("internal_error", "unexpected server error", 500);
  }
}

function productionDeps(): PennVerifyDeps {
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return { store: new PostgrestFriendsStore(client), email: new ResendEmailSender() };
}

if (import.meta.main) Deno.serve((req) => handlePennVerify(req, productionDeps()));
