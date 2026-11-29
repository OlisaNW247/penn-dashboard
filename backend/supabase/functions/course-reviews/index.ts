// The `course-reviews` edge function (docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md).
// Penn Course Review's course-level numbers, read by a student's phone with
// their own sign-in and pooled here so every Penn install shares one copy.
//
//   POST { action: "get", codes: [...] }    stored rows plus the codes wanted
//   POST { action: "put", reviews: [...] }  validate and upsert
//
// The table holds no user id. The caller's id is used for two things only:
// the bearer check and a per-day upload counter (a count and a day, never a
// course). `put` allowlists every key (`_shared/courseReviews.ts`): an
// `instructors` key is never stored whatever the phone sends.
//
// Logs counts only: never a code, a name or a user id.
import { createClient } from "npm:@supabase/supabase-js@2.115.0";
import { corsHeaders, errorResponse, HttpError, json } from "../_shared/http.ts";
import { enforceMinimumVersion, type VersionOptions } from "../_shared/version.ts";
import { requireUser } from "../_shared/auth.ts";
import {
  DAILY_UPLOAD_CAP,
  MAX_GET_CODES,
  MAX_PUT_REVIEWS,
  normalizeCode,
  rowToWire,
  shapeUpload,
  wantedCodes,
} from "../_shared/courseReviews.ts";
import { type CourseReviewStore, PostgrestCourseReviewStore } from "../_shared/courseReviewsStore.ts";

const MAX_BODY_BYTES = 256 * 1024;

export interface CourseReviewsDeps {
  store: CourseReviewStore;
  now?: () => Date;
  /** Passed through to the version check (tests inject a manifest). */
  version?: Partial<VersionOptions>;
  env?: (key: string) => string | undefined;
}

export async function handleCourseReviews(req: Request, deps: CourseReviewsDeps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  const env = deps.env ?? ((k: string) => Deno.env.get(k));
  try {
    if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "course-reviews only accepts POST");
    await enforceMinimumVersion(req, {
      headerOptional: false,
      ...deps.version,
      env: (k) => (k === "LHF_REQUIRE_VERSION_HEADER" ? "true" : env(k)),
    });
    const { userId } = await requireUser(req);
    const now = (deps.now ?? (() => new Date()))();

    const raw = await req.text();
    if (new TextEncoder().encode(raw).length > MAX_BODY_BYTES) throw new HttpError(413, "payload_too_large", "body is too large");
    let body: unknown;
    try {
      body = JSON.parse(raw);
    } catch {
      throw new HttpError(400, "bad_request", "body is not valid JSON");
    }
    if (typeof body !== "object" || body === null || Array.isArray(body)) {
      throw new HttpError(400, "bad_request", "body must be an object");
    }
    const b = body as Record<string, unknown>;

    if (b.action === "get") {
      if (!Array.isArray(b.codes)) throw new HttpError(400, "bad_request", `"codes" must be an array`);
      if (b.codes.length > MAX_GET_CODES) throw new HttpError(400, "bad_request", `at most ${MAX_GET_CODES} codes`);
      const codes: string[] = [];
      for (const c of b.codes) {
        const n = normalizeCode(c);
        if (n && !codes.includes(n)) codes.push(n);
      }
      const rows = await deps.store.findByCodes(codes);
      const wanted = wantedCodes(codes, rows, now);
      console.log(`course-reviews: get codes=${codes.length} rows=${rows.length} wanted=${wanted.length}`);
      return json(200, { reviews: rows.map(rowToWire), wanted });
    }

    if (b.action === "put") {
      if (!Array.isArray(b.reviews)) throw new HttpError(400, "bad_request", `"reviews" must be an array`);
      if (b.reviews.length > MAX_PUT_REVIEWS) throw new HttpError(400, "bad_request", `at most ${MAX_PUT_REVIEWS} reviews`);
      const day = now.toISOString().slice(0, 10);
      if (b.reviews.length === 0) return json(200, { stored: 0, rejected: [] });
      const total = await deps.store.bumpUploads(userId, day, b.reviews.length);
      if (total > DAILY_UPLOAD_CAP) {
        console.error("course-reviews: daily cap (429)");
        throw new HttpError(429, "rate_limited", "too many course review uploads today");
      }
      let stored = 0;
      const rejected: Array<{ code: string; reason: string }> = [];
      for (const item of b.reviews) {
        const shaped = shapeUpload(item);
        if (!shaped.ok) {
          const rawCode = typeof item === "object" && item !== null ? (item as Record<string, unknown>).code : undefined;
          rejected.push({ code: typeof rawCode === "string" ? rawCode.slice(0, 20) : "", reason: shaped.reason });
          continue;
        }
        const result = await deps.store.upsert(shaped.value, now);
        if (result === "kept") rejected.push({ code: shaped.value.code, reason: "has_data" });
        else stored += 1;
      }
      console.log(`course-reviews: put stored=${stored} rejected=${rejected.length}`);
      return json(200, { stored, rejected });
    }

    throw new HttpError(400, "bad_request", `"action" must be get or put`);
  } catch (err) {
    if (err instanceof HttpError) {
      console.error(`course-reviews error: ${err.code} (${err.status})`);
      return errorResponse(err.code, err.message, err.status);
    }
    console.error("course-reviews error: unexpected", err instanceof Error ? err.constructor.name : typeof err);
    return errorResponse("internal_error", "unexpected server error", 500);
  }
}

function productionDeps(): CourseReviewsDeps {
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return { store: new PostgrestCourseReviewStore(client) };
}

if (import.meta.main) Deno.serve((req) => handleCourseReviews(req, productionDeps()));
