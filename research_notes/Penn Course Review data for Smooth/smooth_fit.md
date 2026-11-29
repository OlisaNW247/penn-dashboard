# Penn Course Review data for Smooth: how it fits the existing codebase

Scope: read-only survey of the `penn-dashboard` repository on branch `degree-progress`, 2026-11-28. No network request was made to any Penn host. Every citation is a repository path (with line numbers where useful); paths are relative to the repo root `/home/user/penn-dashboard`.

## (a) Where the repository already calls Penn Labs' API, and what it keeps or drops

### Takeaway
There are exactly three server-side callers of `https://penncoursereview.com/api/base/...` and one runner script; the phone never calls it. All three explicitly name the semester (never `current`). The review scores (`course_quality`, `instructor_quality`, `difficulty`, `work_required`) and the seat fields (`status`, `capacity`, `registration_volume`) already arrive in every response Smooth fetches and are **thrown away on purpose**; the `catalog_courses` schema has no column for them and a test asserts they never pass through.

### Cited Findings

**Caller 1: `sync`'s catalog refresh -> `catalog_courses` (feeds `ask` and the phone's manifest).**
- Base URL constant `PENN_LABS_BASE_URL = "https://penncoursereview.com/api/base"`; User-Agent `"LowHangingFruit/1 (student dashboard; contact in repo)"`; one GET per course to `/{semester}/courses/{DEPT-NNNN}/` — [catalog.ts:544-590](backend/supabase/functions/_shared/catalog.ts)
- `fetchCatalogCourse` never throws; a 404, timeout, network error or unparseable body all return `undefined` and the caller just retries on a later sync — [catalog.ts:566-597](backend/supabase/functions/_shared/catalog.ts)
- `academicSemester(now)` picks the semester from the New York calendar date: `YYYYA` Jan 1–May 20, `YYYYB` May 21–Aug 15, `YYYYC` Aug 16–Dec 31; Penn Labs' `current` is never trusted because around 2026-10-15 it flipped to `2027A` (advance registration) while students were in Fall 2026 — [catalog.ts:474-517](backend/supabase/functions/_shared/catalog.ts); [PROTOCOL.md "Catalog"](backend/PROTOCOL.md) (lines ~596-609)
- `rowsForSemester` drops any stored row whose `semester` differs from the current one, so neither `ask` nor the manifest serves another term's rooms — [catalog.ts:520-522](backend/supabase/functions/_shared/catalog.ts); used by `ask` at [ask/index.ts:640](backend/supabase/functions/ask/index.ts)
- Fields **kept** by `parsePennLabsCourse`: `id` (catalog code), `semester`, `title`, `description`, `credits`, `prerequisites`, `crosslistings`, grade modes (from `attributes` whose `school == "MODE"`), the raw `attributes` array, `syllabus_url`, and per section only `id`, `activity`, `credits`, `meetings` (day, start, end, room) and instructor names — [catalog.ts:447-470](backend/supabase/functions/_shared/catalog.ts), section reader around [catalog.ts:330-360](backend/supabase/functions/_shared/catalog.ts)
- Fields **dropped**: the doc comment says "Review-score fields present on the real response (`course_quality`, `instructor_quality`, `difficulty`, `work_required`, and the same four per section) are read by nothing here and so never make it into the returned row" — [catalog.ts:441-446](backend/supabase/functions/_shared/catalog.ts); and `CatalogCourseRow` is described as "deliberately absent ... there is no field to accidentally carry them through" — [catalog.ts:81-88](backend/supabase/functions/_shared/catalog.ts)
- A Deno test pins that: `"parsePennLabsCourse: never carries review-score fields through"`, looping over the four forbidden keys — [backend/test/catalog.test.ts:121-125](backend/test/catalog.test.ts)
- The real-shape fixture shows what arrives and is discarded. Course level: `course_quality 2.616, instructor_quality 2.983, difficulty 3.061, work_required 2.687` (PHYS 0151). Section keys: `activity, associated_sections, capacity, course_quality, credits, difficulty, id, instructor_quality, instructors, meetings, registration_volume, semester, status, work_required`; first section `status "O"`, `capacity 15`, `registration_volume 1`, section-level scores `null`; instructors are `{id, name}` objects — [backend/test/fixtures/penn-labs-phys-0151.json](backend/test/fixtures/penn-labs-phys-0151.json) (read with a local JSON parse)
- Table `catalog_courses`: `catalog_code text primary key, semester, title, description, credits numeric(4,2), prerequisites, crosslistings text[], grade_modes text[], attributes jsonb, components jsonb, source default 'penn-labs', fetched_at`. Migration comment: review scores "are deliberately never stored here -- there is no column for them, the same 'make it impossible to accidentally persist' discipline". RLS: every authenticated caller may SELECT every row; writes only by `sync`'s service role — [migrations/20260907120000_catalog.sql](backend/supabase/migrations/20260907120000_catalog.sql)
- Primary key is `catalog_code` alone, so the table holds one semester per course at a time — [20260907120000_catalog.sql](backend/supabase/migrations/20260907120000_catalog.sql); PROTOCOL: "one row per registrar course code (not one per Canvas course id, and not one per enrolled student)" — [PROTOCOL.md "Catalog" → Storage](backend/PROTOCOL.md)
- Refresh rule: piggybacks on `sync`'s manifest step, no cron; for at most 8 codes per call (`MAX_CATALOG_FETCHES_PER_MANIFEST = 8`), 2.5 s timeout each (`CATALOG_FETCH_TIMEOUT_MS = 2500`), fetch when missing, legacy-shaped, wrong-semester, or older than 7 days (`DEFAULT_MAX_AGE_DAYS = 7`) — [sync/index.ts:91-92, 137-185](backend/supabase/functions/sync/index.ts); [db.ts:577-589 `catalogNeedsFetch`](backend/supabase/functions/_shared/db.ts); [catalog.ts:601-620](backend/supabase/functions/_shared/catalog.ts)
- jsonb is normalized on read (`dbRowToCatalogRow`), and a row missing a newer key (`meetings`, `room`, `instructorsBySection`) is flagged legacy and refetched; the test is key presence, not null-ness — [db.ts:484-529](backend/supabase/functions/_shared/db.ts); CLAUDE.md Traps, "A jsonb column outlives the TypeScript type that wrote it"
- Only codes of courses someone is enrolled in are ever fetched ("only courses someone is enrolled in are worth a Penn Labs request for") — [PROTOCOL.md "Catalog" → Refresh rule](backend/PROTOCOL.md)

**Where `catalog_courses` is shown.**
- `ask`'s prompt carries a `COURSE STRUCTURE (from the Penn registrar via Penn Labs)` system block built by `structureBlock`: title and CU, components, a "Sections:" sentence (days, times, room, instructors; student's own section marked; at most 8 sections per component), grade modes, prerequisites, 600-char description; byte-stable and sorted because it sits in the cached prompt prefix — [catalog.ts:658, 773-845](backend/supabase/functions/_shared/catalog.ts); [prompt.ts:70-92, 251](backend/supabase/functions/_shared/prompt.ts)
- The manifest response's `catalog` array (`CatalogEntryWire`: `courseID, catalogCode, title, credits, meetings[{sectionID, activity, weekday, startMinutes, endMinutes, room}], components[{activity, credits, sectionIDs}]`) is what the phone gets; instructors are *not* on the wire ("Rooms and instructors feed only `ask`'s structure block") except `room`, added 2026-11-14 — [catalog.ts:852-950](backend/supabase/functions/_shared/catalog.ts); [PROTOCOL.md "Catalog"](backend/PROTOCOL.md)
- Phone side: `CourseCatalogEntry` / `ClassMeeting` decode it leniently (`decodeIfPresent`, so an older file or a new key never fails the entry); consumers today are `HeuristicAnnouncementExtractor` ("before class Thursday"), `GradeSiteExclusion` (zero-credit lab sites) and `WeeklyScheduleLine` (ask's computed weekly-schedule line) — [CourseCatalogEntry.swift:1-30, 110-140](LowHangingFruitKit/Sources/LowHangingFruitKit/Models/CourseCatalogEntry.swift); [WeeklyScheduleLine.swift:1-25](LowHangingFruitKit/Sources/LowHangingFruitKit/Assistant/WeeklyScheduleLine.swift)
- No Swift source under `LowHangingFruitKit/Sources` names `penncoursereview` (repo-wide grep listed only backend, scripts and docs files), so the phone reaches Penn Labs data only through the server — grep over the repo, 2026-11-28

**Caller 2: the degree planner's catalogue snapshot (`degree-advisor`).**
- `buildCatalogSnapshot` reads, best effort, with a 6-hour module cache (`CACHE_TTL_MS`, max 2,000 entries), 6 in parallel, under the caller's deadline: (1) attribute searches `/{sem}/search/courses/?attributes=WUGE` etc. for fall/spring terms; (2) the full list `/{sem}/courses/` for each of `catalogSemesters(now)` = current, next fall/spring, latest summer; (3) per-course detail `/{sem}/courses/{SUBJ-NUM}/` for up to 60 named codes; (4) the CIS technical-elective JSON from `advising.cis.upenn.edu` — [degreePlanner/catalog.ts:1-21, 67-85, 199-350](backend/supabase/functions/_shared/degreePlanner/catalog.ts) (fetch lines 241, 270, 301, 338)
- The list is "about 4 MB", so only courses in the requested subjects, named codes or attribute hits are kept — [degreePlanner/catalog.ts:10-11](backend/supabase/functions/_shared/degreePlanner/catalog.ts)
- From list rows it keeps only `id`, `title`, `credits` (and which seasons it appears in); from detail only `prerequisites`, `attributes[].code`, `crosslistings`. The `CatalogCourse` type is `{code, title, credits, attributes, offered{fall,spring,summer}, prerequisites?, crosslistings?}` — no ratings, no sections — [degreePlanner/catalog.ts:265-333](backend/supabase/functions/_shared/degreePlanner/catalog.ts); [degreePlanner/types.ts:29-56](backend/supabase/functions/_shared/degreePlanner/types.ts)
- The list payload's review fields are therefore fetched (the whole 4 MB list) and discarded: the runner probe recorded each list row as `{id, title, description, semester, num_sections, course_quality, instructor_quality, difficulty, work_required, recommendation_score, credits}` — [docs/research/degree-data/SOURCES.md S03](docs/research/degree-data/SOURCES.md) (lines ~260-295, "[RUN] 2026-11-16")
- Engine wiring: `engine.ts` calls `buildCatalogSnapshot({ fetchImpl, now, attributes, subjects, codes, timeoutMs: 8000, deadline, signal, clock })`; an empty catalogue adds a note "Penn's course catalogue could not be read..." and plans from explicit options only; registered-course CU falls back to `catalog.courses[raw]?.credits ?? 1` — [engine.ts:221-285](backend/supabase/functions/_shared/degreePlanner/engine.ts)
- The planner's tie-break among equally good candidates (after coverage ratio) is: the student's `prefer` list, then explicit options, then offered both fall and spring, then lower course number, then code order — [planner.ts:357-368 `better`](backend/supabase/functions/_shared/degreePlanner/planner.ts); option order within a slot is Penn's listed order (`optionRank`) — [planner.ts:424-436](backend/supabase/functions/_shared/degreePlanner/planner.ts)

**Caller 3: model "pick" verification (`degree-advisor`).**
- `verifyPennCourses` checks codes a model proposed: up to 60 codes, each tried across `lookupSemesters(now)` (this term, next regular term, and the same two a year back), 3 s timeout, keeping only `{title, credits}`; "Only course codes leave the server; no student data is involved" — [pennCourses.ts:1-112](backend/supabase/functions/_shared/pennCourses.ts); called at [degree-advisor/index.ts:283](backend/supabase/functions/degree-advisor/index.ts)
- `nextSemester` skips summer (A -> C, B -> C, C -> next A) — [pennCourses.ts:25-31](backend/supabase/functions/_shared/pennCourses.ts)

**Runner scripts (live reads happen on GitHub, not in the cloud container).**
- `scripts/penn-catalog/fetch.mjs` saves raw Penn Labs responses on a runner: `BEPP-2500` (2027A), `CIS-4000` (2026C), a WUGE attribute search, `/attributes/`, and the full `2027A/courses/` list, alongside catalog.upenn.edu and Wharton/SEAS pages; UA `"SmoothDegreePlanner/1 ..."` — [fetch.mjs:1-60](scripts/penn-catalog/fetch.mjs)
- `.github/workflows/penn-catalog.yml` runs on pushes to `degree-progress` that touch the workflow, `scripts/penn-catalog/**` or `_shared/degreePlanner/**`: `probe-path.mjs`, `dry-run.ts`, `fetch.mjs`; the `programs` job (only for `[programs]` commits) rebuilds `penn-data-raw` and publishes packs to `penn-data`. Header: "The cloud sessions that build Smooth cannot reach Penn's hosts, and a runner can" — [.github/workflows/penn-catalog.yml:1-21, 60-115](.github/workflows/penn-catalog.yml)
- The other workflows are `ask-probe.yml`, `tests.yml`, `update-floor.yml`; none touches Penn Labs — `ls .github/workflows`

### Inferences
- Adding review scores is not a data-acquisition problem: the server already downloads them on every catalog fetch and every planner run. It is a policy problem: the code and the migration both record a deliberate decision to exclude them, so using them means reversing that decision explicitly (update the migration comment, the `CatalogCourseRow` doc, the `catalog.test.ts` "never carries" test, PROTOCOL.md "Catalog", and CLAUDE.md in the same change).
- Seat data (`status`, `capacity`, `registration_volume`) is also already in the detail response, but it is volatile; the 7-day `catalog_courses` freshness and the "current in-session term" rule make that table the wrong home for it.
- Instructor names are already stored per section (`instructorsBySection`) but never sent to the phone; instructor-level ratings would key naturally on those names (or Penn Labs' instructor `id`, which the fixture shows but `readInstructorNames` drops).

### Gaps
- Whether Penn Labs' list/detail review numbers are scaled 0–4 is not stated in the repo (the fixture shows values between 2.6 and 3.1; the scale is an assumption to check against Penn Labs' docs).
- Which exact section-level fields the live API now returns beyond the fixture (e.g. any "percent open" field) is not recorded; the fixture's first section has no such key.
- The fixture's date/semester and whether `registration_volume` means current enrolment or historical demand are not stated in the repo.

## (b) Features that could consume rating, workload, section, seat and instructor data

### Takeaway
The strongest fit is the degree planner and add-course sheet, where Smooth already ranks candidate courses and already has deterministic tie-breaks that ratings could inform; next is `ask`'s COURSE STRUCTURE block (instructors and sections are already there). Dashboard cards, onboarding and the Sweeper have little use for ratings. Every degree surface carries strict copy rules that a rating must respect.

### Cited Findings
**Degree add sheet and contribution model (phone).**
- `DegreePlanAddSheet` lists `DegreeContribution.suggestions(...)` grouped by degree, with a "+N%" badge, and filters by code or title; a course that adds nothing reads "not on an open requirement" — [DegreePlanView.swift:88-140](LowHangingFruitKit/Sources/LowHangingFruitUI/DegreePlanView.swift); [DegreeContribution.swift:53-80, 200-215](LowHangingFruitKit/Sources/LowHangingFruitKit/Degree/DegreeContribution.swift)
- `suggestions` is "Sorted by points descending, then by number of gains descending, then by first appearance (audits in order, Penn's order inside each)" — [DegreeContribution.swift:200-206](LowHangingFruitKit/Sources/LowHangingFruitKit/Degree/DegreeContribution.swift)
- CLAUDE.md records that the "+N%" badges tie in practice: on Olisa's screenshot of 2026-11-13 "every one reads +2%" — [CLAUDE.md, Known gaps, degree entry "Guided planning ... is installed"](CLAUDE.md)
- `AdviceCourse` (the item the sheet shows) is `{code, title?, credits?}`; adding optional rating fields is a lenient Codable change — [DegreeAudit.swift:106-110](LowHangingFruitKit/Sources/LowHangingFruitKit/Degree/DegreeAudit.swift)
- The road (`DegreeRoadView`) and semester sheet (`DegreeSemesterSheet`) show each term's classes with class-coloured codes and "move to" / "remove" menus; the road's "room for n more" stop is about load, not classrooms — [DegreeSemesterSheet.swift:56-181](LowHangingFruitKit/Sources/LowHangingFruitUI/DegreeSemesterSheet.swift); [DegreeRoadView.swift:512](LowHangingFruitKit/Sources/LowHangingFruitUI/DegreeRoadView.swift); CLAUDE.md "The road"

**Planner and degree-advisor (server).**
- Candidate tie-breaks (`prefer`, explicit, offered both terms, course number, code) are the natural place for a workload or quality signal as a *late* tie-break — [planner.ts:357-368](backend/supabase/functions/_shared/degreePlanner/planner.ts)
- The degree-data research already concluded ratings are "Not needed for rules; useful only for ranking equal choices" — [SOURCES.md S13](docs/research/degree-data/SOURCES.md) (lines ~507-511)
- The second model call "explains the result in at most 170 words"; a per-term workload sum could feed that explanation (e.g. "spring 2028 is heavy") — CLAUDE.md, Degree → "The deterministic planner"
- `pennCourses.ts` already resolves next-term offerings (`lookupSemesters`), which is the term whose sections/instructors a planned course would need — [pennCourses.ts:35-48](backend/supabase/functions/_shared/pennCourses.ts)

**ask.**
- COURSE STRUCTURE already names each section's instructors and room for enrolled courses; the prompt tells the model to answer "where and when" and "who teaches it" from it — [prompt.ts:83-92](backend/supabase/functions/_shared/prompt.ts); [catalog.ts:804-845](backend/supabase/functions/_shared/catalog.ts)
- "ask: retrieval is on the phone": the server does no searching; it answers from the context document and the passages the phone sends, plus server-added structure blocks — CLAUDE.md Architecture "ask: retrieval is on the phone"; "Where and when each section meets is the one thing the server adds on its own" — CLAUDE.md same section
- The COURSE STRUCTURE block sits in the cached prefix; anything added there must be byte-stable (sorted, no clock), and a change re-bills the cache once — [catalog.ts:782-803](backend/supabase/functions/_shared/catalog.ts); CLAUDE.md Traps "A prompt-cache prefix must be byte-stable"

**Dashboard, onboarding, course setup.**
- Dashboard cards show a class code (`Font.lhfCourseCode`), due values and "in class"/"off canvas"; rooms reach the phone only for ask's weekly line — CLAUDE.md "Visual language", "Nothing to submit"; [catalog.ts:852-865](backend/supabase/functions/_shared/catalog.ts)
- No onboarding step reads catalog data (onboarding is school search, Canvas login, Gradescope choice, reminders, per-course setup) — CLAUDE.md "What the app does" → Onboarding

### Inferences
- Ranked by fit: (1) planner tie-breaks and the add sheet (a muted workload/quality line under a suggestion, or a late sort key when "+N%" ties); (2) a per-semester "≈ workload" line on the road or semester sheet, computed by the app and marked with "≈"; (3) `ask` answering "how hard is CIS 2620" or "who teaches section 002" from a server-added block; (4) seat status only during registration windows, for planned next-term courses; (5) dashboard/onboarding: no clear use.
- Instructor ratings matter only once a section (hence instructor) is known; for planned future terms Penn Labs lists sections only for terms already published (`courses` list "only includes courses with sections" — [02-public-data-penn-labs.md item 4](docs/research/degree-progress/02-public-data-penn-labs.md)), so instructor data for terms beyond next is unavailable.

### Gaps
- No user-facing request for ratings is recorded in the repo; whether the owners want them at all is unknown.
- Whether ratings would change the planner's output materially (how often candidates tie after coverage ratio) has not been measured; the dry-run fixture is synthetic.

## (c) Constraints any new use must respect

### Takeaway
Review data is public course-level data with no student in it, so the privacy promises are easy to keep if only course codes leave the server (as today) and nothing student-specific is sent to Penn Labs. The harder constraints are the degree screens' copy rules (no verdict words, never "recommended", app estimates carry "≈", Penn's numbers never altered), the deliberate past exclusion of review scores, an unresolved data licence, and the fact that only GitHub runners (and deployed functions) can reach Penn Labs.

### Cited Findings
**Privacy.**
- Plan with AI and the planner: "our server checks that the course exists by asking Penn Labs' public course catalogue (penncoursereview.com) for that course code alone; nothing about you goes with it"; and since 2026-11-16 "the server asks Penn Labs' catalogue and Penn's public CIS elective list for course, subject and requirement-attribute codes, and nothing about you goes with them" — [docs/PRIVACY.md, "Degree progress" → Plan with AI](docs/PRIVACY.md) (lines ~183-216)
- Degree data stays on the phone except inside "plan with ai" (and since 2026-11-27 "plan the rest" / "check with the planner") — [PRIVACY.md:178-205](docs/PRIVACY.md)
- Searching programs runs on the phone; "what you type there is sent to no one" — [PRIVACY.md "Searching programs"](docs/PRIVACY.md)
- `docs/PRIVACY.md` must change in the same commit as any behaviour it describes — CLAUDE.md intro ("Privacy posture")
- The student's own data (grades, completions, submission state, work list, name, cookies) never leaves the phone; course material is pooled — CLAUDE.md "Privacy posture"

**Storage tiers.**
- Three tiers: SwiftData ledger (the student's record, never deletes), App Group `UserDefaults` (preferences), Keychain (credentials) — CLAUDE.md Architecture "Three storage tiers"
- New SwiftData models go in their own store file, never the ledger's schema (the `AppliedFactStore` precedent) — CLAUDE.md Traps "A new SwiftData model goes in its own store file"
- Course catalog data on the phone lives inside `CourseKnowledgeBase` (persisted JSON), decoded leniently — [CourseCatalogEntry.swift:110-118](LowHangingFruitKit/Sources/LowHangingFruitKit/Models/CourseCatalogEntry.swift); degree data lives in `degree-audit.json` / `degree-plan.json` — CLAUDE.md "What the app does" → Degree

**Penn's numbers and app estimates.**
- "Penn's number in the middle of the ring never changes, and nothing planned is called met. The percent is this app's estimate, which is why it carries '≈'" — CLAUDE.md, Degree → "Planned progress"
- "There is no combined percent, on purpose ... a test keeps the word 'average' out of the screen" — CLAUDE.md, Degree → "Both degrees"; enforced at [DegreeCopyTests.swift:117](LowHangingFruitKit/Tests/LowHangingFruitKitTests/DegreeCopyTests.swift)
- Banned words in every degree view (`DegreeProgressView`, `DegreeWhatIfSheet`, `DegreePlanView`, `DegreeSemesterTable`, `DegreeAdvisorView`, `DegreeRoadView`, `DegreeSemesterSheet`): `"graduate"`, `"on track"`, `"eligible"` (substring, lowercased) — [DegreeCopyTests.swift:11, 22-30](LowHangingFruitKit/Tests/LowHangingFruitKitTests/DegreeCopyTests.swift)
- `"recommended` is banned in the table and add sheet — [DegreeCopyTests.swift:252-262](LowHangingFruitKit/Tests/LowHangingFruitKitTests/DegreeCopyTests.swift); "the screen never says 'recommended' (a test holds that)" — CLAUDE.md, Degree → "Guided planning"
- `"counts in both"` and `"average"` are banned in progress/road sources — [DegreeCopyTests.swift:115-117](LowHangingFruitKit/Tests/LowHangingFruitKitTests/DegreeCopyTests.swift)
- Copy rule: "the least text that works", lowercase, no explanatory sentences — CLAUDE.md, Profile → "Copy rule (2026-10-10, Marco)"
- Owner history: "no course recommendations" was the original rule; Olisa reversed it on 2026-11-13 for degree-contributing courses only ("every course offered is one Penn itself lists for an open requirement") — CLAUDE.md, Degree → "Plan" and "Guided planning"

**Backend contract and network.**
- `backend/PROTOCOL.md` is the contract both sides are written against; wire additions must be optional so older phones ignore them (the `room` precedent: "an older phone ignores the key") — [catalog.ts:858-862](backend/supabase/functions/_shared/catalog.ts); [PROTOCOL.md](backend/PROTOCOL.md)
- The cloud session's network reached no Penn or Penn Labs host (`getaddrinfo ENOTFOUND ... penncoursereview.com`); live reads are done on GitHub runners ([RUN]) — [SOURCES.md "Read this first"](docs/research/degree-data/SOURCES.md) (lines ~104-131); [penn-catalog.yml:1-8](.github/workflows/penn-catalog.yml)
- Deploying a function is a production change needing a person's go — CLAUDE.md ask section, Branches (`penn-data` pin moves are "a deploy and needs a person's go")
- Backend requests carry `X-Smooth-Version` and functions can refuse builds below the floor (relevant if a new endpoint is added) — CLAUDE.md "Update gate"

**Licence and access.**
- Penn Labs code is MIT; "It says nothing about the data ... treat data reuse as unresolved and ask Penn Labs / Penn" — [docs/research/degree-progress/02-public-data-penn-labs.md item 1](docs/research/degree-progress/02-public-data-penn-labs.md)
- "Terms: code is MIT; no data licence is stated. Unresolved." — [SOURCES.md S03](docs/research/degree-data/SOURCES.md); "a data licence from Penn Labs" listed under "What no source provides" item 10 — [SOURCES.md](docs/research/degree-data/SOURCES.md)
- Review endpoints proper (`review/urls.py`: `course/<code>`, `course_plots/`, `instructor/`, `department/`, `autocomplete`) are decorated `IsAuthenticated` (read from Penn Labs' source), so likely need a Penn Labs login; the aggregate scores on the course API need none — [02-public-data-penn-labs.md item 4](docs/research/degree-progress/02-public-data-penn-labs.md); [SOURCES.md S13](docs/research/degree-data/SOURCES.md)

### Inferences
- A course rating shown on a degree screen is a third-party figure, not Penn's audit and not the app's estimate; it should be labelled with its source ("penn course review") and kept visually separate from Penn's numbers. It must not be blended into the "+N%" figure or the rings (that would turn a requirement estimate into a preference score).
- Words like "easy", "best" or "recommended" on a degree view risk the copy tests or their spirit; neutral labels (e.g. "work 2.7 · quality 2.6") fit the copy rule better.
- If ratings ever feed the planner, the PRIVACY.md text needs no new outbound data (only codes go to Penn Labs) but should say ratings shape the plan's order.
- Using ratings in `ask` is a pooled, public, course-level fact and fits the "course material is pooled server-side" posture; it changes the cached prefix once per update.

### Gaps
- No written decision explains *why* review scores were excluded in 2026-09 beyond "out of scope for this table on purpose" (PROTOCOL.md) and "Penn Labs' own aggregated ... not the registrar's" (migration). Whether the owners object to them on product or licensing grounds is not recorded.
- Penn Labs' rate limits and terms for anonymous API use are not recorded anywhere in the repo.

## What the earlier degree-data research concluded about Penn Labs (SOURCES S03, S13, DESIGN.md)

### Takeaway
The degree-data inventory treats Penn Labs (S03) as a secondary mirror of Penn's OpenData, the only attribute index reachable from a runner, and recommends serving course facts as generated JSON on the `penn-data` orphan branch with weekly (daily in registration weeks) refresh; ratings (S13) were judged useful only for ranking equal choices.

### Cited Findings
- S03 endpoints: `/{semester}/courses/` (list), `/{semester}/courses/{SUBJ-NUM}/` (detail), `/{semester}/search/courses/?attributes=WUGE`, `/attributes/`, `/restrictions/`, `/{semester}/search/sections/`, `/{semester}/pre-ngss-requirements/`; semester `2027A` style, `current` or `all`; OpenAPI at `/api/openapi/` (not fetched) — [SOURCES.md S03](docs/research/degree-data/SOURCES.md)
- S03 real shape ([RUN] 2026-11-16): the 2027A list is 3,462 courses, 3,987,675 bytes; `/attributes/` holds 870 records; `prerequisites` was `""` for BEPP 2500 and CIS 4000; "Courses only appear in a semester in which they have sections"; authority "secondary (a mirror) ... Lags the registrar by Penn Labs' import schedule" — [SOURCES.md S03](docs/research/degree-data/SOURCES.md)
- `all` returns the most recent row per `full_code` and is commented "Only used for Penn Degree Plan"; Penn Labs keeps one Course row per (course, semester), so history means querying each past semester — [02-public-data-penn-labs.md item 4](docs/research/degree-progress/02-public-data-penn-labs.md)
- S06 (Penn OpenData) is what S03 mirrors; it needs OAuth client credentials from Penn ISC that Smooth does not have — [SOURCES.md S06](docs/research/degree-data/SOURCES.md)
- S13: "Ratings (`course_quality`, `difficulty`, `work_required`) ride on S03 for free; the review endpoints proper need a Penn Labs login. Not needed for rules; useful only for ranking equal choices." — [SOURCES.md S13](docs/research/degree-data/SOURCES.md)
- DESIGN.md recommendation: three layers; layer 1 "Course facts" (code, title, CU, attributes, cross-lists, seasons offered, grade modes, level restriction; attribute index; CIS list; crosswalk) from S03/S02/S07, changing "every term, some weekly", stored as "Generated JSON on an orphan branch `penn-data`, fetched by the function and cached per isolate" — [DESIGN.md:130-140](docs/research/degree-data/DESIGN.md)
- Why files on a branch: public data, no student data, PR diffs show changes, GitHub web UI can revert from a phone, no service credential leaves Supabase, no deploy needed; "Move layer 1 to Postgres only if a real need for queries appears (for example, the phone asking 'what carries WUGE this fall' directly)" — [DESIGN.md:141-150](docs/research/degree-data/DESIGN.md)
- Planned refresh workflow `penn-data-courses`: Penn Labs `/attributes/`, per-semester lists for the last nine terms, attribute searches; "weekly; daily in advance-registration weeks"; each run ends in a PR against `penn-data` a person merges — [DESIGN.md:540-547](docs/research/degree-data/DESIGN.md)
- `catalog.ts` (planner) was to shrink to reading `courses/{year}.json` from `penn-data` with live Penn Labs fallback, giving offered seasons from three years of terms — [DESIGN.md:528-532](docs/research/degree-data/DESIGN.md)
- Only the program-pack half (layer 2) is built: `penn-data` holds `packs/<CODE>.json`, read at a pinned commit `PENN_DATA_REF = "94f31d7f..."` from `raw.githubusercontent.com` — [packData.ts:5-20](backend/supabase/functions/_shared/degreePlanner/packData.ts); CLAUDE.md Branches `penn-data`
- "What no source provides": structured prerequisites (Penn Labs' field mostly empty), a typical-offering pattern (inferable only from past terms) — [SOURCES.md "What no source provides" items 1-2](docs/research/degree-data/SOURCES.md)

### Inferences
- The course-facts layer (layer 1) that DESIGN.md planned is the natural vehicle for semester-stable review aggregates: it is public, per course, already scheduled weekly on a runner, and reviewable by PR. Ratings would add a few fields per course to the same generated JSON.
- Because the planner already downloads the full per-semester list (which carries the aggregates), retaining them in the snapshot costs no extra request.

### Gaps
- `penn-data-courses` (layer 1) has not been built; no `courses/*.json` exists on `penn-data` per the repo's notes.
- No measurement of how much the aggregates change between Penn Labs imports.

## Proposed organization of each kind of data and refresh cadence

### Takeaway
Split by volatility: semester-stable aggregates (course quality, difficulty, work required, instructor quality) go in generated JSON on `penn-data` (layer 1) read by functions; per-term section facts (sections, instructors, rooms) stay in `catalog_courses`'s jsonb; volatile seat status is fetched live and briefly cached, and only for the next term during registration windows. The phone receives any of it only as optional keys on existing wires.

### Cited Findings (the facts the proposal rests on)
- `catalog_courses` is keyed by `catalog_code` alone and refetches when stale (7 days) or when the stored semester is not the in-session one — [20260907120000_catalog.sql](backend/supabase/migrations/20260907120000_catalog.sql); [db.ts:577-589](backend/supabase/functions/_shared/db.ts)
- Semester codes: `A` spring, `B` summer, `C` fall; boundaries May 20/21 and Aug 15/16 in New York — [catalog.ts:474-517](backend/supabase/functions/_shared/catalog.ts)
- Planner reads current, next fall/spring and latest summer; pick verification reads this, next, and both a year back — [degreePlanner/catalog.ts:67-85](backend/supabase/functions/_shared/degreePlanner/catalog.ts); [pennCourses.ts:35-48](backend/supabase/functions/_shared/pennCourses.ts)
- Penn Labs' `current` flips to the registration term in advance-registration season (observed ~2026-10-15) — [catalog.ts:483-490](backend/supabase/functions/_shared/catalog.ts)
- `penn-data` packs are read at a pinned commit; moving the pin is a deploy needing a person's go — [packData.ts:5-20](backend/supabase/functions/_shared/degreePlanner/packData.ts); CLAUDE.md Branches
- Wire additions to `CatalogEntryWire` are tolerated by older phones (lenient decode) — [CourseCatalogEntry.swift:110-118](LowHangingFruitKit/Sources/LowHangingFruitKit/Models/CourseCatalogEntry.swift)

### Inferences (the proposal)
1. **Course-level review aggregates** (`course_quality`, `difficulty`, `work_required`, `instructor_quality`, maybe `recommendation_score`, `num_sections`): a runner workflow (the planned `penn-data-courses`) writes `courses/<semester>.json` (or one per subject) to `penn-data`, keyed by code, carrying the aggregates beside title/CU/attributes. Cadence: weekly, plus after Penn Labs imports a new term's reviews (typically after each term ends: January for C, June for A). Readers: the planner (late tie-break, explanation), `degree-advisor` (to label suggestions), optionally `ask` (a sorted, byte-stable line in COURSE STRUCTURE). Fallback: the live list the planner already downloads. Keep `catalog_courses` free of them unless the owners lift the exclusion, because that table's no-column rule is pinned by a test.
2. **Instructor-level ratings**: key by Penn Labs instructor id (present in the payload, dropped today) plus name; useful only for the in-session and next published term; same `penn-data` file or a sibling `instructors/<semester>.json`.
3. **Section facts for enrolled courses** (sections, meetings, rooms, instructors): stay where they are, in `catalog_courses.components`, refreshed by `sync` within 7 days and on semester change. If the phone needs instructors, add an optional `instructors` key to `CatalogEntryMeetingWire`/`CatalogEntryComponentWire` (the `room` precedent).
4. **Planned-course sections for the next term**: `catalog_courses` cannot hold two semesters per code (primary key), so either a new table keyed `(catalog_code, semester)` or reads through the planner's per-isolate cache using `nextSemester(...)`. A table is only worth it if the phone needs it outside a planner run.
5. **Seat status** (`status`, `capacity`, `registration_volume`): never in `penn-data` (it would be stale in a PR workflow) and not in `catalog_courses` (7-day freshness). Fetch live from a function per request with a short cache (minutes), only for next-term planned courses, only in registration windows (roughly mid-October to late November for `A`, March–April for `C`; not stated in the repo, to be confirmed against Penn's calendar). Course codes only leave the server, so `docs/PRIVACY.md`'s existing "course code alone" sentence covers it.
6. **Phone side**: no new SwiftData; optional fields on `AdviceCourse` (add sheet) and `CourseCatalogEntry`, persisted inside the existing JSON files (`degree-plan.json` summary or `CourseKnowledgeBase`), never in the ledger, defaults or Keychain.
7. **Display**: a muted, lowercase line labelled with the source, numbers to one decimal, no "≈" (it is not the app's estimate) and no verdict words; any app-computed sum (a term's total workload) carries "≈".

### Gaps
- Penn Labs' review import schedule and the registration calendar dates are not in the repo.
- Whether the `/{semester}/search/sections/` endpoint returns seat status for many sections in one call (cheaper than per-course detail) is not recorded; S03 lists the endpoint only.
- Rate-limit behaviour of Penn Labs under the planner's 4 MB-per-semester list reads has not been measured beyond the dry run ("read 2,218 courses in 7.7 s", SOURCES.md S03).
