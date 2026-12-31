# LHF backend protocol

The contract between the iOS/macOS app (`LowHangingFruitKit`) and the
Supabase backend in this directory. Both sides are written against this
file; when they disagree, this file wins and the code is wrong.

## Principles

1. **Canvas credentials never reach the server.** The phone fetches course
   material with the student's own cookies and uploads the *extracted*
   documents. The server never talks to Canvas.
2. **Only course-level material is shared.** Syllabus, pages, modules,
   assignment descriptions, announcements. Never grades, completions,
   submission state, the work list, the student's name, or transcripts of
   questions, **unless the student turns on an agent connection**, in which
   case exactly the fields listed under `agent-snapshot` are stored for that
   student alone, in `agent_snapshots`, and deleted on opt-out, Canvas
   disconnect and account deletion, **or the Sweeper wake schedule**
   (`sweeper_wakes`: a device token and a list of minutes, nothing else),
   kept while reminders and the Sweeper are on and deleted when they are
   turned off, on Canvas disconnect and on account deletion.
   `CourseDocument.submitted` is stripped
   before upload.
3. **The sharing key is the Canvas numeric course id.** Every student in the
   same Canvas site sees identical material. Section ids are recorded on the
   enrollment row for later scoping but do not partition documents in v1.
4. **Identity is anonymous.** Supabase anonymous sign-in. No email, no
   password. The refresh token lives in the Keychain beside the session
   cookies. A user id exists so the server can scope private rows and
   enforce quotas, nothing more.
5. **The on-device answerer is the fallback.** Offline, over quota, or with
   the backend down, ask answers from the phone exactly as it does today.

## Auth (Supabase GoTrue)

- Sign in: `POST {SUPABASE_URL}/auth/v1/signup` with headers
  `apikey: {ANON_KEY}`, `Content-Type: application/json`, body `{}`.
  Anonymous sign-ins must be enabled on the project. Response:
  `{ access_token, token_type, expires_in, expires_at, refresh_token, user: { id, ... } }`.
- Refresh: `POST {SUPABASE_URL}/auth/v1/token?grant_type=refresh_token`,
  same headers, body `{ "refresh_token": "…" }`. Same response shape.
  Refresh tokens rotate: always store the new one.
- Every function call: `POST {SUPABASE_URL}/functions/v1/{name}` with
  `Authorization: Bearer {access_token}`, `apikey: {ANON_KEY}`,
  `Content-Type: application/json`. A 401 means refresh and retry once.

### Identity resolution (linked devices)

The Chrome extension signs up as its own anonymous user and is then paired
to a phone (`pair`, below). After verifying the token, every function looks
the caller up in `device_links` (one query). `AuthContext` then carries
`callerUserId` (the token's user), `deviceOwnerLinked` (true for a linked
device) and `userId`, which is the **owner's** id when the caller is a
linked device and the caller's own id otherwise. Every function scopes
enrollments and the ask quota by `userId`, so a linked device is the same
student as its phone with no per-function change. Only `pair`,
`device-sync` and `delete-account` read `callerUserId`. A failed lookup
fails the request (502): treating a linked device as a fresh student would
be wrong silently. The one exception is the table not existing yet
(`42P01` / `PGRST205`): then no link can exist and the caller is treated
as unlinked, so a function deployed before the migration keeps serving
every phone. Apply the migration before the extension pairs, all the same.

## Wire types (JSON)

Dates are ISO 8601 strings with fractional seconds allowed
(`2026-09-07T14:03:00Z`). Canvas ids are strings, never numbers.

```
CourseSummaryWire   { courseID, code, name, url?, term?, sectionIDs?, section? }
DocumentStub        { id, contentHash }
CourseDocumentWire  { id, courseID, course, kind, sourceID, title, url?,
                      text, updatedAt?, fetchedAt, contentHash,
                      dueAt?, pointsPossible?, postedAt? }  -- no `submitted`
FullySyncedCourse   { courseID, documentIDs: [string] }
CourseFactWire      { seq, courseID, documentID, contentHash,
                      type: "new_task" | "cancel" | "reschedule" | "scope_change"
                            | "note" | "needs_review",
                      target: string | null, title: string | null,
                      dueAt: string | null,
                      kind: "submission" | "preparation" | "event" | null,
                      quote, confidence: "high" | "medium",
                      postedAt: string | null }
CatalogEntryWire    { courseID, catalogCode, title, credits,
                      meetings: [{ sectionID, activity, weekday,
                                   startMinutes, endMinutes,
                                   room: string | null }],
                      components: [{ activity, credits, sectionIDs }],
                      finalExams?: { readAt: ISO,
                                     sections: [{ section, day: "YYYY-MM-DD",
                                                  startMinutes, endMinutes,
                                                  rooms: [string] }],
                                     listedNone: [string] } }
CourseProfileWire   { courseID,
                      gradingWeights: [{ name, percent, expectedCount?, dropLowest? }],
                      components: [{ name, gradingBasis?, creditUnits? }],
                      examDates: [{ name, date?, text }],
                      extractedAt }
```

`CatalogEntryWire.meetings[].room` (2026-11-14) is the meeting's room or
null (online or unlisted); the phone decodes it with `decodeIfPresent`, so
an older server's manifest without it still loads.

`CatalogEntryWire.meetings[].weekday` is 1 (Sunday) through 7 (Saturday) --
the same convention `Foundation`'s `Calendar` uses on the iOS side. Penn
Labs' own meeting-day letters (`M T W R F S U`) map to it as `2 3 4 5 6 7
1`. `startMinutes`/`endMinutes` are minutes after local midnight, parsed
from Penn Labs' decimal `HH.MM` encoding of a clock time (the digits after
the point are literally minutes, not a fraction of an hour -- `15.3` is
15:30, not 15:18): hours = floor, minutes = round of the fractional part
times 100. See `_shared/catalog.ts`'s `CatalogMeeting`/`catalogEntryWire`.

`CatalogEntryWire.components` is one entry per registrar component
(lecture, lab, ...) carrying just what Grade Watcher needs to tell "the
class" apart from a same-code, separately-graded, zero-credit component --
PHYS 0151's lab is a *different Canvas course site* from its lecture. The
app resolves its own site's `section` against a component's `sectionIDs`
(the same join `_shared/catalog.ts`'s `activityForSection` does
server-side for `ask`) and reads that component's `credits` to decide
whether the site it's looking at is the credit-bearing "class" or an
attached zero-credit component.

`kind` is one of `home | syllabus | assignment | announcement | module | page | website | ed`.
`id` is always `"{kind}:{courseID}:{sourceID}"`, computed by the client for
every kind except `website`, which the server computes itself (see "Course
websites" below) since a crawled page has no Canvas id to key on.

`ed` is an Ed Discussion post (see `docs/ED_DISCUSSION.md`). `sourceID` is the
Ed thread id, so `id` is `"ed:{courseID}:{threadID}"`, and `courseID` is still
the Canvas course id the thread's Ed course was matched to. `text` is plain text
converted from Ed's XML body. Author names are never included, in `text` or
anywhere else. Only announcements, pinned threads and staff posts are
uploaded; a student's post never becomes a document. `ed` is content like
`announcement`: it is never profile or syllabus input, and it does not make a
course's profile stale. One more exception: the upload step's complete-set
rule (Step 2 below, "sets `gone_at` on live docs of a fully-synced course
whose id is absent from `documentIDs`") skips every **window kind**,
`announcement` and `ed`. The kinds split in two. A *census* kind (home,
syllabus, assignment, module, page, website, file) is the same for every
enrolled student, so one student's complete fetch is the truth. A *window*
kind is a stream and each client fetched only a window of it: a student not
yet on Ed, or without the Ed tab, a client whose announcements request
failed, or one whose window is narrower, legitimately reports a
fully-synced course with fewer (or no) such ids, and that must not erase
classmates' pooled posts. So window-kind rows are only ever upserted by an
upload, never retired by one, whichever client reports and whoever
collected them. In their place the server ages them out on read: a
window-kind row whose `coalesce(updated_at, fetched_at)` is more than 120
days old is never served (not in `download`, `serverManifest`, or the
upload's profile-staleness snapshots) and may be deleted by a later
cleanup; nothing deletes it today. (For `ed`, `updated_at` is the thread's
last activity; for an announcement it is the post time.) A manifest also
sends at most the newest 150 window-kind rows per course in `download`;
`serverManifest` still lists all of them, so a client does not re-upload
the rest. Live-document reads are paginated (500 rows a page, ordered by
`id`) because the project's PostgREST `max_rows` is 1000 and a larger
single select is silently truncated.

`file` rows follow a third rule (2026-11-10): a complete-set report retires a
course's `file` rows only when that report itself lists at least one `file`
id for the course. A client that collects no files (an older phone build, or
the extension for a course whose Files tab is hidden) has no view of them and
cannot vouch for their absence; without this rule it would retire, every
sync, the files another client or a newer build pooled. A report that does
list files speaks for the files of its collector scope as before.

`CourseSummaryWire.section` is the Canvas SIS section number for *this
Canvas course site* (e.g. `"401"`), at most 8 characters matching
`^[0-9A-Za-z]{1,8}$` -- not to be confused with `sectionIDs`, which is a
student's own per-enrollment list merged onto their `enrollments` row.
`section` exists because a Penn course can be more than one Canvas site:
PHYS 0151's 1.0 CU lecture and its 0.5 CU lab are two entirely separate
Canvas sites, sharing one registrar code but not one Canvas course id, and
until `section` existed the server had no way to tell a `courses` row for
one site from a `courses` row for the other beyond their (identical) Canvas
`code`. See "Catalog" below for how `section` combines with a course's
resolved `catalog_code` to label which site a course's material came from.

## `sync` — manifest exchange, then upload

### Step 1: `{ "action": "manifest", "courses": [CourseSummaryWire], "documents": [DocumentStub], "acceptsKinds"?: [string], "client"?: "phone" | "extension", "factsSince"?: integer }`

Server: upserts `courses`, upserts the caller's `enrollments` for every
course listed (this is the enrollment proof; see Limitations), then answers

```
{ "coursesFresh":   [courseID],           -- server has a full sync newer than FRESH_WINDOW
  "serverManifest": [DocumentStub],       -- every live (gone_at IS NULL) doc for these courses
  "download":       [CourseDocumentWire], -- live docs whose (id, contentHash) the client didn't list
  "catalog":        [CatalogEntryWire],   -- one entry per manifest course with a resolved,
                                           -- fetched catalog_courses row (see "Catalog" below)
  "profiles":       [CourseProfileWire],  -- one entry per manifest course with an extracted
                                           -- course_profiles row (see "extract-profile" below)
  "facts":          [CourseFactWire],     -- course-level facts newer than `factsSince`
                                           -- (see "Facts" below)
  "factsCursor":    integer }             -- send this back as `factsSince` next time
```

`acceptsKinds` (optional, at most 32 strings of at most 32 characters;
unknown strings are ignored) lists the capability-gated document kinds the
client can decode. Today that is only `"file"`: documents of kind `file`
are left out of **both** `download` and `serverManifest` unless `acceptsKinds`
includes it. Absent means the kinds that existed before the field, which is
every shipped phone. A shipped phone drops an unknown kind without
failing (`CourseDocumentWire.kind` is a string and `document()` returns
nil), but it never stores what it dropped, so without the gate it would
download every file document again on every sync. `client` is
described under Step 2; on the manifest it only matters for the pairing
check below.

`profiles` is one per manifest course that has had `extract-profile` build
it a `course_profiles` row; a course that hasn't been extracted yet (or
whose syllabus/pages produced nothing extractable) simply contributes
nothing this call, the same "missing is not an error" posture `catalog`
already takes. The app offers a course's `gradingWeights` to Grade Watcher
as a suggested grading scheme -- never auto-applied, since the ledger's
"nothing the student did is ever lost" invariant extends to not silently
overwriting a scheme the student already set up themselves.

`examDates` is the exams the syllabus names, from the same stored profile
(see "extract-profile" below), and is what the app files syllabus exam
cards from. It is always present, `[]` when there is none. `name` and `text`
are the extracted strings; `date` is present only when the stored date is a
real `YYYY-MM-DD` calendar day (a date-time such as
`2026-10-23T18:00:00-04:00` is cut to its day: the time and offset are
dropped, since the app files the exam as an all-day entry). A date written
any other way ("October 23", "10/23", "2026-02-30") is omitted and the entry
goes out undated rather than being guessed at or dropped; entries with no
usable name, and anything malformed in the stored jsonb, are dropped without
failing the call. The app ignores undated entries. A dated entry for an exam
the phone also read from the syllabus text replaces the on-device reading
(same exam, same ledger row); an app build from before this field existed
ignores the key and keeps reading the text. Additive: no existing field
changed and no request changed.

`facts` and `factsCursor` are additive (since 2026-11-04): an older client
ignores both keys, and a client that never sends `factsSince` is sent every
fact each time. `factsSince` is a non-negative integer (a `seq` the client
saw); anything else is a 400. A failure reading facts degrades to `facts: []`
and `factsCursor` equal to `factsSince`, never to a failed manifest.

Client: applies `download` to local knowledge first, then fetches Canvas
for every course NOT in `coursesFresh` (announcements are fetched for all
courses in one call regardless; they are cheap and change daily). Local
merge runs as today.

### Step 2: `{ "action": "upload", "documents": [CourseDocumentWire], "fullySyncedCourses": [FullySyncedCourse], "links"?: [LinkWire], "client"?: "phone" | "extension" }`

`documents` = local docs whose `(id, contentHash)` is not in
`serverManifest`. `fullySyncedCourses` = the courses the client fetched from
Canvas this run with every doc id it now holds for that course.

`links` (optional, at most 400 entries per call, each `href` at most 2048
characters) is the raw material for course-website discovery -- see
"Course websites" below:

```
LinkWire { courseID, href, text, origin }   -- origin: "page" | "assignment" | "module" | "syllabus"
```

Every `href` the client finds while extracting course material from
Canvas (a link in a page body, an assignment description, a module item, a
syllabus) is worth sending, not just ones that look like a course
homepage -- the server does the filtering (`_shared/websites.ts`'s
`candidateFromLink`), and a link the client's own heuristics would have
discarded may still score.

`client` (on both steps; absent means `"phone"`, every shipped build; any
other value is a 400) says which kind of client is reporting. Upload stamps
`course_documents.collector` (`'phone'` or `'extension'`) on every document
it upserts, so the row belongs to whoever uploaded it last. The third value,
`'server'`, marks the rows `discover-websites` writes from a course's own
website (since 2026-10-27). `file` is an
accepted document kind on upload (extracted text of a Canvas File, at most
200,000 characters like every kind). It is never profile input and does not
set `profile_stale`.

`postedAt` on a document (optional, ISO 8601, since 2026-11-04) is when the
post was made, stored in `course_documents.posted_at`. It exists because Ed's
`updatedAt` is the last edit, not the post date, and a fact such as "due
Friday" resolves from the post date. An unparseable value is dropped and the
document accepted; absent is the norm and no shipped client sends it. Without
it the extractor falls back to an announcement's `updatedAt` and otherwise
works without a post date. It is never sent back in `download`.

`client: "extension"` from a caller that is not a linked device is refused
`403 not_paired`: the extension pairs before it syncs, so it is one student
with the phone rather than a second one.

Server: upserts docs by id (clearing `gone_at`), sets `gone_at = now()` on
live docs of a fully-synced course whose id is absent from `documentIDs`
(when the reporting `client` is the phone, only docs with
`collector = 'phone'`; when it is the extension, docs of any collector but
`'server'`; window kinds, `announcement` and `ed`, are exempt for both, and so
are `'server'` rows, which only a later crawl retires), sets `courses.last_full_sync_at = now()` for those courses, sets
`courses.profile_stale = true` for any course whose set of
`(id, contentHash)` for kinds `syllabus|home|page|website` changed, and
scores `links` into `course_websites` candidate rows. Answers

```
{ "accepted": n,
  "rejected": [ { "id": string, "reason": string } ],
  "profileStale": [courseID], "websitesPending": [courseID] }
```

A document that fails validation (an empty title or text, an id that does
not match its own kind/courseID/sourceID, an unknown kind) is reported in
`rejected` (`id` is "" when the entry had none) and does not fail the
batch: the rest are upserted and counted in `accepted`. `rejected` is `[]`
when there are none. A rejected document is never upserted and never
changes what the complete-set rule retires. Resending it unchanged will be
rejected again, so a client should log it and move on.

After the response is decided, an upload that inserted or changed any
`announcement`, `ed`, `page`, `module` or `syllabus` document starts fact
extraction for those courses on the server (`EdgeRuntime.waitUntil`; see
"Facts"). The client does nothing and the response is unchanged; a failure
there is logged and never fails the upload.

Client then POSTs `extract-profile` for `profileStale` without awaiting,
and fires `discover-websites` (at most 3 course ids per call; batch a
longer list across calls) for `websitesPending`, also without awaiting.
`websitesPending` is the affected courses (from `documents` +
`fullySyncedCourses` + `links`) that have no website verified within the
last 7 days *and* either already have a candidate row or are a CIS/CIT
course (the one department a URL can be guessed for with zero candidates
at all -- see `conventionURLs`). Maximum request body 6 MB; the client
chunks `documents` into batches of at most 200.

## `ask` — streamed answer

Request:

```
{ "question": string,
  "contextDocument": string,   -- the byte-stable AssistantContextDocument
  "excerpts": string,          -- rendered RETRIEVED EXCERPTS block, may be ""
  "askedAt": ISO8601,
  "courseIDs": [courseID],     -- the courses the student currently has
  "history": [ { "role": "user" | "assistant", "content": string } ] } -- [] for a first question;
  -- since 2026-11-02 the phone sends the earlier turns of the open conversation (last 6 messages, 6,000 characters)
```

Size caps (`_shared/askRequest.ts`, since 2026-10-27): `contextDocument` at
most 400,000 characters, `excerpts` 100,000, `question` 20,000, `history` 40
turns and 100,000 characters in all. A body over any cap is refused before the
model is called with `413 { "error": "payload_too_large", "message":
"ask request over size cap: <field>" }` (the message names the field, never
echoes content) and an `ask_outcomes` row of outcome `client_error`. A wrong
shape is a `400 bad_request`. The caps are ceilings on abuse, not on a heavy
student: a syllabus-sized prompt is about 56,000 characters of context
document.

A request may also carry an optional `x-lhf-probe` request header (at most
40 characters, `[A-Za-z0-9-]` only) to tag the `ask_outcomes` row this
request produces as belonging to a specific harness run rather than a real
student's question -- honored by both `ask` and `ask-canary`, since tagging
a row doesn't change how the request is served. A malformed or missing
header just leaves the row untagged.

Response is `text/event-stream`. Every event is one `data:` line of JSON:

```
data: {"type":"delta","text":"…"}
data: {"type":"done","usage":{"promptTokens":n,"completionTokens":n,"cachedTokens":n}}
data: {"type":"error","code":"quota_exceeded"|"upstream"|"bad_request","message":"…"}
```

The model is instructed to end with the same `<sources>COURSE|kind|detail;…</sources>`
line the app already parses (`SourcesBlockSplitter`); the server passes
model text through untouched. Since 2026-10-25 `kind` is one of `syllabus`,
`canvas`, `website`, `announcement` or `ed` (an excerpt labelled "ed
discussion"), and `detail` is the title of the excerpt or document the fact
came from, copied exactly as it appears between the quotes in the excerpt
line (only when no excerpt applies, a few words locating the fact), because
the phone links a source chip only when `detail` contains the cited
document's title as whole words. Errors before streaming starts are plain
JSON with an HTTP status: 401 unauthorized, 429
`{ "error": "quota_exceeded", "resetAt": ISO8601 }`, 502 upstream.

Server prompt order (stable prefix first, for provider prefix caching):
frozen system instructions → `contextDocument` → course profiles JSON,
keyed by site label (see "Catalog" below), for `courseIDs` → history → user
turn `Current date: …\n\n{excerpts}\n\nQUESTION: {question}`.

`ask` answers from the context and excerpts it was already handed, not by
reasoning the problem out. The default model was `z-ai/glm-5.3-flash`, a
thinking model that, with `reasoning` left unset, spends output tokens on
hidden reasoning before emitting any answer text at all on a large enough
prompt — the 2026-09-14 incident below. `reasoning: { effort: "low" }`
(OpenRouter's `{ enabled: false }` is rejected with a 400 by this model;
`effort: "low"` is accepted) cut that model's reasoning spend from ~300
tokens to ~6, but 2026-09-22 canary runs against the live function found it
does not fix the model's real failure mode: 30 timed probes still saw 12
take over 8s to first delta and one take 66s, several of them with *zero*
reported reasoning tokens — the tail is provider time-to-first-token, not
thinking, and no `reasoning` setting touches a queueing delay on
OpenRouter's or the provider's side.

**The primary model and the hedge.** The default primary model is now
`openai/gpt-4.1-mini` (`LHF_MODEL` still overrides it) — not a thinking
model, no `reasoning` field on its request at all, and 10/10 canary probes
answered correctly about dates between 1.9s and 3.0s to first delta. The
default fallback model is `z-ai/glm-5.3-flash` (`LHF_ASK_FALLBACK_MODEL`
overrides it), with `reasoning: { effort: "low" }` (`_shared/fallback.ts`'s
`reasoningFor`, applied to any model whose id starts with `z-ai/`,
primary or fallback). Since 2026-11-05 `reasoningFor` also gives
`anthropic/` models `{ effort: "low" }`, `LHF_ASK_REASONING` (a JSON
object) overrides the primary's reasoning for any model, and for an
`anthropic/` model the last stable `system` message (COURSE PROFILES) is
sent as a content-parts array carrying `cache_control: { type: "ephemeral" }`
so Anthropic caches the prefix; the request shape the phone sends is
unchanged. Rather than waiting the primary out and only then
trying the fallback, `ask` hedges: if the primary hasn't produced a content
delta within `HEDGE_AFTER_MS` (5s by default; `LHF_HEDGE_AFTER_MS` sets it,
an integer from 1000 to 30000), the fallback is started *concurrently*,
and whichever model produces the first content delta wins — the other is
aborted immediately, and once either has produced content the race is over
for good (no switching mid-answer). A primary that fails outright or
exhausts its whole stream with zero content *before* the hedge would even
fire skips straight to the fallback alone, sequentially, since there is
nothing left to race. Either way this all happens before the SSE response
is ever committed to the client — a 502 is still only possible if *both*
models come up with nothing. The whole race (primary alone, or primary and
fallback together) is bounded by `TOTAL_BUDGET_MS` (45s, well inside the
phone's own 60s `URLSession` timeout); once a winner is streaming, there is
no further time limit here. `MAX_TOKENS` stays 3000, raised from the
original 1200, so an answer with low- or no-effort reasoning has headroom
to spare. Models tried and rejected along the way on correctness rather
than latency: Gemini Flash/Flash-Lite, `glm-4.5-air` and `deepseek-v3.1`
answered fast but got a plain "what's due tomorrow?" wrong.

`ask_outcomes.detail` records which of these happened: absent for the
ordinary case (the primary answered on its own), `"hedged at <ms>ms; winner
<model>"` when the race was actually run, and `"fallback from <primary>
after <empty|upstream_error>"` when the fallback ran alone because the
primary never made it to the hedge. `ask_outcomes.model` is whichever model
actually produced the streamed answer, not necessarily the primary.

Quota: `ASK_DAILY_LIMIT` requests per user per UTC day (default 40) and
`ASK_MONTHLY_GLOBAL_LIMIT` requests across all users per calendar month
(default 100000). **A request is reserved before the model is called and
settled afterwards** (since 2026-10-27, hardening BE-C): `reserve_ask_usage`
checks both limits and charges one request in a single statement, so ten
parallel requests at 39 of 40 get exactly one reservation (the daily limit
is atomic; the global monthly limit is a snapshot read in the same call and
can overshoot by the number of requests in flight), and a refused request
never reaches the model and never moves the counter. `settle_ask_usage`
then adds the request's tokens to the day it was reserved on, in the
stream's `finally`, so it runs whether the stream ends cleanly, breaks, or
the student leaves. A reserved request stays counted if the model was called
and the student was shown something or walked away; it is given back
(`settle_ask_usage` with `p_refund`) only when it never reached the model or
failed before the student was shown anything *while still connected*.
Refunding an abandoned request would make "send a large prompt, hang up, get
the unit back" a free loop, so a client that left is never refunded. When the
client goes away (`req.signal`, or the response body being cancelled) every
upstream model request is aborted, including a hedge that would have started
afterwards. Questions and answers are never stored. The same reservation
guards `extract-announcement` (given back on a failure while the student is
still there, so a deterministic failure the phone keeps retrying cannot drain
the asks), `extract-profile` and `map-categories` (charged up front and not
given back, as before, and deliberately not aborted on disconnect: their
work is shared with classmates). The older `record_ask_usage` and
`ask_usage_counts` RPCs remain in the database for functions deployed before
`20261027100000_reserve_ask_usage.sql`; apply that migration before
deploying functions that call the new pair.

The reservation RPC carries a 1.5s client-side deadline and the settle RPC
4s (`_shared/quota.ts`'s `reserveUsage` / `settleUsage`), and both fail open
with a `console.warn` rather than propagate the failure: a reservation that
times out or errors is treated as "allow this call, unmetered" (no lease, so
nothing to settle), and a settle that times out or errors just leaves one
request's tokens uncounted, or one refund undone. A database stall degrades
the quota counter to "unmetered for that call," never a 502 -- the counter
protects the aggregate budget, not the individual student, so it must
never be the thing that makes `ask` (or the extract functions) unusable.
This follows a real incident: on 2026-09-13 20:47 UTC a student's `ask`
request came back 502 because `ask_usage_counts` hit Supabase's API-gateway
timeout — about 5 s in front of PostgREST — during a stall of that hop
(`ask: ask_usage_counts failed Gateway Timeout` in the function log; the
logs showed Postgres idle and the RPC never slower than 23 ms), even
though the RPC itself is two trivial lookups on a tiny table.

**Outcome telemetry.** Every call to `ask` (and `ask-canary`, below) writes
one `ask_outcomes` row via `record_ask_outcome`, classified as `answered`
(any `delta` text reached the student), `empty` (the stream ended clean
with zero characters -- the 2026-09-14 "reasoning ate the whole output cap"
shape this table exists to catch happening again, unnoticed, a second
time), `upstream_error` (the model backend failed, before or during
streaming), `quota` (the 429 path) or `client_error` (a malformed request
body, a refused or oversized one, or, with `detail` `"client disconnected"`, a
student who left mid-stream); `timeout` is reserved in the schema for a
future caller (such as a canary harness's own client-side deadline) and nothing in `ask/index.ts`
produces it today. The row carries the model, token counts (including
`reasoning_tokens` when OpenRouter's response reports one), content-length
and delta-count counters, latency, and -- for a failure -- the upstream
status and a capped error message (for an upstream error, the status and
the length of the provider's error body; since 2026-10-27 never the body's
text, in the log or the row, because a provider's refusal can quote the
prompt back), but never the question, the context document, the excerpts or
the answer; `probe` carries the `x-lhf-probe` tag
above, or is `null` for an ordinary request. Both this write and
the usage settlement (`settle_ask_usage`) are scheduled via Supabase Edge Runtime's
`EdgeRuntime.waitUntil` rather than awaited before the SSE stream's `done`
event is yielded (the SSE stream itself is always yielded last): awaiting
either one first would hold up the student's answer for a database
round-trip that has nothing to do with it, and the earlier code, which
awaited `record_ask_usage` *after* `yield done`, had it backwards in the
other direction -- on Supabase's Edge Runtime the isolate can be torn down
as soon as the client has read the last SSE event, before an `await` placed
after that generator's last `yield` is guaranteed to run at all,
under-counting usage in a way nothing surfaced. `ask_outcomes` is written
alongside `ask_usage` for exactly the same reason and the same fix applies
to both. This table has no read policy for `anon`/`authenticated` at all
(see `20260922090000_ask_outcomes.sql`) -- it is a system diagnostic, not
something a student's own client ever reads back.

## `ask-canary`

**Closed by default (2026-10-27).** The function answers only a request that
carries `x-lhf-probe-secret` equal, compared in constant time, to the
function secret `LHF_PROBE_SECRET`. With that secret unset, or with a missing
or wrong header, every request (OPTIONS included) gets Supabase's own
`404 { "code": "NOT_FOUND", "message": "Requested function was not found" }`,
so a gated canary looks undeployed. A valid anonymous JWT alone no longer
opens it: before this, anyone could pick the model, token cap and provider on
LHF's own OpenRouter key through it. Even with the secret, `probe` values are
held to a policy (`_shared/probe.ts`'s `ProbePolicy`):

- `model` and `fallbackModel` must be `openai/gpt-4.1-mini`,
  `z-ai/glm-5.3-flash`, the current `LHF_MODEL` / `LHF_ASK_FALLBACK_MODEL`, an
  entry of the comma-separated secret `LHF_PROBE_MODELS`, or start with
  `invalid/` (which cannot run; it is how to force the primary to fail).
- `maxTokens` is clamped to 4096, `hedgeAfterMs` to 30000, `temperature` to
  0..2.
- `provider` may carry only `order` (at most 8 plain names),
  `allow_fallbacks` and `data_collection: "deny"`; `reasoning` only `effort`
  (`low`/`medium`/`high`), `enabled` and `exclude`.

A well-formed value the policy refuses is a `400 bad_request` whose message
names the field (`probe.model is not on the canary's model allow-list`), with
a `client_error` outcome row; it is never silently replaced by the default,
which would record the default model's numbers under the candidate's tag. A
wrong-typed field is still dropped, as before. The harness
(`scripts/ask-probe.mjs`) reads the secret from the `LHF_PROBE_SECRET`
environment variable.

A harness-only twin of `ask` (`ask-canary/index.ts`), serving the exact same
`handleAsk` logic (`ask/index.ts`) with one difference: an optional
`probe` object in the request body is honored, letting a harness try a
different model, token cap, reasoning shape, provider order, or a
truncated context document against the identical prompt-building and
streaming code production `ask` runs, so a canary result actually predicts
production instead of exercising a parallel implementation that could
drift from it.

```
{ ...the same "ask" request body...,
  "probe"?: { "model"?: string, "maxTokens"?: number, "reasoning"?: any,
              "temperature"?: number, "provider"?: any,
              "contextTrimChars"?: number, "fallbackModel"?: string,
              "disableFallback"?: boolean, "hedgeAfterMs"?: number } }
```

`model`, `maxTokens` and `temperature` replace `ask`'s own constants for
this call only. `reasoning` and `provider` are forwarded verbatim as
OpenRouter's `reasoning`/`provider` request fields respectively -- `provider`
*replaces* the `data_collection`/`allow_fallbacks`/`order` object `ask`
would otherwise send, rather than merging with it; `reasoning` overrides
only the *primary* candidate's reasoning shape (the fallback candidate
always gets `reasoningFor`'s automatic choice -- point `model`, not
`fallbackModel`, at it to probe its own reasoning shape instead).
`contextTrimChars` truncates `contextDocument` to that many characters
before the prompt is built, which is what lets a harness reproduce the
2026-09-14 "reasoning ate the whole output cap" failure at a chosen prompt
size without a real 14.5k-token syllabus fixture on hand. `fallbackModel`
overrides the model `ask` races/falls back to (e.g. pairing it with a
bogus `model` forces the primary to fail immediately and proves the
fallback alone can answer); `disableFallback` turns off both the fallback
*and* the hedge for this call, so a harness can measure the primary model
by itself; `hedgeAfterMs` overrides how long the primary gets before the
fallback starts racing it, e.g. a near-zero value to exercise the race path
deterministically. A `probe` field sent to production `ask` (rather than
`ask-canary`) is silently ignored, never a 400 -- a client that happens to
send one, or a future harness pointed at the wrong URL, isn't punished for
it. This function still enforces the same quota and still writes
`ask_outcomes` rows (tag a run with the `x-lhf-probe` header above to tell
it apart from real traffic); it is an overridable door, not
an unmetered one.

## Catalog

The problem this solves: a Canvas course site is one thing, but the
registrar course underneath it can be several -- PHYS 0151 is one Canvas
site containing a 1.0 CU lecture and a 0.5 CU lab, and nothing before this
told `ask` that, so a question about "the class" could get answered from
whichever component's syllabus text happened to be retrieved.

Source: Penn Labs' public Penn Courses API (the backend behind Penn Course
Review), `GET https://penncoursereview.com/api/base/{semester}/courses/{DEPT-NNNN}/`,
no auth, no key. `{semester}` is always explicit, from `_shared/catalog.ts`'s
`academicSemester(now)`: the calendar date in America/New_York decides it
(Jan 1 - May 20 -> `YYYYA` spring, May 21 - Aug 15 -> `YYYYB` summer,
Aug 16 - Dec 31 -> `YYYYC` fall; e.g. `2026C`). The date decides because the
app does not send the Canvas term (`courses.term` is null) and Penn Labs'
`current` is whatever is open for registration, not what is in session; there
is no fallback to `current`. A row whose `semester` differs from
`academicSemester(now)` is refetched on the next manifest call however fresh
it is, and is never served: `ask` drops it from COURSE STRUCTURE and the
manifest's `catalog` omits it (`rowsForSemester`). Rollover incident,
2026-10-15: Penn Labs flipped `current` to `2027A` for advance registration,
so refetches stored Spring 2027 rooms and times for Fall 2026 students, and
fall-only courses (CIS 2620) 404ed and kept stale rows. `{DEPT-NNNN}` is the Canvas course code with its space
replaced by a dash (`PHYS 0151` -> `PHYS-0151`; see `_shared/catalog.ts`'s
`catalogCode`). Review-score fields the response also carries
(`course_quality`, `instructor_quality`, `difficulty`, `work_required`, at
both the course and section level) are Penn Labs' own aggregated Penn
Course Review data, not the registrar's, and are never stored -- out of
scope for this table on purpose.

What is kept from each section: its activity (lecture, lab, ...), credits,
and weekly meetings (weekday, start and end minutes after local midnight,
and the meeting's `room`, `null` when Penn Labs gives none or an empty
string -- an online section), plus each section's instructor names, stored
per component as `instructorsBySection` (section id -> names, trimmed,
deduped, sorted for byte stability; a section with no named instructor has
no key). Rooms and instructors feed only `ask`'s structure block; the
`CatalogEntryWire` the app receives is unchanged.

Storage: `catalog_courses`, one row per registrar course code (not one per
Canvas course id, and not one per enrolled student -- a registrar course is
the same fact for every semester's offering and every student in it).
`courses.catalog_code` is the join from a Canvas course site to its
registrar course; nullable, since a code `catalogCode` can't confidently
parse is left unlinked rather than guessed at.

Refresh rule: piggybacks on `sync`'s manifest step rather than a cron. After
`upsertCourses`, for every course in the manifest whose code resolves to a
catalog code, the server links `courses.catalog_code` and -- for at most 8
of those codes per call, each fetched concurrently with a 2.5 s timeout --
fetches a fresh `catalog_courses` row if none exists yet or the existing one
is more than 7 days old. This is deliberately not its own scheduled job:
only courses someone is enrolled in are worth a Penn Labs request for, and
every enrolled course already reaches this code path at least once an hour
(the app's own refresh loop calls `sync` that often), so there is no
staleness gap a cron would close that this doesn't already close on its
own. Failures (a 404, a timeout, a network error) are silent to the
manifest response and only ever logged as a count. A stored row's
`components` are normalized on read (`_shared/db.ts`'s `dbRowToCatalogRow`),
since `components` is jsonb and a row can predate a shape change such as
6104d86 adding `meetings`; a row that needed that normalization
(`componentsLackMeetings`) is refetched on the next manifest call even when
otherwise fresh, so a legacy row gets replaced rather than answering forever
without a schedule. The same rule covers rooms and instructors
(`componentsLackSectionDetails`): a stored meeting with no `room` key, or a
component with no `instructorsBySection` key, marks a row written before
those were kept, and it is refetched even when fresh. The test is key
*presence*, never null-ness: a stored `room: null` or
`instructorsBySection: {}` is a real answer (an online section, no listed
instructor), and testing the value would refetch such a course on every
manifest call forever.

Final exams (2026-11-28): Penn Labs carries no exam data, so a second,
separate read asks Path@Penn's public course search (no login) for it
(`_shared/finalExams.ts`). `POST https://courses.upenn.edu/api/?page=fose&route=search`
with `{"other":{"srcdb":"202630"},"criteria":[{"field":"keyword","value":"CIS 2400"}]}`
lists the sections (`code`, `crn`, `no`, `schd`, `isCancelled`); only the
exact code is kept. `route=details` with `{"group":"code:CIS 2400","key":"crn:61720","srcdb":"202630","matched":"crn:61720"}`
returns `exam_time`, HTML with one paragraph per room
(`Thursday, December 10, 2026: 9:00am to 11:00am in <a>CHEM 102</a>`),
empty when the Registrar lists none; an unknown CRN answers HTTP 200 with
`{"fatal":"result is null"}`. `srcdb` is the semester code with A/B/C as
10/20/30 (`2026C` -> `202630`). Lecture-like sections carry the exam, so
lecture-like sections are read first and every other exact-code, non-cancelled
section (recitations, labs) after them, at most 48 sections per course, 4
requests at a time: ECON 0100's lectures list nothing while all 27 of its
recitations list the Friday exam, each in its own room. Meaning of the stored values,
which every reader must keep apart: a section with sittings has a listed
exam; a section stored as `[]` is *not on the Registrar's schedule* (a
take-home, a project, an instructor-set exam, or none) and is never "no
final"; a section absent from the read is unknown (its request failed).

Storage, no migration: each component in the `catalog_courses.components`
jsonb carries an optional `finalExams: { readAt, bySection }` for its own
sections (section number -> sittings `{ day, startMinutes, endMinutes,
rooms }`); `CatalogCourseRow.finalExams` is the merged view derived on read
(earliest `readAt`) and is not itself stored. Its absence is not a legacy
row and never triggers a Penn Labs refetch; a Penn Labs refetch carries the
previous read over (same semester only). Refresh: `sync`'s manifest step
reads at most 4 courses per call (2 s per request, so a course with many recitations may take a few calls' worth of wall time and is still bounded by the cap) whose row is of the
current semester and for which `finalExamsNeedRefresh` is true: never read,
or, only inside exam season (New York dates Sep 20 - Dec 20 and
Feb 15 - May 20), read more than 12 hours ago. Outside the season a course
is read once. Which due courses get the 4 slots: never-read ones first, in an order that
rotates with a hash of the code and the UTC hour, then the oldest reads. A
failed or empty attempt is remembered inside the same jsonb as
`finalExamsAttempt: { at, noSections }` on each component (never a read,
never rendered): the course is not tried again for 24 hours when the search
listed no exact-code section, 1 hour after any other failure. A stored read
clears it. A read is merged over the previous one per section, so sections
whose request failed this time keep their old value and only `readAt` moves.
Every failure keeps the old value and is only logged as a count; the step
never fails a manifest. `ask` renders it as a `Final exam
(Path@Penn, read Nov 28): ...` sentence inside COURSE STRUCTURE, grouped by day and time and, under a shared
sitting, by room set (at most 6 sittings, 8 room groups, 6 section numbers per
list, cuts marked "…"); when the student's own lecture lists nothing but other
sections do it says so and gives theirs, and "no final is on the Registrar's
schedule" appears only when no section lists anything (`finalExams:
true` on `structureBlock`; the Announcement Watcher's call omits it), then
a short `FINAL EXAM RULES` paragraph from `_shared/pennCalendar.ts`
(dates only for semesters listed there).

Structure block: `ask`'s prompt carries a `COURSE STRUCTURE (from the Penn
registrar via Penn Labs)` system block, built by `_shared/catalog.ts`'s
`structureBlock` from the `catalog_courses` rows reachable through the
caller's enrolled courses' `catalog_code`. It sits after the context
document and before the course-profiles block (see "Server prompt order"
under `ask` above), one paragraph per course, sorted by catalog code for
the same byte-stability reason `buildMessages` sorts everything else in the
cached prefix: title and overall credits, then each component ("Lecture
(2 sections, 1.5 CU each)", "Lab (3 sections)" -- credits omitted per
component when no section states one), then grade modes offered, then
prerequisites, then a 600-character description. Empty when no enrolled
course has a resolved, fetched catalog row.

After the components sentence each course gets one `Sections:` sentence
(omitted when the course lists no sections), for example `Sections: 151 Lab
— Mon 3:30–5:29 PM, DRLB LAB, Peter Harnish; 401 Lecture (the student's
section) — Mon, Wed, Fri 10:00–10:59 AM, DRLB A1, Diana Van Winkle.` Each
item is the section number (the last dash-separated token of its id, the
number in the profile block's "(section 151)" site label), the component's
label, then days, times, room and instructors. Components follow activity
order and sections are sorted by id; meetings with the same span merge into
one weekday-ordered day list and different spans are joined with "and";
times are 12-hour with one AM/PM when both ends share it; the room clause is
dropped for a null room, the instructor clause when none, and a section with
no meetings reads "time not listed". At most 8 sections are listed per
component, then `and N more sections`; the student's own sections are always
listed (first) and marked "(the student's section)". `ask` derives those
from the same `courses` rows (`section`, `catalog_code`) it already reads
for the profile labels, enrolled ids only, and passes them to
`structureBlock` as `ownSectionsByCatalogCode`. The block holds the weekly
pattern only: never exam rooms or one-off room changes, which the system
instructions tell the model come only from the context document or
excerpts.

Manifest exchange: alongside `structureBlock`'s prose for `ask`, `sync`'s
manifest response also carries a `catalog` array (`CatalogEntryWire`, see
"Wire types" above) for the *app itself* to read -- meeting weekday/times
the Announcement Watcher resolves a phrase like "before class Thursday"
against, rather than defaulting to a fixed end-of-day time. One entry per
manifest course whose `catalog_code` already has a fetched `catalog_courses`
row (built by `_shared/catalog.ts`'s `catalogEntryWire`, looked up by
`_shared/db.ts`'s `selectCatalogEntriesForCourses`); a course that hasn't
resolved a code, or whose code hasn't had a successful Penn Labs fetch yet,
simply contributes nothing this call rather than an error or a placeholder.

RLS: `catalog_courses` needs no enrollment gate, unlike every other table in
this schema -- it's public registrar data with no student-specific angle,
so every `authenticated` caller may `SELECT` every row. There are still no
write policies; only `sync`'s service-role client ever writes it.

Multi-site courses: a single registrar course can be more than one Canvas
*site* -- PHYS 0151 is one `catalog_code` but two separate `courses` rows,
each with its own `course_id`, both resolving to the same catalog code but
carrying different `section` values (`"401"` for the lecture site, `"151"`
for the lab site; see `CourseSummaryWire.section` under "Wire types" above).
`sync`'s manifest `catalog` array reflects this directly: it is one entry
*per manifest `courseID`*, not per unique `catalog_code`
(`_shared/db.ts`'s `selectCatalogEntriesForCourses` keeps the
`course_id`/`catalog_code` pairing rather than deduplicating catalog rows
the way `ask`'s own catalog lookup does), so a student enrolled in both of
PHYS 0151's sites gets two `CatalogEntryWire` entries, one per `courseID`,
both carrying `catalogCode: "PHYS-0151"`.

`ask` uses `section` plus the resolved `catalog_courses` row to tell the two
sites apart for the model: `_shared/catalog.ts`'s `activityForSection` finds
which component (`"LEC"`, `"LAB"`, ...) a `section` belongs to, and
`siteLabel` turns that into a label like `"PHYS 0151 — lecture site (section
401)"` or `"PHYS 0151 — lab site (section 151)"` (falling back to `"PHYS
0151 (section 002)"` when the activity can't be resolved yet, and to the
bare code when there's no section at all). `ask/index.ts`'s
`loadCourseProfiles` keys the COURSE PROFILES prompt block by this label
rather than by course code or course id, so a course split across a lecture
site and a lab site carries one profile entry per site instead of one
clobbering the other; `SYSTEM_INSTRUCTIONS` tells the model to answer a
"class"/"lecture" question from the lecture site's profile and a "lab"
question from the lab site's, and to say which site an answer came from.
The COURSE STRUCTURE block, by contrast, is per `catalog_code`, not per
site -- `_shared/prompt.ts`'s `buildMessages` dedupes `catalog` rows by
`catalogCode` before calling `structureBlock`, so a course with two synced
sites still gets exactly one registrar-structure paragraph, not two
identical copies.

## Course websites

The problem this solves: a lot of Penn courses -- all of CIS, for one --
keep their real material on an external course website instead of Canvas.
Until this existed, none of that reached `ask`: a Canvas course site with
just a home page and a syllabus stub told the assistant almost nothing
about grading, the schedule, or projects, even though the professor's own
site had all of it.

**Discovery.** A URL becomes a `course_websites` candidate one of four
ways, recorded as `source`:

- `canvas-link` -- a link the client reported in `sync`'s upload `links`,
  scored by `_shared/websites.ts`'s `candidateFromLink`: +3 confidence when
  the URL contains the course's compact code (`cis2400`, `cis-2400`,
  `~cis2400`), +2 when the anchor text reads like "course website"/"course
  page", +1 when the host is `*.upenn.edu`. A link on an `IGNORED_HOSTS`
  host (Canvas, Gradescope, Ed, Zoom, Panopto, YouTube, Google Calendar/
  Docs/Forms, ...) is never a candidate.
- `cis-directory` -- an entry from the CIS Advising Handbook's course
  directory (`https://advising.cis.upenn.edu/course-dir/`), fetched by
  `discover-websites` at most once per 24 hours *total* (across every
  student's call, not once per student) via the service-role-only
  `directory_cache` table.
- `convention` -- the guessed `~courseN/current/` pattern off
  `seas.upenn.edu` and `cis.upenn.edu`, CIS/CIT only.
- `penn-labs-syllabus` -- Penn Labs' own `syllabus_url` field on the
  course's `catalog_courses` row, when present (often `null`).

**Verification.** `discover-websites` fetches every `candidate` row (and
every `verified` row whose `verified_at` is more than 7 days old) and
checks it with `verifyPage`: does the page's title/heading/first 3000
characters of body state both this course's code and the current
semester (`catalog_courses.semester`, matched via `termAliases` -- "2026C"
also matches "fall 2026", "26fa", "fa26", ...)? Both must hit for
`status` to become `verified`; a code match with no term match (a stale
prior-semester page) or vice versa leaves it `candidate`; a page that
doesn't match either becomes `rejected` and is not re-fetched on future
calls. A 404 or network failure leaves the row untouched -- neither
outcome is evidence the URL is wrong, only that this attempt to check it
failed.

**Crawling.** Once a course has a `verified` site, `discover-websites`
crawls it (`_shared/crawl.ts`): same host, same-or-deeper path as wherever
the start URL's redirects landed (so `~cis2400/current/` -> `~cis2400/
26fa/` never wanders into `~cis1210/...`), breadth-first, at most 40 pages,
depth 2, an 8-second per-request timeout, honoring `robots.txt`'s
`Disallow` for `User-agent: *`, and never following a link onto an
`IGNORED_HOSTS` host. A linked PDF (capped at 200 KB) is read via `unpdf`;
everything else is read as HTML. Re-crawled at most once per 7 days per
site. Every page becomes a `course_documents` row with `kind: "website"`,
`id` and `source_id` derived from a hash of the page's own URL (a crawled
page has no Canvas id to key on) rather than client-computed; a
previously-crawled page absent from a fresh crawl is marked `gone_at`, the
same rule `sync`'s fully-synced-course upload step applies to Canvas
documents. A crawled page whose title or URL matches
`/syllabus|polic|grading|logistics/i` also sets `courses.profile_stale =
true`, since that page is exactly the kind `extract-profile` wants to read
(see below).

**What it may fetch** (since 2026-10-27, hardening BE-F; `_shared/netguard.ts`).
Candidate URLs include any link a phone reported from a course page, so the
function holds every request, from verification and the CIS directory to
`robots.txt` and each crawled page, to these rules:

- **https only**, on the default port, no credentials in the URL. A URL we
  were handed that is spelled `http://` on the default port is **upgraded** to
  `https://` for the same host, path and query before any other rule looks at
  it (a Canvas link written `http://www.seas.upenn.edu/~cis2400/` is the same
  page, and most Penn hosts redirect to https anyway), whether it is a stored
  candidate, a crawl's start URL or an absolute link on a crawled page, so one
  page is not crawled under two schemes. Only that: a redirect that sends the
  request *down* to `http://` is still refused, and `http://host:8080/` is
  still refused by the port rule. The host must be a *name*: never an IP literal, never a name that only means
  something inside a network (`localhost`, a single label, `*.local`,
  `*.internal`, `*.intranet`, `*.lan`, `*.home.arpa`, `*.corp`, and the other
  reserved top-level names). **Any public host is allowed by default**,
  because a course's own site is often on its own domain (`cis1912.org`,
  `*.github.io`, a lab's site) and finding those is what discovery is for.
  The **host allow-list is opt-in**: setting the function secret
  `LHF_DISCOVERY_HOSTS` to a comma-separated list of suffixes restricts
  discovery to `upenn.edu` plus those suffixes (a blank value counts as
  unset). It is the switch for narrowing the function if it is ever abused.
  A candidate the rules refuse is left exactly as it was, like a network
  failure, so it is picked up again if the rules change. A `verified` site
  the rules refuse is **skipped for that call**: nothing is fetched, no
  existing website document is marked gone, and `last_crawled_at` is not
  stamped, so the next call tries it again instead of waiting seven days. That
  holds for a refusal found up front (an internal name, off the allow-list,
  resolving to a private address, or an address check that cannot run on this
  runtime) and for one found on the way (the start URL redirecting to a host
  the rules refuse), and the course is left out of the response's `crawled`
  list. It does not hold for a site that answered and had nothing to read, or
  returned a non-2xx start page: those are still a crawl that found no pages,
  and still retire the course's earlier website documents.
- **Public addresses only**, with or without an allow-list. The name is
  resolved (`Deno.resolveDns`, 3 s) and every address must be outside
  loopback, private, link-local (including the `169.254.169.254` metadata
  service), carrier-grade NAT, multicast, reserved and documentation ranges,
  in IPv4 and IPv6 (IPv4-mapped, NAT64, 6to4 and Teredo forms included). A
  name that does not resolve is refused. With no allow-list this is the
  control that stops an attacker-chosen name pointed at a private address, so
  if the runtime has no DNS API at all the URL is refused (discovery stays
  off until `LHF_DISCOVERY_HOSTS` is set); with an allow-list the hostname
  rules stand on their own, with a warning in the log. Residual risk: the
  name is resolved here and again by `fetch`, so DNS that changes between the
  two is not caught; an allow-list narrows who could try it.
- **Redirects are followed by the function, hop by hop** (`redirect:
  "manual"`, at most 5), and every hop is held to the rules above before it
  is requested. `redirect: "follow"` checked nothing.
- **Bodies are streamed with a cap and a deadline** and the connection is
  cancelled at either: HTML pages 1 MB (cut, and the text read so far is
  used), `robots.txt` 100 KB, a PDF 200 KB (over it, skipped), a
  verification fetch 500 KB, the CIS directory 2 MB (a truncated directory is
  not cached). The deadline per body is the request timeout (8 s). The crawl
  also stops starting pages once the call's 45 s budget is spent.

## `discover-websites`

Request `{ "courseIDs": [courseID] }`, at most 3 per call (batch a longer
`websitesPending` list across calls). The caller must be enrolled in every
listed course. Runs discovery, verification and (for at most one
newly-or-still-eligible site per course) a crawl for each, within a 45
second overall budget. Response:

```
{ "discovered": [ { "courseID", "url", "status" } ], "crawled": [courseID] }
```

`status` is the row's status *after* this call (`candidate`, `verified` or
`rejected`) for every candidate this call looked at, whether or not it
changed. `crawled` lists only the courses a crawl was actually attempted
for this call. Logs counts only, never a URL, title or page body.

## `extract-profile`

Request `{ "courseIDs": [courseID] }`. For each listed course that the
caller is enrolled in and whose `profile_stale` is true, the server builds
one `course_profiles` row from that course's live `syllabus`, `home` and
`page` documents plus any `website` document whose title or URL matches
`/syllabus|polic|grading|logistics|schedule/i` (at most
`PROFILE_INPUT_CHARS`, default 60000; input order is syllabus, then a
matching website page, then home, then page) and clears `profile_stale`.
Response `{ "updated": [courseID] }`.

**Time budget** (since 2026-10-27, hardening BE-12): one call may rebuild up
to 20 profiles, one model call after another, and now has a 40 second budget
(`EXTRACT_PROFILE_BUDGET_MS`). Past it no further course is started and a
model call in flight is aborted. A course not reached, or whose call was cut
off, keeps `profile_stale` set and is simply absent from `updated`, the same
outcome as an upstream failure, so the next sync's call picks it up. The wire
shape is unchanged.

**Cool-down for a course that always overruns** (migration
`20261027120000_profile_budget_cooldown.sql`, column
`courses.profile_budget_aborted_at`). Retrying a course whose build always
runs past the budget cost a unit of the student's quota and 40 seconds on
every sync, for nothing. When the budget cuts a course's model call off, the
course is stamped; for the next 24 hours calls skip it (it stays
`profile_stale`) and a call whose every stale course is cooling down makes no
model call and gives its reserved unit back. A successful build clears the
stamp, and the course is tried again once 24 hours have passed. A course that
was never reached because the budget was already spent is not stamped, only
the one whose call was aborted. The stamp is read and written best-effort: if
the column does not exist yet, nothing is cooling down and builds proceed as
before, so the function and the migration can be deployed in either order. Still charged once per call, not per course: charging per
course would let a sync of several courses spend several of the student's 40
daily requests, and `profile_stale` is re-set whenever a page's content
changes, so that is a product decision, not part of this change.

Profile JSON (every field optional, strings are verbatim quotes or close
paraphrases of the source, never inferred):

```
{ "gradingWeights": [ { "name", "percent", "expectedCount"?, "dropLowest"? } ],
  "latePolicy": string, "attendancePolicy": string,
  "examDates": [ { "name", "date"?, "text" } ],
  "officeHours": [ { "who", "when", "where"? } ],
  "contacts": [ { "name", "role"?, "email"? } ],
  "textbooks": [ string ],
  "keyPolicies": [ { "topic", "text" } ],
  "components": [ { "name", "gradingBasis"?, "creditUnits"?, "notes"? } ],
  "sourceDocumentIDs": [ string ] }
```

`examDates[].date` is an ISO 8601 date when the source gives an exact one and
is omitted otherwise ("midterm week" is not a date). The prompt gives the
model no current date or term, so a date the syllabus writes without a year
rests on the model's guess of the year. `sync` passes the date on once
normalized (see "sync" above). The app discards one more than 150 days in
the past as a previous term's, and does not let the server's day override a
reading from the syllabus text on the phone whose line named a weekday that
fits the date it chose; where the two agree on the day it keeps the time of
day the phone read, since the server's date has none.

`components` is only populated when the syllabus itself distinguishes parts
of the course (e.g. "the lab is graded pass/fail, 0.5 CU") -- not simply
because the registrar's section list says there is a lab (that's
`catalog_courses.components` below, a different fact from a different
source). "name" is the component as the syllabus names it; "gradingBasis",
"creditUnits" and "notes" are each omitted unless the syllabus states that
component's own value.

A `gradingWeights` entry's "expectedCount" is the number of items the
syllabus states that category has ("12 labs", "three midterms" -> 3);
"dropLowest" is how many of that category's lowest scores the syllabus
says are dropped ("the lowest two homework grades are dropped" -> 2). Both
are plain non-negative integers, never inferred, omitted whenever the
syllabus doesn't state one. Grade Watcher uses these to tell a student
they're missing an expected item and to apply the syllabus's own drop rule
when averaging a category, rather than the app guessing either from the
grades it has actually seen post.

## Facts and `extract-facts`

A **fact** is one thing a pooled course document says that changes the
course's work: a `new_task`, or a `cancel` / `reschedule` / `scope_change` /
`note` on an item the course already has, or a `needs_review` (an item put
in doubt; shown to the student, never applied). The prompt, the strict JSON
schema and the checks are `_shared/facts.ts`, measured in
`docs/EXTRACT_FACTS_BENCH_2026-11-03.md`. Facts are **course-level and carry
nothing personal**: no user id is stored with a fact, an extraction or a
budget counter, and which student's upload triggered an extraction is not
recorded.

**What gets read.** Live documents of kind `announcement`, `ed`, `page`,
`module` and `syllabus`, once per `(document id, content_hash)`; an edited
document is read again under its new hash. The model is shown the **item
index** the server builds from the course's live documents: every
`assignment` (id = its Canvas `sourceID`, with `dueAt`) and every `module`
document that has a `dueAt` (id = `module:<sourceID>`), at most 200, nearest
to now first (by distance from the current time, either side; undated last),
so a large or recycled course shows the model its current weeks, plus the
course's meeting pattern from the catalog when it has one (no room), in
`America/New_York`. A fact's `target` is one of those ids, or null.
`rejected` facts (a quote not in the title or text, an unknown target, a
missing target, a missing title on a `new_task`, `scope_change` or `note`, a
`reschedule` without a date (`due_required`) or more than 400 days from now)
are counted by reason and never stored. A `due_at` with no UTC offset
(`"2026-11-10"`, `"2026-11-10T23:59"`) is read as local time in the
document's zone, a date-only one as 23:59 that day, and is stored as an
instant. A title is trimmed and cut at 200 characters, not rejected. A document that yields nothing is
recorded as read, so it is not paid for again.

**Model.** `LHF_FACTS_MODEL`, default `anthropic/claude-haiku-5.5`, through
`chatCompletionJSON` with `response_format: { "type": "json_schema",
"json_schema": { "name": "facts", "strict": true, "schema": FACTS_JSON_SCHEMA } }`,
`reasoning: { "effort": "low" }`, `temperature: 0`, `max_tokens: 4000`, and
the usual `provider: { "data_collection": "deny", "allow_fallbacks": true }`.
`provider.require_parameters` is never sent: it makes OpenRouter 404 every
Haiku 5.5 request (measured 2026-11-03). One call is cut off at 20 seconds.
`LHF_FACTS_DISABLED=1` switches the whole thing off.

**Quote folding.** A fact's `quote` must appear in the document's title and text after both sides get the same folding (Unicode NFKC, curly quotes to straight, en/em dashes to "-", non-breaking space to space, whitespace collapsed, lowercased); the stored quote is the model's string as emitted.

**Budgets** (`claim_fact_extraction`, one atomic database call before every
model call): at most 60 extractions per course per UTC day
(`FACTS_COURSE_DAILY_LIMIT`), 400 per course per calendar month
(`FACTS_COURSE_MONTHLY_LIMIT`) and 5000 per calendar month across all courses
(`FACTS_MONTHLY_GLOBAL_LIMIT`). The per-course monthly cap is there so a few
accounts uploading junk revisions of one course's material can spend that
course's allowance but not the global one every other course shares. Exhausted
means the document is recorded
`skipped_budget` and picked up on a later call, never read for free. A failed
call (HTTP error, timeout, an answer that is not the schema) is recorded
`failed` and retried by later runs, at most 3 attempts in all, then given up.
A run does not start a document with less than 8 seconds of its 50 second
budget left: nothing is claimed, so no budget unit or attempt is charged, and
the document stays pending for the next run. A finished extraction (delete the
old facts, insert the new, update the row) is one database transaction
(`finish_fact_extraction`, `20261105090000_finish_fact_extraction.sql`, which
must be applied before the `extract-facts` that calls it is deployed). A
document that is edited between being listed and being read is skipped
without a row, so new text is never stored under the old hash. A call is never
repeated while another is running it (a `running` row younger
than 5 minutes is left alone).

**Who runs it.** `sync` after an upload that changed eligible documents
(above), and `extract-facts` on request. A run takes at most 10 documents
(`FACTS_MAX_DOCUMENTS_PER_RUN`), newest first, inside a 50 second budget
(`FACTS_RUN_BUDGET_MS`), three at a time. The newest-first order means a
first sync of a big course reads this week's posts first and spreads the
older backlog over the following days.

**Trust and privacy.** Facts are suggestions: the client applies them with
undo and shows their provenance (`quote`, `documentID`), never silently. They
are derived from the pooled copy of a document, and an enrolled user can
upload that text (enrollment is asserted, see Limitations), so the pool's
existing trust model applies unchanged: a fact is only as trustworthy as
course material any enrolled student could have uploaded. Fact extraction is
course-level and ignores the announcement "AI assist" switch, which governs
only what a phone asks the model about its own posts (`extract-announcement`);
a student's switch does not stop facts being made from material a classmate
pooled. Disconnecting Canvas removes the student's enrollment, so no further
material is pooled from that phone.

**Storage** (`20261104090000_course_facts.sql`): `course_fact_extractions`
(one row per document revision: status `pending | running | done | failed |
skipped_budget`, attempts, fact and rejected counts, reject reasons by
count, model, prompt/completion/reasoning tokens, OpenRouter's own cost,
latency; no text, no quote), `course_facts` (one row per accepted fact, with
a bigint identity `seq`), `fact_extraction_budget` (per course per day), and
the service-role-only `claim_fact_extraction` function. `course_facts` is
readable by enrolled students through the same `is_enrolled` policy as
`course_profiles`; the other tables are service-role only. All three cascade
from the course / document, so facts go with the material they came from.

**Serving.** The manifest sends `facts` (see `CourseFactWire`) for the
caller's courses with `seq > factsSince`, in `seq` order, at most 1000 a
call, and `factsCursor` = the highest `seq` it read. A fact is withheld
while its document is gone or has since been edited to a different
`content_hash` (the new revision gets its own extraction); withheld rows
still advance the cursor. `seq` values become visible in commit order, which
can differ from their number, so a fact committed late can sit below a
cursor already handed out; a client that wants none missed re-reads from
absent `factsSince` now and then. `documentID` and `contentHash` let a client
drop the facts of a revision it knows is stale. `dueAt` is an ISO 8601
instant (the model's local time is converted), `target` is an item id from
the index above, and `quote` is the verbatim sentence from the document.
The manifest is the filtered view: facts of gone or edited documents are
withheld there. A direct PostgREST read of `course_facts` (allowed to enrolled
students by RLS) is not filtered and can return them.

### `extract-facts`

POST, authenticated like the others (version header optional). Request
`{ "courseId"?: string }`: that course (403 `not_enrolled` if the caller is
not enrolled), or, absent, every course the caller is enrolled in (at most
60). Runs one extraction pass as above and answers

```
{ "attempted": n, "done": n, "failed": n, "skippedBudget": n,
  "facts": n,        -- facts accepted this pass
  "remaining": n }   -- eligible documents still pending
```

It does not charge the student's `ask` quota: its cost is bounded per course
and per month by the budgets above, and the work is shared by the class.
Nothing is logged but course and document ids, statuses and counts.

## `extract-announcement`

Request `{ "announcementID", "courseCode", "title", "message", "postedAt"?, "now": ISO8601 }`.
Response `{ "assignments": [ { "title", "dueAt"?, "kind" } ], "relevance"?: { "kind", "until"?: ISO8601 } }`, where `kind`
is `"submission"` (handed in or completed on a platform -- homework, a
quiz, a survey, an upload) or `"preparation"` (read/watch/review/bring/
prepare, nothing to hand in); the model defaults to `"submission"` when it
omits or misstates `kind`. Replaces the user-key
`ClaudeAnnouncementExtractor`. Counted against the same daily quota.

`relevance` is the model's judgment of how long the post *as a whole* stays
worth listing, independent of whether it yielded any task (an informational
post has `"assignments": []` and is where it matters most). Its `kind` is
one of four values, and nothing else is ever returned:

| `kind` | The post is... | `until` |
|---|---|---|
| `"event"` | about a dated happening: an exam, a review session, office hours, a room or time change | when the happening is over |
| `"task"` | mainly about work to do | the latest due date it names, if any |
| `"standing"` | a resource or policy useful for the rest of the term: a formula sheet, an office-hours schedule, a solutions directory, a grading policy | absent |
| `"news"` | an FYI that stops mattering within days: grades released, slides posted, a reminder about something already acted on | absent |

`relevance` is **optional and additive**: the key is omitted entirely (never
`null`) when the model gave none, or gave one the server could not use -- no
`relevance` object, a `kind` that is not exactly one of the four, or text
that does not parse. A shipped client that does not know the field ignores
it (Swift `Decodable` drops unknown keys), so the response to an old client
is the same one it always got, and a new client must treat a missing
`relevance` as "no judgment, decide the old way". `until` is an ISO 8601
datetime and is kept only when it parses as a date within `[now - 1 day,
now + 200 days]` of the request's `now`; otherwise just `until` is dropped
and `kind` survives. It is returned as the model wrote it, not
re-serialised. A bad `relevance` can never fail the request or change
`assignments` (`_shared/announcement.ts`'s `parseRelevance` and
`parseAssignments` read the model's text independently). The server does
not receive anything new for this: the post's title and text were already
sent, and `relevance` is derived from them in the same model call, with
nothing stored.

The server resolves `courseCode` against the caller's own enrollments (the
`courses` row whose `code` matches case-insensitively and ignoring
space/dash differences -- `_shared/announcement.ts`'s `courseCodesMatch`)
to load that course's registrar catalog row and syllabus-derived profile,
and folds three optional blocks into the model's user message ahead of the
announcement body, in this order: `COURSE STRUCTURE` (`structureBlock` for
the one resolved course), `CLASS MEETINGS` (one line per class meeting,
e.g. `LEC Tue 10:15–11:44 (section 401)`, sorted by weekday then start
time -- see `_shared/catalog.ts`'s weekday/time convention under "Wire
types" above), and `COURSE PROFILE` (a small stable-JSON subset of the
course's profile -- only `gradingWeights`, `latePolicy`, `components`,
`keyPolicies`). This is what lets the model resolve "before class
Thursday" to the section's actual start time (`ANNOUNCEMENT_INSTRUCTIONS`
tells it to prefer this over guessing 11:59 PM) instead of the
one-size-fits-all end-of-day default it used before class meeting times
existed anywhere in this system. Any step of that resolution coming up
empty -- no enrollment match, no catalog code, no fetched catalog row, no
profile row -- degrades to omitting that block, never an error; extracting
a task never depends on this context being available.

`ANNOUNCEMENT_INSTRUCTIONS` also draws an explicit line the on-device
heuristic used to miss: a sentence in passive voice or the first person
about the instructor's *own* action ("the slides discussed today have been
posted", "I uploaded the recording", "we will cover chapter 6 next week")
is informational and yields no task, even when it names course material by
title -- this is the fix for the real failure that turned "The slides
discussed today have been posted." into an overdue assignment.

## `degree-advisor`

Request `{ "question", "history": [{ "role": "user"|"assistant", "content" }], "context", "terms": [{ "code", "label" }], "addable": [course code], "programs"?: [{ "code", "name", "kind" }], "requirements"?: [{ "tag", "label", "degree", "need", "patterns": [string] }], "now": ISO8601, "round"?: 1|2|3 }`.
`round` is optional (absent reads as 1): the phone's automatic continuation round of a whole-plan request; any other value (0, 4, a non-integer, a string) makes the body malformed. The DOCUMENT may carry a phone-built `STILL NEEDED` section (lines such as `computer science | [R4] Humanities | 2 courses left`) that the prompt treats as the work list.
`context` is a text document the phone builds: Penn's audit for each of the
student's degrees, their semesters and their own plan. `terms` and `addable`
are the term codes (six digits, e.g. `202730`) and course codes (e.g.
`CIS 4710`) the phone will accept as plan edits. `programs` is optional (a
version-1 phone sends none; missing reads as `[]`): the programs the phone can
fetch a what-if audit for, the student's concentration options and sibling
majors, each `code` 1 to 40 characters, `name` 1 to 80, `kind` 1 to 20, at most
80 of them.

`requirements` is optional (missing reads as `[]`): the requirements Penn
describes in words with no course list. `tag` matches `R` plus 1 to 3 digits
and is unique; `label` 1 to 160 characters; `degree` 0 to 80; `need` 0 to 40
(for example "need 4 courses", "need 2 cu", or ""); `patterns` 0 to 20 strings
of 1 to 20 characters each (Degree Works wildcards such as "MGMT @", "CIS 2@",
"@ @"); at most 120 entries. Any violation makes the whole body malformed.
They are rendered to the model as a REQUIREMENTS section after ADDABLE.

Response `{ "actions": [ { "op": "add"|"remove"|"move", "code", "term", "toTerm": string|null, "for": string|null, "title": string|null, "credits": number|null } ], "whatIf": string|null, "planning": boolean, "answer": string, "dropped": [string], "model": string }`.
`planning` is the model's flag that the student asked for a plan to be built, filled, extended or completed (in this message or, on a continuation round, earlier); missing or non-boolean reads as false, and it passes through unchanged when `whatIf` is set. `dropped` is the normalized codes of picks removed because Penn Labs did not find them (empty otherwise, at most 80).
`answer` is at most 2000 characters (the prompt asks for 150 words and not to
list the added codes, which the app shows itself); `actions` is empty for a
plain question. The schema orders the fields `actions`, `whatIf`, `planning`, `answer` (all required) so
the model decides before it describes. `model` is the id that actually answered
(the primary, or the fallback when it was used, including after a 400/404 retry).
`whatIf` is the `code` of one entry of `programs` that the model wants audited
before it can plan, else null; the server keeps it only when it equals a listed
code, and then forces `actions` to `[]`. **What-if round trip:** when `whatIf`
is set, the phone fetches Penn's audit for that program and sends the question
again with that audit in `context` and `programs: []`. The server drops any action the model should not
have made: an `add` of a code not in `addable`, a `term` or `toTerm` not in
`terms`, a `move` whose `toTerm` is missing or equal to `term`, duplicates, and
anything past 80. Codes come back upper-cased with single spaces. `toTerm` is
null except for `move`. The phone validates again; the server's check exists
because the model's output is untrusted.

**Picks.** An `add` whose code is not in `addable` is a *pick*, a real Penn
course for a requirement Penn lists no courses for. It is kept only if `for`
names a tag in `requirements`, the code looks like `SUBJ 1234` (2 to 5 letters,
four digits), it matches at least one of that requirement's `patterns` (when it
has any; `@` as the subject matches any subject, `@` or all-`@` as the number
matches any number, digits then `@` is a prefix, plain digits are exact, and
anything else, such as a range, matches nothing), and Penn's catalogue knows it
(below). A kept pick carries `for`, and `title` and `credits` (null when Penn
Labs gives none) from the catalogue. For an `add` of an `addable` code, `for`
is passed through only if it is a listed tag, else null, and `title` and
`credits` are null. `remove` and `move` carry null for all three.

**Penn Labs check.** After the model answers, the server looks each distinct
pick code (at most 60; extras are unverified and dropped) up at
`https://penncoursereview.com/api/base/{semester}/courses/{SUBJ}-{NUM}/`, for
up to four semesters in order, stopping at the first 200: the current academic
semester, the next regular one (summer skipped), then each of those one year back
(2026C: 2026C, 2027A, 2025C, 2026A; never Penn Labs' `current`), with a 3 s timeout per request, all in parallel. A
200 with a string `id` and `title` counts as found; anything else leaves the
pick unverified and it is dropped silently. What leaves the server for this is
course codes only, to penncoursereview.com: no student data, no question, no
document. The log carries one counts-and-ids line per request (`degree-advisor: round R model M ms T actions A picks P kept K planning B completion_tokens N`, T being the model call time; the OpenRouter helper does not expose the finish reason, so it is not logged).

Caps (anything over, or malformed, is 400 `bad_request`, "malformed
degree-advisor request"; unknown extra keys are ignored): `question` 1 to 1000
characters after trim; `history` 0 to 6 entries, 6000 characters of content in
all; `context` 1 to 60000; `terms` 0 to 12; `addable` 0 to 800.

Errors as `extract-announcement`: 401, 426 (`update_required`), 429
`{ "error": "quota_exceeded", "resetAt" }`, 502 `upstream` (including model
output that cannot be read, which gives the unit back). It shares the per-user
daily quota with `ask`; one request is one unit, kept once the model has
answered.

Nothing is stored: no table, no migration, and the question, the document and
the answer are never logged (log lines carry statuses and model ids only). What
leaves the phone for this call is the question, the earlier turns, the document
and the code lists; the owner accepted that degree data goes to the server for
it.

Model `LHF_DEGREE_MODEL` (default `anthropic/claude-sonnet-5.5`), fallback
`LHF_DEGREE_FALLBACK_MODEL` (default `anthropic/claude-haiku-5.5`), provider
order `LHF_PROVIDER_ORDER`. Strict JSON schema, `reasoning: { effort: "low" }` on every round,
10000 max tokens, temperature 0.2. Completeness of a whole plan comes from the
phone's continuation rounds (up to 3), not from longer thinking: medium effort
outlived the phone's timeout. When the primary's output cannot be read (for
example truncated JSON), the server retries once with the fallback model alone
before answering 502; no retry if the client has gone.

### `degree-advisor`: structured plans (2026-11-15)

A phone that has Penn's audits in structured form adds one optional request key:
`structured: { "audits": [{ "degreeId": string (1..120), "label": string (0..120), "audit": <DegreeAudit JSON object> }] (1..6), "history": { "<termCode>": [course code] }, "currentTerm": "202630" }`.
The raw JSON of `structured` is capped at 1,500,000 characters; any wrong shape,
an over-cap size, or a `currentTerm` that is not a Penn term (six digits ending
in 10, 20 or 30) makes the body malformed (400); `history` keys that are not
Penn terms are dropped. `history` may be omitted (reads as `{}`). A phone that sends no
`structured` gets exactly the behaviour documented above (same prompt, schema,
response keys and log line).

With `structured`, the first model call uses a different strict schema and the
instructions gain an INTENT section. The schema's property order is `intent`,
`whatIf`, `targetTerm`, `maxLoad`, `loadApproved`, `assumeApprovals`, `allowSummer`, `waive`, `avoid`, `prefer`,
`actions`, `planning`, `answer`. `intent` is `question`, `edit`, `plan` or
`email`: `plan` when the student asks to build, fill, complete or check whether a
plan or finish date works; `email` when they ask for an advisor email (the plan
runs too); `edit` for adding, moving or removing a few courses; `question`
otherwise. `targetTerm` is a six-digit term code or null ("by spring 2028" is
`202810`; "on time" is the semester on the DOCUMENT's FINISH line, or null);
`maxLoad` credit units per semester or null; `loadApproved` true only when the student
says they are already approved for the load they name (or for 6.5), else null (with no
`maxLoad` the engine then plans at 6.5 and the load is a stated fact, never listed as an
approval or as "needs approval"); `assumeApprovals` true only when the student asks to see the
best case or says to assume their advisor approves, else null; `allowSummer` boolean or null;
`waive` short requirement labels the student says are handled; `avoid` and
`prefer` course codes. Every field is read leniently (a bad value is its neutral
value; an unknown intent is `question`).

- `question`, `edit`, or any intent with a valid `whatIf`: answered exactly as
  before from the same JSON (`actions` validated and picks checked as above; no
  `plan`, no `email`).
- `plan` and `email`: the `answer` of this call is never shown (the instruction asks for one neutral sentence; on the what-if path the server replaces it with "Reading Penn's audit for <program> first."). The intent call is capped at 4000 tokens. The server runs the
  deterministic planner (`_shared/degreePlanner/`): audits to requirement slots,
  public catalogue data, one plan, then a second pass with the chosen courses'
  prerequisites so they order the schedule (skipped, with a note, when the
  25-second engine budget is nearly spent). A second model call (reasoning low,
  4000 tokens, `{ answer, email }`) explains the result: at most 170 words, plain
  text, no course list, says whether the target is met and under which scenario,
  names the double-counting saving, the unfilled requirements and the petitions
  ("ask your advisor"), "would count toward", never met or satisfied, never a
  promise. `email` is written only for intent `email` (under 300 words, only the
  placeholders `[advisor name]` and `[your name]`).

Response for `plan` and `email`: `{ "answer", "actions": [], "whatIf": null,
"planning": false, "dropped": [], "model", "plan": PlanResult, "email"?: string }`.
`email` is present only for intent `email` and only when the model wrote one.
`plan` is `{ remainingCredits, remainingCreditsWithoutOverlap, scenarios:
[{ id: "standard"|"summer"|"fullSummer"|"approved"|"student"|"best", label, maxLoad, summer,
finishTerm: string|null, meetsTarget }], chosen, schedule: [{ term, credits,
registeredCredits?, courses: [{ code, title, credits, countsToward: [string],
slotIds: [string], approval:
"automatic"|"petition"|"check", note? }] }], unfilled: [{ slotId, degreeLabel,
label, reason }], petitions: [{ code, slots: [string], savesCredits }],
approvals: [string], bestCase?: { finishTerm: string|null, approvals: [string] },
coverage: [{ degreeId, slots, filled, complete }],
advisorQuestions: [{ id, kind: "doubleCount"|"placement"|"load", question, detail,
answer: "yes"|"no"|null }], notes: [string] }`. When `plan` is present the phone replaces its future semesters with
`plan.schedule` and ignores `actions`. `registeredCredits` (omitted when 0) is
what the student is already registered for in that future term (taken from
`structured.history`; `credits` is only what the plan adds, and a term's load is
the two together, capped by the scenario's load). A term with registered courses
and nothing new still appears, with `courses: []`. `slotIds` has the length and
order of `countsToward`: the ids of the requirement slots the course fills,
`degreeId|blockId|ruleId`, or `degreeId|blockId|ruleId|COURSE CODE` for a slot
made per advised course.
Scenario `best` (always reported, 6.5 cu semesters, summers of up to 4 cu (Engineering's limit; the other scenarios use 2) unless the student
said no, every petition pair counted as if the advisor approved it, and the
`wharton.language` slots treated as met by the placement exam when the student
has taken nothing in a language subject) is `chosen` only when `standard`,
`summer`, `approved` and `student` all miss the target and `best` meets it; its
schedule is a separate course selection, its petition courses carry approval
`petition`, and `notes` has a "best case assumes ..." line naming each
assumption. Two matching rules apply to every scenario: a course from an
"Area List" rule also counts toward the same SEAS degree's CIS elective rule
(automatic, not a petition), and a course numbered 6000 or above matches a slot
only through an explicit course option of that slot. Every `unfilled` entry has a
non-empty `label` (the rule's, else its block's title, else "a requirement"). If the planner throws, the response is the fixed sentence "I couldn't build the plan just now. Try again in a moment." with no `plan` (log line `degree-advisor: engine failed`);
if only the explaining call fails, the plan is returned with a one-sentence
numeric summary as the answer.

**Time and work bounds.** The 25-second engine budget bounds all catalogue work:
every request's timeout is the smaller of its own and the time left, no request
starts once the deadline has passed (what was gathered is used), and the
caller's disconnect cuts requests off. The whole structured request is held under
about 130 s (the phone waits 150): the intent call is cut off at 70 s from the
start, and the explaining call is skipped, with the numeric summary used, when
less than 20 s of the 130 remain. Hostile input is capped: at most 200
requirement slots across all degrees (extras dropped, note "the audit was too
large; some requirements were not planned"), 40 attribute codes, 60 subjects and
150 explicit codes in the first catalogue pass (60 in the second), and the
module-level catalogue cache holds 2000 entries, oldest evicted. A `waive`
label must be 4+ characters and not a generic word; the exact label wins, else
the single slot containing it (several: ambiguous, none waived); waived labels
are listed in a note ("treated as done: ..."). `notes` also say when the chosen
load needs advisor approval or special permission, when a language course from
level 200 up assumes placement, and when nothing is left to plan.

**Public data requested by the planner** (no student data, no question, no
document; course codes, subjects and attribute codes only): Penn Labs
`https://penncoursereview.com/api/base/{semester}/courses/` (course lists),
`.../{semester}/search/courses/?attributes={ATTR}` (attribute membership),
`.../{semester}/courses/{SUBJ}-{NUM}/` (prerequisites, attributes,
crosslistings for the chosen courses), semesters named explicitly as in the
Penn Labs check above, and the CIS technical-elective list
`https://advising.cis.upenn.edu/assets/json/37cu_csci_tech_elective_list.json`.
Failures leave holes, never errors; an empty catalogue yields a plan from the
audits' explicit options with a note.

`approvals` (at most 8 labels of at most 80 characters) is everything the CHOSEN
scenario still depends on that someone else must grant or that is an assumption
(a within-degree double count, the language placement exam, a load above 5.5 that
is not a stated fact); empty when it depends on nothing. A 4 cu summer is Penn's
own limit, not an approval: it is the ordinary scenario `fullSummer` (the highest
load needing no new approval, summers at 4 cu). `best` (petitions, the placement
exam) is computed and listed in `scenarios` but is `chosen` only when the intent
says `assumeApprovals`; otherwise `chosen` is the first scenario meeting the target
among those that need no new approval (order: student, standard, summer,
fullSummer, approved if its load is a stated fact), else the earliest-finishing
such one. When an earlier finish exists only with approvals, `bestCase` carries it
and, when the target is reachable only that way, a note says so; the schedule shown
never assumes them.

`coverage` has one entry per degree in request order, for the chosen schedule: `slots`
is the open requirement slots considered (unfillable ones included), `filled` how many
are met by a course in the returned schedule or by a stated fact (a waive, an advisor
yes on placement, the capstone met by senior design), and `complete` is true only when
`filled === slots`, no `unfilled` row names the degree (the 46 cu floor row names both),
and every chosen course is placed. Slots a registered or in-progress course already
meets are not open in the audit and are not counted. Counts only; the phone derives its
own figure. When the request had a target term, `plan.targetTerm` echoes it and each
entry adds `filledByTarget` (like `filled`, but a slot counts only when its course is
placed in a term at or before the target; waived and fact-met slots count as before)
and `bestFilledByTarget` (the same count for the best-case scenario, against the same
`slots`; a slot the best case drops by assuming the placement exam counts as filled).
Both are omitted without a target. `filledByTarget <= filled <= slots` and
`filledByTarget <= bestFilledByTarget <= slots` always hold (the best figure is clamped up
to the chosen one).

`advisorQuestions` (at most 12, most valuable first) asks one question for each
thing the best case leans on that nobody granted, plus every question already
answered that still applies. `id` is deterministic for the same audits
(`doubleCount:<degreeId>:<course>:<slotIdA>+<slotIdB>` sorted, `placement:language:<degreeId>`,
`load:6.5`); `question` is one plain sentence ending in "?" (no ids), `detail` says what
a yes changes, `answer` echoes the recorded answer. A request may carry a top-level
`advisorAnswers: [{ id, answer: "yes"|"no" }]` beside `structured` (at most 40; an
element with a bad id (1..200 characters) or an answer other than exactly `yes`/`no`
is dropped, the request is never refused for it). Semantics: yes on a `doubleCount`
id grants that slot pair to the ordinary scenarios (no longer an approval; a note
says so), no refuses it in every scenario including `best`; yes on
`placement:language:<degreeId>` waives that degree's language requirement, no stops
the best case assuming it; yes on `load:<n>` is `loadApproved` at that load, no
keeps every scenario at the standard load; a recorded answer beats a conflicting
chat statement. Granting and refusing act on the slot pair, not only the named
course. The answers are used for that request only: nothing stores them, and the
log line carries only their count.

Structured-phone log line (counts and ids only, no content, no course codes):
`degree-advisor: round R intent I model M[+M2] ms T explain_ms E engine_ms G answers N slots S remaining C chosen ID finish TERM packs P1/P2|none [pack_error X]`
for plan and email; `degree-advisor: round R intent I model M ms T actions A picks P kept K` for the
other intents.

Penn's own sharing rules (2026-11-26): before planning, the engine fetches
`<base>/programs.json` and `<base>/packs/<CODE>.json` (static JSON built from Penn's public
requirement templates; `_shared/degreePlanner/packData.ts`, base pinned to a ref, 4 s cap, cached per
isolate, never fatal). Only a program code is chosen from the audit's goals; nothing about the student
is sent. Where a pack joins a requirement (`packJoin.ts`), which requirements of one degree may count
the same course comes from Penn's `ShareWith` and overlays instead of the hand-written policy, and the
plan carries one note when the join was by block title rather than exact block id. The engine output
gains `packs` (per degree: program, matched/total slots, exact/title blocks) and `packError`.

## `map-categories`

The problem this solves: Grade Watcher's grading scheme needs to know
which Canvas assignment *groups* feed which of the syllabus's grading
categories ("Problem Sets" is 20% -- but which Canvas group, or groups, is
that?), and a student shouldn't have to build that mapping by hand every
semester when a classmate's client could just as well have solved the same
mapping already.

Request `{ "courseID": string, "groups": [ { "id", "name", "items": [
{ "id", "name", "pointsPossible"?, "submissionTypes"? } ] } ] }` -- Canvas
assignment-*group* names and their items' names, points possible, and
submission types **only**. Never a score, a submission, or anything else
about one student's own work; `pointsPossible` and `submissionTypes` exist
purely to help the model tell a real graded item from a zero-point
placeholder or an attendance tool entry. `map-categories/index.ts`'s
`parseMapCategoriesBody` (`_shared/categoryMap.ts`) rebuilds every
group/item as a new object naming exactly these fields, so any other key a
client's JSON happens to carry (a `score`, a `submitted` flag) is never
read, not merely ignored-but-present -- the same defense-in-depth
`course_documents` having no `submitted` column already gives principle 2.

Limits, enforced by rejecting the whole request with 400 rather than
silently truncating it: at most 40 groups, at most 400 items total across
every group, every group/item name at most 200 characters.

The caller must be enrolled in `courseID` (`is_enrolled`, the same gate
`discover-websites` uses). When the course has no `course_profiles` row
yet, or one whose `profile.gradingWeights` is empty -- no syllabus
extraction has produced grading categories to map onto -- the response is
`{ "mapping": null }` immediately, with no model call and no quota spent.

Response `{ "mapping": null }` (see above) or:

```
{ "mapping": {
    "categories": [ { "name", "canvasGroupIDs": [string], "itemIDs": [string], "expectedCount"? } ],
    "excludedItemIDs": [string],
    "reasons": { "<id>": string },
    "extractedAt": ISO8601,
    "structureHash": string } }
```

`categories[].name` is always one of the course's `gradingWeights[].name`
values verbatim -- a name the model invents is dropped, category and all.
Every id anywhere in the response (`canvasGroupIDs`, `itemIDs`,
`excludedItemIDs`, `reasons` keys) is an id the request actually listed;
an unknown id is dropped silently. An id may appear in at most one
category -- group ids and item ids each have their own "first category to
claim it wins" rule, evaluated in `categories`' own array order.
`expectedCount` survives only as a non-negative integer, omitted
otherwise. `_shared/categoryMap.ts`'s `sanitizeCategoryMapping` is a pure,
independently-tested function enforcing all of this; the app treats the
whole response as a suggestion the student confirms, the same posture it
already takes toward `sync`'s `profiles.gradingWeights`.

**Cache, per course, shared across every enrolled classmate.** A course's
assignment-group *structure* (names, points, submission types) is the same
fact for every student in it, exactly like `course_profiles.profile`
already is -- so the mapping is cached on that same row, not per student.
`structureHash` is the first 16 hex characters of a sha-256 digest over the
request's groups/items sorted by id (order-independent -- the same
discipline `profileSourceHash` and `buildMessages` already hold their own
hashes/prompts to), computed by `_shared/categoryMap.ts`'s `structureHash`.
When a request's own `structureHash` matches `course_profiles.
category_map_hash`, the stored `category_map` is re-validated against the
live request's own valid-id/name sets (the same normalize-jsonb-on-read
discipline `dbRowToCatalogRow`/`profileRowToWire` already apply, per
CLAUDE.md's jsonb trap) and returned with **no model call and no quota
spent** -- otherwise the model is called, the sanitized result is stored
on `course_profiles.category_map`/`category_map_hash`/`category_map_at`
(`20260910120000_category_map.sql`), and quota is spent exactly once for
that call.

Quota: `MAP_DAILY_LIMIT` requests per user per UTC day (default 20),
recorded through the same shared `ask_usage` counters (and the same
`ASK_MONTHLY_GLOBAL_LIMIT`) `ask`/`extract-profile`/`extract-announcement`
already write to -- one pool of per-user daily and global monthly figures
across every model-calling function, not a separate counter per function.
A cache hit, or a `mapping: null` response, never calls
`checkAndConsumeQuota` at all.

## The agent connection (agent-auth, mcp, agent-snapshot)

A student can connect an agent (Claude first) to Smooth as a remote MCP
connector. The agent reads the student's work list and the pooled course
material through `mcp`; it signs in through `agent-auth`, where the student's
phone approves; the phone uploads what the agent may see through
`agent-snapshot`. The standing rule: **the agent gets no submit tool.** Its
only write is `propose_submission`, which makes a draft the student reviews
and submits from the app (see "Drafts" below). The
server never talks to Canvas (principle 1 stands): the work list comes from
the phone, the course material from the tables the phone already fills.

Code: `functions/agent-auth`, `functions/mcp`, `functions/agent-snapshot`,
and `_shared/agent*.ts`. Migration `20261108090000_agent_connection.sql`.
**Live since 2026-11-08 night** (each function at version 1, the migration
applied), behind the connector front `https://smooth-agent.vercel.app`
(`backend/connector-front/`), which is `LHF_AGENT_PUBLIC_BASE`'s host: the
issuer is `https://smooth-agent.vercel.app/functions/v1/agent-auth` and the
MCP URL `.../functions/v1/mcp`. Supabase's gateway serves any HTML an Edge
Function returns as `text/plain` with a sandbox CSP, so `agent-auth`'s pages
also carry `X-Smooth-Content-Type` and `X-Smooth-CSP`, which the front turns
back into the real headers; a direct call to `supabase.co` still gets the
rewrite, by Supabase's choice.
Design: `docs/AGENT_CONNECTION_PLAN_V11_2026-11-07.md`; the reasons behind the
OAuth choices: `docs/AGENT_CONNECTION_RESEARCH_2026-11-08.md` §3 and §7.

### Discovery

`<base>` is `LHF_AGENT_PUBLIC_BASE` when set, else `SUPABASE_URL` +
`/functions/v1` (never the request's `Host`: the value ends up inside
documents clients compare exactly). The issuer is `<base>/agent-auth`; the
MCP URL, which is also the token audience (RFC 8707 `resource`), is
`<base>/mcp`. `_shared/agentMetadata.ts` builds both documents so they cannot
disagree.

`GET <base>/agent-auth/.well-known/oauth-authorization-server` (also
`/.well-known/openid-configuration`; `Cache-Control: public, max-age=300`):

```
{ issuer, authorization_endpoint: "<issuer>/authorize",
  token_endpoint: "<issuer>/token", revocation_endpoint: "<issuer>/revoke",
  registration_endpoint: "<issuer>/register",
  response_types_supported: ["code"], response_modes_supported: ["query"],
  grant_types_supported: ["authorization_code", "refresh_token"],
  code_challenge_methods_supported: ["S256"],
  token_endpoint_auth_methods_supported: ["none"],
  revocation_endpoint_auth_methods_supported: ["none"],
  scopes_supported: ["read", "draft", "offline_access"],
  client_id_metadata_document_supported: true,
  authorization_response_iss_parameter_supported: true,
  service_documentation: <docs/PRIVACY.md on GitHub> }
```

`GET <base>/mcp/oauth-protected-resource` (also
`/mcp/.well-known/oauth-protected-resource`; same cache header):

```
{ resource: "<base>/mcp", authorization_servers: ["<issuer>"],
  scopes_supported: ["read", "draft", "offline_access"],
  bearer_methods_supported: ["header"], resource_name: "Smooth",
  resource_documentation: <docs/PRIVACY.md on GitHub> }
```

A `POST <base>/mcp` without a usable token is `401` with the body
`{ "error": "unauthorized" }` and

```
WWW-Authenticate: Bearer resource_metadata="<base>/mcp/oauth-protected-resource", scope="read draft"
```

When a token was presented and refused, the body is `{ "error":
"invalid_token" }` and the header gains `error="invalid_token"` first and
`error_description="token is not valid for this server"` last. The words are
the same for unknown, expired, wrong-audience and revoked, so a response never
says which. A token without scope `read` is `403 { "error":
"insufficient_scope" }` with `error="insufficient_scope"` in the challenge.
The `resource_metadata` URL is how Claude finds the authorization server (it
ignores the header on a 200), and `scope` is what it asks for.

**Found 2026-11-08, with Claude Code 2.1.314 and MCP Inspector 2.14 against a
tunnel.** SDK-based clients' *health check* accepts the path-appended
`<issuer>/.well-known/openid-configuration` as a fallback, which the function
serves. Claude Code's *sign-in* step does not: it probes only the RFC 9728 and
RFC 8414 root forms, `/.well-known/oauth-protected-resource/functions/v1/mcp`
and `/.well-known/oauth-authorization-server/functions/v1/agent-auth`, and a
root `/register`. An Edge Function on `<ref>.supabase.co` cannot answer at that
host's root, so **production needs a host whose root we control in front of the
two functions.** This is an open item in the plan. `scripts/serve-agent.ts`
shows what that front answers (the two root documents, then the two functions
under `/functions/v1/…`).

### Sign-in (pairing as authorization)

Students have no login, so "authorize" is pairing: the agent's sign-in tab
shows a code and a number, the phone approves, the tab proceeds. `agent-auth`
is deployed `verify_jwt = false` (a browser's unauthenticated GET has to get
through); only `/phone` authenticates, itself, with `requireUser`. Clients are
public (`none`); PKCE `S256` is mandatory; there are no client secrets.

1. **`GET /authorize`** with `client_id`, `redirect_uri`, `response_type=code`,
   `code_challenge` (43 to 128 characters of `[A-Za-z0-9._~-]`),
   `code_challenge_method=S256`, optional `resource` (must equal the MCP URL
   up to a trailing slash), `scope` (space separated; unknown scopes dropped;
   a scope that names only unknown things is `invalid_scope`; absent means
   `read draft offline_access`), optional `state` (at most 512 characters).
   `client_id` is one of two kinds.
   - **CIMD**: an https URL on a public name (no fragment, userinfo, IP
     literal, `localhost` or single-label host). The server fetches it
     (5 s, 64 KB, https only, public addresses only, no host allow-list) and
     requires `client_id` to equal the URL, `redirect_uris` to contain the
     requested URI, `token_endpoint_auth_method` absent or `none`, and
     `grant_types` absent or containing `authorization_code`. `client_name`
     (trimmed, 80 characters) is shown; absent, the host is.
   - **Registered**: `smc_` + 22 base64url characters from `/register`; the
     requested URI must match a stored one.
   A redirect URI matches exactly, except that for `http://localhost`,
   `127.0.0.1` and `[::1]` the port is ignored (RFC 8252 §7.3; Claude Code picks
   its port at run time) while scheme, host, path and query must match.

   On success: `200` HTML (`no-store`, a CSP of `default-src 'none'` plus inline
   style and script and `connect-src 'self'`, `X-Frame-Options: DENY`,
   `Referrer-Policy: no-referrer`) showing the client's name and host, an
   8-letter code in two groups of four from the alphabet
   `BCDFGHJKLMNPQRSTVWXZ` (RFC 8628's consonants: no words, nothing to misread),
   a two-digit match number, an "Open Smooth" button to
   `smooth://link?c=<id>` (`<id>` is 128 random bits, base64url, 22
   characters), and a script that polls `/status` every 2 s (and at once when
   the tab becomes visible again). When the poll reads `approved` the page
   replaces itself with "Connected to Smooth / Returning to <client>…" and a
   tick, waits 1.5 s, then navigates to `status?go=1`; a hidden tab navigates
   at once, because browsers throttle timers there and nobody is watching.
   `denied` and `expired` (or a 4xx from the poll) show "Not connected" and
   "This request expired" with a sentence naming the client (since
   2026-11-10; live since 2026-11-11). The response sets
   the browser nonce: `Set-Cookie: sa_<id>=<nonce>; HttpOnly; Secure;
   SameSite=Lax; Max-Age=600; Path=<agent-auth root>`. A unique code is drawn
   up to 5 times against the live-code index, then `503 code_unavailable`.
   The pending row lives 5 minutes.

   Errors. If `client_id` or `redirect_uri` is unusable, or the client's
   metadata cannot be fetched or does not vouch for the redirect URI, the
   answer is a `400` page and **never a redirect**: that URI is exactly the
   thing that was not verified, and bouncing to it would be an open redirect
   (RFC 9700 §4.1). Every other error (`unsupported_response_type`,
   `invalid_request`, `invalid_scope`, `invalid_target`) is a `302` to the
   redirect URI with `error`, `error_description`, `state` (when sent) and
   `iss`, but only after the metadata has vouched for that URI, so the document
   is fetched for errors too.

2. **The phone** receives the deep link (`smooth://link?c=<id>`) or the typed
   code, and calls `POST /phone` (below): `lookup`, then `approve` with the
   number the student picked from three.

3. **`GET /status?p=<id>`** (the page's poll). Bound to the browser: the
   `sa_<id>` cookie's sha256 must equal the stored nonce hash (constant-time),
   else `403 { "error": "forbidden" }`, the same for an unknown id. Answers
   `200 { "state": "pending" | "approved" | "denied" | "expired" }`
   (`no-store`). With `&go=1` and state `approved`, it mints the one-time
   authorization code (`smt_c_…`, valid 60 seconds, stored as a hash) and
   answers `302` to `redirect_uri` with `code`, `state` and `iss`. `go=1` in any
   other state is `400 { "error": "not_approved" }`; after the pending row's
   5 minutes it is `400 { "error": "expired" }` even if the phone said yes in
   time; a second code for the same authorization is `409 { "error":
   "already_issued" }`. The phone approves, but only the browser that started
   the flow may be handed the code, which is why the code is minted here and not
   at approval.

4. **`POST /token`**, `application/x-www-form-urlencoded`, at most 16 KB. Every
   answer is `Cache-Control: no-store`, `Pragma: no-cache`. Errors are `400
   { "error", "error_description" }`.
   - `grant_type=authorization_code`: `code`, `code_verifier`, `redirect_uri`,
     `client_id` required (else `invalid_request`), `resource` optional. The
     code is **burnt first** (an atomic approved -> consumed), then checked: not
     past its 60 seconds, `client_id` and `redirect_uri` equal to the
     authorization's, `resource` equal when sent, PKCE verifies. **Every failure
     is `invalid_grant`**, so a guess learns nothing and a stolen code that
     fails once is gone. On success a connection row is created for the
     approving student.
   - `grant_type=refresh_token`: `refresh_token` required. Unknown, expired,
     wrong-kind or revoked-connection is `invalid_grant`. `client_id`, when
     sent, must equal the connection's (else `invalid_grant`). `resource` that
     differs is `invalid_target`; `scope` must be a subset of the original
     grant (else `invalid_scope`), and narrows it when sent. **Rotation**: each
     refresh token redeems once and the response carries a new pair. **Reuse
     detection**: presenting a redeemed refresh token again means two parties
     hold it, so the whole connection is revoked and the answer is
     `invalid_grant`.
   - Other grant types: `unsupported_grant_type`. Other content types:
     `invalid_request`.

   ```
   200 { access_token, token_type: "Bearer", expires_in: 3600,
         refresh_token, scope: "read draft offline_access" }
   ```

5. **`POST /revoke`** (RFC 7009), form field `token`. An access token is
   deleted; a refresh token revokes its whole connection. Unknown, malformed
   or missing tokens change nothing. Always `200 {}`, so the caller learns
   nothing about what exists.

6. **`POST /register`** (RFC 7591), JSON, at most 16 KB, for SDK-based clients
   (Claude Code's SDK, MCP Inspector) that do not use a metadata document.
   `redirect_uris`: 1 to 10 strings, each https or loopback http, no fragment
   or userinfo. `token_endpoint_auth_method` absent or `none`; `grant_types`
   within `authorization_code`, `refresh_token`; `response_types` within
   `code`; `client_name` a string (trimmed to 80, default "MCP client"). Anything
   else is `400 { "error": "invalid_client_metadata", "error_description" }`:
   refused, never quietly downgraded. Answers `201`:

   ```
   { client_id: "smc_<22>", client_name, redirect_uris,
     token_endpoint_auth_method: "none",
     grant_types: ["authorization_code", "refresh_token"],
     response_types: ["code"], client_id_issued_at }
   ```

7. **`POST /phone`**, JSON, `Authorization: Bearer <Supabase JWT>` (a linked
   device acts as its owner, as everywhere), minimum-version header optional.
   `{ "action": ... }`; anything else is `400 bad_request`.
   - `lookup { "c": id }` or `{ "code": "BCDF-GHJK" }` (case, spaces and
     dashes ignored; not 8 letters of the alphabet is `404`). Answers
     `{ id, clientName, clientHost, scopes, choices: [n, n, n], expiresAt }`.
     `choices` is the right number and two others, shuffled; the right one is
     not marked. `clientHost` is the client's host name, or "registered client".
   - `approve { "c": id, "picked": number }`. Only for a request this student
     has looked up (the same `claimed_by` binding as `deny`; otherwise the
     same `404`, and nothing is decided, so a stranger's wrong pick cannot
     deny the real student's request). If `picked` is not the page's
     number the authorization is **denied** and the answer is `200 { "approved":
     false, "reason": "match" }`: a relayed code (QRLJacking) reaches a phone
     whose owner is not looking at the page that started it, and that student
     cannot pick the right number. Otherwise the row is bound to the student:
     `200 { "approved": true, "clientName" }`; a row someone else decided in the
     meantime is `409 already_decided`.
   - `deny { "c": id }`: `200 { "denied": bool }`. Only for a request this
     student has looked up (`lookup` records the caller as `claimed_by`, last
     lookup wins); an unknown id, or one nobody or another student looked up,
     is the same `404 not_found`. Last lookup wins, so a stranger who looks
     the code up after the student takes the binding and the student's
     `approve` or `deny` answers `404` until they look it up again, which the
     phone's flow does anyway. The phone already does lookup first, so its
     wire is unchanged.
   - `list`: `{ "connections": [{ id, clientName, clientHost, scopes,
     createdAt, lastUsedAt }] }`, the caller's live connections.
   - `revoke { "id" }`: `200 { "revoked": bool }`, only the caller's own.
   - `revokeAll`: `200 { "revoked": n }`.

   `lookup` and `approve` answer one `404 { "error": "not_found" }` for unknown,
   expired and already-decided ids, so ids cannot be probed.

   **Rate limits** (`agent_rate_check`, Postgres, one hour windows, keys hold a
   sha256 of the address, user id, connection id or code): `/authorize` 60 per
   ip (the student's own browser); `/register` 60 per ip; `/token` per
   subject, because a hosted connector calls it from a few shared egress
   addresses and a per-ip cap would throttle every student at once: 30 an hour
   per connection for `refresh_token` grants (counted only once the token is
   known and live), 5 an hour per authorization code, and a per-ip ceiling of
   1,200 as a DoS backstop only; `/phone` `lookup` 20 and `approve` 10 per
   student.
   The ip is the first `x-forwarded-for` entry, else `cf-connecting-ip`, else
   one shared "unknown". **Measured 2026-11-11**
   (`docs/V11_TEST_BACKEND_2026-11-11.md`): Supabase's gateway replaces
   `x-forwarded-for` with the address that connected to it, so a direct
   caller is counted by its own address (a spoofed header is overwritten),
   but through the connector front every request is counted by Vercel's
   egress address, a handful of addresses shared by every student: 60
   `/authorize` requests an hour from anyone blocked every sign-in. Since
   then (live since 2026-11-11) the front sends the address Vercel saw as
   `x-smooth-client-ip` with `x-smooth-front-secret`, and `agent-auth` uses
   it only when the secret equals `LHF_FRONT_CLIENT_IP_SECRET` (the front's
   `CLIENT_IP_SECRET`); the front never passes either header from a caller.
   Until both secrets are set, behaviour is as before.
   Over the limit: `429 { "error": "slow_down" }` with `Retry-After: 60`
   (RFC 6749 §5.2 has no rate-limit code; `slow_down` is RFC 8628's). The
   window is a fixed hour from its first hit, so a client that waits the 60
   seconds and retries is refused until that hour is over (and each retry
   still counts, harmlessly). A check that throws fails open.

   **Sweeping** (`agent_sweep_expired`): about one `/authorize` in fifty
   deletes pending rows two minutes past expiry (a code minted just before
   expiry lives 60 s longer), tokens a day past expiry, rate rows idle a
   day and registered clients older than 30 days that no connection or pending
   row names. Failure is ignored; the log line carries the count only.

### Tokens

Opaque strings, not JWTs: `smt_a_` (access), `smt_r_` (refresh), `smt_c_`
(authorization code), then 256 random bits as 43 base64url characters. Only
the sha256 (hex) of the whole string is stored, so a database read never yields
a usable credential; a string of another shape is refused before any lookup.

```
access token        1 hour
refresh token       60 days, rotated on every use
pending authorization  5 minutes
authorization code  60 seconds
scopes              read, draft, offline_access
```

`offline_access` is what makes Claude ask for a refresh token. Why opaque: a
student revokes a connection from Profile and expects the agent to stop reading
at once; a self-contained JWT keeps working until it expires unless the
resource server consults a list anyway, at which point the signature bought
nothing, while an opaque token is one row lookup and deleting the row is the
revocation (`_shared/agentTokens.ts`).

### `mcp`

The remote MCP server, `POST <base>/mcp`, deployed `verify_jwt = false`
because it checks its own bearer token. **Stateless** (`legacy: 'stateless'`):
no session is ever created and no `Mcp-Session-Id` minted; `GET` and `DELETE`
are `405 { "error": "method_not_allowed" }` with `Allow: POST`; a path below
`/mcp` other than the metadata is `404`. A request whose `Origin` is present
and not `https://` is `403 forbidden_origin` (a host list was rejected: Claude's
egress is a published range and a list would turn into initialize timeouts).

The SDK's handler verifies nothing, so the bearer is checked here, in this
order, every failure the same `401 invalid_token` described under Discovery:
the header parses and the string has the shape of an access token; its hash is
found; the row is an access token; it is not expired; its `resource` equals the
MCP URL; its connection exists and is not revoked; then the scope `read` (a
`403`, not a `401`). The connection's `last_used_at` is touched and the
principal (student, connection, client name) is passed to the tools. Logs carry
error classes only.

Every tool result is plain text (Claude documents text and image results only).
Long material is paged with a trailing line "page N of more; call again with
page=N+1" rather than a link the model would have to fetch. One result is cut
at `MAX_RESULT_CHARS` = 120,000 characters (claude.ai and Desktop accept about
150,000), ending "[truncated; narrow with course or page]". Execution
failures are results with `isError: true`, never protocol errors. `course` is a
course code such as `PHYS 0151` (case, spaces and dashes ignored) or a Canvas
course id; a course the student is not enrolled in matches nothing rather than
erroring. Pooled reads apply `is_enrolled` by hand (the service role bypasses
RLS): `course_id in (the caller's enrolled ids)`, live documents only
(`gone_at is null`), the window kinds' 120-day age-out, and never `collector`.

| tool | arguments | reads | caps |
|---|---|---|---|
| `list_courses` | none | the snapshot's `courses`; with no snapshot, the caller's enrolled courses from `courses` | |
| `list_work` | `view` (`todo` \| `all` \| `prev`, default `todo`), `course?` | the snapshot's `workList` plus `manual` tasks (shown as kind `other`, source `manual`); with no snapshot, nothing | |
| `get_assignment` | `id` (a work item's id) | the snapshot item; the `assignment` document whose `source_id` is the item's Canvas assignment id (the item's `canvasAssignmentID`, else `/assignments/<n>` in its link, else an id `canvas:<n>`, `...event-assignment-<n>` or ending `:<n>`; never `event-assignment-override-<n>`, which is an override id), in the item's course site (`canvasCourseID`, else the link's, else every enrolled site with the same course code; a code can have two sites, e.g. PHYS 0151 lecture and lab), the attachments its text names, and the facts targeting it | description 12,000 characters; at most 4 attachments, 12,000 characters each. Output: work line, `link:`, `source:`, description, `attachments:` (`- <name> — <url or no link>; in the course material, N chars / not in the course material`), each pooled attachment's text under `--- <name> ---`, `facts:`, and when any attachment is not pooled the line "Files that are not in the course material cannot be read through this connection; the student can open them in Canvas." |
| `search_course_material` | `query`, `course?`, `kind?`, `page?` | `course_documents.text` by PostgREST websearch with the `english` config, newest `updated_at` first; `kind` is one of home, syllabus, assignment, module, page, announcement, ed, website, file | 10 per page, 600-character excerpt starting a third before the first hit |
| `get_facts` | `course?`, `since?` (Unix seconds) | `course_facts` of enrolled courses, by `seq`; `since` compares `posted_at`, and a fact with none is always included; facts of a gone or since-edited document are dropped, as in the manifest | 200 facts |
| `get_announcements` | `course?`, `days` (1 to 365, default 14), `page?` | `announcement` documents, newest `posted_at` first | 10 per page, 8,000 characters a post |
| `get_ed_posts` | `course?`, `page?` | `ed` documents, newest first | 10 per page, 8,000 characters a post |
| `propose_submission` | `assignment_id`, `kind` (`text` \| `url` \| `file`), `body?`, `url?`, `file_base64?`, `file_name?`, `mime_type?`, `note?` | writes a draft (see Drafts below) | body 100,000 characters; note 2,000; file name 200 with no path separator, no control character and not only dots or spaces; `mime_type` `type/subtype` in RFC 6838 token characters, at most 127 (both since 2026-11-11, live the same day); file 1,572,864 bytes (1.5 MB) decoded, judged from the base64 length without decoding, but the tool description tells the model `file_base64` is for files under about 24 KB (claude.ai will not emit a 144,000-character argument) and that larger files go through the upload tools; url https only; the SDK's own 4 MiB body limit applies on top |
| `draft_status` | `id` | a draft's state | |
| `begin_file_upload` | `assignment_id`, `file_name`, `mime_type`, `total_bytes`, `sha256` | `{ upload_id, chunk_bytes: 16384, chunks, upload_url, upload_method: "PUT", upload_headers }` as a JSON first line, then the "fastest: PUT ..." guidance | scope `draft`; same name and `mime_type` rules and unknown-assignment refusal as `propose_submission`; `total_bytes` 1 to 1,572,864; `sha256` 64 hex |
| `append_file_chunk` | `upload_id`, `index`, `data_base64`, `sha256` | `{ received, missing: [...] }` | scope `draft`; a chunk is exactly 16384 bytes except the last; a wrong checksum is "chunk <i> checksum mismatch; resend it"; an index outside `0..chunks-1` is refused; re-sending an index replaces it |
| `finish_file_upload` | `upload_id`, `note?` | `draft <id> proposed (<n> bytes decoded in <ms> ms)`, as `propose_submission` | scope `draft`; see Chunked uploads below |

**Drafts** (`_shared/agentDrafts.ts`). `propose_submission` needs scope
`draft` ("this connection cannot propose drafts"), checks its arguments, and
checks that the assignment exists. It then refuses when the student already
has 20 open drafts (status `proposed` or `seen`: "too many open drafts; the
student must review them in Smooth first"). The cap is a count then an
insert, so simultaneous proposals overshoot it: 70 at once against an empty
list made 25 open drafts on 2026-11-11 (`docs/V11_TEST_BACKEND_2026-11-11.md`),
not "one". Through the API alone the phone's 50-draft listing cap is
therefore out of reach. A `file` draft
is decoded from base64 and uploaded with the service role to the private
Storage bucket `agent-drafts` at `<user id>/<draft id>/<sanitized file name>`
(`upsert: false`; the original name is kept in `file_name`); then one
`agent_drafts` row is inserted with status `proposed`, `client_name`,
`connection_id`, the fields, `file_path` and `file_bytes`. If the insert fails
the object is removed (best effort) and the error surfaces. Draft ids are
`smd_` + 22 base64url characters. `draft_status` answers the row's status for
that student, "no such draft" otherwise.

**Chunked uploads** (`_shared/agentUploads.ts`). `begin_file_upload` ->
(`append_file_chunk` x N, or one PUT) -> `finish_file_upload`. All three need
scope `draft` and are annotated like `propose_submission` (not read-only; the
`destructiveHint` follows the same knob). Caps: 1,572,864 bytes, at most 100
chunks (the byte cap is 96), one open upload per connection (a new `begin`
deletes the unfinished one, its chunks and its staged object). **Expiry
(changed 2026-11-12; live since 2026-11-16 as `mcp` v16):** an upload expires 30 minutes after its
last accepted chunk (after `begin` when none has come), and never more than
2 hours after `begin`; each accepted chunk moves `expires_at` forward, and a
later call on an expired upload says "upload expired with N of M chunks
received". Before, it was a fixed 30 minutes from `begin`. Why: a sandboxed
client that cannot reach the signed URL types every chunk's base64 itself, and
a 74 KB file took a Claude cloud session longer than 30 minutes; it got
`missing: []` and was then told "expired" at finish, a finished upload thrown
away. A longer fixed window was the wrong fix (it still discards a slow
finished upload and keeps garbage longer). A document the model wrote should
go as a text draft and be rendered to PDF on the phone, which the tool texts
now say. No migration: `agent_sweep_expired` deletes at `expires_at <= now()`,
which stays right because the column is what moves. Staging
is the table `agent_uploads` (`id` `smu_` + 22 base64url characters, `user_id`,
`connection_id`, `assignment_id`, `file_name`, `mime_type`, `total_bytes`,
`sha256`, `chunk_bytes`, `chunks`, `created_at`, `expires_at`) and
`agent_upload_chunks` (`upload_id` cascade, `index`, `data` bytea, `sha256`,
primary key `(upload_id, index)`), created by
`20261110090000_agent_uploads.sql`, service role only. PostgREST carries
bytea as `\x` + hex. `agent_sweep_expired` deletes expired uploads (chunks
cascade) but cannot reach Storage, so an expired upload's staged object stays
until the sweep below; opt-out (`agent-snapshot` `delete`) and `deleteUserData` delete the
student's uploads and every staged object under `<user id>/uploads/`.

**Stray staged objects** (found 2026-11-11, fixed, live the same day): the signed
upload URL lives about two hours and cannot be revoked, while the upload ends
at finish, at a replacing begin, or after 30 minutes. A PUT after that answers
200 and stores the file again under an upload id no row names; production
kept such an object through both the opt-out and `delete-account`. Every
`begin_file_upload` and `finish_file_upload` now removes the student's staged
objects whose upload row is gone (listing first, then reading rows, so a live
upload is never taken), and the opt-out removes all of them. A stray made
after the student's last upload waits for the next upload, the opt-out or
account deletion; there is no global job.

Path A, chunks: `append_file_chunk` decodes `data_base64`, hashes the decoded
bytes and refuses a mismatch with `sha256`; the store then checks the upload
exists and is live, the index range and the chunk's length; it answers how many
chunks are held and which indexes are missing.

Path B, direct (clients with a shell or HTTP tool): `begin` also returns
`upload_url`, a Supabase Storage signed upload URL into the private
`agent-drafts` bucket at `<user id>/uploads/<upload id>/<sanitized file name>`
(`createSignedUploadUrl`; Supabase fixes its validity, currently 2 hours, so
the 30-minute upload expiry is what bounds it), `upload_method: "PUT"` and
`upload_headers` (`content-type` the file's mime type, `x-upsert: false`; the
token is in the URL's query). The text result then says: "fastest: PUT the raw
bytes to <url> (e.g. `curl -X PUT --upload-file <path> -H 'Content-Type:
<mime>' '<url>'`), then call finish_file_upload; otherwise send chunks with
append_file_chunk". If no URL could be made the text says to send chunks.

`finish_file_upload`: if the staged object exists it is downloaded
server-side and its size and sha256 are checked against `begin`; a mismatch is
refused naming it ("uploaded object is N bytes but begin_file_upload said M" or
"... does not match the sha256 ..."), and the object is deleted so the URL can
be used again. Otherwise the chunks are assembled in order: missing chunks are
refused by index, a total that is not `total_bytes` is refused, and a
whole-file sha256 mismatch is refused; chunks are kept for a resend. The bytes
then become the draft exactly as `propose_submission(kind: "file")` makes it
(same row, same object path under `<user id>/<draft id>/`, same 20-open cap
checked first, same result), and the staging (row, chunks, staged object) is
deleted. Any refusal or failure, including the cap, keeps the staging. No
logging of names, bytes or URLs. Retention is that of drafts, so
`docs/PRIVACY.md` is unchanged.

Annotations: every read tool carries `readOnlyHint: true`, `destructiveHint:
false` and `openWorldHint: false`, all explicit (since 2026-11-10, live since 2026-11-11;
OpenAI's app submission guidelines require all three on every tool, see
`docs/CONNECTOR_LISTING_CHECKLIST_2026-11-10.md`).
`propose_submission` carries `readOnlyHint: false`, `idempotentHint: false`,
`openWorldHint: false`, and `destructiveHint` set by `LHF_MCP_PROPOSE_HINT`:
`none` omits it, `true` sets it, anything else (the default) sets `false`. It
is a knob because what Claude shows for each setting is a Phase 0
measurement, not a known fact.

**`list_work` views** (`workView` in `_shared/agentSnapshot.ts`; the
dashboard's three lists, flattened):
- `todo`: not done, with a due date that is overdue or within the next 48
  hours (inclusive). Undated items are not in it. Most overdue first, then
  soonest.
- `all`: not done, due now or later, or undated. Soonest first, undated last.
- `prev`: done, and either undated or due within the last 150 days
  (`TERM_DAYS`, standing in for the dashboard's term start, which the snapshot
  does not carry). **The snapshot carries no completion time**, so `prev` is
  newest *due date* first, not newest completion first as on the dashboard.

`course` narrows first. The dashboard's cancelled-fact rule is not applied:
facts are served separately by `get_facts`.

### `agent-snapshot`

The phone's side, called with the student's own Supabase JWT (`verify_jwt =
true`; a linked device acts as its owner). POST only, `{ "action": ... }`.
Logs counts and outcome codes, never ids, titles or bodies. Table
`agent_snapshots`: one row per opted-in student, replaced whole on every `put`.

- `put { "snapshot": { courses, workList, manual? } }` answers `{ "writtenAt",
  "items" }` (`items` = work plus manual entries).
- `status` answers `{ "hasSnapshot": bool, "writtenAt": string | null, "items":
  n }`.
- `drafts` answers `{ "drafts": [...] }`: the caller's drafts with status
  `proposed` or `seen`, newest first, at most 50, each with `id`,
  `assignment_id`, `kind`, `body`, `url`, `file_name`, `mime_type`,
  `file_bytes`, `note`, `client_name`, `status`, `created_at`, optionally
  `format` (`markdown` | `text`; the phone detects markdown when absent) and, for a
  `file` draft, `file_url`: a Storage signed URL good for 120 seconds.
- `draft { "id", "status": "seen" | "declined" | "submitted" | "failed",
  "canvas_submission_id"?, "attempt"?, "error_class"? }` moves the caller's
  own draft and answers `{ "id", "status" }`. Allowed: proposed to seen;
  proposed or seen to declined, submitted or failed. Nothing leaves a
  terminal state, and the check is part of the UPDATE (`status in (...)`), so
  two phones cannot both win: otherwise `409 conflict`. Another student's
  draft, or an unknown id, is `404 not_found`. `submitted` requires
  `canvas_submission_id` (at most 64 characters); `failed` requires
  `error_class` (at most 64 characters); `attempt` is an integer 0 to 1000;
  otherwise `400 bad_request`. At declined, submitted or failed the file's
  object is deleted from Storage (best effort) and `file_path` cleared.
  A signed URL already handed out keeps serving the file until it expires,
  even after the object is gone (measured 2026-11-10: a URL fetched 20 s
  after the object left `storage.objects` answered 200, and 400 at 135 s).
  So "deleted" means "unreachable within 120 seconds", not at once.
  `backend/scripts/agent-e2e.mjs` walks all of this against production with
  a throwaway user (propose a text and a 20 KB file draft, list, download
  and compare bytes, seen, declined, `400` without `canvas_submission_id`,
  submitted, `409` on a second move, then the opt-out's `delete`).
- `delete` removes the snapshot **and revokes every agent connection** of the
  student, answering `{ "deleted": true, "revoked": n }`. It also deletes the
  student's drafts and their Storage objects. A student with no
  snapshot has nothing for an agent to read, so opting out leaves no live
  connection behind.

The snapshot, rebuilt field by field (unknown keys are dropped):

```
courses  ≤ 60   { courseID (digits, ≤ 40), code (1-40), name (1-200) }
workList ≤ 2000 { id (1-200), course (1-40), title (1-300),
                  kind: "assignment" | "quiz" | "discussion" | "event" | "other",
                  dueAt: ISO 8601 with offset | null, done: bool,
                  noSubmission: bool, url: Canvas link | null, source (1-40),
                  canvasAssignmentID?: 1-20 digits | null,   -- optional; old phones send none
                  canvasCourseID?: 1-20 digits | null }      -- anything else refuses the snapshot
manual   ≤ 500  { id (1-200), course (0-40), title (1-300),
                  dueAt: ISO 8601 | null, repeatsWeekly: bool }   -- optional array
```

That is everything an agent can learn about the student's own state. There is
no grade, score, points, name, email or submission content. **Forbidden
fields:** a key named `score`, `grade`, `points`, `firstName` or `email`
(compared lower-cased) anywhere, or `name` on a work or manual item (a course
has a `name` by design), refuses the whole snapshot with `400 bad_request` and
reason `forbidden_field` rather than trimming it: the phone does not send them,
so one arriving is a bug or an attack. Other violations are `400` with the
failing path in the message.

**Canvas URL rule.** `url` must be https, at most 2000 characters, without
userinfo, on a host ending `.instructure.com` or starting `canvas.`, or with
`/courses/` in its path. A `/feeds/calendars/` path, or a `user_` segment
followed by 8 or more token characters, is refused whatever the host: a Canvas
calendar feed URL is a bearer credential, and whoever holds one reads the
student's calendar with no login.

Size: a body over 1 MB (`MAX_SNAPSHOT_BYTES` = 1,048,576) is `413
payload_too_large`, judged by `Content-Length` and again on what was read, since
a chunked body declares none.

### Tables

All six are service role only: RLS on, no policy for `anon` or `authenticated`,
all privileges revoked from them and granted to `service_role`. Nothing but
these three functions reads or writes them. Of the six, **`agent_snapshots` is
the one that holds a student's own data**; deleted on opt-out (`agent-snapshot`
`delete`), on Canvas disconnect, and on account deletion (`deleteUserData`; the
row also cascades from `auth.users`).

- `agent_pending_auth`: an authorization a browser started and a phone has not
  finished. Holds the typed code (unique among live rows), the match number and
  choices, the nonce hash, the request's parameters, the code hash.
- `agent_clients`: `smc_` clients from `/register`.
- `agent_connections`: one per connected agent; revoking sets `revoked_at` and
  deletes its tokens, and the row stays so Profile can show what was connected.
- `agent_tokens`: access and refresh tokens as hashes, with `rotated_from` and
  `used_at` for rotation; they die with their connection.
- `agent_snapshots`: as above.
- `agent_drafts`: the drafts of "Drafts" above and `agent-snapshot`'s `drafts`
  and `draft` actions; columns `client_name`, `seen_at` and `decided_at` were
  added by `20261109100000_agent_drafts.sql`, which also creates the private
  bucket `agent-drafts` (1,572,864-byte limit, no policy for `anon` or
  `authenticated`: only the service role reads or writes it). Survives a
  revoked connection (`connection_id` set null), because the student may
  still want it. Deleted on opt-out, Canvas disconnect and account deletion
  (`deleteUserData` removes the `agent-drafts/<user id>/` objects first, best
  effort, never failing the deletion). A file's object is deleted from
  Storage the moment the student decides; the row stays, so `draft_status`
  still answers. **Not live for account deletion as of 2026-11-11**:
  production `delete-account` was v13 of 2026-10-22, older than the agent
  connection, so its `deleteUserData` has no agent half; the rows still go
  (every agent table cascades from `auth.users`) but every open draft's file
  and staged upload stayed in Storage (measured with a throwaway user,
  `docs/V11_TEST_BACKEND_2026-11-11.md`). Redeploying `delete-account`
  (`deploy-agent.mjs` now includes it) makes this paragraph true.

## Course reviews (`course-reviews`)

Penn Course Review's course-level numbers, read by a student's own phone
(signed in to Penn Course Review with their PennKey) and pooled so every Penn
install shares one copy (`docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md`). Phone
function: `verify_jwt = true`, `requireUser`, and `x-smooth-version` required
(426 otherwise). POST only, plus OPTIONS. Body limit 256 KB.

**`{ "action": "get", "codes": ["CIS-1200", ...] }`** (at most 150 codes;
codes are normalized, so "CIS 1200" and "cis1200" work, and an invalid code is
ignored). Answers `{ "reviews": [...], "wanted": [...] }`. `reviews` holds
every stored row whose `code` or `aliases` matches a requested code, in
camelCase: `code`, `aliases`, `missing`, `name`, `latestSemester`,
`numSemesters`, `numSections`, `numSectionsRecent`, `average`, `recent`,
`registration`, `plots`, `fetchedAt`. `wanted` is the requested codes with no
row, or a row (a tombstone included) fetched more than 45 days ago, in request
order, at most 15; it is what the phone should fetch from Penn Course Review
next.

**`{ "action": "put", "reviews": [...] }`** (at most 15). Each item is
`{ code, requested, name?, aliases?, latestSemester?, numSemesters?,
numSections?, numSectionsRecent?, average?, recent?, registration?, plots?,
missing? }`. `code` is the canonical code from Penn Course Review's answer;
`requested` (the code the phone asked for) and `aliases` are stored as aliases.
Answers `{ "stored": n, "rejected": [{ "code", "reason" }] }`; reasons are
`not_an_object`, `bad_code` and `has_data`. A row is upserted by canonical
code: aliases are merged, `uploads` goes up by one and `fetched_at` is now.
`missing: true` stores a tombstone (no ratings), so nobody asks for that code
again for 45 days; a tombstone never replaces a row that has data (`has_data`).

**Limits.** 300 reviews per user per UTC day (`course_review_uploads`, a count
and a day, never a course); past it the answer is 429 `rate_limited`. 400 for a
body that is not a JSON object, an unknown action, a non-array `codes` or
`reviews`, or more than 150 / 15 items.

**What is stored.** Only allowlisted keys, whatever the phone sends. `average`
and `recent`: `courseQuality`, `instructorQuality`, `difficulty`,
`workRequired`, `amountLearned`, each finite 0..4. `registration`:
`finalEnrollment` 0..2000, `percentOpen` 0..1, `numOpenings` 0..1000,
`filledInAdvReg` 0..1, `semesterCount` 0..200. `plots`: `percentOpen` and
`demand`, arrays of at most 120 finite `[x, y]` pairs. `name` is cut at 200
characters; `latestSemester` must look like `2025C`. Anything else is dropped,
an `instructors` key above all: no instructor name, id or per-instructor
score, no comment, no description. **`course_reviews` has no user id column**;
the table is service-role only (RLS on, no policy). The function logs counts
only.

## The Sweeper wake (`sweeper-wake`)

A phone cannot be relied on to wake itself a few minutes before a Sweeper
alarm, so it uploads the minutes at which it would like a silent nudge, and a
job on the server sends that nudge through Apple's push service. The nudge
carries nothing. On waking, the phone looks at Canvas itself and cancels an
alarm for work already handed in; the server never learns which work, which
class, or whether anything was handed in.

One function, two callers. `verify_jwt = false` (`config.toml`,
`deploy-function.mjs` `PUBLIC_SLUGS`): pg_cron's POST carries no student JWT,
so the gateway check is off and the student's routes verify the bearer in
code through `requireUser`, the way `agent-auth` and `mcp` do. POST only.
Logs counts and outcome codes only: never a token, a user id or a moment.

### Student routes: `POST /`

Called by the phone with the student's own Supabase JWT and
`X-Smooth-Version`. **The version header is required** (a new function has no
old callers): a missing header is `426 update_required`, as is a version
below the update floor. Bodies are JSON, at most 16 KB, `{ "action": ... }`.

- `put { "action": "put", "token", "environment", "moments", "plan"? }`
  upserts the row for `token` for the caller. A token that moves to another
  anonymous account (a reinstall can do that) follows the new owner. Answers
  `{ "stored": n, "nextMoment": iso | null }`, `n` being the moments kept
  after past ones were dropped; `nextMoment` is the earliest, `null` when
  none. With `LHF_SWEEPER_WAKE_DISABLED=1` it validates, writes nothing and
  answers `{ "stored": 0, "disabled": true }`.
- `delete { "action": "delete" }` deletes every row of the caller and answers
  `{ "deleted": n }`. Idempotent: a second call answers 0. The body is
  `{ "action": "delete" }` and nothing else: an extra key is `400
  forbidden_field`, as for `put`.
- Any other `action`, a body that is not JSON, or a body over 16 KB is `400
  bad_request` (`413 payload_too_large` over 16 KB). No bearer is 401.

### Validation of `put`

Every refusal is `400 { "error": "bad_request", "message": <reason> }` and
writes nothing.

| Field | Rule | Reason on refusal |
|---|---|---|
| (keys) | only `action`, `token`, `environment`, `moments`, `plan`; anything else is refused, never trimmed, so a client bug shows as a counted 400 | `forbidden_field` |
| `token` | the APNs device token, 64 to 200 hex characters (upper case accepted, stored lower case) | `invalid_token` |
| `environment` | `"production"` or `"development"`: which APNs host the token belongs to | `invalid_environment` |
| `moments` | an array of full ISO 8601 instants (`YYYY-MM-DDTHH:MM[:SS[.fff]]` and `Z` or an offset; a date alone, a time without a zone or free text is refused before parsing), at most 24 | `invalid_moments`, `invalid_moment`, `too_many_moments` |
| each moment | truncated to the minute; one at or before now is **dropped silently**; one more than 48 hours ahead **refuses the request**; duplicates collapse | `moment_beyond_horizon` |
| `plan` | 16 hex characters, or absent; a hash of the moments the phone can compare | `invalid_plan` |

### `POST /tick` (pg_cron only)

Requires the header `x-sweeper-tick-secret` equal to the function secret
`LHF_SWEEPER_TICK_SECRET` (compared in constant time); a wrong, missing or
unconfigured secret is `403 forbidden`, counted in a log line. A dedicated
secret, not the service-role key: any role that can log in to the database can
read a Vault value while the request waits, and a secret that can only trigger
a tick is the smaller blast radius. With `LHF_SWEEPER_WAKE_DISABLED=1` the
tick answers `200 { "disabled": true }` and does nothing.

Otherwise: claim, answer, send.

1. Claim the rows due in the minute just before and in this minute (the
   earlier first, so a late tick is forgiven), at most 2,000 each, through
   `claim_sweeper_wakes` (below). A token claimed in both is sent to once.
2. Answer `202 { "claimed": n }`.
3. Send one push per claimed row inside `EdgeRuntime.waitUntil`, with a
   concurrency of 32, so the answer stays inside `pg_net`'s timeout and the
   function's CPU cap (the sends are I/O).
4. Act on each Apple answer (below), then drop moments more than 5 minutes
   old from the claimed rows (`prune_sweeper_moments`, in place).
   Before the sends the tick also deletes rows whose `updated_at` is more
   than 30 days old (a phone that is alive re-uploads at least every ten
   minutes while open, so that is a dead install).
5. Log one line: `sweeper-wake tick <iso minute>: claimed n, sent s, status
   {"200":a,"400":b,...}, unreachable u, deleted d, aged a, store errors e,
   took t ms`. `sent` counts requests Apple answered; a send that never
   reached Apple is `unreachable`; `aged` is the 30-day deletions; a store
   call that failed (a bump, a delete, a reset, a prune) is counted in
   `store errors` and its error class named once, never its message, and
   the tick carries on.

### The clock

`pg_cron` job `sweeper-wake-tick`, every minute, posting through `pg_net`
(`timeout_milliseconds := 5000`) to the URL in Vault secret
`sweeper_wake_tick_url` with the header from Vault secret
`sweeper_wake_tick_secret`; the second is the same value as the function
secret `LHF_SWEEPER_TICK_SECRET`. Both Vault secrets are created by hand once
and never appear in a migration. Run history is `cron.job_run_details`, the
first place to look when a tick seems to have missed. The migration enables
both extensions inside blocks that tolerate their absence (so the check in
`backend/scripts/sql-check.sh`, on a bare `postgres:16`, still passes) and
schedules the job only when both exist; `cron.schedule` replaces a job of the
same name, so re-running is safe.

### Table: `sweeper_wakes`

Service role only: RLS on, no policy for `anon` or `authenticated`, all
privileges revoked from them and granted to `service_role`. One row per
device token.

| Column | |
|---|---|
| `device_token text` primary key | the APNs token, hex |
| `user_id uuid` | `references auth.users on delete cascade`; indexed |
| `environment text` | `production` or `development` (check constraint) |
| `moments timestamptz[]` | at most 24, minute grain, at most 48 hours ahead (enforced by the function) |
| `plan_hash text` | the phone's 16 hex characters |
| `updated_at timestamptz` | |
| `last_sent_for timestamptz` | the newest minute a push was claimed for |
| `failures smallint` | failed sends in a row; a 200 for the row or an upload resets it |

**No column may hold a course, assignment, title, URL, grade, completion or
submission state; the moments are the only per-student fact, and they are
never logged.** `test/sweeper_wake.test.sql` pins the column list, so a later
migration cannot add one quietly. Deleted on `delete`, on Canvas disconnect,
on account deletion (`deleteUserData` removes it first; the row also
cascades from `auth.users`), when the tick finds the token dead, and after 30 days without an upload.

### The claim, and idempotency

`claim_sweeper_wakes(at_minute timestamptz, max_rows int)`, `security
definer`, executable by the service role only, is one statement:

```sql
update sweeper_wakes set last_sent_for = at_minute
 where device_token in (select device_token from sweeper_wakes
                         where at_minute = any (moments)
                           and (last_sent_for is null or last_sent_for < at_minute)
                         order by device_token limit max_rows for update skip locked)
   and (last_sent_for is null or last_sent_for < at_minute)
returning device_token, environment, user_id;
```

So a row is handed out once per minute however many ticks overlap: the
second tick waits on the row lock and then re-checks `last_sent_for`, which
the first has moved. (The test is `<`, not "is distinct from": a late claim
for an older minute can never re-claim a row already claimed for a newer
one.) A tick that dies half way leaves its unsent rows claimed and lost for
that minute, which is the right trade: a nudge two minutes late is no nudge,
and the next moment is its own claim.

### The APNs request

One request per claimed row, HTTP/2 over TLS, exactly:

```
POST https://api.push.apple.com/3/device/<token>          (environment production)
POST https://api.sandbox.push.apple.com/3/device/<token>  (environment development)
authorization:   bearer <ES256 JWT>
apns-push-type:  alert
apns-priority:   10
apns-topic:      com.lhf.lowhangingfruit
apns-expiration: <unix seconds, now + 120>
content-type:    application/json

{"aps":{"alert":{"title":"smooth","body":"checking your next deadline"},"mutable-content":1,"content-available":1,"interruption-level":"passive","thread-id":"sweeper"},"lhf":"sweep"}
```

The JWT is the provider token: header `{"alg":"ES256","kid":<key id>}`, claims
`{"iss":<team id>,"iat":<start of the current 20-minute window, unix seconds>}`
(so isolates that mint in the same window agree on `iat` and Apple sees no
token "update", even when a cold isolate serves every minute's tick), signed with the team's `.p8` key
through `crypto.subtle` (no library). Minted once per isolate per key and
reused until its `iat` is 50 minutes old (Apple: no more than one new token per 20 minutes, none
older than 60). Two keys, because Apple scopes a team key to one environment.
Whether the Edge runtime's `fetch` reaches Apple over HTTP/2 is settled by
`backend/scripts/sweeper-wake-e2e.mjs`: a fake token answered `400
BadDeviceToken` proves it, a status of 0 (a connection-level failure) says it
does not, and the send then moves to the connector front.

### The tick's other writes

`prune_sweeper_moments(tokens text[], before timestamptz)` and
`bump_sweeper_failure(token text) returns smallint` are `security definer`
SQL functions, service role only, each one statement acting on the row as it
is now: a prune that read the moments and wrote them back could overwrite,
with a stale list, one the phone uploaded in between.

### Apple's answers

| Status, reason | Outcome | What the tick does |
|---|---|---|
| 200 | `ok` | accepted, not delivered |
| 400 `BadDeviceToken`, `DeviceTokenNotForTopic` | `badToken` | `failures + 1`; at 3 the row is deleted |
| 200 | `ok` | also sets the row's `failures` back to 0 (one `UPDATE`) |
| 403 `ExpiredProviderToken`, `InvalidProviderToken` | `remint` | forget the cached JWT (once per environment per tick), mint a new one, retry that send once; a second 403 fails the whole tick loudly and deletes nothing |
| 400 `BadTopic`, `TopicDisallowed`, `MissingTopic`, `BadCertificate`, `BadCertificateEnvironment`; 403 `Forbidden`, `MissingProviderToken` | `config` | our setup is wrong for every row: fail the whole tick loudly and count nothing against any row |
| 410 (`Unregistered`; the body's timestamp is milliseconds since the epoch) | `unregistered` | delete the row now |
| 429 `TooManyRequests` | `tooMany` | leave the row alone this tick |
| 429 `TooManyProviderTokenUpdates` | `providerTokenAbuse` | our remint logic is wrong: fail the tick loudly |
| 5xx | `serverError` | `failures + 1`, no retry inside the tick (the moment would be over); at 3 the row is deleted |
| anything else, including an unknown reason | `failed` | as `badToken` |

A send that never reached Apple (status 0, or a missing function secret) is
not the row's fault: it is counted in the log line (`unreachable`, or
`"error"` in the status map) and the row is neither failed nor deleted. A deleted row is recreated by the phone's
next upload.

### Kill switch and secrets

`LHF_SWEEPER_WAKE_DISABLED=1`: `/tick` is a no-op that answers 200, and `put`
answers `{ "stored": 0, "disabled": true }` without writing, so nothing
accumulates and an older build keeps working. It touches no alarm.

Function secrets (names only; no value is ever in the repository):
`LHF_APNS_KEY_P8_PRODUCTION`, `LHF_APNS_KEY_ID_PRODUCTION`,
`LHF_APNS_KEY_P8_SANDBOX`, `LHF_APNS_KEY_ID_SANDBOX`, `LHF_APNS_TEAM_ID`,
`LHF_APNS_TOPIC` (default `com.lhf.lowhangingfruit`),
`LHF_SWEEPER_TICK_SECRET`, `LHF_SWEEPER_WAKE_DISABLED`. A missing one is an
error naming the variable, never a value. Deploy with
`backend/scripts/deploy-sweeper.mjs` (secrets check, the migration, then
`sweeper-wake` and `delete-account`, then the Vault check).

## Friends (`penn-verify`, `friends`)

A Penn-installs-only feature, turned on by the student in setup (the phone sends `settings {"visible": true}` when the student taps done, with the switch shown on that screen; the server default stays off until then): a student proves a Penn email
address, adds a name and a phone number, and sees classmates who are also
their contacts, with the classes they share. Two functions: `penn-verify`
(the email code and the student's own profile) and `friends` (matching, the
list, classes in common, boops, blocks, reports). **Built 2026-12-19, not
deployed.** Design, privacy argument and threat model:
`docs/FRIENDS_BACKEND.md`; this section is the wire contract only.

### Common rules

- POST only (plus OPTIONS, 204). Body is a JSON object with `"action"`.
  Both functions are `verify_jwt = true` and call `requireUser`, so the
  bearer is the student's own anonymous Supabase JWT. A linked Chrome
  extension (`deviceOwnerLinked`) is refused with `403 forbidden`.
- **`X-Smooth-Version` is required** (a new function has no old callers):
  missing, or below the update floor, is `426 update_required`. `leave` is
  exempt (see below). The version check runs before the bearer is read.
- Body caps: `penn-verify` 16 KB, `friends` 256 KB (`413 payload_too_large`).
  A body that is not a JSON object is `400 bad_request`; so is an unknown
  action. Errors are `{ "error": { "code", "message" } }` as elsewhere.
- Kill switch `LHF_FRIENDS_DISABLED=1`: every action answers `503 disabled`
  except `leave` in both functions and `status` in `penn-verify`.
- A missing or short (under 32 characters) `LHF_FRIENDS_PEPPER` is `500
  server_misconfigured` for every action except `leave`.
- Logging: one line per request, the action name and counts only
  (`friends: match hashes=812 matched=3`). Never an address, code, hash,
  user id, name or emoji.
- **Words used below.** *Active*: the profile exists, has a first name, holds
  its phone number (a contested number does not count), is `visible` and is
  not suspended. *Candidate* (for A): user U where A uploaded U's number and
  U uploaded A's, both active, nobody blocked anybody, and A has neither
  confirmed nor rejected U. *Friend*: both directed rows are confirmed, both
  active, no block. A caller who is not active gets the empty shape of the
  action, never an error that reveals state (exceptions are noted).
  A user's hidden class codes remove that user from results for that code,
  current and past; the caller's own hidden codes do not stop the caller
  seeing friends.

### What the phone computes

- Phone number: normalise to E.164, then `SHA-256(E.164)`, lowercase hex, 64
  characters. The server sees only that hash and keys it again with
  `HMAC-SHA256(pepper, "phone:" + hash)`. The raw number never leaves the
  phone.
- Course code normal form: `^[A-Z]{2,5} \d{3,4}[A-Z]?$`, so `cis2400`,
  `CIS-2400` and `CIS 2400` are `CIS 2400`. The server normalises what it is
  given and drops a Canvas site whose code does not normalise (a club, a
  program site) from every result.
- Term: free text, trimmed, lowercased, 1 to 24 characters (`fall 2025`).
- **The name check is the phone's job.** A candidate comes back with a first
  and last name only. The phone compares it with the name on the contact
  card for that number (the first name at least), then sends `confirm` or
  `reject`. The server compares no names.
- The phone runs `match` every time the friends screen opens, which also
  retries a parked number claim (see `profile`).

### `penn-verify`

**`{ "action": "send", "email": "maya1@upenn.edu" }`**: mails a six-digit
code. Success is always `200 {"sent": true}` for a well-formed Penn address,
whether or not another account already owns it, so the answer says nothing
about who uses Smooth. The address is lowercased and trimmed; allowed hosts
are `upenn.edu` and the `seas.`, `sas.`, `wharton.`, `nursing.` and `design.`
subdomains (not `alumni.`); the local part matches
`^[a-z0-9][a-z0-9._-]{0,63}$`. Errors: `400 bad_request` (malformed or not
Penn), `429 rate_limited` (5 sends an hour per account), `502 email_failed`
(the provider refused; the stored code is deleted). More than 3 sends an
hour to one address is **silent**: the same 200, nothing sent. A new send
replaces any pending code of the caller.

**`{ "action": "check", "email": "maya1@upenn.edu", "code": "123456" }`**:
`200 {"verified": true}`. Every failure other than rate limiting is the same
`400 invalid_code` ("that code didn't work"): no pending code, a different
address, a wrong or expired code, a malformed field, more than five tries
(each try is counted before the code is compared, so parallel requests
cannot share one; the fifth wrong try deletes the code), or more than 10
checks an hour for the same mailbox across all accounts (the same 400, never
a 429). `429 rate_limited` after 20 checks an hour per account. On success
the code is deleted; if another profile holds the mailbox (a reinstall made
a new anonymous account; `x@upenn.edu` and `x@seas.upenn.edu` are one
mailbox) that old profile is deleted first, with every friends row about
it; if the caller already has a profile under a different mailbox it is
deleted too; then the profile is created. A suspension and every block on
either side of a deleted profile are remembered under keyed hashes of the
mailbox and come back with the next profile for it. A caller whose profile
already has this mailbox gets the same 200 and nothing changes.

**`{ "action": "profile", "firstName"?, "lastName"?, "phoneHash"?, "classYear"? }`**:
`200 {"ok": true}`. Every field is optional and validated before anything is
written. `409 not_verified` when the caller has no profile.
- Name: both parts or neither; each 1 to 40 characters, letters of any
  script plus space, hyphen, apostrophe and period, at least one letter
  (`400 bad_request`). Allowed when no name is stored. A different name is
  allowed only 30 days after the last one was set (`409 name_locked`); a
  change also deletes every match row about the caller so everyone checks
  the new name. The same name again is a no-op.
- `phoneHash`: 64 lowercase hex characters (`400 bad_request`). The answer
  is `{"ok": true}` whether the number was held or already held by another
  profile (contested): a taken number is never revealed. A contested claim
  is parked and the caller's current number is kept; the claim is tried
  again on each `match`. Moving to a different number does not reset
  matches: a reset only when the move succeeds would tell the caller, by
  their own emptied list, that the number was free.
- `classYear`: an integer 2020 to 2040, or `null` to clear.

**`{ "action": "status" }`**:
```json
{ "verified": true, "email": "m•••@upenn.edu", "firstName": "Maya", "lastName": "R",
  "hasPhone": true, "visible": false, "classYear": 2028,
  "nameLockedUntil": "2027-01-18T15:00:00.000Z", "avatar": 1766156400 }
```
`avatar` is the version of the caller's own profile picture and is absent
when they have none. With no profile: `verified: false`, `email`, `firstName`, `lastName`,
`classYear` and `nameLockedUntil` null, the booleans false. `hasPhone` is true
for a held or a contested number. `nameLockedUntil` is null when the lock has
passed. Not behind the kill switch.

**`{ "action": "leave" }`**: deletes the caller's profile (the cascade
removes every row about them, other people's included; a suspension and the
blocks on either side stay remembered under keyed mailbox hashes for two
years and apply again if the mailbox returns), the caller's rate counters,
the pending email code and every push token. `200 {"left": true}`. Never behind the kill
switch, the version check or the pepper check.

### `friends`

Shapes used below. `Person` is `{ "id", "firstName", "lastName" }`; `id` is
the other student's account id, only ever given to someone who may see them.
`Shared` is `{ "code", "name", "term" }` (`name` and `term` may be null).
`boop` is `"can_send"` (no row), `"waiting"` (the caller sent last) or
`"can_reply"` (the friend sent last).

**`list`** (`{ "action": "list" }`) is the shape `match` also returns:
```json
{ "candidates": [ { "id": "<uuid>", "firstName": "Priya", "lastName": "S" } ],
  "friends": [ { "id": "<uuid>", "firstName": "Sam", "lastName": "K", "classYear": 2027,
                 "shared": [ { "code": "CIS 2400", "name": "Machine Programming", "term": "fall 2026" } ],
                 "boop": "can_send" } ],
  "boops": [ { "from": "<uuid>", "emoji": "👋", "at": "2026-12-19T15:00:00.000Z" } ] }
```
Candidates and friends are sorted by name. `shared` is the classes both
students are in now, matched by Canvas course id, from enrollments seen in
the last 45 days, minus codes the friend hid and minus sites that are not
classes. `boops` are unseen boops from a friend to the caller, oldest first.
`list` alone (never `match`) may carry `"nudge": true`, for any caller with
a profile who is not suspended: another active user's upload first matched
the caller's number after the caller's own last `match` call (or the caller
has never made one), and the caller has no row back (blocked pairs left out).
Every `match` call that is not refused records its time (`last_match_at`),
with or without matches or hashes.
It carries no identity and no count, and the key is otherwise absent. It
exists because a number that is not yet a user's is never stored, so the
earlier joiner of a pair cannot be matched until their phone uploads again;
the phone uploads on seeing it. That upload clears it even when the caller
does not have that number in their contacts, so a one-sided contact nudges
once and only a later match brings it back.

A caller who is not active gets all three arrays empty. One case adds a
field: a caller who has a profile, is not suspended and has `visible: false`
(they turned it off, or have not finished setup) gets `"locked": { "CIS 2400":
3, "MATH 1400": 1 }` beside the empty arrays, on `list` and on `match`: for
each of the caller's current classes, how many people `list` would show for
that class if the caller were visible (same rules: confirmed both ways, both
active, no block, a friend's hidden classes left out). Counts only, no ids or
names; the key is absent when no class has anyone, for a visible caller, a
suspended one and a caller with no profile. A confirmed friend
who has a profile picture also carries `"avatar": <version>` (an integer,
the whole epoch seconds the picture was last set; absent, never null, when
there is none); `candidates` never carry it, and neither does a friend
suspended or hidden, who is not in the list at all. The same field is on the
people in `course`'s `friends`.

**`settings`** `{ "visible"?: bool, "hiddenCourses"?: ["cis2400"] }`: answers
`{ "visible": bool, "hiddenCourses": ["CIS 2400"] }`; with an empty body it
is the getter. Hidden codes are normalised, invalid ones dropped, at most 60.
`400 bad_request` for a non-boolean or non-list. `409 not_verified` when
setting anything without a profile (the getter answers `visible: false` and
`[]`). `409 not_ready` turning `visible` on without a first name and a phone
claim (held or contested). Turning it off also deletes the caller's past
classes.

**`past_courses`** `{ "courses": [ { "code": "CIS 1200", "term": "fall 2025",
"section": "001" } ] }`: replaces the caller's past classes. `section` is
optional, a string of 1 to 4 digits; anything else (a longer string, letters,
a number) is dropped and the class is kept with no section. It is stored only
so `took` and `friend` can say a friend had the caller's professor, and no
answer ever carries it. Invalid or duplicate entries are
dropped, at most 80 kept. `{ "stored": n }`. `400 bad_request` for a
non-list; `409 not_visible` unless the caller is visible.

**`match`** `{ "hashes": ["<64 hex>", ...] }`: at most 1,000 (`400
bad_request` above that or for a non-list); invalid hashes are dropped and
duplicates collapsed; 12 calls an hour (`429 rate_limited`). Before matching,
a parked phone claim is tried again and takes effect if the holder has left.
The server records, for each active user (not the caller, not blocked either
way) whose number is in the list, that the caller has them as a contact. The
uploaded hashes are not stored or logged. Answers the `list` shape, so the
response is the same whether or not a contact uses Smooth. One addition: a
candidate whose number is in THIS upload also carries `"hash"`, the caller's
own uploaded hash that matched, so the phone compares the verified name with
that one contact card and no other. A candidate is already mutual, so this
reveals nothing new; a hash is never echoed for anyone who is not a
candidate. A candidate without `hash` (found by an earlier upload) is left
undecided by the phone until an upload contains the number again. A caller who is
not active gets the empty list. Also sweeps stale rows (errors ignored).

**`confirm`** and **`reject`** `{ "userId" }`: `{"ok": true}`. Only a current
candidate or friend is changed; any other id gets the same answer with
nothing stored, so ids cannot be probed. Rejecting a friend ends the
friendship on the caller's side. `400 bad_request` without a string `userId`.

**`course`** `{ "courseId" }` or `{ "code" }`: `{ "friends": [Person] }`, the
friends currently in that Canvas course (by id when given, else by normalised
code), minus friends who hid that code. `400 bad_request` when neither is
usable.

**`took`** `{ "codes": ["CIS 1200"] }` (at most 60, `400 bad_request` above
that or for a non-list):
```json
{ "courses": [ { "code": "CIS 1200",
    "took":   [ { "id": "<uuid>", "firstName": "Sam", "lastName": "K", "term": "fall 2025" } ],
    "taking": [ { "id": "<uuid>", "firstName": "Priya", "lastName": "S" } ] } ] }
```
One entry per requested code that has anyone; hidden codes respected.

A `took` person may carry one more key, `"sameProfessor": true`. It is
present only when ALL hold: the caller is in that course code now and has a
known current lecture instructor set (their own section's when `courses.section`
names a lecture section, else only when every lecture section of the course
shares one instructor set); the friend's lecture instructor set for the term
they took it is known (their stored section when it is a lecture section,
else only when every lecture section that term shared one set); and the two
sets share an instructor. Otherwise the key is absent: never `false`, and
never a section, an instructor name or an id. People with the flag come
first in `took`, the rest in their usual order. The same key may appear on a
`tookYours` row of `friend`, under the same rule. `bothTook` rows never carry
it (the caller is not in that class now).

Instructors come from Penn Labs' public course API
(`penncoursereview.com/api/base/{semester}/courses/{code}/`, the source
`catalog.ts` reads) for the term converted to Penn's code (`fall 2025` is
`2025C`, `spring` `A`, `summer` `B`; any other term form is "unknown"). Only
lecture sections count (activity `LEC`, else the course's primary activity);
recitation and lab instructors never do. An instructor is keyed by Penn Labs'
instructor id when present, else the lowercased name with whitespace
collapsed. Answers are cached in `friend_course_instructors` (below), public
course data with no user id: a past semester is never fetched again once it
has instructors, an empty row (a 404, or no listed lecture instructor) is
retried after 7 days, and the current semester after 24 hours. A request
makes at most 6 uncached Penn Labs fetches, concurrently, under one overall
deadline of 2.8 s (2.5 s each); whatever has not answered is unknown this
time and resolves on a later request. A failure never fails the answer.
`LHF_FRIENDS_PROFESSORS=0` turns the lookups off, and then no key appears.

**`friend`** `{ "userId" }`: `404 not_found` unless the id is a friend of an
active caller. Otherwise
```json
{ "id": "<uuid>", "firstName": "Sam", "lastName": "K", "classYear": 2027,
  "sharedNow": [ { "code": "CIS 2400", "name": "Machine Programming", "term": "fall 2026" } ],
  "tookYours": [ { "code": "CIS 1200", "term": "fall 2025" } ],
  "bothTook":  [ { "code": "CIS 1200", "term": "fall 2025" } ],
  "boop": "can_send" }
```
`tookYours` is the friend's past classes that the caller is in now;
`bothTook` the friend's past classes the caller also took (the friend's term
is shown). The friend's hidden codes are removed everywhere.

**`boop`** `{ "userId", "emoji" }`: `{ "sent": true }`. `400 bad_request` for
an emoji not on the list (exact string match). `404 not_found` unless the
target is a friend (a blocked user is not found). `429 boop_cap` after 30 a
UTC day. `409 waiting` when the caller sent the last boop and the friend has
not replied. With `LHF_FRIENDS_PUSH_ENABLED=1` the friend's registered tokens
get an alert "<first name> booped you <emoji>"; a push failure never fails
the boop, and a token Apple reports gone is deleted.

**Joined push.** When `confirm` is the step that makes a pair mutually
confirmed (the caller was still a candidate and the other side had
confirmed), and `LHF_FRIENDS_PUSH_ENABLED=1`, the other person's registered
tokens get one alert "<caller's first name> is now your friend on smooth",
payload `lhf: "friend_joined"` (a boop's is `"boop"`), `thread-id` `friends`,
the boop push's alert shape, expiry and failure handling. Both are active and
unblocked by construction. It cannot repeat: afterwards the caller is a
friend, never a candidate again, so a repeat `confirm` sends nothing. No new
table.

**`boops_seen`** `{ "userIds": ["<uuid>"] }`: marks the boops from those
users as seen. At most 200 ids are read. `{"ok": true}`; `400 bad_request`
for a non-list.

**`block`** `{ "userId" }`: `{"ok": true}`. For anyone the caller has a match
row with in either direction (a candidate, a friend, or someone they
rejected) it stores the block, deletes the match rows and the boop row between
the two; for any other id nothing is stored. **`unblock`** `{ "userId" }`:
removes the block, `{"ok": true}`. **`blocks`**: `{ "blocked": [Person] }`,
the people the caller blocked, so they can unblock; empty for an inactive
caller.

**`report`** `{ "userId", "reason", "note"? }`: `reason` is one of
`impersonation`, `harassment`, `not_a_student`, `other`; `note` is trimmed,
at most 500 characters (`400 bad_request` otherwise). `429 rate_limited`
after 10 reports a day. The target must be someone the caller has a match
row with in either direction, or someone the caller blocked, else `{"ok": true}` with nothing stored. Otherwise the
report is stored, the pair is blocked as above, and when three different
reporters have reported the target within 7 days the target is suspended
(`suspended_at`), which takes them out of every result until an operator
clears it. `{"ok": true}`.

**`push_token`** `{ "token", "environment" }`: `token` is 64 to 200 hex
characters, `environment` is `production` or `development` (`400
bad_request`); `409 not_verified` without a profile. `{"ok": true}`. A token
that moves to another account follows the new owner. **`push_token_delete`**
`{ "token" }`: deletes the token only if it is the caller's; `{"ok": true}`
either way.

**`avatar_set`** `{ "jpeg": "<base64>" }`: stores the caller's profile
picture, replacing any earlier one, and answers `{ "ok": true, "avatar":
<version> }`. The phone resizes it and removes location data first. The
server checks the base64 is strict, the decoded size is 4 to 65,536 bytes
and the first three bytes are `FF D8 FF`, else `400 invalid_image`; it does
not decode or re-encode the image. `409 not_verified` without a profile;
`429 rate_limited` after 10 sets a day (an invalid image does not count).

**`avatar_delete`**: removes the caller's picture, `{ "ok": true }`, also
when there is none.

**`avatar`** `{ "id": "<uuid>" }`: `{ "jpeg": "<base64>", "avatar": <version> }`
when `id` is the caller or a person who would be in the caller's `friends`
array right now (the rule `list` uses: both confirmed, both active, neither
suspended, no block). In every other case, including a person with no
picture, a candidate, a blocked or hidden person and an id that does not
exist, the answer is exactly `200 { "jpeg": null }`, so it never says
whether someone exists. `400 bad_request` when `id` is not a string.

**`leave`**: as in `penn-verify`; `{ "left": true }`.

### Limits

| What | Value |
|---|---|
| Email code lifetime | 10 minutes |
| Wrong tries per code | 5, then the code is deleted |
| `send` per account | 5 an hour, `429 rate_limited` |
| `send` per address | 3 an hour, silent |
| `check` per account | 20 an hour, `429 rate_limited` |
| Hashes per `match` | 1,000 |
| `match` calls per account | 12 an hour, `429 rate_limited` |
| Boops per sender | 30 per 24 hours from the first one counted; refused (`waiting`) boops count; `429 boop_cap` |
| Reports per reporter | 10 a day, `429 rate_limited` |
| Reporters to suspend | 3 different people within 7 days |
| Past classes kept | 80 |
| Hidden codes kept | 60 |
| Codes per `took` | 60 |
| Ids per `boops_seen` | 200 |
| Profile picture | 4 to 65,536 bytes, JPEG signature, 10 sets a day, `429 rate_limited` |
| "Current class" window | enrollment seen in the last 45 days |
| Name change lock | 30 days |
| One-sided match rows kept | 90 days since last upload |
| Report note | 500 characters |
| Boop emoji | 👋 🫶 😂 🔥 💀 📚 ☕ 🍕 🎉 😴 🙏 👀 |

### Tables

All are service role only: RLS on, no policies, privileges revoked from
`anon` and `authenticated` (`20261219090000_friends.sql`). Rows about a
profile cascade when it is deleted, whichever side of the row it is on.
- `friend_rate_limits`: counters for the limits above, keyed by action and
  account (or a keyed hash of an address); no address, no content.
- `friend_email_codes`: at most one pending code per account: the address, a
  keyed hash of the code, expiry and wrong-try count.
- `friend_profiles`: one per verified student: Penn address, name (as sent
  by the phone, `name_source` `canvas`), keyed hash of the phone number
  (unique) and a parked claim when the number was held, class year,
  `visible`, `suspended_at`.
- `friend_hidden_courses`: codes a user hides.
- `friend_past_courses`: code, term and optional section (`20261220090000_friend_professors.sql`,
  1 to 4 digits, checked in the table) a visible user listed.
- `friend_course_instructors` (same migration): `(code, semester)` primary
  key, `lecture` jsonb (lecture section number to instructor keys),
  `fetched_at`. A cache of Penn Labs' public answer; no user id, so a profile
  delete leaves it alone.
- `friend_matches`: directed rows "user has other as a contact", with
  confirmed and rejected times.
- `friend_blocks`: who blocked whom.
- `friend_boops`: one row per pair: last sender, emoji, time, seen time.
- `friend_reports`: reporter, reported, reason, note, status (`open`,
  `actioned`, `dismissed`).
- `friend_push_tokens`: APNs token and environment per user.
- `friend_avatars` (`20261219100000_friend_avatars.sql`): at most one JPEG
  (4 to 65,536 bytes) per profile and its `updated_at`; deleted with the
  profile by cascade.

SQL functions (service role only): `friend_rate_check` (atomic counter),
`friend_bump_code_attempts`, `friend_claim_phone` (`held` or `contested`),
`friend_send_boop` (false when the sender also sent last), `friend_sweep`
(expired codes, idle rate rows, one-sided match rows past the stale date).
The view `friend_reports_open` is the operator's queue: open reports with
both addresses, the reported name, distinct reporters in 7 days and
`suspended_at`.

### Secrets

`LHF_FRIENDS_PEPPER` (required, at least 32 characters; keys every stored
phone hash, code hash and address rate key), `RESEND_API_KEY` and
`LHF_FRIENDS_EMAIL_FROM` (the email provider and sender; a missing one makes
`send` answer `502 email_failed`), `LHF_FRIENDS_DISABLED` (`1` is the kill
switch), `LHF_FRIENDS_PUSH_ENABLED` (`1` turns boop pushes on). Boop pushes
reuse the Sweeper's `LHF_APNS_*` secrets (see "The Sweeper wake"). The code
and stored data are written against `docs/FRIENDS_BACKEND.md`; nothing here
is deployed or migrated yet.

## `pair` — link the Chrome extension to a phone

Request `{ "action": ... }`, all POST, all authenticated as the caller's own
anonymous user. Tables `pairings`, `device_links` (service role only).

- `start` (the extension): the caller must not already be a linked device
  (else `409 already_paired`). Deletes the caller's older pairings, stores a
  new code (128 random bits, 22 characters base64url) valid for ten
  minutes, answers `{ "code", "expiresAt" }`. No per-caller rate limit yet
  (at most one live code per user, so the table is bounded); add one if
  anonymous signups are abused.
- `claim { "code" }` (the phone): the caller must not itself be a linked
  device (`403 forbidden`) and must not be the code's own user (`403`). An
  unknown, malformed or expired code is the same `404 pairing_not_found`, so
  codes cannot be probed. The code is consumed by an atomic delete, then
  `device_links(device_user_id, owner_user_id = caller)` is inserted.
  Answers `{ "paired": true }`. A device user that already owns devices, or
  is already linked, is `409 already_paired`.
- `status` (the extension): `{ "paired": bool }`.
- `unpair { "deviceUserId"? }`: from a device, removes its own link, its
  blob row and its auth user (naming another device is `403`). From the
  owner, removes the named device (must be theirs, else `404
  device_not_found`) or all devices when absent. Answers `{ "unpaired": n }`.

The end-to-end key `K` is never sent to the server: the QR carries it in the
URL fragment between the two devices only.

## `device-sync` — encrypted snapshots between paired devices

Only an owner (a user with at least one linked device) or a linked device
may call it; anyone else is `403 not_paired`. Table `device_sync_blobs`
(service role only), keyed `(owner_user_id, device_id)`.

- `put { "deviceId", "ciphertext" }`: `ciphertext` is standard base64 of at
  most 2 MB decoded (`413` above that), `deviceId` matches
  `^[A-Za-z0-9_-]{8,64}$`. Upserts the caller's own row and answers
  `{ "deviceId", "updatedAt" }`. An owner's row is keyed by the `deviceId`
  it sent. A **linked device's row is keyed by its own user id** whatever
  `deviceId` it sent, so unpairing can find and delete it; the response
  carries the id actually used.
- `get`: `{ "blobs": [{ "deviceId", "ciphertext", "updatedAt" }] }`, every
  device's row for the owner (a device reads the same set its owner does).

The server never parses, decrypts or logs `ciphertext`; it validates only
that it is base64 and within the size cap.

## `delete-account`

Request `{}`. From an owner (any user that is not a linked device): deletes
the caller's `enrollments` and `ask_usage` rows, every linked device's auth
user, the device links and every sync blob, and the caller's `sweeper_wakes`
rows (first: a push token is the one row that can still reach their phone),
then the auth user. Shared
course material is untouched (it is not the user's data). Response
`{ "deleted": true }`.

Right after the Sweeper's wake rows it also deletes `friend_push_tokens`,
`friend_email_codes` and `friend_profiles` (the profile's cascade removes
other users' match, block, boop and report rows about this user). A table
that does not exist yet (error `42P01` or `PGRST205`) is ignored, so the
function keeps working if deployed before the friends migration.

**Idempotent** (since 2026-10-27, hardening BE-14): a second call, or a
retry after a failure part way, completes the deletion and answers 200
`{ "deleted": true }`. An owner's linked devices are deleted first, while the
link rows that name them still exist (deleting a device's auth user cascades
its link away), then the owner's rows, then the owner; an auth user that is
already gone is skipped rather than failing the call, so it can fail at any
step and be called again. A call whose token is genuine but whose account no
longer exists (GoTrue answers `user_not_found`, which `requireUser` surfaces
as a 401 with code `user_not_found`) is answered 200 by this function only:
the deletion already finished. A bad or expired token is still 401
`unauthorized`.

From a **linked device**: never deletes the owner. It behaves as `unpair` of
that device (link, blob row, auth user) and answers `{ "deleted": true }`.
Identity resolution makes a device's `userId` its owner's, so the rule is
decided on `deviceOwnerLinked` (`decideDeleteAccount` in `_shared/devices.ts`),
and an inconsistent resolution is refused rather than guessed at.

## Model

`LHF_MODEL` env, default `openai/gpt-4.1-mini` since 2026-09-22 (this
section said `z-ai/glm-5.3-flash` until 2026-10-24; the primary-and-hedge
paragraph above was already right), called through OpenRouter's
chat-completions endpoint (`https://openrouter.ai/api/v1/chat/completions`)
with `provider: { "data_collection": "deny", "allow_fallbacks": true }` and,
when `LHF_PROVIDER_ORDER` is set, `provider.order` from that comma list.
Hedge and fallback model: `LHF_ASK_FALLBACK_MODEL`, default
`z-ai/glm-5.3-flash` at `reasoning.effort: low`. `OPENROUTER_API_KEY` is a function secret, never in
the repo, never in the app.

The JSON-mode functions (`extract-announcement`, `extract-profile`,
`map-categories`) read `LHF_MODEL` and `LHF_FALLBACK_MODEL` too, but with
their own defaults: `z-ai/glm-5.3-flash` and `openai/gpt-5.6-luna`, not
`ask`'s `openai/gpt-4.1-mini`, so setting `LHF_MODEL` moves `ask` and all
three together. `extract-facts` is separate: `LHF_FACTS_MODEL`, default
`anthropic/claude-haiku-5.5`, with no fallback model (see "Facts"). They go
through `chatCompletionJSON`, which does two things `ask` does not need. Each request
body carries `reasoning: { "effort": "low" }` when, and only when, the model
that body targets has a `z-ai/` id (`_shared/fallback.ts`'s `reasoningFor`;
the fallback body is built for the fallback model, not copied from the
primary's). And a primary that answers HTTP 200 with no usable
`choices[0].message.content` -- null, missing, or empty/whitespace -- gets
one retry against the fallback model before the function gives up, because
a thinking model that spends its whole output cap on hidden reasoning
returns exactly that, and `requestWithFallback` only retries on an HTTP or
transport failure. If the fallback also has no usable content the call
fails as an upstream error (502), as a missing body always did. This was
found on 2026-10-23 when one 255-word Canvas announcement failed twice with
a 502 on a real phone while a 53-word one succeeded.

## Limitations recorded on purpose

- "Took it with your professor" (`sameProfessor`) needs a section or a
  single-instructor course. A friend whose past class has no stored section
  (older phones, or Canvas gave none), in a course whose lecture sections had
  different instructors, gets no flag, and neither does a caller whose own
  section is unknown in such a course. Co-taught sections match on any shared
  instructor. Penn Labs' answer for a past semester is read as it is today;
  its exact shape for old terms (instructor ids, whether `instructors` is
  filled) has not been checked from a real request.
- Friends profile pictures are not moderated beyond report and suspension.
  The server checks size and the JPEG signature only, never the content, and
  does not re-encode, so a file that begins like a JPEG is stored as sent.
  Only confirmed friends who can already see the owner can fetch it, and
  suspending a profile stops it being served.

- Enrollment is asserted by the client, not proven. A tampered client could
  list a course id it is not enrolled in and read that course's material.
  Real proof would need the server to hold Canvas credentials, which
  principle 1 forbids. Material shared this way is course-site content every
  enrolled student already sees; nothing personal is reachable.
- Section-specific announcements and per-section due-date overrides are
  shared at the course level in v1.
- The server cannot verify a client's `client` claim. `client: "extension"`
  only requires that the caller is a linked device; a tampered phone that is
  paired could claim it and have its complete-set report retire phone-
  collected rows too, or a paired extension could claim `"phone"` and retire
  fewer rows than it should. Neither reaches anything the caller could not
  already change as that student. The same goes for `acceptsKinds`: it is a
  capability the client asserts, not one the server checks.
- Pairing is single use and ten minutes, but the code travels in a QR a
  custom URL scheme can in principle hand to another app on the phone. It is
  useless without the phone's own approval and token (`claim`), and links
  only the claiming phone's account.
- The typed code is guessable in theory: 20^8 (about 2.6e10) codes, live five
  minutes, and attempts limited to 20 an hour per student (see "Rate limits" and
  "Sweeping" under the agent connection). What stops a guessed code being
  enough is the match number: `approve` needs the number the page shows, and a
  wrong pick denies the authorization.
- Expired rows are swept opportunistically (about one `/authorize` in fifty),
  not on a schedule, so on a quiet project they linger until the next
  authorize. `pg_cron` calling `agent_sweep_expired()` would be better; it
  needs enabling in the Supabase dashboard, which a migration cannot do.
- Rate-limit keys use the first `x-forwarded-for` entry. A caller who can
  reach the function directly (not through the front) could spoof that header
  to dodge the per-ip limits; the per-student phone limits do not depend on it.
- Any https host can act as a CIMD client, so a stranger's page can start an
  authorization that reads as "Claude". The page and the phone therefore show
  the client's host beside its self-declared name, and the match number is the
  defence: the student must be looking at the page that started the flow.
- `search_course_material` has no full-text index yet (a GIN index on
  `to_tsvector('english', text)`); the query scans the caller's enrolled
  courses' live documents. Fine at today's pool size; add the index before it is
  not.
- Delivery of the Sweeper wake is Apple's best effort. The push is an alert
  with `mutable-content` (it was a background push until 2026-11-21, which iOS
  drops for a force-quit app), so a Notification Service Extension can run
  even then; it is still not guaranteed and may be throttled or held. The server never knows whether a push woke the
  phone (there is no acknowledgement): a 200 from APNs is acceptance, not
  delivery. The only honest delivery number is the one the phone counts.
- A tick of the Sweeper wake that dies after claiming leaves its rows claimed
  for that minute; they are not retried, because a nudge two minutes late is
  over.
- `sweeper-wake` `put` has no rate limit. A tampered anonymous account can
  create rows whose fake tokens each cost one refused APNs request per due
  minute, bounded by the 2,000-row claim. A caller who knows another
  install's token can take its row over (the row follows the latest
  uploader), which is also how a reinstall follows its new owner.
- The friends name is sent by the phone (from Canvas) and the server cannot
  check it, so a modified client can claim any name. Friendships rest on the
  other student's phone comparing that name with their own contact card.
- Phone numbers are not verified: whoever claims a number first holds it,
  and a later claimant is parked as contested and never matched. A stranger
  who claimed a number first blocks its real owner until they leave.
- A Canvas site whose name happens to look like a course code ("TAP 2028")
  passes the server's class filter. Only the phone's own rule for what is a
  class catches it.
