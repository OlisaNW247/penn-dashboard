// The `friends` edge function (docs/FRIENDS_BACKEND.md): contact matching,
// the friend list, classes in common, boops, blocks and reports. Every rule
// lives in `_shared/friends.ts`; this file is the doorway, in the shape of
// `penn-verify` and `sweeper-wake`: the version floor, the bearer, the kill
// switch, the body size and one catch.
//
// `leave` is never behind the kill switch or the version floor.
//
// Logs one line per request, the action name and counts only (`friends:
// match hashes=812 matched=3`): never a hash, id, name, email or emoji.
import { createClient } from "npm:@supabase/supabase-js@2.115.0";
import { corsHeaders, errorResponse, HttpError, json } from "../_shared/http.ts";
import { enforceMinimumVersion, type VersionOptions } from "../_shared/version.ts";
import { requireUser } from "../_shared/auth.ts";
import type { FriendsStore } from "../_shared/friendsStore.ts";
import { PostgrestFriendsStore } from "../_shared/friendsStorePostgrest.ts";
import { ApnsBoopPusher } from "../_shared/friendsPush.ts";
import {
  blockUser,
  boopsSeen,
  type BoopPusher,
  decideMatch,
  deletePushTokenFor,
  fetchAvatar,
  friendDetail,
  type FriendsContext,
  friendsInCourse,
  leaveFriends,
  listBlocked,
  listFriends,
  matchContacts,
  putAvatar,
  putPastCourses,
  putPushToken,
  removeAvatar,
  reportUser,
  requirePepper,
  sendBoopTo,
  setSettings,
  tookCourses,
  unblockUser,
} from "../_shared/friends.ts";

const MAX_BODY_BYTES = 256 * 1024;

export interface FriendsDeps {
  store: FriendsStore;
  push: BoopPusher;
  now?: () => Date;
  /** Environment lookup; defaults to `Deno.env`. Tests pass their own. */
  env?: (key: string) => string | undefined;
  /** Passed through to the version check (tests inject a manifest). */
  version?: Partial<VersionOptions>;
  /** Penn Labs requests for "took it with your professor"; defaults to the
   *  global `fetch`. Tests inject a fake and never reach the network. */
  fetchImpl?: typeof fetch;
}

export async function handleFriends(req: Request, deps: FriendsDeps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  const env = deps.env ?? ((k: string) => Deno.env.get(k));
  try {
    if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "friends only accepts POST");

    const raw = await req.text();
    if (raw.length > MAX_BODY_BYTES) throw new HttpError(413, "payload_too_large", "body is larger than 256 KB");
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
      await enforceMinimumVersion(req, {
        headerOptional: false,
        ...deps.version,
        env: (k) => (k === "LHF_REQUIRE_VERSION_HEADER" ? "true" : env(k)),
      });
    }
    const { userId, deviceOwnerLinked } = await requireUser(req);
    if (deviceOwnerLinked) throw new HttpError(403, "forbidden", "this device cannot use friends");
    if (!parsed || !record) throw new HttpError(400, "bad_request", "body is not valid JSON");

    const store = deps.store;
    const now = (deps.now ?? (() => new Date()))();

    if (action === "leave") {
      const result = await leaveFriends(store, userId);
      console.log("friends: leave");
      return json(200, result);
    }
    if (env("LHF_FRIENDS_DISABLED") === "1") throw new HttpError(503, "disabled", "friends is switched off");
    const pepper = requirePepper(env);

    const ctx: FriendsContext = {
      store,
      pepper,
      now,
      push: deps.push,
      pushEnabled: env("LHF_FRIENDS_PUSH_ENABLED") === "1",
      log: (line) => console.log(line),
      // LHF_FRIENDS_PROFESSORS=0 switches the Penn Labs lookups off without
      // a deploy; every answer is then exactly what it was before the flag.
      professors: env("LHF_FRIENDS_PROFESSORS") === "0" ? undefined : { fetchImpl: deps.fetchImpl ?? ((input, init) => fetch(input, init)) },
    };

    let result: unknown;
    switch (action) {
      case "settings":
        result = await setSettings(ctx, userId, record);
        break;
      case "past_courses":
        result = await putPastCourses(ctx, userId, record);
        break;
      case "match":
        result = await matchContacts(ctx, userId, record);
        break;
      case "list":
        result = await listFriends(ctx, userId);
        break;
      case "confirm":
        result = await decideMatch(ctx, userId, record, "confirmed");
        break;
      case "reject":
        result = await decideMatch(ctx, userId, record, "rejected");
        break;
      case "course":
        result = await friendsInCourse(ctx, userId, record);
        break;
      case "took":
        result = await tookCourses(ctx, userId, record);
        break;
      case "friend":
        result = await friendDetail(ctx, userId, record);
        break;
      case "boop":
        result = await sendBoopTo(ctx, userId, record);
        break;
      case "boops_seen":
        result = await boopsSeen(ctx, userId, record);
        break;
      case "block":
        result = await blockUser(ctx, userId, record);
        break;
      case "unblock":
        result = await unblockUser(ctx, userId, record);
        break;
      case "blocks":
        result = await listBlocked(ctx, userId);
        break;
      case "report":
        result = await reportUser(ctx, userId, record);
        break;
      case "avatar_set":
        result = await putAvatar(ctx, userId, record);
        break;
      case "avatar_delete":
        result = await removeAvatar(ctx, userId);
        break;
      case "avatar":
        result = await fetchAvatar(ctx, userId, record);
        break;
      case "push_token":
        result = await putPushToken(ctx, userId, record);
        break;
      case "push_token_delete":
        result = await deletePushTokenFor(ctx, userId, record);
        break;
      default:
        throw new HttpError(400, "bad_request", "unknown action");
    }
    // `match` logs its own counts; every other action logs its name.
    if (action !== "match") console.log(`friends: ${action}`);
    return json(200, result);
  } catch (err) {
    if (err instanceof HttpError) {
      console.error(`friends error: ${err.code} (${err.status})`);
      return errorResponse(err.code, err.message, err.status);
    }
    console.error("friends error: unexpected", err instanceof Error ? err.constructor.name : typeof err);
    return errorResponse("internal_error", "unexpected server error", 500);
  }
}

function productionDeps(): FriendsDeps {
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return { store: new PostgrestFriendsStore(client), push: new ApnsBoopPusher() };
}

if (import.meta.main) Deno.serve((req) => handleFriends(req, productionDeps()));
