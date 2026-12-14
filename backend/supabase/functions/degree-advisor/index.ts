// `degree-advisor`: the phone sends a question about the student's degree
// plan, plus a text DOCUMENT it built (Penn's audit per degree, semesters,
// the student's plan) and the course and term codes it will accept. A model
// answers and may return plan edits. See PROTOCOL.md's "degree-advisor".
//
// What leaves the phone for this call: the question, up to six earlier turns,
// the DOCUMENT, the accepted codes and the phone's clock. The owner chose a
// stronger model than the app uses elsewhere and accepted that degree data is
// sent for this. Nothing is stored: no table, no migration, and no log line
// carries the question, the document or the answer (only statuses and model
// ids).
//
// The wrong fix for "the model needs the audit" is a table of audits keyed by
// user: a second copy to delete, protect and explain, for no gain over
// sending the audit with the question.
import { withCacheBreakpoint } from "../_shared/prompt.ts";
import { HttpError, corsHeaders, errorResponse, json, readJSON } from "../_shared/http.ts";
import { enforceMinimumVersion } from "../_shared/version.ts";
import { requireUser } from "../_shared/auth.ts";
import { limitsFromEnv, reserveUsage } from "../_shared/quota.ts";
import { chatCompletionJSONWithUsage, type JSONCompletion, UpstreamError } from "../_shared/openrouter.ts";
import { verifyPennCourses } from "../_shared/pennCourses.ts";
import {
  buildDegreeAdvice,
  buildDegreeAdvisorMessages,
  finalizeDegreeAdvice,
  DEGREE_ADVISOR_EXPLAIN_SCHEMA,
  DEGREE_ADVISOR_SCHEMA,
  DEGREE_ADVISOR_STRUCTURED_SCHEMA,
  buildDegreeExplainMessages,
  parseDegreeAdvisorBody,
  readDegreeLookup,
  parseDegreeExplanation,
  plainPlanSummary,
  readDegreeIntent,
  type AdvisorMessage,
  type DegreeAdvice,
  type DegreeExplanation,
  type DegreeIntentReading,
} from "../_shared/degreeAdvisor.ts";
import { type EngineOutput, runEngine } from "../_shared/degreePlanner/engine.ts";
import { shapeAnswer, takenFromStructured } from "../_shared/degreeTaken.ts";
import {
  fetchCandidates,
  LOOKUP_FAILED_ANSWER,
  lookupFollowUp,
  rankCandidates,
} from "../_shared/degreeSuggest.ts";

/** Test seam: tests replace `run` to force an engine failure. */
/** The phone waits 150 s. Structured requests (intent call, engine, explaining
 *  call) are held under this much in all, so a slow model produces a plain
 *  summary or an error the phone can read rather than a client-side timeout. */
export const STRUCTURED_TOTAL_MS = 130_000;
/** The intent call may take at most this long from the request's start. */
const INTENT_CALL_MS = 70_000;
/** An explaining call is not started with less than this left. */
const EXPLAIN_MIN_MS = 20_000;
/** The lookup round's second model call is cut off this long after it starts,
 *  and a structured request does not start one with less than
 *  LOOKUP_MIN_MS left of its 130 s. The catalogue fetch has its own 6 s wall. */
const LOOKUP_CALL_MS = 40_000;
const LOOKUP_MIN_MS = 25_000;

export const engineHooks: { run: typeof runEngine } = { run: runEngine };

export async function handleDegreeAdvisor(req: Request): Promise<Response> {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: corsHeaders });
  }

  try {
    await enforceMinimumVersion(req);

    const { userId, serviceClient } = await requireUser(req);
    const body = parseDegreeAdvisorBody(await readJSON<unknown>(req));
    if (!body) {
      return errorResponse("bad_request", "malformed degree-advisor request", 400);
    }

    // Same atomic reserve-then-settle rule as extract-announcement; one unit
    // of the shared daily quota.
    const reservation = await reserveUsage(serviceClient, userId, limitsFromEnv(Deno.env));
    if (reservation.status === "denied") {
      return json(429, { error: "quota_exceeded", resetAt: reservation.resetAt.toISOString() });
    }
    const lease = reservation.lease;
    let keepReservation = false;
    try {
      const apiKey = Deno.env.get("OPENROUTER_API_KEY");
      if (!apiKey) {
        console.error("degree-advisor: OPENROUTER_API_KEY is not configured");
        return errorResponse("upstream", "model backend is not configured", 502);
      }
      const model = Deno.env.get("LHF_DEGREE_MODEL") ?? "anthropic/claude-sonnet-5.5";
      const fallbackModel = Deno.env.get("LHF_DEGREE_FALLBACK_MODEL") ?? "anthropic/claude-haiku-5.5";

      // One request shape for either model. The shared helper only falls back
      // on a 5xx or a network error, which is right for an outage and wrong
      // for this function's own risk: the primary id is a configured string,
      // and a provider that does not know it answers 400 or 404. Without the
      // second try below, a mistyped or retired model id would turn every
      // question into "couldn't reach smooth" until someone read the logs.
      // The retry names the fallback as the only model, so it cannot loop.
      interface CallSpec {
        messages: AdvisorMessage[];
        schema: { name: string; schema: Record<string, unknown> };
        maxTokens: number;
        /** Absolute time after which the call is cut off (structured only). */
        deadlineAt?: number;
      }
      let modelMs = 0;
      const complete = async (primary: string, fallback: string | undefined, spec: CallSpec) => {
        const t0 = Date.now();
        try {
          return await call(primary, fallback, spec);
        } finally {
          modelMs += Date.now() - t0;
        }
      };
      const call = (primary: string, fallback: string | undefined, spec: CallSpec) =>
        chatCompletionJSONWithUsage({
          fetchImpl: fetch,
          apiKey,
          model: primary,
          fallbackModel: fallback,
          provider: providerFromEnv(),
          // Anthropic caches only where asked. The DOCUMENT is about 25,000
          // tokens and identical for every question in a sitting, and until
          // 2026-12-13 each one paid for it in full (a test round of 240
          // questions emptied the provider credit). The marker goes on the
          // last system message, the end of the stable prefix; any other
          // model's body is unchanged.
          messages: withCacheBreakpoint(spec.messages, primary),
          jsonSchema: spec.schema,
          // Speed: low effort on every round. Completeness of a whole plan
          // comes from the phone's continuation rounds, not from thinking
          // longer (a medium-effort whole-plan request outlived the phone's
          // 60 s timeout).
          reasoning: { effort: "low" },
          maxTokens: spec.maxTokens,
          temperature: 0.2,
          // The answer is for this phone alone, so when the client leaves
          // the model call is cut off rather than paid for and discarded.
          signal: spec.deadlineAt === undefined
            ? req.signal
            : AbortSignal.any([req.signal, AbortSignal.timeout(Math.max(1, spec.deadlineAt - Date.now()))]),
        });
      const completeWithRetry = async (spec: CallSpec): Promise<JSONCompletion> => {
        try {
          return await complete(model, fallbackModel, spec);
        } catch (err) {
          const status = err instanceof UpstreamError ? err.status : undefined;
          const refused = status === 400 || status === 404;
          if (!refused || fallbackModel === model || req.signal.aborted) throw err;
          // Model ids only, never request content.
          console.warn(`degree-advisor: ${model} refused with ${status}, trying ${fallbackModel}`);
          return await complete(fallbackModel, undefined, spec);
        }
      };

      // What the student already has, from the audits and history the phone
      // sent. Empty (so nothing is scrubbed) for a phone that sends neither.
      const taken = takenFromStructured(body.structured);
      const isTakenCode = body.structured ? taken.isTaken : undefined;

      const requestStart = Date.now();
      const firstSpec: CallSpec = {
        messages: buildDegreeAdvisorMessages(body, taken),
        schema: body.structured ? DEGREE_ADVISOR_STRUCTURED_SCHEMA : DEGREE_ADVISOR_SCHEMA,
        // The structured reading is a few short fields; the old path keeps
        // its larger cap because it can carry a whole plan's actions.
        maxTokens: body.structured ? 4000 : 10000,
        ...(body.structured ? { deadlineAt: requestStart + INTENT_CALL_MS } : {}),
      };

      let completion: JSONCompletion;
      try {
        completion = await completeWithRetry(firstSpec);
      } catch (err) {
        const status = err instanceof UpstreamError ? err.status : undefined;
        console.error("degree-advisor: upstream failure, status:", status ?? "network");
        return errorResponse("upstream", "the model backend failed", 502);
      }

      // What the first call decided (structured phones only).
      let reading: DegreeIntentReading | undefined;
      let advice;
      let pickCount = 0;
      let keptCount = 0;
      try {
        let draft: DegreeAdvice | undefined;
        const interpret = (content: string) => {
          if (!body.structured) {
            reading = undefined;
            draft = buildDegreeAdvice(content, body, taken);
            return;
          }
          const r = readDegreeIntent(content, body);
          const needsDraft = r.intent === "question" || r.intent === "edit" || r.whatIf !== null;
          draft = needsDraft ? buildDegreeAdvice(content, body, taken) : undefined;
          reading = r;
        };
        try {
          interpret(completion.content);
        } catch (err) {
          // A truncated or malformed JSON is the likely cause; one retry on
          // the fallback model alone before giving up.
          if (fallbackModel === completion.model || req.signal.aborted) throw err;
          console.warn(`degree-advisor: unusable output from ${completion.model}, trying ${fallbackModel}`);
          completion = await complete(fallbackModel, undefined, firstSpec);
          interpret(completion.content);
        }

        const intent = reading as DegreeIntentReading | undefined;
        if (body.structured && intent && draft === undefined) {
          // Plan or email: the planner decides, a second call explains.
          const firstMs = modelMs;
          const wantsEmail = intent.intent === "email";
          const e0 = Date.now();
          let out: EngineOutput | undefined;
          try {
            out = await engineHooks.run({
              structured: body.structured,
              intent: intent.params,
              advisorAnswers: body.advisorAnswers,
              fetchImpl: fetch,
              now: new Date(),
              signal: req.signal,
            });
          } catch {
            console.error("degree-advisor: engine failed");
          }
          const engineMs = Date.now() - e0;

          if (!out) {
            // The first call's `answer` for a plan or email is only a
            // placeholder, so it is never shown here.
            const answer = shapeAnswer("I couldn't build the plan just now. Try again in a moment.");
            keepReservation = true;
            console.log(
              `degree-advisor: round ${body.round} intent ${intent.intent} model ${completion.model} ` +
                `ms ${firstMs} engine_ms ${engineMs} engine failed`,
            );
            return json(200, {
              answer, actions: [], whatIf: null, planning: false, dropped: [], model: completion.model,
            });
          }

          const plan = out.plan;
          const explainSpec: CallSpec = {
            messages: buildDegreeExplainMessages(body, plan, intent.params, wantsEmail, taken),
            schema: DEGREE_ADVISOR_EXPLAIN_SCHEMA,
            maxTokens: 4000,
            deadlineAt: requestStart + STRUCTURED_TOTAL_MS,
          };
          let explained: DegreeExplanation | undefined;
          let explainModel = completion.model;
          // With too little time left the prose is skipped: the plan is real
          // and plainPlanSummary says it with numbers.
          const explainTimeLeft = requestStart + STRUCTURED_TOTAL_MS - Date.now();
          if (explainTimeLeft < EXPLAIN_MIN_MS) {
            console.warn("degree-advisor: skipping explanation, not enough time left");
          } else try {
            let c = await completeWithRetry(explainSpec);
            try {
              explained = parseDegreeExplanation(c.content, wantsEmail);
            } catch (err) {
              if (fallbackModel === c.model || req.signal.aborted) throw err;
              c = await complete(fallbackModel, undefined, explainSpec);
              explained = parseDegreeExplanation(c.content, wantsEmail);
            }
            explainModel = c.model;
          } catch {
            // The plan is real; only the prose failed. Say it with numbers.
            console.error("degree-advisor: explanation failed");
          }
          const chosen = plan.scenarios.find((sc) => sc.id === plan.chosen);
          keepReservation = true;
          console.log(
            `degree-advisor: round ${body.round} intent ${intent.intent} model ${completion.model}` +
              `${explainModel !== completion.model ? `+${explainModel}` : ""} ` +
              `ms ${firstMs} explain_ms ${modelMs - firstMs} engine_ms ${engineMs} answers ${body.advisorAnswers?.length ?? 0} slots ${out.slots} ` +
              `remaining ${plan.remainingCredits} chosen ${plan.chosen} finish ${chosen?.finishTerm ?? "none"}` +
              ` packs ${(out.packs ?? []).map((p) => p.program).filter(Boolean).join("/") || "none"}` +
              (out.packError ? ` pack_error ${out.packError.slice(0, 60).replace(/\s+/g, "_")}` : "") +
              (out.samplePlans?.length ? ` sample_plans ${out.samplePlans.join("/")}` : "") +
              ((intent.params.pins?.length ?? 0) + (intent.params.termLoads?.length ?? 0) > 0
                ? ` pins ${intent.params.pins?.length ?? 0} term_limits ${intent.params.termLoads?.length ?? 0}`
                : ""),
          );
          const response: Record<string, unknown> = {
            answer: shapeAnswer(explained?.answer ?? plainPlanSummary(plan), { isTaken: isTakenCode }),
            actions: [],
            whatIf: null,
            planning: false,
            dropped: [],
            model: explainModel,
            plan,
          };
          if (wantsEmail && explained?.email) response.email = explained.email;
          return json(200, response);
        }

        // Picks are courses the model named for requirements Penn lists no
        // courses for; only codes that Penn's catalogue knows survive. Only
        // course codes leave the server for this check. Counts are logged,
        // never codes.
        let d = draft!;
        // Lookup round: the model named an attribute or subject Penn lists no
        // courses for in the audit. Fetch real courses, rank them, and let
        // the model answer from them in one more call.
        const lookup = d.whatIf === null && !(body.structured && intent && (intent.intent === "plan" || intent.intent === "email"))
          ? readDegreeLookup(completion.content, body)
          : null;
        const found = new Map<string, { title: string; credits: number }>();
        if (lookup) {
          const l0 = Date.now();
          let cands: ReturnType<typeof rankCandidates> = [];
          const timeLeft = body.structured ? requestStart + STRUCTURED_TOTAL_MS - Date.now() : Infinity;
          if (timeLeft >= LOOKUP_MIN_MS) {
            const rows = await fetchCandidates(lookup, new Date(), { fetchImpl: fetch, signal: req.signal });
            cands = rankCandidates(rows, taken.isTaken, taken.codes);
            console.log(
              `degree-advisor: lookup attrs ${lookup.attributes.length} subjects ${lookup.subjects.length} ` +
                `candidates ${cands.length} ms ${Date.now() - l0}`,
            );
          }
          let second: DegreeAdvice | undefined;
          if (cands.length > 0) {
            const looked = new Set(cands.map((c) => c.code));
            const spec: CallSpec = {
              messages: [...firstSpec.messages, { role: "user", content: lookupFollowUp(cands) }],
              schema: firstSpec.schema,
              maxTokens: firstSpec.maxTokens,
              deadlineAt: Date.now() + LOOKUP_CALL_MS,
            };
            try {
              let c = await completeWithRetry(spec);
              try {
                second = buildDegreeAdvice(c.content, body, taken, looked);
              } catch (err) {
                if (fallbackModel === c.model || req.signal.aborted) throw err;
                c = await complete(fallbackModel, undefined, spec);
                second = buildDegreeAdvice(c.content, body, taken, looked);
              }
              completion = c;
              for (const cand of cands) found.set(cand.code, { title: cand.title, credits: cand.credits });
            } catch {
              console.error("degree-advisor: lookup answer failed");
              second = undefined;
            }
          }
          d = second ?? { ...d, actions: [], planning: false, answer: LOOKUP_FAILED_ANSWER, pickCodes: [] };
        }
        pickCount = d.pickCodes.length;
        const verified = pickCount > 0
          ? await verifyPennCourses(d.pickCodes, { fetchImpl: fetch, now: new Date() })
          : new Map();
        keptCount = verified.size;
        advice = finalizeDegreeAdvice(d, verified);
        if (found.size > 0) {
          // A looked-up course came from Penn's own list: fill its title and
          // credits from that row instead of asking Penn a second time.
          advice = {
            ...advice,
            actions: advice.actions.map((a) => {
              const f = a.op === "add" ? found.get(a.code) : undefined;
              return f && a.title === null ? { ...a, title: f.title || null, credits: f.credits || null } : a;
            }),
          };
        }
        // For a plan or email the model's `answer` is only a placeholder; on
        // the what-if round trip the phone shows it above "read path@penn's
        // audit", so say what is actually happening instead. The phone's
        // re-ask (which carries the same question) is untouched.
        if (body.structured && intent && advice.whatIf && (intent.intent === "plan" || intent.intent === "email")) {
          const program = body.programs.find((p) => p.code === advice!.whatIf);
          advice = { ...advice, answer: `Reading Penn's audit for ${program?.name ?? "that program"} first.` };
        }
        if (body.structured && intent) {
          console.log(
            `degree-advisor: round ${body.round} intent ${intent.intent} model ${completion.model} ms ${modelMs} ` +
              `actions ${advice.actions.length} picks ${pickCount} kept ${keptCount} ` +
              `prompt_tokens ${completion.usage.promptTokens ?? "n/a"} cached ${completion.usage.cachedTokens ?? "n/a"} cost ${completion.usage.cost ?? "n/a"}`,
          );
        } else {
          const tokens = completion.usage.completionTokens;
          console.log(
            `degree-advisor: round ${body.round} model ${completion.model} ms ${modelMs} ` +
              `actions ${advice.actions.length} picks ${pickCount} kept ${keptCount} ` +
              `planning ${advice.planning} completion_tokens ${tokens ?? "n/a"}`,
          );
        }
      } catch {
        // Unusable output is a failure: the unit is given back (not kept).
        console.error("degree-advisor: unusable model output");
        return errorResponse("upstream", "the model backend failed", 502);
      }

      keepReservation = true;
      return json(200, {
        ...advice,
        answer: shapeAnswer(advice.answer, { isTaken: isTakenCode, hasActions: advice.actions.length > 0 }),
        model: completion.model,
      });
    } finally {
      if (!keepReservation) {
        await (req.signal.aborted ? lease.settle(0, 0) : lease.release());
      }
    }
  } catch (err) {
    if (err instanceof HttpError) {
      return errorResponse(err.status === 426 ? err.code : "unauthorized", err.message, err.status);
    }
    console.error("degree-advisor: unhandled failure", err instanceof Error ? err.message : "unknown");
    return errorResponse("bad_request", "request failed", 400);
  }
}

if (import.meta.main) {
  Deno.serve(handleDegreeAdvisor);
}

function providerFromEnv(): { order?: string[] } | undefined {
  const raw = Deno.env.get("LHF_PROVIDER_ORDER");
  if (!raw) return undefined;
  const order = raw.split(",").map((entry) => entry.trim()).filter((entry) => entry.length > 0);
  return order.length > 0 ? { order } : undefined;
}
