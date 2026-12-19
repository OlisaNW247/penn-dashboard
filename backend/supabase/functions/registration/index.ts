// The `registration` edge function (backend/PROTOCOL.md -> "Registration and
// term sections"). Holds which sections a student is registered in, this term
// and next, and the meeting times of those terms' sections.
//
//   POST { action: "put", terms: { "202710": [ { code, ref }, ... ] } }
//   POST { action: "delete" }
//
// Nothing reads these tables yet; they are collected for the calendar feature
// and the tree. `term_sections` is public registrar data with no user id;
// `registered_sections` is the student's own and goes with the account.
// Logs counts only: never a code, a reference or a user id.
import { createClient } from "npm:@supabase/supabase-js@2.115.0";
import { corsHeaders, errorResponse, HttpError, json } from "../_shared/http.ts";
import { enforceMinimumVersion, type VersionOptions } from "../_shared/version.ts";
import { requireUser } from "../_shared/auth.ts";
import { catalogCode } from "../_shared/catalog.ts";
import { type RegistrationStore, PostgrestRegistrationStore } from "../_shared/registrationStore.ts";
import {
  DAILY_PUT_CAP,
  distinctPairs,
  fetchPairs,
  pairKey,
  resolveRows,
  sectionsNeedFetch,
  shapeTerms,
  type TermSection,
} from "../_shared/termSections.ts";

const MAX_BODY_BYTES = 64 * 1024;

export interface RegistrationDeps {
  store: RegistrationStore;
  now?: () => Date;
  /** Path@Penn's public search; tests inject a stub. */
  fetchImpl?: typeof fetch;
  /** Passed through to the version check (tests inject a manifest). */
  version?: Partial<VersionOptions>;
  env?: (key: string) => string | undefined;
}

export async function handleRegistration(req: Request, deps: RegistrationDeps): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders });
  const env = deps.env ?? ((k: string) => Deno.env.get(k));
  try {
    if (req.method !== "POST") throw new HttpError(405, "method_not_allowed", "registration only accepts POST");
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

    if (b.action === "delete") {
      await deps.store.deleteRows(userId);
      console.log("registration: delete");
      return json(200, { deleted: true });
    }

    if (b.action === "put") {
      const terms = shapeTerms(b.terms, now);
      if (terms === null) throw new HttpError(400, "bad_request", `"terms" must be an object`);

      const day = now.toISOString().slice(0, 10);
      const total = await deps.store.bumpPuts(userId, day);
      if (total > DAILY_PUT_CAP) {
        console.error("registration: daily cap (429)");
        throw new HttpError(429, "rate_limited", "too many registration uploads today");
      }

      // Section lists: stored ones that are fresh are used as they are; the
      // rest are fetched (bounded) and stored. A failed fetch is skipped.
      const pairs = distinctPairs(terms);
      const keyed = pairs.map((p) => ({ ...p, catalog: catalogCode(p.code) ?? p.code }));
      let stored: Awaited<ReturnType<RegistrationStore["findSections"]>> = [];
      try {
        stored = await deps.store.findSections(keyed.map((p) => ({ catalogCode: p.catalog, term: p.term })));
      } catch {
        stored = [];
      }
      const storedByKey = new Map(stored.map((s) => [`${s.catalogCode}|${s.term}`, s]));
      const due = keyed.filter((p) => sectionsNeedFetch(storedByKey.get(`${p.catalog}|${p.term}`), now));
      const fetched = await fetchPairs(deps.fetchImpl ?? fetch, due);
      let termsFetched = 0;
      for (const p of due) {
        const sections = fetched.get(pairKey(p.code, p.term));
        if (sections === undefined) continue;
        termsFetched += 1;
        try {
          await deps.store.upsertSections(p.catalog, p.term, sections, now);
        } catch {
          // Public data we could not cache; the rows below still use `sections`.
        }
      }

      const sectionsFor = (code: string, term: string): readonly TermSection[] =>
        fetched.get(pairKey(code, term)) ?? storedByKey.get(`${catalogCode(code) ?? code}|${term}`)?.sections ?? [];
      const rows = resolveRows(terms, sectionsFor);
      await deps.store.replaceRows(userId, rows);
      const resolved = rows.filter((r) => r.sectionNo !== null).length;
      console.log(`registration: put terms=${terms.size} stored=${rows.length} resolved=${resolved} fetched=${termsFetched}`);
      return json(200, { stored: rows.length, resolved, termsFetched });
    }

    throw new HttpError(400, "bad_request", `"action" must be put or delete`);
  } catch (err) {
    if (err instanceof HttpError) {
      console.error(`registration error: ${err.code} (${err.status})`);
      return errorResponse(err.code, err.message, err.status);
    }
    console.error("registration error: unexpected", err instanceof Error ? err.constructor.name : typeof err);
    return errorResponse("internal_error", "unexpected server error", 500);
  }
}

function productionDeps(): RegistrationDeps {
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  return { store: new PostgrestRegistrationStore(client) };
}

if (import.meta.main) Deno.serve((req) => handleRegistration(req, productionDeps()));
