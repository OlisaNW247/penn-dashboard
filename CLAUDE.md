# LHF (Low Hanging Fruit), shipped as **Smooth**

## Start here: every session reads this file, and updates it before it ends

This file and `ROADMAP.md` are the project's memory. Sessions don't remember
each other; these two files are how the next one knows what this one did.

**At the start of a session:** read this file top to bottom, then
`ROADMAP.md`. Treat both as claims to re-check rather than facts: when a
line here disagrees with the code, the code wins, and fixing the line is
part of the job. The release number below has been stale before.

**Before a session ends (or before the last commit of a piece of work),
update them.** What goes where:

| Changed | Update |
|---|---|
| What the app does (a screen, a setting, a feature added or removed) | **What the app does**, below, and **Done recently** in `ROADMAP.md` |
| The test count after a verified run | **Test baseline** (count, date, branch, how it was run) |
| A new or merged branch; a new ship line | **Branches** |
| A bug that looked like something else, or a fix whose wrong version was tempting | a new entry in **Traps that have already bitten** |
| Something still unverified on a device, or known broken | **Known gaps**, and **Now** in `ROADMAP.md` if it blocks a release |
| A privacy-relevant behaviour (what leaves the phone, how to delete it) | the intro below **and** `docs/PRIVACY.md`, in the same commit |
| A plan, idea, or experiment set aside | `ROADMAP.md` (**Next**, **Later**, or **Tried and parked**) |

Keep the register: prose that says *why*, dated when a fact can go stale
(`2026-09-24`, never "yesterday"). Replace a stale line; don't append a
contradiction beside it. Commit these files with the change they describe,
not in a separate "docs" commit later.

---

A personal academic dashboard for college students. It reads the student's
own **Canvas** (calendar feed plus their signed-in session) and
**Gradescope**, merges them into one chronological "what's due" list, and
sends local reminders. (It tracked grades too until the owner took Grade
Watcher out of the app on 2026-10-18; the grade fetch still runs, for the
reasons under "What the app does".) SwiftUI, iPhone-first, and it also builds
for macOS from the same source. The user-facing name is **Smooth** (since
2026-09-12; it was **Locust** from 2026-09-09). Display names and copy only:
bundle ids, module names, App Group names and defaults keys keep their LHF
names.

**Schools.** As of 2026-10-28 onboarding searches 220 curated US university
Canvas sites locally, ranked by name and aliases with bounded typo matching.
Specialized live-directory programs are excluded. Any other HTTPS Canvas
address can be entered manually. Catalog sources and limitations live in
`docs/canvas-directory/`; authenticated support is not proven for all sites. Everything
server-side is Penn-only for now: pooled course materials, the server path
of ask, the announcement AI assist, and "stay signed in" (PennKey).
Non-Penn installs run fully on-device (apart from the one anonymous
per-school count below, since 2026-11-22), because the backend keys course
material by numeric Canvas course id, and two schools' ids would collide.

**Privacy posture; say it this way.** "The student's own data stays
on-device; course material is pooled server-side; ask has an on-device
fallback." Grades, completions, submission state, the work list, the
student's name, and Canvas/Gradescope cookies never leave the phone. Since
2026-11-02 (blind) a question to the tree also carries the earlier turns
of the conversation on screen (the last three exchanges, the student's
words and the answers shown, dropped when the screen closes, stored by
nobody), so "you missed that" and "what about that class" mean something
to the model; `docs/PRIVACY.md` says so. The
one exception, since 2026-10-22: a student who pairs the Chrome extension
shares completions, due-date edits, their own tasks and the work list
with their own laptop **end-to-end encrypted** (AES-256-GCM, a key that
goes from the laptop's screen to the phone's camera and never to the
server); the server stores ciphertext it cannot read. Name, reminder
settings and grades are never in it. Backend requests carry the app's
marketing version (`X-Smooth-Version`, since 2026-10-27) so the server can
refuse builds below the update floor; it is the same for every copy of a
release. The feedback card and Profile row (3.3.0) open a
Google Form in Safari; the app adds nothing to the link. The
PennKey password is saved automatically (since 2026-10-23) after a verified
Penn Canvas sign-in inside the app's own login page, with a one-line
disclosure above that page; it stays in this phone's Keychain
(this-device-only, never synced) and only ever goes to Penn's login page. Since 2026-11-04 (written, not
deployed) the pooled course material is also read once per revision by a
model on the server for course-level "facts"; they belong to the class,
carry no user id, and a student's AI-assist switch does not stop them
(`docs/PRIVACY.md` says so). The phone also reads Canvas's own structured
endpoints (Planner, module completion, section dates) with the student's
session and keeps the results on the phone. Since 2026-11-10 (built, never
on a phone or against Canvas) a student with the agent connection on also
polls their agent's open drafts, keeps a content-free list of them in
`UserDefaults.lhf` (`agentDraftsCacheV1`), tells the server when a draft
was seen, declined, submitted or failed, and submits a draft to Canvas from
the phone with their own session; the server never sees the session and
Since 2026-11-10 (`v12`; first read on a device the same day, Olisa's iPhone 17, a Debug build of `d2f37a0`; **switched off on 2026-11-12**, `FeatureFlags.degreeProgress = false`, so while it is off none of this runs) a
Penn install can show the student's degree audit by running Penn's own
Path@Penn page in a hidden WebView (`PathPortal`), signed in with the same
saved PennKey, and asking that page for the audit through allowlisted
scripts. The audit is kept on the phone (`degree-audit.json`); nothing is
stored in the Keychain for it. The page's sign-in token, Penn's id for the
student, the name, the pronoun, the rendered audit and any sentence about a
GPA or grades never cross from the page into the app, and nothing about the
degree goes to the laptop or the tree. **Since 2026-11-14 (`degree-progress`
only, the owner's call: "don't mind saving user degree data to the server")
there is one way degree data reaches the server: the degree screen's "plan
with ai" chat.** Each message the student sends there carries a text summary
of the audits on screen (degree and major codes and names, Penn's
requirements and their state, course codes and titles taken, registered and
planned by semester, the options Penn lists) and the chat's last turns to
the `degree-advisor` function, under the anonymous account, with no name,
id, grade or GPA. The function hands it to a model and stores none of it.
Nothing is sent until a message is sent, and the chat says so first
(`docs/PRIVACY.md` → "Degree progress" → "Plan with AI"). Since 2026-11-22 (`v12`, compiled on the runner, never
on a phone, not released) every install, at any school, sends **one
anonymous count**: after Canvas is connected, the school's Canvas host and
`new` or `existing`, once, with no id, to the poster-scan site, which keeps a
per-school daily tally (`docs/PRIVACY.md` → "One anonymous count: which
school"). It is the first thing a non-Penn install has ever sent, so "non-Penn
installs run fully on-device" now has that one exception. There is no
tracking and no third-party SDK; say "no tracking", not "no analytics", from
that build on. Don't say "everything is on-device" (untrue since
`assistant-ui`) or "no server" (untrue since the backend). `docs/PRIVACY.md`
is the student-facing version and must change in the same commit as any
behaviour it describes.

**The backend.** A small Supabase project (Postgres plus Edge Functions;
`backend/PROTOCOL.md` is the contract). Every Penn install talks to it
through an anonymous account created on first launch: no email, no
password, no name. Two things go through it:
- **Course materials.** Syllabus, course pages, modules, assignment
  descriptions and announcements are fetched from Canvas with the student's
  own login, then pooled per Canvas course so classmates share one copy.
  Since 2026-11-10 (blind) the PDFs an instructor links from an assignment's
  description are pooled too: at the end of a successful
  `refreshCourseKnowledge`, `attachmentPass` (`AppState+AssignmentAttachments.swift`;
  planning in `AssignmentAttachmentPlanner.swift`, fetching in
  `CanvasFilesClient.swift`, the document in `AssignmentAttachmentRunner.swift`)
  reads each linked file id from open or just-past assignments, fetches PDFs
  under 10 MB and uploads them as `file` documents, the shape the Chrome
  extension makes. The student's own uploads and submissions are never read.
  Sync is automatic: after Canvas connects, then on the refresh loop with
  hourly staleness. There is no manual sync. Since 2026-10-02 (`v8`, not
  yet verified on a device) the same sync also reads **Ed Discussion** for
  any class whose Canvas site has an Ed tool: the app performs the tool's
  LTI launch in a hidden WebView (with the Keychain's Canvas cookies
  injected first, or the launch bounces to Penn WebLogin), reads Ed's
  session token out of the landed page's `localStorage` (since
  2026-10-09; Ed keeps no session cookie) into the Keychain
  (`EdSessionTokenStore`, with any Ed cookies in
  `SessionCookieStore.Service.ed` as a fallback), reads the board with
  `EdClient` (`x-token`), and keeps only announcements, pinned threads
  and staff posts (`EdThreadFilter`) as documents of kind `ed`. Student,
  private and anonymous posts never leave the phone; no author is ever
  named. `docs/ED_DISCUSSION.md` is the design record;
  `FeatureFlags.edDiscussion` is the kill switch.
- **ask** ("the tree"). Questions go to the backend with the on-device
  context document and matched excerpts, and are answered by a model via
  OpenRouter under LHF's own key (see the ask section below). The
  Announcement Watcher's AI assist is routed the same way, only for
  announcements that an on-device gate judges could carry a task, and
  (since 2026-10-23, on `fix/megaphone-every-class`) for at most six
  instructor/TA Ed posts a day, judged only for whether they still matter.
  Each answer also carries a short "until when this matters" note, which
  the phone keeps and the server does not. Since
  2026-10-18 that covers Ed announcements and pinned posts too (title and
  body, no author, once each, never for a hidden class), under the same
  switch and the same gate; the text is what the pool already holds. (For
  one day, 2026-10-19, the Canvas loop also read plain staff posts; the
  merge of 2026-10-20 kept Marco's Ed pass, which does not.) It is on by
  default, and a student can turn it off under Profile → notifications,
  which `docs/PRIVACY.md` promises. Neither questions nor answers are
  stored, only per-user daily request counts and token totals.

Disconnecting Canvas deletes the student's enrollment/usage rows and
anonymous account from the backend. Since 2026-09-24 there is no separate
delete button; the disconnect confirmation says so. Offline, over quota, or
with the backend unreachable, ask answers on-device:
`OnDeviceAssistantResponder` computes exact answers from the dashboard's
items, retrieves policy and content answers from synced course materials
(`CourseKnowledgeCollector` → `CourseKnowledgeStore`), and on iOS 26 /
macOS 26 Apple Intelligence devices rephrases via Apple's on-device model
(`OnDeviceLanguageModel`). A twelfth function, `degree-advisor`, is in the tree on `degree-progress` and **live since 2026-11-14 at about 17:49 UTC** (version 1 from `b5b0762`; **version 2 since about 18:40 UTC the same day, from `1b92d58`**, the what-if round trip, both at Olisa's go **version 5 since 2026-11-15 about 17:35 UTC, from `d2e0a49`**, the picks, at his go (versions 3 and 4 were not deployed from this session; `ask` read 24 and `sync` 31 at the same moment); **version 6 since 2026-11-15 about 18:20 UTC, from `335ec9a`**, the rounds, at his go; **version 7 since 2026-11-16, from `4083bc0`**, the deterministic planner, at his go; **version 9 since later on 2026-11-16, from `9c45e21`**, area lists, the best case and no MBA courses, at his go (version 8 was not deployed from this session; `ask` read 25 and `sync` 32 at the same moment); **version 10 since 2026-11-26 about 21:56 UTC, from `2b8a3a9`**, the corrected policy and Penn's program packs, at his go (`ask` 25 and `sync` 32 unchanged); **version 11 since 2026-11-26 about 22:49 UTC, from `7f93bcc`**, registered courses counted as load and `slotIds` on scheduled courses, at his go (`ask` 25 and `sync` 32 unchanged); **version 12 since 2026-11-27 about 03:10 UTC, from `b31ec3f`**, only a granted plan drawn, advisor questions and answers, at his go (`ask` 25 and `sync` 32 unchanged); **version 13 since 2026-11-27 about 03:35 UTC, from `32ac695`**, per-degree coverage and the by-target figures, at his go (`ask` 25 and `sync` 32 unchanged); Degree → Plan with AI); only a `degree-progress` build calls it.
Beside it (it is not counted in what follows, which is `v13`'s own count), fifteen Edge Functions are in
`backend/supabase/functions/`, fourteen deployed and one written and
**not deployed**, **`sweeper-wake`** (2026-11-18, `claude/sweeper-build-0a4dd0`:
the Sweeper's wake-up clock, `backend/PROTOCOL.md` → "The Sweeper wake";
it holds, per install, an APNs device token and at most 24 wake minutes and
nothing else, sends one silent push per due minute from a `pg_cron` tick,
needs the `LHF_APNS_*` secrets from Olisa's key and the `pg_cron` / `pg_net`
extensions and two Vault secrets on the project before it can run; deploy
with `node backend/scripts/deploy-sweeper.mjs` at Marco's go, never from a
session): `ask`,
`ask-canary`, `delete-account`, `device-sync`, `discover-websites`,
`extract-announcement`, **`extract-facts`** (2026-11-05), `extract-profile`,
`map-categories`, `pair`, `sync`; and the three of the v11 agent connection,
**live since 2026-11-08 about 03:00 UTC (the night of 2026-11-08 US
Eastern), at Olisa's go relayed by Marco; redeployed 2026-11-10 about
06:30 UTC at Marco's "Yes, deploy" as `agent-auth` v5, `mcp` v3,
`agent-snapshot` v3 with migrations `20261109090000_agent_hardening.sql`
and `20261109100000_agent_drafts.sql` applied (rate limits, sweeper,
approve and deny bound to lookup, the drafts backend, the assignment
context)**; then **`agent-auth` v6 and `mcp` v4 on 2026-11-10 about 07:45 UTC at
Marco's "Yes, deploy"** (the sign-in page's "Connected to Smooth, returning
to <agent>" state before the redirect, and explicit annotation hints on every
read tool; no migration; the 14-step `agent-e2e.mjs` probe, drafts included,
passed on them); then **`mcp` v5 about 19:00 UTC the same day** (each attachment
listed once in `get_assignment`); then **`agent-auth` v8, `mcp` v7, `agent-snapshot` v5 about
20:40 UTC with migration `20261110090000_agent_uploads.sql`** (files from an
agent in checksummed 16 KB chunks or by one signed PUT, after claude.ai
refused to transcribe a 57,000-character base64 PDF; the probe's upload leg
passed on production with 100 KB chunked, one chunk resent, and 50 KB PUT) ; then, after the v11 test sessions, **`agent-auth` v12, `mcp` v11,
`agent-snapshot` v8 and `delete-account` v15 on 2026-11-11 about 23:05 UTC at
Marco's "Yes, deploy"** (the three serious findings of
`docs/V11_TEST_BACKEND_2026-11-11.md`: account deletion now removes draft
files and uploads, stray staged objects are swept, file names and mime types
checked), with the front redeployed carrying `CLIENT_IP_SECRET` and the
matching `LHF_FRONT_CLIENT_IP_SECRET` set on Supabase (the value is in
`~/lhf-bench/front-client-ip.secret`, mode 600, never printed), so the
sign-in rate limits are per student address again; then **`agent-auth` v17, `mcp` v16,
`agent-snapshot` v13 and `delete-account` v20 on 2026-11-16 about 02:48 UTC at
Marco's "Yes, deploy", from `claude/agent-debug-998a30` `afa64bb` (the sliding
chunked-upload expiry, Traps; the 14-step probe passed at 02:50 UTC); proven by a bucket keyed
by the dev Mac's own address filling to 64 from the test session's 61-hit
probe plus the deploy checks, which is why the probe's authorize step read
429 from this Mac until the hour was up (`node backend/scripts/deploy-agent.mjs --public-base
https://smooth-agent.vercel.app/functions/v1`): `agent-auth` (our own OAuth
authorization server, the phone approves each connection), `mcp` (the
remote MCP server Claude connects to) and `agent-snapshot` (the opted-in
student's work list), from `agent/connection-v11`, `backend/PROTOCOL.md` →
"The agent connection". The first two run with `verify_jwt = false`
(`config.toml`, `deploy-function.mjs`). Their public face is **the
connector front, `https://smooth-agent.vercel.app`** (a Vercel Edge
Function under Marco's account, `backend/connector-front/`), which serves
the root OAuth discovery documents Claude needs and forwards to the two
functions; `LHF_AGENT_PUBLIC_BASE` names it, so the issuer and MCP URL are
`https://smooth-agent.vercel.app/functions/v1/agent-auth` and `.../mcp`. Marco's claude.ai signed in against production on 2026-11-09.
Written on `claude/v11-backend-645aa0` on 2026-11-10 and **not deployed**:
the sign-in page's "Connected to Smooth" state and explicit annotation
hints on the read tools (`agent-auth`, `mcp`; no migration). `extract-facts` (written 2026-11-04 on
`v10`, **live since 2026-11-05 01:20-01:45 UTC**, the evening of
2026-11-04 US Eastern; version 1, with the `sync` that serves its facts at
version 17 and migration `20261104090000_course_facts.sql` applied; the
prompt's round 4, the stale-document rule, is live since 2026-11-05 21:13 UTC
as `extract-facts` v5 and `sync` v21) reads each pooled course document once per
revision with Claude Haiku 5.5 and stores the course-level changes it states
in `course_facts` (a cancelled item, a new date, a new task, each with a
quote); the manifest serves them to every enrolled classmate. No user id is
in any fact (see "Facts and structured sources" under Architecture). `pair` and
`device-sync` (the Chrome extension's pairing and encrypted sync) and the
`20261022090000_chrome_extension.sql` migration went live on 2026-10-22
with Olisa's go (`sync` v11, `delete-account` v6); `extract-profile` v8
and `discover-websites` v4 followed on 2026-10-23, also at his go, so
every function that resolves a caller now knows a paired laptop. `sync` v12 (the
window-kind rules of `docs/ANNOUNCEMENTS_FOR_ASK_PLAN.md` Phase 2) went
live on 2026-10-23 at Olisa's go, about 16:00 UTC; before it the pool held
40 live announcement documents, every one from spring 2026, and 97 Ed.
`sync` v13 went live on 2026-10-27 at about 14:22 UTC, at Olisa's go: v12's
own source (`a2e2b1b`) plus the NUL guard in `validateDocuments`, deployed
from a worktree on purpose so that `v8`'s undeployed `sync` changes (the
server exam dates) did not ride along. `sync` v14 and `discover-websites` v5
followed the same day at Olisa's go, with migration
`20261027150000_server_collector.sql`, from the same v12 base plus both
patches (exam dates still left out): crawled website rows are stamped
`collector = 'server'` and no client's complete-set report retires them.

**Visual language.** Marco's Smooth design: a white paper ground with
tomato/marigold/lemon/teal/cobalt/grape accents, an "after sunset" dark
mode, the S app mark, and bundled type registered at runtime by
`SmoothFontRegistry` (`RedesignTokens.swift`):
- Satoshi (Fontshare FFL).
- Inter, Familjen Grotesk, Space Mono and Atkinson Hyperlegible Next (all
  SIL OFL, licence files beside them in `Resources/`).
- The class code on a card and on the draft review sheet is Atkinson
  Hyperlegible Next SemiBold (`Font.lhfCourseCode`, 10pt +0.9 on the card,
  11pt on the sheet) since 2026-11-12, Marco's pick (option B of
  `docs/FONT_RESEARCH_2026-11-11.md`; Space Mono Bold at 9.5pt read as "like
  Claude"). The variable file `AtkinsonHyperlegibleNext-Variable.ttf`, from
  google/fonts; its SemiBold instance resolves as
  `AtkinsonHyperlegibleNext-SemiBold`. The "NEW" tag, the due value and
  "late"/"in class" stay Space Mono.
- Roobert SemiBold for the dashboard title: a commercial face from
  Displaay, cleared for shipping on 2026-09-15 under a personal agreement
  Olisa holds. There is deliberately no licence file in the repo; the
  agreement is Olisa's to produce if it is ever asked for. **Found
  2026-11-11 by the font research:** the bundled files are Displaay's
  trial build (PostScript name `RoobertTRIAL-SemiBold`, which
  `RedesignTokens.swift` asks for by name), and Displaay's licence says
  trial fonts are not for public-facing projects. Whether Olisa's
  agreement covers that file is his to confirm
  (`docs/NOTE_FOR_OLISA_2026-11-11.md`); if not, the licensed file replaces
  it and `lhfWordmark` / `lhfHeaderTitle` take the new name.
  `docs/FONT_RESEARCH_2026-11-11.md` (merged 2026-11-11) names the face that
  draws the class code (Space Mono Bold, 9.5pt, +1.1) and five shippable
  alternatives with renders; no font changed.

**Release state.** Live on the App Store: **3.5.0**, from Marco's `v11`
(stamped 3.5.0 (21) there and on `v13`); the `update-manifest` floor has
been **3.5.0** since 2026-11-24 06:49 UTC (`b755945`, the workflow's own
run; before it 3.4.1 from 2026-11-09, `4fdc5ac`), read from the manifest on
2026-11-26. The exact release time was not read (the iTunes lookup does not
answer the cloud container). **Since the merge of `v13` on 2026-11-26 `degree-progress` is stamped
3.5.0 (21) and contains that release's work** (Branches). What follows is
`v13`'s own account of the release, written on 2026-11-24 before it was
read as live here: The next release, **3.5.0 (21)**, is the release line `claude/ambassador-header` (`v11` merged with Olisa's `v12`) **without the agent connection**: Marco decided on 2026-11-17 that it stays on `v11` for later (`FeatureFlags.agentConnection = false` on `claude/v12-isolate-ab8b22`, `docs/V12_ISOLATION_2026-11-17.md`; the backend stays deployed). Everything else on the line ships ("keep all but agent", the same day). **Since 2026-11-18 the line also carries the Sweeper accuracy work**: `claude/v12-isolate-ab8b22` and then `claude/sweeper-build-0a4dd0` were fast-forwarded into it at Marco's "yes", so its tip is `b1a6aa8` (4254/421 green on that tree, unsigned iOS build green, Deno 942). **Since 2026-11-21 the line also carries `origin/v10` `d22ec49` (Olisa's
tree work of 2026-11-14 to 16: per-intent excerpt budgets, the weekly schedule
line, the student's own section, dated excerpt labels, the room on the wire,
the phone half of the Haiku switch) and `origin/v12` `8fc16c8` (his ambassador
playbook, uploads, feed stills, post results and pull to refresh of 2026-11-18
to 19), merged at Marco's "merge all of that into one" after the release
line was found to lack both (`f99e5f6`, `f9712b9`); the merged tree is 4325/434
green (Test baseline) and its unsigned iOS Debug build succeeded the same hour.** Between the 18th and the merges the line gained the
Sweeper's poller trace and the two poller fixes (`e22c3ef`, `93533d0`,
`890bd11`) and the buzz-only rule for unconfirmable work (`3b9d2c8`). The Debug build of `b1a6aa8` was installed on Marco's iPhone 17 Pro at about 23:30 UTC on 2026-11-18 by `scripts/build-to-phone.sh` (build and install succeeded; the launch was refused because the phone was locked), over the `v11` build `dec3c47`: the first build on a phone with the agent connection off and the first with any Sweeper accuracy code. Not pushed, not merged into `v11`, nothing deployed. **Since 2026-11-22 the line also carries `origin/v12`'s anonymous per-school install count** (`FeatureFlags.installCount = true`: one request per install after Canvas connects, the school's Canvas host and `new` or `existing`, no id; the Worker half is live; `docs/PRIVACY.md` → "One anonymous count: which school"; the App Store privacy label and the pasted review-notes line are Olisa's and Marco's to decide). Live on the App Store: **3.4.1 (build 20) since 2026-11-08
at 22:29 UTC** (public iTunes
lookup, read 2026-11-10), and the `update-manifest` floor is 3.4.1 (read the
same day; `sync` refused a 3.4.0 install with 426 at 03:49 UTC on 2026-11-10,
as designed). Before it, 3.4.0 (build 17), released 2026-10-28 at 21:43 UTC.
**3.4.1 (build 20) was archived from `v10` `c3a4feb` and uploaded at 16:39 EST (21:39
UTC) on 2026-11-07** ("Upload succeeded"; it supersedes build 19 (`5bc1a9f`,
15:38 EST the same day, before the sheet listed every post) and build 18
(`bd9d20c`, 2026-11-06, before the megaphone redesign and the final-exam
dedup); attach 20), after 3708/353 Swift, Deno 713 and
the iOS simulator build on the same tree, and after the facts backend was
redeployed from the same commit (`sync` v22, `extract-facts` v6, the
`finish_fact_extraction` migration applied). `sync` is at **v25 since 2026-11-10
about 08:00 UTC** (Marco's "Yes, deploy sync"; v24 was deployed on
2026-11-06 by someone else, without a note here): v24 plus the rule that a
client report listing no `file` ids cannot retire a course's file rows,
which the phone's assignment-PDF pass needs; a throwaway user's manifest
round trip passed on it. The Debug build of the same
tree is on Marco's iPhone 17 Pro since 14:06 EST the same day, over the 3.4.0
(17) store copy, so the App Group container is readable again. Marco created the 3.4.1 version
record (done; live 2026-11-08), attached build 20, pasted `docs/appstore/LISTING.md` → What's New in
3.4.1 and submits; the floor automation raises `update-manifest` six hours
after it is live. What 3.4.1 carries beyond 3.4.0 is listed in
`docs/appstore/CHECKLIST.md` → "3.4.1 (18) submission". Before 3.4.0: **3.3.0
(build 16)** (App Store id `6783911002`), released 2026-10-27 at 22:37 UTC per
the public iTunes lookup, read 2026-10-28. It still carries the launch crash recorded in
`docs/LAUNCH_CRASH_2026-10-26.md` (Known gaps) and the notification-tap
crash; **3.4.0 (17)** from `release/3.4.0` fixes both (it also carries the
onboarding work of PR #16; 3.3.1 was stamped but never uploaded). Before
it, **3.2.1 (build 15)**, released 2026-10-25 at 18:46 UTC, the build the
launch-day installs of 2026-10-26 got. Before it, **3.2.0 (build
14)**, live per Olisa on 2026-10-25. Before them, **3.1.0 (build
13)**, released 2026-10-21 at 19:07 UTC per the public iTunes lookup, read
2026-10-23
(`curl -s "https://itunes.apple.com/lookup?id=6783911002"`); before it,
3.0.0 (11) from about 2026-10-01 and 1.2.1 from 2026-09-04. This line has
been stale before, so re-check it rather than trust it. 3.1.0 (13) is the
release the owner asked to send straight to App Review on the evening of
2026-10-20: the Smooth Sweeper, the exam cards, the megaphone redesign,
Ed posts, the ask work and the sign-out fix, with Grade Watcher removed.
It was **archived from `1450fdc` and uploaded at 19:11 on 2026-10-20**
(`docs/appstore/CHECKLIST.md` → "3.1.0 submission"). To read the
released source, check out `1450fdc`, not the `v8` tip.
**3.2.0 (build 14): archived from `a9af3ad` on `fix/megaphone-every-class`
(PR #13: all of `v8` `fb3ed94` plus the megaphone, Ed and keep-check
work) and uploaded to App Store Connect at 18:18 EDT (22:18 UTC) on
2026-10-23** ("Upload succeeded"; the Release widget's AlarmKit link
checked weak first), at Marco's say. Attaching it to a 3.2.0 version and
submitting for review is Marco's step in App Store Connect. He did: on
2026-10-24 App Store Connect called 3.2.0 "previously approved" and its
train closed. Whether it is released yet is not recorded (the iTunes lookup
is unreachable from the cloud container). **3.2.1 (build 15)** is the same
release line plus the Smooth Sweeper settings and the takeover fix, stamped
3.2.0 (15) first; its export was refused at 20:52 EDT on 2026-10-24 because
the 3.2.0 train is closed, so it was restamped 3.2.1 (15) the same evening
(`4fe7a4f`), **archived from `4fe7a4f` and uploaded at 20:57 EDT
(00:57 UTC 2026-10-25)** ("Upload succeeded"; the widget's AlarmKit link
weak). Creating the 3.2.1 version record, attaching build 15 and
submitting are Olisa's steps in App Store Connect; whether done is not
recorded here yet (`docs/appstore/CHECKLIST.md`, top). The What's New in `LISTING.md` leaves out the AI
judgments and the server exam dates until `extract-announcement` and
a `sync` carrying them is deployed (v14 or later; v13 is the NUL guard
alone, see below) (`docs/appstore/CHECKLIST.md` → "3.2.0 (14)
submission"). PR #13 was not yet merged into `v8` at upload time; the
archived commit is reachable from the branch until it is.
**3.4.0 (build 17)** was **archived from `69efb63` on `release/3.4.0` (tree identical to `v8` `316bd28`, the merge of PR #16) and uploaded at 14:55 EDT (18:55 UTC) on 2026-10-28** ("Upload succeeded"), after 3399/327 Swift, 614 Deno and the signed iOS Debug build on the same tree. App Store Connect accepted build number 17, which confirms 14–16 were the only ones taken. Marco creates the 3.4.0 version record, attaches build 17, pastes the notes from `docs/appstore/LISTING.md` and submits with expedited review; the floor automation then raises `update-manifest` once 3.4.0 is live. 3.3.1 (17) was never uploaded. **3.3.0 (build 16)**, the feedback card and Profile row plus the hardened update lock, was **archived from `11a4381` on `claude/sharp-newton-qwv18v` and uploaded at 12:40 EDT (16:40 UTC) on 2026-10-27** ("Upload succeeded"), after 2933/264 green and the iOS Debug build on the same tree. Olisa created the 3.3.0 version record, attached build 16 and submitted it for review on 2026-10-27, per his word that day; it was approved and **released at 22:37 UTC on 2026-10-27** (public iTunes lookup, read 2026-10-28), so **3.3.0 (16) is what is live**. It carries neither the duplicate-category launch-crash fix nor the notification-tap crash fix: both ship in **3.4.0 (17)** from `release/3.4.0` (`docs/RELEASE_3.3.1_PLAN.md`, which also records the rename to 3.4.0), after PR #14 and PR #16 landed in `v8`. The live manifest has carried the feedback object (`2026-10-smoothie`) since the same day, checked against the sanitizer's rules; builds below 3.3.0 ignore it.
3.0.1 (12) was stamped on 2026-10-09 for the sign-out fix alone and never
archived. The `update-manifest` floor is **3.3.0** since 08:52 UTC on
2026-10-28 (`f133993`, the `update-floor` workflow's automatic run, about
ten hours after 3.3.0 went live rather than six). Before that it was 3.2.1
from 2026-10-27 (`9a49cc5`, the workflow's first real run, at Olisa's
word), 3.2.0 from 2026-10-25 (`feec931`) and 1.2.1 from 2026-09-09. Every
gated build below 3.3.0 shows the update wall, so until 3.4.0 is live every
student is held on the build with the launch crash. From here the workflow raises it on each
release (Update gate, below). Marco's
read of the public iTunes lookup on 2026-10-08
(`curl -s "https://itunes.apple.com/lookup?id=6783911002"`) put 3.0.0
(build 11) live since 2026-09-28 at 17:34 UTC, the date `v8`'s notes round to
"about 2026-10-01"; the floor then was 1.2.1, as now. Builds 7–9 of 3.0.0
were uploaded from `v5` and none was released (build 8 was rejected under
2.1(a), see Known gaps). Build 10 was uploaded 2026-09-16 at 9:54 AM,
from before stay-signed-in existed, and attached to that rejected
submission but never resubmitted. Build 11 is the first from `V7`
(uploaded 2026-09-27, with Olisa's session logic restored; see the
24-hour trap). App Store Connect refuses an upload whose build number is
not higher than every build it has seen, so check TestFlight → Builds
there, not this file, before picking the next one.

App Store Connect, as left on 2026-09-27 (re-check it): the app is
"Smooth For Students", team Stem Forward Co., whose Account Holder is
Olisa's Apple ID. The updated Apple Developer Program License Agreement
was accepted that day with Olisa's OK; until the Account Holder accepts a
new one, Apple blocks every submission. The iOS version record was
renamed 2.0.0 → 3.0.0, and its What's New and review notes were saved
(the notes as pasted are at the top of `docs/appstore/REVIEW_NOTES.md`).
Marco was finishing by hand: remove 3.0.0 from the old rejected
submission `067299d2…`, swap build 10 for 11, then Add for Review →
Submit. He did: it was approved and released automatically on 2026-09-28
(Release state, above). The `update-manifest` floor stayed at 1.2.1 until
2026-10-25 (see above). macOS 1.0 shows "Ready for
Distribution" there (reviewed 2026-08-30), whatever older docs say. On launch the app fetches a public update-policy file that can
require an update (`Update/`, below).

## What the app does

Screen by screen, as of 2026-10-20 on `v8` (Olisa's `v8` and Marco's
`v8-loud-alert-actions` merged; compiled green and on Olisa's phone, see
Test baseline).
Keep this current. It is the fastest way for a new session to know what exists.

- **Onboarding.** The animated opening story (`IntroView`: a stick
  figure stands, is buried in notifications, the storm gathers into the
  squiggle, and the figure relaxes; since 2026-11-21 the relaxed figure,
  `RelaxedStudent`, sits leaning back on one arm with a knee up and a leg
  along the squiggle, redrawn at Marco's word because the old lying pose
  "doesn't really look that good"; compiled, not yet seen on a phone), then
  a **two-page** tour (`MissionIntroView`, since 2026-11-21: "Go get the
  low hanging fruit" with the sample list, then Dashboard / Reminders /
  Ask; the "We kept losing points on the easy stuff" pane with its
  gathering chips, `MissionScatter`, was cut because the story already
  makes that point, at Marco's "make it go a little faster"; the dots
  derive from `pageCount`). Then `OnboardingView`'s walk (its three
  progress dots, canvas · gradescope · reminders, show on the "Canvas
  connected" page, the Gradescope choice and the reminders page since
  2026-11-21; before that dot 1 was never lit and the Gradescope choice
  had none, `IntroTourTests`):
  1. university search (220 curated Canvas sites; manual address fallback)
  2. Canvas login (WebKit, the school's own SSO; Penn is PennKey + Duo),
     detection unchanged since 3.3.0
  3. optional Gradescope choice: Continue with Canvas only / Connect Gradescope
  4. reminders, which since 2026-10-20 ends with a **"smooth sweeper"**
     section under "turned in notifications": one line in ink ("an alarm
     10 minutes before anything you haven't turned in.") and the switch
     itself (a second, parenthetical nudge line was cut 2026-10-30) (`NotificationScheduler.loudAlertEnabled`, on by default, the
     same preference Profile → reminders shows as "Smooth Sweeper"). It
     was a page of its own for a few hours that day; the owner saw the two
     pages on his phone and had them combined. A student who taps "skip
     reminders for now" with the switch on has a sweeper that cannot ring
     until reminders are on, as before. Three progress dots (canvas,
     gradescope, reminders); the school picker has none.
  5. a per-course setup walk (`OnboardingCourseSetup`)

  The intro's "Preview" link (centred under "Get started" since
  2026-10-30) and the "preview with sample data" footer on the school
  search pane open demo mode, App Review's only way in (see Known gaps).
  The Canvas login pane carries no door since 2026-10-30 (owner's call: a
  student at the real login sees only the login); Back from it returns to
  the school pane, which does.
  The bottom panel hides while the iOS keyboard is open. A reconnect from the
  dashboard banner opens the Canvas login directly; the school picker is
  behind the back chevron, and since 2026-10-09 (blind) picking a
  different school there asks "switch school?" first, because it signs
  the student out and forgets the saved password and Duo trust. A student can instead
  paste a Canvas calendar link (`PasteFeedLinkSheet`); that install gets
  the feed but no session. Since 2026-10-18 Profile → accounts shows a
  "sign in to canvas" button under the canvas row for exactly that state
  (connected, no saved login, not preview), because no banner appears
  there and Grade Watcher's reconnect button is gone. At Penn, the PennKey
  sheet is **"the vault"** since 2026-10-18 (`PennKeyCredentialsSheet`): a
  vault-door emblem that clunks shut once as the sheet opens (drawn
  already shut under Reduce Motion), the same one line about the
  Keychain, the two fields. It was a lock icon under "stay signed in to
  canvas". Only the look changed. **Since 2026-10-23 it is
  no longer offered after the Canvas login**: the login saves the PennKey
  itself ("Stay signed in", below), the onboarding step after a connect is
  a "Canvas connected" page ("Disconnect at any time in Settings") with
  Continue, and the vault is only the repair tool Profile → accounts
  opens through "update password" once Penn has rejected a saved password.
- **Path@Penn stays signed in** (2026-12-12, `olisa/degree-tab`, Olisa:
  "only focus on building out the infrastructure to make sure Path of Penn
  stays signed in"; compiled, 5151 / 542 with only the known announcement
  red, on his phone, **no real sign-in watched: Penn's sign-in service was
  answering 502 that afternoon**, Known gaps). Four pieces:
  1. *The token is kept across launches, inside the web view only.* After a
     sign-in `PathScripts.keepToken` writes Penn's own `samauthtoken` cookie
     with `max-age=82800`; at the next launch `restoreToken` calls Penn's own
     `sam.auth.restoreToken()` before any popup is opened ("token restored"
     in the degree log). The token still never crosses into Swift: the app
     keeps only a date (`pathTokenObtainedAtV1`). `invalidateSession()` runs
     `forgetToken` before the reload, or a dead token would be restored for
     ever; `reset()` deletes the cookie by name. The wrong fix is the
     Keychain: it needs the token in the app.
  2. *Keepalive and warm sign-in at the foreground.*
     `AppState.keepPathSessionIfDue` (from `settleAfterFetch`, after the Duo
     trust check; never from a background wake) follows
     `PathSessionKeeping.action`: Penn's own `sam.cart.read({source:
     'keepAlive'})` at most every 30 minutes; an automatic sign-in when there
     is no token, and a fresh one when the token is 20 hours old, both only
     while Duo's trust is live (the existing automatic rule, so no unasked
     push) and at most every 30 minutes. It never sets `degreeStatus`.
  3. *An outage is seen at once.* The popup's navigation response with a
     5xx ends the attempt as `.serviceDown` with no failure clock: status
     "penn's sign-in is down · try later", and the chat says the saved audit
     still works. Automatic attempts pause ten minutes.
  4. *Retry.* The existing one retry after `invalidateSession()` now also
     drops a restored token and signs in fresh.
  **How it was found:** his screenshot read "couldn't read path@penn's audit
  for computer engineering"; `debugDegreeLogV1` off the phone showed every
  attempt ending at "popup at <the auth host> / sign-in timed out", and a
  plain `curl` of `sam.config.authURL` answered 502 three times. Nothing of
  ours was wrong. Read the auth URL with curl before debugging a sign-in.
- **The degree pages, decluttered** (2026-12-12, `olisa/degree-tab`, Olisa:
  "less cluttered and a lot more minimalist ... instead of 'registered'
  versus 'planned' written out, I want a more discreet visual way", then
  "Build all of your suggestions ... I like option B the best"; seen in the
  simulator, on his phone, uncommitted). **Where the Schedule, Sandbox and
  type bullets below disagree with this one, this one is current.**
  - *Planned by weight.* No state word in a row. A planned class's code and
    difficulty number are regular weight at 0.6 opacity, keeping the
    difficulty colour; registered and taken stay semibold
    (`DegreeRowWeight`, `Font.degreeCode(_:planned:)`). VoiceOver still says
    the word. A full-schedule block holding only planned classes has a
    regular-weight term name (`DegreeTermSummary.isPlannedOnly`).
  - *Rows.* Code only; a tap opens one quiet line with the title and the
    state word, one row at a time. The cu column and its head show only when
    some class is not 1 cu (`showsCreditColumn`), and then only on those rows.
  - *Header.* One line: term name, then "3 cu · 3.3" with the average in its
    band ink; no "avg difficulty", no "≈". Over-limit cu stays tomato.
  - *Top right.* "what's left" is a 40pt neutral squircle with a `checklist`
    glyph, left of the Sandbox flask; the text link row is gone. One 30pt
    pencil sits right-aligned under the table.
  - *Empty chat.* No steps mark, no headline, and since later the same day
    nothing above the composer either: the "sends your audit and plan…" line
    and the starter chips (`hubStarters`) are deleted at Olisa's word ("I
    want to remove all of that"). `docs/PRIVACY.md` never promised a line in
    the chat, only that nothing is sent until a message is, so it is
    unchanged. The placeholder is "talk through your degree". The star send button beside the field (`SmoothStarMark`, "that rainbow circle thing") is gone too: a 30pt ink circle with `arrow.up` sits inside the field only while there is text to send, since a dictated message has no return key. A pixel mascot
    for this space, in the family of wiz, prof and sage, was offered as ideas
    (fox with a map, beaver with a blueprint, penguin with a clipboard,
    squirrel sorting acorns, goat on the stairs); not built, his pick pending.
  - *Full schedule.* A block is the term name and "4 cu · 2.5". Finished
    terms fold into one muted "done" block with their summed cu that unfolds
    in place (`DegreeScheduleFold`, also on the proposal page).
  - *Sandbox card.* Name left, finish term right ("out of date" or "locked
    in" in its place), a strip of muted bars for the future terms
    (`termBars`, cap 8). "saved 3 days ago" moved into the opened plan.
  - *Tried majors are in the Sandbox's saved tab* (later the same day,
    Olisa: "the tried section ... seems to be what the sandbox should be.
    Move everything from the tried section ... into the sandbox"). The
    "tried" list left browse; each tried major (Penn's kept what-if audit)
    is a card under the saved plans, its Penn figure where a finish term
    sits, opening the audit (`triedCard`). Browse is only the search, and a
    major run there switches to saved. The page opens on saved, and the
    flask shows its dot, when either list has something.
  - *One solid card, in the Sandbox and in the chat* (evening, Olisa:
    "declutter each of the cards and make them solid colors additionally
    when the AI presents a plan I want you to have an identical card as well
    in the chat that you click on"). `DegreeSandboxCard`: a pastel fill
    picked by the name (`DegreeSandbox.cardColorIndex`, stable across
    launches), the cleaned name (`cardName`: "switch to computer
    engineering, bse" reads "computer engineering") and one figure (finish
    term, or Penn's percent for a tried major). No border, bars or open
    count. The chat's proposal is that card, tapped to open the proposal
    page; "see the schedule ›" is gone, "undo" stays under a locked-in one.
  - *Every Sandbox card opens a schedule* (evening, Olisa: "what should
    come up is a schedule of classes ... instead of a 'what's left' type
    screen"). A tried major's first tap runs `AppState.planTriedMajor`: one
    ordinary `askDegreeAdvisor` call (no turns, the fixed question
    `DegreeSandbox.triedQuestion`, the kept what-if audit swapped in, so no
    Penn read), whose proposal is saved as a Sandbox entry with a
    `sourceKey` and opened as `DegreeProposalPage`; later taps open the
    saved entry with no call. The card reads "planning…" meanwhile; a
    failure is one line under it. Nothing is appended to the chat and the
    plan is not committed. Penn's audit is behind "see requirements" on the
    schedule page. This is a new moment degree data is sent (a tap, not a
    message): `docs/PRIVACY.md` says so. Never run against the real server.
  - *A proposed plan can be edited, by hand and by chat* (evening, Olisa:
    "edit proposed plans both manually (with the edit button ...) and
    through the chat ... with the plan open"). On `DegreeProposalPage` for an
    open entry: the Schedule page's pencil and an editable term sheet
    (`DegreeSemesterSheet` / `DegreePlanAddSheet` take an optional
    `proposalEdit: DegreePlanEditing`; nil is the real plan, as before), and
    a pinned composer "change this plan" (`DegreeComposerBar`, now shared
    with the chat) over a per-visit transcript with a change line and undo.
    Edits go to the Sandbox entry (`updateDegreeSandboxPlan`,
    `DegreeSandbox.replacingPlan`: plan and finish only, baseline kept),
    never to `degreePlan`; a chat proposal is saved to the Sandbox at its
    first edit. The planner call is `askDegreeAdvisor(... editing:)`: the
    brief is built from the proposed plan, no programs are offered, nothing
    is committed or appended to the chat. Pencil and sheet seen in the
    simulator; a real "change this plan" reply has never run.
  - *Delete, and plans built by hand* (evening, Olisa: "an option to
    delete plans in the sandbox ... options to add plans in the sandbox and
    manually cook them up"). The saved tab's foot is "+ new" (a menu: "blank
    plan", which asks a name and opens a copy of the student's own plan as a
    Sandbox entry, `createDegreeSandboxPlan`; or "browse majors") and "edit",
  - **Swipe a Sandbox card away** (2026-12-13, Olisa: "you should be able to
    delete hypothetical plans in the sandbox by swiping, similar to mechanism
    for manually getting rid of assignments"; 5171 / 547 with only the known
    announcement red; on his phone, not looked at). `DegreeSwipeToDelete`
    (`DegreeSandboxPage.swift`) wraps every saved and tried card: either
    direction, the dashboard's thresholds and axis rule (`CompletionSwipe`),
    `.simultaneousGesture` so the list scrolls. **Revised the same day** (his
    phone: "the swipe mechanism in the sandbox sometimes opens the
    hypothetical plan, which should never happen. after you swipe you should
    see a little pop up saying 'you just deleted this plan' and give you the
    option to undo for 3 seconds"): no card is a `Button` any more, the tap
    is the wrapper's own `onTapGesture` and is ignored while a drag is
    sideways (a button under a simultaneous drag fires when the finger
    lifts); a swipe or edit mode's remove button deletes at once
    (`deleteForUndo`), and a dark "you just deleted <name> · undo" bar sits at
    the bottom for 3 seconds (`undoDegreeSandboxDelete` puts the entry or the
    kept audit back where it was). No confirmation dialog. 5172 / 547, only
    the known announcement red; on his phone, not looked at. The cards lost
    their press-down style with the buttons.
  - **Browse opens a program's page** (2026-12-13, Olisa: "when you click on
    a concentration or major it should show you percentage of requirements
    completed ... a cool loading screen ... a circle with the percentage done
    ... two 'make a plan' buttons. one replaces it with current major and one
    adds it to current major"; checked in the simulator on demo data, on his
    phone, never run against Penn, whose sign-in was down). A row in browse
    no longer runs anything in the list (`DegreeWhatIfSearch.onOpen`); it
    pushes `DegreeProgramCheckPage`: `DegreeProgramLoading` (three arcs and
    the hovering shapes, words that change every two seconds; still under
    Reduce Motion) while `AppState.checkDegreeProgram` signs in, reads the
    row's allowed changes and runs Penn's "new program" what-if (a what-if for
    the same goals kept inside the staleness window is reused); then
    `DegreePercentCircle` at Penn's own percent, which opens `DegreeAuditPage`;
    then "make a plan · instead of <major>" (`planTriedMajor` on that audit)
    and "make a plan · added to <major>" (`runDegreeProgramAdd`, a second Penn
    read for the first add change Penn's rules allow, then the same planner
    call). Where Penn allows no addition the second button is shown off with
    "penn doesn't allow adding this". The two are squares side by side since
    the same afternoon (his word), a swap-arrows symbol on replace and a plus
    on add; then one centred "make a plan" heading above them and one word
    on each, "replace" and "add" (his screenshot of a real record read
    "instead of wharton ung prgm - undeclared" under the button; that line
    is a VoiceOver hint only now). That screenshot is also the first real
    run: accounting came back 67% from Penn with both buttons live. Each plan is saved to the
    Sandbox and opened. The demo waits 2.5 s so the loading screen is seen.
    Unknown until Penn answers: how often a real major offers an add change,
    and how long the wait really is. `docs/PRIVACY.md` names the button. **A look is not a
    try** (the same day, his phone: opening a program and going back had put
    a card in the Sandbox, because every what-if was filed in
    `degree.whatIfs`, which is what the saved tab lists): `peekWhatIf` runs
    the what-if, puts the kept list back as it was and holds the audit in
    `degreePeekAudits` (memory, this run of the app). Only "make a plan"
    adds to the Sandbox. A major already tried stays tried.
  - **Browse, decluttered** (2026-12-13, Olisa: "making that as minimalist as
    possible", then "Yes, build it" to the suggestions; checked in the
    simulator, on his phone). A row is the program's name and an arrow (or
    its percent once checked): the Penn code, the coloured dot and the line
    under each row are gone. What a row is moved into its heading, once
    (`DegreeProgramSearch.groupHeading`, `groups`: "wharton concentrations",
    "majors · instead of computer science", "ba majors", "minors"). Before
    anything is typed or filtered the list is only the options inside the
    student's own degrees (`browseDefault`); the rest of Penn appears on a
    search or a chip. The "all" chip is gone (none lit is all; a lit chip
    clears on a second tap) and the student's own major is left out
    (`isOwnProgram`). `actionLine` stays in the Kit with its tests, unused by
    the screen. 5175 / 548, the known announcement red and the known
    `LedgerSchemaRehearsalTests` flake.
  - **Stairs at the foot of the degree page** (2026-12-13, Olisa: "put the
    steps on top of the chat at the bottom of the page in degree mode to fill
    up that empty space. set the color of the steps to match the rest of the
    page"; seen in the simulator, on his phone). `DegreeHubStairs` (96 pt,
    `StairTilesView` with the new `tint:`, sand `smoothRule` where "What's
    Left" keeps lemon) sits in the conversation's bottom inset directly above
    the chat field, shown while there is no message, no answer coming and the
    keyboard is down. Decoration: no tap, hidden from VoiceOver. Two wrong
    versions first: as the last item of the scroll with a minimum height, a
    `GeometryReader` and then `containerRelativeFrame` both reported 57
    points more than the scroll view shows on this tab, so the steps' feet
    sat behind the field. In the inset the page scrolls clear of them.
  - **Penn's Plan of Study grids in the planner, written and NOT compiled**
    (2026-12-13, Olisa: "improve the AI's ability to make coherent schedules
    and adjust to the user's feedback. Every penn degree major/program has a
    sample schedule"; his "Yes, build it"; server side only, uncommitted, not
    deployed, nothing published). There is no Deno on Olisa's Mac, so
    `deno test` and `deno check` have never run on it: the logic was run
    type-stripped (esbuild into `jsc`), where the 20 new tests in
    `backend/test/degree_sample_plan.test.ts` pass and the existing degree
    tests give the same results as before. Treat it as unverified until a
    runner or a Mac with Deno has type-checked it. What exists:
    `planGrid.ts` (grid parser, catalog-title to program-code mapper),
    `samplePlan.ts`, `packData.loadSamplePlans` (reads `plans/<CODE>.json`
    under `PENN_DATA_REF`, never throws; the current pin has no `plans/`, so
    today's behaviour is unchanged), grid ordering in `planner.ts` (extra
    schedule variants in grid order and season, chosen only when they place
    everything the plain schedule does and finish no later; hard rules
    untouched; identical output with no plan), and `pins` / `termLoads` in
    the intent schema, honoured by the engine as hard constraints with a note
    when one cannot be. `scripts/penn-catalog/build-plans.ts` builds the plan
    files. A live read of the catalog: 204 degree pages, 190 grids, 41 with
    real course codes, 124 pages mapped to program codes (148 plan files);
    66 unmapped, 16 of them with real codes (Penn abbreviates titles:
    "Mech Engr & Appl Mechanics BSE"), left out rather than guessed. Limits:
    not every program has a real schedule (College BA pages give credits per
    term only); a "move X" instruction is still an `edit` that never reaches
    the engine; pins last only while the chat's history carries them, because
    the phone sends no pins (a request-shape change, not made). To go live:
    type-check, publish `plans/` to `penn-data`, move `PENN_DATA_REF`, deploy
    `degree-advisor`, each at Olisa's go.
    `docs/research/degree-data/SAMPLE-PLAN-USE.md` is the design note.
    which puts a remove button on every card behind a confirmation. Removing
    a tried major drops Penn's kept what-if (`forgetTriedMajor`).
  - *"your plan changed since" on a plan made a second ago* (his phone, the
    first real `planTriedMajor`: computer engineering, finishing spring
    2029, so the planner call works end to end). `canLockIn` compared whole
    `DegreePlan`s, and making a proposal writes advisor questions onto the
    student's plan, so every new proposal was stale at once and showed no
    pencil or composer. It now compares semesters and course codes only
    (`DegreeProposal.schedule(of:)`). Traps: equality on a struct that
    carries notes beside the thing being compared.
  - *Proposal page.* "lock this in" is the only solid button; under it one
    row, "save to sandbox" and "not now"; the Penn sentence is a footnote.
  Seen and left: the full-schedule blocks keep their old height with empty
  space under two lines; the demo's terms total 3 cu over five classes
  because the sample audit lacks credits for two.
- **The Sandbox replaces Try Another Major** (2026-12-12, `olisa/degree-tab`,
  Olisa chose option B of three layouts: "I want this to be called Sandbox.
  And the sandbox button should be on the top right of the degree page";
  compiled, tested, seen in the simulator with the demo, not on a phone,
  uncommitted). A 40pt grape squircle with a `flask` glyph sits at the top
  right of the Schedule header in place of the shape cluster (a dot when
  anything is saved) and pushes `DegreeSandboxPage` (`DegreeHubRoute.sandbox`);
  the "try another major ›" link and `DegreeTryMajorPage` are gone. The page
  has a `SmoothSegmentPicker`, **saved · browse**, opening on saved when
  anything is saved. **saved**: one neutral card per plan (name, "saved 3
  days ago", a pill per future term with its cu, "finishes fall 2027", or
  "out of date · ask again"), then "+ new"; a card opens `DegreeProposalPage`
  for that entry, with delete behind "delete this plan?". **browse** is the
  old page's search, tried list and Penn progress, unchanged in what it
  reads. A plan is saved with "save to sandbox" on the proposal page, between
  "lock this in" and "not now". `DegreeSandbox` (Kit, pure) holds the rules:
  12 plans at most and the 13th refused ("sandbox is full · delete one
  first"), out of date when the live plan no longer equals the baseline it
  was proposed against, lock-in through the same guard and
  `commitDegreePlan` as a chat proposal, the entry kept and marked locked in.
  `DegreeSandboxStore` writes `degree-sandbox.json` (versioned, decoded entry
  by entry, the proposed plan, its baseline and the audits its page draws
  from), never under fixture data, cleared by `clearDegreeData`;
  `docs/PRIVACY.md` and `docs/site/privacy.html` say so. DEBUG:
  `-LHFSandboxDemo`, `-LHFShowSandbox`. Not built: a save action on the
  chat's card, swipe to delete, undo after locking in a saved plan, a
  schedule from a browsed program (browse still ends at Penn's progress
  bars; a saveable schedule comes only from the chat, which on this branch
  still reaches only programs inside the student's own schools).
- **Degree mode's type follows the Alarm page, and a class's colour is its
  difficulty** (2026-12-11, `olisa/degree-tab`, Olisa with a screenshot of
  the Alarm page: "the more like softer font is like bigger ... the fonts in
  the red on the alarm page are like more like robotic. Have that be the
  smaller fonts ... colors should have meaning ... based off difficulty";
  seen in the simulator, not on a phone, uncommitted). `DegreeTypeStyle.swift`
  holds the shared styles, copied from `SweeperView`'s own calls so the two
  cannot drift: `Font.degreeCode(15)` (`lhfSans` semibold, the Alarm class
  row) for class codes, `degreeValue` for figures, `degreeLabel(10)` (mono
  semibold, 0.8 tracking, the Alarm section label) and `degreeCaption(11)`
  for small words ("difficulty", "avg difficulty", "cu", "now", tags). Class
  codes and cu figures were large mono before. `DegreeDifficultyBand` (Kit,
  pure) cuts Penn Course Review's 0 to 4 figure at 2.0, 2.75 and 3.25, this
  app's own cut points: easy `smoothTealInk`, moderate `smoothLemonInk`, hard
  `smoothMarigoldInk`, very hard `smoothTomatoInk`, unrated `smoothMuted`;
  plain ink when ratings are not shown. It colours the code, its difficulty
  number and a term's average, in the term list, the full-schedule blocks,
  the proposal sheet, the semester sheet and the add sheet; VoiceOver reads the band
  word. (A one-line key, "easy · moderate · hard · very hard", sat under the
  term header for a day; Olisa had it removed on 2026-12-12, "remove the easy
  moderate hard color labelling", and the colours stayed. The same day "cu"
  and "difficulty" became the term table's column heads, `columnHeads` in
  `DegreeTermBlock`, in place of a caption on every row: "CU and difficulty
  should be headers of the table instead of represented on every line".) Class accents left the
  degree schedule; What's Left's requirement chips keep their state colours.
  The mapping lives outside the three schedule files so their `noLemon` test
  stands. To check on a phone: moderate (olive) against hard (amber) is the
  closest pair, closer still in dark mode.
- **A class already taken is never offered or written into a plan**
  (2026-12-11, `olisa/degree-tab`, phone only; Marco saw degree mode
  suggest classes he had taken, Olisa: "Yes, build it"; 5108 / 533 green,
  not on a real audit yet, uncommitted). The exclusion existed in three
  places as exact-code sets, and `applyEnginePlan` had none: the server
  planner's schedule was written trusting the server. Now one rule,
  `DegreeTaken` (Kit, pure, `Degree/DegreeTaken.swift`), built from every
  audit in play plus the declared ones, the term history and the cached
  Penn Course Review aliases: a code is taken when it equals a record code,
  shares a PCR alias group with one (cross-listings, "CIS-1200" form
  folded), or differs only by Penn's 2022 renumbering (`SUBJ NNN` against
  `SUBJ NNN0`, that pair and nothing looser; a convention, not a table, and
  it can only widen "taken"). Used by the add sheet's list
  (`DegreeContribution.suggestions`), by `DegreeAdvisor.apply` and by
  `applyEnginePlan`, which proposals share; `AppState.degreeTaken(audits:)`
  builds it once per send. A dropped class adds one line to the reply,
  "left out CIS 1200 · you've taken it" (`leftOutNote`; "you're registered",
  "already on your record" for a mix). A schedule the gate would empty
  leaves the plan untouched. Typing a taken class in the add sheet shows
  "you've taken this · add anyway" and the button arms on the first tap
  (retakes are real). **The request to `degree-advisor` is unchanged**, and
  a wiring test counts the two places server output becomes plan terms, so
  a third must be listed. Known: coverage and slot ids stay as the server
  sent them after a drop, so a ring can read a little high; AP or transfer
  credit with no course code on the audit is not recognised; the audit is
  still reused for seven days (a refresh before planning was not built: it
  cannot be bounded without editing `PathPortal` or risking a sign-in);
  which case Marco hit is not known. Server half not done (ROADMAP → Next):
  fold cross-listings for every taken class and forbid naming taken classes
  in the answer text, which the phone cannot check.
- **The degree tab is "Schedule": a flat schedule with the chat under it**
  (2026-12-11, later the same day, `olisa/degree-tab`, Olisa: "remove all of
  those [four buttons] and have, instead, under the schedule, be the chatbot
  feature ... instead of Fall 2026 just say Schedule ... a sleek edit button
  at the bottom right ... The dashboard shouldn't be yellow ... no longer
  going to be in a bubble ... when it proposes a new major ... look at the
  new full schedule in a new screen ... Lock this in"; 5091 / 532 green
  apart from the known `LedgerSchemaRehearsalTests` flake, looked at in the
  simulator with the demo, not on a phone, uncommitted). **This supersedes
  the "three block views" paragraph of the next bullet where they differ.**
  `DegreeHubPage` is built inside `DegreeConversationView<Header>`: one
  scroll view holds the header "Schedule", the status line, the switch, the
  schedule, then the chat; the composer is pinned on paper. The schedule is
  flat: plain type and hairline rules, no card, no lemon (`DegreeTermBlock`);
  full schedule's small blocks are neutral with an ink outline and "now" on
  the current term. Under it one row: "what's left ›" and "try another
  major ›" (the pages survive; the four tiles, the "what's left" card and
  `DegreeAskPage` are deleted) and a 38pt pencil (`DegreeEditButton`) that
  opens `DegreeSemesterSheet` in editing mode for the term shown: taken and
  registered classes fixed, planned ones with "move to" and "remove", "type
  a class to add" (opens the existing add sheet; for the current term adds
  go to the next fall or spring, with one line saying so) and "plan the
  rest ›" (the only way to `DegreePlanClassesPage` now). Empty chat: a grape
  steps mark (`DegreeStepsMark`), "talk through your degree", four starter
  chips, the privacy line. `loadDegreePrograms` moved from the chat's
  `.task` into `send`, so opening the tab starts no Penn sign-in.
  **A proposal is not applied** (`DegreeProposal`, Kit, pure): when a reply
  was planned against a what-if audit (`DegreePlanStandIn.standIns` not
  empty), every round works on a copy, nothing is committed, and the answer
  carries a card, "see the schedule ›", which pushes `DegreeProposalPage`
  (program name, "proposed · not your plan", finish term, the full-schedule
  grid of the proposed plan, a grape dot on classes new to the plan, "this
  changes your plan in smooth, not your major at penn", **"lock this in"**
  and "not now"). Lock-in is the only path to `commitDegreePlan` for a
  proposal (`lockInDegreeProposal`), and only while the live plan equals the
  one the proposal started from, else "your plan changed since · ask again";
  the card then reads "locked in · your plan now" with undo. Nothing of a
  proposal is persisted but one line. The request to `degree-advisor` is
  unchanged. DEBUG: `-LHFDemoData -LHFShowDegree -LHFProposalDemo`. Known:
  the server's answer text is unchanged, so it can say "I've added…" over a
  proposal that added nothing; the first message scrolls the schedule off
  screen; the edit sheet's add row opens the add sheet (codes and known
  titles only, no all-Penn search: that needs a new network call and his
  yes); this branch still has the sibling-only what-if (the open what-if is
  uncommitted on `degree-progress`), so "switch to philosophy" from a real
  chat is still refused here. Research the same day:
  `docs/research/degree-data/SAMPLE-PLANS.md` (198 of 205 degree pages on
  catalog.upenn.edu carry a plan-of-study table; real course codes only for
  the 10 BSEs, 2 Nursing programs and Neuroscience BA; the catalog's course
  pages have terms offered and free-text prerequisites, which Penn Labs
  lacks). Nothing reads it yet.
- **Degree is the third tab; classes, reminders and the alarm sit on home's
  top right; no calendar** (2026-12-11, branch `olisa/degree-tab` off
  `design/tab-bar-2026-12-08`, Olisa: "I really like Marcos new layout,
  keeping everythng the same. I want degree mode to be the third main page
  ... classes and reminders are put into the first page on the top right.
  and alarm is a seperate button on the top right. get rid of the calendar
  feature in general"; 5069 / 528 green, looked at in the iOS simulator,
  not yet on a phone, uncommitted). **Where this bullet and the one below
  disagree, this one is current.** The bar is home · wizard · degree
  (`SmoothTab.degree`, a drawn graduation cap; `SmoothTab.available(degree:)`
  drops it where `degreeFeatureAvailable` is false, so a non-Penn install
  has two buttons). The more tab, `MoreGridView`, `MoreTileIcon`,
  `CalendarPage`, the Kit's `CalendarDays` and `DashRoute.calendar` /
  `.degree` are deleted (`-LHFShowDegree` selects the tab). Home's header
  holds three 42pt squircles, 8pt apart, right edge level with the +:
  **alarm** (`alarm.fill` on the tomato wash, the "new" dot, pushes the
  Sweeper), the **megaphone**, and a **menu** (`line.3.horizontal`:
  Classes, Reminders, Settings; settings is there because its gear lived on
  the more tab). 42 because three at 52 do not fit beside the title; the
  wizard page keeps its own 52pt button. The Classes page lost its "degree"
  row. `docs/PRIVACY.md` says "Menu → …" where it said "More → …";
  `docs/appstore/REVIEW_NOTES.md` and `docs/site/privacy.html` still name
  old paths.
  **The degree tab opens on three block views** (the same day, Olisa:
  "three base views ... current sem, next sem and full scedule"):
  `DegreeHubPage` has a `SmoothSegmentPicker`, current sem · next sem ·
  full schedule, opening on current each time. Current and next are one
  `DegreeTermBlock` each: the term, its cu, "avg difficulty ≈ 3.3", then a
  row per class with its cu, "planned" where it is, and Penn Course
  Review's difficulty ("–" when unknown); a future term has "+ add" (the
  existing add sheet). Full schedule is a two-column grid of small blocks
  from the first term to the last planned one (cu and average difficulty,
  "now" on the current one); a tap pushes `DegreeTermPage`, the same block
  for that term (`DegreeTermRoute`). The four hub tiles (84pt now) and the
  "what's left" card follow below. Arithmetic in `DegreeTermSummary` (Kit,
  pure; a term's figure is the mean over its rated classes, this app's
  number, hence "≈"), built in `.task`, never in `body`. **The difficulty
  is the course's, not the section's**: he asked for "that specific
  section", and the app holds only course-level ratings (`average.difficulty`,
  the figure the "pcr ·" lines print; instructor data never leaves PCR's
  page). Section-level would need instructor ratings read, the server table
  and `docs/PRIVACY.md` changed: his decision, not made. Ratings load by the
  existing automatic run; `CourseReviewSignInLine` shows when sign-in is
  needed; the demo reads invented `SampleData.courseReviews()`
  (`degreeShowsDifficulty`). Unseen: any of it on a phone, real ratings in
  the blocks, a term whose courses have no credits on the audit (the cu
  total then undercounts, as the demo's "3 cu" over five classes shows).
- **The bottom bar** (2026-12-08, `design/tab-bar-2026-12-08`, not merged
  or pushed; Marco asked for ChatGPT's new iPhone layout, and on 2026-12-09
  said "we're probably going to end up taking it"). Three buttons
  (`SmoothTabBar`, drawn outline glyphs `SmoothTabGlyph` that fill when
  selected; the pill shares the switch's tan `SmoothSegmentStyle.selectedFill`).
  Every tab's top-right button stands in one spot, `ContentView.topRightInset`
  (36pt from the right edge, 18pt from the top, 52pt), centred over home's
  filter and + so the jump between tabs is smaller:
  - **home**: the dashboard. Its header is the title, the date and the
    megaphone alone (52pt squircle, 18% marigold, no outline), over the
    filter and +. The todo · all · prev switch has a cream track with the
    picked option filled tan to its outline (Marco: "the picked one is
    filled", then "make the colors both slightly lighter": 0.42 and 0.55).
    The floating ask button and the stairs foot are gone.
  - **wizard** (`AssistantView` with `embeddedInTab`): three pixel mascots
    a student picks from (`WizardMascot.swift`, 32×32 maps drawn in a
    `Canvas`): **wiz** the owl in a wizard hat and goggles (default),
    **prof** the white yak, **sage** the frog. Each stands on its lower-case
    name tag; tapping either opens the picker (a `UserDefaults.lhf`
    preference). Visual and name only: nothing sent to the model changes.
    History is three lines in the top-right spot; new chat mirrors it on
    the left once a chat has started. The greeting and placeholder end in a
    small emoji. A tap above the composer or a downward swipe closes the
    keyboard, which brings the bar back.
  - **more** (`MoreGridView`): tiles with capitalised names and large Apple
    emoji that fill the page in pairs (an odd one spans the width): Sweeper
    🚨, Degree 🎓 (where degree mode is available), Classes 🎒
    (`ClassesPage`: Canvas and Gradescope accounts, then the class list),
    Reminders 🔔 (`RemindersPage`: reminders, then notifications with the
    ai-assist opt-out) and Calendar 🗓️ (`CalendarPage`: a month grid of the
    dashboard's own cards with class-coloured dots, its own class filter
    seeded from home's). The gear in the top-right spot opens settings
    (`SettingsPage`: appearance, ambassador mode, send feedback, privacy
    policy, then name, iCloud sync and the agent rows). Every tile pushes a
    `DashRoute` (the Sweeper too since 2026-12-09; it was a sheet). There
    is no Profile page any more (`ProfileView` deleted); `docs/PRIVACY.md`
    names the new paths. `docs/appstore/REVIEW_NOTES.md` and
    `docs/site/privacy.html` still say "Profile" (see Known gaps).

  Not a system `TabView`: ContentView's refresh loop, Sweeper reads and
  notification routing are modifiers on its stack and must run whatever tab
  shows, so the pages are layered in one `ZStack` (home always alive, ask
  built on first visit and rebuilt only while its chat is empty, through
  `AskSnapshot`/`AskTabPage` so a dashboard redraw never re-runs
  `AssistantView.init`'s disk read; since 2026-12-09 it is built in the
  tap, before the change, so the slide drops no frames). Pages slide in
  from their tab's side on a soft spring (a cross-fade under Reduce Motion);
  DEBUG builds can try other styles with `-LHFTabTransition <name>` or a
  0.7 s hold on the bar. Marco on the slide: "isn't actually that bad". Pushed pages cover the
  bar; the keyboard hides it. Grade Watcher has no entry point at all now
  (it was behind its off flag anyway).
- **Dashboard** (`ContentView`):
  - **Header.** The "Smooth" wordmark and the weekday. Tapping the wordmark
    ripples its squiggle and sweeps a shine across it; since 2026-11-11 three
    taps inside 1.5 s flip the wordmark once round its horizontal axis, a
    0.8 s backflip that ends at the normal pose (`WordmarkTripleTap`; none
    under Reduce Motion), and the title is as large as the row allows (1pt steps
    from 29 to 18 through `ViewThatFits`, the spacer before the buttons 2pt
    instead of 12; Marco: "too small"; "Smooth Wednesday" was 24pt on a
    402pt phone). The **Sweeper**
    button (since 2026-11-10 on `v11`; since 2026-11-11 an `alarm.fill`, Marco:
    "the shovel or sweep emoji sucks"; first on a solid tomato squircle, then,
    the same day, "far too orange", in the + button's old colours (a 22%
    tomato wash, the + moved to lemon), and since 2026-11-12 an ink glyph on
    that tomato wash (Marco: "the alarm should be black instead of red"; a
    grey wash lasted one build: "Why is the alarm now gray? It should still be
    red, but the icon should be black"); a small dark-red "new"
    dot shows only until the Sweeper page has been opened once,
    `sweeperPageSeenV1`), the **megaphone** and a profile button sit beside it. All
    three are 42pt squircles with 8pt spacing on `v11` (48pt with two)
    (continuous corners, radius 0.32 × size; owner's call 2026-11-06; the
    control row's filter and + stay round). Since
    2026-10-18 the megaphone is here, where the grades button was, and
    always shows (an empty list says "no announcements"); the grades
    button is gone with Grade Watcher (below).
  - **Banners.** A sync error ("couldn't sync") and, since 2026-10-10,
    "not saving on this phone" when the ledger is running in memory or
    its last save failed (`StorageHealth`; never in preview or demo
    mode). There is **no Canvas sign-out banner any more** (owner's rule,
    2026-11-02: the student signs in once and the app fixes what breaks
    silently). In its place one small status line under the banners, no
    card (`AppState.canvasSessionStatusLine`): "slow connection ·
    reconnecting" once a silent renewal has run 3 seconds, "approve the
    duo push on this phone" while a push waits, and the three the student
    must act on: "pennkey password changed · update in profile" (opens
    Profile), "duo needs you · tap to finish — every 30 days, smooth can
    get signed out" (Marco's wording, 2026-11-21, after his own phone sat
    on that line for a day; it was "duo needs you · tap to finish") and
    "sign in to canvas" (no login and no saved password), both opening the
    sign-in as a cover over the dashboard, with an xmark to close it (it
    does not restart onboarding; the lock-out trap below). **Since
    2026-11-21 (blind) a missed Duo push is also a notification**: once the
    awaiting-Duo latch over an expired session is an hour old, one local
    notification, "sign in to canvas to keep smooth updated" (`duo:wait`,
    `DuoWaitNotice`), posted from the foreground pass and the background
    refresh wake (never the push wake), once per latch
    (`duoWaitNoticePostedForLatchV1`), removed when the latch clears; a tap
    opens the same cover once the dashboard is bound. Before it, a student
    who missed the push had stale cards and one small line for days. The 24-hour clock,
    `canvasSessionExpired`, the confirmed-dead latch, a dead probe and a
    failed, timed-out or landed attempt never produce a line; that is the
    point. A "reconnect gradescope" banner
    (since 2026-10-27, hardening A4) appears only after a real login page
    was seen on two syncs an hour apart, and opens the same cover.
  - **Control row.** 10pt under the header since 2026-11-12 (14 before;
    Marco: "can you push the todo, all, prev, that part up a few pixels"). A
    full-width **todo · all · prev** switch (`DashViewPicker`), then a **class filter** menu (narrows all three
    views, with a clearable chip under the row), **+** (a plain `plus`
    glyph since 2026-10-30, `calendar.badge.plus` before; the add sheet: a
    one-off or weekly assignment, class picked from a grid of per-class
    coloured chips, `CoursePicker`). The **megaphone** used to be a fourth
    control here and moved to the header on 2026-10-18, where its circle
    is marigold (the class filter beside the switch is cobalt: ink glyph on
    a cobalt fill; the + is lemon since 2026-11-11, tomato before, when tomato
    went to the Sweeper button). It opens
    `AnnouncementFindsView`, which since 2026-10-18 is two lists under the
    page header and a class filter (the dashboard's own `ClassFilterMenu`,
    default all classes, not remembered):
    1. **found**: the tasks the Announcement Watcher found in Canvas
       announcements and Ed posts, and the exams the class has found
       (the syllabus's too), that are still ahead: not finished and not
       hidden by the dashboard's own rule (`isHiddenAnnouncementTask`:
       past, undated a week after its post, or a same-day reminder, see
       "Which announcement tasks show"). Drawn as the dashboard's own `AssignmentCardView`
       (exam cards keep the exam look; swipe to finish; "edit date"
       works), soonest first, one card per exam when the syllabus and an
       announcement both name it. A "NEW" tag sits beside the class.
       Hidden when empty.
    2. **announcements**: the Canvas announcements and the Ed
       announcements and pinned posts from the **past 7 days, plus each
       class's newest post** however old (since 2026-10-23, so a class
       that posts rarely, or only on Ed, never vanishes), newest first,
       across classes. On top of that standing set sits the **keep-check**
       (`announcementRecordsForSheet`): a post is taken off once it is
       over (its judged event has passed, or every task found in it is
       finished or past, which needs no AI), and an older post comes back
       while it still matters (judged `standing`, an `event` ahead, a
       `task` still open). An Ed staff post lists only while judged to
       matter (an event or due date ahead). The judgments come from
       `extract-announcement`'s `relevance` field, once per post, stored
       on the phone (`AnnouncementRelevanceStore`); completion state never
       leaves the phone. A row is class, date ("ed" beside it for an Ed
       post), title, a one-line preview, an arrow and a "task found" tag
       when a find came from it; the whole row opens the original. Empty
       says "no announcements". A find whose real Canvas/Gradescope twin
       is finished leaves the found list too
       (`announcementFindsWithFinishedTwin`). Since 2026-10-23 two rows of
       class **bubbles** sit at the top, wrapped so every class shows
       (only classes switched on; a program site such as "TAP 2028" is
       never a class anywhere in the app, `NonClassCanvasSite`) ("all", preset on every open,
       then one per class; tap a class to switch to it, tap more to add
       them, tap a selected one to drop it). With classes selected the
       two lists become **one compiled list**, newest first, each find
       directly above the post it came from
       (`announcementSheetCompiled`, `announcementSheetTap`). Judgments
       for posts read before the server gave them are **backfilled**,
       relevance only, sharing the 6-a-day budget, and only once this
       install has seen the server return one (`serverJudgesRelevanceV1`,
       `AppState+RelevanceBackfill.swift`).

    The dismiss button says "back to assignments". What each list holds
    is decided in `AppState+AnnouncementSheet.swift`
    (`announcementFoundItems(now:)`, `announcementSheetRecords(now:)`),
    read-only over the same rows as before; the window and the
    keep-check are display only, the log still keeps 60. Before 2026-10-10 the sheet listed only
    extracted tasks and hid itself when there were none, which read as
    "announcements are missing".
    The Canvas rows are an on-device cache (`AnnouncementLogStore`,
    `announcement-log.json` beside the course-knowledge file; title,
    class, date, link and a 280-character preview; cleared on
    disconnect), filled by `syncAnnouncements`, which asks Canvas
    for 60 days back *through tomorrow* (see the announcements-window
    trap). The Ed rows are built at display time from `.ed` course
    documents (`EdDocumentHeader`), never written to that file, and the
    list follows `$courseKnowledge` without the sync calling it.
    Extraction, including the AI assist, still only ever sees the last
    14 days. For an Ed post that is 14 days since it was *posted*: the
    posting day its document's header names (`CourseDocument.shownPostedAt`
    through `AppState.edPostDate`, since 2026-10-19, written without a
    compiler), and the thread's last activity only for a document synced
    before that. The badge counts
    exactly what the sheet can show: unread found items plus unread
    listed posts, so it never counts a passed task or a post the sheet
    does not list. Rows unread when opened are tagged NEW
    (`AnnouncementReadState`, which marks only the shown rows seen), and
    the first fill of each kind on an install counts as already seen. The
    badge caps at "99+" (VoiceOver still gets the true count). Since
    2026-10-20 (afternoon, blind) the count is stored
    (`AppState.announcementBadge`, written by `refreshAnnouncementBadge`
    at the end of every rebuild, after every change to the log, the Ed
    records or the seen set, after a due-date edit, and on the 5-minute
    refresh) rather than computed on every read: see the freeze trap.
  - **todo**: overdue plus the next two days. Tasks found in
    announcements are cards here and in all (see the bullet after prev).
    For someone who signed up
    on or after the 2026-10-09 build, unfinished Canvas/Gradescope work
    that was already more than 7 days overdue at their first sync is
    withheld from todo, all, the widget and ask (`SignupBacklog`; a
    set-once cutoff in `UserDefaults.lhf`, `signupBacklogCutoffV1`). The
    decision is taken beside the sync, never inside it: at `init`, an
    install whose ledger already holds feed rows, or that had finished
    onboarding when this build first launched (`signupBacklogSeenV1`),
    records a "hide nothing" sentinel and sees no change; otherwise the
    first `rebuildDashboardItems` that sees real feed items records
    "now minus 7 days". Nothing is deleted, finished work still reaches
    prev, and manual work is never hidden.
  - **all**: future work through the term.
  - **prev** (`DoneView`): leads with "N down this week", shows this week's
    finished work, and opens "earlier this semester" in place. Finished work
    only: a task found in an announcement that went by unfinished is not
    here. (For part of 2026-10-18 prev listed those as "past", and the
    owner's phone filled with tasks already taken; they now leave the
    dashboard entirely, see the tasks bullet below.) A *finished*
    announcement task is ordinary finished work and stays.
    Work the sign-up rule withholds has no way back from prev since
    2026-11-06: the owner removed the "N older hidden · show" line as
    ugly. `signupBacklogRevealedV1` still holds whatever a phone had
    chosen before.
  - **Tasks found in announcements** (2026-10-18, owner's call; not yet on
    a phone). Canvas announcements (`syncAnnouncements`) and Ed
    announcements and pinned posts (`AppState+EdAnnouncementTasks.swift`,
    triggered after the course knowledge changes and once at launch) are
    read for tasks by the same extractors, the same "ai assist" switch and
    the same on-device gate, once per post (`processedAnnouncementIDs` holds
    both kinds of id). Each task, submission or preparation, dated or not,
    is a card for a class whose per-class "announcements on dashboard"
    switch is on (the default; it now governs Canvas and Ed together). A
    task whose own wording reports something done ("grades posted") stays
    megaphone-only, and a preparation task (`.event`) still answers to the
    class's "items with nothing to submit" switch. An undated task sits
    under "later" in all like any undated item, for seven days after its
    post (next bullet). Rows are `.canvasAnnouncement` ledger rows; an Ed
    one has an `ed-` sourceID (`AnnouncementOrigin`), which gives "from ed"
    and "open in ed" on the card. It is a prefix and not a new
    `Assignment.Source` or a new column on purpose: an older build maps an
    unknown source to `.canvas` (the wrong source, and an id that no longer
    matches the stored one), and a schema change makes an older build fall
    back to an empty in-memory ledger. The same task on Canvas, on Ed, or
    already a Canvas assignment is one card (`resolvingAnnouncementDuplicates`
    with a fixed survivor order: not hidden by a rule, then dated, then Canvas,
    then id). Two announcements are one task only on the same day (dates
    within `AssignmentDeduplicator.similarTitleDueDateTolerance`, about 26
    hours, or one undated): the same title for the 6th and again for the
    20th is two tasks. A tick on the hidden twin carries to the shown one
    only between copies of the same day (`completionFollows`), never across
    a gap, a reschedule included. A Canvas post that stops
    coming back inside the fetched window has its rows flagged
    `isGoneFromFeed` and its cards hidden (`reconcileAnnouncementPresence`;
    evidence is the announcement log's posted date; an empty fetch judges
    nothing, and so does a class the fetch returned no post for; a post
    must be missing from two judged fetches in a row, counted in
    `announcementMissCountsV1`; a finished task stays in prev; a post that
    returns restores them). The flag never deletes: the store's aging rule
    exempts announcement rows (Traps). An edited due date stays while its
    row is hidden. Ed deletions are not detected, see Known gaps.
  - **Which announcement tasks show** (2026-10-18, owner's call, after the
    phone filled with stale ones: "Take quiz covering assignments 1 and 2"
    from a Sept 14 Ed post, "Attend the weekly rotation quiz"; "none of
    these previous ones are honestly helpful"). Visibility rules,
    evaluated at every rebuild by `AppState.isHiddenAnnouncementTask`
    (`AppState+AnnouncementTaskRules.swift`); an unfinished task they hide
    is in todo, all and prev **nowhere**, and the ledger row is never
    deleted or flagged, so it returns the moment a rule stops matching:
    1. **Past.** A dated task whose date (the student's edit, if any) has
       passed. A finished one is finished work and stays in prev. Syllabus
       and announced exams follow the same rule. This is the one rule for
       "an announcement or Ed task vanishes at its due time and is never
       overdue" (the owner's rule of 2026-10-19, whose own implementation,
       `AppState.isExpired` widened to every `.canvasAnnouncement` item, was
       removed in the 2026-10-20 merge: `isExpired` is the `.event` rule
       for feed items alone again, and leaves an `.event` that is itself an
       unlinked announcement task to this rule, so no item is judged by
       both; one linked to a Gradescope twin keeps the event rule). Where
       it is asked: the
       dashboard's coursework and assessments buckets (`live` in
       `rebuildDashboardItems`), the megaphone's found list and badge (at the
       sheet, `announcementFoundItems(now:)`, not in the lists' input: see
       "Where the two announcement lists are judged" below), and
       ask's work pool (`announcementItemsStillOpen`, asked of the *feed*
       date, because the context document keeps it). The one place that
       cannot is the widget's ledger fallback (`LedgerWidgetReader`, another
       process, no post dates): it keeps the dated half, `dueAt < now`, for
       announcement rows, and the app's published snapshot, built with the
       whole rule, wins whenever there is one.
    2. **Undated tasks age out**: shown until 7 days after the post, then
       gone (`undatedAnnouncementTaskLifetime`). The post date is the
       announcement log's `postedAt` for a Canvas post, the Ed post's
       posting day (`edPostDate`) for an Ed post, and, when neither still holds the post, when
       the ledger first saw the row (`AssignmentStore.firstSeenDates`, a
       read, no new column). A syllabus exam has none and is never aged.
    3. **Same-day class reminders are not cards**: a title that opens with
       attend / come to / come in / bring / join us (after "please",
       "remember to", "don't forget to"), or says "in class/lecture today",
       and is due within 12 hours of the post or on its calendar day
       (`AnnouncementClassReminder`). "HW 3 due tonight" stays, and so does
       a found exam. This one needs the post's *own* date: the first-seen
       fallback is not the post's time.
    **Where the two announcement lists are judged.** `announcementPageItems`
    and `announcementFinds` are the megaphone's *input* and are deliberately
    not filtered by this rule in `isVisibleAnnouncement`: the sheet judges
    them at display time (`announcementFoundItems(now:)`, the badge), so the
    page keeps a past row the sheet will not show (`AnnouncementSheetTests`;
    the merge briefly filtered one level too early, which that test caught).
    Feed items (Canvas, Gradescope, manual) are never judged by any of it.
    The Ed pass reads only posts dated within the 14 days the Canvas pass
    uses, and skips a post with no date (`edDocumentsEligibleForTasks`); the
    date is the header's posting day (`edPostDate`), so a thread bumped by a
    reply yesterday is not "recent". The megaphone's found list and its
    badge ask the same rule, so what the dashboard keeps off itself is not
    listed there either, and neither is ask (since the 2026-10-20 merge,
    blind; before it ask still called them outstanding).
  - **How the posts are read, and what stops them being read forever**
    (merged 2026-10-20; the limits written 2026-10-19 without a compiler).
    Two passes, one ratchet. Canvas announcements go through
    `syncAnnouncements`, Ed announcements and pinned posts through
    `syncEdAnnouncementTasks`; both pick their extractor with
    `announcementExtractor(for:courseCode:)`, share the informational gate
    and the "ai assist" switch, and record what they read in
    `processedAnnouncementIDs`. The limits protect the quota `ask` shares (on
    2026-10-19 one failing extractor re-sent the same 13 posts every 15
    minutes and emptied it): a post that fails extraction three times is
    marked read with no find (`announcementExtractionAttemptsV1`, "gave up
    N"), a quota refusal ends the run touching no counter, and a run in
    which every backend extraction failed backs the extractor off for an
    hour (`announcementExtractionBackoffUntilV1`; in the Canvas loop the
    list is still refreshed). **Both passes obey all three, on the same two
    keys** (the Ed pass since the review of 2026-10-20, blind; Ed ids are
    `ed:…` and Canvas ids digits, so the counters cannot meet, and one
    back-off serves one quota). The Ed pass also keeps Marco's own six-hour
    wait (`edTaskRetryAfterV1`) for a failed post under the cap. Both keys
    clear with the processed ids, on disconnect and in the extraction repair.
    **Twins are dropped at write time by both passes**
    (`droppingAnnouncementTwins`; the post still counts as read): an Ed task
    that restates a task on the ledger or earlier in the run, and a Canvas
    task that restates an Ed find already on the ledger (the Canvas loop
    compares only against Ed finds, not against other Canvas posts). A
    syllabus exam row is never in the comparison pool, so an Ed or Canvas
    post that *moves* an exam is filed, not dropped as the syllabus's twin;
    the dashboard then shows the announced date (`announcementDedupOrder`
    offers the syllabus last). Staff posts that are neither
    announcements nor pinned are no longer read for tasks (the Canvas loop
    read them for one day).
  - **Exam cards** (2026-10-18, owner's call; not yet on a phone). "If
    you ever have a midterm, the class finds it from the syllabus or from
    an announcement. Either way, if a midterm is found, don't duplicate
    it." An exam card is a soft warm grey tint with normal ink type
    (since 2026-11-04, owner's call from mockups: the earlier black card
    with white type out-shouted overdue work) (`SmoothExamPalette`, drawn when the title is
    an exam by `ExamDetection.isExam`, or when the dashboard says so with
    `DashItem.examStyleOverride`). Three roads in, one card out:
    - **The syllabus.** `AppState+SyllabusExams.swift` runs
      `SyllabusExamRows` over each class's syllabus, course home page and
      course pages in the on-device course knowledge (not announcements,
      modules, assignment descriptions or Ed, which have their own
      readers), at launch and whenever the knowledge changes, off the main
      actor. `SyllabusExamExtractor` finds the lines that name an exam
      next to a date. Each exam is a `.canvasAnnouncement` row, kind
      `.event`, whose `sourceID` is `syllabus-{canvasCourseID}-{kind}[-n]
      [-makeup]` (`AnnouncementRecord.syllabusFindSourceID`,
      `ExamIdentity.sourceKey`): the id is the exam's identity and not its
      date, so a second pass writes the same rows, a moved date updates
      the row and keeps its tick, and an older build reads an announcement
      task. No new `Source`, no new column, for the reason given under Ed
      finds above. A date with no time is stored at 23:59:59 local like
      every all-day Canvas entry (`AllDayDueMoment`), so the exam is
      "today" all day and leaves the dashboard when the day is over (into prev
      only if it was finished), and the open
      card hides the clock time for it. Rows are never deleted when a
      syllabus stops naming an exam (Known gaps). Since 2026-10-18
      (`v8-server-exam-dates`) the server's reading comes first:
      `extract-profile` already stored each class's `examDates`, and
      `sync`'s manifest now sends them (`CourseProfileWire.examDates` ->
      `CourseGradingProfile.examDates` in `courseKnowledge.gradingProfiles`).
      A dated server exam wins over the on-device parse of the same
      `ExamIdentity`, and an exam only the server named is filed too, both
      under the same `syllabus-...` id, so a row already on the phone is
      updated in place and never filed twice. Undated entries are ignored,
      so are names that are not exactly one exam ("Quiz 3", "Midterms",
      "Midterm 1 and 2"), and a date more than 150 days past is dropped like
      the on-device one. The on-device parse is the fallback for a class the
      server has nothing for and for every exam the server left out. Two
      refinements (`SyllabusExamRows.reconciled`): on a day both agree on, the
      phone's time of day is kept, because the server only gives a day; and
      when they disagree on the day and the phone's syllabus line named a
      weekday that fits the date it chose (`ExamCandidate.weekdayConfirmed`),
      the phone's reading stands, because the server is given no current date
      and so guesses the year of a date written without one. A phone reading
      with no weekday to back it loses to the server, as does one whose
      weekday fits no year (a typo).
      **Nothing arrives until the backend half is deployed**; an older server
      simply has no `examDates` and the phone reads the text as before.
    - **An announcement.** An announcement task whose title *leads with*
      an exam ("Midterm 1", "Take the final exam"; not "Bring a calculator
      to the exam", `ExamDetection.leadingExamIdentity`) is a found exam
      too (`Assignment.isFoundExam`).
    - **Canvas or Gradescope** list it as an ordinary item and keep every
      rule they had.
    - **One card per exam.** `resolvingAnnouncementDuplicates` also joins
      by exam identity and date (`ExamDetection.isSameSitting`): the same
      kind, number and modifiers within 60 days is one sitting (a
      reschedule, not last year's recycled site), and an unnumbered exam
      against a numbered one, or Midterm N against Exam N, only when both
      are dated within a calendar day. A final is only another final, two
      different numbers never match, a makeup is its own exam. Precedence:
      a feed item, then an announcement, then the syllabus (the order
      `announcementDedupOrder` offers them in), so an announced new date
      replaces the syllabus's; an announcement with no day does not hide a
      syllabus row that has one, and neither does a Canvas or Gradescope
      exam with no due date (the dated twin is the card and the feed row is
      left out of the dashboard, `displaced`; nothing is written onto it).
      The hidden twin stays in the ledger and a tick on it carries to the
      card that is shown only if it was a tick on the same day: the
      tick on the syllabus's Oct 23 midterm does not complete the Oct 30
      one an announcement moved it to.
    - **Rules for a found exam.** It shows for every class that is not
      hidden whatever the class's "announcements on dashboard" and "items
      with nothing to submit" switches say. Past and unfinished, it leaves
      the dashboard like any announcement task (finished, it stays in prev);
      a feed exam keeps its normal overdue behaviour. It gets the ordinary lead-time reminders and never the
      loud 10-minute alert (`NotificationScheduler.loudAlerts` skips
      `isFoundExam`: the syllabus's rows are `.event` and already out, but
      the announcement extractors file every exam as a submission). A
      syllabus exam is in the megaphone's found list since 2026-10-18 (it
      was left out before, as found in no announcement), and its card
      says "from syllabus".
  - **Facts on cards** (2026-11-04, `v10`, behind `FeatureFlags.appliedFacts`;
    nothing has been watched on a device; the backend went live on
    2026-11-05 and six real facts exist, but none had reached a phone when
    this was written). A card the instructor
    cancelled leaves **todo**, stays in **all** tagged `cancelled`, and
    nothing is completed or deleted. A moved date shows the new date with
    the old one small and struck through, tagged `moved`; a changed scope
    or a note is tagged `changed` and listed on the opened card as the
    instructor's own sentence, linking the post where it is known. The
    opened card carries `undo`, which rejects the fact (it stays rejected
    when a newer fact arrives). A new task from a post is a "from
    announcements" card. Caveats: a cancelled item already overdue appears
    nowhere (todo hides it, all excludes overdue, prev is completed-only);
    a medium-confidence cancel is never applied.
    The **megaphone** sheet is a list of posts with the dashboard's controls
    (Marco, from the phone, 2026-11-06 and 11-07: "should just be one tab",
    "like on the dashboard where it's todo and prev", "all the
    announcements should look the same"): a todo · prev capsule switch
    (`SmoothSegmentPicker`, the view the dashboard's switch is built on),
    the dashboard's class filter menu to its right and the same chip under
    the row. Every row is the same post row (class, date, NEW, title, one
    preview line, an arrow with `go to canvas` or `go to ed` under it;
    Canvas rows open the Canvas Student app). The sheet lists every post
    the phone keeps (the log's 60 days / 300 posts, Ed staff posts
    included; the old 7-day window and the staff-post rule went on
    2026-11-07 when Marco found two posts on the sheet). **todo** holds a
    post while a find from it is open, while a live `new_task` /
    `reschedule` / `cancel` / `scope_change` fact from it has no past
    date, while its stored judgment is an event or task not yet over, or
    while it is under 3 days old (the grace for the unread); everything
    else is **prev** (`AppState.announcementSheetSplit`, pure). The badge
    counts unread posts in todo only. The found task cards and the
    fact rows are the dashboard's and no longer appear on the sheet; a
    new-task fact whose shortened title and date match an item the course
    already lists is redundant (the Dec 14 double final exam). A
    document-level verdict from the model, to replace the recency rule, is
    designed in ROADMAP → Next.
  - **Canvas's own signals** (2026-11-04, behind
    `FeatureFlags.structuredCanvasSources`): Planner ticks and dismissals,
    met module requirements and section due-date overrides now move cards;
    module-only work gets rows. See Architecture.
  - **Nothing to submit** (2026-11-06, owner's call from mockups and a
    phone pass): such a card reads `in class` in the small line under its
    due value, where "late" sits (`SmoothDueValue.secondaryLabel`), so it
    is never taller than its neighbours. Overdue, "late" wins; undated,
    "no date" does. The old "nothing to submit" caveat line under the
    title is gone. Diagonal stripes were tried on the phone the same day
    and rejected as too busy. VoiceOver hears "nothing to submit" as the
    card's value. **Since 2026-11-10 the word is truthful** (Marco: CIS
    3990's Project 2, handed in on a git server, read "in class"):
    `NothingToSubmitLabel.text` says "in class" only for Canvas `on_paper`
    (`onPaperCanvasAssignmentIDsV1`, beside `noSubmissionCanvasAssignmentIDsV1`,
    same per-item update), an `.event`, or a title naming a quiz or exam, and
    "off canvas" otherwise. Only the word: reminders, the Sweeper's silence
    and the auto-file at the due time are unchanged. Compiled and tested on
    the Mac; not on a phone. The missed PHYS 0151 Quiz 7 of 2026-11-09 was
    shown in todo and filed at its due time; nothing loud rings for an
    in-class quiz (`docs/QUIZ_MISSED_2026-11-09.md`).
  - **Where a card came from** ("from announcements", "from ed", "from
    syllabus", `DashItem.sourceText`) shows only in the opened card, under
    the full due date (2026-11-06). The collapsed card's caveat line now
    carries only the fact words: cancelled, moved, changed.
  - **Cards.** Tap a card to open it (full date, "edit date", and since
    2026-10-09 "open in canvas" / "open in gradescope", derived at display
    time by `Assignment.sourceLinks` from the URL the ledger already
    stores; a Canvas+Gradescope pair shows both, manual work and recurring
    tasks show none). An edited date is saved since 2026-10-10
    (`dueDateEditsV1` in `UserDefaults.lhf`, owned by `AppState`,
    `AppState+DueDateEdits.swift`) and is what the card, reminders, the
    widget and the on-device answerer all use; before that it lived only
    in the view model and was gone on relaunch. The context document sent
    to the server keeps the feed date on purpose, because
    `docs/PRIVACY.md` promises due-date edits never leave the phone. The
    ledger is the edit's proper home; defaults is the stopgap that avoids
    a schema migration. On the student's own work the opened card also
    shows "delete" (a one-off task) or "stop repeating" (an occurrence of
    a recurring task), each behind a system confirmation (2026-10-10;
    `OwnTaskRemoval`, `AppState.removeManualAssignment` /
    `removeRecurringTask`). Never on feed items or on preview and demo
    data. Swipe right **or left** to complete it (either way since
    2026-11-12, Marco: "you can swipe it left or you can swipe it right.
    Either one works"; `CompletionSwipe.acceptsCompletion`; the intro's
    practice lesson still teaches swipe-right, at his word, and undo in prev
    stays a left swipe or a tap), with a small paper-scatter animation that
    exits the way the card was pulled. A floating
    button opens **ask**.
  - **Overdue swipe lesson** (2026-11-22, `claude/onboarding-work-f6b7f1`,
    Marco's ask for 3.5.0; compiled and tested, not yet on a phone). A
    student who updates with an unfinished item 5 to 60 whole days past
    its (override-aware) due date (not a calendar event, a nothing-to-submit
    item or one a fact cancelled; since the test pass of 2026-11-22) is shown, once per install, a full-screen
    cover over the dashboard (`OverdueSwipeLessonView`): "not now" top
    right, "swipe right to clear it", "N days late. pull it right once it's
    done.", then their most overdue card with the practice lesson's nudge;
    after the swipe "cleared." / "that's all a swipe does." and a "done"
    button. The swipe is a real swipe: the cover's two closures are the
    timeline's own `vm.commitCompletion` and `vm.complete` +
    `rescheduleNotifications()`, so nothing is written that a dashboard
    swipe does not write. Rules in `OverdueSwipeLesson` (pure; the 5-day
    boundary, the 60-day cap, most overdue first, `shouldShow`), shown-state in
    `OverdueSwipeLessonStore` (`overdueSwipeLessonShownV1` in
    `UserDefaults.lhf`, written at presentation so a kill mid-screen never
    shows it twice). Never in preview or demo (`isUsingFixtureData`), never
    while a reconnect cover is up (left undecided and asked again), never
    during onboarding or behind the wall (the dashboard is not in the tree
    there), and never on a fresh install that did the practice lesson
    (`beginCanvasWalkthrough` marks the store shown). `ContentView.
    decideOverdueLesson()` decides once per process on the first non-empty
    item list. `-LHFForceOverdueLesson` (DEBUG) forces it with the first
    unfinished item, or a practice card six days late, without writing the
    key. Tests: `OverdueSwipeLessonTests`.
  - **Feedback card** (since 3.3.0, 2026-10-27, owner-approved from a
    mockup): under the header, a one-time card ("how's smooth so far?" /
    "takes 2 minutes.", grape speech bubble, ×) styled like the update
    banner (`FeedbackNoticeCard.swift`). Tap opens the form in Safari, ×
    dismisses; either marks the notice's id handled in `UserDefaults.lhf`
    (`lhf.feedbackNoticeHandled.<id>`), so it never returns, and a new id
    shows again. It exists only while the update manifest carries a
    `feedback` object (`FeedbackNotice`, sanitized: https to
    `docs.google.com` or `forms.gle` only), never in preview or demo,
    during onboarding or behind the update wall. Remove the object from
    `lhf-update.json` to stop it without a release. The link carries
    nothing about the student.
  - **Turned in** (how a card knows, read from the code on 2026-10-18).
    A card is done when the student swiped it; when Canvas's grades fetch
    reports its assignment submitted (`submittedCanvasAssignmentIDs`,
    joined on `Assignment.canvasAssignmentID`, which for a calendar row
    is the URL fragment, section-override rows included); when Gradescope's
    scrape says so (`gradescopeSubmitted`, which a paired Canvas card
    takes on); or when Canvas expects nothing online and the due time has
    passed. Both services' answers are kept in the ledger, so a relaunch
    shows what was last seen. The Canvas half needs a saved Canvas login,
    and with none nothing ever flips (Traps, "a card that stays not done").
    It runs on activation and on the 5-minute loop, at most every 15
    minutes, and since 2026-10-23 once at a cold launch too (blind; the
    launch pass under Background). Since
    2026-10-18 (`fix/submission-status`) a module-listed assignment whose
    Canvas id differs from a similar-titled calendar row is its own card
    instead of hiding behind it, and a Gradescope assignment's own name no
    longer counts as its status.
- **Grade Watcher** (`GradeWatcherView`). **Removed from the app by the
  owner on 2026-10-18** (`FeatureFlags.gradeWatcher = false`): no grades
  button, so no route to `GradeWatcherView` or `GradeReportView` in a
  Release build (the DEBUG `-LHFShowGrades`/`-LHFShowReport` launch
  arguments still work), and no "grade posted" notifications
  (`NotificationScheduler.gradeNoticesToPost`, at the posting point).
  Nothing is deleted, and the Canvas grade fetch
  (`AutoSyncCoordinator.refreshCanvasGrades`) deliberately keeps
  running: it is the only source of auto-submitted state, "turned in"
  notices, the 401 session-renewal probe, course intel and
  announcements, and the course-knowledge refresh. Gating that fetch on
  the flag is the wrong fix. What it was, per-course grades from
  Canvas's API with the student's session:
  - syllabus categories (`GradeCategoryMap`, editable in
    `GradeCategoryMapEditor`, with a server-suggested mapping)
  - a "decided" syllabus prediction (`GradeCountPredictor`)
  - per-item/category/course overrides with provenance
  - a "how this is calculated" panel
  - the grade report (`GradeReportView`)

  `docs/grades.md` is the design record.
- **ask / "the tree"** (`AssistantView`). Since 2026-11-11 the shape
  cluster above the greeting on an empty screen hovers: each of its four
  shapes drifts 3 to 6 pt on its own 3 to 6 s loop with a tilt of at most 2
  degrees (`SmoothShapeHover`, a `TimelineView` local to the cluster), still
  while the student types and under Reduce Motion; Profile and every other
  page keep the cluster still (`SmoothFormShapes(hovers:)`, default false).
  Marco: "the shapes could be hovering in a cool way". A chat about your classes: the
  server path for Penn, with the on-device responder as fallback. Either
  way the search over course material runs on the phone (see "ask:
  retrieval is on the phone" under Architecture). Source chips under an
  answer are links when they can be tied to exactly one document
  (`CitationLinks`, 2026-10-10). Its own canned lines are a few words
  ("Couldn't find that.", "answering from your phone.").
  Since 2026-10-22 (blind) the composer has a **mic** at its trailing
  edge on iOS: tap to listen, the words stream into the field
  (`VoiceDictationRules.merged`: the draft as it was, a space, the
  transcript), tap again or tap send to stop; nothing is ever sent by the
  mic itself, because a misheard word must not send a question the
  student never asked. Recognition is Apple's `Speech` framework with
  `requiresOnDeviceRecognition = true`, and the mic is hidden outright on
  a device or language that cannot transcribe locally
  (`VoiceDictationRules.availability` → `.hidden`), which is what lets
  `docs/PRIVACY.md` say audio never leaves the phone. The audio session is
  set to `.record` only while listening and restored afterwards (the
  `AVAudioSession` trap). A 60-second cap stops a pocket tap. The two
  usage strings (`NSMicrophoneUsageDescription`,
  `NSSpeechRecognitionUsageDescription`) live in both `project.yml` and
  `App/Info.plist`, pinned by `VoiceDictationTests`. Not on the Mac (its
  sandbox would need the audio-input entitlement, and nothing there is
  verified). Seen working on Olisa's iPhone the same morning ("mic is
  working perfectly"). Owner's ask of 2026-10-22: "voice mode for the tree AI";
  dictate-then-send was the agreed first version, hands-free with spoken
  answers set aside (`ROADMAP.md` → Next).
- **Degree** (**on in this branch, `degree-progress`, and off on `v12`.**
  On 2026-11-12 it was switched off on `v12`: `FeatureFlags.degreeProgress
  = false`, at Olisa's word, "remove the degree progress thing temporarily
  because I don't think it is ready", so `v12` could go to Marco without it.
  No row in Profile, no read of Path@Penn, nothing deleted; a saved audit
  stays on the phone, and the DEBUG `-LHFShowDegree` argument still opens
  the screen, which reads nothing while the flag is false. Five fixture
  tests in `DegreeAppStateTests` skip themselves while it is off and one,
  `killSwitchOff`, runs only then, so turning it back on is the one
  constant. The same day he asked for the degree work to go on "in another
  branch": that is this one, cut from `v12` `4aadc3c` with the constant set
  to `true` and the "switched off" line taken out of `docs/PRIVACY.md`, so
  here the row, the screen and the reads are all live. Everything below
  describes it as built.)
  (`DegreeProgressView`, `v12`, behind
  `FeatureFlags.degreeProgress`; rewritten 2026-11-10 against the real
  Path@Penn after Olisa's capture; green on the GitHub runner, built for
  iOS on Olisa's Mac and read on his iPhone 17 the same day: the ring and
  the requirement cards drew from his real audit, Known gaps has what is
  still unchecked). Olisa's ask: "see your degree progress, see what
  would hypothetically be your course of action if you switched degrees",
  no course recommendations. Reached from the first row of Profile →
  classes ("degree", with "31 of 40 cu", a percent, or the status line) and
  `DashRoute.degree` (`-LHFShowDegree` in a DEBUG build); Penn only; preview
  and demo show `SampleData.degreeSnapshot()`. **Since 2026-11-27 the
  screen is one page, "the road"** (below); until then it was three tabs on
  a `SmoothSegmentPicker`, **progress · what if · plan**, and the bullets
  after "The road" describe that layout and the parts that survive behind
  it.
  - **The hub (2026-12-09, `claude/degree-hub-61d0de` off
    `design/tab-bar-2026-12-08`, Marco's spec; compiled and tested on the
    Mac, rendered with `ImageRenderer`, never on a phone).** Every bullet after
    this one is history: the conversation page, the stair header, the road
    screen, the foot of the stairs and the ring are gone from the screen, and
    the parts that survive live where this bullet says. Degree mode is now:
    - **Before any audit**, `DegreeStartPage`: the shapes header ("Degree")
      and one lemon button, "Audit my degree", which reads Penn as the
      student's own ask. Nothing is read on opening it. When that audit lands
      the stair moment plays once (`DegreeIntro`: `.full`, a cross-fade under
      Reduce Motion, nothing under VoiceOver), and `degreeIntroPlayedV1` in
      `UserDefaults.lhf` keeps it from ever playing again. A student who
      already has an audit never sees it.
    - **The hub**, `DegreeHubPage`: `SmoothFormHeader` titled with the term
      the student is in ("Fall 2026", `DegreeProgressMath.termTitle`, from
      the date), the status line only while Penn needs the student, a
      "what's left" card (per degree: its name, "9 cu left" from Penn's
      credit sentence or Penn's "53% done", a bar in Penn's shares; "more"
      opens the page), and four large tiles, the more grid's a size down:
      **Plan Classes**, **What's Left**, **Try Another Major**, **Ask**
      (`DegreeHubRoute`, pushed by `DegreeProgressView`'s
      `navigationDestination(item:)`).
    - **Plan Classes**, `DegreePlanClassesPage`: "plan the rest" or "check
      with the planner" (the background planner, unchanged), the run's result
      with undo and "why" (which opens Ask), and the semesters
      (`DegreeRoadView`, now only the road: one cu figure per semester, tomato
      over the load limit, the advisor stop, "+ add" where there is room,
      "+ semester"). The semester and add sheets are unchanged, PCR lines and
      "+N%" badges included.
    - **What's Left**, `DegreeWhatsLeftPage`: the stairs (the only place they
      appear), the goal term as a menu beside them, the key, then per degree
      Penn's figure, the bar with the plan's share in cobalt (drawn, never
      printed) and the expandable blocks. A tap on the stairs plays the stair
      moment and then shows "stairs after jorge selarón, rio ›"
      (`DegreeStairsEasterEgg`; under VoiceOver or Reduce Motion the credit
      sheet opens at once). The stair count is anchored on the catalog term
      (`StairPosition.firstTerm`, the miscount fix ported from the
      `olisa-degree` worktree: one pre-college credit read "step 8 of 8").
    - **Try Another Major**, `DegreeTryMajorPage`: the majors tried so far
      (Penn's figure and how many requirements are open; each opens its own
      audit page) and the search (`DegreeWhatIfSearch`, the former sheet,
      inline; a run scrolls to the top of the page).
    - **Ask**, `DegreeAskPage`: the degree conversation in the wizard's look
      (`DegreeConversationView`: the user's words on an ink bubble, answers
      on a grape spine, the round composer with the star send). The privacy
      line stays; the briefing, reply chips and stair header went. A "new
      chat" button clears the term's conversation.
    Cut on Marco's word: the official audit link ("I would clip that"), the
    "⋯" menu, the ring and its "≈ with plan" and "if approved" lines, the
    "· n planned" counts, the road's headline, sooner line, class counts and
    "≈ work" sums, and the dashboard's foot of the stairs (already gone from
    the tab-bar line). The whole-plan page, the requirements page, the old
    semester table and `DegreePlanView` were unreachable and were deleted.
    `courseReviewWorkLinesByTerm` is still computed in `AppState` and no
    screen reads it.
  - **The stairs, the conversation and Penn Course Review together**
    (2026-11-28, merge of `degree-progress` `9b0114d` into
    `design/selaron-entry`, at Olisa's "merge this new UI with the most up to
    date functional aspects of the degree mode"; 4924/513 green, the
    simulator build checked, on his phone). Where the ratings live now: the
    conversation page reads them for the road's courses when it opens (the
    same automatic run the old page made); the "≈ work N" lines are on the
    road under "the whole plan"; the per-course lines and the "load penn
    course review ratings" tap are in the semester and add sheets, opened
    from there; and each AI plan card in the conversation lists the "≈ work"
    of every semester the edit lands in (`DegreeConversationView.workLines`).
    Ratings are not sent to the AI: the planner and ask reading
    `course_reviews` is ROADMAP → Later, his earlier plan.
  - **Penn Course Review ratings** (2026-11-28, Olisa's call, overriding
    the research's advice to ask Penn Labs first; `docs/PCR_REVIEWS_BUILD_PLAN_2026-11-28.md`,
    the login and API from source in `docs/research/pcr-signin-spec.md`;
    green on the runner, **live on the server since 2026-11-29 (`course-reviews`
    v1), never on a phone**). `PCRPortal`
    signs in to penncoursereview.com in a hidden web view on the Canvas
    login store (Penn Labs' own OAuth through platform.pennlabs.org to the
    PennKey IdP; every hop top level), typing the saved PennKey only under
    `PathPortal.mayFillCredential` and the shared budget, never tapping Duo
    in an automatic attempt and never clicking anything on Platform. Signed
    in is `/accounts/me/` answering 200, read by status only (the body is
    the PennKey and name). `PCRScripts.courses` copies an allowlist of
    course-level fields from `/api/review/course/{CODE}` and the
    percent-open and demand plots; `instructors` never crosses. The phone
    asks the `course-reviews` function which codes it holds (only codes not
    cached fresh), reads up to 15 wanted ones, uploads them with a
    tombstone per 404 (`course_reviews`, no user id; a per-user daily cap
    of 300; data only fills missing or stale rows), and caches
    `course-reviews.json`, cleared with the degree data. Shown: "≈ work N"
    per semester on the road (the app's sum), a muted "pcr · work 2.7 ·
    difficulty 3.1" per course in the semester sheet and the add sheet
    (Penn Course Review's numbers, never in "+N%", never a sort). The
    sheets read automatically; when that cannot sign in they show "load
    penn course review ratings", the student's own tap. A failure after
    the site was reached never stamps the shared PennKey failure clock
    (`CourseReviewFreshness.credentialStanding`). Accepted risk, his word:
    Penn Labs gates this data and storing it for other students is
    redistribution they have not approved. `FeatureFlags.courseReviews`.
  - **The road** (2026-11-27, `4e65269`; Olisa chose it from the three
    directions in `reports/Degree mode design directions.md`: "Build the
    road with the finish that you recommend. Make all the decisions that you
    think are right. I don't care about violating the privacy policy in
    order to prioritize smoothness"; green on the runner at the first
    compile, not yet on a phone). `DegreeRoadView` under the header: "would
    finish · N semesters to go" over the finish term in large type (from the
    planner's summary; with no summary, the last semester holding planned
    courses, "your plan ends", and "check with the planner ✦"; with neither,
    "no plan yet" and "plan the rest ✦"); the earlier finish as one grape
    line, "fall 2028 if 2 answers are yes ›" (`DegreePlanBestCase`, the
    planner's `bestCase`, decoded since this commit), opening the advisor
    questions; one bar per degree at Penn's own percent, the planned share
    in cobalt and the app's "≈" line under it, each opening
    `DegreeRequirementsPage` (the old ring with both cases, legend and block
    cards); a what-if as an extra bar under a grape banner (the ⋯ menu's
    "try another major" opens the what-if sheet); then the semesters as a
    vertical road (`DegreeRoad`, Kit, pure): past folded into one stop,
    now, registered, planned, nothing planned, the advisor's questions as a
    stop before the first planned semester, the finish with a flag, "+
    semester". Every state is a shape and a word. Exactly one next step sits
    on the road: "plan the rest", "ask your advisor" or "room for n more"
    (against a 5 cu load). A semester opens `DegreeSemesterSheet`: its
    classes, a menu per planned course ("move to", "remove"), "+ course".
    **The planner runs in the background** (`AppState.runDegreePlanner`):
    "plan the rest" and "check with the planner" need no chat, and closing
    the advisor questions after changing an answer re-plans by itself
    (`degreeAdvisorQuestionsClosed`). The result shows under the headline
    ("was spring 2029", "plan updated" or "nothing changed", undo, why).
    The chat's history lives in `AppState.degreeAdvisorMessages`, shared
    by both paths. Those automatic sends are new at the owner's word;
    `docs/PRIVACY.md` says when degree data is sent. Gone from the screen:
    the tabs, the degree chips, the overall rings and bar, the sideways
    table and "full view" (`DegreePlanView` and `DegreeSemesterTable`
    remain in the tree, unreferenced by the screen).
  - **The foot of the stairs, built** (2026-11-28, `design/selaron-entry`,
    at Olisa's "build this based off what you would recommend so I can test
    it out on my phone"; spec `docs/selaron-entry/BUILD_SPEC.md`; 4844/503
    green and the unsigned iOS build green; installed on Olisa's iPhone 17 the
    same day, **not yet looked at**). Under the list in todo and all (not
    prev), a `DegreeStairFootView`: a lemon-led tiled step with "degree", the
    semesters left and "would finish spring 2029" (`StairFoot`, Kit, pure;
    the headline is computed in a `.task` keyed on the plan, never in
    `body`). Under "go enjoy life" it is the quiet form (tiles and "spring
    2029 ↑") fading up 0.8 s after the celebration; none while loading, after
    a failed sync or while "checking canvas…" shows. A tap sets
    `AppState.pendingStairEntry` and pushes `.degree` with animations off; the
    degree screen plays `StairMomentOverlay` (680 ms the first time each term,
    `stairMomentFullTermV1`; 320 ms after; a 180 ms cross-fade under Reduce
    Motion, with a still tile band on the road; nothing under VoiceOver). Any
    tap ends it, and an 800 ms watchdog ends it whatever the animation does.
    The steps lie down onto the road rows through `StairStopAnchorKey`. The
    credit "stairs after jorge selarón, rio ›" sits under Penn's footer link
    and opens `SelaronCreditSheet`. Profile's degree row opens plainly.
    DEBUG: `-LHFStairMomentAlwaysFull` (gone with the foot on 2026-12-09). Unseen: the timing on a phone, whether
    the tiles land on the rows, whether the no-animation push really drops
    the slide, the foot's pin to the bottom with the empty states.
    **Revised the same day** at Olisa's word ("I want the steps to be pure
    yellow get rid of the red. I also want a simpler design ... the
    animation opening the steps should be simpler and longer"): every tile is
    plain `smoothLemon` on paper grout (no red band, accents, motifs or state
    tiles), and the moment is two phases, the steps rising one by one from
    the bottom left, then the stair fading into the road (1.4 s the first
    time each term, 0.7 s after; watchdog 1.8 s). The quarter turn, the
    lie-down and the road-row anchors are gone. 1.4 s is above the
    research's 600 to 800 ms ceiling by his choice; a tap still ends it.
    4848/503 green, iOS build green, installed on his phone, not yet seen.
    **Ideas only, the same day** (his "only come up with ideas and mock ups
    for now"): the foot without a forecast (steps lit to now and the goal,
    the eighth semester or the one the student names, at the top), a slower
    2.4 s climb ending on the goal, and a simpler degree page led by talking
    with the AI (recommended: the conversation as the page, with a staircase
    header and what-ifs as two staircases).
    `docs/selaron-entry/DEGREE_CHAT_IDEAS.md` and `degree-chat-mockups.html`.
    Not built; waiting on his pick.
  - **Degree mode as a conversation, built** (2026-11-28,
    `design/selaron-entry`, at Olisa's "redesign entire page based of what I
    said earlier as well as all your conversation based suggestions"; spec
    and "As built" in `docs/selaron-entry/CONVERSATION_PAGE_SPEC.md`;
    4888/508 green, iOS build green, on his iPhone 17, not yet looked at).
    First the ball on the stairs (`StairPosition`, pure): the dashboard foot
    shows the stairs solid to now, outlined ahead, a ball on the current step
    and "step 5 of 8 · ⚑ spring 2028", no forecast; the entry climbs the ball
    step by step to now (about 3 s the first time each term, capped at 4;
    under 2 s after). The goal is the student's (`degreeGoalTermV1`, set from
    the page or from a target the planner reads in their words), else the
    plan's target, else the eighth fall or spring semester. The degree page
    (`DegreeProgressView` → `DegreeConversationView`) is now: a top bar with
    the status line and a ⋯ menu (the whole plan, what's left, try another
    major, official audit, the Selarón credit); a stair header (tap a step to
    ask about it, the goal to change it, the degree name for what's left); a
    briefing written on the phone (`DegreeConversation.briefing`, no model
    call) with reply chips; the conversation; a docked composer with
    on-device dictation. What-ifs answer with two staircases; AI edits still
    apply at once, each as a card with keep and undo (his earlier rule; the
    accept-first idea was not built). The conversation is kept on the phone
    for the term (`degree-conversation.json`, deleted on disconnect;
    `docs/PRIVACY.md` says so). Near Penn's registration windows (Oct 20 to
    Nov 20, Mar 20 to Apr 20, an approximation) the foot reads "plan spring
    2027 ↑" and the briefing says so. The old road, bars and planner buttons
    live behind "the whole plan", unchanged; the old chat sheet is gone
    (`DegreeAdvisorView` is a namespace of pure helpers now).
    **Fixed the same evening from his screenshot**: the foot's stairs drew
    3.5 pt dots for the steps behind, one empty rectangle per step ahead, and
    a white box (the drawing's own paper background) inside the card. Now
    two columns of near-square tiles per step, the steps ahead outlined tile
    by tile, no background, the card's stairs 104×40. The climb is slower at
    his word: rise 1.3 s, a hop 0.48 s, hold 0.8 s, fade 0.6 s (4.6 s at step
    5, capped at 5.5); later entries rise 0.25, hop 0.24, hold and fade 0.45
    (capped at 2.8). On his phone; not yet looked at.
    Then, from his next screenshot ("still not what I sent you"), the stairs
    follow the mockup's own drawing rule exactly (`stairsSVG` in
    `degree-chat-mockups.html`): square tiles about a step's width / 2.2 (5
    to 12 pt), as many columns and rows as fit, outlines in the same lemon as
    the filled tiles (the olive outline read as a browner stair), card stairs
    120×34, quiet 140×30. The ledger rehearsal flake (Test baseline) failed
    once in that full run and passed alone.
    Then "use my model everywhere": the card form is gone. The foot is the
    quiet form in todo and all as well as under "go enjoy life": the stairs
    centred on the page (188×40, the model's 140×30 scaled by 1.34 because
    the mockup phone was 300 pt wide), a ball of 8 pt, and one line,
    "⚑ spring 2028 ↑" (`lhfMono(13)`); it fades up late only under the
    celebration. The registration line moved off the foot (the briefing
    still has it). Checked in the iOS simulator against his screenshot before
    it went to his phone. (The script once installed onto a booted simulator;
    `degree-progress`'s `e3ca745` made it never pick one.)
  - **The way in, proposed: the Selarón stairs** (2026-11-28, branch
    `design/selaron-entry`, design only, **no Swift changed**; Olisa: degree
    mode should "celebrate and champion the Escadaria Selarón" in how a
    student opens it). Three options drawn and a short stair moment shared by
    all: steps built from his grammar (his red on the sides as
    `smoothTomatoInk`, the flag's colours as teal, lemon and cobalt, original
    geometric tiles, never his tiles, his pregnant-woman motif or donated
    tiles), then a quarter turn so the stair lies down as the road, each
    step's top tile landing on its stop's marker; 680 ms the first time, 320
    after, a tap ends it, Reduce Motion a 180 ms cross-fade. Options: (a) a
    stair button bottom-left mirroring ask; (b) a swipe left that must start
    in a right-edge strip or on the header, since a swipe on a card completes
    it; (c) "the foot of the stairs", a tiled step under the last card with
    the finish term, tap (or pull past the end) to climb. Recommended: (c),
    Profile row kept. Credit: "stairs after jorge selarón, rio ↗" on the
    road. `docs/selaron-entry/README.md` has the options, the rules and six
    open questions; `docs/selaron-entry/mockups.html` the playable mockups;
    `reports/Selarón stairs degree mode entry.md` the research. Waiting on
    Olisa's pick; the build spec follows it. Revised the same day at his word: yellow leads
    (Smooth's lemon as Brazil's yellow, red only a side band), and the foot
    never changes when "go enjoy life" appears; under it, it fades up
    quietly after the confetti, and never on a false empty.
  - **Progress.** A student in two degrees gets a chip per degree above the
    ring (`AppState.selectDegree`, `degreeSelectedIDV1`); the degrees come
    from the student's record, so nobody is asked to pick one. A teal ring
    at Penn's own percent for the degree, with "x of y cu" taken from Penn's
    sentence in the degree block (`PathAuditDecoder.creditTotals`), then one
    card per audit block ("Major in …", "General Electives", …) with a bar
    in teal / marigold / rule-grey for met / in progress / open, expanding
    to its rules: taken and registered courses as class-coloured chips
    ("· now" while registered), options still open as ghost chips, Penn's
    notes as quiet lines. Penn's empty synthetic blocks are skipped. Footer:
    "path@penn's reading · official audit ↗".
  - **What if.** One searchable list of Penn's public programs (1,049 on
    2026-11-10). Picking one shows a button per change Penn's own rules
    allow, `PathWhatIf` mirroring the page's script: "switch to", "add
    major", "add minor", "add concentration"; the result is the same block
    list under a grape "what if" tag with one summary line. The last eight
    are kept as chips (four until 2026-11-12).
    **Options row** (2026-11-12, Olisa, undeclared in Wharton: "the
    hypotheticals should factor in the fact that I have to pick a
    concentration … and allow me to look at different possibilities";
    green on the runner at `906f9c6`, not on a phone). Above the chips, a row of the selected
    degree's sibling programs, headed "concentrations" for college `WU` and
    "majors" otherwise (`DegreeOptions`, Kit). His read of the public
    catalogue that day showed a Wharton concentration is a *major* row in
    Penn's data (`FNCS-BS` "Finance BS" and sixteen siblings), so a tap runs
    the page's `new-program` change for that row through the row's own info
    (`AppState.runDegreeOption`), never `add-conc`. The rows are chosen from
    the catalogue code alone (`MAJR-DEGC[-CONC]` with the student's degree
    code, minus their own program and a no-concentration twin); the code's
    shape only decides what is shown. A tried chip carries its ring percent
    ("finance · 58%"), from `DegreeSnapshot.optionScores`, a small score per
    degree and program that outlives the audit leaving the recent list. Only
    a switch records a score.
    **Typed search** (2026-11-13, Olisa, from the what-if tab on his phone:
    "I should be able to search the concentration I want to add within
    search instead of swiping left with so many options. There should be a
    way to distinguish within search adding/switching concentrations vs
    switching majors. Incorporate AI to make this as smooth as possible";
    green on the runner at `58e9391`, not on a phone). The tab now opens
    with a search bar ("search concentrations, majors, minors") where the
    "switch or add…" button was, and the options row keeps only the options
    already tried, with their percents; the full list moved into the sheet.
    `DegreeWhatIfSheet` is sectioned: concentrations, majors, minors, other
    programs, with scope chips (all · concentrations · majors · minors) and
    one line under each row saying what it is ("concentration · wharton",
    "major · instead of computer science", "minor"). A row that is a sibling
    of one of the student's degrees runs in one tap through
    `AppState.runDegreeEntry`, which selects the degree the row belongs to
    first, so a Wharton concentration picked while the engineering degree
    is on screen is filed, and scored, under Wharton. Any other row opens
    Penn's allowed changes under itself, as before. The words are read
    (`DegreeProgramSearch`, Kit, pure): "add a math minor", "switch to
    econ", "finance concentration" set the scope chip and put the matching
    change first and filled (`preferredPlan`); the rest is matched by exact
    word, prefix, one typo for five letters or more, initialism ("cs"), the
    code's first part ("fncs") and a short alias table ("stats", "acct",
    "poli sci"). The classification (`entries`) is from the code's shape and
    decides only what is shown and under which word; what is sent to Penn
    still comes from the row's own info through `PathWhatIf.plans`.
    **The AI is Apple's on-device model, and only a helper**
    (`DegreeSearchAssist`, `OnDeviceLanguageModel.reply`): when a search
    finds fewer than three rows, the model is asked for up to six subject
    names, and those names are looked up in the catalogue (`related`), under
    a "related" heading with a sparkle. Nothing the model says is shown
    unless Penn lists it; without the model (older phones, Apple
    Intelligence off, the test runner) the same slot is a looser text match
    (`loose`). A server model was rejected: `docs/PRIVACY.md` promises that
    nothing about the degree goes to the server, and a round trip per search
    is not smooth. `docs/PRIVACY.md` gained "Searching programs". Results
    are computed in one `.task(id:)`, never in `body`. Known and accepted:
    the student's own program is listed as a plain major; "finance
    concentration" finds nothing for a student whose degrees have no
    concentration rows; a search that names a kind and then taps "all" drops
    the kind.
  - **Plan** (2026-11-10, Olisa from his phone: "a table feature where you
    can build a sample course load for the next semester or rest of your
    time at Penn"; written the same hour, green on the runner at `78c4a77`,
    not yet through `xcodebuild` or on a phone). `DegreePlanView`: one 168pt column per
    semester, scrolling sideways, starting at the semester after this one,
    fall and spring only, "+ semester" up to ten. A column lists what the
    audit shows as registered for that term (fixed chips), then the
    student's own courses, each removable, with "fits · <requirement>" under
    one that Penn lists among the options of a requirement still open
    (`DegreePlanMath.coverage`, first match, Penn's order). "+ course" opens
    a sheet: type a code, or pick from "still open on your audit", Penn's
    list untouched except for what is already planned or taken. The word is
    "fits", never "satisfies". (Nothing was ranked and "no recommendations"
    was the rule until 2026-11-13; see Guided planning below for what the
    sheet lists now.) The plan is the student's own work, so it has its own
    file (`degree-plan.json`, `DegreePlanStore`), is backed up with the
    phone where the audit is not, and is deleted with the rest on
    disconnect. It never reaches Penn: Penn's audit request carries the
    record's own `plan`, which this is not. Not built: course search by
    title, summer columns, and running Penn's audit with the plan.
  - **The semester table, in every tab** (2026-11-11, Olisa after seeing
    his two real degrees: "a table in every tab with each potential semester
    and classes you take. and you be able to drag and switch classes
    around"; green on the runner at `20485d0`, not yet through `xcodebuild`
    or on a phone).
    `DegreeSemesterTable` is the plan tab's table made into one view and
    placed under the ring in progress and what if as well, given the audit
    its host is drawing so "fits" follows a what-if. Columns come from
    `DegreeTimeline.columns` (Kit, pure): past semesters and the current
    one hold what was taken (fixed chips, "· now" for the current), future
    ones hold what is registered (fixed) and then the student's planned
    courses, and it opens scrolled to the current semester. A planned chip
    drags (`.draggable` with its code as a string) onto another future
    column, or onto a planned row to go before it
    (`DegreePlanMath.moving`); nothing else moves, because a taken or
    registered course is Penn's fact and not the student's sketch.
    **Where the past and current columns come from** (same day, after
    Olisa's masked console read of the record): Penn's audit carries no term
    for a course (`AuditCourse.termCode` is always nil from
    `PathAuditDecoder`, which is also why the plan tab's "registered" rows
    never showed), so `PathScripts.history` reads the record's two term maps
    and sends course codes per term and nothing else; `PathHistory.timeline()`
    takes a finished term from the completed record and a term that record
    does not have yet (the one in progress, any ahead) from the registration
    record; `refreshDegreeAudit` stores the result in
    `DegreeSnapshot.history` and keeps the last one when the read fails.
    `docs/PRIVACY.md` changed in the same commit: the course-per-semester
    list is now read, and stays on the phone.
    **Full view** (2026-11-12, Olisa: "fit the entire class table on one
    page maybe with multiple rows. there should be a button"; green on the
    runner, not on a phone). A "full view" button above the strip opens
    `DegreeSemesterPage` (a full-screen cover on iOS, a sheet on the Mac):
    the same cards in rows, `DegreeSemesterTable(layout: .page)`. It tries
    the fewest columns first and adds columns until the whole table fits the
    screen's height (`ViewThatFits` over plain rows,
    `DegreeTimeline.pageColumnCounts`, cells never under 112 points), and
    scrolls only when no count fits. Drag, remove, "+ course" and
    "+ semester" are the strip's own code. The current semester has a "now"
    tag on its header there in place of a word after every chip.
  - **Both degrees** (2026-11-12, Olisa, a dual-degree student, from the
    `degree-progress` build on his phone: "There should be a way for me to
    see my overall progress as a dual degree and plan towards that"; green on
    the runner at `6f6f0c3`, not on a phone). A student whose record lists
    more than one degree gets a first chip, "both" (`degreeShowsOverall`,
    kept in `degreeOverallScopeV1`). It draws a ring per degree at Penn's own
    percent (tap one to open that degree; a degree not read yet holds its
    place with an empty ring), one bar adding up Penn's rule counts across
    the audits ("both degrees · x of y"), the semester table, and each
    degree's requirement cards under its name. (A "counts in both" row of
    every course Penn applied in both audits sat under the bar for a few
    hours; his first look at it on the phone was 27 chips of classes he
    already knew he had taken, "I don't think the counts in both section in
    necessary either", and it was removed the same evening.
    `DegreeOverall.sharedCourses` stays in the Kit, unused by the screen.) **There is no combined percent, on
    purpose**: Penn publishes one audit per degree, and a figure made from
    two would be this app's opinion shown as Penn's; a test keeps the word
    "average" out of the screen. Planning reads every degree wherever the
    table appears: a planned course gets one "fits" line per degree whose
    open requirements list it ("fits · computer science · …", two lines at
    most), "+ course" lists what is still open in each degree under its
    name, and in the what-if tab the audit being tried stands in for the
    selected degree, so a Wharton concentration is planned beside the other
    degree. The model is `DegreeOverall` (Kit, pure; `fits` is the existing
    coverage rule called once per audit); `AppState.degreeAudits` pairs each
    degree with its audit (the selected one from `current`, the others from
    the shelf), and a refresh now also reads the other degrees' audits onto
    their shelves when they are missing, stale or the read was forced
    (`ensureAllDegreeAudits` asks for that the first time "both" opens, at
    most once in ten minutes). The sample data is a dual-degree student, so
    preview and demo show it.
  - **Planned progress** (2026-11-12, Olisa, filling spring 2027 in the
    table on his phone: "It should show the progress towards my degree going
    up as I pick potential new classes as I try to fill the rest of my
    calendar table"; green on the runner at `7f9fc23`, not on a phone).
    `DegreeProjection.make(plan:audit:)` (Kit, pure) lays the plan against
    one audit: every open or in-progress rule that lists options has a
    remaining need (credits when Penn states them, else courses, else one
    course), a planned course goes to the first such rule in Penn's order
    that lists it and still has room, and one that arrives after the need is
    spent is kept as overflow that adds nothing. A course already on the
    audit is skipped. A parent rule with no options of its own is as full as
    its unmet children on average. The screen draws the result as its own
    cobalt layer under its own word, "planned": an arc after the done arc on
    each ring with "≈ NN% with plan" under it, a segment on each block bar
    and on the "both degrees" bar, "· n planned" beside Penn's counts, and
    planned chips inside the rule they are laid against (the legend gains
    "planned" only while something is). **Penn's number in the middle of the
    ring never changes, and nothing planned is called met.** The percent is
    this app's estimate, which is why it carries "≈": the sum of fills over
    open rules, divided by the rules that are open or in progress, applied to
    what Penn's percent leaves (`ringShare`, `ringGain(base:)`). An
    in-progress rule keeps its planned chips but adds nothing to the shares,
    or the bar would draw it twice. Known limits: a planned course no open
    rule lists (a free elective, a requirement Penn describes in words) moves
    nothing; and two rules with the same id in one block would share a
    projection entry. (Until 2026-11-13 the "fits" line under a chip was the
    older first-match rule and could name a different requirement from the
    one the projection counted; Guided planning, below, made them one.)
  - **Guided planning** (2026-11-13, Olisa: "When you are adding courses to
    your plan it should guide you and only recommend courses that contribute
    to your degree. classes that contribute to a higher percentage of
    completion to your degrees should be highlighted differently compared to
    classes that don't"; green on the runner at `c7f9ee9`, not on a phone).
    **This reverses the rule the plan tab was built under** ("nothing is
    ranked: no recommendations is still the rule", the Plan bullet above),
    and the reversal is his. `DegreeContribution` (Kit, pure) uses the same
    projection as the planned arc. `planned(plan:audits:)` is what each
    planned course is worth: the estimate with it minus the estimate without
    it, per degree. `suggestions(plan:audits:history:)` is what is worth
    adding: every option Penn lists for a requirement still open, in any of
    the student's audits, that would be laid against a requirement with
    room, sorted by points added, then by how many degrees it counts in, then
    Penn's order. A course whose requirement the plan already fills is left
    out. The add sheet (`DegreePlanAddSheet`) lists those under "counts
    toward your degree" with a "+N%" badge (filled cobalt when the course
    counts toward two degrees, tinted otherwise; none under half a point) and
    the requirement under each row; typing filters the list, and a typed code
    nothing matches can still be added, under a line that reads "not on an
    open requirement". In the semester table a planned course that counts
    keeps its class colour and shows "+N%"; one that does not is greyed with
    the same line (never while no audit is loaded). The "fits" lines now come
    from the contribution model, so a line and the arc name the same
    requirement. What survives of the old rule: every course offered is one
    Penn itself lists for an open requirement, the percent is this app's
    estimate, and the screen never says "recommended" (a test holds that).
    The list is computed once in the sheet's `.task`, and the per-audit half
    of a projection is a layout kept for the last eight audits
    (`DegreeProjectionLayoutCache`), because one projection per candidate
    would otherwise normalize every option of every requirement each time.
  - **Plan with AI** (2026-11-14, Olisa, from the add sheet on his phone:
    "The recommender seems to be only recommending courses for cis even
    though I have two degrees. Additionally I want to use a better model for
    these recommendations and don't mind saving user degree data to the
    server. I currently don't see where the AI aspect comes in. There should
    be a chatbot to ask questions and have it add courses for you"; green on
    the runner at `a8956fc`; the function went live the same day at his go,
    version 1; nothing is on a phone and no question has been asked). A sparkle button floats bottom-right on the degree screen
    (`degreeAdvisorAvailable`: the feature on, and a backend client or the
    demo) and opens `DegreeAdvisorView`, "plan with ai": three starter
    questions, one line saying what is sent, a chat. A message goes to the
    new Edge Function `degree-advisor` with `DegreeAdvisor.brief` (Kit,
    pure): a text document built from the audits the tab is drawing (so a
    what-if on screen is what it plans against), the semesters, the plan and
    the app's own worth estimates; the future terms it may touch (the
    plan's, then following ones, eight in all); and the course codes it may
    add (Penn's options for open requirements, minus taken, registered and
    planned). The model answers in at most 120 words and may return `add`,
    `remove` and `move` actions. **Two checks stand between the model and
    the plan**: the server drops any action outside the lists it was sent
    (`buildDegreeAdvice`), and the phone applies what is left against the
    live plan (`DegreeAdvisor.apply`), skipping anything not in its own
    list, already planned, or in a term it cannot reach without a gap. Edits
    are applied at once and listed on a card under the answer ("added CIS
    4710, CIS 4010 · fall 2027") with `undo` on the latest one, which puts
    the earlier plan back. The conversation lives in the screen's state and
    is gone when the screen closes. The model is
    `LHF_DEGREE_MODEL` (default `anthropic/claude-sonnet-5.5`) with
    `LHF_DEGREE_FALLBACK_MODEL` (default `anthropic/claude-haiku-5.5`), strict
    JSON schema, low reasoning, 1,500 tokens, the daily quota `ask` uses; the
    function retries on the fallback when the provider refuses the primary's
    name (400 or 404), because the id could not be checked from the cloud
    session. Nothing is stored server-side. The prompt forbids inventing
    course codes, prerequisites or offerings, and says a planned course
    "would count toward" a requirement, never that it is met. What the model
    cannot do: add a course Penn's audit does not list as an option (a free
    elective, a requirement Penn describes in words), on purpose.
    **The first real question, the same day, and what it changed
    (`f86c778`, green on the runner).** On his phone: "plan out the rest of
    my schedule so I can graduate on time with a cs major and Wharton finance
    concentration". It answered at once, added CIS 4230 and MATH 2400 to
    spring 2028, refused the concentration ("your Wharton degree shows the
    concentration as undeclared, and the audit lists no finance
    requirements") and contradicted itself in the text ("Correction: I added
    only…"). His verdict: "It should be able to do this." So: (1) the
    request carries `programs`, the catalogue rows that stand in for exactly
    one of the student's degrees (`DegreeAdvisor.programs(from:)`: entries
    with a `degreeID`), and the model may answer `whatIf`, a program code,
    in place of a plan; the phone then reads that audit from Penn
    (`runDegreeEntry`, or the add-concentration plan for a concentration of
    the student's own major), swaps it in under the label "finance (what if,
    not declared)" and asks the same question again with `programs: []`,
    the loop guard: at most one Penn read and two requests per send. The
    chat keeps those audits for the rest of the conversation
    (`activeAudits`) and shows "read path@penn's audit for finance" above
    the answer. (2) The schema's order is `actions`, `whatIf`, `answer`, so
    the decision exists before the sentence about it. (3) The prompt defines
    a whole plan (a course for every open requirement that lists options, as
    many as its need, where the plan ends, what Penn lists no options for);
    reasoning effort medium, 4,000 tokens, 60 actions. The response also
    names the `model` that answered, kept on the phone as
    `lastDegreeAdvisorModelV1`, because the function log could not be read
    from the cloud session and nobody knows which model wrote that first
    answer.
    **The second real question, 2026-11-15, and picks (`452a47c` server,
    `8023e78` phone).** "can you fill out classes for me to graduate on
    time with a mgmt concentration at Wharton": the what-if round trip
    worked on a device (it read Penn's audit for management (general)),
    but it placed two courses and handed back a dozen requirements
    because Penn lists no course for them (general management electives,
    business breadth, humanities, global economy, cross-cultural, foreign
    language, technical electives); and the table greyed its ACCT 1020 as
    "not on an open requirement", judged against the undeclared audit.
    Olisa: "Still not working." So: a requirement Penn describes only in
    words (open or in progress, no children, no concrete option) is
    tagged `R1`... in the document and sent as `requirements`; the model
    may `add` a **pick** for one (`for` = the tag); the server keeps it
    only if the code is Penn-shaped, matches the requirement's Degree
    Works wildcards, and exists in Penn Labs' catalogue for this or the
    next semester (`_shared/pennCourses.ts`, the code alone is sent), and
    returns its title and credits; the phone checks the tag, the
    wildcards, taken and planned again. A pick is stored with its
    requirement (`PlannedCourse.pickRuleKey`, `pickLabel`, optional), counts
    toward that requirement in the projection, and reads "your pick ·
    <requirement>" in the table. Wildcard options ("MGMT @") are patterns,
    never courses. The document gains Penn's words for a rule and a FINISH
    line (the eighth fall or spring semester from the first in history).
    Closing a chat that read a what-if opens the what-if tab. DEBUG builds
    write the last brief and the rule tree to the app container
    (`scripts/read-advisor-brief.sh` copies it off the phone), because
    nobody has seen what Penn's word-only rules hold: whether they carry
    wildcards, `infoText`, or nothing. Whether Penn counts a pick is
    Penn's to say, and the answer tells the student to run the plan in
    Path@Penn. Compiled green at the first attempt: 4022 tests / 382
    suites, the unsigned iOS build, Deno 747 (run 43740485434 at
    `8023e78`); not yet on a phone.
    **The third real question, 2026-11-15, and rounds (`06d9a30` server,
    `335ec9a` phone).** He asked for both degrees, finance, by spring
    2028, and to go to 7 cu. Three faults, read from the function log
    (now readable: the Management API's `analytics/endpoints/logs` takes
    SQL over one table named `logs`, with `timestamp` and
    `event_message`): every request answered 200, so "couldn't reach
    smooth" was the phone's 60-second timeout giving up on a slow
    whole-plan answer; the prompt's "never above 6 cu" made the model
    refuse his own load; and one answer filled neither degree (picks 9
    kept 6, 6 kept 3). So: the student's explicit instructions override
    every default; the document carries STILL NEEDED (the projection's
    unfilled requirements, tagged or marked "options in ADDABLE"); an
    answer flags `planning`, and the phone then sends "continue the
    plan…" by itself, up to three rounds, naming the picks Penn Labs did
    not list (`dropped`); the call waits 150 s and retries once ("still
    working…"); reasoning is low on every round; picks are also looked up
    in the last two years' semesters. Green at the first attempt: 4032 /
    382, the iOS build, Deno 755 (run 43744564579 at `335ec9a`). Not on
    a phone yet.
    **The deterministic planner, 2026-11-15/16 (`738bf42`..`4083bc0`).**
    Four attempts had shown that one model call cannot read two audits and
    plan: it filled placeholder rows, never counted a course toward both
    degrees, ignored Penn's load rules and could not say the request did not
    fit. A plan Olisa had made by hand with real catalogue data (attribute
    lists, the CIS elective list, arithmetic) got it right, so the
    arithmetic now lives in code (`backend/supabase/functions/_shared/
    degreePlanner/`): `requirements.ts` reads the audits into slots,
    `catalog.ts` fetches Penn Labs' public course API (attribute searches,
    course lists, details) and the CIS technical-elective list, `planner.ts`
    fills slots with cross-degree double counting under `policy.ts` (one
    course per degree per slot, Wharton's within-degree pairs only as
    petitions, 5.5 / 6.5 cu loads, 2 cu a summer and 4 in all, senior
    project fall then spring, Wharton fundamentals before the capstone) and
    schedules three scenarios (standard, summer, approved) plus the
    student's own load, and `engine.ts` runs it under a hard 25-second
    deadline with a second pass for prerequisites. In `degree-advisor` a
    request with `structured` (the audits, the history, the current term;
    the phone sends it since `c034965`) makes the first model call read
    only the intent (target term, load, summers, requirements the student
    calls done), runs the engine, and a second call explains the result in
    at most 170 words and, when asked, drafts an email to the advisor; the
    response carries `plan` and `email`, and the phone writes the schedule
    into the plan table (`DegreeAdvisor.applyEnginePlan`), with "ask
    advisor" on petition courses. Requests without `structured` take the
    old path. An independent review found the budget unenforced and input
    unbounded; both fixed in `4083bc0` (deadlines on every fetch, 70 s for
    the intent call, 130 s for the explain call, caps on slots, codes and
    the cache). A live dry run on a GitHub runner
    (`scripts/penn-catalog/dry-run.ts`, the `penn-catalog` workflow; the
    cloud session cannot reach Penn Labs) over the synthetic audit fixture
    read 2,218 courses in about 6 s and planned in under a second: 25.5 cu
    left (30.5 without double counting), fall 2028 with summers, spring
    2029 without, and spring 2028 out of reach even at 6.5 cu, which
    agrees with the hand-made analysis of Olisa's own case. Known limit:
    Penn Labs' `prerequisites` field is empty for most courses (CIS 4000's
    included), so prerequisite order rests on the explicit rules; a
    language course above the first level carries a placement-exam note.
    **Deployed as version 7 from `4083bc0` on 2026-11-16 at Olisa's go**
    (`ask` 24, `sync` 31 unchanged; it answers `OPTIONS` 200 and an
    unsigned POST 401). Deno 835 passed; Swift unchanged since 4046 / 383
    green with the iOS build (run 43750193079 at `c034965`).
    **Asked from his phone the same evening (recording 19:25 EST) and
    fixed (`b84f54a`, `9c45e21`, live as version 9).** Both questions
    answered in about 12 s (logs: engine 6.3-6.8 s, 24 slots), and the
    schedule landed in the table, but it left 25.5 CU (finance) and 26.5
    (management) where the hand plan found 24.5 with no approvals: the
    planner gave an "Area List" its own course when the CS curriculum
    counts it as a CIS elective; it listed the petitions without ever
    planning with them, so spring 2028 read "not met in any scenario";
    it planned FNCE 7210, an MBA course; and one unfilled row had no
    label. Now an area list shares a course with the CIS elective slot
    (automatic), a "best" scenario plans at 6.5 cu with summers, the
    petitions approved and the language placement exam (chosen only when
    nothing else meets the target, its assumptions in one note), courses
    6000+ are planned only when Penn names them, and breadth with the
    concentration is no longer offered as a petition (Wharton refuses it).
    The live dry run then read 24.5 CU with no approvals and spring 2028
    in the best case, as the hand plan did. Deno 842. Not yet asked again.
    **Where the rules should come from (2026-11-26).** `policy.ts` is one
    student's case written by hand. `docs/research/degree-data/` is the
    inventory Olisa asked for of every source of degree and counting rules
    at Penn (`SOURCES.md`, `RULES.md`, `DESIGN.md`, `OPEN-QUESTIONS.md`);
    read `SOURCES.md`'s first two sections before trusting a line of it,
    because 67 of its 105 rules are search-reported and unverified. What
    is verified live, from a GitHub runner
    (`scripts/penn-catalog/probe-path.mjs`): Path@Penn's
    `programs-v2-list` and `programs-v2-info` return every program's
    Degree Works template without a sign-in (1,049 programs; the real
    codes are `CSCI-BSE-NCON`, `MGMT-BS-GEN`, `FNCS-BS`, and an unknown
    code answers `{}` with 200), with Penn's own `NONEXCLUSIVE`
    (ShareWith), `MAXCLASS`, `MAXCREDIT`, `MINRES` and pass/fail
    qualifiers, and the course `details` route returns attributes with
    names, enrollment restrictions and `prereqs_from_cim` (filled for some
    courses only). Nothing in the planner used any of it that morning.
    **Rules verified, policy corrected, packs wired in (2026-11-26, later;
    `b54981b` onward; Deno 902 / 0 in the cloud container; **live as
    `degree-advisor` version 10 since 2026-11-26 about 21:56 UTC, from
    `2b8a3a9`, at Olisa's go**; it answers `OPTIONS` 200 and an unsigned
    POST 401, and no real question has been asked of it yet).** Olisa: "do all 3 in
    order". (1) `scripts/penn-catalog/verify-rules.mjs` crawled 579
    official pages from a runner (Wharton's undergraduate site by its
    sitemap and the 2025-26 handbook PDF, the Engineering handbook, the
    College's pages through the archive because the live site answers a
    runner 403, the Nursing handbook, the catalog read live with a browser
    User-Agent) and searched all of them for every quoted fragment of the
    73 unverified rules; `RULES.md` now has 108 rules: 79 verified (22
    scribe, 10 CIS, 47 page), 20 partly, 4 corrected, 1 conflicting, 4
    not found. Five things in `policy.ts` were wrong and are fixed
    (`fc6ed1a`): Engineering's summer limit is 4 cu a summer, 2 a
    session, with no total across summers (the planner's "4 in all" was
    invented); Technology/Innovation/Analytics and Global Economy courses
    "may not be counted toward any other requirement" and "no petitions
    will be considered", so the flex + concentration petition is gone,
    **which also removes an assumption of the hand-made best case of
    2026-11-16 (MGMT 2670 for both)**; a Wharton + Engineering student
    meets the Wharton capstone with the BSE senior design project, so
    that slot is left out with a note; any dual degree with Engineering
    needs 46 cu (a row and a note when the plan ends short; no filler is
    scheduled); a load above 5.5 names who decides in each school. (2)
    `docs/research/degree-data/capture-audit-shape.js` is a console
    snippet for Olisa's own signed-in audit that prints field names only
    (tested against a fake page seeded with marker secrets); not yet run
    by him. (3) `fetch-programs.mjs` pulls 398 undergraduate templates
    (388 real, 10 are Penn's `<errors>` answer) to the orphan branch
    `penn-data-raw`; `xml.ts` + `pack.ts` parse them (5 of 4,041 course
    lists unread, one text); `build-packs.ts` writes one pack per program
    to the branch `penn-data` (a template is resolved for its own
    program, so one block id differs between programs: 36 of 254);
    `packJoin.ts` joins an audit to its pack (block id, else type and
    title; rule by label) and `policy.withinDegree` asks Penn's ShareWith
    data first, the hand rules only for a slot no pack covers. The engine
    reads the packs from `raw.githubusercontent.com` at the commit pinned
    in `packData.ts` (`PENN_DATA_REF`, `94f31d7`), never throws, and
    plans with the hand policy on any failure. On the synthetic audits
    every slot joins by title; nine pairs change, all from refused to
    allowed (an area list shares with every slot of the major block;
    cross-cultural with language). The live dry run on the runner loaded
    both packs and planned in 1.4 s. The publish jobs run only for a
    commit whose message contains `[programs]` or `[verify-rules]`.
    An independent review then found that a rule Penn marks `EXCLUSIVE`
    (History and English electives) still shared a course, and nine
    smaller things; all fixed the same day (Deno 902): exclusive rules
    never share, a pack that fails to attach is dropped whole for that
    degree, two overlays do not share with each other, a class-count
    share limit is honoured, a block-level cap is one budget for the
    block, and a student whose concentration no program carries gets
    only the school-wide blocks from a pack.
    **The first plan from version 10, and what it showed (2026-11-26,
    22:28 UTC, Olisa's phone; fixed in `8bbeac2` server and `299c116`
    phone, green on the runner; the server half is live as version 11
    since about 22:49 UTC the same day, at his go).** The
    second try reached the planner (the first could not read the what-if
    audit, Known gaps): log `engine_ms 6294 slots 20 remaining 19 chosen
    approved finish 202810 packs CSCI-BSE-NCON/MGMT-BS-GEN`, so both packs
    joined on a real audit, and the schedule landed in the table. Two
    faults, from his screen recording. (1) **The plan was wrong**: spring
    2027 read 11 cu, his five registered courses plus 6.5 cu the planner
    added, because the planner counted registered courses as taken and
    started every future term's load at zero. "Spring 2028 is met" rested
    on that. The engine now prices registered courses in future terms
    (audit credits, then catalogue, then 1) and seeds each term's load
    with them; a term carries `registeredCredits`, appears in the schedule
    even when nothing is added, and gets a note; the explaining call is
    given planned, registered and total per term. (2) **The screen did not
    show the plan**: rings read "73%, ≈ 76% with plan" and the bar "28 of
    73 · 9 planned" under an answer that said nothing was left unfilled,
    because `DegreeProjection` only credits a course Penn lists as an
    option, one rule per course. Each scheduled course now carries
    `slotIds` (`degreeId|blockId|ruleId`, with a fourth part, a course
    code, on a rule that advises specific courses; the phone ignores the
    fourth), `PlannedCourse.slotIds` keeps them, and the projection lays
    the course on every rule they name, with no fallback to option
    matching. "≈ NN% with plan" counts in-progress rules as done (the text
    only; arcs and bars unchanged). `DegreePlan.summary` holds the chosen
    scenario and draws one line above the table ("plan · would finish
    spring 2028 · 19 cu to go · needs approval"); a hand edit drops it. A
    future column over 6.5 cu (4 in a summer) shows its cu in tomato; the
    chat's card no longer prints "approved" and "best" as the same row;
    the "(what if, not declared)" suffix comes off labels under a chip.
    His real numbers suggest spring 2028 only fits in the best case, if at
    all: 19 cu left against about 2 + 4 + 6.5 + 6.5 of room.
    **The add sheet's list is grouped** (`DegreeContribution.grouped`): "both
    degrees" first, then each degree under its name, ranked inside. Ranked by
    points alone, his five engineering rows (+2% each) sat above two Wharton
    rows (+1%), which read as the list ignoring Wharton. The Wharton group is
    short for a real reason the grouping does not change: his plan already
    fills most of the Wharton requirements that list options.
  - **A plan nobody granted is not drawn; the advisor is asked** (2026-11-27,
    `0826943`, `e751b85`, `5b3bd0b`, `b31ec3f`; Olisa after his first drawn
    plan: "Still visually does not reflect completion after implementing its
    own plan. I am approved for 6.5 cu semesters. Do you think the plan
    itself makes sense?", then "identify why the app made all the mistakes
    you pointed out and fix them", then "the smooth app should also be
    cognizant of the fact that you have an advisor and give you questions to
    ask them and then give the user an easy way of inputting their advisors
    answers back into the app"). The plan, read off his recordings: 18 cu
    into exactly 2 + 4 + 6.5 + 5.5, CIS 4100 paired with CIS 4010, and a
    best case resting on MATH 2400 and STAT 4310 each filling two
    engineering requirements and on a language placement exam. Six causes,
    six changes:
    1. *Nothing planned was drawn.* A slot id is `degreeId|blockId|ruleId`
       and a real degree id is itself joined by bars (Traps).
       `DegreeProjection.slotIndex` tries each adjacent pair of parts after
       the first against the audit's own keys.
    2. *"both" drew the declared audit.* The plan was made against the
       management what-if; the Wharton ring drew "undeclared", which has no
       such block. `DegreePlanSummary.standIns` (`DegreePlanStandIn`: degree
       id, goals, label) remembers the what-ifs a plan was made against, and
       `AppState.degreeAudits` draws the kept what-if for such a degree,
       labelled "<name> · what if", while the summary stands (a hand edit
       drops it). The rings, the table and the add sheet read that list; the
       chat's brief reads `degreeOwnAudits`.
    3. *The table held the best case.* The choice rule fell through to
       `best` when nothing ordinary met the target. Now `best` is chosen only
       when the student asks (`assumeApprovals` from the intent call);
       otherwise the first scenario that leans on nothing ungranted and meets
       the target, else the earliest such finish. `plan.bestCase` says what
       the earlier finish would take, `plan.approvals` what the chosen
       schedule still leans on (the phone's "needs approval" follows it). A 4
       cu summer is Penn's own limit and no approval, so it is its own
       ordinary scenario, `fullSummer`.
    4. *An approved load read as unapproved.* The intent call reads
       `loadApproved`; an approved load is a fact with a note.
    5. *The senior project halves were chosen apart.* Linked halves are
       repaired to a matching pair (`policy.isSequencePair`: same subject,
       the second number ten above the first; Penn's numbering convention,
       not a page-verified rule) in the first half's option order; with no
       such pair in the options the choice stands with a note.
    6. *Summer placement went unexplained.* A note names the summer listing
       it rests on (`catalogSemesters` reads the most recent one).
    **The advisor.** `plan.advisorQuestions` (at most 12: a stable id, kind
    `doubleCount | placement | load`, one sentence to ask, what a yes
    changes, the recorded answer echoed) lists what the best case needs that
    nobody has granted. The phone keeps them with the plan
    (`DegreePlan.advisor`, `DegreeAdvisorNotes`, in `degree-plan.json`; they
    survive hand edits, unlike the summary). A grape row under the plan
    line, "ask your advisor · N" (and the same line on the chat's plan
    card), opens `DegreeAdvisorQuestionsSheet`: yes / no per question (tap
    the chosen one again to clear), "copy" for the open questions as a
    numbered list, and "update plan" once an answer changed, which sends the
    fixed message "update my plan with my advisor's answers" through the
    chat's own send path (from the table through
    `degreeAdvisorPendingPrompt`, consumed once). Every planning request
    carries `advisorAnswers` at the top level; a yes makes the thing a fact
    the ordinary scenarios use, a no removes it from every scenario and
    keeps it listed. `docs/PRIVACY.md` → Plan with AI says what is kept and
    sent. **Live as `degree-advisor` version 12 since 2026-11-27 about 03:10
    UTC, at his go** (it answers `OPTIONS` 200 and an unsigned POST 401); no
    question has been asked of it and none of the phone half has been on a
    phone; Known gaps.
    **The rings follow the planner's coverage** (the same night, `1b1f06a`,
    `c5d5a2a` server, `32ac695` phone; live as version 13 since about 03:35
    UTC). With the slot ids resolving, his rings read "67% ≈ 84% with plan"
    and "65% ≈ 73% with plan" under a plan that filled everything: "Still
    not 100 percent on either", then "maybe there can be a best case and
    worst case depending on approvals in the same ring". The with-plan
    figure counted audit rules the projection could match to a course, and
    rules needing several courses, credit-total rows, waived slots and
    parent rows never match. Now `plan.coverage` gives, per degree, the open
    slots the planner considered, how many the returned schedule fills, and
    `complete` (every slot filled, no unfilled row for the degree, every
    course placed). The phone keeps it on the summary
    (`DegreePlanSummary.coverage`), and `AppState.degreeProjection` adjusts
    what is drawn (`DegreeProjection.adjusted(by:audit:)`): complete fills
    every open rule, so the arc, the text, the block bars and the "both
    degrees" bar come out whole; partial takes the larger of the old
    estimate and the planner's share. It applies only to the audit the plan
    was made against (`DegreePlanCoverage.applicable`: the stand-in's
    what-if, or the declared audit when there was none) and leaves with the
    summary on a hand edit. When the student named a finish term
    (`plan.targetTerm`), each entry also carries `filledByTarget` and
    `bestFilledByTarget`, and the ring draws two cases by that term
    (`DegreeRingCases`): the granted schedule solid, the extra the best case
    would add in the same cobalt at 0.35, with a line each ("≈ 92% by spring
    2028", "≈ 100% if approved"; `DegreeProgressMath.ringLines`) and an "if
    approved" legend swatch only while one is drawn. Penn's number in the
    middle never changes. Also: a course code no longer wraps inside its
    chip; the approval tag sits under the chip row.
  - **When it reads** (changed 2026-11-12, Olisa on the first build of the
    table: "It should not need to re-read as often as it does. classes
    selected do not change every couple of minutes"). Each degree's audit
    and what-ifs are kept: the selected one in `current` / `whatIfs`, the
    others on `DegreeSnapshot.shelved` by degree id, so a chip tap shows the
    other degree at once (it used to clear the audit and run a 30-second
    sign-in and read every time). Penn is asked only when a degree has
    nothing kept, when its read is seven days old (`degreeStaleAfter`; it
    was twelve hours, a hidden sign-in and possibly a Duo push twice a day),
    or on pull to refresh. Green on the runner, not on a phone.
  - **When it may type the PennKey, and Duo** (2026-11-26, `32bfbdd` and
    `8f0b774`, green on the runner, not on a phone; Olisa: "that duo push
    going unanswered thing shouldn't happen", "I want to have to enter my
    own password and manually deal with duo as little as possible"). The
    degree portal's own rule, `PathPortal.mayFillCredential`; the Canvas
    renewer's is untouched. An **automatic** attempt (the screen opening,
    `loadDegreePrograms`, `ensureAllDegreeAudits`) types the saved PennKey
    only while a live Duo `browsertrust` cookie exists, and then under the
    renewer's foreground rule; without trust it stops at Penn's form at
    once (`.needsStudentSignIn`, status "tap to sign in to path@penn"),
    types nothing and stamps no clock. The **student's own** tap or ask
    (pull to refresh, the status tap, a chip, a what-if, a chat message)
    may type unless Penn rejected the password or auto-login is off, never
    within 90 s of the last typing, and without the hour after a failed
    submission, until two submissions in a row have failed
    (`pathFailedSubmissionStreakV1`), when the hour applies to it too. One
    typing per chat ask. Any attempt that reaches Duo sets "approve the duo
    push on this phone" live and buzzes; the chat shows that line whenever
    a push is waiting. An attempt that may not type ends at once. The chat
    reuses a kept what-if audit for seven days (`keptWhatIf`, through
    `DegreeOptionScore.goals`) instead of reading Penn per question, says
    which of five things failed, and offers "try again" with the question
    kept. The degree log gains "duo: push sent", "duo: trust tapped",
    "duo: approved".
  - **The sign-in page, shown when the hidden sign-in stalls** (2026-11-27,
    `d68d1c1`; Olisa: "when it says approve duo push on the phone theres
    nothing I can really do"; not on a phone when written). His log that
    night: form filled, Duo reached, popup back at
    `weblogin.pennkey.upenn.edu`, then two minutes of nothing, while the
    renewal log showed Duo's trust cookie appear in the same fifteen seconds.
    Duo had passed with no push (a remembered device) and the stall was on
    Penn's own page after it; what that page holds is still unknown. So the
    portal can hand its popup web view to a sheet, `PathSignInSheet`
    ("finish signing in", an xmark, `.interactiveDismissDisabled()`), by the
    pure rule `PathPortal.shouldGoInteractive`: only for a student's own
    attempt or an automatic one their ask joined (`studentIsWaiting`), and
    only when the popup is still on Duo 6 s after reaching it, has sat 10 s
    on any other page after the PennKey was typed or Duo passed
    (`interactiveAfterStall`), or shows a form the app may not fill (those
    attempts used to end at once). While shown the attempt waits 300 s from
    the showing, and nothing is typed for the student. A token closes the
    sheet and the read continues; the xmark ends the attempt as a timeout
    would, and the chat says "sign-in wasn't finished. ask again." with "try
    again". The web view is the hidden path's own (built from the
    configuration WebKit passed in, or `window.opener` dies); the sheet only
    hosts it (`PathPopupHost`, whose dismantle only removes it from its
    container). Each degree presenter attaches the sheet itself
    (`pathSignInSheet(enabled:)` on the chat, the what-if sheet, and the
    degree screen when neither is up), because a sheet cannot present over
    another presenter's sheet. iOS only (`interactiveSupported`). The Duo
    line and the buzz now wait 4 s on Duo's page (`degreeDuoLineDelay`) and
    come down when the popup leaves Duo (`onDuoLeft`), and a wait that runs
    out after Duo handed back is "stalled after duo", a timeout, not
    `.needsDuo`. DEBUG log lines: "interactive: shown | finished | closed",
    "duo: left", "stalled after duo", "popup failed: <domain> <code>", and
    "page: forms N handoff N buttons N title <letters>" for each page the
    popup finishes after a submission (counts and the title's letters; no
    field value, no address).
  - **How it reads.** `PathPortal` keeps one hidden `WKWebView` on
    `https://courses.upenn.edu/` for the app run, on the Canvas login data
    store so the PennKey session and Duo trust carry over. The page opens
    its own sign-in popup (a child WebView built from the configuration
    WebKit passes in, or `window.opener` is nil and the token cannot be
    handed back); the saved PennKey is filled on Penn's form under the same
    submission budget as the silent Canvas renewer. Then `PathScripts`
    (Kit, pure strings) run in the page and return allowlisted JSON:
    readiness (the token only as a boolean), the degrees from the record,
    the audit rebuilt field by field, the program list, one program's codes,
    the code-to-name tables. `docs/DEGREE_PROGRESS_V12_BUILD_SPEC.md` holds
    the capture and the contract.
  - Status words: "reading path@penn…", "approve the duo push on this
    phone", "sign in to canvas", "couldn't read path@penn · retry", "read
    today". Code decides nothing here: the audit is Penn's and the screen
    only draws it.
- **Profile** (`SettingsPage`; `ProfileView` is only a wrapper), in order:
  1. your name
  2. accounts (Canvas and Gradescope connect/disconnect; "update password"
     only when Penn rejected a saved PennKey password; "sign in to
     canvas" under the canvas row when Canvas is connected with no saved
     login, since 2026-10-18; since 2026-10-27 every reconnect row opens
     the sign-in as a cover over the dashboard, never the first-run
     walk; a "save pennkey" row while Penn is connected with no saved
     password; "couldn't reach smooth · will retry" while a disconnect's
     server deletion is still pending). The sign-in health lines and the "ed
     discussion" status row that `v8` added here were taken off the page
     on 2026-10-10 ("a whole yap about Canvas", Marco), moved into one
     collapsed "sign-in diagnostics" disclosure, and on 2026-10-18 put
     back in plain view at their `ba75e97` places (health lines under
     the canvas row, the ed row under gradescope) at the co-owner's
     request, still `#if DEBUG`. The disclosure is gone. The three sync
     summary rows (announcements, ed tasks, course material) sit under the
     ed row, also `#if DEBUG`, and so does a "testing (debug build only)"
     section at the foot of the page (simulate a Canvas logout, probe Ed).
     **Since 2026-10-20 every one of those rows is also behind
     `FeatureFlags.profileDiagnostics`, which is off** (the owner, looking
     at a DEBUG build: "I just don't want the debug diagnostics to be
     visible to the user in this version"); nothing was deleted, so
     flipping the flag brings them back in a DEBUG build, and the same
     facts stay readable off the phone from the App Group plist
     (Commands). A Release build never showed any of it. The
     strings and `SignInHealthTests` remain.
     **Connected agent (switched off 2026-11-17 with `FeatureFlags.agentConnection`, see "Connect an agent" below; the section is not drawn. 2026-11-11, Marco: "under accounts, in profile, it
     should have connected agent with a toggle and then list what is
     connected to your agent"; later the same day: "Connected agent should
     be a different block in profile under agent"; on 2026-11-12: "I want to
     say 'Connected Agent'").** Its own section right after accounts (grape
     background), headed "connected agent" (`AgentConnectionCopy.sectionHeader`;
     "agent" for a day), behind `canUseAgentConnection`: `ProfileAgentRows`
     (`ProfileAgentRows.swift`) puts the agent connection there, replacing
     the "connect an agent · on/off" row and the `AgentConnectionsView`
     screen it pushed (deleted): a plain `Toggle` labelled "on" (it said
     "connected agent" until the header did); then, while on,
     one row per agent (its name only since 2026-11-12, "last used 2h ago" /
     "never used" removed; a trailing muted "disconnect" and chevron, the
     whole row a button behind a "disconnect claude?" alert, as the laptop
     row's "unpair" is), or a muted "none yet"; and "connect another" ("have
     a code?" until 2026-11-12), which opens
     `AgentCodeSheet` (the code field and "connect", then the approve
     sheet over it); last, on or off, a plain "privacy policy" link row to
     `AgentConnectionCopy.privacyURL` with no sentence beside it (since
     2026-11-11, Marco: "remove all of the little bullshit text"; the muted
     line "shares your classes and work list with the agent's provider ·
     privacy policy" went; the disclosure lives in `docs/PRIVACY.md` →
     "Connecting an AI assistant", which names the recipient for App Review
     5.1.2(i) and which `AgentConnectionWiringTests` checks still says what
     is shared, the never list, who receives it and what off does). Turning
     it off asks once, "disconnect every agent?"
     with "disconnect" / "cancel" and no message (added 2026-11-11; before,
     no confirmation), because it deletes the list and disconnects every
     agent. Pinned by `AgentConnectionWiringTests`.
  3. appearance (light / dark; there is no "system" option and the
     default is light, whatever this file said before 2026-10-10)
  4. reminders (on/off; 10 minutes, 1 hour, 3 hours, 1 day, 2 days;
     "turned in" confirmations). "10 minutes before" (`LeadOffset.m10`,
     2026-10-09) is opt-in: off by default and absent from the onboarding
     pills (`LeadOffset.onboardingOffered`). A reminder's title is the
     class and its body is the assignment's name then the lead phrase
     ("Problem Set 4. Due in 1 hour", `NotificationScheduler.reminderBody`,
     2026-10-09; before that the body was the lead phrase alone). Since
     2026-10-18 a loud 10-minute alert switch sits beside them, on
     by default (`notif.loudAlertEnabled`), labelled **"Smooth Sweeper"**
     since 2026-10-20 (the owner's student-facing name for the whole
     mode; it was "loud 10-minute alert"; "Berserk" stays in code, tests
     and this file): for work that takes a
     submission and has not been handed in, three Time Sensitive
     notifications three seconds apart at 10 minutes before the due time
     (`NotificationScheduler.loudAlerts`). Not for anything with nothing
     to submit, a recurring occurrence, a completed item or an exam the
     app found (exam cards, below); at most 10 items, nearest first,
     planned before the ordinary reminders so they come out of the same 60
     pending slots, and it replaces the plain "10 minutes before" for an
     item that has the alert. It needs the Time Sensitive entitlement in
     `App/LHFApp.entitlements` (iOS only); without it iOS delivers them as
     ordinary notifications and says nothing. Never heard on a phone yet.
     The owner calls it **"Berserk mode"** (2026-10-19: right before an
     assignment goes unsubmitted it "goes berserk and forces you to notice
     and either fix it or do something about it"); to students it is
     **"the Smooth Sweeper"** since 2026-10-20 (the Profile switch, the
     reminders page of onboarding, the takeover's heading, the island
     card's label and the alarm permission text all say so), and since 2026-10-19
     (`v8-loud-alert-actions`, not on a phone) each buzz carries two
     buttons: **"turned in"**, which silences that item's remaining
     buzzes at the tap and then marks it done exactly as a swipe does once
     the dashboard has loaded, and **"open in canvas"**, the card's own
     link ("open in gradescope" for a Gradescope-only item; manual work and
     Ed finds get "turned in" only). Both open the app (`.foreground`), on
     purpose: handling "turned in" without opening it would run app code
     off screen, the path that has crashed on every background wake. The
     one notification delegate (`NotificationResponseDelegate`) is
     installed in `LHFApp.init`, because iOS hands a button tap that
     cold-launches the app only to a delegate assigned before launch
     finishes; the old one was assigned at the first reschedule, too late.
     Taps wait in a queue (`NotificationActionInbox`) until the dashboard
     is bound, so none is lost or applied to an empty list; a waiting
     "open" expires after 2 minutes (a Mac with its window closed would
     otherwise open Canvas days later), a waiting "turned in" never does,
     because it is the student's own claim. Rules in
     `LoudAlertActions.swift`.
     **On iOS 26 it is a real alarm** (2026-10-19, owner's call: "the
     three buzzes doesn't quite do enough"; rang on Marco's iPhone the
     same day). When the
     student allows AlarmKit (one system prompt, from the first foreground
     reschedule that has something to ring; usage string in
     `NSAlarmKitUsageDescription`, kept in both `project.yml` and
     `App/Info.plist`), the three buzzes become one AlarmKit alarm at the
     same moment for the same items (`plannedAlarms` reuses `loudAlerts`).
     It goes full screen and rings through silent mode and Focus like the
     Clock app. Below iOS 26, on the Mac, with permission refused, or
     whenever AlarmKit throws, the buzzes stay. The secondary button is
     **"turned in"**, the only one that marks anything done. Stop opens
     the item's Canvas or Gradescope page, or only stops when there is
     none (Traps, "an alarm's stop is any dismissal"). Since iOS 26.1 the
     system draws its own "Stop" label. The intents are `LiveActivityIntent`s in
     `App/LHFApp.swift`, handed to the package through
     `BerserkAlarmIntents.factory`, because the system needs App Intents
     metadata it extracts from the app target. Alarm ids are a hash of
     (assignment id, ring time), so a reschedule is idempotent and a moved
     due date replaces the alarm. A reconcile never stops a ringing alarm
     except for an item the student has just finished. Preview and demo
     data never ring. Its sound is `App/berserk-alarm.caf` (2026-10-19, the
     owner's pick: the first 13 seconds of Ed Motta's "Seis da Tarde",
     faded out over the last 4, at 80% volume ("like 20% quieter"), 16-bit
     CAF), played from the main bundle
     because that is the only place developers report AlarmKit's
     `.named` finding a sound; without the file it is the default tone.
     **It is commercial music. On 2026-10-20, asked before the 3.1.0
     archive whether it should come out, Olisa said it ships: "Keep it, I
     have a licence."** As with Roobert (Visual language, above), there is
     deliberately no licence file in the repo; the licence is Olisa's to
     produce if it is ever asked for. Until that answer, the rule here was
     that the file and its four `project.pbxproj` lines had to come out
     before any archive. It is in the public repo since 2026-10-19: the
     owner chose to push it, saying he accepts the copyright risk, after
     being told the repo is public and that git history keeps it. Files: `BerserkAlarmPlan.swift` (pure rules),
     `BerserkAlarmDelivery.swift`, `BerserkAlarmScheduler.swift`
     (AlarmKit, iOS 26 only).
     **Rang on Olisa's iPhone on 2026-10-20** (the merged build): full
     screen on the lock screen, the song once, "turned in" marked the
     card done after unlock. Olisa's verdict on the look: when the phone
     is unlocked it is "a little alarm notification drop in", and he
     wanted the whole screen to be Smooth. iOS allows no app to draw its
     own screen while closed, so the answer is two pieces (2026-10-20,
     blind): **(1) the alarm's Live Activity is drawn by the widget
     extension** (`LHFWidget/BerserkAlarmActivity.swift`, iOS 26 only,
     added to the bundle under `#available`): the Dynamic Island when the
     phone is unlocked and the lock-screen card, in tomato with the class,
     the assignment and a live countdown to the due time; no buttons and
     no `widgetURL` (the system alert keeps "Stop" and "turned in", and a
     tap opens the app). It needs `NSSupportsLiveActivities` in
     `project.yml` and `App/Info.plist` (app target only), and the
     metadata type both targets decode, `BerserkAlarmMetadata`
     (assignment id, class, title, due moment, page URL), now lives in the
     Kit (`Sources/LowHangingFruitKit/Alarms/`), because the widget links
     the Kit and not `LowHangingFruitUI`. The alarm id namespace is
     `v2`: an alarm the previous build scheduled carries the old metadata
     and would ring without the Live Activity, so the first reconcile
     after the update cancels every old alarm and schedules it again once.
     **(2) the Berserk takeover screen inside the app** (2026-10-20,
     blind; `BerserkTakeover.swift` pure rules and the model,
     `BerserkTakeoverView.swift`, `BerserkTakeoverHost.swift` applied in
     `RootCore`, `BerserkAlarmScheduler+Alerting.swift` the AlarmKit
     questions): the moment Smooth is on screen while an alarm is ringing,
     or a loud buzz is tapped on its body or lands while Smooth is open,
     Smooth covers its whole window: full-bleed tomato that breathes
     (still under Reduce Motion), "Smooth", a live countdown to the due
     time ("due now" once it passes), the assignment, the class, and three
     choices: **"turned in"** (stops the alarm, pulls the item's delivered
     buzzes, and deposits `.turnedIn` in the same inbox a notification
     button uses, so `ContentView` ticks the card exactly as a swipe
     does), **"open in canvas"** / **"open in gradescope"** when the item
     has a page (stops the alarm, opens it), and **"not yet"** (stops the
     alarm, completes nothing). "turned in" is the only choice that
     deposits a "turned in"; no dismissal marks work done (the alarm's
     rule, carried onto the screen). Three roads in: the host listens to
     AlarmKit's alarm updates while the scene is active and reads the
     ringing ids on each activation (`alertingAlarmIDs`,
     `alertingUpdates`, `stopAlarm` on `BerserkAlarmBackend`, defaulted
     for the Mac and the test fakes), and the notification delegate files
     a buzz (`LoudAlertActions.berserkSignalAssignmentID`) when a loud
     buzz lands in the foreground (`willPresent`) or is tapped on its body
     (`UNNotificationDefaultActionIdentifier`, which `action(...)` still
     maps to nil; a tap on a button files nothing, the student chose). A
     ringing alarm is traced back to its item by recomputing
     `BerserkAlarmPlan.alarmID` for every dashboard item
     (`alarmIndex`); `Alarm` exposes no metadata. A signal it cannot yet
     trace waits (a cold launch raises it before the dashboard has
     loaded) and is resolved again when `NotificationScheduler.
     rescheduleGeneration` changes, which is how the host learns the
     dashboard handed over its items without touching `ContentView`. An
     alarm signal whose alarm stopped ringing is dropped, a buzz is kept
     two minutes (`buzzLifetime`, the `openLifetime` reasoning), a
     finished item's signal is dropped, preview and demo data never take
     over, one assignment is one takeover (alarm over buzz), soonest due
     first and the rest wait their turn. The screen leaves on its own when
     its alarm stops ringing (from the lock screen too) or its item is
     finished; a buzz takeover otherwise waits for a choice. The model
     remembers answered alarm ids and, for two minutes, answered
     assignment ids, so buzzes two and three of a "not yet" do not bring
     it back. The system's own alert still appears on top (the drop-in
     when unlocked); the takeover is what the student sees underneath and
     after. **Both pieces seen on Olisa's iPhone the same day** (build of
     `8d00e62`, 11:25): it rang, the Dynamic Island showed the tomato
     card, and the takeover worked. Which road in he used, and the
     lock-screen card, are not recorded.
     **Smooth Sweeper settings** (2026-10-23, Marco, `codex/sweeper-settings`;
     in 3.2.1 (15), 2026-10-24; build 15 was first stamped 3.2.0): the Sweeper has its own
     section immediately below reminders (`SweeperSettingsSection`; since
     2026-11-10 on `v11` that section is gone and the Sweeper is its own
     page, `SweeperView`, opened from the header broom: one title,
     "Sweeper", then a live countdown card for the next alarm actually set,
     and no on/off switch (2026-11-11, Marco: the page had two titles,
     "Sweeper" and a 64pt "on."; it became a plain row, then on 2026-11-12
     "remove the on toggle ... take it off, get rid of it": his call, so the
     whole-Sweeper switch, `loudAlertEnabled`, on by default, has no control
     after onboarding's reminders page; a class can still be switched off on
     the page and on its own class page, whose plain "on" row stays), the defaults, and a
     page per class with its own lead time and sound,
     `notif.sweeperCourseMinutesV1` / `notif.sweeperCourseSoundV1`,
     resolved by `SweeperPlan.swift`; sketch in
     `smooth-prototype/sweeper.html`), with
     5/10/15/20/30/60-minute timing (`notif.sweeperMinutes`), four sounds
     (`SweeperSound`: Smooth's clip, `App/sweeper-chime.wav`,
     `App/sweeper-pulse.wav`, both original synthesized audio, and the
     system alarm) with previews of the bundled ones, and an expandable
     per-class selection (`notif.sweeperExcludedCourses`, separate from the
     ordinary reminders' class settings). Defaults are unchanged: 10
     minutes, Smooth, every class. A change re-plans alarms and the
     fallback buzzes; the sound is part of the alarm's identity, so
     changing it replaces idle alarms, and work finished under an earlier
     timing or sound is still recognised. Marco's validation: an iOS Debug
     build, 109 targeted tests in five suites, installed on his iPhone 17
     Pro on 2026-10-23; the full suite and real alarm playback with the new
     sounds are not yet seen. The permission text now reads "rings an alarm
     before work you haven't turned in, at the time you choose". A review of
     the merge (2026-10-24) found the takeover screen could not find a
     ringing alarm under any non-default timing or sound, because
     `BerserkTakeoverRules.alarmIndex` still rebuilt the id with the fixed
     ten minutes and no sound; it now enumerates every option, as the
     stop-on-finish path does (compiled green in the 2890/260 run of
     2026-10-24, with a test; not yet seen on a phone). Left as Marco wrote
     them, for the owners: the fallback buzzes now play the chosen sound,
     so with the default each of the three buzzes starts the 13-second song
     three seconds apart (build 14 used the system tone; Marco's test pins
     the new behaviour); the previews play through `AVAudioPlayer` without
     touching the audio session, so the silent switch mutes them and they
     stop other audio (the `AVAudioSession` trap); a 60-minute lead
     suppresses the plain 1-hour reminder for loud items, as 10 minutes did
     for the 10-minute one; and two capitalised explanatory lines remained in
     the section (the section itself is gone since the Sweeper page of
     2026-11-10; on that page the one explanation, "turn on due-date
     reminders in profile to use Smooth Sweeper.", is "reminders are off"
     since 2026-11-11). The section's footer (Marco's "A list minute alarm right
     before your miss an assignment.", corrected on 2026-10-24) was removed
     the same evening at Olisa's word, seeing it on his phone ("Remove the
     text under smooth sweeper"); the section ends at the classes row.
     **The Sweeper rings only when it should, Release 1 (2026-11-18,
     `claude/sweeper-build-0a4dd0`, for 3.5.0; compiled and tested, never
     on a phone; `docs/SWEEPER_BUILD_PLAN_2026-11-18.md`, built from
     `docs/SWEEPER_ACCURACY_PLAN_2026-11-16.md`).** Marco's rule, verbatim:
     "no dont want no alarm option as this cd lead to someone missing an
     assignemnt". So the alarm is still armed days ahead from `plannedAlarms`
     exactly as before, and the work is the cancel. (1) **Cancel at
     observation:** the moment a read sees an item submitted, that item's
     pending reminders (`due:<id>:<offset>`), its three buzzes
     (`loud:<id>:<n>`) and its AlarmKit alarm under every `(minutes, sound)`
     the Sweeper can resolve to (`SubmissionObservation.cancellations`) are
     taken back and a ringing one stopped (`NotificationScheduler.
     cancelForSubmitted`, inside the `RescheduleSerializer` so it never
     interleaves with a pass; the replan's diff is now the backstop). Three
     observation points call it through `AppState.submissionCanceller`:
     `updateSubmissionState` (the grades fetch, `observedSubmitted` minus
     the previous set), `applyStructuredSources` (a Planner tick or
     `submitted` flag newly in `structuredCompletedItemIDs`) and
     `syncGradescope` (a Gradescope row whose `submitted` went true). Nothing
     calls `markCompleted`: a Canvas-observed submission is `canvasSubmitted`,
     never the student's tick (Traps). (2) **Only a confirmed read cancels:**
     `SubmissionRead` names what a read said (`submitted`, `unsubmitted`,
     `unknown`) and only `.submitted` cancels; a 401, a 403, a truncated
     page or an item absent from it is `.unknown`, counted in
     `sweeperCountsV1.readsUnknown`, and changes nothing (Traps, "an
     unknown read is not an unsubmitted one"). (3) **Quiet by kind, one
     rule with a name per reason** (`SweeperQuietReason`,
     `SweeperSettings.quietReason(for:)`; `qualifies` is that rule plus the
     date checks, so the planner and the Sweeper page's countdown card can
     never disagree): in class, off canvas (both the old nothing-to-submit
     set), recurring, found exam, class off, reminders off. A `.canvas` row
     rings whatever its URL, a Gradescope row has its id by construction,
     and **the student's own manual tasks ring exactly as before** (the
     overseer's correction of 2026-11-18: the swipe that finishes one already
     cancels its alarm, and silence is the dangerous side). **Unconfirmable
     work buzzes instead of ringing** (Marco, the evening of 2026-11-18,
     after the alarm rang for an anonymous survey he had done: "edge cases
     like these not to have a smooth sweeper, but instead a triple
     notification at the smooth sweeping time"): `SweeperSettings.isBuzzOnly`
     names a Canvas item whose `submission_types` is exactly
     `["external_tool"]` (an outside tool never reports back to Canvas, so
     no read can ever confirm it; the grades fetch keeps the ids in
     `externalToolCanvasAssignmentIDsV1` beside the on-paper set, so an item
     is known only after the first grades fetch that lists it) and a
     `.canvasModules` row with no Canvas assignment id (which until that
     evening was fully quiet as `noConfirmableID`; that reason is gone). Such
     an item stays in `loudAlerts`' selection and the nearest-ten cut, is
     left out of `plannedAlarms`, and `plannedRequests` returns its three
     `loud:` buzzes whatever the delivery, so "exactly one of alarm or
     buzzes" still holds (`BuzzOnlyDeliveryTests`). The buzzes are cancelled
     by the student's swipe or "turned in" like any other. Two things left
     as they are, knowingly: the Sweeper page's card still says "rings" for
     a buzz-only item (the buzzes do ring, three times), and `nextSweep`
     still counts a buzz-only item as the next ring, so the last-hour poll
     reads the planner for work the planner cannot confirm: harmless and a
     few requests. Compiled and tested, on Marco's phone the same night,
     not yet heard. The plan's
     zero-points and optional-title rules are not built: the word list
     needs Marco's word. No new student-facing switch. (4) **The last-hour
     poll and the server wake:** see Background. The wake is the one thing
     here that leaves the phone: a device token and at most 24 wake
     minutes, nothing about which work (`docs/PRIVACY.md` → "A wake-up call
     for the Sweeper"), deleted when reminders or the Sweeper go off, on
     Canvas disconnect and with the account.
  5. classes (rename, hide, delete/restore; "add recurring task")
  6. notifications (per-class reminders, lead times, announcements on
     dashboard, items with nothing to submit, the announcement "ai assist"
     opt-out)
  7. sync (iCloud sync, off by default; on macOS, open at login)
  8. ambassador (2026-11-09, written on `claude/new-session-b3ylkg`,
     merged into `v12` on 2026-11-11 at Olisa's word, and into `v11` on
     2026-11-12 with the rest of `v12`, so it ships in 3.5.0 (21);
     compiled and tested green on the GitHub runner 2026-11-10, the
     unsigned iOS build included, Test baseline; never on a phone): one row, "ambassador mode", with
     "sign in" or "maya · uva", that pushes `AmbassadorPage`
     (`DashRoute.ambassador`). The campus ambassador program's closed loop
     inside the app, for the founders' friends at other schools; every
     other student sees the one row. **Sign in is a code, not an
     account**: the unguessable code from the ambassador's private page
     link (`https://smooth-poster-scans…/a/{code}`), pasted as the code,
     the link, or opened from the page's "open in the smooth app" button
     (`smooth://ambassador?code=…`, `RootView.onOpenURL`). Parsed by
     `AmbassadorCode` (Kit), checked against the server
     (`GET /a/{code}/plan.json`; since 2026-11-11 a new code starts with
     its school, `uva-7k3m9x2p4q8w`, a label in front of the same 14
     random characters, at Olisa's ask, and older bare codes keep
     working), kept in the Keychain
     (`AmbassadorCodeStore`, Tier 3, inert under tests). Signed in, the
     page shows **today's post** (written by the server from a bank of
     daily variants, filled with the ambassador's own tracked link and
     their chosen anonymous app: fizz, sidechat or yik yak; "rest day"
     once a fortnight; since 2026-11-10 that link is `/r/{ref}/s/...`,
     a public id that is not the code, see Traps), **copy** and **"i posted it"** (logs the post on
     the server in that channel; remembered per server day), their
     numbers (link opens, their school's poster scans, posts logged), the
     **daily reminder** (every day / weekdays / off, a time picker, default
     7 pm), the other messages and posting tips
     behind disclosures, a feedback field, pause for
     4 weeks, sign out. **Since 2026-11-12 the page opens on "the job"**
     (Olisa, from the first build on his phone: the "getting started"
     checklist told a signed-in ambassador to "download smooth and connect
     canvas", so the whole list went; "make it clear that their job
     revolves around spamming chats, putting up posters and getting smooth
     in front of as many eyes as possible", and "put the web page higher
     as that is the center piece"): one line, "get smooth in front of as
     many eyes as you can.", "spam the chats. put up posters. post every
     day. / bring back what people say and ideas for smooth." under it
     (the last line from his next message: gathering feedback and new
     ideas for the founders is part of the job, so the feedback box is
     headed "feedback and ideas" and moved up to follow the posters), and
     "open my web page ↗" as a filled button in the same section (the link
     was the last section's first row). The website lost its checklist
     section and gained the same line under the greeting; the server still
     sends `checklist` in the plan and still answers `/check`, and nothing
     shows either. The same day the anonymous posts were rewritten
     (`smooth-ambassadors/worker/templates/messages.json`; Olisa: say more
     than canvas and gradescope, "everywhere your professor posts info
     about assignments and classes", the tree, the sweeper, "these can be
     in different messages"): each fizz / sidechat / yik yak post leads
     with one of the three, 220 to 320 characters before the link. Five
     more are in a hype voice at his next ask ("smooth just saved my
     life", "this new smooth app is crazy"), with a posting tip telling
     the ambassador to post the story ones when they are true; the bank
     is 19 entries, so the rest day is every 19 days, not a fortnight. Two
     rules a test holds: the sweeper "rings" or is an "alarm", never
     "calls you" (he said "call"; it is an alarm, and an anonymous app
     would say so), and Ed is never named, because it is read at Penn
     only while the rest is true at any school. Known and not fixed: Yik
     Yak is reported to cap a post at 200 characters, which every post
     exceeded with its link even before this. **Since 2026-11-19 none of
     those posts exist** (Olisa, with the build on his phone: "remove all
     the AI generated texts we have and put only these 2"). The bank is
     his two Sidechat posts and nothing else: the question ("What do you
     guys use to stop missing assignments?") and the ranking with Smooth
     in the B tier, `[frat]` standing in for names. Neither has a link or
     a pitch; each carries a reply, "Smooth for Students on the App
     Store", which the server sends as an optional `reply` beside
     `today` and each `messages` entry and the app draws under the post
     with "then reply:" and a "copy reply" button (`replyBlock` in
     `AmbassadorPage.swift`). Today's post alternates between the two and
     there is no rest day; the rest-day code stays for an older server.
     The texts must equal the playbook's examples, which a Worker test
     holds. The sweeper and Ed wording rules above now bind only posts a
     founder writes by hand. The web page gained one "copy my link"
     button under its numbers, because the posts were the only place a
     tracked share link had been shown. Known: the two posts appear
     twice on the page, once under "what works" with the score and the
     reason and once as the thing to copy; and an ambassador is handed
     the same two posts on alternate days for good, so the playbook's
     "borrow the format, not the words" is doing the real work. The page
     also pulls to refresh since the same evening (`.refreshable`, a
     plain `model.refresh()`), because the plan is cached for half an
     hour and the posts in it are the server's. Compiled on the runner,
     not on a phone; the server half went live the same day. **Since
     2026-11-22 the numbers include "{school} downloads"** (Olisa: "measure
     the amount of downloads at each school and display that on the
     ambassador dashboard"). Apple reports nothing by school, and his two
     posts carry no link, so a campaign tag would miss most of it; he chose
     the app reporting its school. `InstallCountReporter` (UI) with
     `InstallCountRule` (Kit, pure) sends `POST /api/install`
     `{"host","kind"}` once per install from `RootCore` (cold launch and
     each return to the foreground, after the update check, never behind
     the wall, never from the background wake, never in preview or demo),
     behind `FeatureFlags.installCount`. `kind` is `existing` when
     onboarding was already complete at the first launch of a build with
     the code (`installCountOnboardedBeforeV1`, the `signupBacklogSeenV1`
     pattern) and `new` otherwise; a 2xx or a 400 ends it for good
     (`installCountReportedV1`), anything else retries after six hours. One
     count per install for the school first connected: a school switch does
     not report again. The Worker keeps `installs(host, day, kind, n)` and
     nothing per phone; it counts only hosts in `worker/canvas-hosts.json`
     (generated from the app's catalog by `scripts/gen-canvas-hosts.mjs`, a
     test fails when they drift) and caps one network at 300 a day per
     host with a daily-salted hash kept for that day only. `plan.json`
     gains `numbers.schoolInstalls` and `schoolInstallsRecent`; the web
     page has the same tile and the founder page a downloads card and
     "other schools". What the number is: students who connected Canvas on
     a build that has the count, so it starts at zero when that build
     ships and jumps as existing students update. Not a download count in
     Apple's sense; a typed-in school outside the catalog is not counted. **Since 2026-11-18 the page
     also teaches what works and collects what each campus looks like**
     (Olisa, after two of his own Sidechat posts did well with no pitch in
     them, a question at 22 upvotes and Smooth slipped into a frat ranking
     at 65: "have these 2 be examples and then encourage the ambassador to
     scroll through their own anonymous chat page to see what is already
     viral", "allow for ambassadors to screenrecord the current state of
     their schools anonymous chat forum", "submit screenshots of how their
     posts perform"). Three sections, each hidden when the server sends
     nothing for it: **"what works"**, second on the page (`plan.playbook`:
     a lead, five steps, the two examples; the ranking example names no
     real fraternity, `[frat]` stands in, because the repo is public and an
     ambassador elsewhere has to write their own anyway); **"from the
     founders"** (`plan.suggested`: posts a founder wrote for that one
     ambassador on the founder page, with copy buttons); and **"help us
     help you"** after the posters, two rows. "show us your feed" opens
     `FeedRecordingSheet`: a `PhotosPicker` for one screen recording, which
     `FeedRecordingFrames` (Kit, AVFoundation) turns into at most 16 JPEG
     stills of at most 200,000 bytes on the phone; the stills are sent one
     by one under one batch id and **the video never leaves the phone**
     (the site keeps pictures as text in D1, where a video cannot go, and
     stills are what a founder reads anyway). "how did a post do" opens
     `PostResultSheet`: one screenshot, the app it was on, the kind of post
     and the upvotes and views the ambassador types. Both go to
     `POST /a/{code}/capture`; only founders can see them; the founder page
     lists recordings and results (with averages by kind of post) and has
     "send a post to try". Limits are the server's: 32 stills a day and 96
     stored, 8 results a day and 60 stored, 1,500 pictures across everyone.
     The website has the same three things, with screenshots where the app
     takes a recording. `docs/PRIVACY.md` changed in the same commit.
     Compiled and tested on the runner, reviewed for security, driven in
     Chromium; never on a phone. **Since 2026-11-11 (Olisa: "clear where they can
     access all posters and view the dashboard", "a clear option to upload
     poster ideas") a "posters" section sits right after today's post**:
     "all posters" opens an in-app gallery of the school's designs as a
     sheet (`AmbassadorPostersView`: two columns, scan counts, tap for
     full size with "share or save"; **since 2026-11-22 the list is the
     catalog's offered designs**, `offeredDesignsFor` in
     `smooth-ambassadors/worker/catalog.js`: `tabard` and `these-two` are
     `RETIRED` at Marco's word (2026-11-21, "what does that even mean for a
     non-Penn student?"; a printed code of either still scans and still
     counts, it is only no longer handed out), and five generic designs he
     approved from renders the next day are appended (`missed`, `moved`,
     `one-list`, `sweeper`, `ask`; sources in `smooth-ambassadors/posters/src`,
     previews in `posters/previews`, rendered by `scripts/render-posters.mjs`
     with the Mac's Chrome; each carries a dashed slot for the QR sticker
     from the stickers page instead of a printed code, so one print serves
     every school). The app changes nothing: it shows what `plan.json`
     lists. Server side the new designs reach the live Worker only through
     `scripts/build-sites.mjs`, which since the same day adds them to the
     host's own `posters` Map and `imageData` (`scripts/lib/add-posters.mjs`;
     the seventh zip, not built: the Sites archive was not on the Mac, see
     `docs/deploy.md`). Marco's two "more serious" posters are still to be
     added: neither of the two unpublished masters in `posters-print/` is
     one of them, by his word, and he has not yet named them; "scan dashboard ↗" opens the public
     live counts for their school in Safari; "send a poster idea" opens
     `PosterIdeaSheet` (a `PhotosPicker`, a note, send). A row that leaves
     the app carries the arrow, and "my page" became "my web page ↗" for
     the same reason. A chosen picture is rebuilt from its pixels by
     `PosterIdeaImage.prepared` (Kit, ImageIO: at most 1280 px and
     600,000 bytes, no source metadata copied) and sent only on "send"
     (`POST /a/{code}/idea`; 5 a day and 30 in all, enforced by the
     server). The plan's three new keys (`posters`, `dashboard`, `ideas`)
     are optional, so the rows hide themselves against an older server.
     The server is the ambassador Worker in
     `smooth-ambassadors/` (the poster-scan tracker's domain), not
     Supabase; what leaves the phone is in `docs/PRIVACY.md` →
     "Ambassador mode". **The reminder is local notifications**
     (`AmbassadorReminders`): one repeating daily request, or five weekly
     ones for weekdays, identifiers `ambassador:*`, fixed body ("today's
     post is written, maya. tap to copy it."), because a request per day
     with the day's words would blow the 64 cap. The due-date pass
     spares that prefix (`applyNotifications`) and the slots are taken
     out of its budget (`NotificationScheduler.reservedForeignSlots`,
     zero for everyone else). `removeAllPending()` and the update wall
     still clear them; `AmbassadorModel.sceneBecameActive()` puts them
     back. A tap on one raises `AmbassadorModel.pendingOpen`
     (`NotificationResponseRouter`, by identifier prefix) and the dashboard
     sets `path = [.profile, .ambassador]`. State in
     `AmbassadorModel.shared` (`ambassador.*` keys in `UserDefaults.lhf`:
     the plan cache, cadence, time, anonymous app, posted day). Nothing
     here mentions ratings or reviews, and a test keeps it that way
     (`AmbassadorWiringTests`). Tests: `AmbassadorTests.swift` (code
     shapes, plan decoding, requests, the pass sparing the prefix, the
     model against fakes, the wiring). Never on a phone; the first thing
     to see is that the reminder survives a reschedule and that a cold
     launch from its tap lands on the page.
     **Since 2026-11-21 (`claude/ambassador-work-c14201`, compiled and
     tested, not on a phone) the page is four tasks** (Marco, from the build
     on his phone: "it should be like kind of just the main tasks that they
     have, which are very limited ... right at the top", "remove as much
     text as possible"). Everything above in this item that describes the
     job line, "what works", "from the founders", "help us help you", the
     messages and tips section and the web-page button as sections of the
     page is history. Signed in, the page is: **your job** (four rows,
     `AmbassadorTask` in the Kit: anonymous chats, group chats, posters,
     feedback; a teal tick when done, today for the anonymous post and
     within 7 server days for the other three, `AmbassadorTaskLog`,
     `ambassador.taskLogV1`), then **numbers**, then **reminder** (cadence
     and time only; the anonymous-app picker moved into the first task),
     then the account rows (**"my web page ↗"** first, then pause and sign
     out). Each row opens a sheet (`AmbassadorTaskSheets.swift`): anonymous
     chats holds today's post, its reply, copy buttons, the anonymous-app
     picker, the founders' suggested posts, the other messages and the tips,
     and its "done" is the old "i posted it"; group chats shows the `gc`
     share link (`plan.links`, additive in `planPayload`, falling back to the
     App Store link on an older server) with "copy link", and "done" logs a
     `post` in channel `gc`; posters holds the gallery, the scan dashboard
     and the poster idea, and "done" is local; feedback is the box and sends
     tick it. Feed stills and post results (`FeedRecordingSheet`,
     `PostResultSheet`) are deleted from the app at his word ("what the
     fuck ... remove that"); the model and Kit halves stay with their tests
     because the server routes and the founder page still exist. **Sign-in intro** (`AmbassadorIntroView`; once per install until
     round four of 2026-11-22, when Marco asked for it "right when
     ambassador is signed in", so now after every successful sign-in; the
     `ambassador.introSeenV1` key is no longer read): "thanks for being
     one.", the job in one line, the four tasks, "goal: 100 downloads at
     <school>" (round four), "you're smooth at your school. bring back what
     people say.", "let's go". **The reminder** gained a
     `twiceWeekly` cadence (Monday and Thursday, two reserved slots) and
     was twice a week by default for a day; since the second round below
     it is daily again, the picker offers every day / 2 a week / off, and a
     stored `weekdays` still decodes and schedules but shows no selection. **The dashboard header** puts
     "Ambassador" first and the medal to its right
     (`SmoothWordmark.badgeTrailing`); the squiggle, shine and backflip are
     unchanged. The posters themselves (retiring the Penn-specific designs,
     adding Marco's two serious ones and new generic ones) are a separate
     session's branch, `claude/ambassador-posters-f068d6`, and reach the app
     only through the server's plan once Olisa deploys. Unseen on a phone:
     the intro, the four sheets, the ticks surviving a relaunch, the
     twice-weekly reminder firing.
     **The Worker teaches the anonymous posts since 2026-11-22**
     (`worker/templates/guidance.json`, sent as `plan.guidance`, additive;
     Marco's framing relayed by the master session): two kinds of post,
     `straight` and `misc`, each with a rule, prompts and examples, for one
     round; **since round three the same day they are `plug smooth` and
     `sneak smooth in`** (Marco: "one plugging smooth, two sneaking smooth
     in randomly"; "straight" and the rule/prompt scaffolding dropped, the
     homecoming example gone), each one example post first (text, copy,
     reply) and at most one `how` line. **Round four, the same evening,
     at Marco's word:** plug is "what do you guys use to stay on top of
     assignments" with the self-reply "i use this app {link}"; sneak is "yo
     that [thing that happened] was crazy. smooth lowk clutch" with the link
     as the reply and "put the smooth link in the comments" as the how;
     `{link}` is the ambassador's share link for their anonymous app,
     filled by `planPayload` on the server and by
     `AmbassadorGuidance.filled` on the phone (the bundled copy keeps the
     literal); the test line is gone and a `footer` closes the guidance:
     "the idea is just to get the name and link out there without sounding
     too much like an ad. quantity > quality, use your creativity.". His own
     example is the Odyssey reply. The two real posts in `messages.json`
     are untouched. Not deployed (Olisa's zip); the app's half of this is
     the next commit.
     **Round two, 2026-11-22 (same branch, compiled and tested, the iOS
     build green, not yet on a phone; Marco's asks relayed by the master
     session).** (1) **The page is its own destination**: the header medal,
     the Profile row (a `Button` calling `AmbassadorModel.requestOpen()`,
     no longer a `NavigationLink`), a reminder tap and the
     `smooth://ambassador` link all set `path = [.ambassador]`, so back goes
     to the dashboard, never to Profile. (2) **The dashboard, ambassadors
     only**: the date line under "Ambassador" reads the full month and an
     ordinal day, "November 22nd" (`AmbassadorDateLine`, Kit; Marco's
     example "ambassador November 12th"), the medal is the header buttons'
     42pt (`SmoothWordmark.badgeSize` in round two; since round four the
     same evening the medal is the first of the header's own buttons,
     drawn with `headerButton` and 8pt from the Sweeper, Marco: "space all
     the icons evenly"; the wordmark's badge parameters are unused), and a **stats line** takes the
     date line's place under the title (`AmbassadorStatsLine`; round three
     the same day put it under the date, then Marco: "remove the date
     entirely on the dashboard, just the users underneath ambassador, and
     end that line with so far"; it was a card with a "stats" label between
     the banners and the control row for one build): a small marigold medal
     and "n users at <school> so far" in the date line's mono face and muted
     ink, from `plan.numbers.schoolInstalls`, Olisa's per-school install
     count ("we'll just start with that"); an ambassador sees no date line
     at all, and nothing under the title until the server sends a count.
     `AmbassadorDateLine` ("November 22nd") stays in the Kit with its
     tests, unused since then. **Founder contacts** (round five, the same
     evening, Marco: "at the bottom of smooth ambassador have it say:
     questions, feedback, comments? tell us!" with his and Olisa's phone
     numbers): the page ends with that header and one tap-to-text row per
     founder (`contactsSection`, `AmbassadorPlan.Contact`, `sms:`), shown
     only when `plan.contacts` is non-empty. The numbers are never in the
     repo (public; `check-no-secrets.mjs` refuses them): the Worker reads
     the `FOUNDER_CONTACTS` variable (`worker/founder-lines.js`,
     `[{"name","phone"}]`, at most 4, lenient) and serves them, so the
     section appears on phones once Olisa's deploy sets the variable with
     the values Marco gave in chat (`sites/CHANGES_FOR_DEPLOYMENT.md`
     says so with placeholders). Hardcoding them was offered and not taken
     up when this was written. (3) **The downloads goal** opens the page
     (`goalSection`, `AmbassadorGoalLine`): "downloads at <school>", "n of
     100" and a progress track (`AmbassadorGoals.downloadsTarget = 100`,
     "100 is super chill"), hidden when the count is unknown. The word is
     Marco's; what it counts is installs that connected a school
     (`docs/PRIVACY.md`). (4) **Posters is ongoing**, so it has no done and
     no tick short of the goal: a `Slider` 0...30 for posters put up
     (`ambassador.postersPutUpV1`, `AmbassadorGoals.postersTarget = 30`),
     the row reads "12 of 30" and ticks only at 30. (5) **Anonymous
     chats**: the sheet opens on "goal: 1 post a day", "streak: n"
     (`AmbassadorTaskLog.anonStreak`: consecutive posted days counting back
     from today, or from yesterday while today is unposted; the week dots
     and "at least 1" line of round two went the same evening, Marco:
     "remove the min at least 1"; the week helpers stay in the Kit, unread)
     and the "posted today" done row directly under it, then today's post,
     the app picker, then the **guidance**
     (`plan.guidance` from the Worker, else the bundled copy
     `AmbassadorGuidance.bundled`, which a test keeps byte-equal to
     `guidance.json`): the test line, then per kind an "example post"
     caption, the post with copy and reply, and one `how` line, then the founders' posts and the tips; the "more messages" disclosure
     (the two-post bank, which the guidance now shows) went in round four. The reminder is daily by default again
     with the body "today's anonymous post. 1 a day.". Group chats and
     feedback are unchanged at Marco's word ("gas how it is"). The posters
     themselves came in with `claude/ambassador-posters-f068d6` (retired
     `tabard` and `these-two`, five generic designs) and reach phones only
     through Olisa's deploy. Unseen on a phone: everything in this round.
  9. feedback (since 3.3.0, 2026-10-27): one "send feedback ↗" row that
     opens the Google feedback form in Safari (`FeedbackForm.defaultURL`,
     or the live notice's link when the manifest carries one)

  `ProfileSemesterSection` (semester rollover, "add a class") exists but
  is only reachable from its `#Preview`; `VisualStructureTests` forbids
  "semester" in the page body, so none of its text ships.

  **Copy rule (2026-10-10, Marco): the least text that works.** No
  explanatory sentences, no captions restating a control, no raw system
  errors, no developer diagnostics on a normal screen. Sync failures
  read "couldn't sync"; the Canvas banner reads "reconnect canvas",
  "duo needs you", or "pennkey password rejected". What must stay is
  listed in the memory note `keep-copy-minimal` and comes from
  `docs/PRIVACY.md` and `docs/appstore/REVIEW_NOTES.md`.
- **Background.** A 5-minute refresh loop while open, `BGAppRefreshTask` in
  the background (`BackgroundRefresh.swift`), silent Canvas session renewal
  (`CanvasSessionRenewer`, plus the saved PennKey password where
  available) and "turned in" notifications. Grade-change notifications
  are held back while Grade Watcher is off (2026-10-18). **Since
  2026-10-23 (`launch-refresh-rework`, blind) a cold launch runs the
  Canvas chain once** before the loop's first sleep: the feed sync from
  the root view as before, then `fetchSessionSources` (connected services,
  Grade Watcher → course intel → course material and Ed) and
  `settleAfterFetch` (session check, silent-renewal retry, Duo line,
  reload, badge, reschedule). The two notification drains
  (`announceGradeChanges`, `announceTurnedIn`) and the laptop sync are
  **not** in the launch pass: the drains can post, and the root view
  already ran the laptop pass; a "turned in" raised by the launch fetch
  therefore waits for the loop's first pass, up to five minutes. Before
  this, nothing at launch ran the chain and a phone that locked inside
  the first five minutes synced only on its next return to the
  foreground (seen 2026-10-23: twenty silent minutes after an install).
  Marco's `parked/launch-submission-refresh` was the source; merged as
  written it would have run the drains at launch too.
  **The last-hour planner poll (2026-11-18, Release 1 of the Sweeper
  accuracy work, blind).** While Smooth is in the foreground and the next
  Sweeper ring (`NotificationScheduler.nextSweep`) is inside the next 60
  minutes, `LastHourPoller` (owned by `ContentView`, started on `.active`
  and at launch, stopped on `.background`) reads
  `GET /api/v1/planner/items` once a minute for the window `[now − 1 h,
  now + 2 h]` with the saved Canvas cookies
  (`CanvasStructuredSourcesClient.fetchPlannerWindow`, the planner leg of
  the structured-sources run factored out, nothing else in that client
  changed) and hands the answer to `AppState.applyPlannerWindow`, which
  applies only `submitted` / `marked_complete` to the additive
  `structuredCompletedItemIDs` (a student's un-tick override wins) and
  cancels at observation. It never touches dismissals, section dates or
  module rows, never calls `refreshCanvasGrades`, and is outside that
  fetch's 15-minute throttle by construction (`LastHourPoll.cadence` is the
  pure rule). A 403, a rate-limit answer or `X-Rate-Limit-Remaining` under
  100 backs the poll off five minutes (`pollsBackedOff`); no saved session
  backs off the same without counting. **The throttle lift:** a cold
  launch (`refreshSessionSourcesAtLaunch`), a return to the foreground
  (`.active`) and a `BGAppRefreshTask` wake each make one planner read at
  once when a ring is inside the hour
  (`AppState.pollPlannerWindowIfInsideTheHour`, the one method all four
  callers share; in the wake it sits after `refreshCanvasGrades` and before
  `replan`, pinned by `LaunchRefreshStructureTests`). Every read and wake
  writes a `debugWakeLogV1` line (Commands). The rate-limit headers Penn's
  Canvas returns to the poll have not been read off a phone yet (Known
  gaps).
  **The server wake (2026-11-18, Release 2 of the same work, behind
  `FeatureFlags.sweeperWake = true`; built to
  `docs/SERVER_SWEEPER_DESIGN_2026-11-17.md`; compiled and tested, never on
  a phone, the function never deployed, and no push can arrive until
  Olisa's steps under Known gaps).** A closed app runs no code of ours at
  any time, so the phone asks the server to nudge it: after each replan,
  `AppState.sweeperWakePass` (from `settleAfterFetch`, foreground only, Penn
  installs with a backend past onboarding, reminders and the Sweeper on, a
  token known) computes from `plannedAlarms` the minutes it wants to be
  woken at, `fireDate − 15 min` and `− 3 min` truncated to the minute, UTC,
  deduplicated, at most 24 inside 48 hours (`SweeperWakePlan.moments`,
  Kit, pure), and sends `{ action: "put", token, environment, moments,
  plan }` to `sweeper-wake` (`SweeperWakeClient`; exactly those five keys,
  pinned) at most every 10 minutes unless the plan hash or the token
  changed. Nothing about which item: the server holds a device token and
  minutes. The token comes from `UIApplication.registerForRemoteNotifications()`
  (`SweeperWakeRegistrar`, at every passing foreground; no permission
  prompt, a background push needs none) through a minimal
  `@UIApplicationDelegateAdaptor` in `App/LHFApp.swift` (`LHFAppDelegate`,
  three callbacks, logic in `LHFSweeperWake`), kept in memory and
  `sweeperWakeTokenV1`. `{ action: "delete" }` goes when reminders or the
  Sweeper switch go off (`NotificationScheduler.onSweeperWakeInputOff`), on
  Canvas disconnect (`withdrawSweeperWakeIfSent`, ungated by the flag), and
  at a foreground with the flag off, each only if `sweeperWakeEverSentV1`
  says a row may exist. **The push wake:**
  `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` (the
  completion-handler form, never the async form: Traps) →
  `LHFBackgroundRefresh.handlePushWake` → `runWake(.push)` inside
  `PushWakeRace` (25 s, the completion handler called exactly once from
  whichever path finishes). `.push` does only: `beginWake` (the
  `.background` context, so nothing latches and no Duo push or password is
  ever typed), a saved session not clock-expired (else `pushNoSession`,
  `.noData`), one planner read of the window (`pollPlannerWindow`,
  unconditional, the server only pushes inside it), the cancel at
  observation, `replan` with `rescheduleWithoutPrompting`, a `push` log
  line. No feed sync, no grades fetch, no course material, no Ed, no
  laptop sync, no notices, no renewal (`PushWakeTests` scans the file for
  each). `runWake(.refresh)` is the old `run()` unchanged. `UIBackgroundModes`
  carries `remote-notification` beside `fetch` in both `project.yml` and
  `App/Info.plist` (`SweeperWakePlistTests`). Not built: the design's
  Gradescope leg in the push wake (`GradescopeClient` has no one-course
  scrape outside `syncGradescope`, Olisa's), so a Gradescope-only item is
  cancelled by a wake only through the `.refresh` wake's full sync. When
  no push arrives the alarm rings as armed: that is the floor, not a bug.

  **The force-quit check (2026-11-21, `sweeper/force-quit-check`; compiled
  and tested, never on a phone, the push change never deployed;
  `docs/SWEEPER_FORCE_QUIT_RESEARCH_2026-11-21.md`).** The push wake above
  is a background push, which iOS discards for a force-quit app, the one
  case that rings for work handed in on the website. So the push is now a
  content-free **alert** (`sendSweepPush`, `_shared/apns.ts`: `alert`,
  priority 10, the 2-minute expiry; body pinned as `SWEEP_PUSH_BODY`:
  "checking your next deadline", `mutable-content`, `content-available`
  kept for a merely suspended app, `passive`, `thread-id: sweeper`,
  `lhf: "sweep"`), which iOS hands to a **Notification Service Extension**
  even after a force-quit. `LHFSweeperCheck/` (bundle
  `com.lhf.lowhangingfruit.sweepercheck`, links only the Kit) reads three
  things the app leaves it at every foreground pass
  (`AppState+SweepHandoff.swift`, called from the top of `sweeperWakePass`
  before the flag guard): a manifest in the App Group
  (`sweeper-manifest-v1.json`, `SweepManifest`: per planned alarm the item
  id, Canvas assignment id, title, ring time, every alarm and request id
  it could be armed under via `SubmissionObservation.ids`), and a copy of
  the live Canvas cookies (`SweepCookieMirror`: a generic-password item in
  the App Group access group, after-first-unlock this-device-only, never
  synced, deleted with the Canvas login in `SessionCookieStore.clear` /
  `remove(.canvas)`, never erased by an empty live jar). Both are kept only
  while the wake's own gates pass (`SweeperWakeRules.gatesPass`: Penn,
  backend, flag, reminders and Sweeper on, a device token), so no copy of
  the login sits on a phone no push can reach; otherwise both are deleted. It takes the
  entries ringing within 20 minutes, makes one planner GET (ephemeral
  session, 10 s / 18 s), believes it only when complete (the app's rule),
  and `SweepCheck.decide`s: submitted cancels the AlarmKit alarms it
  holds and the pending `due:`/`loud:` requests, appends to
  `sweeper-inbox-v1.json`, and rewrites the line to "PS7 is in · alarm
  off"; unsubmitted says "PS7 · not turned in yet"; **unknown touches
  nothing**. The app folds the inbox through `applyPlannerWindow` (so the
  student's overrides hold; the file is left alone when that can't apply)
  and clears delivered `sweeper` lines at every foreground pass. The drain
  renames the inbox before reading it, so an append during a drain is kept
  for the next one. **Whether an extension may cancel an AlarmKit
  alarm is unproven**; the DEBUG readout is `debugSweepCheckLogV1` in the
  App Group defaults (`SweepDebugLog`; counts, held-before/after, AlarmKit
  errors, never a cookie or title), written by the extension and by a
  DEBUG widget probe that reads `AlarmManager.shared.alarms` per timeline.
  `-LHFSweepProbe` (DEBUG) arms a test alarm 16 minutes out with a
  manifest entry the DEBUG extension treats as submitted. Also here:
  `CanvasPlannerItem.excused`, read as submitted (excused work is never
  handed in, so the poll could never cancel it).
- **Widget** (`LHFWidget/`, a separate process). Next-due list in small and
  medium; lock-screen inline, rectangular, and circular ("N due" within 24
  hours). It shows the app's published snapshot whenever one decodes,
  empty included ("all clear"), and reads the ledger only when the app
  has never published (`WidgetSnapshotStore.current`, 2026-10-10). Its
  timeline has an entry at each of the next due times so it re-renders
  when work goes overdue (`WidgetTimelinePlanner`); overdue work stays
  listed.
- **Mac.** The same app, plus a menu-bar extra that keeps the sync loop
  alive (`LHFScenes.swift`) and open-at-login.
- **Connect an agent** (**Switched off on 2026-11-17** at Marco's word ("we're not going to actually go with the agent stuff from V11 ... V12 will be solely the ambassador stuff and just some of the other stuff"): `FeatureFlags.agentConnection = false`, so 3.5.0 (21) ships without it. No Profile section, no `smooth://link`, no snapshot or drafts pass, no chip, no review sheet, no notice; a draft cache or attempt record a `v11` build left on a phone is not read (`agentDraftDisplay`, `agentSubmittedNamesByItemID` and the cache seed guard on `agentSurfacesAllowed`, the two readers that leaked past the flag). Nothing deleted; the backend stays deployed; the DEBUG `-LHFDemoAgent*` arguments still draw the screens from invented data. The agent tests that need the flag skip themselves while it is off and `killSwitchOff` runs only then (`docs/V12_ISOLATION_2026-11-17.md`). Everything below describes it as built.
  Built 2026-11-08, `agent/connection-v11`; behind `FeatureFlags.agentConnection`, Penn installs past
  onboarding with a backend only). Profile → connected agent holds the
  on switch and the connected agents (since 2026-11-11 a
  section of its own after accounts, see Profile above; before, a pushed
  `AgentConnectionsView` with the whole disclosure on screen). A
  `smooth://link?c=…` URL (the "Open Smooth" button on the agent's sign-in
  page) or a typed code ("connect another") looks the pending request up and
  shows `AgentLinkApproveSheet`, trimmed 2026-11-11 and again that night
  to the question, the prompt and the buttons: "connect claude?", "pick
  the matching number", three numbers (a wrong one denies the request on
  the server), "not now". The agent's host, "reads your classes and work,
  proposes drafts" and "did you just start this?" are gone.
  Approving turns the opt-in on if it was off.
  With it on, `agentSnapshotPass` uploads the work list
  (`AgentSnapshotBuilder` over `syncWorkList()`, courses, own tasks; no
  grades, no name) right after `deviceSyncPass` in `ContentView.refresh()`
  and the launch task, foreground only, at most every 10 minutes, every
  failure silent. Turning it off, disconnecting Canvas and account deletion
  delete the server's list and revoke every agent. `docs/PRIVACY.md` →
  "Connecting an AI assistant" is the student-facing text. Copy in
  `AgentConnectionCopy`, pinned by `AgentConnectionCopyTests`.
- **Drafts from an agent, and submitting them** (**switched off on 2026-11-17** with the agent connection above, same flag, same reasons; the review sheet, the chip and prev's "submitted by you · drafted by" are unreachable and a cached draft is not read. Built 2026-11-10, v11 Phases 3
  and 4, phone half; on `claude/v11-phone-c7aaf2`, compiled and tested,
  **never on a phone and never against Canvas**). `agentDraftsPass`
  (`AppState+AgentDrafts.swift`) runs right after `agentSnapshotPass` in
  `ContentView.refresh()` and the launch task, with the same gates (Penn,
  backend, opt-in on, foreground only), at most every 5 minutes, failures
  silent (both passes' gates and throttles: `AgentPassRules.shouldStart`).
  It also refreshes the connection list (for the line below),
  re-sends any outcome report the server never acknowledged, and replaces
  `AppState.agentDrafts` (memory) and `agentDraftsCacheV1` (the same drafts
  with no body, link, note or signed URL, so a relaunch draws the chips
  before the first poll). A draft matches a card by equality: its
  `assignment_id` is the snapshot item id, which is `Assignment.id`. The
  list decodes one draft at a time (`AgentDraftList`, 2026-11-11): a draft
  with no id or a non-object is skipped, never the whole list. The card's
  preview reads only the body's head, and the cache clips the agent's name
  to the 40 characters the card prints.
  - **The card.** "drafted by claude" in the collapsed card's caveat line
    beside cancelled / moved / changed, the chip in grape (`smoothGrapeInk`,
    the agent's and ask's colour; the exam card's secondary colour on its
    inverted ground) (`DashItem.caveatText`, `factCaveatText`,
    `agentChipText`, `DashItem.agentDraft`); the opened card shows two lines
    of the body, the link, or the file's name and size, and one button drawn
    like "edit date" (a glyph, then the words): "review and submit" ("check
    canvas" once a submission went out with no answer). A draft on an item
    that cannot be submitted online still shows, chip and all; the sheet
    says why. The first open marks the draft `seen`. Only the newest open
    draft per item shows. Once the phone sends it and Canvas takes it, the
    card goes to prev at once (`completeAfterAgentSubmit`: the shown card is
    found through its own id, a `linkedID` or a hidden twin by
    `shownAssignment(forItemID:)`, then `markCompleted`, as a swipe would) and reads
    "submitted by you · drafted by claude" there
    (`AppState.agentSubmittedNamesByItemID`, from the attempt records, which
    now keep the agent's name; `DashItem.agentSubmittedBy`).
  - **The notice.** One local notification per new draft, "Claude drafted
    Problem Set 7" (`AgentDraftNotices`, remembered in
    `agentDraftsNotifiedV1`, bounded at 200), only for a draft whose card
    is on the dashboard, posted with the turned-in notices' rules.
  - **The review sheet** (`AgentDraftReviewSheet`, redesigned 2026-11-11).
    Why: on Marco's phone a plain-text draft on PHYS 0151 "Problem Set 7"
    (Canvas `submission_types` = `online_upload` only) opened, Submit ran the
    preflight, the preflight refused the text with `.unsupportedType`, and
    the sheet printed "submit this one in canvas", which read as "review and
    submit didn't work". Now the sheet **knows what Canvas takes before the
    student decides**: when it opens, once per draft (memory,
    `AppState.agentDraftAcceptanceByDraftID`), `agentDraftAcceptance` answers
    "not online" without asking anyone for an item the phone can never send
    (no Canvas ids, a quiz, Gradescope, nothing to submit), else uses what
    the last structured-sources run read off the assignments list
    (`CanvasOverrideAssignment.submissionRules`: `submission_types`,
    `allowed_extensions`, `locked_for_user`, kept in memory in
    `canvasSubmissionRulesByAssignmentID`) **only when it lets the student
    send**: a list answer that would block (locked, nothing online) can be
    hours old, so it is confirmed with one live GET and only the live answer
    blocks (cached once confirmed; a GET that cannot be had blocks nothing
    and the submit's preflight decides), else runs the submit's own
    preflight GET early (`CanvasSubmissionClient.fetchRules`; the same request
    the submit makes first, so no new network call and `docs/PRIVACY.md` is
    unchanged). `CanvasAcceptance.derive` turns the four fields into text /
    link / file (with extensions) / nothing online / locked;
    `DraftSubmitPlan.make` turns (draft kind × that) into the routes on
    offer, the default, or a block. Top to bottom (trimmed 2026-11-11,
    Marco: "a lot of needless text in the submission"): the class code in
    its accent ink and the title (Familjen 24), one header; "drafted by
    claude" in grape; the agent's note, always behind a collapsed "note"
    disclosure (since 2026-11-11; a short one was a visible line before); the draft full width (the text in Inter
    16, selectable; or the rendered pdf pages inline in a PDFKit view, no
    caption; a link as a ruled 56pt row that opens it; a file as a row with
    name, size and "preview", QuickLook); **one status line**
    (`DraftReviewStatus.resolve`, pinned by `DraftReviewStatusTests`): a
    small spinner, no words, while Canvas is asked; then "canvas takes a
    pdf or docx" / "canvas takes text" / "can't be submitted online" /
    "locked in canvas", or in its place a refusal for this draft ("canvas
    won't take .zip · pdf only", "couldn't make a pdf") or the outcome of the last tap (which
    always wins), never two; the `SmoothSegmentPicker` "send as text" /
    "send as pdf" only when both go; then, pinned at the bottom on paper, a
    filled grape 48pt squircle "submit to canvas" (confirmation names the
    kind, "send problem set 7 as a pdf?", and no message since 2026-11-11;
    "goes in under your name" went) and a plain "decline". Blocked, "open in canvas" (a text
    link to the Canvas app) takes the submit's place.
    Choice rules: a text draft on a file-only assignment goes as a pdf
    (**any** text draft, plain or markdown: `DraftDocumentRenderer`
    renders plain text too, paragraphs on blank lines, single breaks kept,
    nothing read as markup); on a text-taking assignment "send as text" is
    the default and the pdf optional, except that a markdown draft where
    Canvas takes both text and files defaults to "send as pdf"; if the early read failed the draft's
    own kind is offered (text beside pdf, markdown leaning pdf) and the
    submit's preflight decides. Results, one short line each since 2026-11-11 (no "try again", no
    "here"): "no connection", "sign in to canvas first", "locked in canvas"
    + open in canvas, "may have gone in · check canvas" + open in canvas +
    done, "couldn't reach canvas", "canvas refused it"; submitted is a full-sheet state (teal tick, "submitted to
    canvas", done) only when the read-back verified it; unverified, the
    sheet stays with "submitted · not confirmed" as its one
    status line, open in canvas and done (the "in at 9:41 pm" line was
    taken out 2026-11-11). Every string in `AgentConnectionCopy`, pinned by
    `AgentConnectionCopyTests`; the table and choices by
    `DraftSubmitPlanTests`.
  - **Submitting** (`CanvasSubmissionClient`, promoted from the spike, and
    `AgentDraftSubmitter`): a preflight GET of the assignment decides
    everything that can refuse (submission types, `allowed_extensions`,
    locked, `can_submit`, session, CSRF token) before any POST; then the
    attempt record is written (`AgentSubmitAttemptStore`, its own JSON file
    under Application Support, written `.atomic` before `begin` returns);
    then, for a file, Canvas's slot POST, the multipart upload to the slot's
    URL with no cookie or CSRF header, and a confirm GET on a redirect; then
    the submission POST, **exactly once, never retried, not even after a
    422**; then a verify GET of `/submissions/self`. A 2xx with an id is
    `submitted` (verified or not); a refusal by Canvas or a request that
    never left the phone is `failed`; a 5xx, a timeout or a lost connection
    after the POST is indeterminate: the record stays, the card says "check
    canvas", nothing retries. A draft with a record is never submitted
    again, whatever the server says, and cannot be declined either.
    Outcomes are reported with `draft` (`submitted` with
    `canvas_submission_id` and `attempt`, or `failed` with a short
    `error_class`). Disconnecting Canvas and turning the opt-in off clear
    the drafts, the cache, the notice memory, the known-connection ids and
    the attempt records. Since 2026-11-11 disconnecting Canvas also clears
    the assignment-PDF pass's memory (`attachmentAttemptsV1`,
    `lastAttachmentSyncSummaryV1`) and the in-memory Canvas submission
    rules the review sheet reads first.
  - **Text as a PDF** (2026-11-10 for markdown; 2026-11-11 for every text
    draft; compiled and tested, never on a phone). claude.ai will not emit a
    144,000-character base64 PDF, so a document travels as source text and
    is rendered on the phone. `DraftDocumentRenderer` (Kit, `Agent/`):
    `pdfData(forDraftBody:format:)` picks markdown (a heading, list, code
    fence, emphasis, an explicit first line `<!-- format: markdown -->`, or
    a `format` field) or plain text (`plainParagraphs`,
    `attributedString(fromPlainText:)`). Markdown: `AttributedString(markdown:)`
    to blocks, Inter 11.5 pt body, larger Inter-Bold headings, Space Mono
    code. Both: US Letter with 1-inch margins through
    `UIGraphicsPDFRenderer` + `CTFramesetter` behind `#if canImport(UIKit)`
    (macOS answers nil, and the plan then offers no pdf). `$...$` math stays
    text. Submit sends it as `<title>.pdf` (`application/pdf`) through the
    ordinary file path, same attempt record, same never-twice rule. A render
    failure drops the pdf route with "couldn't make a pdf".
  - **Connected.** After the right number is picked the approve sheet
    becomes a confirmation ("connected", done; "go back to claude to
    finish" taken out 2026-11-11) instead of closing itself a second later; and a
    connection that appears in the list while the app is open (the
    connection row is created when Claude trades the code, after the
    approval) raises a one-line "connected to claude" under the status
    lines, dismissed with a tap (`AppState.agentConnectionBanner`,
    `noteAgentConnections`; the first list on an install only records).
    Marco, 2026-11-09: "there should be some UI that makes it clear when
    you're connected since it is not that clear."
- **Pair a laptop** (2026-10-22, never compiled). Scanning the Chrome
  extension's QR code with the iPhone camera opens Smooth
  (`smooth://pair?c=…#k=…`, `.onOpenURL` in `RootCore`) on "pair this
  laptop?" (`PairLaptopSheet`), Penn installs past onboarding only. On
  "pair" the phone claims the code under its own token and keeps the key
  in the Keychain (`SyncKeyStore`). From then on `ContentView.refresh()`
  runs `deviceSyncPass()` (foreground only, at most every 2 minutes):
  fetch the laptop's sealed snapshot, merge, apply what the laptop changed
  through the same paths a swipe, an edited date and the add sheet use
  (inside `RemoteApplyGate`, so the tap hooks do not re-date them), then
  seal and put the phone's own. Profile → accounts shows a "laptop" row
  with "unpair" when paired. Pairing a second laptop unlinks the first.
  Unpairing keeps the change log; disconnecting Canvas clears it and the
  key.
- **Chrome extension** (`chrome-extension/`, started 2026-10-22; running
  in Olisa's Chrome since 2026-10-23, and by 2026-10-24 20:00 UTC it had
  uploaded 692 documents across 10 courses, 53 of them PDF `file`
  documents from one course, read from the live table). A helper for the
  phone, Penn only, loaded
  unpacked: it collects course material the phone cannot reach with the
  browser's own sessions, and syncs the student's completions, edits and
  manual tasks with the phone, end-to-end encrypted after a QR pairing.
  What is built and what is only designed: `docs/CHROME_EXTENSION.md` →
  Status.

## Commands

```bash
# Tests — the primary gate. Runs on the macOS host.
cd LowHangingFruitKit && swift test
# If a parallel run hangs (see Test baseline), this is the reliable form:
cd LowHangingFruitKit && swift test --no-parallel

# iOS build (simulator)
xcodebuild -project LowHangingFruit.xcodeproj -scheme LowHangingFruit \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build

# iOS build to a connected phone, then install and launch
xcodebuild -project LowHangingFruit.xcodeproj -scheme LowHangingFruit -configuration Debug \
  -destination 'id=<device UDID from -showdestinations>' -allowProvisioningUpdates build
xcrun devicectl device install app --device <CoreDevice id from `xcrun devicectl list devices`> <path>/Smooth.app
xcrun devicectl device process launch --device <CoreDevice id> com.lhf.lowhangingfruit

# The three lines above as one step, finding both ids of the plugged-in phone
# itself (2026-11-11; ran end to end on Olisa's Mac that evening: built,
# installed and launched `v12` `748ced7` on his iPhone 17. An earlier run the
# same hour failed with "Unable to find a destination" while devicectl listed
# the phone; replugging it cured that, and the script now falls back to a
# generic/platform=iOS build when it recurs. The fallback ran for the first
# time on 2026-11-12 and built; the install then failed because the phone was
# not connected at all, so the script now waits up to two minutes for it. That
# wait ran on his Mac on 2026-11-13: the phone read "unavailable" at the start
# and the build was installed and launched at the end.):
bash scripts/build-to-phone.sh

# macOS build (the package; `swift test` also exercises this)
cd LowHangingFruitKit && swift build

# Backend — Deno/Supabase Edge Functions, a separate toolchain from the above
cd backend && deno task test
cd backend && deno task check
```

Since 2026-11-02 every push to `v8` also runs the three suites on GitHub's
runners (`.github/workflows/tests.yml`: `swift test --no-parallel` on a
macOS image with Xcode 26 selected, the Deno suite with `--no-check`, the
extension's `npm test`). It is the compile gate when no Mac is at hand; it
builds no app and signs nothing, so the archive and the phone still need a
Mac. Since 2026-11-10 a manual run (`workflow_dispatch`) also runs
`ios-build`: the unsigned iOS `xcodebuild` for a generic device, which is
the compile check for the widget and `#if os(iOS)` code when no Mac is at
hand. Read a run with `gh api
repos/OlisaNW247/penn-dashboard/actions/workflows/tests.yml/runs`.

`xcrun devicectl` launch fails with `FBSOpenApplicationServiceErrorDomain
error 1` when the phone is locked; the install still succeeded. The built
product is `Smooth.app` (see the macOS naming trap below).

`-LHFDemoData` (DEBUG only) seeds the bundled sample courses so the app is
usable without a real Canvas session, and pairs with `-LHFShowSettings`,
`-LHFShowGrades`, `-LHFShowReport`, `-LHFShowAssistant`, `-LHFTabAll` or
`-LHFTabDone` to land directly on a screen:

```bash
xcrun simctl launch booted com.lhf.lowhangingfruit -LHFDemoData -LHFShowAssistant
```

With `-LHFDemoData`, `-LHFDemoAgentState` (2026-11-11, DEBUG only,
`AppState+AgentDemo.swift`) adds the agent connection in memory: one
connected agent "claude" last used 2h ago, a text draft on "PSet 6: hashing"
and a file draft on "Lab report 4", prev's "Recitation worksheet" as
"submitted by you · drafted by claude". `-LHFDemoAgentOff` is the same with
the switch off; `-LHFShowCodeSheet` and `-LHFShowApproveSheet` open those
sheets; `-LHFDraftReviewHarness <state>` opens the review sheet directly in
one of `text`, `textFileOnly`, `file`, `link`, `locked`, `offline`, `signIn`,
`submitted`, `unconfirmed`, `failed`. While it is on, `agentAPI` is nil and
nothing is persisted, so no call reaches the server. The screenshots of
2026-11-11 (`docs/v11-ui/`) were taken with it.

Since 2026-11-22 the renewal log also carries the Duo trust check's words:
"duo trust check: entered …", then one of "reading jar", "jar read", and the
decision ("start", or the refusing guard: "no-trust-cookie", "far Nd",
"session-expired", "awaiting-duo", "password-disabled", "cannot-auto-login",
"in-flight", "login-pane", "attempt-spacing", "credential-spacing",
"failed-spacing", "pending", "cannot-proceed"), "duo jar: N cookies, M duo"
(counts) on every jar read, and "duo trust renewal: extended | unchanged"
after a forced attempt.

`-LHFRenewDuoTrustNow` (DEBUG only, 2026-11-21) treats Duo's remembered-device
trust as about to lapse for that launch and forgets the last forced
attempt, so the forced re-authentication (`force_login=1`, Stay signed in)
runs on the first foreground pass; wait ten minutes after any password
submission first, or the renewer refuses to fill.

`-LHFAgeCanvasSession` (DEBUG only) backdates the saved Canvas cookies'
`capturedAt` by 25 hours before launch, so the real renew-on-open path runs
now instead of tomorrow. Every silent-renewal step in a DEBUG build is
printed as an `LHF-RENEW` line and kept in `UserDefaults.lhf`
`debugRenewalLogV1` (last 50: time, app state, status; never a cookie, URL
or credential). Watch it live on a tethered phone (the `--` matters, or
devicectl eats the flag):

```bash
xcrun devicectl device process launch --console --terminate-existing --device <CoreDevice id> com.lhf.lowhangingfruit -- -LHFAgeCanvasSession
```

After the fact, read it (and the session flags) straight off the phone,
read-only, from the App Group plist:

```bash
xcrun devicectl device copy from --device <CoreDevice id> --domain-type appGroupDataContainer --domain-identifier group.com.lhf.lowhangingfruit --source Library/Preferences/group.com.lhf.lowhangingfruit.plist --destination /tmp/lhf.plist
```

That copy only works while the installed app is a developer build. Against
the App Store copy it fails with `ContainerLookupErrorDomain error 7`,
and a Release build keeps no renewal log anyway. Installing a DEBUG build
over the store copy keeps everything (same team, `24A3TDB277`, so the data
container, App Group and Keychain all carry over) and makes the container
readable; copy the plist and cookie jar before the first launch to see the
state the store build left. Going back to the store copy means deleting
the app, so the phone stays on the debug build until the next App Store
update installs over it.

`-LHFSessionDiagnostics` (DEBUG only) snapshots what the silent re-login
has to work with at launch: whether a PennKey password is on file, and
every saved Canvas cookie's domain, name, expiry and capture time (never a
value). It prints `LHF-DIAG` lines and keeps them in `UserDefaults.lhf`
`debugSessionDiagnosticsV1`. Run it before `-LHFAgeCanvasSession`, or
together with it (the snapshot is taken first).

Since 2026-11-18 (blind) a DEBUG build also keeps `debugWakeLogV1` in
`UserDefaults.lhf` (last 50 lines, `DebugWakeLog`): one line per Sweeper
read or wake, "<time> <source> <outcome> <ms>ms cancelled <n> request(s)
<m> alarm(s)", where source is `foreground`, `launch`, `poll`, `bg`,
`push`, `grades`, `gradescope` or `structured`; never a title, id or URL.
Since the evening of 2026-11-18 the minute loop writes its own trace under
source `poll`: "poller start" / "poller stop", and "tick nil-ring", "tick
far-ring", "tick past-ring" or "tick poll" (inside the hour, whether this
minute polled or waited) only when the word changes from the last tick; and
a foreground, launch or refresh-pass check that does not poll writes "skip
unbound" / "skip nil-ring" / "skip far-ring" / "skip past-ring" under its
source, one per pass, so a long idle stretch fills the 50 lines in a few
hours. Read the log soon after a test.
Beside it, in Release and DEBUG alike, `sweeperCountsV1` (`SweeperCounts`):
`armed`, `cancelledAtObservation.<source>`, `readsUnknown`, `polls`,
`pollsBackedOff`, `wakes.bg`, `wakes.push`, `moments.sent`, `registerFailed`,
`putFailed`, `pushNoSession`. Counts only. A `register-failed` line at every
foreground is what a build without the `aps-environment` entitlement looks
like (Known gaps), and is expected until Olisa's step.
Read both off the App Group plist with the `devicectl` copy above. They
exist because the 2026-11-16 plan says the Sweeper's accuracy is proven by
counts (`rangSubmitted` to zero), and nothing on a device said before
which read did the work.

Since 2026-10-19 (blind) the App Group plist also holds one-line summaries of the
last announcement sync (`lastAnnouncementSyncSummaryV1`: where it exited,
Canvas count, eligible, finds, errors, processed, the first error's kind,
"gave up N"), the last Ed task pass (`lastEdTaskSyncSummaryV1`, 2026-10-20,
blind: eligible, finds, errors, processed, first error; a run with nothing
to read is written in front of the last real line, "| last run:") and the
last course-material sync (`lastCourseKnowledgeSyncSummaryV1`: outcome,
courses, documents, manifest, upload, the Ed status line); a DEBUG build
with `FeatureFlags.profileDiagnostics` flipped to true shows the three as
"announcements", "ed tasks" and "course material" rows in Profile →
accounts, under the ed discussion row (they were in a "sign-in
diagnostics" disclosure before the merge, which no longer exists, and in
plain view until the owner hid them on 2026-10-20); with the flag off,
as it is, this plist copy is the only way to read them.
Counts and words only, never a title, id, body or URL. They exist because
on 2026-10-19 the Announcement Watcher produced no Ed finds on Olisa's
phone and nothing on the device said where the sync had stopped.

Crash reports come off the phone the same way (`--domain-type
systemCrashLogs`, files named `Smooth-<date>.ips`; list them with
`xcrun devicectl device info files --device <id> --domain-type systemCrashLogs`).
An `.ips` is one JSON header line plus a JSON body: read the thread with
`"triggered": true`. Reading someone else's phone needs it paired in
Xcode → Devices and Simulators first; Finder's "Trust" alone is not
enough for `devicectl`.

Release upload (2026-09-27, the path that worked; do **not** run
`xcodegen generate` first, whatever `docs/appstore/CHECKLIST.md` used to
say, and bump `CURRENT_PROJECT_VERSION` by hand in both `project.yml` and
`project.pbxproj`):

```bash
xcodebuild -project LowHangingFruit.xcodeproj -scheme LowHangingFruit -configuration Release -destination 'generic/platform=iOS' -archivePath build/Smooth.xcarchive -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath build/Smooth.xcarchive -exportPath build/export -exportOptionsPlist docs/appstore/ExportOptions.plist -allowProvisioningUpdates
```

The export step uploads straight to App Store Connect, using the Apple
account signed into Xcode. Submitting for review is a separate, manual
step in App Store Connect; there is no API key on the dev Mac.

## Test baseline

**Current on `claude/friends-2026-12-19` (2026-12-20, same professor): 5391 tests / 585 suites, the same single red, same command; Deno 1420 / 0 on the runner.**

**Before it (2026-12-20, invite lines and the crop step): 5376 tests / 583 suites, the same single red, same command.**

**Before it (2026-12-20, the growth pieces): 5366 tests / 582 suites, the same single red (one run also showed the known `LedgerSchemaRehearsalTests` flake, gone on the rerun), `swift test --no-parallel` alone on Olisa's Mac, simulator build green.**

**Before it (2026-12-19, later, with the degree button, "tap" and profile pictures): 5316 tests / 570 suites, the same single red, the same command, simulator build green.**

**Before it the same day (the friends phone side, flag off): 5291 tests / 565 suites, `swift test --no-parallel` alone on Olisa's Mac (40.9 s, helper domain cleared first), one red: `AnnouncementSheetTests` "an undated task a week past its post…" (3 issues), the same date-dependent test the line has carried since 2026-12-12. The iOS simulator Debug `xcodebuild` succeeded and the app was run there. Over `olisa/degree-tab`'s 5182 / 549: the friends suites (`FriendsKitTests`, `FriendsAppStateTests`, `FriendsClientTests`, `FriendsScreensTests`).**

**Deno on `claude/friends-2026-12-19` (2026-12-19, the friends backend): 1378 passed, 0 failed, `deno test --no-check` on the GitHub runner (the `tests` workflow on the push of `a46d8a2e`), 79 of them the friends suites (`friendsStorePostgrest` and `friendsIdentity`, `friendsMatching`, `friendsBoops`, `friendsDeletion`, `friendsHandler`); 1299 before the branch. The report-only type check found no error in the friends files (7 old ones elsewhere, `catalog.ts` and `finalExams.ts`). The new `sql` job ran `backend/scripts/sql-check.sh` in Postgres 16: all 23 migrations applied, the friends migration twice, `friends.test.sql` 47 checks passed with every older SQL test. It took three rounds, the third (the review fixes) green at once: the first compile failed 2 of 1361 (a key order in a new test, and an existing test that pins the Sweeper's rows as the first thing account deletion removes), and the SQL test's first insert reused ids an earlier test owned. No Swift changed on this branch; the Swift job runs on the push all the same and its count is `olisa/degree-tab`'s. There is no Deno, Node or Docker on Olisa's Mac: the runner is the only place any of this has run, and its results are read from annotations (`.github/workflows/tests.yml`).**

**Current on `olisa/degree-tab` (2026-12-12, Sandbox delete and blank plans, the stale fix): 5170 tests / 546 suites, same one red. Before it (editable proposed plans): 5168 tests / 546 suites, same one red. Before it (Sandbox cards open schedules): 5158 tests / 543 suites, same one red. Before it (Path@Penn session keeping): 5151 tests / 542 suites, the one red the known announcement test; simulator build succeeded. Before it (the declutter pass, then the chat's notice and starters removed: 5143 / 540): 5144 tests / 540 suites, the one red still `AnnouncementSheetTests` "an undated task a week past its post…"; the simulator build succeeded. Before it the same day (the Sandbox): 5133 tests / 538 suites, one red, `AnnouncementSheetTests` "an undated task a week past its post…" (3 issues), which fails identically in the untouched `degree-progress` checkout the same day and passed on 2026-12-11, so it reads as a date-dependent test and not this work; nobody has looked at why. The timing tests that failed on the 11th passed in this run. The simulator build succeeded.**

**Current on `olisa/degree-tab` (2026-12-11, evening, the Alarm-page type and difficulty colours): 5116 tests / 535 suites; every run that evening had reds, all wall-clock budgets (`FuzzTests`, a deadline test) plus the known `LedgerSchemaRehearsalTests` flake, and no other test failed. The same fuzz tests failed the same way in the untouched main checkout the same hour, with the Mac on battery at 13% and a load average of 7 to 17, so it reads as the machine; no clean idle run was had. Run it again plugged in before trusting it as green. The simulator build succeeded and the screen was looked at there.**

**Current on `olisa/degree-tab` (2026-12-11, the taken-class gate): 5108 tests / 533 suites, all green, `swift test --no-parallel` alone on Olisa's Mac (40.6 s); the simulator build succeeded. Before it the same day (the Schedule page with the chat and proposals): 5091 tests / 532 suites, green apart from one run's `LedgerSchemaRehearsalTests` flake (passes alone). Before it the same day: 5069 tests / 528 suites, all green, `swift test --no-parallel` alone on Olisa's Mac (39.5 s); the iOS simulator build succeeded and the tab, the three views, a term page and home's header were looked at there. Marco's line was 5079 / 527; the calendar's 18 tests and the more grid's 9 went with them, the new layout and `DegreeTermSummaryTests` added the rest.**

**Current on `claude/degree-hub-61d0de` (2026-12-09, the degree hub): 5019 tests
/ 524 suites, `swift test --no-parallel` on Marco's Mac, exactly the predicted
count over the tab-bar line's 4995 / 519 (+16 / +1 `StairFirstTermTests`, +16 /
+4 `DegreeHubTests`, -8 tests removed with their features, named in the
commit). The full run's only reds were three wall-clock budgets in "Fuzz: very
long announcement text" while the iOS build ran beside it; the fuzz suites alone
afterwards were 13 / 8 green in 57 s. The unsigned generic iOS Debug
`xcodebuild` of the same tree succeeded. Not on a phone.**

**Current on `v13` (2026-11-24, `a9384e4`): 4536 tests / 479 suites, all green,
no known issue, `swift test --no-parallel` on the GitHub macOS runner
(manual run 45299804944, 116 s), with the unsigned iOS `xcodebuild`, Deno and
the extension suite (543) green in the same run.** The 3.5.0 (21) gate was
4491 / 468 with one known issue (R-M1); `v13` adds the McGraw Hill
groundwork's 42 tests in 10 suites (4533 / 478 at `07045ce`, run
45298163154), then the test-pass fixes: `AgentOffSwitchCleanupTests` (+1
suite), `signOutClearsPendingGroupChat` and a pure-rule case, and R-M1's
`withKnownIssue` removed. One red on the way (`V11PhoneStateTests` key guard,
the new one-shot's key had no clear path; fixed, not loosened). Nothing from
`v13` is on a phone.

**On `claude/test-sweeper-signin-1cb733` (2026-11-22, the hostile test pass over
the Sweeper and sign-in work, off the line's `c694ce7`): filtered runs only,
never the full suite. The 25 new tests / 8 suites of
`SweeperSignInTestPassTests.swift` green (`--filter TestPass`); the 20 existing
suites touching the changed files, 267 tests / 29 suites, green; the unsigned
iOS Debug build of the tree succeeded. Predicted full count after the merge:
4400 / 449 (4375 + 25, 441 + 8); read it off the master's run, not this line.
Other sessions were running filtered suites on the Mac at the time (the
shared-defaults trap), so nothing here is a baseline.**

**Current on `claude/ambassador-header` (2026-11-22, `0615d3a`: the 3.5.0 test
pass and its evaluation, the overdue swipe lesson and the founder contacts
merged): 4491 tests / 468 suites, all green apart from one deliberate known
issue, `swift test --no-parallel` alone on Marco's Mac (61 s, helper domain
cleared first). The Debug build of `0615d3a` is on Marco's iPhone, checked by
him and approved to ship; 3.5.0 (21) is archived from this commit.**

**Current on `claude/ambassador-header` (2026-11-22, `10b8d5b`: ambassador
round four merged; then `48afea1` adds only the one-line users count,
`4bb1282`): 4449 tests / 459 suites, all green, `swift test --no-parallel`
alone on Marco's Mac (100 s, helper domain cleared first) on `10b8d5b`, and
the unsigned iOS Debug build of it succeeded; on `48afea1` the 88 ambassador
tests in 20 suites are green. The 3.5.0 (21) archive is to be cut from
`48afea1` or later.**

**Current on `claude/ambassador-header` (2026-11-22, `1c044bb`: ambassador
rounds three and four, two plainly named kinds of post and the one-line users
count under "Ambassador", fast-forwarded in): 4447 tests / 458 suites, all
green, `swift test --no-parallel` alone on Marco's Mac (94 s, helper domain
cleared first, load under 4); the unsigned iOS Debug build succeeded. The same
count as `f43f781`: the two rounds re-pointed existing pins and added none
net. This is the tree the 3.5.0 (21) archive is to be cut from.**

**Current on `claude/ambassador-header` (2026-11-22, `f43f781`: `origin/v12`'s
install count merged (`d26d286`) and the ambassador round two
(`claude/ambassador-work-c14201` at `3d3a61f`, with the posters branch and the
Worker guidance) merged on top): 4447 tests / 458 suites, all green, `swift test
--no-parallel` alone on Marco's Mac (94 s, helper domain cleared first, load
under 12); the unsigned iOS Debug build succeeded. The ambassador session's
build of `3d3a61f` is on Marco's iPhone (the dormant `LHFSweeperCheck`
extension left out of that one signed build, because Apple holds a new Program
License Agreement that only the Account Holder, Olisa, can accept; the project
file was restored). The same agreement blocks the 3.5.0 archive.**

**Current on `claude/ambassador-header` (2026-11-22, `d77018b`: the four side
branches merged, `claude/test-sweeper-signin-1cb733` (the Sweeper and sign-in
test pass, `docs/TEST_SWEEPER_SIGNIN_2026-11-22.md`), `claude/release-review-3766d5`
(`docs/RELEASE_REVIEW_3.5.0_2026-11-22.md`), `claude/onboarding-work-f6b7f1`
(the onboarding pass) and `claude/ambassador-work-c14201` (ambassador mode cut
to four tasks), plus the hidden renewer's app-link guard and the reviews'
fixes): 4421 tests / 452 suites, all green, `swift test --no-parallel` alone
on Marco's Mac (96 s, helper domain cleared first, load under 20); the
unsigned iOS Debug build succeeded. The fuzz suite's time budgets failed at
`3eb02ef` under a load average of 109 with four sessions compiling, and
passed here on an idle Mac; read a fuzz timing red as load first. Nothing
from these merges is on a phone. Left out: `claude/ambassador-posters-f068d6`,
uncommitted and waiting on Marco.**

**Current on `claude/ambassador-header` (2026-11-22, `sweeper/force-quit-check`
`43d95f3` merged in at Marco's "merge this when you get the chance"): 4375
tests / 441 suites, all green, `swift test --no-parallel` alone on Marco's
Mac (99 s), exactly the predicted sum (4348 + 27, 436 + 5); the unsigned
iOS Debug build of the merged tree succeeded, the first build with the
`LHFSweeperCheck` extension target beside the Duo work. One conflict, in
this file's Test baseline, kept both sides. Nothing on a phone from the
merge; the extension is dormant until Olisa's push steps (Known gaps).**

**Current on `claude/ambassador-header` (2026-11-21, later: the Duo trust
renewal and the missed-push notice): 4348 tests / 436 suites, `swift test
--no-parallel` alone on Marco's Mac (180 s of tests), after one red in the
full run: `SignInHealthTests` "the latest of two expiries wins" pinned the
old any-Duo-cookie rule for `duoTrustExpiry` and was re-pinned to the
trust-cookie rule with a year-long other cookie beside it (+1 test for the
no-trust-cookie jar), green alone with the two new suites; the unsigned iOS
Debug build of the same tree succeeded. +23 / +2 over 4325 / 434:
`DuoTrustRenewalTests` (14), `DuoWaitNoticeTests` (8), the re-pin. Nothing
on a phone; the force_login question is in Known gaps.**

**Current on `sweeper/force-quit-check` (2026-11-21, the force-quit check
on top of `claude/ambassador-header` `4bd49bc`): 4352 tests / 439 suites,
all green, `swift test --no-parallel` on Marco's Mac; Deno 945 passed
(run without type-checking: `deno task test` fails type-checking before
any of this work on four `TS2741` errors at `_shared/catalog.ts:861`,
`CatalogEntryMeetingWire` missing `room`, untouched here).** +27 / +5 over
the line: `SweeperForceQuitKitTests` (manifest window, the check table,
inbox, files and its drain race, cookie mirror codec), `SweepHandoffTests`, one
`SubmissionReadTests` (`excused`), one `SubmissionObservationTests`.
`BerserkAlarmTests`' pbxproj sound test now checks both extension targets
(it hard-coded one). iOS Debug and Release and macOS Debug unsigned builds
green; nothing signed, nothing on a phone.

**Before that, on `claude/ambassador-header` (2026-11-21, the release line with
`origin/v10` `d22ec49` and `origin/v12` `8fc16c8` merged in): 4325 tests /
434 suites, all green, `swift test --no-parallel` alone on Marco's Mac
(107 s of tests, helper domain cleared first, no other run on the machine).**
The merges' Swift merged itself except `AmbassadorTests.swift`, where git's
"keep both" put `v12`'s new suites inside the release line's
`AmbassadorHeaderTests` body (one closing brace short; the first full run
did not compile) and the file was rebuilt as `v12`'s file plus the header
suite appended. The count is the sum of the three lines' own additions
over 4254 / 421: `v10`'s tree work (`AskExcerptBudgetTests`,
`CanvasOwnSectionsTests`, `PassageSituatingTests`, `CourseKnowledgeHeldSyncTests`
additions), `v12`'s ambassador playbook and captures suites, and this
line's `LastHourPollerWiringTests` (+3 since the 18th) and
`BuzzOnlyDeliveryTests` (+5). The unsigned iOS build result is in the
Release state paragraph. Nothing on a phone yet from the merges.

**Current on `claude/sweeper-build-0a4dd0` (2026-11-18, the server wake,
phase 2): 4254 tests / 421 suites, all green, `swift test --no-parallel`
alone on Marco's Mac (92.8 s, helper domain cleared first), exactly
+41 / +6 over the Release 1 run below: `SweeperWakePlanTests` 9,
`SweeperWakeRulesTests` 3, `SweeperWakeClientTests` 5,
`SweeperWakePassTests` 13, `PushWakeTests` 8, `SweeperWakePlistTests` 3;
nothing removed, no existing test changed. The eight skipped tests are the
agent and degree ones that skip while their flags are off, as before. The
unsigned iOS Debug build (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`)
of the same tree succeeded, the only compile of `App/LHFApp.swift`'s new
delegate and of `BackgroundRefresh.swift`'s push wake. Deno 942 (from 902),
`deno task check` clean, Node 67 (from 51), `sql-check.sh` green on Docker
with the `pg_cron` / `pg_net` paths skipped. Nothing on a phone, nothing
deployed.**

**Before it, the same day (Release 1): 4213 tests / 415 suites, `swift test --no-parallel`
alone on Marco's Mac (92.6 s, helper domain cleared first), with one red on
the first run, `BackgroundWakeReplanTests` "the re-plan builds its items the
way the dashboard does", a source scan pinned to `replan`'s old single body
after the wake's item assembly moved into `dashboardItems(for:)`; re-pinned
to the two-part shape (nothing loosened) and green alone. +55 / +9 over
4158 / 406, nothing removed: `SubmissionReadTests`, `LastHourPollTests`,
`SweeperQuietReasonTests`, `SubmissionObservationTests`, `DebugWakeLogTests`,
`CancelAtObservationTests`, `PlannerWindowClientTests`,
`PlannerWindowApplyTests`, `LastHourPollerTests`, and three source-scan
cases in `LaunchRefreshStructureTests`. The unsigned iOS Debug build
(`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`) of the same tree
succeeded. Nothing on a phone.**

**Current on `claude/v12-isolate-ab8b22` (2026-11-17, the agent connection
switched off for 3.5.0): 4158 tests / 406 suites, all green, `swift test
--no-parallel` alone on Marco's Mac (91 s, after `defaults delete
swiftpm-testing-helper` with no other run on the machine); the unsigned iOS
Debug build (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`) of the same
tree succeeded.** +4 / +1 over the 4154 / 405 record, every one accounted
for: +3 / +1 were already on the release line `claude/ambassador-header`
above that record and had never been through a full run (`AmbassadorTests`
+1 test and its suite from the ambassador header, `CompletionSwipeTests` +2
from the either-way swipe); +1 is `AgentDraftsStateTests.killSwitchOff`,
which runs only while `FeatureFlags.agentConnection` is false. Eight tests
are counted and skipped: the five `DegreeWiringTests` fixture tests (as
before) and three agent tests that read what the switch now hides
(`AgentDraftsStateTests` "the card's view" and "prev: a draft the student
sent", `V11PhoneStateTests` "a decline is refused once an attempt exists");
setting the flag back to `true` runs them and skips `killSwitchOff`.
Nothing deleted.

**Deno on `claude/agent-debug-998a30` (2026-11-12, off the `v12` merge
`79b3a99`): 902 passed, 0 failed (898 + 4: the sliding upload expiry, its
ceiling, and the Postgrest `touch`), `deno task check` clean. No Swift
touched; the Swift count is the line below.**

**Merged on `v11` 2026-11-12 (`origin/v12` `4aadc3c`, Olisa's ambassador mode
and the switched-off degree progress, merged into `v11-master` `2f49f8d` at
the commit that carries this line): 4154 tests / 405 suites, all green,
`swift test --no-parallel` alone on Marco's Mac (92 s), exactly the predicted
sum (3948 + 206, 379 + 26: `v12`'s 3880 / 377 on the runner less the `v10`
base 3674 / 351; `v11-master` was 3948, not the 3947 recorded below, because
`2542c18`, the control row's 4pt lift, added one `DashboardSmallFixesTests`
case after that record and nobody re-counted). Five of them are `DegreeAppStateTests` fixture tests that
count and skip themselves while `FeatureFlags.degreeProgress` is false, as on
`v12`. The first local run of any ambassador or degree code: `v12` had only
ever compiled on the GitHub runner. The unsigned iOS Debug build
(`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`) of the same tree
succeeded, the first iOS compile of the two lines together. The ambassador Worker's own suite (`cd
smooth-ambassadors && npm test`, Node 22): 45 passed, 31 skipped (the
Sites-artifact comparisons need `SITES_ORIGINAL` and `SITES_EDITED`), none
failed; never add it to the Swift or Deno counts.**

**Merged on `v11-master` 2026-11-12 (the UI branch's phone-pass fixes and
the class-code face, merged at the commit that carries this line): 3947 tests / 379 suites, all green, `swift test --no-parallel` alone on
Marco's Mac (90 s), exactly the predicted sum (3945 + 2); the iOS Debug build
(`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`) of the same tree succeeded. The UI branch's own build of `4e06515` is on
Marco's iPhone 17 Pro since 2026-11-12 afternoon.**

**On `claude/v11-ui-pass-84648c` (2026-11-12, Marco's phone pass and the
class-code face): 3931 tests / 378 suites, all green, `swift test
--no-parallel` alone on Marco's Mac (89 s), +2 over 3929: the "last used"
test went with its strings (-1), the Sweeper order test was rewritten for no
on row, and `UIPassNov11Tests` gained three font tests (+3). The signed iOS
Debug device build of the same tree succeeded.**

**Merged on `v11-master` 2026-11-11 (the update-notes branch and the UI pass
`claude/v11-ui-pass-84648c`, merged at the commit that carries this line):
3945 tests / 379 suites, all green, `swift test --no-parallel` alone on
Marco's Mac (54.8 s), exactly the predicted sum (3922 + 16 + 7, 377 + 1 + 1);
the iOS Debug build (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`) of the
same tree succeeded. The signed Debug build of `9399ab3` was installed and
launched on Marco's iPhone 17 Pro on 2026-11-12 at 13:10 local, over the UI
branch's `e95f1bc`.**

**On `claude/update-notes-13b416` (2026-11-11, off `v11-master`): 3938 tests /
378 suites, all green, `swift test --no-parallel` alone on Marco's Mac (94 s),
+16 / +1 over 3922 / 377: `UpdateChangesTests` (the manifest's `changes`
list). iOS Debug build (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`)
succeeded. Not on a phone.**

**On `claude/v11-ui-pass-84648c` (2026-11-11, off `v11-master` `0a78549`):
3929 tests / 378 suites, all green, `swift test --no-parallel` alone on
Marco's Mac (54 s), +7 / +1 over 3922 / 377: `UIPassNov11Tests` (the
triple-tap rule, the backflip, the hover bounds and wiring), one
`DashboardSmallFixesTests` case (the Sweeper button) and one
`SweeperOnboardingTests` case (the on row first). The iOS Simulator and
signed device Debug builds of `3c9d245` succeeded.**

**Merged on `v11-master` 2026-11-11 (the UI trim `5d7d7a5` plus the three
test-session branches, `claude/v11-test-backend-3b1f1b`,
`claude/v11-test-phone-e16828`, `claude/v11-extensions-ac4092`, merged at
`a1c870e`): 3922 tests / 377 suites green after one merge fix (the phone pass's
no-logs scan named `AgentConnectionsView.swift`, which the trim renamed to
`ProfileAgentRows.swift`); the full run had that one red and nothing else;
Deno 898, `deno task check` clean, Node 51.** Note on the trim's own run (`5d7d7a5`): 3867 / 374 with
one red, the "Fuzz: very long announcement text" 60-second budget missed by
0.33 s while three other sessions compiled (load average 59); the fuzz
suites alone on the idle Mac at 18:40 UTC passed in 55.8 s, so the record
in that commit message ("the suite alone is green") is true as of that
re-run, not as of the commit.

**2026-11-11, the agent UI trim (on `v11-master` `ee653d9` plus the trim,
uncommitted when measured): 3866 tests / 374 suites, all green, `swift test
--no-parallel` (was 3855 / 373); the follow-up decisions the same day added
one test (`DraftReviewStatusTests`), full run not repeated here.** The
paragraph below is the older record.
**Deno on `claude/v11-test-backend-3b1f1b` (2026-11-11, off `v11` `ee653d9`):
898 passed (889 + 9: the front's client-address header, the stray staged-object
sweep, the file-name and mime-type checks), `deno task check` clean, `node
--test backend/scripts/*.test.mjs` 51, `backend/scripts/sql-check.sh` green
(OrbStack). No Swift touched.**
**Current on `claude/v11-test-phone-e16828` (2026-11-11, off `v11` `ee653d9`):
3910 tests / 376 suites, all green, `swift test --no-parallel` alone on
Marco's Mac (99 s), +55 / +3 over `v11`'s 3855 / 373, nothing removed: the
v11 phone test pass (`V11SubmitRulesTests` with `V11ProblemSet7Tests`,
`V11HostileInputTests`, `V11PhoneStateTests`; the report is
`docs/V11_TEST_PHONE_2026-11-11.md`). One existing scan,
`AgentConnectionWiringTests` "the drafts pass keeps the snapshot pass's
gates", now reads the `AgentPassRules.shouldStart` spelling. iOS Debug
build green. The PDF-only cases ran on an iPhone 17e Simulator
(`xcodebuild test -scheme LowHangingFruitKit-Package`, 37 / 3 green), the
first time the paginator itself has been under test.**

**Current on `agent/connection-v11` at the merge of 2026-11-10 (about 06:45
UTC, 01:45 US Eastern): 3819 tests / 369 suites, all green, `swift test
--no-parallel` alone on Marco's Mac (55 s). The tree is `agent/connection-v11`
(the agent connection through the assignment-PDF pass, 3754 / 362) plus three
session branches merged that night, `claude/quiz-inclass-9d38b8` (+9 / +1:
`NothingToSubmitLabel`, `CourseKnowledgeHeldSyncTests`),
`claude/v11-backend-645aa0` (Deno only) and `claude/v11-phone-c7aaf2` (+43 /
+5: drafts, the attempt store, `CanvasSubmissionClient`, the review sheet),
plus Marco's `origin/v11` (+13 / +1: the Sweeper page and
`CompletionSwipe.Axis`); every merge was textual in CLAUDE.md and ROADMAP.md
only and the Swift merged itself, so this run is the first compile of the
combination. Deno 871, `deno task check` clean, Node 49. The device build of
this tree went on Marco's phone that night; at its first open (13:15 US
Eastern, 2026-11-10) the held sync and the PDF pass both worked for the first
time (Traps, the `.task` entry). The Phase 3 phone half ran for real on 2026-11-11 02:06 UTC: a draft
from Claude showed on the Problem Set 7 card and the review sheet marked it
`seen`; the redesigned sheet was approved on the phone the same night and
Decline reached the server; and at 22:52 ET 2026-11-10 the first real
Submit went through: Problem Set 7, drafted by Claude from the pooled PDF,
rendered on the phone, submitted from the review sheet, Canvas submission
id 357257138, attempt 1. Every phase of v11 has now run end to end on
Marco's phone.**

**Current on `claude/v11-phone-c7aaf2` (2026-11-10, off `agent/connection-v11`
`2503a3b`): 3797 tests / 367 suites, all green, `swift test --no-parallel`
alone on Marco's Mac (98 s), +43 / +5 over the 3754 / 362 below, nothing
removed: `CanvasSubmissionClientTests` (the CSRF header, the text, URL and
file bodies, the file two-step with no cookie on the upload, the confirm
GET, the attempt-before-POST order, one POST never retried, the
indeterminate branch, verify agreement), `AgentDraftTests`,
`AgentSubmitAttemptStoreTests`, `AgentDraftSubmitterTests` (never twice),
`AgentDraftsStateTests`, plus additions to `AgentConnectionClientTests`,
`AgentConnectionWiringTests` and `AgentConnectionCopyTests` (whose
`connected("claude")` pin became `connectedHeading` / `connectedNext`).
Blind: never on a phone, never against Canvas.**

**Before it, on `agent/connection-v11` (2026-11-10, early morning US Eastern):
3754 tests / 362 suites, all green, `swift test --no-parallel` alone on
Marco's Mac (88 s), +40 / +4 over the branch's 3714 / 358 of 2026-11-08:
the snapshot's Canvas ids and the assignment link lines (+7 / +1), and the
assignment-PDF pass (`AssignmentAttachmentPlannerTests`,
`CanvasFilesClientTests`, `AssignmentAttachmentWiringTests`, +33 / +3).
Deno 870 (was 824: the hardening, the drafts backend, the assignment
context, the file-retirement rule), `deno task check` clean, Node 46. The
Swift pass is blind: never run against real Canvas.**

**On `claude/quiz-inclass-9d38b8` (2026-11-10): the label fix's filtered runs
green (`DueValueSecondaryLabelTests` 8, `NoSubmissionCaveatTests` +1, 40 tests
in 3 suites); full `swift test --no-parallel` alone on Marco's Mac: 3760 / 362, all green
(55 s), +6 over the 3754 / 362 below. Then the held course-material sync
(`CourseKnowledgeHeldSyncTests`, +3 / +1): 3763 / 363, all green (85 s). No iOS
build (no iOS-only code touched).**

**Chrome extension (a separate suite; never add it to the Swift or Deno
counts): 543 tests, all green, on `v8` (2026-11-12, `cd chrome-extension
&& npm test`, node 22 in the cloud container), plus the closed-loop
harness `npm run e2e` (real Chromium, fake Ed/Canvas/backend; it proves
the Ed read and the sealed submission feed; see
`docs/CHROME_EXTENSION.md` → Status, 2026-11-04 onward).** The pure core: term,
course code, assignment ids, content hash, ICS (74), dedup (64),
Gradescope parsing (51), the sync snapshot (18, pinned to the shared
AES-GCM vector the Swift suite also pins), and the course-material
builders (141: HTML text, Canvas URLs, Canvas documents, Ed, sync plan).
Plus 23 for the work list (the phone's todo · all · prev rules and due
phrases) and the Canvas and Gradescope readers against a fake fetch.
Plus 32 for the backend client, the pairing state machine and the QR
encoder (whose pinned matrices were decoded back to their exact input by
OpenCV in a scratch venv; that check is not part of `npm test`).
Plus 28 for the collector and the Ed course matcher, against a fake fetch
and a fake backend.
Plus 14 for the encrypted device sync (a two-device round trip through a
fake backend) and the popup's merge of the phone's work list.
Plus 13 for Canvas Files (listing, skips, caps, non-fatal failures) with
an injected extractor; pdf.js itself is checked only by hand in headless
Chromium, not by `npm test`.
Plus 9 for the worker's collection run (throttle, back-offs, persistence
on a stop, follow-up calls). `node --test` takes
a quoted glob (`"test/*.test.js"`), not a directory, on node 22.

**Current on `degree-progress` and `design/selaron-entry` after the merge (2026-11-28): 4924 tests / 513 suites, all green, `swift test --no-parallel` on Olisa's Mac (39 s); the iOS simulator build succeeded and the degree page was looked at there.** 4888 + 34 (Penn Course Review) + 2 (the plan cards' work lines).

Before it, **Current on `design/selaron-entry` (2026-11-28, the conversation page): 4888 tests / 508 suites, all green, `swift test --no-parallel` alone on Olisa's Mac (39 s), and the unsigned iOS Debug build succeeded.** Before it, the pure-yellow revision was 4848 / 503 and the ball 4853 / 504; the conversation page added `DegreeConversationTests` and `DegreeConversationWiringTests` and re-pointed seven existing degree tests from the old sheet and road to where those things now live (listed in that commit). +17 tests and +2 suites over `degree-progress`'s 4831 / 501: `StairMomentPlanTests` and `StairFootWiringTests` (the revision rewrote the frame and tile tests for the new model and added four). One run during the revision had a single unidentified failure that did not recur in two full reruns.

**Current on `degree-progress` (2026-11-28, Penn Course Review): 4865 tests /
505 suites, all green, `swift test --no-parallel` on the GitHub macOS runner,
with the unsigned iOS `xcodebuild`, Deno (1181) and the extension suite green
in the same run (manual run 46186934739); the migration and its SQL test pass
in Postgres 16 (`sql-check.sh`, Docker in the cloud container).** +34 tests
and +4 suites over 4831 / 501: `CourseReviewTests` and
`CourseReviewsWiringTests`. Not deployed, not on a phone.

Before it, **Current on `degree-progress` (2026-11-27, the chat's moves): 4831 tests /
501 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 99 s, with the unsigned iOS `xcodebuild`, Deno and the extension suite
green in the same run (manual run 46047036103 at `003b9c7`).** +2 over the
road: the eight-course move and `skippedNote` in `DegreeAdvisorTests`.

Before it, **on `degree-progress` (2026-11-27, the road): 4829 tests / 501
suites, all green, `swift test --no-parallel` on the GitHub macOS runner in
88 s, with the unsigned iOS `xcodebuild`, Deno and the extension suite green
in the same run (manual run 46029056640 at `4e65269`), compiled at the first
attempt.** +35 tests and +2 suites over 4794 / 499: `DegreeRoadTests` and
`DegreeRoadStateTests`, plus new source pins in `DegreeCopyTests`; the pins
that named the tabs, the chips and the options row were moved to the road on
purpose (`DegreeWiringTests`, `DegreeStructureTests`, `DegreeSignInAskTests`).
Not on a phone at the time of writing.

Before it, **on `degree-progress` (2026-11-27, the coverage rings): 4794 tests /
499 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 108 s, with the unsigned iOS `xcodebuild`, Deno (1170 passed) and the
extension suite green in the same run (manual run 45935008928 at `32ac695`),
compiled at the first attempt.** +19 tests and +1 suite over 4775 / 498:
`DegreePlanCoverageTests` (21) with one source pin in `DegreeCopyTests`
rewritten on purpose (the progress view makes projections through
`state.degreeProjection(`). Not on a phone at the time of writing.

Before it, the same night, **on `degree-progress` (2026-11-27, the advisor questions): 4775 tests
/ 498 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 96 s, with the unsigned iOS `xcodebuild` and the extension suite green in
the same run (manual run 45932392813 at `5b3bd0b`), compiled at the first
attempt. Deno for the planner commit after it: 1159 passed, 0 failed, in the
cloud container at `b31ec3f` (1140 before; `deno check --no-lock` clean on
`degree-advisor/index.ts` and the dry run).** The day's steps, each a manual
run with the iOS build green: `d68d1c1` (the sign-in page) 4737 / 492 with
one red, the source pin `defer { attemptRunning = false }`, re-pinned to the
two-line defer in `5241fa5` (run 45930299186, green); `0826943` (slot ids
with a real degree id) 4739 / 492 (run 45931329545); `e751b85` (the what-if
stand-in) 4749 / 493 (run 45931834155); `5b3bd0b` +26 tests and +5 suites
(`DegreeAdvisorQuestionsTests`). Nothing from the day is on a phone at the
time of writing.

Before it, **on `degree-progress` (2026-11-26, the degree sign-in rule): 4732
tests / 491 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 127 s, with the unsigned iOS `xcodebuild`, Deno (1140) and the
extension suite green in the same run (manual run 45909720824 at `8f0b774`).**
+15 tests and +5 suites over the merge's 4717 / 486: `DegreeSignInAskTests`
(the fill-rule truth table, the failure lines, the kept what-if lookup, the
ceiling, source pins) and one status test in `DegreeWiringTests`. Two pins
were rewritten on purpose: `agreesWithRenewer` (the portal's automatic rule is
now the renewer's rule AND Duo trust, and never without trust) and the
`joinsAndReloads` text pin. `32bfbdd`, the commit before the review fixes, was
4729 / 490 green (run 45909231599). Not on a phone at the time of writing.

Before it, **on `degree-progress` (2026-11-26, after the merge of `v13`): 4717
tests / 486 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 108 s, with the unsigned iOS `xcodebuild`, Deno (1140 passed, 0
failed) and the extension suite green in the same run (manual run 45907745896
at `78b5e7b`), compiled at the first attempt.** `v13` alone was 4536 / 479 and
this branch 4075 / 387 before the merge; the sum over their common base is
not a simple one (both sides carried `CourseKnowledgeHeldSyncTests` and
`CanvasOwnSectionsTests`), so the runner's count is the baseline. Not on a
phone at the time of writing.

Before the merge, **on `degree-progress` (2026-11-26, the plan drawn where the planner
put it): 4075 tests / 387 suites, all green, `swift test --no-parallel` on the
GitHub macOS runner in 117 s, with the unsigned iOS `xcodebuild`, Deno (908
passed, 0 failed) and the extension suite green in the same run (manual run
45906270469 at `299c116`), compiled at the first attempt.** +15 tests and +1
suite over 4060 / 386: `DegreePlanSummaryTests` (slot ids, the projection
with them, the with-plan share, the summary line and its drop on a hand edit,
the over-limit rule, the scenario row, label stripping). No existing test was
changed. Deno +6 over 902: `degree_registered_load.test.ts`. Not on a phone; the
server half went live as `degree-advisor` version 11 the same evening.

Before it, **on `degree-progress` (2026-11-16, the held course-material sync
and the student's own section): 4060 tests / 386 suites, all green, `swift
test --no-parallel` alone on Olisa's Mac (34 s of tests), and the unsigned
generic iOS `xcodebuild` succeeded.** Marco's `c5f8d2a` from `v10` (the sync
held on `AppState`, +`CourseKnowledgeHeldSyncTests`) and the own-section read
(`CanvasOwnSectionsTests`, `CanvasOwnSectionsSummaryTests`), on `211739d`.

Before it, **on `degree-progress` (2026-11-14, the advisor's what-if round
trip): 4005 tests / 382 suites, all green, `swift test --no-parallel` on the
GitHub macOS runner in 153 s, with the unsigned iOS `xcodebuild`, the
extension suite and Deno (732 passed, 0 failed) green in the same run
(manual run 43622220156 at `f86c778`), compiled at the first attempt.** +6
over 3999: the programs list, the lenient `whatIf` / `model` decode, the
audit swap and a source pin. Deno +4 over 728. The `CoreData: error` lines in
that log are an older grade-history test opening a bad path on purpose.

Before it, on `degree-progress` (2026-11-14, plan with AI): 3999 tests / 382
suites, all green, `swift test --no-parallel` on the GitHub macOS runner in
116 s, with the unsigned iOS `xcodebuild`, the extension suite and Deno (728
passed, 0 failed) green in the same run (manual run 43620558994 at
`a8956fc`), compiled at the first attempt.** +41 tests and +1 suite over
3958 / 381: the suite "Degree advisor" (37, the document, the request, the
lenient response, `apply`, the summary and the grouping) and the advisor
tests in `DegreeCopyTests` and `DegreeAppStateTests`. Deno +15 over 713:
`degree_advisor.test.ts`. Not deployed, not on a phone.

Before it, on `degree-progress` (2026-11-14 UTC, the what-if search): 3958
tests / 381 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 118 s, with the unsigned iOS `xcodebuild`, Deno and the extension
suite green (manual run 43532721971 at `58e9391`), compiled at the first
attempt.** +33 tests and +1 suite over 3925 / 380: the suite "Degree program
search" (31) and two fixture tests in `DegreeAppStateTests`
(`fixtureProgramEntries`, `fixtureEntryRuns`). One pin rewritten on purpose:
`sheetIsASearchableList` expects the new placeholder and the search wiring
where it expected "search programs". The sample catalogue gained four Wharton
rows so the demo has concentrations. Not on a phone.

Before it, on `degree-progress` (2026-11-13, guided planning): 3925 tests /
380 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 120 s, with the unsigned iOS `xcodebuild`, Deno and the extension suite
green (manual run 43347520726 at `c7f9ee9`), compiled at the first attempt.**
+15 tests and +1 suite over 3910 / 379: the suite "Degree contribution" (11)
and four in `DegreeCopyTests` (the gain badge, the gain line, the sheet's
search, a source pin). Three pins in `DegreeCopyTests` were rewritten on
purpose with the feature: the plan phrases now expect "counts toward your
degree" where they expected "still open on your audit", and the combined-view
test expects `DegreeContribution.planned(` and `.suggestions(` where it
expected `DegreeOverall.fits(` and `.openGroups(`. **The signed Debug build of
`18fa24b` (this tree plus notes) was built, installed and launched on Olisa's
iPhone 17 on 2026-11-13** (`scripts/build-to-phone.sh`, his terminal), the
first build on a phone to carry planned progress, the removal of "counts in
both" and guided planning. What it shows is not reported yet.

Before it, on `degree-progress` (2026-11-12, planned progress): 3910 tests /
379 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 96 s, with the unsigned iOS `xcodebuild`, Deno and the extension suite
green (manual run 43332101067 at `7f9fc23`), compiled at the first attempt.**
+19 tests and +1 suite over 3891 / 378: the suite "Degree projection" (14),
four in `DegreeCopyTests` (the with-plan line, the two count texts, a source
pin) and `fixtureProjection` in `DegreeWiringTests`. Two pins in
`DegreeCopyTests` were rewritten on purpose: the legend pin from
`DegreeLegend()` to `DegreeLegend(` (the call now carries `showsPlanned:`),
and the combined-view pin from "calls `sharedCourses`" to "does not contain
the words counts in both", with the row. The signed Debug build of `fd22de6`
(this tree plus notes) was built on Olisa's Mac that evening through the
script's any-iPhone fallback, its first real run; the install failed because
the phone was not connected, so it did not reach the phone then.

Before it, on `degree-progress` the same day (the dual-degree view): 3891
tests / 378 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 94 s, with the unsigned iOS `xcodebuild`, Deno and the extension
suite green (manual run 43325563074 at `6f6f0c3`, second attempt of the test
job).** +11 tests and +1 suite over 3880 / 377: the suite "Degree overall"
(6), three in `DegreeAppStateTests`, two in `DegreeCopyTests`;
`fixtureSelectDegree` was rewritten for a sample that now has an audit per
degree. It took three runs, and the trail is worth keeping: at `d08eb03` the
test target did not compile (`DegreeCopyTests` named a Kit type and imported
only the UI module; the sources had compiled); at `8758b4e` everything
compiled, the iOS build succeeded and 3891 ran with four issues, one real
(`fixtureSelectDegree` asserted that the sample audit's goals equal the
sample record entry's, never true of the fixture) and three wall-clock
budgets (`FuzzTests` twice, `HotPathBudgetTests` once) on a runner that took
283 s for the suite; at `6f6f0c3` the first attempt's test job was cancelled
before any step ran, with no log, and the re-run of that job was green. No
push run was created for `4db77a8` or the commits after it although the
branch is in the workflow's list; the manual runs are the record.

Before it, on `degree-progress` (2026-11-12, the flag back on): **3880 tests /
377 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 102 s (push run 43296480808 at `8198d56`), and the unsigned iOS
`xcodebuild`, Deno and the extension suite green in the manual run
43296520167 at the same commit.** The same count as `v12` below with the
skips swapped: the five fixture tests run here and `killSwitchOff` is the
one skipped. **The signed Debug build of `8198d56` was built, installed and
launched on Olisa's iPhone 17 the same day** (`scripts/build-to-phone.sh`,
his terminal), the first build on a phone to carry the degree shelf and
weekly read, the full view and the what-if options row. What it shows is
not reported yet.

**The line this branch was merged with on 2026-11-26 (`v13`'s own baseline, kept as written):**

**Current on `v12` (2026-11-22, the per-school install count): 3915 tests /
385 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 89 s, with the unsigned iOS `xcodebuild`, Deno and the extension suite
green in the same run (manual run 44978237573 at `5ad2470`; the commits
after it change only `smooth-ambassadors/`, `docs/` and notes).** +15 tests
and +3 suites over 3900 / 382: `InstallCountTests.swift` (the rule's truth
table, host shapes, the exact body, outcomes; the reporter against a
`URLProtocol` stub; a scan that `BackgroundRefresh.swift` never names it)
and two in `AmbassadorTests.swift` (`installNumbers`, `downloadsRow`). It
compiled at the first attempt. The ambassador Worker's own suite (separate,
never added to these counts): 85 pass with `npm test`, 68 of 68 with the
built single-file artifact beside the original site, the rehearsal on the
real scan backup 22 checks with none failing; 412 posts from 412 IPv6
addresses in four /64s left four buckets, and the founder page has no
sideways overflow at 390 points. A security review found no blocker and
two things that were fixed before the zip (Traps, "a cap per key").


**Current on `agent/connection-v11` (2026-11-08, evening): 3714 tests / 358
suites, all green, `swift test --no-parallel` alone on Marco's Mac (85 s), +40
/ +6 over `v10`'s 3674 / 352 (`CanvasSubmitSpikeTests` 9; the Phase 2 agent
connection: `AgentLinkRequestTests`, `AgentSnapshotBuilderTests`,
`AgentConnectionClientTests`, `AgentConnectionCopyTests`,
`AgentConnectionWiringTests`, `AgentSnapshotPassTests`); the iOS Debug build
(`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`) succeeds. Deno 824 passed
(was 713: the agent connection's store, auth, mcp, tools, snapshot and
connector-front tests), `deno task check` clean, `node --test
backend/scripts/*.test.mjs` 30, `backend/scripts/sql-check.sh` green with the
agent migration applied twice. Nothing from this branch is on a phone or
deployed.**

Before it: **on `v10` (2026-11-07, evening, every post listed, the 3-day grace):
**Current on `v11` (2026-11-10): 3687 tests / 352 suites, `swift test
--no-parallel` on Marco's Mac.** +13 / +1 over `v10`'s 3674 / 351: two
`CompletionSwipeTests` for the drag-direction rule and the new
`SweeperOverridesTests` (11). In that run two things failed and both are
accounted for. `DashboardSmallFixesTests` pinned the 48pt header
squircle; it now pins 42pt drawn with a 44pt hit area, on purpose. The
`AnnouncementFuzzTests` 5-second cap was missed while an `xcodebuild` ran
alongside; alone it passed 2/2. The signed iOS Debug device build of the
same tree succeeded.

**Current on `v12` (2026-11-12, degree progress switched off): 3880 tests /

**Current on `v12` (2026-11-19, a post's reply and pull to refresh on the
ambassador page): 3900 tests / 382 suites, all green, `swift test
--no-parallel` on the GitHub macOS runner in 96 s, with the unsigned iOS
`xcodebuild`, Deno and the extension suite green in the same run (manual
run 44429983182 at `5079c65`; the commit after it changes only notes).** +4
over 3896, all in `AmbassadorTests.swift`: `replies` and `replyRoundTrip`
in the plan suite, `replyShown` and `pullToRefresh` in the wiring suite
(3899 at `471158b`, run 44428456247, before the last). Both compiled at the
first attempt. The ambassador Worker's own suite (separate,
never added to these counts) after the bank was cut to two posts: 70 pass
with `npm test`, 54 of 54 with the built single-file artifact beside the
original site, the rehearsal on the real scan backup 22 checks with none
failing, and both copy buttons driven in Chromium.

Before it: **on `v12` (2026-11-18, the ambassador playbook and uploads): 3896
tests / 382 suites, all green, `swift test --no-parallel` on the GitHub
macOS runner in 111 s, with the unsigned iOS `xcodebuild`, Deno and the
extension suite green in the same run (manual run 44416363502 at
`9299202`; the commits after it change only `smooth-ambassadors/` and
notes).** +16 tests and +5 suites over 3880 / 377, all in
`AmbassadorTests.swift`: the three new plan keys decoding (and a malformed
one not costing the plan), `FeedRecordingFrames.sampleTimes` and the batch
id, the two request bodies, the model's feed and result paths against the
fake, and the page-order scan. It took two runs: the first failed on
`AmbassadorPlan.swift` alone, where an edit had pasted the new types between
two of `Poster`'s properties. No test cuts stills from a real video; that
needs a phone. The ambassador Worker's own suite (separate, never added to
these counts): 68 pass with `npm test`, and 54 of 54 with the built
single-file artifact beside the original site (`test/sites.test.mjs`), plus
the rehearsal on the real scan backup, 22 checks, none failing.

Before it: **on `v12` (2026-11-12, degree progress switched off): 3880 tests /
377 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 116 s, with the unsigned iOS `xcodebuild`, Deno and the extension suite
green in the same run (manual run 43287443467 at `1ed52b2`; the commits
after it on `v12` change only notes).** +1 over 3879: `killSwitchOff` in
`DegreeAppStateTests`, which runs only while the flag is false. Five tests in
that suite are counted and **skipped** while it is false (`fixtureMode`,
`fixtureWhatIfRuns`, `fixtureOptionRuns`, `fixtureSelectDegree`,
`fixtureHistory`), because the sample audit they inspect is never loaded;
nothing was deleted, and setting the flag back to `true` runs them again and
skips the one. This is the tree handed to Marco that day.

Before it, **after the degree changes below, the same day (the ambassador page's job-first layout): the
ambassador commits ran on their own branch before the merge: 3864 tests /
376 suites, all green, with the unsigned iOS build green, at `f7d5655`
(manual run 43234340350, 112 s), which is `fb5d085` plus one new test,
`AmbassadorWiringTests.jobFirst`. That tree did not hold `d8dbaf3` or
`906f9c6`. The two were then merged with no conflict and no shared file, so
the merged `v12` was predicted at 3879 / 377, and the push run for the
merge read exactly that: 3879 tests / 377 suites, all green, 118 s (run
43238067728 at `049710f`; Deno and the extension suite green; a push run
skips the iOS build, so the merged tree's iOS slice rests on the two
halves' own green builds).**

Before it: **on `v12` (2026-11-12, the degree screen's three changes): 3878
tests / 377 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 120 s (the `tests` workflow, push run 43234287131 at `906f9c6`;
Deno and the extension suite green in the same run).** Three pushes that
each compiled at the first attempt: `fb5d085` (each degree's audit kept on a
shelf, a weekly read; +6 tests in `DegreeAuditStoreTests` and
`DegreeWiringTests`, the staleness test re-pinned from 12 hours to 7 days),
`d8dbaf3` (the full view of the semester table; +3 in `DegreeTimelineTests`
and `DegreeCopyTests`; 3866 / 376 at that commit, run 43233237849) and
`906f9c6` (the what-if options row; +12 tests and the suite "Degree
options"; the two cap tests in `DegreeAuditStoreTests` re-pinned from five
kept what-ifs to eight, and `fixtureWhatIfRuns` from `<= 5` to `<= 8`). The
rest of the growth since 3840 / 373 is the ambassador posters work another
session merged in between. `swift test` compiles the macOS slice only, so
the full view's `fullScreenCover` (behind `#if os(iOS)`) was checked
separately: **the unsigned iOS `xcodebuild` of `906f9c6` succeeded** (the
manual run 43234403994, Build step green, all four jobs green). Unsigned and
not installed: nothing from these three is on a phone.

Before it: **on `v12` (2026-11-11, with ambassador mode merged in): 3840 tests
/ 373 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 90 s (the `tests` workflow, the push run 43098959640 at
`4bd5c04`; Deno and the extension suite green in the same run).** That is
`v12`'s 3814 / 367 at `20485d0` (below), plus the three tests of `76d34bd`,
plus the ambassador branch's 23 tests and 6 suites
(`AmbassadorTests.swift`): nothing lost. The merge itself first ran at
`3bf86d8`, before `76d34bd` existed: 3837 / 373 with the unsigned iOS
`xcodebuild` green (manual run 43093704027). **The iOS build of the tree
with `76d34bd` in it also succeeded** (manual run 43095095186 at
`a68a594`, Build step green; `4bd5c04` differs from it only in this
file). That run is shown as failed, and so is `v12`'s own for `76d34bd`:
in both, the Test and Build steps passed and only the log upload after
them failed ("Failed to CreateArtifact"), on a day GitHub's artifact
store and Mac queue were struggling. Read the steps, not the badge.
Nothing from the merge has been on a phone.

**After it, the same day: 3857 tests / 376 suites, all green, on the
runner at `e0388f7` (manual run 43102375957, the unsigned iOS build green
in the same run).** +16 tests and +3 suites over 3841 / 373 (the
school-prefix test, run 43101097847 at `00a5a6b`): poster-plan decoding,
`PosterIdeaImageTests`, the idea client against a `URLProtocol` stub, and
the model's idea paths. It took two runs: the first stopped on `if let
previewImage` shadowing the state its own "remove" button assigns to.

Before the merge: **on `v12` (2026-11-11, the semester table): 3814 tests / 367
suites, all green, `swift test --no-parallel` on the GitHub macOS runner in
106 s (the `tests` workflow, run 43093250932 at `20485d0`), compiled at the
first attempt. +23 tests / +1 suite over the run below: the suite "Degree
timeline" (13), six in `DegreePlanTests` (the five `moving` tests and
`addableHistory`), one in `DegreeAuditStoreTests`, three in
`DegreeAppStateTests`; `DegreePlanTests.credits` lost its
`registered(in:)` / `termCredits` assertions with those functions, which
read a term the audit never carries. **The commit after it, `76d34bd` (the
reader for which semester a course belongs to; three new tests in
`PathBridgeTests` and the forbidden-word test rewritten to allow one
script to name the term maps), passed the runner's Test step (run
43094033711, 20:10:56 to 20:18:07 UTC, exit 0 under `pipefail`), but its
count was not read: the log-upload step after it failed after ten minutes
and GitHub left the run "in progress", refusing both a cancel and a re-run.
The next push's run is the place to read the number.** Its page script was
also run in Node against rows of the captured shape with a marker secret in
every field that must not cross. Neither commit has been through
`xcodebuild` or onto a phone.

Before it: **on `v12` (2026-11-10, afternoon, after the first phone run): 3791
tests / 366 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 122 s (the `tests` workflow, run 42865218965 at `3a4822c`, second
attempt: the first sat in the queue for 15 minutes without a Mac and was
cancelled before any step ran, which is the runner pool and not the code);
Deno and the extension's suite green on the same run. +27 tests / +2 suites
over the run below, in four pushes that each compiled at the first attempt:
`00ceaf6` (the catalog pin, `DegreeGoals.chipTitles`, the colour key),
`255df7b` (a degree named by its code), `78c4a77` (the plan tab: 3790 / 366,
with the suites "Degree plan" and "Degree plan store" and the tab, fixture
and clearing tests in `DegreeAppStateTests`) and `3a4822c` (the history rule
for `cur`: the `end_term` pins in `PathBridgeTests` and
`AppState.degreeSelection`'s table). The `degrees` page script was also run
in Node against a record of the observed shape with synthetic codes. None
of the four has been through `xcodebuild` or onto a phone yet; the build on
Olisa's phone is still `d2f37a0`.**

Before it: **on `v12` (2026-11-10, the Path@Penn rewrite after its review): 3764
tests / 364 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 115 s (the `tests` workflow, run 42847761794 at `736c96b`); Deno
and the extension's suite green on the same run. **The iOS Debug build of
`155c840` (the same tree plus notes; `xcodebuild`, `generic/platform=iOS`,
`CODE_SIGNING_ALLOWED=NO`, widget and App Intents metadata included)
succeeded on Olisa's Mac at 11:36 local on 2026-11-10 with Xcode 27.2
(27B52, the iOS 27.2 SDK), the first build of this project on Xcode 27.**
`swift test` has not been run on that Mac, and nothing is on a phone.
+11 tests / +1 suite over the run below: `PathPortalBudgetRuleTests`
(the credential-fill truth table, its parity with the renewer's rule, the
retry-once rule, the status a what-if may restore), four source pins on
`PathPortal.swift` and the grade-text guard pin in `PathBridgeTests`. They
came from an independent read of the rewrite, which found nine things; the
commit message of `736c96b` lists them.**

Before it: **on `v12` (2026-11-10, the Path@Penn rewrite): 3753 tests / 363
suites, all green, `swift test --no-parallel` on the GitHub macOS runner in
92 s (the `tests` workflow, run 42846226886 at `0dba617`); Deno and the
extension's suite green on the same run. No Mac, no `xcodebuild`, no phone.
The steps that day: `6e42641` 3752 / 365 (`PathAuditDecoderTests`, +14);
`4e2a44f` 3778 / 367 (`PathWhatIfTests` and `PathBridgeTests`, +26 / +2);
`07eefee`, the rewire, compiled at the first attempt and ran 3753 / 363 with
one red (the snapshot round trip in `DegreeWiringTests`, stamped with
`Date()` where the store's ISO 8601 dates drop the fraction; the fixture now
uses a whole second, `0dba617`). **-25 tests / -4 suites against `4e2a44f`
on purpose:** the five test files of the deleted Degree Works code went with
it (`DegreeWorksAuditDecoderTests`, `DegreeWorksRequestsTests`,
`DegreeWorksTokensTests`, `DegreeGoalCatalogTests`,
`StudentSelfReaderTests`), and `DegreeWiringTests`, `DegreeCopyTests`,
`DegreeStructureTests` and `DegreeAuditStoreTests` were rewritten for the
new API. Not in the suite: the page scripts were also run in Node against a
fake Path@Penn page seeded with marker secrets, none of which appeared in
any script's output.**

Before it: **on `v12` (2026-11-10, earlier, the Path@Penn audit decoder): 3752
tests / 365 suites, all green, `swift test --no-parallel` on the GitHub macOS
runner in 109 s (run 42837454207 at `6e42641`). +14 tests / +1 suite:
`PathAuditDecoderTests`, the decoder for the audit shape Olisa captured from
his own Path@Penn session that day (`docs/DEGREE_PROGRESS_V12_BUILD_SPEC.md`
→ "Observed on 2026-11-10"). The old Degree Works reader and client are
still the ones wired in, and they target a host the student never reaches,
so the feature cannot work on a phone until they are replaced.**

Before it: **on `v12` (2026-11-10, the degree-progress feature): 3738 tests /
364 suites, all green, `swift test --no-parallel` on the GitHub macOS runner
in 103 s (the `tests` workflow, run 42826422108 at `d5d5a79`; no Mac, no
phone). Before it, run 42644725170 at `7f01843` (the first push, 3737 / 364)
was green and run 42653623893 at `e33a467` (the review's fixes) was
3738 / 364 with one red, `DegreeCopyTests` "no verdict words", because a doc
comment in `DegreeWhatIfSheet.swift` said "undergraduate" and the test
forbids "graduate" as a substring; the comment was reworded in `d5d5a79`,
nothing loosened. +64 tests / +13 suites over `v10`'s 3674 / 351: the seven Kit
suites under `Degree/` (decoder, tokens, requests, goal catalog, student
reader, what-if, store) and `DegreeWiringTests`, `DegreeCopyTests`,
`DegreeStructureTests` in the UI tests. Deno and the extension's suite green
on the same runs. The iOS `xcodebuild` is not covered by the runner, so the
widget and the iOS-only files of this tree are not yet compiled.**

The ambassador branch, before it was merged into `v12` (its own runs, kept for the trail): **`claude/new-session-b3ylkg` at `85d4234` (2026-11-10): 3697 tests / 357
suites, all green, `swift test --no-parallel` on the GitHub macOS runner in
106 s (the `tests` workflow, run 42827059990; Deno and the extension suite
green in the same run).** +23 tests and +6 suites over `v10`'s 3674 / 351,
all in `AmbassadorTests.swift` (ambassador mode); nothing lost, and
`VisualStructureTests` learned the new section marker. It took four runs:
the first failed on a non-Sendable `UNNotificationRequest` handed to a
nonisolated protocol method (the seam is `@MainActor` now, like
`PendingNotificationSink`), the next two on the test target (a
`UserDefaults` sent to a nonisolated closure; a `String` where `#expect`
wants a `Comment`). **The iOS slice compiled too, at `674b89b`
(2026-11-10, run 42842540993): the workflow's new manual job `ios-build`
(`xcodebuild`, generic iOS device, Debug, `CODE_SIGNING_ALLOWED=NO`, widget
included) ended BUILD SUCCEEDED.** Unsigned and never installed: nothing
is on a phone. **Re-run at `f914d9e` (2026-11-10, run 42848811958,
manual): all four jobs green** (Swift tests, Deno, the extension suite,
the unsigned iOS build), after two fixture strings in
`AmbassadorTests.swift` moved to the public `/r/{ref}` link shape. The
count was not read off that run; no test was added or removed.


**Current on `v10` (2026-11-16, Penn's real section names): 3711 tests /
358 suites, all green, `swift test --no-parallel` alone on Olisa's Mac (34 s
of tests).** +1 over 3710: `CanvasOwnSectionsTests.pennRealNames`. The first
full run had one red, `LedgerSchemaRehearsalTests` "the widget's door refuses
a store older than its schema…" (a store file's bytes compared before and
after); it passed three times alone and in the full rerun, and nothing here
touches the ledger, so it is a flake to watch, not a regression.

**Before it, on `v10` (2026-11-15, the own-section read, Olisa's Mac, macOS
27.0, Xcode 27.2): 3710 tests / 358 suites, all green, `swift test
--no-parallel` alone on the machine, 35.8 s of tests, 87 s wall; the iOS
Debug `xcodebuild` for `generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO`
succeeded.** +10 tests and +2 suites over 3700 / 356: `CanvasOwnSectionsTests`
(the decoder, the section-number rule, the paged read) and
`CanvasOwnSectionsSummaryTests` (the name's number wins; the read fills a
name with none). Not on a phone yet.

**Before it, on `v10` at `e40e58f` (2026-11-15, Olisa's Mac, Mac18,1, macOS
27.0, Xcode 27.2): 3700 tests / 356 suites, all green, `swift test
--no-parallel` alone on the machine (`pgrep` empty first), 35.5 s of tests,
92 s wall with the build.** The same count as the runner at `0aab3af`
(the commits since touch only docs). The iOS Debug `xcodebuild` for
`generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO` succeeded (373 compile
steps, the widget included), so the iOS-only files and the widget compile
too; the signed Debug device build of the same tree (3.4.1 (20)) succeeded
and was installed on Olisa's iPhone 17 (iOS 26.6.2) at 17:59 UTC. Nothing
needed fixing.

**Before it, on `v10` at `0aab3af` (2026-11-15): 3700 tests / 356 suites, all
green, `swift test --no-parallel` on the GitHub macOS runner (101 s, run
43740178602); Deno 716; extension green.** The first compile of the
2026-11-14 tree work: Marco's held course-material sync (`c5f8d2a`), the room
on `ClassMeeting` (`9fdf8b4`), dated excerpt labels (`ec12121`), per-intent
budgets, the weekly-schedule line and the due list (`0f093a6`). Two runner
rounds were red on the way: the indexed situating line let old posts back
into class-meeting blocks and broke the Ed/announcement and file/page
scoring parity, so it was removed (`429df16`, `0aab3af`; -2 tests that
pinned it), and a wrong "fix" of mine for `CourseSummary.section` was
reverted (`7883f94`). No iOS `xcodebuild`, no phone.

**Current on `v10` (2026-11-07, evening, every post listed, the 3-day grace):
3674 tests / 351 suites, all green, `swift test --no-parallel` on Marco's Mac
(85 s); the signed iOS Debug device build (3.4.1 (20)) is on his phone and
launched.** -26 over 3700 / 351 on purpose: 31 tests that pinned the 7-day
window, the keep-check and the staff-post hiding went with those rules
(`AnnouncementSheetRulesTests` 10, `AnnouncementRelevanceTests` 21), 5 added
(`AnnouncementSheetSplitTests` judgment cases, the badge history test); one
Ed-rows test re-pinned to list the staff post.

Before it: **on `v10` (2026-11-07, the megaphone's todo · prev split): 3700
tests / 351 suites, all green, `swift test --no-parallel` on Marco's Mac
(86 s); the signed iOS Debug device build succeeded and is installed on his
phone (launch refused while locked).** +2 over 3698 / 351 on purpose:
`AnnouncementSheetSectionsTests` (5) went with the sheet's cards and fact
rows; `AnnouncementSheetSplitTests` (7) pins the todo · prev rule.

Before it: **on `v10` (2026-11-06, night, the megaphone's dashboard controls):
3698 tests / 351 suites, all green, `swift test --no-parallel` on Marco's Mac
(87 s); the signed iOS Debug device build succeeded (built 14:55 EST; the
phone was unreachable for the install).** -2 / -1 over 3700 / 352 on
purpose: `AnnouncementSheetTapTests` (6) went with the class bubbles;
`FactApplicationTests` +3 (the shortened-title duplicate rule) and the
switch-label test +1.

Before it: **on `v10` (2026-11-06, evening, the megaphone's two sections): 3700
tests / 352 suites, all green, `swift test --no-parallel` on Marco's Mac
(89 s); the signed iOS Debug device build succeeded and is on his phone.**
-8 / -1 over 3708 / 353 on purpose: `AnnouncementSheetUndoTests` (3) went
with the sheet's undo and `AnnouncementSheetCompiledTests` (10) with
`announcementSheetCompiled`; `AnnouncementSheetSectionsTests` (5) pins the
to-do and brief ordering instead.

Before it: **on `v10` (2026-11-06, the merge for production): 3708 tests / 353
suites, all green, `swift test --no-parallel` on Marco's Mac (53 s), the only
run on the machine; iOS Debug simulator build (`iPhone 17 Pro`) succeeded
twice on the same tree; Deno 713 and `deno task check` clean.** +10 / +1
over 3698 / 352: `CanvasLockedCompletionTests` (7, the prev swipe-back fix
from `docs/TEST_REPORT_2026-11-06.md` finding 6) and three
`SyncSummaryFormatTests` (the `error kinds` breakdown). Stamped 3.4.1 (18).

Before it: **on `v10` (2026-11-06, dashboard design pass): 3698 tests / 352
suites, all green, `swift test --no-parallel` on Marco's Mac (55 s); iOS
Debug device build succeeded and is on Marco's phone.** +2 over 3696:
+1 `ExamCardStyleTests` (grey palette), +2 `NoSubmissionCaveatTests`
(`sourceText`), +3 `DueValueSecondaryLabelTests` ("in class"), and 4
removed on purpose with the "older hidden" line (`SignupBacklogCopyTests`,
which only pinned that line's words; its suite went with them, the new
label suite replaced the count).

**Before it, on `v10` (2026-11-06, later): 3696 tests / 352 suites, all green,
`swift test --no-parallel` on Marco's Mac (52 s), the only test run on the
machine; the iOS Debug simulator build (`iPhone 17 Pro`) succeeded on the
same tree; Deno 713 and `deno task check` clean.** +5 tests / +1 suite over
3691 / 351: `FactTitleTests` (the short collapsed title of a fact row),
`AssistantPresentationTests.canvasLinkEdges` and two `AnswerLinkPolicyTests`
(ask's Canvas links go through `CanvasAppLink`). Deno +2: the `new_task`
title strip. Earlier the same day: **3691 tests / 351 suites, all green, `swift test
--no-parallel` on Marco's Mac (66 s), the only test run on the machine; the iOS
Debug simulator build (`iPhone 17 Pro`) succeeded on the same tree; Deno 711
and `deno task check` clean.** +3 tests / +1 suite over 3688 / 350:
`AnnouncementSheetUndoTests` (the megaphone changed row's `undo`, bug hunt
item 5's second half) and three new rows in `ConnectFailureRecoveryTests`'
save-row truth table (item 17's gap). The first full run of the day was
3688 with one red, `AskKnowledgeWiringTests` "cites the syllabus it quoted":
not a regression but Apple's on-device model paraphrasing under the test
runner (see Traps, "Apple Intelligence rewrites the on-device answer under
`swift test`"); `OnDeviceLanguageModel.compose` now returns nil under the
test runner, and the rerun was 3688 green before the two fixes landed.

Before that: **on `v10` (2026-11-05, evening, uncommitted tree before the bug-hunt
fix commit): 3688 tests / 350 suites, all green, `swift test --no-parallel`
on Marco's Mac; the iOS Debug `xcodebuild` for `generic/platform=iOS` with
`CODE_SIGNING_ALLOWED=NO` succeeded; Deno 711 tests and `deno task check`
clean; Node `node --test backend/scripts/*.test.mjs` 29; the SQL check in
Docker (`backend/scripts/sql-check.sh`) applied all 16 migrations, both
facts migrations twice for idempotency, and passed RLS, the 11 claim checks
and the 6 new `finish_fact_extraction` checks.** +57 tests / +2 suites over
3631 / 348: the fix pass for `docs/V10_BUG_HUNT_2026-11-05.md` items 1-21,
23-25, 27, 28 and 32 (its Status table says what each became). Tests
rewritten because they pinned the old, wrong behaviour: `FactApplicationTests`
`rejectedDoesNotSupersede` → `rejectedIsAVerdictOnTheKey`;
`ManifestContractTests` `wholePipe` (cancel and reschedule of one target now
share a key, the newer reschedule wins); `CanvasStructuredSourcesTests`
`quizDiscussionIDs`, `completionAndUndated`, `prefixes` and
`StructuredSourcesWiringTests` `moduleRequirementBySource` (module
completions now carry a requirement type that means done; pages are keyed by
course); `AppliedFactsWiringTests` `requestCarriesCursor` (a request needs a
recorded course set); `SessionProbeGateTests` "the clock alone … show
nothing" (now with a saved credential, since without one three positive
landings deliberately show the sign-in row). New suites:
`OnDeviceCancelledItemsTests`, `SilentReloginReviewTests` (note: its display
name is "Silent re-login review fixes", so `--filter SilentRenewalCore`
misses it; filter on the type name). Nothing from this pass is on a phone.

Before it, **on `v10` at `e0ab790` (2026-11-05): 3631 tests / 348 suites, all
green, `swift test --no-parallel` on the GitHub macOS runner with Xcode 26.3
in 111.5 s (the `tests` workflow, run 42084961566), the first runner compile
of today's blind tree work: +35 tests and +3 suites over 3596 / 345 (the
tree reading applied facts, `28e8803`; the time-frame resolver and per-intent
freshness, `fae20bd`; a prediction of +37 was two high, the runner's count
stands). Every push to `v10` that day compiled green (`e720b82`, `f4f17e9`,
`28e8803`, `f398bd0`, `e0ab790`). Re-verified on Marco's Mac at `09bec0d`
later on 2026-11-05: 3631 / 348 green, `swift test --no-parallel`, 126.5 s
of tests (373 s wall with the build), and the iOS Debug `xcodebuild` for
`generic/platform=iOS` with `CODE_SIGNING_ALLOWED=NO` succeeded with no
errors, so the widget and the iOS-only files compile too. Nothing from
today's tree work is on a phone yet.**

Before it, **on `v10` (2026-11-04, evening): 3596 tests / 345 suites, all green,
`swift test --no-parallel` alone on Marco's Mac in 64 s, after the contract
and hostile-input tests below. Earlier that day: 3559 / 340,
`swift test --no-parallel` on Marco's Mac, with all of the 2026-11-04 work
(structured Canvas sources, the identity layer, the applied-fact store and
engine, the facts wire and the megaphone/card changes): +102 tests / +9
suites over the merge below. Deno 671 (was 628), `deno task check` clean.
Later on 2026-11-04 the SQL was executed for the first time, in a throwaway
postgres:16 container (OrbStack): the auth stub, all 15 migrations in order,
the facts migration a second time (idempotent), `rls.test.sql` and the new
`test/claim_fact_extraction.test.sql` (11 checks: the claim state machine,
three attempts, stale-running recovery, the three budgets, the revoke).
`backend/scripts/sql-check.sh` reproduces that run. Deno 686 after the
hostile-input tests and the deploy scripts' 12 Node tests
(`node --test backend/scripts/*.test.mjs`). No iOS build was part of this run;
see Known gaps for the device state.**
One thing to know about that figure: the first full run that day showed
three failures, all wall-clock thresholds in the fuzz suites, while a second
full run and a filtered run were sharing the Mac; the fuzz suites alone
passed in 68 s and none of the code they exercise had changed. Run the
suite alone before reading a fuzz timing failure as a regression.

Before it, **on `v10` (2026-11-03): the merge of `v9` (3442 / 329 at the
onboarding-polish merge, plus the sign-in work) and `origin/v8` `7e004c5`
(3414 / 329, the tree's recency and follow-up work): 3457 tests / 331
suites, all green, `swift test --no-parallel` on Marco's Mac, 115 s,
exactly the predicted sum (3442 + 15, 329 + 2). Deno 628, `deno task
check` green.**

Before it, on the two lines that merged:

**Current: 3442 tests / 329 suites, all green, on `v9` at the merge of `origin/onboarding-polish-2026-10` (2026-11-02, `swift test --no-parallel`, on Marco's Mac, 78 s).** The no-banner sign-in work (`e9a2c71`) took the count from 3420 to 3439 (the `bannerHasVerdict` table and the two retry tests pinned to the one-hour cooldown and the ten-minute timeout retry were deleted with those rules, replaced by status-line, keepalive, Duo and spacing tests), and the onboarding-polish merge added `DuoPasscodeAutofillTests` (+3 / +1 suite). The iOS Debug device build of the same tree succeeded and was installed on Marco's iPhone 17 Pro.

**Previous: 3420 tests / 328 suites on `v9`, all green, on `v9` (2026-11-01, `swift test --no-parallel`, on Marco's Mac, 120 s), the probe-before-expired sign-in fix (`docs/SIGNOUT_2026-11-01.md`), +21 tests over `v8`.** A first run with two implementer agents compiling beside it failed only the three timing assertions in "Fuzz: very long announcement text" (195 s for a 10 s budget); the quiet re-run passed them. One filtered run hung after printing its pass line (the known teardown hang); the re-run did not.

**Previous: 3399 tests / 327 suites on `v8` at `8b691b6` (2026-10-29, `swift test --no-parallel`, on Olisa's Mac, 61 s): two failures and the SEC-10 known issue.** The first run of `30c4132` did not compile: `GradescopeSessionKeepTests` wrote an offset as `15 * 60` in a tuple array, typed `Int` (fixed in `8b691b6`, `hour / 4`). The two failures were `OwnTaskRemovalTests`' stop-repeating tests counting all ten weekly occurrences where the dashboard's term cap (`AppState.withinTermCap`) keeps nine once ten weeks from late October passes the term's end; the tests now count what the cap keeps (`fbb0296`). SEC-10 is fixed in the extension (`decide()` drops anonymous threads after private, as `EdThreadFilter` does) and its `withKnownIssue` wrapper removed, so `EdFilterParityTests` now asserts parity outright. Both fixes are blind until the next Mac run. The iOS Debug device build of `30c4132` succeeded and was installed on Olisa's iPhone 17 at 13:57 local the same day.

**Previous: 3402 tests / 328 suites on `onboarding-polish-2026-10` (`origin/v8` `019e1a5` plus the 2026-10-30 onboarding polish; 2026-10-30, `swift test --no-parallel`, on Marco's Mac, 109 s), all green after two source-pinning tests were updated to the new intent (`ReconnectCoverTests` now expects the preview door on the school pane and not on the Canvas pane; `SweeperOnboardingTests` expects one line). +3 tests / +1 suite over 3399/327: `DuoPasscodeAutofillTests`. The first run of this tree had exactly those two tests red and nothing else; the practice-guide tests were rewritten with the `.finished` step's removal and stayed green.** The iOS Debug device build (3.4.0 (17)) of the same tree was installed on Marco's iPhone 17 Pro the same afternoon and launched onto the intro. Before that: **Current: 3399 tests / 327 suites on `v8` at `8b691b6` (2026-10-29, `swift test --no-parallel`, on Olisa's Mac, 61 s): two failures and the SEC-10 known issue.** The first run of `30c4132` did not compile: `GradescopeSessionKeepTests` wrote an offset as `15 * 60` in a tuple array, typed `Int` (fixed in `8b691b6`, `hour / 4`). The two failures were `OwnTaskRemovalTests`' stop-repeating tests counting all ten weekly occurrences where the dashboard's term cap (`AppState.withinTermCap`) keeps nine once ten weeks from late October passes the term's end; the tests now count what the cap keeps (`fbb0296`). SEC-10 is fixed in the extension (`decide()` drops anonymous threads after private, as `EdThreadFilter` does) and its `withKnownIssue` wrapper removed, so `EdFilterParityTests` now asserts parity outright. Both fixes are blind until the next Mac run. The iOS Debug device build of `30c4132` succeeded and was installed on Olisa's iPhone 17 at 13:57 local the same day.
**Deno on `degree-progress` (2026-11-26): 902 passed, 0 failed** (`/opt/node22/bin/deno test --no-check --allow-env --allow-net --allow-read=test/fixtures test/` in the cloud container; `deno check --no-lock` clean on `degree-advisor/index.ts` and `scripts/penn-catalog/dry-run.ts`). 842 at version 9's deploy, +24 `degree_pack.test.ts`, +7 for the five policy corrections, +20 `degree_pack_join.test.ts`, +9 for the review's fixes. Restore `backend/deno.lock` after a run.
Deno on `phase0/extract-facts-bench` (2026-11-03): 626 passed, 0 failed, `deno task check` green; +12 for `facts.test.ts`.


**Current: 3414 tests / 329 suites, all green, on `v8` at `b85ef70`
(2026-11-02, `swift test --no-parallel` alone on Marco's Mac, Xcode 26.6,
65.1 s, from a fresh `.build`; the same count the `tests` workflow reported
at `01a71db` on the macOS 26 runner, 100.8 s, run 41482109986, and at
`784da81` on the macOS 15 runner, run 41484871951; the commits between
change only docs).** The
first compile of the week's blind tree work: +15 tests and +2 suites over
3399/327, exactly as predicted (`AskMeetingExcerptTests`,
`ConversationHistoryTests`, two `RecencyIntentTests` cases, one request
test). The first pass at `8bbbc67` failed one test, the three-turn chain
in `FollowUpRetrievalTests`, which pinned that no earlier question is on
the wire; the history change reverses that on purpose and the pin was
rewritten (`01a71db`), nothing loosened. The runner is a fresh machine
each time, so the shared-defaults trap cannot bite there; the iOS
`xcodebuild` is still not covered, and nothing from this tree has been on
a phone. `.github/workflows/tests.yml` runs this plus Deno (470/0) and the
extension's suite on every push to `v8`.
Before it: **3399 tests / 327 suites on `v8` at `8b691b6` (2026-10-29, `swift test --no-parallel`, on Olisa's Mac, 61 s): two failures and the SEC-10 known issue.** The first run of `30c4132` did not compile: `GradescopeSessionKeepTests` wrote an offset as `15 * 60` in a tuple array, typed `Int` (fixed in `8b691b6`, `hour / 4`). The two failures were `OwnTaskRemovalTests`' stop-repeating tests counting all ten weekly occurrences where the dashboard's term cap (`AppState.withinTermCap`) keeps nine once ten weeks from late October passes the term's end; the tests now count what the cap keeps (`fbb0296`). SEC-10 is fixed in the extension (`decide()` drops anonymous threads after private, as `EdThreadFilter` does) and its `withKnownIssue` wrapper removed, so `EdFilterParityTests` now asserts parity outright. Both fixes are blind until the next Mac run. The iOS Debug device build of `30c4132` succeeded and was installed on Olisa's iPhone 17 at 13:57 local the same day.
**Current: 3373 tests / 322 suites on `release/3.3.1` (the three-way merge of `fix/duplicate-category-ids`, `origin/v8` and `claude/sharp-newton-qwv18v`, plus the notification-tap crash fix; 2026-10-27, `swift test --no-parallel`, on Marco's Mac), all green.** Deno: 614 tests, `deno task check` green. iOS Simulator and device Debug builds of the same tree succeeded; the device build (3.3.1 (17)) was installed on Marco's phone that evening, launched, refreshed once, and left no crash report. Before that: 3346 tests / 320 suites on `fix/duplicate-category-ids` (`v8` `e3a57b3` plus the A1 crash fix, Release A, and the hardening groups of 2026-10-27; 2026-10-27, `swift test --no-parallel`, on Marco's Mac, with no other worktree testing at the same time), all green.** Deno: 599 tests, `deno task check` green on Deno 2.9 (`cd backend && deno task test`). The one red test since `aeaf982`, `AskCitationLinkTests` "the encoded request is byte-identical…", was a golden re-typed by hand with `America/New_York` where `JSONEncoder` writes `America\/New_York`; the golden was fixed on 2026-10-27, not the encoder. The new tests since `e3a57b3` are `DuplicateCategoryIDTests` (17, the launch crash, `docs/LAUNCH_CRASH_2026-10-26.md`; run against the original source they die with the production trap), `ReconnectCoverTests` (two suites, the A2 cover, plus two existing tests adjusted), and `SessionCookieLiveSessionTests` (10) with three Keychain tests in `SessionCookieStoreTests` (the A3 gate).  Before that: 2907 / 262 on `v8` `e3a57b3` (2026-10-25, the audit's gate run, same one failure).

**Current: 2933 tests / 264 suites, all green, on `v8` at `17ce51f` (2026-10-27, `swift test --no-parallel`, on Olisa's Mac, 15.5 s), first run.** +43 tests and +4 suites over 2890/260: the tree-plan work of 2026-10-25 (`aeaf982`: local dates in the context document and excerpt block, kept excerpt structure, `WebsiteDiscoveryBatches`, the citation contract, the retrieval bench), compiled here for the first time. The Swift tree is unchanged through `6195eae` (later commits touch only the extension, the backend and docs). The iOS build of this tree (`xcodebuild`, which `swift test` does not cover) has not been run yet.
**Current: 2933 tests / 264 suites, all green, on `claude/sharp-newton-qwv18v` at `3c23d9d` (2026-10-27, `swift test --no-parallel`, on Olisa's Mac, 13.4 s), first run: the feedback card and Profile row of 3.3.0 (16), +19 tests and +2 suites (`FeedbackNoticeTests`), nothing lost. The iOS Debug build of the same tree (widget included) succeeded the same run.**
Before it: **2914 tests / 262 suites, all green, on `claude/sharp-newton-qwv18v` at `c6d404b` (2026-10-27, `swift test --no-parallel`, on Olisa's Mac, 15.3 s), second run.** The first run (`99d4006`, 17.7 s) failed one test, `AskCitationLinkTests` "the encoded request is byte-identical…", whose golden string `aeaf982` (2026-10-25, blind) re-typed with a bare `/` where `JSONEncoder` writes `\/`; `c6d404b` fixed the string. These runs are the first compile of the 2026-10-25 tree-plan work and of the update lock (`f89d908`, seven new `UpdateGateStoreTests`). The iOS Debug build of the same tree (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`, widget included) succeeded on Olisa's Mac the same day.
Before it: **2890 tests / 260 suites, all green, on `v8` at `04350cf` (2026-10-24, `swift test --no-parallel`, on Olisa's Mac, 12.8 s), first run.** It is the 3.2.0 release line (Marco's `fix/megaphone-every-class`, below) plus Marco's Smooth Sweeper settings (`codex/sweeper-settings`, PR #12) and the takeover fix (`8067691`), stamped 3.2.0 (15): the sweeper's changed `LoudAlertTests` and `BerserkAlarmTests` and the new parameterized takeover test, nothing lost. It is the first full run the sweeper code has had (Marco ran 109 targeted tests). The iOS Debug build of the same tree succeeded on the first try and was installed and launched on Olisa's iPhone 17 at 20:22 local on 2026-10-24, where the Sweeper section showed under reminders as designed (his screenshot). The footer removal (`311eeeb`) built for iOS and was installed at 20:28. A non-default alarm, a class switched off and the defaults ringing are not yet checked there.
Before it: **2885 tests / 260 suites, all green, on `fix/megaphone-every-class` (PR #13) with `origin/v8` `fb3ed94` merged in (2026-10-23 about 22:10, `swift test --no-parallel`, on Marco's Mac, 29.2 s); the iOS device build of the same tree succeeds.** That is `v8`'s 2736 (Olisa's Marco merge, pushed uncompiled, its one stale structure test fixed here) plus the 149 PR #13 adds: 2755 on the old base `a480eb1`, and `v8` grew by 130 since that base, 2755 + 130 = 2885, so nothing was lost in the merge. Deno: 468 with `--no-check` (Olisa's 428 plus 40).

Either tree compiles for iOS in Debug and Release (`xcodebuild
-destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`), which
is what builds the widget extension and `BackgroundRefresh.swift`; `swift
test` compiles neither, so a change in `LHFWidget/` or behind `#if
os(iOS)` needs that `xcodebuild` before it counts as compiled. `v8` before
either line's work was 1539/154 at `e2672eb` (2026-10-09). Hold the rule:
a change that lowers the count has lost work. Investigate rather than accept it, and when a
count drops on purpose (a feature removed with its tests), say which tests
and why in the commit.

Known problems, all pre-existing:
- **Full-run hang.** A parallel `swift test` sometimes stops forever with
  the main thread inside `SecItemCopyMatching` →
  `ItemImpl::checkIntegrity` (the legacy macOS file keychain). It is not a
  Keychain prompt; no SecurityAgent is running. Sampled 2026-09-23 through
  `CanvasAccessTokenStore.load()`; `fac110d` gated that read behind
  `FeatureFlags.canvasAccessTokenValue`, and it still recurred on
  2026-09-24 in the Keychain suites. `--no-parallel` has never hung. When
  it recurs, sample it from a second terminal before killing it:
  `sample $(pgrep -f LowHangingFruitKitPackageTests | head -1) 3 -file /tmp/sample.txt`.
- **`SessionCookieStoreTests` "a calendar-link-only install … cannot use
  Grade Watcher"** reads `canvasSessionExpired` as true. It passes alone
  and in `--no-parallel` runs, but fails most parallel full runs since the
  session-persistence commits (`fac110d`..`99609c0`, 2026-09-24); before
  them it was about one run in ten. A cross-suite race over process-wide
  state that hasn't been pinned down.
- **`CourseContentDashboardTests`** ("flipping a content decision never
  changes `canvasCourseIDsByCode`…") races another suite over shared
  `UserDefaults`, perhaps one run in four. See the shared-`UserDefaults`
  trap: the fix belongs in the polluting suite, not the assertion.

Two lessons from diagnosing the hang: `swift test 2>&1 | grep` fully
buffers the runner's stdout, so the last line printed is not where it
stopped (use `script -q /tmp/log swift test` for a pty); and `--filter`
matches Swift type names (`SessionCookieStoreTests`, or
`SessionCookieStoreTests.testName` with multiple `--filter` flags), never
the quoted display names.

History (newest first; each verified on a Mac). The notes say what moved
the count, so a later drop can be traced:
- 3631/348 `v10` at `e0ab790`, 2026-11-05, GitHub runner (Xcode 26.3, 111.5 s):
  the tree's applied-facts work list (`AppliedFactsWiringTests` +5,
  `AssistantContextDocumentTests` +3) and `AskTimeFrameRegressionTests` (3
  suites); one test in `AskRecencyExcerptTests` rewritten because "when is
  the midterm" is now a `policy` question (its syllabus boost is 1.5).
- 3596/345 `v10`, 2026-11-04 evening: `ManifestContractTests` (a manifest the
  server's own `factsResponse` built, decoded by the phone), hostile-input
  suites for the wire and the structured decoders, a 500-round engine fuzz,
  `FactsPurityScanTests`; the fixes they forced (a `flexString` trap on
  `1e300`, a nondeterministic tie in `FactApplication`, seq/cursor bounds,
  lossy `postedAt`, hex rate-limit headers) are in `v10` with them.
- 3559/340 `v10`, 2026-11-04: composed-day Phases 1-3 (+102 / +9 suites): six new test files
  (`WorkItemIdentityTests`, `CanvasStructuredSourcesTests`,
  `StructuredSourcesWiringTests`, `AppliedFactStoreTests`,
  `FactApplicationTests`, `AppliedFactsWiringTests`) and additions to
  `BackendWireTests`; one existing test was rewritten on purpose: the
  assignment-document test in `CourseKnowledgeTests` now asserts that pooled
  text carries no "Status: submitted" line (see Traps).
- 3457/331 `v10`, 2026-11-03: the merge of `v9` and `origin/v8`.
- 2736/246 `origin/v8` at `fb3ed94` (Olisa's `v8-merge-marco` fast-forwarded, pushed uncompiled, predicted 2736), compiled and run on Marco's Mac 2026-10-23 ~22:00, `swift test --no-parallel`, 28.1 s: **one failure**, `DeviceSyncWiringTests` "a pass is called from the foreground refresh and the launch task, never from the background wake". The test checks call order by text position inside `ContentView.refresh()`; `launch-refresh-rework` moved the grades fetch and the reload into `fetchSessionSources()` / `settleAfterFetch()`, so the positions reversed while the runtime order (fetch, device-sync pass, reload) is unchanged. Test fixed in PR #13's merge of this tip, not a code regression.
- 2755/251 `fix/megaphone-every-class`, 2026-10-23 late, `swift test
  --no-parallel` on Marco's Mac, 23.6 s, green: +3 in `NonClassCanvasSiteTests`
  ("TAP 2028" is never a class) and the compact two-row bubbles. iOS build
  succeeds.
- 2752/250 `fix/megaphone-every-class`, 2026-10-23 evening, `swift test
  --no-parallel` on Marco's Mac, 23.4 s, green, after the class bubbles
  (`AnnouncementSheetBubblesTests`, +20) and `fix/relevance-backfill`
  merged in (`RelevanceBackfillTests`, +13); the two-row bubble layout
  came after it (layout only; the 55 sheet tests re-ran green and the iOS
  build succeeds).
- 2719/246 `fix/megaphone-every-class` (not yet on `v8`), 2026-10-23,
  `swift test --no-parallel` on Marco's Mac, 21.3 s, green, with
  `fix/ed-posts-durable` merged in; the iOS build of the same tree
  succeeds. +113 tests and +9 suites over `v8`'s 2606/237: the every-class
  list and the finished-twin rule (`AnnouncementFindTwinTests` and new
  `AnnouncementSheetTests` cases), the camelCase/"worksheets" matcher
  cases, the keep-check (`AnnouncementRelevanceTests`,
  `AnnouncementRelevanceSyncTests`), staff posts and their daily cap
  (`EdStaffReadBudgetTests` and pass tests), and the Ed fix's 13
  (`CourseKnowledgeCollectorEdTests`, `EdRestoreDropPlanTests`, three
  `CourseKnowledgeBaseTests`). Changed on purpose: two
  `AnnouncementEdRowsTests` cases now expect a staff post as a marked
  candidate row the sheet does not list, and the relevance wire test reads
  a date-only `until` as the end of that day. Deno: 459 with `--no-check`
  (see the backend commit `36e3aee` for why `deno task test` stops at
  type-checking on Deno 2.9.8).
- 2397/214 `v8`, 2026-10-20, verified on Olisa's Mac (2393/213
  at the merge commit, then +4 tests and the parent suite
  `AnnouncementExtractionSuites` from the review: `movedExamIsNotTheSyllabusTwin`
  and `threeFailuresGiveUp` and `backoffAfterAnAllFailedRun` in
  `EdAnnouncementTaskMergeTests`, `canvasPostRestatingAnEdFindAddsNoRow` in
  `AnnouncementWatcherSyncTests`; the harnesses of
  `EdAnnouncementTaskTests` and `EdAnnouncementTaskMergeTests` now also back
  up and clear the retry counters and the back-off, which the Ed pass writes
  with a fixed test clock): the
  merge of `v8` (Olisa) and `v8-loud-alert-actions` (Marco). Arithmetic:
  1975/189 (common base) + 357/20 (Marco) + 58/3 (Olisa) = 2390/212, then
  the merge's own changes. **Deleted on purpose (6, none of Marco's):** in
  `AnnouncementWatcherEdTests` (now `AnnouncementWatcherSyncTests`),
  because they fed Ed posts through `syncAnnouncements` or pinned the
  `announcement-ed:` find id of the Canvas loop's brief Ed reading, which
  the merge removed in favour of Marco's own Ed pass: `edPostBecomesFind`,
  `staffAndPinnedPostsAreRead`, `nothingElseIsRead`,
  `canvasAndEdTwinsMakeOneFind`, `edTwinOfAnEarlierFindIsDropped`; and in
  `AnnouncementLogTests`, `edAdapterSelection`, whose subject
  (`edAnnouncementsForExtraction`) was removed. The Ed pass's own
  selection is `EdAnnouncementTaskTests`'. **Added (9):**
  `edPostsAreNotReadHere` in the renamed suite, and the new suite
  `EdAnnouncementTaskMergeTests` (8: the posting day as the date and the
  window, the twin drop against the ledger and within a run, the quota
  stop, an ordinary failure still waiting, the summary lines, preview).
  **Rewritten, same names or renamed, none loosened:** the other 13 tests
  of the renamed suite now use Canvas announcements as fixtures (the
  summaries, the retry cap, the quota stop, the back-off);
  `AnnouncementLogTests` `edFindJoin` (Marco's `ed-` id and
  `recordID(fromFindSourceID:)`), `edAdapterUsesPostingDay` (now
  `edPostDateUsesPostingDay`, asserts `edPostDate`),
  `edFindCollapsesOntoCanvasAssignment`; `DashboardFilterTests`
  `expiredAnnouncementFindBoundaries` (asks `isHiddenAnnouncementTask`, and
  pins `isExpired` as the `.event` rule alone) and `pastDueFindVanishes`
  (its megaphone "find" fixtures now use informational wording, since
  Marco made every task a card); one call in Marco's
  `AnnouncementTasksOnDashboardTests` renamed `isExpiredEvent` →
  `isExpired`. Where the two sides could disagree, the tests worth reading
  first: `AnnouncementFindExpiryTests` (Olisa's vanish rule, whole) against
  `AnnouncementTaskRulesTests` (Marco's rule). Compiled: no.
- (`v8`'s own history, newest first)
- 2033/192 `v8`, 2026-10-19 (evening): the work-identity dedup tier
  (`AssignmentDeduplicatorTests`, 13) and the extraction retry cap
  (`AnnouncementWatcherEdTests`, 5; the suite is `AnnouncementWatcherSyncTests` since the merge).
- 2015/192 `v8`, 2026-10-19 (later): announcement and Ed tasks vanish at
  their due time (`AnnouncementFindExpiryTests`; its first run had one
  failure from fixture titles the twin check merged, fixed in `6291b2f`).
- 2008/191 `v8`, 2026-10-19 (afternoon): Ed posts through the
  Announcement Watcher (`AnnouncementWatcherEdTests`,
  `AnnouncementLogTests`), the sync summaries and the first-error line
  (`SyncSummaryFormatTests`).
- 1986/189 `v8`, 2026-10-19: the launch-prep merge plus the Ed
  posting-date fix (`EdDocumentHeaderTests`, `AnnouncementEdRowsTests`,
  `EdIngestionTests`, `EdClientTests`).
- (`v8-loud-alert-actions`'s own history, newest first)
- 2332/209 `v8-loud-alert-actions`, 2026-10-19: plus 4 tests for the
  alarm's custom sound (the pure choice, the file, the app target's
  Resources phase read from `project.pbxproj` as a property list, and
  the glue asking `Bundle.main`).
- 2328/209 `v8-loud-alert-actions`, 2026-10-19, `swift test --no-parallel`
  alone on the machine: 2269/207 plus 59 tests and 2 suites for the
  AlarmKit alarm (`BerserkAlarmTests`, `BerserkAlarmDeliveryTests`: the
  plan's parity with `loudAlerts`, stop never "turned in", the delivery
  and settlement tables, "every loud item ends with exactly one of alarm
  or buzzes", ringing-alarm rules, the reschedule serializer). Each review
  fix was reverted in turn and its tests seen failing. The iOS Debug build
  extracts App Intents metadata for both alarm intents; the macOS build
  (`CODE_SIGNING_ALLOWED=NO`) succeeds too.
- 2269/207 `v8-loud-alert-actions`, 2026-10-19, `swift test --no-parallel`
  as the only run on the machine: 2230/206 plus 39 tests, nothing removed.
  One new suite (`LoudAlertActionTests`: categories, labels, parsing,
  the bound-before-drain inbox, staleness, silencing at the tap, and
  source scans of `LHFApp.init` and the scheduler's delegate) and new
  request tests in `LoudAlertTests`. Each review fix was reverted in turn
  and its own test was seen failing.
- (`fix/submission-status`'s own history)
- 2265/208 `fix/submission-status`, 2026-10-18, `swift test --no-parallel`
  as the only run on the machine: 2230/206 plus 35 tests, nothing removed.
  Two new suites (`GradescopeTitleStatusTests`,
  `SectionOverrideCompletionTests`), six tests in
  `AssignmentDeduplicatorTests` and the detail-page tests in
  `GradescopeTests`. The title and id-veto tests were checked by
  neutering each fix and watching them fail; the table-layout and
  override pins pass on the old code too, and their comments say so. A
  third suite, `LaunchRefreshStructureTests`, left with the cold-launch
  fix for `parked/launch-submission-refresh` (2233/207 there);
  `parked/gradescope-unverified-submission` is 2240/206. Measured on
  Marco's Mac in 6.0 s, its base `v8-announcements` re-verified at
  2230/206 the same day; the iOS Debug compile
  (`-destination 'generic/platform=iOS'`) ended in BUILD SUCCEEDED.
- (`v8-server-exam-dates`'s own history)
- 2270/208 `v8-server-exam-dates`, 2026-10-18, `swift test --no-parallel` on
  Marco's Mac, 20.8 s, no other test run active when it started
  (`pgrep -f LowHangingFruitKitPackageTests` was empty): +40 tests and +2
  suites over the 2230/206 of `v8-announcements` it is built on. The
  server exam dates: 7 wire and persistence tests in
  `CourseGradingProfileTests`, the weekday-confirmation tests in
  `SyllabusExamExtractorTests`, and the two new suites
  `SyllabusExamServerRowsTests` and `SyllabusExamServerPassTests`. Nothing
  removed. The same tree compiled for iOS (Debug, generic device and the
  connected phone; Release `CODE_SIGNING_ALLOWED=NO`). The Deno tests were
  written there and not run under Deno (no Deno on that Mac; only under
  Node 24 with a `Deno.test` shim); they first ran under Deno on
  2026-10-23 on `v8-merge-marco`, see the Deno line below.
- 2230/206 `v8-announcements`, 2026-10-18, `swift test --no-parallel` as the
  only run on the machine: the next two entries applied together.
  2190/202 plus 17 (the rules) plus 19 (the sheet) plus 4 new in
  `AnnouncementSheetTests.swift` for the two together: the found list
  follows `isHiddenAnnouncementTask` (an undated task a week past its post and
  a same-day be-there reminder are off it, a syllabus exam is never aged,
  and it equals the not-hidden rows one for one), and through an `AppState`
  the aged-out task and the reminder leave both the list and the badge while
  `announcementPageItems` still holds them. Nothing removed; nothing
  rewritten in the merge. The sheet's own `megaphone` test in
  `SyllabusExamDashboardTests` and the rules' tests merged without conflict.
  Each of the new rules was checked by breaking it (dropping the post dates
  from the call) and watching four named tests fail. One fixture lesson, as
  twice before: the first version of the one-for-one test used titles
  "Task 3 to hand in" and "Task 4 to hand in" with dates hours apart, which
  `resolvingAnnouncementDuplicates` correctly collapses into one card.
- 2209/205 `v8-announcements`, 2026-10-18, the sheet redesign alone (before
  the rules patch below was applied), `swift test --no-parallel` as
  the only run on the machine: 2190/202 plus 19 tests in three new suites
  (`AnnouncementSheetRulesTests`, `AnnouncementSheetBadgeTests`,
  `AnnouncementSheetStructureTests`, in `AnnouncementSheetTests.swift`)
  and one in `SyllabusExamDashboardTests`; nothing removed. Two existing
  tests were rewritten because they pinned the old sheet: `megaphone` in
  `SyllabusExamDashboardTests` ("leaves the syllabus's out" is now "holds
  the announced exam and the syllabus's, soonest first, and each leaves
  once its date has passed"), and `VisualStructureTests` "announcement and
  calendar quick actions have distinct accents" (the megaphone circle is
  marigold now, not the announcement teal). Each new rule was checked by
  breaking it (the window's `>=`, the not-past filter) and watching named
  tests fail.
- 2207/203 `v8-ann-rules`, 2026-10-18, `swift test --no-parallel` as the
  only run on the machine: 2190/202 plus 17. New: a suite
  `AnnouncementTaskRulesTests` (13: the attendance vocabulary pinned, the
  12-hour / same-day window, undated tasks on day 6 and day 8 from the
  log, the Ed document and the first-seen fallback, a found exam never a
  reminder, finished work still in prev, feed items untouched, no ledger
  row lost); 4 in `EdAnnouncementTaskTests` (a Sept 14 Ed post is not read
  on Oct 18 and an Oct 15 post is; the window is the Canvas constant; a
  post with no date is skipped); 1 in `SyllabusExamDashboardTests` (a
  finished past exam stays in prev). **Rewritten, because they pinned the
  "past tasks move to prev" rule that was the bug:**
  `AnnouncementTasksOnDashboardTests` `lapseRule` (now `pastRule`),
  `pastTasksMoveToPrev` (now `pastTasksDropOff`: not in todo, all or prev),
  `boundaryAndOrdinaryEvents`, `completingAPastTask` (now
  `finishingAPastTask`), `finishedTaskIsNotPast`, `editedDateDecidesLapse`
  (now `editedDateDecides`); `AnnouncementLedgerSafetyTests`
  `sameTitleTwoWeeksApart`, `liveTwinOutlastsLapsedTwin`, `lapsedOrder` (now
  `hiddenOrder`, the `lapsed:` argument is `hidden:`);
  `SyllabusExamDashboardTests` `pastExamGoesToPrev` (now `pastExamDropsOff`),
  `allDayLapsesAtTheEndOfItsDay`, `feedExamIsNotLapsed`, `pastExamSparedToo`,
  `hiddenClass`; `AnnouncementDeletionTests` `finishedTaskSurvivesDeletion`
  (lost its `isPast` check). **Removed:** `prevCardMarksPast`, a scan of
  `DoneView`/`ContentView` source for the "past" card, which no longer
  exists.
- 2190/202 `v8-announcements`, 2026-10-18, `swift test --no-parallel` as
  the only run on the machine: 2164/201 plus 26 tests, the ledger-safety
  fixes from the review of the announcement-task commit. New: a suite
  `AnnouncementLedgerSafetyTests` (9: two days are two tasks, the live twin
  outlasts the lapsed one, no tick across dates or a reschedule, an edited
  date survives a hidden row); 7 in `AnnouncementDeletionTests`; 5 in
  `EdAnnouncementTaskTests` (retry backoff, the class going away during a
  read); 5 in `SyllabusExamDashboardTests` (an undated Canvas exam yields to
  a dated twin, the syllabus pass re-check). **Rewritten, because they pinned
  the behaviour that was the bug:** `AnnouncementDeletionTests` "a gone row
  ages out like a gone feed item, but finished work never does" (it asserted
  that `pruneAgedOut` deletes a flagged announcement row; now three tests
  assert it does not, and that feed rows still age), and the three
  end-to-end deletion tests that flagged a post on one absent response
  (`deletedPostIsHidden`, `restoredPost`, `finishedTaskSurvivesDeletion`) now
  take two, per the two-miss rule. `EdAnnouncementTaskTests` "a failed
  extraction leaves the post unread, and the next pass tries it again" now
  waits out the six hours. Each new rule was also broken on purpose and a
  named test failed (13 rules; two first mutations did not bite, because the
  mutation or the test was wrong, and a test was added for the carry in the
  title loop).
- 2164/201 `v8-announcements`, 2026-10-18, `swift test --no-parallel` as
  the only run on the machine: 2100/198 (the tree with the loud alert, the
  vault sheet and the exam detector and card style merged in; measured
  before this change) plus 64 tests in three new suites (`ExamSittingTests`
  21, `SyllabusExamRowsTests` 14, `SyllabusExamDashboardTests` 29); nothing
  removed or rewritten. A first full run failed one existing test, "the
  per-class switch governs cards for Canvas and Ed together" in
  `AnnouncementTasksOnDashboardTests`: the first version of
  `isFoundExam` asked only whether a title named an exam, so the Ed task
  "Bring a calculator to the exam" counted as one and ignored the class's
  switch. The code was changed (`leadingExamIdentity`: the exam has to be
  what the title leads with), not the test, and a regression test now pins
  it. Each rule was also checked by breaking it and watching a named test
  fail (toggle and nothing-to-submit exemptions, the loud-alert guard, the
  megaphone exclusion, the identity match, all-day storage, placement and
  order).
- 2028/194 `v8-announcements`, 2026-10-18, `swift test --no-parallel` as
  the only run on the machine: 1985/191 plus 43 tests in three new suites
  (`AnnouncementTasksOnDashboardTests`, `EdAnnouncementTaskTests`,
  `AnnouncementDeletionTests`); nothing removed. Two existing tests in
  `AnnouncementWatcherWiringTests` were rewritten because they pinned the
  rule the owner reversed (preparation tasks as megaphone-only finds):
  the placement vocabulary test now expects `.main` for preparation and
  keeps `.find` for informational wording, and the dashboard-surface test
  now expects the preparation row on the dashboard; both say so in a
  comment. A first run of the new suites failed three tests, all from
  fixtures whose titles were duplicates by design (two near-identical
  titles with close dates collapse into one card), fixed in the fixtures.
- 1985/191 `v8-announcements`, 2026-10-18, `swift test --no-parallel` as
  the only test run on the machine: 1975/189 plus 10 tests in two new
  suites (`GradeWatcherRemovalTests`, `HeaderMegaphoneTests`) and two new
  `SettingsCopyTests`; nothing removed. Three existing tests were
  rewritten because they pinned the old layout, none loosened to pass:
  `SettingsCopyTests` "sign-in status and ed status render only inside
  the collapsed debug disclosure" (now: debug-only, under their account
  rows, no disclosure), `DashboardSmallFixesTests` "the add and
  announcements buttons have the same 44pt hit area…" (the megaphone is
  now the header's 48pt circle), and `VisualStructureTests` "announcement
  and calendar quick actions have distinct accents" (the megaphone tints
  with its accent through the shared header circle, no separate
  `smoothAnnouncementFill`). A first run overlapped another worktree's
  and failed two unrelated suites (the shared-defaults trap, below);
  the rerun alone was green.
- 1975/189 `v8-launch-prep`, 2026-10-10: `v8`'s 1539 plus 436, nothing
  removed. By commit, so a later drop can be traced: source links +25;
  the 10-minute reminder +17; the sign-up rule +43, and +16 when it was
  reworked to stay out of the sync; reminder wording +8; the
  announcements list +36 and its window fix +4; ask's search +27 and
  excerpts and follow-ups +54; saved due-date edits +28; ask and Ed +29,
  ask's own text +19, source chips +19; the Settings copy +6, ten small
  fixes +36, the widget +21; Grade Watcher copy +7; Ed rows in the
  megaphone +23; deleting your own tasks +18. Tests that pinned old
  wording were updated to pin the new wording exactly, never loosened;
  the one test whose subject disappeared ("class" against "classes" in
  a Grade Watcher message) was replaced by one for the string that
  replaced it. Four agents ran the suite in four worktrees at once
  while this was being built and saw unrelated suites fail at random;
  that is the shared-defaults trap, and none of those runs is a
  baseline.
- 1539/154 `v8`, 2026-10-09 (later that day): the sign-out review fixes
  (`SilentRenewalCoreTests`, `SwitchSchoolConfirmationTests`,
  `SignInHealthTests` rewritten) and the Ed session-token transport
  (three in `EdWiringTests`).
- 1499/152 `v8`, 2026-10-09: Ed Discussion ingestion (`EdIngestionTests`,
  `EdClientTests`, `EdKindTests`, `EdWiringTests`) and the sign-out fix
  (`RenewalPolicyTests`, `ReconnectPaneTests`, `SignInHealthTests`; two
  tests in `CanvasSessionDeadStateTests` rewritten for the new latch rule,
  none removed).
- 1411/140 `V7`, 2026-09-27: Olisa's 24-hour cookie rule restored
  (`df759f8`, `a16ea07`). Four tests removed on purpose because they pinned
  the "keep cookies forever" rule that was reverted:
  `SessionCookieRotationTests.sessionCookieWithoutExpiryIsRetained` and
  `.explicitExpiryIsAuthoritative`, and `SessionCookieStoreTests`'
  `finalCookieDeletionDoesNotResurrectPersistedValue` and
  `partialCookieDeletionDoesNotResurrectRemovedValue`.
- 1415/140 `V7`, 2026-09-25: `CourseAccentTests` (stable per-class
  colour) with the class-chip picker.
- 1412/139 `V7`, 2026-09-24: Settings trimmed, "1 week before" retired
  (one new test, two moved from `.d7` to `.d2`).
- 1411/139, 2026-09-24: class-filter and recurring-task course adoption.
  Dice and steps prototypes removed with their tests.
- 1407/138, 2026-09-24: session persistence (`fac110d`..`99609c0`), 12 new.
- 1395/138, 2026-09-23, on `V7-polish`.
- 1371/136 `v6`, 2026-09-23: Ed Discussion recon probe
  (`docs/ED_DISCUSSION.md`).
- 1336/130, 2026-09-17: gated Canvas access tokens and stay-signed-in.
- 1253/125 `v5`: expected after reverting the preview-mode removal on
  2026-09-16 (build 9). Not re-verified on `v5` itself.
- 1241/123, 2026-09-15: preview mode removed, 12 tests deleted with it
  (reverted next day).
- Earlier marks:
  - 1252/125 and 1253/125 (2026-09-15)
  - 1250/123 and 1244/122 (2026-09-12, the Smooth merge)
  - 1230/121 and 1193/119 (2026-09-11)
  - 1170/117, 1104/109 and 1068/105 (Grade Watcher rounds 1–3, 2026-09-10)
  - 1032/101 and 1020/98 (2026-09-09)
  - 976/95, 937/92, 853/90, 838/89 and 804/87 (early `v5`)
  - 736/76 and 769/78 (`assistant-ui`)
  - 693/70 (old `v6`), 608/61 (v3.5+v4 merge), 517/55 (`v3.5`)
  - 456/40 (`v4`)
- Deno: 473 passed, 0 failed on `v8` (2026-10-27, later): +2 for the
  `'server'` collector (the in-memory rule and the query's `neq`). The
  deployed `sync` v14 / `discover-websites` v5 source is v12's `a2e2b1b`
  with both patches: 424 there.
- Deno: 471 passed, 0 failed on `v8` (2026-10-27, Deno 2.9.8 `--no-check`,
  `deno check --no-lock` of `sync` clean): the 468 of PR #13 plus 3 for
  `storableText` (NULs and lone surrogates). The deployed `sync` v13 is
  v12's source `a2e2b1b` with the same patch: 422 there (419 plus 3).
- Deno, pending: 428 passed, 0 failed on `v8-merge-marco` (2026-10-23, the
  merge of Marco's `v8-server-exam-dates`: +9 in `db.test.ts` and
  `profile.test.ts` for `examDates`, the first run of them under real
  Deno; Deno 2.9.8 `--no-check`, and `deno check --no-lock` of every
  function's `index.ts` clean under 2.1.4). The merged tree is not
  compiled in Swift and `sync` is not redeployed with it (v13, of
  2026-10-27, is v12's source plus the NUL guard only, so the exam dates
  wait for v14).
- Deno: 419 passed, 0 failed (2026-10-23, `v8`, the window-kind rules of
  `docs/ANNOUNCEMENTS_FOR_ASK_PLAN.md` Phase 2: announcements and Ed
  posts exempt from the complete-set rule, a 120-day age-out on read,
  the live read paginated in pages of 500 against the project's
  PostgREST `max_rows` of 1000, per-document rejection on upload, a
  150-per-class cap on window-kind downloads; 13 new tests, 4 edited
  because they pinned the extension retiring announcements; Deno 2.9.8
  `--no-check`, and the 2.1.4 type check clean; deployed as `sync` v12
  the same day).
- Deno before it: 406 passed, 0 failed (2026-10-22, `v8`, the Chrome extension's
  backend: pairing, linked devices, encrypted sync blobs, the `collector`
  rule and the `file` kind; in the cloud container with Deno 2.9.8 and
  `--no-check`, because `deno task test`'s type-check fails under 2.9.8 on
  three pre-existing `setTimeout` `Timeout`-vs-`number` errors in
  `quota.ts` and `ask/index.ts`, identical before the change. The four
  touched functions pass `deno check --no-lock`. The migration and
  `rls.test.sql` have not run: no Postgres in the container.)
- Deno before it: 370 passed, 0 failed (2026-10-20, the semester fix; 366 after the
  section-details change the same day, 350 before it; in the cloud
  container with Deno 2.9.7 and `--no-check`).
  `deno check` is clean under Deno 2.1.4 (`--no-lock`, the edge runtime's
  generation) and under 2.9 reports three pre-existing `Timeout` is not
  assignable to `number` errors (`quota.ts`, `outcomes.ts`), which are
  the newer toolchain's `setTimeout` types and not defects. The container
  cannot reach `penncoursereview.com`, so the live Penn Labs shape was
  checked against Penn Labs' own serializer source and the fixture, not a
  live call.

Nothing under `backend/` is exercised by `swift test`, and the live backend
path has only ever been exercised by hand on a device.

## Layout

| Path | What |
|---|---|
| `LowHangingFruitKit/Sources/LowHangingFruitKit/` | Pure model + parsing + persistence. No SwiftUI. |
| `LowHangingFruitKit/Sources/LowHangingFruitUI/` | Views and `AppState`. Imports the Kit. |
| `…/LowHangingFruitUI/Resources/` | Bundled media. Load via `bundledImage(_:ext:)` (`Bundle.module`) — a bare `Image("name")` resolves against the *main* bundle and silently renders nothing. |
| `App/` | iOS/macOS app target, entitlements, assets |
| `LHFWidget/` | Home/Lock Screen widget extension — a **separate process** |
| `backend/` | The Supabase project: SQL migrations, Edge Functions, `PROTOCOL.md` (the contract the app and server are both written against) |
| `backend/bench/extract-facts/` | The Phase 0 model bench for the composed-day plan (`ROADMAP.md` → Next): runner, scorer, phone converter, synthetic labelled corpus. `corpus/phone/` and `results/` are gitignored because they hold real course text. |
| `docs/` | Design docs and plain-language explainers |
| `ROADMAP.md` | The plan: release blockers, next features, parked experiments. Read with this file at the start of every session. |
| `smooth-prototype/` | Marco's dependency-free HTML/CSS/JS tester for the Smooth redesign. Isolated from the app; `python3 -m http.server 4173 --directory smooth-prototype`. |
| `chrome-extension/` | The Smooth Chrome extension (MV3, plain ES modules, no build step): a collector and encrypted sync helper for the phone. `docs/CHROME_EXTENSION.md` is its design record; `node --test chrome-extension/test` is its gate. |
| `project.yml` | xcodegen source of truth for the Xcode project |

## Architecture

### Three storage tiers — pick deliberately

Documented at length in `docs/persistence-explained.md`. The short version:

1. **SwiftData ledger** (`Persistence/StoredAssignment.swift`, `AssignmentStore.swift`)
   — the student's own record of work: assignments, completions, grade
   observations, manual work. Loss here is unrecoverable, so this tier never
   deletes.
2. **App Group `UserDefaults`** (`Persistence/SharedDefaults.swift`, reached as
   `UserDefaults.lhf`) — preferences: cheap to re-enter, meaningless off-device.
   Per-course settings live here in `CoursePreferences`.
3. **Keychain** (`SessionCookieStore.swift`) — session cookies and the Canvas feed
   URL (it embeds a per-user token, so it is a bearer credential). Device-bound
   via `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. **Never sync these.**

### The ledger is the point

The app used to hold assignments in memory and do `canvasItems = fetched` — a
wholesale replace — so a rolling Canvas feed or one flaky fetch erased work the
student had already seen and completed. `reconcile()` now *edits*: it upserts,
flags vanished items `isGoneFromFeed` rather than deleting, and refuses a
suspiciously empty fetch. Aging is deliberate (gone **and** 14 days overdue;
undated, still-in-feed, and finished items never age out).

When touching this, assume the invariant is "**nothing the student did is ever
lost**" and work backwards from there.

### Course identity

The Canvas course code (`"PHYS 151"`) is the key that selection, reminders,
grades, dedup and `CoursePreferences` all use. `CourseCode.parse` derives it from
Canvas's descriptor (`PSYC 1010-005 202430 Intro to Psych`). A failed parse falls
back to the raw descriptor, which is both an ugly label *and* a key nothing else
agrees with — so parsing bugs are identity bugs, not cosmetic ones. Renaming a
course is deliberately cosmetic only.

### Update gate

`LowHangingFruitKit/Sources/LowHangingFruitKit/Update/` (`AppVersion`,
`UpdatePolicy`, `UpdateManifestClient`, `UpdatePolicyCache`) and the
`LowHangingFruitUI` trio `UpdateGate.swift` / `UpdateRequiredView.swift` /
`UpdateAvailableBanner.swift` are a forced-update version gate: on launch and
foreground it fetches one small public static manifest and can show an
undismissable wall below `minimumVersion` or a dismissible banner below
`latestVersion`. The contract is **fail open** — any fetch failure, unset
manifest URL, or unparseable version leaves the last-known verdict untouched
rather than inventing a block, because a broken version check must never be
the thing that locks a student out of their own ledger.

**It is live.** The manifest is the `update-manifest` orphan branch of this
repo, served at
`raw.githubusercontent.com/OlisaNW247/penn-dashboard/update-manifest/lhf-update.json`.
An orphan branch because a shipped build has that URL compiled into it and can
never be told a new one, so the path must not move when feature branches merge;
and because GitHub's web UI can edit it from a phone, which is the only way to
lift a bad block.

`minimumVersion` and `latestVersion` are kept **equal** — every release is
mandatory, so `UpdateAvailableBanner` never fires in practice. **Since
2026-10-27 nobody bumps them by hand.** `.github/workflows/update-floor.yml`
(script and tests in `scripts/update-floor/`; `node --test
"scripts/update-floor/*.test.mjs"`) asks Apple's public lookup every 30 minutes
and raises both to the live version once it has been live six hours. It never
lowers the floor and writes nothing on an odd lookup. It only runs from the
default branch, `main`. To pause it (a new build crashes), set the repository
variable `UPDATE_FLOOR_HOLD` to `true`; set it **before** hand-lowering the
floor, or the next run raises it straight back. It was written because
students were still on builds below 3.2.0 after the floor was raised by hand
on 2026-10-25.

The manifest may also carry an optional `feedback` object (3.3.0+, the
dashboard's feedback card, What the app does). It is decoded with `try?` so
a bad one can never cost `minimumVersion`, and older builds ignore the key.

Since 2026-11-11 (on `claude/update-notes-13b416`, compiled, never on a phone)
it may also carry an optional `changes` array, Marco's "very, very concise
list of the things that are changed": `"changes": ["sweeper button and page",
"connect an agent", "drafts you review and submit"]`. The wall
(`UpdateRequiredView`) and the banner (`UpdateAvailableBanner`) show it under
their existing line, one "· item" per row in the secondary ink
(`UpdateChangeList`), with no heading and no sentence; an absent or empty
array adds nothing. Decoded with `try?`, so a number, an object or a string
there costs the list and never the floor; inside the array a non-string item
is skipped on its own. Sanitized in `UpdatePolicy.sanitizedChanges`: each line
trimmed, control characters and whitespace runs collapsed to one space,
lowercased, and dropped (never cut) when empty, over 40 characters, or
carrying a link (`://`, `www.`, or anything `NSDataDetector` reads as one);
then the first 6 kept. Cached with the rest of the policy. The `update-floor`
workflow keeps every other key when it raises the floor, so the list set at
release rides along; it is also left in place for the next release, so
replace it each time. Older builds ignore the key. The wrong design is a
"what's new" heading or a release-notes paragraph: that is the padding Marco
asked not to have, and `UpdateChangesTests` scans both screens' strings for it.

The rest of the lock, in builds after 3.2.1: below the floor `RootCore` renders
only the wall (not an overlay, so `ContentView`, its sheets and its sync loop
are gone), the store clears pending and delivered notifications, and writes
`lhf.updateRequired` so the widget shows "update smooth". Backend functions
refuse a present `X-Smooth-Version` below the floor with 426
(`backend/supabase/functions/_shared/version.ts`, fail open);
`LHF_REQUIRE_VERSION_HEADER=true` also refuses requests with no header, and
should be set only once the floor is at or above the first build that sends
it. `delete-account` is never gated, and functions the Chrome extension calls
never require the header. The macOS menu-bar extra (`LHFScenes`) is outside
`RootCore` and keeps syncing behind the wall: a known gap.

The floor must never be above what is actually downloadable. A floor above
what the App Store will serve is the one unrecoverable mistake here: the wall's
button leads to a version that still fails the check, and everyone is stuck. The
30-day ceiling in `UpdatePolicyCache` only rescues people who are offline.

Two things that surprise people. The gate cannot reach builds that shipped
without it — 1.2.1 and earlier never fetch the manifest, so no floor retires
them; only a future release can. And a local build carries whatever
`project.yml` and `project.pbxproj` say (3.5.0 on `degree-progress` since
2026-11-26), so it shows the wall for real the day a release raises the floor
past its branch (Traps). To see the wall on purpose, build with
`MARKETING_VERSION=1.0.0` (that is how the live path was verified end to
end) or pass `-LHFForceUpdateWall`.

### ask: the model, the hedge, and the loop that tunes them

`backend/supabase/functions/ask/index.ts` streams the answer. **Since
2026-11-15 17:25 UTC the primary is `anthropic/claude-haiku-5.5`** (`ask`
v24 from `v10`, then the secrets `LHF_MODEL=anthropic/claude-haiku-5.5` and
`LHF_ASK_REASONING={"enabled":false}`, both at Olisa's tap). A tagged
production probe right after (`prod-haiku-check`, 3 runs of `meeting`):
3/3 answered from the Ed post, 0 reasoning tokens, 22,605 of 23,111 prompt
tokens cached from the second request, first word 2.7 s cold and 1.3-1.6 s
warm. To go back, delete `LHF_MODEL` (no redeploy). Before it: primary
model `openai/gpt-4.1-mini` (`LHF_MODEL`), no reasoning field; if it has
produced no content delta by 5 s, `z-ai/glm-5.3-flash` at
`reasoning.effort: low` (`LHF_ASK_FALLBACK_MODEL`) starts alongside and
whichever streams first wins, the other aborted; a primary that fails
or ends empty before any content hands over outright; once content has
flowed nothing switches. Olisa's rule: never more than a ten-second
wait. Every request writes one row to `ask_outcomes` -- outcome, tokens
including reasoning, chars, deltas, first-delta and total latency,
pre-race and race time, the model that answered and why (`detail`), and
a `probe` tag for synthetic traffic -- never the question or answer.
The pre-race reads (auth, quota, enrolment, profiles, catalog) are
timed (`ask: timing {...}` in the function log), overlapped, and capped:
quota fails open at 1.5 s, auth at 3 s.

`ask-canary` serves the same `handleAsk` with probe overrides on
(`probe: { model, maxTokens, reasoning, provider, contextTrimChars,
fallbackModel, disableFallback, hedgeAfterMs }`), so a candidate change
is measured before it touches `ask`. The loop runs from any Node 22
shell with the Management API token: `node
backend/scripts/deploy-function.mjs ask-canary --also ask` deploys,
`node backend/scripts/ask-probe.mjs --slug ask-canary --runs 20 --set
mixed --tag <tag>` fires 14k-token syllabus prompts and exits non-zero
on any empty or errored run, and a `select ... from ask_outcomes where
probe = '<tag>'` through `POST /v1/projects/<ref>/database/query` reads
the result. Deploying `ask` itself is a production change and needs a
person's go. The 2026-09-22 promotion was 55/55 on the canary (first
word median 1.8 s, p95 3.9 s, max 6.5 s) and 5/5 on production.
Since 2026-11-05 the probe also has two sets from the 2026-11-02
recording, `history` (the wrong schedule answer as an earlier turn, then
"you should've said that in my original question") and `meeting` ("Do I
not have cis 2620 class today?" against an Ed post saying no lectures),
each graded by regex and counted at the end, and `--history-file <path>`
(a JSON array of `{role, content}`) sends any pair as `history` with any
set; `--model` compares candidates on them. **Run on 2026-11-05 from a
GitHub runner** (`.github/workflows/ask-probe.yml`, `workflow_dispatch`,
registered on `main`, dispatched with `ref: v10`; the repository secret
`LHF_PROBE_SECRET` holds the header value): `meeting` 10/10 answered from
the Ed post, 0/10 from the schedule, first word p50 1.9 s; `history` 10/10
answered, 0/10 confused, and every reply corrected the earlier turn ("No,
CIS 2620 does not have lectures this week, including today… from the
latest course staff post on Nov 1"), which the bare question ("you
should've said that in my original question") names neither course nor
day for, so `history` reaches the server and the model reads it; none
apologised, so the `acknowledged` regex read 0/10 and should be widened or
read as "corrected". `cachedTokens` 14,848 of 14,974 on every run after
the first: the byte-stable prefix holds. The runner exists because a
cloud session cannot run the probe at all (Traps, the network-secret
entry). Candidate models need `LHF_PROBE_MODELS` set on the project
(`_shared/probe.ts`, `probePolicyFromEnv`), which Olisa set to
`anthropic/claude-haiku-5.5` the same day.
**Haiku 5.5 on the canary, 2026-11-05** (the owner's plan: the tree on
Claude Haiku, billed to his Anthropic credit; `gpt-4.1-mini` is retired by
OpenAI on 2027-01-14). Ten runs per set with `probe.model`: `meeting` 10/10
from the post, `history` 10/10 with the correction acknowledged every time
(gpt-4.1-mini: corrected but never acknowledged), `citations` identical
counts to gpt-4.1-mini (sources 10/10, title 10/10, Meyerson 3/3), `mixed`
10/10; answers two to four times longer, and better: one flagged three
conflicting late-policy copies in the pool, one noted the asked-about
midterm had passed. The catch is latency: first word mean 3.7 to 5.1 s and
max 9.8 s against 1.4 to 1.9 s today, with 600 to 1,000 completion tokens
(hidden reasoning) and **zero cached tokens on 23,000-token prompts**
(gpt-4.1-mini caches 14,800 of 15,000). `probe.reasoning {effort: low}`
plus `hedgeAfterMs 30000` changed little (first word 3.6 to 4.7 s mean,
7.1 s max; about 530 completion tokens), so the time is the provider
reading an uncached prompt, not thinking. Three server changes follow
(not deployed): Anthropic `cache_control` on the stable prefix for
`anthropic/` models, `{effort: low}` by default for them with an
`LHF_ASK_REASONING` override, and `LHF_HEDGE_AFTER_MS` for the 5-second
hedge, which would otherwise fire on most Haiku requests. The decision
waits on a canary run with caching live; billing the owner's Anthropic
credit is an OpenRouter bring-your-own-key setting, not code.

**2026-11-05: the code half of moving the primary to
`anthropic/claude-haiku-5.5` (written, tests green, NOT deployed; the model
switch itself, `LHF_MODEL`, is a person's call).** The canary showed three
things and each has a change: (1) Haiku cached 0 of ~23,000 prompt tokens
because Anthropic caches only where asked, so for an `anthropic/*` model
`withCacheBreakpoint` (`_shared/prompt.ts`) puts one `cache_control:
{ type: "ephemeral" }` on the last `system` message (COURSE PROFILES), the
end of the stable prefix; history, the date line, excerpts and the question
follow it, and any other model's body is byte-identical to before (pinned
by a golden in `test/ask_model_tuning.test.ts`). (2) `reasoningFor` now
gives `anthropic/` models `{ effort: "low" }` like `z-ai/`; `LHF_ASK_REASONING`
(a JSON object, malformed ignored with one warning) overrides the primary's
shape for any model, and `probe.reasoning` still beats both. (3)
`LHF_HEDGE_AFTER_MS` (an integer 1,000 to 30,000, else 5,000) replaces the
fixed hedge delay, because Haiku's first word takes 3 to 6 s and the owner's
rule is ten seconds, not five; `probe.hedgeAfterMs` still wins. Nothing the
phone sends changed. After deploying, read `usage.cachedTokens` on a canary
run: it should be well above zero from the second request on.

**2026-11-14/15: Haiku 5.5 measured with caching live, and the answer is
reasoning off.** `ask-canary` v18 (deployed 2026-11-14 17:39 UTC from
`ec12121` at Olisa's tap: the cache breakpoint, the reasoning default and
the hedge env of 2026-11-05, plus that day's prompt pass) was probed from
the runner with `probe.model = anthropic/claude-haiku-5.5` and
`hedgeAfterMs 30000`, ten runs per set. With the default `{effort: low}`:
`cachedTokens` 22,606 of ~23,100 on every request after the first (the
breakpoint works), but first word still 4.0 s mean, about 400 hidden
reasoning tokens per answer; the three citations answers that happened to
reason little started in 1.0-1.3 s, which is what pointed at reasoning and
away from the prompt read. With `--reasoning {"enabled":false}`: first word
**1.1 s mean** (0.9-2.1 s), total about 2 s, 0 reasoning tokens, `meeting`
10/10 from the post and 0/10 from the schedule, `citations` 10/10 with a
known title in the sources. That is faster than `gpt-4.1-mini` live (2.9 s
first word over the last 14 days of real traffic) and keeps Haiku's better
answers. OpenRouter accepts `enabled: false` for Haiku (it refused it for
`glm-5.3-flash`, an always-thinking model, on 2026-09-14). The production
switch: deploy `ask` from `v10` with `--production`, **then** set
`LHF_MODEL=anthropic/claude-haiku-5.5` and `LHF_ASK_REASONING={"enabled":false}`
(in that order: the live `ask` v21 predates the env readers and the cache
marker, so the secrets alone would run Haiku uncached and thinking). The
5-second hedge can stay at its default; `LHF_HEDGE_AFTER_MS` is not needed.
The fallback keeps `glm-5.3-flash` at low effort.

**2026-11-02: the citation contract and the recording fixes went live,
at Olisa's go.** `ask-canary` v8 (deployed with `--also ask` from `v8`
`dfb9d7f`, so it serves the new `prompt.ts`) answered the 20-run
`citations` probe (tag `cite-def`) 20/20, first word p50 3.3 s, p95
6.1 s; `<sources>` block 20/20, a known title in the detail 20/20 (the
2026-10-25 baseline against the old prompt: 3/6), kind `ed` 15/20, and
7/7 midterm answers named Meyerson, the newer post's room (baseline 2/2;
all 7 also mention Towne, the room it replaced). Production `ask` then
went to **v13** from the same tree. The canary is gated on the
`LHF_PROBE_SECRET` function secret, which the project did not have until
that day (every probe was a 404); Olisa holds the value, and the probe
shell must export the same one. It is never written into the repo.

### ask: retrieval is on the phone

The server does no searching. `ask` answers from the context document
and whatever passages the phone sends in `excerpts`, and the context
document tells the model to say it isn't in the app's records unless an
excerpt states the answer. So a passage the phone's search misses is an
answer nobody can give, and "ask can't find it" is nearly always a
client problem. The pieces, all exercised by tests:

- **Search** (`CourseSearch`, `BM25Index`, `QueryExpansion`,
  `CourseMatcher`). BM25 over 160-220 word passages, titles indexed,
  lone digits kept ("exam 2"), singular and plural on one stem, a small
  query-only synonym table, the course scope and kind boosts applied
  *before* the cut, and one unscoped retry when a scoped search finds
  nothing. The index is rebuilt in memory at launch; nothing to migrate.
- **What is sent** (`BackendAssistantResponder.retrievedExcerpts`). Up to
  eight passages of 1,500 characters, three per document, cut at a word
  boundary; Ed posts and announcements carry "posted Oct 3"; image-only
  Ed posts are skipped. It was four passages cut at 700 until
  2026-10-10, which dropped the tail of nearly every passage. Since
  2026-10-25 (blind, `docs/TREE_IMPROVEMENT_PLAN.md` items 1 and 3) the
  block always opens with one line giving the student's local date, time
  and zone ("The student's local date and time: Friday, October 23, 2026,
  9:15 PM (America/New_York, UTC-04:00). …"), built from `askedAt` and
  never the clock, so it is never empty any more; a passage keeps its line
  breaks (continuation lines indented two spaces) instead of being
  flattened to one line; and `HTMLText` separates table cells with " | ",
  so a grading table reaches the model as a table. In the same change
  the context document renders due times in the student's zone
  (`2026-09-04T23:59:00-04:00`, `AssistantContextDocument.build(…,
  timeZone:)`, `AssistantContext.timeZone`, `.current` at the UI layer
  only), which `docs/PRIVACY.md` now discloses.
- **"What's new" questions** (`RecencyIntent`, 2026-10-20, compiled green, not yet on a phone). BM25
  has no idea what "recent" means: asked "what have been the recent staff
  posts on Ed for my cis 2620 class", the phone sent the posts whose text
  said "staff" (Aug 28 to Oct 7) and left out the two newest (Oct 12 and
  Oct 18), so the model reported nothing newer than Oct 7 and, asked
  about "the past week", still named Oct 7. Now a question with a recency
  word (recent, latest, newest, lately, what's new, any news) or a time
  phrase beside a posting noun (today, yesterday, this/past/last week,
  past N days, this month, with post/announcement/update/news/said/staff/
  ed/discussion/message/board) makes `excerptBlock` put the newest dated
  Ed posts and announcements in scope first, newest first, inside the
  window when one was named (the three newest regardless when the window
  is empty, so the model can say when the last post was), and BM25 hits
  fill the rest. Detected on the follow-up-merged query, so "what about
  in the past week" after that question is a 7-day window. A question
  with neither leaves the block byte-identical. The wrong fix is a
  recency boost in BM25 itself, which would push a week-old post above
  the syllabus for "what is the late policy". Since 2026-11-05 the
  keyword reading is the first classifier inside `AskTimeFrame` (below);
  `RecencyIntent` is unchanged and its callers get the same answer.
- **Follow-ups** (`FollowUpRetrieval`). A question that names no course
  searches within the course the nearest earlier question named (up to
  four back), and a question of six words or fewer is searched with the
  one before it. Since 2026-11-02 (blind, the owner's "improve this
  immediately" on a recording where the tree said "I don't have the
  original question you asked") `history` carries the conversation's last
  three exchanges, capped at 6,000 characters (`ConversationHistory`,
  `AssistantContext.history`), after the cache breakpoint; `question` is
  still exactly what was typed. The policy sentence changed in the same
  commit. The same recording showed "do I not have CIS 2620 class today?"
  answered from the weekly schedule while an Ed post from the day before
  said "no lectures this week": BM25 shares no word with that post, so
  `RecencyIntent` now has a `.meeting` kind (class, lecture, lab, office
  hours beside cancelled, "do I have", today, tomorrow, this week…) that
  puts the class's newest posts from the last 14 days first, at most four,
  under a note telling the model a post overrides the schedule and that
  "no post mentions a change" is the honest form of "nothing announced".
  Both compiled green on the GitHub runner the same day (3414/329, Test
  baseline). **On a phone 2026-11-02** (Marco's iPhone 17 Pro, the `v8`
  Debug build at `d434db8`, production `ask` v13): "Do I not have cis
  2620 class today?" came back "you do have quiz", the content of the
  2026-11-01 Ed post ("No lectures this week but quiz on Monday"; the
  2nd was a Monday), where the recording had answered from the weekly
  schedule. So the `.meeting` kind sent the post. Whether the answer
  carried the post's chip is not reported. The follow-up ("you should've
  said that in my original question") was **not asked**: an earlier
  version of this line said it was and had failed, a misreading of
  Marco's chat message, corrected the same hour. `history` on a phone is
  still unproven. Marco's wider verdict the same day: the model still
  reasons poorly about *when*; a question about today or this week should
  put recent posts first, a general question should lean on the syllabus
  (`docs/TREE_CONTEXT_RESEARCH_2026-11-02.md`).
- **The time frame of a question** (`AskTimeFrame`, 2026-11-05, blind, not
  compiled; steps 1 and 2 of `docs/TREE_CONTEXT_RESEARCH_2026-11-02.md`
  Part 3). `LowHangingFruitKit/Assistant/AskTimeFrame.swift` classifies a
  question, on the follow-up-merged query like `RecencyIntent`, into
  `classMeeting(range?)`, `dueOn(range)`, `recentNews(windowDays)`,
  `policy` or `specific`, and resolves "today / tonight / tomorrow /
  yesterday / this week (to Sunday) / next week (Monday to Sunday) / this
  weekend / a weekday / past N days" to whole local days in the student's
  zone (`context.timeZone`), never UTC: a start `Date`, an exclusive end
  and the `yyyy-MM-dd` first and last day. `RecencyIntent`'s word lists
  are consulted first and unchanged (`recencyIntent` maps back), so the
  news and meeting picks fire exactly as before. `dueOn` is classified and
  deliberately not acted on: its excerpts are byte-for-byte a plain
  search's (a test pins it); it is there for the later step that filters
  the work list by day. `CourseSearch.search` takes `intent:` and `now:`
  (both defaulted, so every other caller scores as before): for
  `classMeeting` and `recentNews` an Ed post or announcement's score is
  multiplied by `0.5 + 0.5 * 0.5^(ageDays / 4)` on `shownPostedAt` (a
  floor of one half so a lone old match still reaches the model); for
  `policy` and `specific` there is no decay and a syllabus passage with a
  policy word is boosted 1.5 instead of 1.35. The decay is per intent on
  purpose: a global recency boost would put a week-old post above the
  syllabus for "what is the late policy" (`AskTimeFrameRegressionTests`
  pins that a policy ranking does not depend on post dates). Steps 3 to 6
  (per-intent slot budgets, a computed schedule line, dated labels, the
  server prompt) wait on the decision of how the weekly schedule reaches
  the phone. Nothing leaves the phone differently: only the choice and
  order of passages changes. The Mac has not compiled any of it.
- **What the phone holds** is the limit. Canvas Files (slides, readings,
  any PDF not named "syllabus") are not ingested by the phone, only the 40
  newest pages get their bodies, and announcements reach the pool only
  since 2026-10-23 (Known gaps). The extension fills some of that in
  (`file` documents, every page) for a student who pairs a laptop. On
  2026-10-24 the pool held a real syllabus for 28 of 63 courses, a stub
  for 18 and none for 17: half the classes have no policy text to
  retrieve, which `docs/TREE_IMPROVEMENT_PLAN.md` ranks as the
  first-order problem. The collection code is the course-material sync,
  which Marco has said not to touch (`parked/ask-course-sync-fixes`).
- **Where and when each section meets** is the one thing the server adds
  on its own (2026-10-20; deployed the same day at Olisa's word, `sync`
  version 9 and `ask` version 10, about 13:40 UTC; the catalog rows
  refetch with rooms on each install's next manifest call). `sync` already fetched each enrolled course's registrar
  sections from Penn Labs' public Penn Courses API (the public mirror of
  Path@Penn) into `catalog_courses.components`; it now keeps each
  meeting's `room` and each section's `instructorsBySection`, and `ask`'s
  COURSE STRUCTURE block renders a "Sections:" sentence per course: every
  section's days, times, room and instructors, the student's own section
  marked "(the student's section)" (from `courses.section`, the number in
  the site label), at most 8 sections per component with the student's
  always included. A stored row written before this has no `room` key on
  its meetings, which `dbRowToCatalogRow` detects by key presence (a
  present `room: null` is a real online section) and `catalogNeedsFetch`
  refetches on the next manifest, so every enrolled course re-reads
  within about an hour of the deploy. The same afternoon the fetch was
  changed to name the semester (`academicSemester`, `396e464`, 14:29 UTC;
  Traps: Penn Labs' `current` had rolled to Spring 2027) so a row from
  another semester is refetched and never served. That commit was not
  deployed until 2026-10-22 (`sync` v9 and `ask` v10 were from 13:35
  UTC on the 20th, an hour before it, and every row refetched at 14:21
  UTC that day was `2027A`), which is why on the morning of 2026-10-22
  the tree gave CIS 2400's lecture as 12:00 to 1:29 in NBS AUD, Spring
  2027's slot, when the fall section meets 1:45 to 3:14 in AGH 106B
  (Penn Labs' `2026C` entry, read from Olisa's Mac). **Deployed with
  Olisa's go at about 14:55 UTC on 2026-10-22 as `sync` v10 and `ask`
  v11**; the rows flip to `2026C` on each install's next manifest call. The system instructions say the
  block never holds an exam room: those come from announcements and Ed
  posts, which the phone's search has to find. Nothing new leaves the
  phone; the section number was already sent.

### Facts and structured sources (2026-11-04, `v10`; backend live 2026-11-05, redeployed 2026-11-06 as `sync` v22 / `extract-facts` v6 with `finish_fact_extraction` applied)

The composed-day plan (`docs/DAY_PLANNER_RESEARCH_2026-11-03.md`; the
decisions behind it are in `docs/HANDOFF_V10_2026-11-04.md`) has two halves,
each behind its own compile-time kill switch in `FeatureFlags.swift`, both
`true`:

- **`structuredCanvasSources`, phone only, no model, any school.**
  `CanvasStructuredSourcesClient` reads Planner items, missing submissions
  and, per course, modules at item grain, assignments with `all_dates`,
  discussion topics and dated pages with the student's own session;
  `CanvasStructuredSourcesReconciler` turns that into plain
  `CanvasStructuredSignals` (completions, dismissals, section dates, rows);
  `AppState+StructuredSources.swift` is the only applier. Rows are upserted,
  never reconciled. Completions are an additive set; dismissals are replaced
  by each run whose planner endpoint finished in full (so un-dismissing in
  Canvas restores the card) and only added to otherwise; section dates are a
  map in `UserDefaults.lhf` (`structuredCompletedItemIDsV1`,
  `structuredDismissedItemIDsV1`, `structuredDueOverridesV1`), consulted when
  the dashboard pool is built and never written as the student's own edits.
  `WorkItemIdentity` / `WorkItemAlias` / `WorkItemMatcher` /
  `WorkItemMergeRecord` are the identity layer (research Addendum C, item 1):
  one work item known by several aliases (feed uid, Canvas assignment id,
  module item id, Gradescope id), matched by id first and by title and date
  proximity second.
- **`appliedFacts`, needs the backend.** The manifest request carries
  `factsSince` (`factsCursorV1`); the answer's `facts` go into
  `AppliedFactStore`, and every dashboard rebuild runs `FactApplication`
  (`Facts/FactApplication.swift`, pure: no store, no clock) over them.
  `AppState+AppliedFacts.swift` writes the result back. Server side:
  `extract-facts` and `_shared/factsExtraction.ts` (prompt, schema and checks
  are Phase 0's `_shared/facts.ts`), the `course_facts` migration, and
  `backend/PROTOCOL.md` → "Facts and `extract-facts`".

**Two stores, on purpose.** The facts live in `AppliedFacts.store`, a
SwiftData file of their own (`AppliedFactStore`, the `GradeHistoryStore`
pattern), never in the ledger's schema. The structured sets live in defaults.
Neither touches `Assignments.store`.

**Precedence, in the order `FactApplication` applies it:**

1. A fact the student rejected (`undo`) is dropped first, before supersession,
   so it neither applies nor suppresses an older fact.
2. The student's own action outranks a fact (a completion, a hand-edited
   date); only an explicit `confirmed` lifts that.
3. Canvas outranks prose where they already agree (the source already moved
   the date or dropped the item): the fact is `redundant`, not applied.
4. The newest fact per (target, type) wins, computed over everything still
   live, not only over what would otherwise apply.
5. A target resolves only among rows of the fact's own course; an unresolved
   or ambiguous pointer, an extractor `needs_review`, a medium-confidence
   `cancel` and a detail-less reschedule go to `needs a look` and are never
   applied. The output type cannot say "complete" or "delete": the strongest
   effect is hide from todo and tag.

Reschedules are substituted into the dashboard pool's copy of the row, never
written onto the ledger row (the feed rewrites `dueAt` every sync). Only a
new task is written to the ledger: a `.canvasAnnouncement` row with a
`fact-<documentID>-<seq>` sourceID.

Since 2026-11-05 (blind, not compiled) the tree's work list reflects the
same results: `AppState.applyingTreeOverrides` gives the context document
and the on-device pool the section date and an applied reschedule's date
(read from `factDisplay.movedTo`, no second evaluation), and a cancelled
item stays in the document with the status `cancelled` (a fourth word beside
done / nothing to submit / outstanding). The student's own date edit is
still withheld from the document (PRIVACY.md) and carried by the on-device
pool as before. Canvas dismissals are not applied to the tree's list.

### Stay signed in (Penn only)

Canvas signs students out from time to time, and reconnecting means PennKey
(and often Duo) again. Stay signed in removes that: the app saves the
student's PennKey username and password and re-fills Penn's login form
itself.

- **How it turns on (since 2026-10-23; the owner's call, never compiled,
  never run on a device).** There is no toggle and no second password
  prompt. At Penn, the visible Canvas login shows a one-line disclosure
  above Penn's page ("Signing in securely saves your PennKey on this device
  so Smooth can reconnect. Disconnect at any time in Settings."), and
  `PennKeyLoginCapture` watches that page for one submission of Penn's
  own login form: main frame only, `https` on `weblogin.pennkey.upenn.edu`
  or `idp.pennkey.upenn.edu`, under `/idp/`, with the form's action
  checked the same way. It observes and never alters the submit or the SAML
  hop. The submitted pair is held in memory only, in the pane's own
  capture object, **for at most 10 minutes**, and is dropped on a failed or
  cancelled navigation, a form error, the pane going away, or the timer.
  It is saved to the Keychain **only after `connectCanvas` has verified the
  session** (`enableStayLoggedIn`, which now returns whether the Keychain
  write succeeded and never switches the feature on when it did not). A
  login whose submission the page never reported (SSO) simply leaves
  nothing to save, and the confirmation page says Canvas is connected on
  the current session and that automatic reconnection needs a PennKey
  password sign-in. The
  vault (`PennKeyCredentialsSheet`, titled "the vault" since 2026-10-18)
  remains, but only as a repair tool behind "update password" after Penn
  rejects a saved password; it is not an offer after a login any more. Penn
  only: other schools get no capture, and `OnboardingView` builds the
  capture only for `CanvasInstallation.penn`. The legacy "offered" flag
  (`hasOfferedStayLoggedIn`) is no longer written, and
  `AppState.noteStayLoggedInOffered` has no production caller; the flag is
  kept because the login-is-missing inference at `init` still reads it.
  Before 2026-10-23 this was an opt-in sheet, shown after every
  interactive Penn login while no password was saved, with "not now" always
  available and nothing stored unless the student typed both fields and
  tapped save (the 2026-09-24 removal of the toggle, and the vault look of
  2026-10-18, belong to that design). The owner reversed it to remove the
  retyping and the consent tap, and the privacy promise that came with
  them; the trade-off is recorded in `docs/PRIVACY.md` ("Automatic Canvas
  reconnection"), `docs/appstore/REVIEW_NOTES.md` and the Traps entry about
  access tokens.
- **Where it lives.** `PennKeyLoginForm` (Kit, pure) recognizes the
  identity provider's form and knows how to fill it.
  `PennKeyCredentialStore` keeps the credentials in the Keychain,
  this-device-only, never synced; its `save` updates the existing item in
  place and falls back to adding one only when none exists, so a refused
  write keeps the previous credential instead of deleting it first.
  `PennKeyLoginCapture` (above) is the only reader of what the student
  typed, and it never goes beyond memory until a connect is verified.
- **How it's used.** When the visible reconnect pane or the background
  `CanvasSessionRenewer` hits an expired session, the fill happens through
  one seam. `LoginNavigationObserver` auto-fills and submits the IdP form
  in the visible pane. The renewer does the equivalent with one JavaScript
  submission of that same IdP credential form per attempt, never more than
  one. It never resubmits the SAML response form the browser posts back to
  Canvas afterward: that form is exactly what the login WebView's
  universal-link guard already has to rebuild by hand (see the Canvas
  Student trap below), and resubmitting it would double-POST it.
- **Failure handling.** One rejected password disables auto-login outright
  rather than retrying, so a typo or a changed password can't lock the
  PennKey account; Profile → accounts then shows "update password".
- **Duo's trust is renewed before it lapses (2026-11-21, blind; never on a
  phone).** Duo's remembered-device cookie lives 30 days from the last pass
  through Duo, and a daily user never passes through Duo again: the
  keepalive keeps Canvas alive, so no sign-in runs, so the trust expires
  unnoticed, and the first day away after that ends on a push nobody
  approves (Marco's phone, 2026-11-20/21: trust gone since the 2 November
  Duo test, 28 hours away, "duo needs you" for a day; Olisa never saw it
  only because he has not yet had a day away after his trust lapsed). So
  `AppState.renewDuoTrustIfDue` (from `settleAfterFetch`, foreground, Penn,
  `canAutoLoginSilently`) runs one hidden sign-in with
  `force_login=1` on the SAML start URL (`CanvasSessionRenewer.startURL(for:
  forceReauthentication:)`; without it Canvas lands on the dashboard and
  Duo is never reached) while the trust has under 5 days left and the
  session is alive (`shouldRenewDuoTrust`: never once the trust is gone,
  which would send a push for nothing; at most once a week,
  `duoTrustRenewalAttemptAtV1`, written only for an attempt that ran; outside
  the 10-minute credential spacing and the 60-minute failed-submission
  clock). The trust expiry is read from the remembered-device cookie alone
  (`duoTrustExpiry`, the `browsertrust` purpose tag; the old "latest Duo
  cookie" rule read a year-long cookie beside it and would never have
  fired). A forced attempt that ends on Duo or on the login page records
  its summary and latches nothing (no awaiting-Duo, no confirmed-dead, no
  stand-down, no landing count, `applyRenewalOutcome(forced:)`), because it
  ran over a live session and says nothing about it; `.renewed`,
  `.passwordRejected` and `.timedOut` are handled as for any attempt.
  Unproven until a phone runs it: whether Penn honours `force_login` by
  re-asking the password and re-issuing Duo's trust silently, and whether
  the live Canvas session survives a timed-out forced attempt.
  `-LHFRenewDuoTrustNow` (DEBUG) treats the trust as about to lapse for one
  launch; read "duo trust renewal: extended" or "unchanged" in
  `debugRenewalLogV1` afterwards.
- **Duo: the credential never reaches it; the app taps its buttons.**
  The stored credential only ever reaches the IdP's password field, never a
  Duo prompt. Since 2026-11-02, in a FOREGROUND attempt only, the hidden
  renewer injects `DuoPromptAutoTap` on `duosecurity.com` hosts: it taps
  "Yes, this is my device" / "Trust browser" (Duo's 30-day trust re-issue)
  and "Send me a push" (also through "Other options"), once per page load,
  and reports only the words `push` / `trusted`. It never reads or writes
  an input and never touches a passcode field. After a push the attempt
  waits up to 120 s, the status line says "approve the duo push on this
  phone", and approving it in Duo Mobile is the student's one tap. A push
  that nobody approves ends `.needsDuo` (latches `autoLoginAwaitingDuo`,
  the "duo needs you" line). A background attempt never taps push
  (`backgroundDuoStandDown` and `backgroundMayUseCredentials` unchanged).
  `-LHFForgetDuoTrust` (DEBUG) deletes Duo's cookies and the live Canvas
  session cookies from the hidden login store (the Keychain copy stays) and
  skips the session probes for that launch. Combined with
  `-LHFAgeCanvasSession`, the launch therefore performs a full PennKey +
  Duo re-login whose push the owner must approve.
- **When it runs (2026-11-02 spacing and keepalive).** Foreground
  attempts are spaced 90 s apart (`CanvasSessionRenewer.foregroundSpacing`);
  the one-hour `cooldown` gates the background slot only, which is what
  stops a background attempt from refusing the student's own open (the
  2026-11-01 banner). Every expired state retries on each foreground
  refresh (`shouldRetrySilentRenewal(expired:...)`; the old requirement for
  a latched verdict and the 10-minute post-timeout interval are gone). The
  foreground cap is 60 s (120 s once a push is sent; background stays 20 s)
  and the saved password may be resubmitted after 10 minutes in the
  foreground (`foregroundCredentialSpacing`) instead of six hours (the
  background keeps six). Keepalive: a foreground recompute probes
  (`shouldKeepAliveProbe`) when the newest Canvas session cookie was
  captured 12+ hours ago, and a background wake makes the same one GET at
  6+ hours, awaited before its fetches; an `.alive` answer re-stamps the
  cookies, which resets Canvas's one-day window, and a `.dead` answer from
  a wake starts no renewal. Push-spam guards: a latched Duo wait
  (`autoLoginAwaitingDuo`, dated by `autoLoginAwaitingDuoSinceV1`) no longer
  ends silent recovery for good; the foreground may try again once per cold
  open or once the latch is over 60 minutes old
  (`awaitingDuoRetryAllowed`), the background never. After a foreground
  attempt that submitted the password and did not end `.renewed`, the next
  foreground submission waits 60 minutes
  (`CanvasSessionRenewer.failedSubmissionSpacing`, persisted as
  `lastFailedCredentialSubmissionAtV1`), and the once-per-open try does not
  override it. A foreground `.renewed` or an alive probe clears the Duo
  latch, and "duo needs you" shows only over a session believed expired.
  Reaching a Duo host after submitting counts as a push sent (Duo often
  pushes by itself): the cap goes to 120 s at once, and the status line
  follows after 4 s so a remembered device never flashes it. The 24-hour rule itself (`load`, `isStale`,
  `isExpired`, `gatedOnLiveSession`) is untouched.
- **Duo SMS passcodes can autofill from Messages.** Since 2026-10-30 the
  login WebView injects `DuoPasscodeAutofill` (a `WKUserScript`, page
  world, all frames) that, on `duosecurity.com` hosts only, marks passcode
  inputs `autocomplete="one-time-code"` and `inputmode="numeric"`, so iOS
  offers the texted code above the keyboard. It sets attributes only,
  never reads a value; the code goes from Messages to Duo's page through
  iOS's own autofill. Unverified on a device (Known gaps).
- **When it runs.** Whenever the saved Canvas cookie is more than 24 hours
  past its last save (`SessionCookieStore.load`), on launch or on returning
  to the foreground, on a Grade Watcher 401, and, since `v8` (2026-10-09,
  blind), on each foreground refresh while the session is expired and
  `AppState.shouldRetrySilentRenewal` says the cooldown has passed, and on
  background wakes now that the crash below is fixed. **The 24-hour half of
  that is switched off on any phone whose saved cookie set holds a cookie
  with a real expiry date** (found on Marco's phone 2026-10-08; still
  unfixed on `v8` at 2026-10-23, `load` and `isExpired` being unchanged;
  see the analytics-cookie trap), where only a Grade Watcher 401 or the
  foreground retry on an expired session starts a renewal. A background
  renewal runs in `RenewalContext.background` with a 20 s budget and can
  only ever *help*: `.renewed` saves cookies, `.passwordRejected` still
  disables auto-login, and every other outcome changes nothing, so a
  hidden WebView stalled on Duo in the background cannot latch the
  session dead. In the foreground `.timedOut` never latches, a
  `.landedOnLoginPage` latches only on the second consecutive landing,
  and `.needsDuo` still latches, because a retry would push a Duo
  notification to the student's phone and only an interactive login can
  grant trust. Every outcome is written to `lastSilentRenewalSummaryV1`
  (outcome, time, context; never a URL or credential) and shown in
  Profile → accounts in plain words, with whether a password is saved
  (and whether Penn rejected it or Duo is waiting) and whether a live
  Duo cookie exists ("duo remembers this phone"; never a date, because
  the cookie seen on a device lives 399 days while Penn's remember window
  is about 30).
  The second blind round (2026-10-09, after a three-slice review of the
  first): every production trigger goes through
  `AppState.startSilentCanvasRenewal()`, which stores the task so the
  background wake can `awaitPendingSilentRenewal()` before telling iOS it
  is done, and `BGTask.expirationHandler` → `abortSilentRenewal()` tears
  the WebView down; the dashboard hides the reconnect banner while
  `isSilentRenewalInFlight`; a `.failed` navigation (offline, captive
  portal) is `.timedOut`, never a login landing
  (`CanvasSessionRenewer.failedNavigationOutcome`); the background's
  "Duo has asked" stand-down is its own persisted flag
  (`backgroundDuoStandDownV1`, lifted only by `.renewed`, an interactive
  login or a newly saved password); the renewer's hour cooldown is seeded
  from `lastSilentRenewalAttemptAtV1` (so `-LHFAgeCanvasSession` now also
  clears that key); and a token mint or Grade Watcher success resets the
  landing streak (`noteCanvasSessionProvenAlive`). The runbook for the
  device check is `docs/SIGNOUT_VERIFICATION.md`.
  Every successful pass through Duo re-issues Duo's 30-day
  `browsertrust` cookie, so a student who opens the app at least monthly
  should never see Duo again. Since `v8` the Canvas login pane's pre-login
  purge keeps that cookie (`CanvasInstallation.preLoginPurgeDomainHints`);
  before, every manual reconnect deleted it, which is the most likely
  reason students with a saved password still saw Duo and the banner
  (`docs/SIGNOUT_INVESTIGATION.md`). Disconnecting still purges Duo.
- **Removal.** Disconnecting Canvas deletes the saved password, and with it
  any captured pair still in memory (the pane's `onDisappear` finishes the
  capture).
- **Verified on a device, 2026-09-27, in the foreground.** On Marco's
  phone, with a real PennKey and Duo, `-LHFAgeCanvasSession` renewed in 8
  seconds, hands-free, and Duo re-issued its trust. Olisa's phone renewed
  the same way on its own that afternoon. A renewal during a *background*
  wake has never happened on any phone, because background wakes crash
  first.
- **Verified again on 2026-11-02 on `v9`, through Duo.** With the hidden
  store emptied of Duo trust and Canvas session (`-LHFForgetDuoTrust`),
  the renewer filled the password at +4 s, reached Duo at +9 s, was back
  on Penn at +13 s and on Canvas at +27 s; `canvasSessionConfirmedDeadV1`
  and the awaiting-Duo latch both read false afterwards. Two earlier runs
  that day failed for reasons outside the code: a stale build from another
  worktree was on the phone, and its own password submission four minutes
  earlier put v9's run inside the 10-minute credential spacing, so v9
  refused to type the password and parked on the form for 60 s. Always
  wait ten minutes between hidden-login tests.

## Traps that have already bitten

- **The chat said "I moved" and the plan never moved** (2026-11-27,
  Olisa's phone, the road build). The function log showed the model
  returned two moves, then one, from summer 2027 into spring 2028; the
  road did not change. Spring 2028 already held eight courses (several
  half-credit, 5.5 cu) and `DegreePlanMath.maxCoursesPerTerm` was 8, so
  `moving` returned the plan unchanged and `DegreeAdvisor.apply` counted
  the edit skipped, silently, under an answer the model had written
  before the phone tried anything. The cap is 12 rows now (load is judged
  in cu), and any skipped edit adds a line under the answer
  (`DegreeAdvisor.skippedNote`). The tell: `actions N` in the function log
  with no change card under the answer. The wrong fix is a smarter prompt:
  the model cannot know the phone's current plan shape better than the
  phone.
- **An id built by joining parts with a separator breaks the day one part
  contains the separator.** The planner's slot ids are
  `degreeId|blockId|ruleId`, and the phone split on the bar and took parts
  two and three. A real `StudentDegree.id` is school, degree, major and
  program joined by the same bar ("WU|BS|WUNG|…"), so on Olisa's phone
  (2026-11-27) nothing resolved: a whole plan sat in the table with no arc,
  no planned count and no "+N%", and the lines under each course were the
  server's words, which made it look half-working. Fifteen tests were green
  over it because every fixture used a one-word degree id ("d", "d1"). The
  tell: fit lines present, badges and arcs absent. The wrong fix is a new
  separator on the server (plans already stored stay unreadable); the phone
  matches against the keys the audit has (`slotIndex`). When a test fixture
  invents an id, copy the shape of a real one.
- **"Best case" written into the student's table read as the plan.** The
  planner's fallthrough chose `best` whenever nothing ordinary met the
  target, and `best` assumes every petition approved and a placement exam
  passed. The petition pair itself (a math course also filling a technical
  elective) came from one student's hand-made plan, not a Penn page. So the
  first plan a real student saw leaned on three things nobody had granted,
  and paired the two halves of a senior project from different sequences
  because each half was chosen alone. A planner's output is what the
  student will try to register for: draw only what is granted, list the
  rest as questions for the advisor, and let the answers come back as facts.
- **"Approve the duo push" with no push: Duo had already passed, and the
  status named the wrong wait.** Olisa's phone, 2026-11-27: the degree chat
  said "approve the duo push on this phone", no notification came, and he
  had nothing to do. `scripts/read-degree-log.sh` showed "duo reached", then
  "popup at weblogin.pennkey.upenn.edu", then the two-minute timeout logged
  as "duo not approved in time"; the renewal log showed Duo's trust cookie
  going from none to 29 days in the same seconds. Reaching Duo's host is not
  a push: a remembered device is handed straight back. The portal set the
  Duo status the moment the host appeared and never took it down, and the
  timeout blamed Duo because `duoReached` was true. The tells: no push on
  the phone, and a "popup at <a Penn host>" line after "duo reached". The
  wrong fixes: rewording the line, or waiting longer. The page the sign-in
  is stuck on has to be shown to the student (the sign-in page, under
  Degree), the Duo line has to wait and come down when the popup leaves Duo,
  and the log has to say what the page is. The degree log has no
  timestamps, which is why the renewal log's were needed to see the order.
- **A Duo push nobody asked for locks every later sign-in out for an
  hour, and the screen that caused it is not the one the student is on.**
  Read off Olisa's phone on 2026-11-26 with `scripts/read-degree-log.sh`:
  the degree chat said "couldn't read path@penn's audit for management
  (general)" three times. The portal log read "credential fill skipped:
  within budget / sign-in timed out" each time, and before them "duo not
  approved in time". `lastCredentialSubmissionAtV1` was 22:21:06 UTC, forty
  seconds before his chat message reached the server: opening the degree
  screen had started an automatic sign-in that typed the PennKey and sent a
  push while he was already in the chat sheet, which showed nothing. The
  unanswered push stamped the shared failed-submission clock
  (`lastFailedCredentialSubmissionAtV1`), so for an hour every fresh launch
  (each rebuild restarts the app and drops Penn's in-memory session) refused
  to type and gave up. The one success in between was a session still alive
  in the running app. Two guesses made before the log was read were wrong:
  that the Canvas renewer had spent the budget at launch (its last attempt
  was a day earlier), and that a second try would simply work. The wrong
  fixes: a longer Duo wait or a notification (still a push nobody asked
  for), and shortening the hour for automatic attempts. The rule is under
  Degree → "When it may type the PennKey, and Duo". The same log said Duo
  does not remember the phone ("no-trust-cookie"), which is why every
  sign-in cost a push; why is still unknown (Known gaps).
- **A branch stamped below the floor is locked out of its own build, and
  of the backend.** On 2026-11-26 Olisa rebuilt `degree-progress` onto his
  phone to try the new planner and got only "time for an update". Nothing
  was broken: 3.5.0 had shipped from `v11` and the `update-floor` workflow
  raised the floor to 3.5.0 on 2026-11-24, while this branch was still
  stamped 3.4.1 (20). The same number goes out as `X-Smooth-Version`, and
  `degree-advisor` calls `enforceMinimumVersion`, so even past the wall the
  planner would have answered 426. The fix is the stamp: `MARKETING_VERSION`
  in `project.yml` (two places) and `project.pbxproj` (four), set to the
  live version. The wrong fixes: tapping "update now", which installs the
  App Store copy over the Debug build (same bundle id) and takes degree
  progress off the phone; pausing or lowering the floor for one phone, which
  lets every student back onto old builds; and a DEBUG bypass of the gate,
  which the 426 would defeat anyway. Expect it again after every release
  until this branch is merged into the line: check the manifest first when a
  dev build shows the wall.
- **A petition the planner offered was one the school's page refuses in
  so many words.** `policy.ts` listed "a Wharton flex fundamental counted
  toward the concentration" as something an advisor sometimes approves,
  and the hand-made best case of 2026-11-16 leaned on it. Wharton's own
  pages for both categories say the courses "may not be counted toward any
  other requirement" and "(no petitions will be considered)" (read
  2026-11-26). Penn's template says the same in data: Business
  Fundamentals shares only with minors. The rule had come from one
  conversation about one student, and the research that followed quoted
  search summaries, which a cloud session cannot check (67 of 105 rules).
  The wrong fix is a longer hand-written list. A sharing rule comes from
  the program's template (`penn-data`), a limit from a page a runner has
  read (`verify-rules.mjs`, `RULES.md` status VERIFIED (page)), and a
  petition is offered only when no page refuses it.
- **A block id in Penn's templates is not one block.** The first pack
  build kept one copy per `Req_id` and counted 222 "conflicts": a template
  is the audit resolved for its own program, so the Bachelor of Arts
  degree block carries 32, 33, 34, 36 or 40 cu under one id, a major block
  is resolved for its concentration, and the sector blocks say which
  sector the major fulfils. Keeping the first copy would have handed most
  College programs another program's numbers. Packs are per program. The
  tell was the conflict count itself: 36 ids varied, far too many for
  noise.

- **A planner row for a plain assignment has no `plannable.assignment_id`;
  its id is `plannable_id`** (2026-11-22, the hostile test pass,
  `docs/TEST_SWEEPER_SIGNIN_2026-11-22.md` H1). `SubmissionRead.verdicts`,
  the one function the last-hour poll, the push wake and the force-quit
  extension all read Canvas's planner through, keyed a read on
  `plannable.assignment_id` alone, which is a quiz's or a graded discussion's
  pointer to the assignment that backs it. The full structured run
  (`CanvasStructuredSourcesReconciler`) had always keyed an `assignment` row
  by `plannable_id`. So a problem set handed in inside the last hour was read
  every minute, produced no read, counted nothing, and the alarm would have
  rung; only the grades fetch, under its 15-minute throttle, could cancel. It
  sat under 4,375 green tests because every planner fixture, for assignments
  too, put `assignment_id` inside `plannable`. `SubmissionRead.canvasAssignmentID(of:)`
  now resolves the id the reconciler's way, and the new fixtures use Canvas's
  own shape. The wrong fix is reading `plannable_id` for every type: a quiz's
  is a quiz id, another id space (the reconciler's own comment). The lesson
  about fixtures: when two readers of one payload exist, feed the new one the
  old one's fixtures, not fixtures written from the new one's assumptions.
- **The 2026-11-22 test pass's high finding: a plain assignment's planner
  row was never read** (`docs/TEST_SWEEPER_SIGNIN_2026-11-22.md` H1, fixed
  on the line). `SubmissionRead.verdicts` keyed a read on
  `plannable.assignment_id`, which only a quiz or graded discussion carries;
  a plain assignment is `plannable_type == "assignment"` with its id in
  `plannable_id`. So the last-hour poll, the push wake and the force-quit
  extension read the window every minute and cancelled nothing for a
  problem set; only the 15-minute grades fetch could. Every fixture had put
  `assignment_id` on assignments too, which is why 4,375 tests were green
  over it. The tell: `polls` rising in `sweeperCountsV1` with no
  `cancelledAtObservation.poll` after a real submission. The same pass found
  the push wake's own gate reading only the clock-gated jar (M2, fixed the
  same night: it now asks `AutoSyncCoordinator.canvasCookies`, which warms
  the store first, M1).
- **A non-default `WKWebsiteDataStore` answers an empty cookie jar in a cold
  process until a web view is attached to it** (2026-11-22, Marco's phone).
  `refreshDuoRememberSummary` asked `LoginDataStores.canvas.httpCookieStore`
  for all cookies at launch and got none, while the jar on disk (read off
  the phone with `devicectl`) held Duo's remembered-device cookie an hour
  old. WebKit loads an identifier store's jar into its network process
  lazily, when a web view first uses the store; the hidden renewer creates
  one only during an attempt, so every read made before an attempt was
  empty: the Duo trust renewal refused with "no-trust-cookie" three builds
  running, and Profile's "duo remembers this phone" line (DEBUG) has been
  reading "no remembered-device cookie" in every cold process since
  2026-09. `LoginDataStores.warmCanvasStore()` now attaches a hidden,
  never-loaded web view once per process before the read. The tells: a
  count of zero where the on-disk jar is not empty, and a value that is
  right only after a sign-in ran in the same process. The wrong fix is
  reading the binary jar file directly: WebKit owns it.
- **An unknown read is not an unsubmitted one, and neither arms or disarms
  anything** (2026-11-18, named when the Sweeper's reads got faster). The
  planner answers a page or less for a two-hour window, so an item missing
  from a truncated or rate-limited page, a 401 after the session lapsed, a
  403 under Canvas's leaky bucket, or a timed-out GET all look, to code that
  diffs sets, like "not submitted"; and a page that lists the item without a
  `submissions` object looks like nothing. `SubmissionRead.verdict` makes the
  three answers distinct and `cancels` is true for `.submitted` alone;
  `applyPlannerWindow` applies nothing when `completed`, `rateLimited` or
  `sessionExpired` say the page cannot be trusted, and counts
  `readsUnknown`. The wrong fixes, both tempting once a poll runs every
  minute: treating a missing item as unsubmitted (which would re-arm an
  alarm a swipe took back) or treating a 403 as submitted (which would
  silence a real deadline). A snapshotted "has a Canvas id" flag defaulting
  to false was the same trap from the other side: every `DashItem` built
  without it went quiet (Marco's rule forbids silence by accident), so the
  quiet rule reads the assignment itself.
- **A fixed 30-minute expiry on a chunked upload threw away a finished
  upload** (2026-11-12, Marco's PHYS 0151 Worksheet 10.1 from a Claude cloud
  session; fixed on `claude/agent-debug-998a30`, Deno 902, **live since
  2026-11-16 02:48 UTC as `mcp` v16**, at Marco's "Yes, deploy" with a token
  from his own Supabase account).
  `agent_uploads.expires_at` was stamped once at `begin_file_upload`, and
  `UploadService.live()` deleted the row and every chunk on the first call
  after it. The sandbox's egress proxy refuses `supabase.co` (a `CONNECT`
  403, nothing we can change), so Claude typed five 22,000-character base64
  chunks; all five landed (`missing: []`), and `finish_file_upload` itself
  answered "expired". Now each accepted chunk moves `expires_at` to now plus
  30 minutes, two hours after `begin` at most (`UPLOAD_MAX_LIFE_MS`), and the
  message says "expired with N of M chunks received". The wrong fix is a
  longer fixed window. The deeper lesson is in the tool text: a document the
  model *wrote* should be a `text` draft in Markdown, which the phone already
  renders into a PDF when Canvas wants a file; `propose_submission` and
  `begin_file_upload` now say so, because Claude did not know and compiled
  LaTeX to a PDF instead. Also seen that day: the Management token in
  `~/lhf-bench/supabase.token` answers 401 on a plain project listing, so no
  log was read and nothing can be deployed from this Mac until a new token
  replaces it.
- **Supabase's gateway rewrites `x-forwarded-for`, so behind a proxy every
  caller is the proxy** (2026-11-11, `docs/V11_TEST_BACKEND_2026-11-11.md`).
  `agent-auth` limits `/authorize` and `/register` "per ip" from the first
  `x-forwarded-for` entry, and the connector front copies the header
  through, which looked like per student. Measured: a spoofed value sent
  straight to `supabase.co` is replaced by the caller's real address (good),
  and every request through the front lands in one bucket keyed by Vercel's
  egress address, whatever the client sent. So the school shared 60 sign-ins
  an hour. The fix is a header of our own with a shared secret
  (`x-smooth-client-ip`, `x-smooth-front-secret`, `LHF_FRONT_CLIENT_IP_SECRET`).
  The wrong fix is trusting any client-visible header without the secret:
  a direct caller of `supabase.co` would pick a fresh bucket per request. To
  check which address a limit counts, hash the address and look for
  `<route>:<sha256>` in `agent_rate_limits`.
- **A Storage signed upload URL outlives what it was for** (2026-11-11). It
  lives about two hours and cannot be revoked; the upload behind it ends at
  finish, at a replacing begin or after 30 minutes. A late PUT answered 200
  and left `<user>/uploads/<id>/<name>` with no row, and the opt-out, which
  removed staged objects by row, never saw it. Clean a prefix by listing
  it, never by the rows that should name it. A shorter URL is not a fix
  (supabase-js fixes its validity, and any length leaves a window).
- **A function that bundles `_shared/` code is stale until it is deployed
  itself** (2026-11-11). The agent half of account deletion lives in
  `_shared/db.ts` and `_shared/agentDrafts.ts`, but `deploy-agent.mjs`
  deployed only the three agent functions, so production `delete-account`
  stayed at v13 of 2026-10-22 and deleted no draft file. Read the functions'
  versions (`GET /v1/projects/<ref>/functions`) against the dates of the
  shared code they import before trusting a claim that production does
  something.
- **A switch-off that races a network call in flight** (found 2026-11-11 by
  the v11 test pass, read from the code, never seen on a phone). Turning
  the agent connection off (or disconnecting Canvas) sends `delete` while a
  snapshot `put` may still be in flight; a put replaces the server's row
  whole, so if it lands second the work list is back on the server after
  the student was told it was deleted (the agents are revoked either way).
  Likewise the drafts pass re-checked the opt-in only after `listDrafts`,
  then awaited the outcome reports and applied the list, which could put
  back drafts, the cache and notices the opt-out had just cleared. Now the
  snapshot pass deletes again when it finds the opt-in off after its put,
  and the drafts pass checks again right before applying. Both passes'
  gates are one pure rule, `AgentPassRules.shouldStart`, pinned with a fixed
  clock. The wrong fix is making the switch wait for the pass: it must
  answer at once.

- **Field-by-field leniency is undone one level up by a plain array**
  (found 2026-11-11 by the v11 test pass, `docs/V11_TEST_PHONE_2026-11-11.md`).
  `AgentDraft` decodes every optional field with `try?`, but the drafts
  list decoded as `[AgentDraft]`, so one element with no `id` (or an id that
  is a number, or a value that is not an object) threw for the whole array,
  the pass's `try?` turned that into "no drafts", and the outcome reports
  the pass re-sends were skipped too. Nothing on the phone said why. Now
  `AgentDraftList` decodes element by element. The wrong fix is making `id`
  optional: a draft with no id cannot be matched to an attempt record.

- **A view's `.task` cancelling the course-material sync read as "manifest
  failed"** (2026-11-10, diagnosed by the backend session, blind fix). The
  server logged Marco's manifest calls as 200 in 4.4 s; the phone recorded
  "manifest failed · partial 5 · pages 5". The chain runs from
  `ContentView`'s `.task`, SwiftUI cancels that task when the scene changes,
  and a cancelled task cancels the URLSession requests it awaits, which
  `BackendClient.send` maps to `.transport`. `refreshCourseKnowledge` now
  runs the work in one task held in `AppState.pendingCourseKnowledgeSync`
  that later callers join (the `startSilentCanvasRenewal` pattern), and the
  summary says `manifest failed (cancelled | transport | http N | decoding
  (<path>))`. The wrong fix is a retry inside the same cancelled task.
  **Proven on Marco's phone on 2026-11-10 at 13:15 US Eastern**, the first
  open of the merged build: `manifest ok · uploaded 45` after days of
  `manifest failed`, and the assignment-PDF pass then ran for the first
  time: `planned 9 · fetched 9 · pooled 8 · skipped 1` (PHYS 0151: Problem
  Set 7, HW6 and HW7 with their numerical solutions, two tables, two
  worksheets); `get_assignment` for Problem Set 7 returned the full problem
  text through the agent connection a minute later.
- **"manifest failed" on the phone can be a 200 on the server, and the
  Management API's logs moved** (2026-11-10). Marco's summary said the
  manifest failed for days, which reads as a `sync` bug. The function log
  said 200 both times, and the same request replayed by a throwaway user
  decoded cleanly, so the phone gave up on its own (most likely a cancelled
  task; `docs/MANIFEST_FAILURE_2026-11-10.md`). The wrong fix is changing
  `sync`, or retrying the manifest (a cancelled task cancels the retry). To
  read the logs: `GET /v1/projects/<ref>/analytics/endpoints/logs` with
  `select … from logs where source = 'function_edge_logs'` (or
  `'function_logs'`), fields through `log_attributes['response.status_code']`
  and the like, never `select *`, with `iso_timestamp_start` and `_end`.
  `from function_edge_logs` answers "Table does not exist", which cost three
  queries. `response.headers.content_length` is the compressed size.
- **A deleted draft file still downloads through a signed URL handed out
  earlier** (2026-11-10, found by `agent-e2e.mjs`). After a draft moved to
  submitted, its object was gone from `storage.objects` and `file_path` was
  cleared, yet the same signed URL (even with an extra query parameter)
  answered 200 for 20 s more, and 400 only after its 120-second life ended.
  The deletion is right; Storage's edge serves an issued URL until it
  expires. The wrong fixes are "the remove failed, retry it" (it did not
  fail) and asserting the URL dies at once in a probe. The real bound is the
  URL's life, which is why it is 120 seconds and why PROTOCOL.md says so.

- **Supabase's runtime strips `/functions/v1` from the path it hands a
  function, so a root derived from the request path is wrong for every
  browser** (2026-11-09, the first claude.ai sign-in). `agent-auth` built
  its nonce cookie's `Path` and the authorize page's status URL from
  `url.pathname` up to `agent-auth`, which inside the runtime is
  `/agent-auth`, while the browser sat at
  `<front>/functions/v1/agent-auth/authorize`. The page polled
  `/agent-auth/status` on the front (a 404 there) with a cookie scoped to
  a path it never visited; Marco approved twice on his phone (two
  `approved` rows, `auth_code_hash` null) and the page never moved. The
  dev tunnel and the handler tests both used the full public path and hid
  it. Fixed by deriving the root from `LHF_AGENT_PUBLIC_BASE`'s path, which
  is what every caller sees; deployed alone as `agent-auth` v3 from a
  scratch worktree at the deployed commit, so the undeployed hardening did
  not ride along. The wrong fix is a path rewrite in the front: a direct
  caller of `supabase.co` would still get the stripped root. The tell: an
  approval that lands in the table while `status?go=1` never does.
- **Supabase's gateway serves an Edge Function's HTML as `text/plain` with
  a sandbox CSP** (2026-11-08, the first production probe of `agent-auth`).
  The function sends `Content-Type: text/html; charset=utf-8` and its own
  CSP; what `<ref>.supabase.co` returns is `content-type: text/plain`,
  `content-security-policy: default-src 'none'; sandbox` and `nosniff`,
  so a browser shows the authorize page as source. The dev tunnel never
  showed it because it never went through that gateway, and the Deno tests
  cannot see it. It is Supabase's anti-phishing rule for their own domain,
  not a bug of ours, and custom headers pass through untouched, so
  `agent-auth` also sends `X-Smooth-Content-Type` and `X-Smooth-CSP` and the
  connector front restores the real headers on `/agent-auth` responses
  (never on `/mcp`). The wrong fixes: serving the page from the front
  itself (two copies of the page to keep equal) or sniffing the body for
  `<!doctype html>` (the marker is explicit and costs nothing).
- **A card's swipe `DragGesture` attached with `.gesture` steals the
  scroll** (2026-11-10, Marco: "if you're clicking on an assignment and
  you try to scroll, it's buggy"). `AssignmentCardView` and `DoneView`
  put `DragGesture(minimumDistance: 18)` on every card inside the
  dashboard's `ScrollView`. Their `onChanged` returned early for vertical
  movement, which looked like "vertical belongs to the ScrollView", but
  the gesture had already claimed the touch, so a scroll that began on a
  card stuck or stuttered, and an opened card covers most of the screen.
  Fixed with `.simultaneousGesture` plus a direction decided once per drag
  (`CompletionSwipe.Axis`), so the scroll always gets the touch and a
  drifting scroll never moves the card. The wrong fix is a bigger
  `minimumDistance`: it only delays the theft and makes the swipe late.

- **A cap per key is not a cap when the caller chooses the key.** The
  install count (2026-11-22) limited one network to a number of counts per
  host per day, and separately capped the distinct hosts it would store at
  2,000. Each new host was a fresh bucket, so one phone could have filled
  all 2,000 slots with invented names in a minute, after which no real new
  school could ever be counted. Found in my own review of the builder's
  diff before any test or deploy. The same shape came back from the
  security reviewer an hour later through a different key: the bucket
  hashed the whole IPv6 address, and one /64 is 2^64 keys. The fixes close
  the key space instead of counting inside it: only hosts from the app's
  own school catalog are stored, and an IPv6 address is reduced to its /64
  before hashing. The wrong fix is a bigger or smaller number. When a
  limit is keyed on something the request supplies, ask how many distinct
  keys one caller can make. Pair of it: the salted marks were pruned only
  on a counted write, so a quiet week kept old salts beside their hashes,
  which is enough to recover addresses by trying all of IPv4; deletion
  that depends on traffic of one kind has to run on the other kinds too.
- **A strict check on a value that was trimmed first is not strict.** The
  founder routes refuse any id that is not plain digits
  (`/^[1-9][0-9]{0,9}$/`), a rule added on 2026-11-11 after `-1` and `1e3`
  were coerced into row 1. On 2026-11-18 the verifier posted `id="1 "` to
  the new `capture-delete` and a row was deleted: `form()` trims every
  value on the way in, so the check saw `"1"`. The same was true of every
  older founder action. Ids are now checked against the raw, untrimmed
  value (`rawId` in `smooth-ambassadors/worker/ambassadors.js`), and text
  fields keep their trimming. The wrong fix is adding `\s*` to the pattern
  or dropping the trim for everything: the first makes the check agree with
  the bug, the second changes what a pasted feedback box stores. When a
  rule is about what was sent, apply it to what was sent.
- **A count and then an insert is not a limit.** Poster ideas
  (2026-11-11) were capped at five a day per ambassador by reading the
  count and inserting if it was under five. The verifier sent twenty at
  once from one code and seventeen were stored: every request read the
  same count before any of them wrote. With pictures near 600 KB each that
  is how one leaked code fills a small database. The limit now lives
  inside the insert (`INSERT ... SELECT ... WHERE (SELECT COUNT(*) ...) <
  5`, `addIdea` in `smooth-ambassadors/worker/data.js`), which D1 runs as
  one statement, and the handler answers 429 when it wrote nothing. The
  count is still read first, but only to pick the right words. The wrong
  fix is a lock or a retry loop in the Worker: there is no shared memory
  between isolates to lock. The same shape is why the facts budget in
  `claim_fact_extraction` is documented as able to overshoot.
- **A private page link reused as the base of public links is not
  private.** The ambassador system (2026-11-09) gave each ambassador one
  unguessable token: `/a/{token}` was the private page and the app's
  sign-in code, and the share links (`/a/{token}/s/{channel}`, pasted into
  fizz, sidechat and group chats) and the sticker QR codes
  (`/a/{token}/p/{design}`) were built on the same token. Anyone who saw a
  post or scanned a sticker could cut the path back to `/a/{token}` and
  read the page, pull `plan.json`, send feedback as that person, pause
  their reminders, or sign in to the app as them. Found on 2026-11-10 by
  the verifier agent reading the built Sites artifact, before anything was
  deployed or printed; my own tests had only ever asked whether an
  unknown token was refused. Fixed with a second, public id: `ref` in the
  `ambassadors` table, `/r/{ref}/s/...` and `/r/{ref}/p/...`, the two
  `/a/{token}` link routes removed, and a test that the token appears in
  no post text and on no sticker page. The wrong fixes: hashing the token
  into the link (the page would then accept the hash or need a lookup,
  which is a second id done badly), and a note telling ambassadors not to
  share the link, when sharing it is the job. The rule: before a
  credential goes into a URL, list every place that URL is shown, and if
  one of them is public, it needs its own id.
- **`cur` on the Path@Penn record is a history, not the student's current
  degrees** (2026-11-10, the first build on a phone). The capture that
  designed the rewrite printed only the *shape* of `cur` (key names and
  string lengths of the first entry), so nobody saw that every term's holder
  repeats every curriculum the student has ever had: the owner's latest term
  held a pre-college non-degree entry, the major he was admitted to (twice,
  with two different end terms), the major he switched to, a fragment with
  no major carrying only a concentration code, and a second school's
  program. An entry that is over carries `end_term`; a live one has none.
  The script took all of them, in Penn's order, so the screen opened on a
  major he had left and offered a "non degree" chip that could only fail.
  The tells: more chips than the student has degrees, the same major twice,
  and a chip that answers "couldn't read path@penn". The wrong fixes are
  filters on names (drop "non degree", prefer the entry that says computer
  science); the rule is the end term. The lesson about captures: a shape
  with the values hidden hides the counts too, so print how many entries
  there are and which keys are sometimes absent, even when the values must
  stay private.
- **Someone else's client is not the system: the degree feature was built
  against a host no Penn student's browser ever reaches** (2026-11-09 to
  11-10). The first build read Penn Labs' open-source Degree Works client and
  another school's command-line tool and took their host, JWT cookies and
  `/api/audit` shapes as Penn's. They compiled, passed 64 tests and described
  nothing a student sees: Olisa's capture of his own session showed that
  `courses.upenn.edu` serves the advising page and proxies the audit
  (`page=dgw-server`), that sign-in is a 32-character token held in the
  page's memory and sent in each POST body, and that the response is
  CourseLeaf's own translation of the audit, not Degree Works' JSON. The
  tell was in the first screenshot: the request's `Cookie` header held only
  analytics and Cloudflare cookies. The wrong fix would have been correcting
  the constants; the design was wrong, so the Degree Works reader, client,
  token store and decoder were deleted, and the app now runs Penn's page and
  calls the page's own functions. Two lessons: capture the real traffic
  before writing a client (twenty minutes in a browser's developer tools
  settled what a day of reading could not), and a recorder injected after
  the page has loaded sees nothing when the page reuses what it already
  fetched, so read the page's script and the Network tab instead of hooking
  `XMLHttpRequest`.

- **"Unextracted" in SQL is not "pending", and the index's cap must look at
  now, not at the oldest date** (2026-11-05). After the round-4 deploy a
  count of PHYS 0151 documents with no `course_fact_extractions` row at
  their hash said 44, and the hand trigger answered `attempted 0 …
  remaining 0`: all 44 were `assignment` rows, which `FACT_ELIGIBLE_KINDS`
  skips because the description is already structured data. Only eligible
  kinds are ever pending, so a "nothing to extract" answer on a course
  full of old assignments is correct, and the only way to see a prompt
  change live is to wait for a new announcement or Ed post. Separately,
  `buildItemIndex` sorted oldest-due first and cut at 200, so a recycled
  site's 2025 rows could push the current weeks out of the model's view;
  it now orders by distance from now, undated last. The wrong fix would
  have been raising the cap: the prompt has a 12,000-character document
  cap for a reason, and a bigger index is the stale half of it.
- **A Canvas module completion is only "done" for some requirement types**
  (2026-11-05). `completion_requirement.completed == true` on a
  `must_view` item means the student opened it, and the reconciler
  counted every `true` as a completion, so opening an assignment in
  Canvas marked it done in Smooth. Only `must_submit`, `must_mark_done`,
  `min_score` and `must_contribute` complete a card now. Pair of it: a
  Canvas-derived completion had no way back (`structuredCompletedItemIDs`
  only grew, and `markActive` did not touch it), so a swipe back to
  active was re-completed on the next rebuild. The student's "mark
  active" now records an override; a Canvas un-tick retires the id only
  after a run that read the planner, the missing list and that course's
  modules in full, for a row inside the planner window. The wrong fix:
  replacing the set with each run's result, which drops ids on every
  partial read.
- **Deleting server-side facts does not retract them from a phone, and a
  rejection must be a verdict on the key, not on the row** (2026-11-05).
  A fact's id on the phone is documentID+seq, so clearing `course_facts`
  and re-extracting gives every phone a second copy at new seqs (this is
  why round 4 was deployed without re-extracting PHYS 0151). And a
  student's `undo` used to reject one fact id, so a typo edit to the post
  (new hash, old facts pruned), a second post saying the same thing, or a
  re-extraction re-applied the cancel. A rejection now suppresses every
  fact with the same (course, type, target) whose `postedAt` is not later,
  and pruning keeps rejected rows. Retry of a finished extraction was the
  server-side door to the same duplication: delete, insert and update were
  three statements, so a run that died after the insert was retried five
  minutes later with new seqs; `finish_fact_extraction` does the three in
  one transaction (migration `20261105090000`).
- **A network secret saved on the functions host strips every client
  Authorization header from the cloud sessions** (2026-11-05). The canary
  probe needs two headers: `x-lhf-probe-secret` (the gate) and
  `Authorization: Bearer <anonymous JWT>` (the function's own sign-in).
  Saving the probe secret as an environment network secret for
  `ynetfjixexksxqrrkwsg.supabase.co` opened the gate and then every call
  to that host, the probe's and a plain `curl` to `/auth/v1/user`,
  answered as if no Authorization had been sent (`no_authorization` for a
  fresh valid JWT and for a bogus one alike). The proxy that injects the
  credential drops the client's own Authorization on that host; the
  proxy README says nothing about it. The deploy session of 2026-11-02
  probed fine on the same environment because no such secret existed
  then. Fix: the probe runs on a GitHub runner (`ask-probe.yml`), where
  the secret is a repository secret and nothing sits between the script
  and Supabase; and the environment secret should be removed. The wrong
  fix is a second credential for Authorization: the JWT changes per
  anonymous user.

- **A Supabase management token starts with `sbp_` and comes from
  supabase.com/dashboard/account/tokens, not from the project's API keys
  page.** The facts deploy (2026-11-05) lost two attempts to this. The first
  token string was corrupted in transit and the Management API answered HTTP
  401 "Invalid access token". The second was a project *publishable* key
  (`sb_publishable_...`), which is a different credential for a different
  API, and answered 401 "JWT could not be decoded". A flat 401 means the
  string itself is wrong: a valid token from an account outside the
  organisation would list no project rather than fail. The token now lives in
  `~/lhf-bench/supabase.token` (mode 600), which
  `backend/scripts/deploy-function.mjs` reads. The wrong fix is to keep
  retrying or to widen the account's access; look at the prefix first, and
  never paste the string into a chat, a log or a doc.

- **A new SwiftData model goes in its own store file, never in the ledger's
  schema** (decided 2026-11-04 for `AppliedFact`). Adding `StoredAppliedFact`
  to `LedgerSchemaV1` looks like the natural home ("the ledger is where
  per-item state lives") and the wrong fix is to do it and write a
  `LedgerSchemaV2` migration. The ledger's migration path has never opened a
  real pre-existing on-disk store (Known gaps), failure there is a silent
  fallback to an empty ledger, and the widget opens `Assignments.store` with
  its own one-entity container that would then disagree with the app about
  the file. A facts feature must not be able to put the student's record at
  risk. `AppliedFactStore` is a file of its own (`AppliedFacts.store`) with
  its own versioned schema, the `GradeHistoryStore` pattern; the cost of the
  separate file is nothing. The same reasoning kept `FactItem` as a plain
  value the engine reads rather than a new ledger column.
- **Canvas-derived completions, dismissals and dates are not student edits**
  (decided 2026-11-04). The tempting fix for "Canvas says this is done" is
  `setCompleted`, and for "the section's date is Nov 8" is a write into
  `dueDateEdits`. Both are wrong. `userCompleted` and `dueDateEdits`
  carry no provenance, `dueDateEdits` is synced between devices and pruned by
  id family, and a later sync could not tell Canvas's value from the
  student's choice; a Canvas-written entry would ship to their other devices as if they had
  chosen it. `AppState+StructuredSources.swift` keeps additive
  sets (`structuredCompletedItemIDsV1`, `structuredDismissedItemIDsV1`) and
  a map (`structuredDueOverridesV1`) in `UserDefaults.lhf`, read when the
  pool is built; the student's tick, un-tick and edit stay theirs and win by
  construction (`effectiveDueDate` reads the edit first). Likewise
  `applySubmissionState` is a full replace and is the wrong tool for an
  additive signal.
- **Pooled assignment text carried the student's own submission state.**
  `CanvasCourseContentClient` wrote a "Status: submitted | not submitted"
  line into the assignment document it uploads to the shared pool, so one
  student's submission state reached every classmate's copy. Found
  2026-11-04 while wiring facts, and removed there (the assignment-document
  test now asserts the pooled text has no "Status:" line). Already-pooled
  documents keep the old text until their next revision. This is the area
  Olisa owns; it was landed and flagged rather than parked because it is a
  privacy fix to a rule `docs/PRIVACY.md` states.
- **The 24-hour clock said signed out while Canvas said yes, and a
  background attempt had spent the hour the foreground needed.** Read off
  Marco's phone on 2026-11-01, on the App Store 3.4.0 (17): the "needs a
  refresh" banner over a cookie set Canvas still accepted. The saved
  `canvas_session` was a day past its last save, so `isExpired` read true
  and `canvasSessionExpired` went true with no server round trip. At 12:25
  a background wake had run a 20-second renewal attempt and recorded
  `landedOnLoginPage`; that timestamp seeded the one renewer cooldown
  shared by both contexts, so the open inside the hour got
  `.notAttempted`, nothing was in flight, and `ContentView` showed the
  banner at once. The launch grade fetch then succeeded, Canvas rotated
  the cookie, and the banner cleared by itself (the "sometimes clears"
  report of 2026-10-08). The tells: `lastSilentRenewalSummaryV1` ending in
  "background" with `lastSilentRenewalAttemptAtV1` under an hour old,
  `confirmedDead` and `awaitingDuo` both false, and a fresh `capturedAt` on
  `canvas_session` minutes later with the renewal summary unchanged.
  Fixed on `v9` (`docs/SIGNOUT_2026-11-01.md`): when the clock is the only
  reason, `refreshCanvasSessionExpiredState` leaves the flag alone and
  asks `GET /api/v1/users/self` with the folded jar including the
  clock-stale saved cookie (`SessionCookieStore.loadIncludingClockStale`,
  probe-only); `.alive` re-stamps the Canvas session cookies, `.dead`
  proceeds as before, `.unknown` changes nothing. Background and
  foreground attempts gate on separate persisted slots
  (`lastBackgroundSilentRenewalAttemptAtV1`), a background timeout is
  `.timedOut` on any host, and the banner needs a verdict (confirmed dead,
  login missing, a rejected password, Duo waiting, a failed foreground
  attempt, or a dead probe). The wrong fixes: raising 24 hours (the rule
  is Olisa's proven trigger and stays byte for byte), or dropping the
  clock for the server alone (the `fac110d` trap). Canvas's own cookie
  lives one day from the last request (`session_store.rb`,
  `expire_after ||= 1.day`), so a daily user's grade fetch keeps it alive;
  the rule trips exactly after a day away, when the session is often fine.
  Proven on Marco's phone 2026-11-02: an aged launch logged `session
  probe: alive, re-stamped 1 cookies` one second in, with no banner. Note
  for the next device check: `-LHFAgeCanvasSession` clears both cooldown
  slots before `init`'s one-time slot migration runs, so that launch can
  never show the migration; read the plist after an ordinary launch.

- **Two `swift test` runs at once share one scratch defaults domain, and a
  run killed half-way poisons the next one.** Under the test runner
  `UserDefaults.lhf` lands in the `swiftpm-testing-helper` domain on the
  Mac, one domain for every worktree. On 2026-10-27 seven worktrees were
  testing at once; a usage-limit cutoff killed several runs mid-suite,
  and from then on `ProfileTabTests` and `SyllabusExamDashboardTests`
  failed in a third worktree, in isolation, with another suite's course
  preferences (`ADDU 1200`, `SYLDASH 96xx`) and a flipped announcement
  switch left behind. The in-process guards (scratch suites, backup and
  restore) cannot see another process. The tells: a failure naming a
  course code from a different test file, and `defaults read
  swiftpm-testing-helper coursePreferences` showing fixture names. Fix:
  wait until `pgrep -f LowHangingFruitKitPackageTests` is empty, run
  `defaults delete swiftpm-testing-helper`, then test again; and never
  trust a full run that overlapped another worktree's. The wrong fix is
  editing the failing test to tolerate the leak.
- **A persisted "onboarding not done" flag is a lock-out, not a
  navigation state.** `restartOnboarding(for: .canvas)` used to write
  `hasCompletedOnboarding = false` to disk so `RootView` would show the
  sign-in walk, and the walk's Canvas step had only a back chevron to
  the school picker. A student who tapped "reconnect canvas" with no
  signal, without their Duo phone, or who force-quit mid-login woke up
  on the first-run walk on every relaunch, their ledger intact but
  unreachable. Four auditors found it independently on 2026-10-25
  (hardening plan A2). Since 2026-10-27 a reconnect from the banner,
  Profile → accounts or the grades screen is a memory-only
  `isReconnecting` cover over the dashboard (`fullScreenCover` on iOS, a
  sheet on macOS) with an xmark close on every step, and a force-quit
  lands on the dashboard; only "start over" (`.full`) still clears the
  flag, and preview mode still takes the old root swap. The wrong fixes:
  a skip on the first-run Canvas step, which must stay required, and
  removing the preview link, which is App Review's only way in. Two
  tells for next time: a flag another launch reads must never be
  written to express where the UI is right now; and a cover that keeps
  the dashboard mounted must re-run whatever the old root swap re-ran on
  remount (here `refreshSessionSourcesAtLaunch`, from
  `.onChange(of: isReconnecting)`), or the reconnect looks done and
  nothing refreshes until the next five-minute tick.
- **A slug built from outside names is not a unique key, and
  `Dictionary(uniqueKeysWithValues:)` turns the first collision into a
  crash.** `GradeCategoryMapBuilder.mirroringCanvas` gave every Canvas
  assignment group the id `"map:" + slug(name)`, where the slug is the
  lowercased alphanumeric runs of the name, and `GradeEngine` keyed
  `Dictionary(uniqueKeysWithValues:)` on it. Two groups named "Homework"
  and "homework", or "Quiz (EC)" and "Quiz - EC", or the two
  "Assignments" groups a Canvas course copy leaves behind, share an id,
  and the dictionary traps. The automatic sync runs the grade fetch at
  launch for every selected course, in Release, with the grades UI
  hidden, and `recordHistory → breakdown` runs the engine on the result:
  so the app died a few seconds after every open, for every student in
  such a course, with nothing on screen and no way to reinstall out of
  it. It shipped in every build since Grade Watcher existed and was
  found by the 2026-10-25 audit the day before the 2026-10-26 launch made
  it visible (`docs/LAUNCH_CRASH_2026-10-26.md`). The tells: a crash
  that follows the dashboard by a few seconds, is per course rather than
  per phone, and survives a reinstall. Two wrong fixes: dropping one of
  the colliding groups (its weight and items vanish from the grade,
  silently), and changing the id scheme for everyone (student edits and
  the server's suggested mappings are persisted keyed on the bare id, so
  a non-colliding name must keep exactly `"map:" + slug`). The right
  shape: suffix only the collision with the Canvas group id, and make
  every dictionary keyed on Canvas, Gradescope, syllabus or server ids
  first-wins (`uniquingKeysWith:`), because a trap on outside data is
  never the right failure mode.
- **Canvas answers 401 for "not allowed", not only for "signed out".**
  On 2026-10-23 the owner paired the Chrome extension, sync worked both
  ways, and 40 minutes later the collector had uploaded nothing. Every
  Canvas fetch in the collector read any 401 as a dead session and threw
  the whole run away; but a course that hides its Files (common), Modules
  or Pages answers `401 {"status":"unauthorized", "user not authorized
  to perform that action"}` to a perfectly live session, so one such
  course discarded every course's material. The phone's
  `CanvasCourseContentClient` has the same rule (any 401/403 is
  `sessionExpired`) and survives only because it never asks for Files.
  The extension now judges a 401/403 by asking `/api/v1/users/self` once
  per run: alive means that endpoint is forbidden (that course is not
  fully synced; files are skipped), dead means out. An HTML page or a
  redirect off Canvas is still "out" at once. The wrong fix is reading
  the body's wording, which Canvas has changed before; the session check
  asks the question that matters.

- **An identity lookup on every call can take every function down.**
  Since 2026-10-22 `requireUser` (`_shared/auth.ts`) looks the caller up
  in `device_links` to resolve a paired Chrome extension to its phone. Its
  first version failed every request on any lookup error, which is right
  for a real error, but `ask` is redeployed from `v8` often, and one
  deploy before `20261022090000_chrome_extension.sql` was applied would
  have answered 502 to every phone. A missing table (`42P01`/`PGRST205`)
  now means "not linked", which is exactly true; every other error still
  fails closed. The wrong fix would have been falling back to the token's
  own id on any error, which silently makes a linked device a stranger.
- **The complete-set rule belongs to whoever collected the document.**
  The `sync` upload retires every live document of a fully-synced course
  the client did not list. The phone never holds announcements, pages
  past 40 or files, so once the extension uploaded them the phone's next
  hourly sync would have retired them all. `course_documents.collector`
  (2026-10-22) limits a phone's report to `collector = 'phone'` rows; the
  extension's report retires any collector, so it must list every
  document it holds after applying `download`, as the phone does, or it
  would retire the server's own `website` crawls.

- **A "flagged, never deleted" doc comment was a delete.** Announcement
  rows hidden because their post vanished get `isGoneFromFeed`
  (`markGoneFromFeed`), copying the flag a vanished feed item gets, and
  its doc comment said "never deleted". The flag's other reader said
  otherwise: `AssignmentStore.isAgedOut` (run by `reconcile` through
  `pruneAgedOut` on every Canvas sync, over every source) deleted any
  unfinished flagged row 14 days after its date, and a test
  (`AnnouncementDeletionTests`, "a gone row ages out like a gone feed
  item") pinned the deletion as intended. After that nothing could undo
  it: `markPresentInFeed` restores a flag, not a row, and the post's id
  is in `processedAnnouncementIDs`, so the extractor never produces the
  task again. A wrongly flagged row (a truncated fetch, a class that
  returned nothing) became a permanently lost task two weeks later. For a
  feed item the same rule is harmless, because the feed lists it again;
  an announcement row has no feed to re-derive it from. Found in review,
  2026-10-18, by reading the predicate instead of the comment. The fix
  exempts `.canvasAnnouncement` (Canvas, `ed-` and `syllabus-`) from aging
  by name, in the store and in the widget's copy of the predicate
  (`LedgerWidgetReader`, which also hides a flagged announcement row now,
  since aging no longer will), and the test now pins non-deletion and
  restoration. The wrong fix is trusting the flag's doc comment, or the
  test, over `isAgedOut`: when a rule says "flag, don't delete", find
  every reader of the flag, not just the writer. Two guards beside it
  make a wrong flag rarer (a class that returned nothing is not judged;
  two misses in a row), but a rarer wrong flag was never the fix.
- **`xcodegen generate` deletes Info.plist content** unless it lives in
  `project.yml`'s `info.properties`. The widget dependency must be
  `platformFilter: iOS` — case-sensitive; `platforms:` is silently discarded.
  Don't regenerate unless a build actually demands it. When one does (a new
  target, 2026-11-21): xcodegen 2.45.4 also renames the app's product
  reference in the pbxproj from `Smooth.app` to `LowHangingFruit.app` (three
  places: the file reference, the Products group, `productReference`) and
  reorders entries. Rename it back by hand and check that `git diff` of
  every Info.plist and entitlements file is empty before building.
- **iOS names an app from `CFBundleDisplayName`; macOS does not.** The Mac
  build called itself "LowHangingFruit" for every version of the Smooth
  rename, in the application menu beside the Apple logo, in About, and under
  its icon, while the phone said Smooth — because nothing on macOS reads
  `CFBundleDisplayName`. The menu bar, About box and alerts read
  **`CFBundleName`**, which was still `$(PRODUCT_NAME)`; Finder, Launchpad
  and the Dock read neither, they read the **file name of the .app bundle**,
  which is `PRODUCT_NAME` itself. So the rename took all three keys, and the
  fix is not complete with any two of them. The keys had to go in
  `project.yml`, not just `App/Info.plist` — the Mac archive is the one lane
  that must run `xcodegen generate`, for the per-SDK entitlements override,
  which is precisely the step that rewrites the plist (see the trap above).
  Renaming `PRODUCT_NAME` is safe for the ledger because every path that
  holds student data derives from the bundle id or the App Group, neither of
  which moved; what it does break is a script hard-coding the built product's
  path, and it leaves an existing Mac user's pinned Dock tile stale.

- **Tests share `UserDefaults.standard`.** Any test touching selection or
  completion must normalize on the way in *and* out, or it fails the *next*
  suite. Use a scratch suite (`UserDefaults(suiteName:)` + `removePersistentDomain`).
- **`UserDefaults(suiteName:)` succeeds for any string**, entitlement or not. The
  real test for a usable App Group is asking `FileManager` for the container.
- **Without the App Group entitlement the ledger degrades to memory** and the app
  looks completely normal until a relaunch loses everything. A "storage"
  section in Settings used to surface this; it dropped out of the page in a
  Settings merge before `V7` and its dead code was deleted on 2026-09-24,
  so from then until 2026-10-10 **nothing warned the student**. The
  dashboard now shows "not saving on this phone" (`StorageHealth`). See
  Known gaps.
- **`AVAudioSession` is never configured by default**, and `AVPlayer` then
  activates it as `.soloAmbient`, which stops the user's music. `SplashView`
  used to set `.ambient` + `.mixWithOthers` for its clips (which had **no
  audio track**; muting was never the fix). The splash and that line are
  gone from the tree (checked 2026-10-22: no `AVAudioSession` use remained),
  so the dictation controller (`VoiceDictationController`), the one thing
  that now touches the session, remembers whatever category it finds, sets
  `.record` only while listening, and puts the old one back with
  `.notifyOthersOnDeactivation` on every stop path. Anything that plays
  audio in future has to live with that or coordinate with it.
- **Regex patterns needing real Unicode characters must not be raw strings.**
  `#"...\u{2013}..."#` passes the escape through literally, the pattern fails to
  compile, and `try?` turns that into a silent wrong answer.
- **`swift test` compiles the macOS slice.** iOS-only API (`PageTabViewStyle`,
  WidgetKit, `AVAudioSession`) must sit behind `#if os(iOS)` / `canImport` or it
  breaks the test build.
- **An unsandboxed macOS test run resolves the App Group container WITHOUT the
  entitlement** (learned 2026-08-24) — `swift test` on a dev Mac would reach the
  real Mac app's ledger, shared defaults, and widget snapshot.
  `SharedDefaults.isTestRunner` guards all three choke points. Never remove
  those guards.
- **Preferences go through `UserDefaults.lhf`**, never `UserDefaults.standard`.
  Tests must save and restore through the same accessor or they are not reading
  what `AppState` writes.
- **Credentials never go in defaults.** Session cookies live in the Keychain
  (`SessionCookieStore`); so does the Canvas feed URL (`ICSFeedURLStore`),
  because `…/feeds/calendars/user_<token>.ics` is a bearer credential. This is
  why `canvasICSURL` is absent from `SharedDefaults.legacyKeys`.
- **`Path.addLines` moves, it does not connect.** Building a filled outline as
  `addLines(leftEdge)` then `addLines(rightEdge.reversed())` produces two
  separate open polylines, not one closed region, because the second call does
  a `move(to:)` to its first point. Filling that yields two zero-area slivers.
  The shape still *draws* — as a pair of hairlines with the page showing
  between them, which reads as a pale object with dark edges rather than as
  nothing — so it survives code review and previews and is only obvious on a
  device screenshot. Walk the second edge with explicit `addLine(to:)`
  (`BranchBackdrop.taperedPath`).
- **A prompt-cache prefix must be byte-stable or it is not a cache.** Anthropic
  caching is a *prefix match*: one changed byte anywhere invalidates everything
  after it, silently, with no error and no symptom except the bill. So
  `AssistantContextDocument` never reads a clock, never emits a relative date
  ("in 3 days"), sorts every collection, and pins its formatters to
  `en_US_POSIX`/UTC. The wrong fix — and it looks completely reasonable — is
  "put today's date at the top of the document so the model knows what day it
  is": that changes the prefix every day, and with a timestamp, every request.
  The current date belongs in the user message, after the `cache_control`
  breakpoint. Verify with `usage.cache_read_input_tokens`; a persistent zero
  means something upstream is varying.
- **Inverting black-on-white artwork for dark mode makes a negative.**
  The "chill" Buddha was drawn in dark mode with `.colorInvert()` +
  `.blendMode(.screen)`, which lights the shadows and darkens the face.
  Dark mode now draws `chill-dark.png` (the enclosed paper kept, ink and
  border-reachable paper transparent, flood-filled as below) as a template
  tinted light blue (`smoothCobaltInk`). Likewise the pastel accents are fills, never text:
  use their `…Ink` partners (`courseAccentInk(for:)`) for type.
- **Knocking a flat background out of artwork is a flood fill, not a colour
  key.** `Resources/persimmon.png` is the app logo with its cream plate
  removed, and the obvious approach — make every cream pixel transparent —
  destroys it: the seams *between* the calyx lobes are the same cream as the
  plate, so keying on colour punches holes straight through the calyx and the
  lobes lose the separation that makes them legible at 26pt. Fill from the
  image border instead, so only cream reachable from the edge goes. The same
  logic catches a subtler case — an *excluded* shape's enclosed detail (a
  leaf's cream vein) is equally unreachable from the border, so it survives as
  a stray mark floating where its leaf used to be, and has to be culled by
  asking which shape encloses it. There is no PIL, ImageMagick or numpy on the
  dev Mac; `sips` resizes and converts but does none of this. A short
  CoreGraphics script run with `swift file.swift` is the tool.
- **The Canvas assignment id is in the ICS event's URL *fragment*.** Canvas's
  `to_ics` (`app/models/calendar_event.rb`) writes every assignment event's
  URL as `/calendar?include_contexts=course_<id>&month=…&year=…#assignment_<id>`
  — never `/assignments/<id>` — and its section-override branch rewrites the
  UID to `event-assignment-override-<overrideID>` and the summary to
  `"<title> (<section>) [<code>]"` while leaving that URL alone (its own
  source says `# TODO: event.url`). So the fragment is the only id an
  override row carries, and the number in an override UID is an *override*
  id, a different id space: join on it and the wrong work reads as done.
  `Assignment.canvasAssignmentID` reads the fragment; the diagnostics
  report's `via=fragment` is the proof it worked. Confirmed on a real phone
  2026-09-09 after every PHYS 0151 lab row showed `via=none`.
- **`PersimmonMark`'s `size:` argument does not constrain it.** Its body is a
  `GeometryReader` that ends in `.frame(maxWidth: .infinity, maxHeight:
  .infinity)`, so the view expands to fill whatever space its parent hands
  it; `size:` only sizes the image drawn *inside* that already-expanded
  frame. Passing `size: 64` into an unconstrained `VStack` slot renders a
  full-screen persimmon, not a 64pt one — a caller must also apply an
  explicit `.frame(width:height:)`, exactly as the file's own `#Preview`
  does. The wrong fix would have been either hunting for a magic `size:`
  value that happens to look right in one place, or editing `PersimmonMark`
  to drop the `GeometryReader`/fill-to-frame behavior — every existing
  caller relies on that behavior and already pairs it with its own explicit
  frame. This is invisible in code review and in Xcode previews, where the
  surrounding layout happens to be bounded anyway, and only showed up on a
  device screenshot.
- **An unsized `Color.clear` expands to fill, and `minHeight:` is a floor, not a
  ceiling.** `OnboardingView.skipButton` returned a bare `Color.clear` for steps
  with no skip action, and `topBar` wrapped it in
  `.frame(minWidth: 44, minHeight: 32)`. `Color.clear` has no intrinsic size, so
  it took every point of height on offer, inflated the top bar, centred the back
  chevron a third of the way down the screen and pushed everything below it with
  it. The symptom pointed elsewhere entirely — the Canvas WebView rendered as a
  thin band under a screenful of empty background, which reads as "the login
  pane isn't filling" — so three separate fixes went looking for missing height
  inside the panes (`.frame(maxHeight: .infinity)` on the pane, a
  `safeAreaInset` restructure of the chrome, a fill on `OnboardingView.body`)
  and none of them touched the cause. The height was never missing; an invisible
  view was eating it. Size the placeholder at the source
  (`Color.clear.frame(width: 44, height: 32)`). Two tells worth remembering:
  `backButton` was never affected because it uses fixed `width:height:`, so the
  asymmetry between the two ends of one bar was the clue; and temporary
  `.border(Color.red)` on three views found this in one build cycle after three
  cycles of reasoning had not. When a layout bug survives two fixes, stop
  reasoning and draw the frames.
- **Never commit real Canvas/Gradescope data** — user ids, feed-token URLs, cookies.
- **A `static func` on a SwiftUI `View` is main-actor isolated, and Swift 6
  enforces it at run time.** `GradeCourseCardView.decidedText` is a pure
  string rule that tests call directly; the `{ $0.lowercased() }` closure
  inside its `map` inherited the View's isolation and, on swift-testing's
  executor, died in `_dispatch_assert_queue_fail` -- `swift test` exits
  with "signal code 5" and no "Fatal error" line, and the crash report's
  main thread shows only an idle run loop (read the `triggered` thread from
  the `.ips`). Three earlier tests in the same suite passed because they
  returned before the closure was formed. Mark such helpers `nonisolated`;
  do not mark the test suite `@MainActor`, which hides the trap and leaves
  the next background caller (a widget, a notification body) to find it.
- **Seeding a persisted flag through `UserDefaults.lhf` in a test is not
  hermetic even with backup-and-restore.** `FirstLaunchHoldDashboardTests`
  wrote `canvasSessionConfirmedDeadV1 = true` for the duration of each test
  and restored it after; that looked like the sanctioned pattern. But every
  `AppState.init` in every concurrently running suite that landed inside
  that window read a dead Canvas session, engaged the first-launch hold,
  and hid its own overdue fixtures -- ten assertions in four unrelated
  suites (dedup, Done tab, ledger scenarios, cookie store) failed at once
  with no grade code in their stacks, after two green runs of pure
  scheduling luck. The tell was the timing: every failure at 1.3-1.8s, the
  window that suite ran in. A flag another suite's `init` reads needs a
  per-instance seam (`forceCanvasSessionConfirmedDeadForTesting()`), not a
  shared-domain write. Restore-on-exit protects the *next* suite, never the
  ones running *alongside*.
- **An installed Canvas Student app steals the login WebView's return hop.**
  Confirmed 2026-09-12: with Canvas Student on the phone, "connect
  Canvas" opened the Canvas app and never connected; deleting Canvas
  Student fixed it. WebKit treats a main-frame navigation as a universal
  link candidate when it traces back to a user gesture (the identity
  provider's page was loaded by the user's Duo tap, and that permission
  propagates to navigations the page starts) and the destination host
  differs from the current main-frame host. The SAML return from
  idp.pennkey.upenn.edu to canvas.upenn.edu is exactly that, and Canvas
  serves the app-association file on canvas.upenn.edu, so iOS hands the
  hop to Canvas Student. Nothing in Locust opens a Canvas URL on purpose;
  the code had not changed in a month; the phone had. A programmatic
  `WKWebView.load(_:)` is never an app-link candidate, so
  `LoginNavigationObserver` cancels a cross-host arrival at the guard host
  and re-issues it itself (`appLinkGuardHost`). The wrong fix is
  cancelling and reloading `navigationAction.request`: WebKit never puts
  a POST body on that request, so the SAML POST would arrive empty. The
  guard rebuilds the POST from the identity provider's form in the page
  before re-issuing it, and allows the navigation unchanged when it cannot.
  **The hidden renewer needed the same guard** (2026-11-22): on Marco's
  phone a forced hidden sign-in reached Duo, passed, and its return hop to
  Canvas opened the Canvas Student app in front of him; the renewer's
  delegate had allowed every navigation on purpose. The pure guard is now
  `AppLinkGuard`, shared by both (Stay signed in, Known gaps). The 2026-10-08
  observation that the Canvas app "did not take the hidden renewer's return
  hop" was one phone on one day, not a rule.
- **`NLEmbedding.sentenceEmbedding(for:)` blocks the calling thread while
  iOS downloads the asset.** On a fresh install (2026-09-12, the first
  Smooth build, the app deleted and reinstalled for the icon) the first
  question in ask showed the streaming cursor for two minutes and nothing
  else. Not the network: the phone's 60 s URLSession timeout would have
  printed the fallback message. `CourseSearch.rerank` asked Apple's
  NaturalLanguage framework for the English sentence embedding, on the
  main actor, synchronously, before the request was even built, and on a
  device that has never loaded that asset the call waits for a system
  daemon to fetch it, with no timeout and outside any URLSession. The
  tell: a stuck cursor that outlives every network timeout, on a device
  that just had the app reinstalled or was just restored. The embedding is
  a bonus on top of BM25, so `SentenceEmbeddingProvider` hands it out
  only once it is already loaded and starts the load on a background task
  the first time anyone asks; retrieval itself now runs off the caller's
  actor. The wrong fix is moving the whole search to a background queue:
  the student still waits minutes for an asset that may never arrive.
- **A jsonb column outlives the TypeScript type that wrote it.**
  `catalog_courses.components` rows written on 2026-09-07 had no
  `meetings`; the next day's code iterated `component.meetings`, the stored
  rows were read back untouched, and every manifest naming that course
  returned 500 for a day — silently, from the app's side, because the
  upload is gated on the manifest and the only symptom was
  `last_full_sync_at` never filling. Normalize jsonb at the read boundary
  (`dbRowToCatalogRow`), let a legacy row force a refetch
  (`catalogNeedsFetch`), and never let an enrichment step fail the exchange
  it decorates (`handleManifest` catches the catalog step). Deno tests
  cannot catch this: they only ever see rows the current code wrote.
- **A thinking model's reasoning counts against `max_tokens`, and the
  server never forwards it.** `z-ai/glm-5.3-flash` streams its reasoning as
  `delta.reasoning`; `_shared/openrouter.ts` forwards only `delta.content`.
  On a real phone (2026-09-14) "when's my next exam?" with a 14.5k-token
  prompt of real syllabi reasoned until the 1200-token cap and emitted no
  content: the server returned 200 after 35 s having sent exactly one
  line, `done`, and the student saw an empty bubble. Two repros with
  synthetic prompts of the same size reasoned briefly and answered, so
  size alone does not trigger it; real course text does. The tells: the
  `ask-trace` line `7 stream finished: 1 lines, 0 deltas … completion
  1200`, and `pg_stat_statements` showing the quota RPC never slow (it was
  the first suspect). `reasoning: { enabled: false }` was rejected by
  OpenRouter with 400 on its first live call and the 400 body was not
  logged then (it is now, `ask: upstream failure detail`) -- because `glm-5.3-flash` is an
  always-thinking model; OpenRouter rejects every attempt to disable it.
  Resolved 2026-09-22 by measurement on `ask-canary` (see the ask section
  under Architecture): `reasoning: { effort: "low" }` cuts its thinking to
  ~6 tokens but a third of requests still took 8-66 s to the first word
  with zero reasoning tokens -- provider time-to-first-token, which no
  parameter reaches -- so the primary is now `openai/gpt-4.1-mini`
  (1.9-3.0 s every time, and right about "tomorrow" where the cheaper
  models were wrong) with `glm-5.3-flash` at low effort as a five-second
  hedge. The client's `BackendAssistantResponder` still hands an empty
  `done` to the on-device answerer as the last resort.
- **"Byte-stable" never meant "UTC".** The ask context document rendered
  every due time in UTC and the user message carried `Current date:` as a
  UTC instant, both chosen so the prompt-cache prefix never varied. The
  cache only needs the same bytes for the same student, and a student's
  zone is as fixed as their work list; UTC bought nothing and cost the
  model the calendar day: an 11:59 pm Eastern deadline read as the next
  day and from 8 pm Eastern "today" was already tomorrow (read 2026-10-24,
  fixed blind 2026-10-25). The tell was that no probe ever asked an
  evening question: `ask-probe.mjs` sent `new Date()` from a UTC shell.
  The wrong fix is a zone line inside the cached document; the student's
  local date and time go in the excerpts block, after the breakpoint,
  where a change costs nothing.
- **A 504 from `/rest/v1` can be the API gateway, not Postgres.** The
  2026-09-13 20:47 "database stall" was `sb_gateway_version: 2` timing out
  after ~5 s (`origin_time: 5126`, 29-byte body
  `{"message":"Gateway Timeout"}`) on the hop to PostgREST, with Postgres
  idle, no restart, no errors, and the RPC's max ever 23 ms. Before
  blaming the database, pull `edge_logs` for the request id and read
  `origin_time`, then `pg_stat_statements` for the query; the management
  API's logs endpoint returns nothing for windows wider than a few
  minutes, so query narrow windows (since 2026-10-25 the path is
  `/v1/projects/<ref>/analytics/endpoints/logs`; `logs.all` answers "has
  been removed"). Also from that day, a misdiagnosis worth
  keeping: every ask logged "record_ask_usage exceeded 4000ms deadline"
  while the row still landed, and this file blamed the write running
  after `yield done`. Measured on 2026-09-22, the write lands in 125-440
  ms; the warning came from the timeout promise's own `setTimeout`, which
  nothing cleared when the request won the race, and
  `EdgeRuntime.waitUntil` kept the isolate alive long enough for it to
  fire. Fixed by clearing that timer in `finally` (`quota.ts`,
  `outcomes.ts`). The tell that should have caught it sooner: the warning
  fired on every request at exactly the deadline, never at a
  request-shaped time.
- **A recycled Canvas site carries the previous year's due dates, and one
  of them can define the whole term.** `GradeCountPredictor.term(for:)`
  anchored the term on the earliest due date across a course's items, and
  `Term.elapsedWeeks` clamps to the term's own length, so CIS 4500 read
  "week 14 of 14" on 2026-09-15 — the third week of the semester — while
  every other course read "week 1 of 14". The site was reused: three items
  still carried 2025 dates ("Met Instructor" 2025-10-14, "Class
  Participation" and "Ed Participation" 2025-12-09) ahead of the real work
  starting 2026-09-11. The term now starts after the last gap wider than
  the term's own length, since two items more than a whole term apart
  cannot belong to the same term. The first attempt used a tuned 8-week
  threshold and its own new test caught the flaw on the first compile: the
  last 8-week-plus gap in that course is the eleven weeks between the
  September homework and the December final, so it anchored on the final
  exam and claimed the semester begins in December. When a rule needs a
  magic number, check whether the quantity it is really about is already
  in scope — here it was `weeks`, the parameter one line away.
- **Penn restricts student Canvas access tokens.** The app can mint a 120-day
  Canvas access token from inside the student's own login and use it for
  `/api/v1` fetches (`CanvasAccessToken.swift`, `CanvasAccessTokenMinter.swift`,
  `CanvasAccessTokenStore.swift`, `accessToken:` on the Canvas clients), but
  Olisa's own Canvas settings page shows "+ New Access Token" greyed out, with
  the tooltip "Your Canvas administrators have chosen to limit your ability to
  generate your own access token" (canvas.upenn.edu/profile/settings) — the
  tell to check for on any other Penn account before assuming this works. A
  mint would 403 for every Penn student, so `FeatureFlags.canvasAccessTokens =
  false` gates the whole path off rather than deleting it, for the day Penn
  issues an OAuth developer key (what the Canvas Student app uses) or lifts
  the restriction. `CanvasDiscoveryClient` must stay cookie-only regardless of
  that flag, because bearer tokens are only honoured on `/api/` paths
  (`lib/authentication_methods.rb`) and discovery hits non-API pages. The
  wrong fix in both directions: storing nothing and living with the daily
  re-login the app already had before this work is simply the *previous*
  state, not a fix owed here; and scraping the password back out of the
  login page's DOM to synthesize a token is the fix that was considered and
  rejected — it defeats the whole point of a scoped, revocable token by
  handing the app a full credential anyway. (That rejection stands for
  minting a token. The broader rule it came from, that the app never reads
  what the student types into Penn's page, was **reversed by the owner on
  2026-10-23**: no more retyping into a second sheet, and a PennKey is
  kept only from a sign-in Canvas has just verified, in memory for at most
  10 minutes first, then the Keychain, this-device-only, nothing leaving
  the phone. See "Stay signed in" above. Marco wrote the change; it is
  uncompiled, so read the old wording as history and the new as intent
  until a phone has signed in with it.)
- **The 24-hour cookie rule is what keeps a student signed in; removing it
  signed Marco out.** `fac110d` (2026-09-24) dropped
  `SessionCookieStore.load()`'s rule that treats a no-expiry Canvas cookie
  as dead 24 hours after its last save. The reasoning looked sound: the
  server, not a local clock, should decide when a session is dead, so keep
  the cookie until Canvas rejects it. But that rule is the *trigger*: it is
  what flips `canvasSessionExpired` and runs `CanvasSessionRenewer` on the
  next open, while the app is on screen and the hidden WebView runs at full
  speed. Without it the renewer only ran after a Grade Watcher 401, and on
  2026-09-26 one such attempt on Marco's phone filled the saved password
  and then sat on Duo until the 30 s timeout. That read as `.needsDuo`,
  latched `autoLoginAwaitingDuoV1` and `canvasSessionConfirmedDeadV1`, and
  showed the reconnect banner. Olisa's phone, still on a 2026-09-21 build
  with the rule, never signed out. The tells, read off the phones with
  `devicectl`: the two flags true on one phone and false on the other,
  and Duo's `browsertrust` cookie re-issued at each successful renewal.
  Restored for Penn byte for byte from `39b2fff` (`df759f8`), including
  the connect pane's `login/saml` start URL and cookie filters, and the
  failed-connect no-op (`a16ea07`). The wrong fix: trusting the server
  and dropping the clock, as above. Because background wakes crash (next
  trap), the 2026-09-26 failure was a renewal with the app open, not a
  background stall; whether Duo's trust had lapsed or its page was just
  slow that day is unknown.
- **Every background refresh crashed from 2026-08-24 until `v8`, invisibly**
  (fixed 2026-10-09, blind: the launch handler is now `{ @Sendable task in
  … }` into a `nonisolated` static, and background renewals never latch;
  the history stays here because the wrong fix is still tempting).
  `LHFBackgroundRefresh.register()` hands `BGTaskScheduler` a launch
  handler with `using: nil`, so iOS runs it on its own background queue.
  The closure inherits main-actor isolation, and Swift 6 checks that at
  run time, so the app dies on entry (`SIGTRAP`, `_dispatch_assert_queue_fail`,
  thread queue `com.apple.BGTaskScheduler (com.lhf.lowhangingfruit.refresh)`)
  before any work happens. It is the same trap as the `decidedText` entry
  above. Nobody sees it, because the app is closed at the time. The tell
  is the `.ips` reports on the phone (`Smooth-<date>.ips` under
  `systemCrashLogs`, five on Marco's phone from 2026-09-24 to 09-27). The
  consequence that matters: "Olisa's proven logic" has only ever been
  renew-on-open; no background refresh or background re-login has ever
  run. The wrong fix is to fix the crash alone. That turns on background
  re-logins, the one path never tested, whose hidden WebView may stall on
  Duo and latch `needs Duo`. Fix it together with a foreground-only guard
  on `CanvasSessionRenewer` (`ROADMAP.md` → Now).
- **A background wake that starts a renewal and does not await it has
  not run a renewal.** The first `v8` fix made `BGTask` wakes renew: the
  fresh `AppState()`'s `init` sees the expired cookie and fires
  `Task { await attemptSilentCanvasRenewal() }`, then `run()` does its
  syncs (which return in a second or two when the cookie is dead, because
  there is nothing to sync with) and calls `setTaskCompleted`. iOS then
  suspends the process with the renewal mid-navigation, or mid password
  submission, and nothing is saved or recorded; the next wake starts over
  and, six hours on, submits the password again. Found by review before
  any device saw it (2026-10-09). The fix is a stored task
  (`startSilentCanvasRenewal` / `awaitPendingSilentRenewal`) plus a
  teardown on expiry; the wrong fix is a timer in `run()`, which would
  race the renewer's own 20 s budget. From the same review: a `.failed`
  WebKit navigation (offline) fell through the host classification with a
  nil URL and came out as `.landedOnLoginPage`, so two tunnels an hour
  apart could latch a live session dead; and the one-hour attempt
  cooldown lived only in memory, so two relaunches bypassed it. The
  general tell: a "blind" commit's riskiest paths are the ones no test
  can drive (`BackgroundRefresh.swift` is iOS-only and never compiled by
  `swift test`); review those by hand before the device does.
- **Canvas's announcements API ends its window 28 days after it starts,
  unless told otherwise.** `end_date` defaults to `start_date` + 28 days.
  `CanvasAnnouncementsClient` sent only `start_date`, which was correct by
  accident while every caller asked for the last 14 days. On 2026-10-10
  the megaphone list widened its start to 60 days, and on Marco's phone
  the new log filled with exactly two announcements, 46 and 39 days old,
  and nothing newer: the request had become "60 to 32 days ago". Worse,
  the Announcement Watcher was silently dead, because nothing from the
  last 14 days reached extraction any more. Tests could not see it: the
  stub returned whatever it was handed. The tells, read off the phone:
  `announcement-log.json` holding only old records while
  `processedAnnouncementIDsV1` held newer ids. Fixed by passing `until:`
  (tomorrow) from `syncAnnouncements`; the regression test's stub now
  honours the window the way Canvas does. The wrong fix is shortening the
  look-back to 28 days. The same bug sat in `CourseKnowledgeCollector`
  (200 days back, no `until`, so its window ended about 172 days ago and
  it never collected an announcement; Marco's phone, same day: 106 course
  documents, none of kind `announcement`) until 2026-10-23, when the owner
  had the sync touched (`9540751`, 120 days through tomorrow); the first
  phone sync on that build uploaded 63 of this term's posts at 18:09 UTC.
- **Apple Intelligence rewrites the on-device answer under `swift test`.**
  `OnDeviceLanguageModel.compose` runs Apple's on-device model whenever
  `SystemLanguageModel.default.availability` is `.available`, and on a Mac
  with Apple Intelligence on (Marco's, macOS 26.6.2) that is true inside
  the test runner too. So `AskKnowledgeWiringTests` "cites the syllabus it
  quoted" sometimes got a paraphrase instead of the grounded text: on
  2026-11-06 one run of 3688 answered "Late work in CIS 2400 loses 10% per
  day after the third day and is not accepted after three days" for a
  grounding that says only "three late days for the semester", took 9 s,
  and failed `contains("three late days")`; the suite alone then passed.
  The tell: a test on the on-device responder that takes seconds instead
  of milliseconds, and an assertion message quoting words the fixture
  never had. `compose` now returns nil under `SharedDefaults.isTestRunner`.
  The wrong fix is loosening the assertion: the deterministic text is the
  contract. Worth more than the flake: the paraphrase invented a policy
  ("10% per day") the sources do not contain, which the `validated(_:against:)`
  check let through. Nobody has looked at that check since; it is in Known
  gaps.
- **Every worktree's test run shares one defaults domain.** On 2026-10-10
  four agents ran `swift test` in four git worktrees at once and
  unrelated suites failed at random: `CourseContentDashboardTests` saw
  `"SCEN-G 100"` where it had written `"SCEN-A 100"`,
  `AnnouncementWatcherWiringTests` and `AskKnowledgeWiringTests` failed
  once each and passed on the next run. Under the test runner
  `UserDefaults.lhf` is the test process's standard domain, and that
  domain belongs to `swiftpm-testing-helper`, not to a checkout, so two
  runs in two directories write the same keys. It is the shared-
  `UserDefaults` trap again, across processes this time, which is why
  `--no-parallel` did not help. The tell is a failure in a suite the
  change never touched, with another checkout's values in the message.
  A verification run has to be the only test run on the machine; the
  counts in Test baseline were taken that way. The wrong fix is
  retrying until green and calling it verified.
- **"Ed and announcements aren't being scraped" was a deleted Canvas
  session, not a scraping bug.** On 2026-10-18 Marco reported that
  neither Ed posts nor Canvas announcements were arriving. Both were
  fine in code. Everything that reads Canvas with the student's login
  (announcements, course materials, Ed's launch) hangs off one chain,
  `refreshCanvasGrades` → `refreshCourseIntel` /
  `refreshCourseKnowledge`, and that chain returns early when no
  Canvas cookies are saved. On 2026-10-10 the Grade Watcher screen
  (`GradeWatcherView.performRefresh`) removed the saved cookies after a
  session-expired fetch, and with nothing saved,
  `SessionCookieStore.isExpired` reads false: no "needs a refresh"
  banner, no renew-on-open, and a dashboard that still looked alive
  because the calendar feed needs no login. The tells, read off the
  phone with `devicectl`: `edTabCheckedAtByCanvasCourseV1` frozen at
  2026-10-10 and no `debugRenewalLogV1` entry after that day. The
  missing Grade Watcher button (2026-10-15) was the same cause. Removing
  Grade Watcher (2026-10-18) removed that purge from every Release path,
  and Profile → accounts now shows "sign in to canvas" whenever Canvas
  is connected with no saved login. The wrong fix is chasing the
  scrapers; the purge-without-banner behaviour belongs to the sign-in
  code and was left for Olisa (Known gaps).
- **Stale cards from old Ed posts were a window problem, three layers
  deep, and not a bad class or a bad kind of task.** On 2026-10-18 the
  owner's todo, all and prev filled with tasks nobody could still do or
  needed to: "Take quiz covering assignments 1 and 2" (an Ed post from
  Sept 14, already taken), "Attend the weekly rotation quiz" (a
  start-of-class reminder), mostly from CIS 2620's Ed; "none of these
  previous ones are honestly helpful". Three things stacked.
  (1) The Ed documents the course-material sync pools reach back 120 days
  (`EdIngestion.defaultMaxAge`), while the Canvas pass extracts only from
  the last 14. The Ed pass has the same 14-day window, but on
  `CourseDocument.updatedAt`, which for Ed is the thread's last
  *activity*: a Sept 14 thread somebody replied to on Oct 15 is a
  14-day-old post by that measure. The document carries no creation date.
  (2) The extractors resolve "today" and weekday names against the
  extraction day, not the post's, so a task from an old post can carry a
  date that looks fresh. (3) A task whose date had passed was moved to
  prev as "past", and an undated one never lapsed, so whatever got
  through stayed forever. The fix is a set of visibility rules at rebuild
  time ("Which announcement tasks show", under What the app does), plus
  the Ed pass skipping a post it cannot date. The wrong fixes, each of
  which looks reasonable: filtering by kind (hide every Ed task) or by
  course (hide CIS 2620), which hides real work and leaves the pipeline
  that made the clutter; deleting the stale rows, which the ledger's
  invariant forbids and which `processedAnnouncementIDs` makes permanent
  (the post is marked read, so the extractor never produces the row
  again); parking them in a quieter list, which is what put them in prev;
  and hiding every Ed task whose post is older than 14 days whatever its
  due date, which would take "Project due Dec 1", pinned on Oct 1, off
  the dashboard on Oct 20.
- **An alarm's stop is any dismissal, so it must never mean "turned in".**
  The owner asked for "turned in" and "open in canvas" on the Berserk
  alarm (2026-10-19), and the obvious mapping is stop = "turned in".
  AlarmKit has one stop and one secondary button. Apple's AlarmKit FAQ
  says the stop intent also runs when the alarm is swiped away or the
  side button pressed (one developer reports it doesn't, on 26.2.1:
  developer.apple.com/forums/thread/815064). Either way, a student who
  silences the alarm without handing anything in would have the work
  marked done and taken off the dashboard ten minutes before it is due,
  the exact failure the alarm exists to prevent. So "turned in" is the
  `.custom` secondary, which only an explicit tap reaches, and stop opens
  the assignment. A wrong trigger then costs a Canvas page, not a missed
  deadline. Since iOS 26.1 the stop button's own label is ignored
  (`AlarmPresentation.Alert.init(title:stopButton:…)` is deprecated with
  "stopButton … will no longer be used"), so the system shows "Stop"; a
  stop that opens Canvas is a known, accepted surprise pending the
  owner's verdict on a phone.
- **Penn Labs' "current" semester is the one open for registration, not
  the one in session.** The catalog fetched
  `penncoursereview.com/api/base/current/courses/{code}/`, and around
  2026-10-15 Penn Labs flipped `current` to `2027A` for advance
  registration. Every refetch after that stored Spring 2027 sections
  (rooms, times, instructors) under the fall course's code, and a
  fall-only course (CIS 2620) 404ed and kept its old row, which the
  legacy-row rule then retried on every manifest call. Found 2026-10-20
  within an hour of shipping section rooms to ask, because CIS 2620's
  row never refetched while the five that did all said `2027A`. The tell
  is the `semester` column disagreeing with the calendar. The fix asks
  for the semester explicitly (`academicSemester(now)`, by date in New
  York: A to May 20, B to Aug 15, then C), refetches a row whose semester
  differs, and never serves one (`rowsForSemester`) to ask or to the app.
  The wrong fix is a fallback to `current` when the explicit semester
  404s, which reintroduces the wrong semester silently. The app sends no
  Canvas term (`courses.term` is null for every row), so the date is the
  only signal the server has.
- **A badge computed in `body` turned the merge into a freezing app.**
  On 2026-10-20 the owner reported the phone "lagging and freezing a
  lot" after the merge. `ContentView.unreadAnnouncementCount` read
  `AppState.unreadAnnouncementCount` two to four times per `body`
  evaluation, and since the merge that computed property rebuilt both
  megaphone lists on every read: `announcementPostDates` (a full ledger
  fetch whenever any candidate lacks a post date), the visibility rules,
  and `resolvingAnnouncementDuplicates`, an all-pairs scan whose course
  match ran `CourseCode.parse` (four regex compiles) per pair. `body`
  re-evaluates on every `AppState` publish, and a rebuild publishes about
  eight properties, each of which also queued its own
  `DashboardViewModel.reload`. At beed156 the badge was a read of stored
  arrays; the redesign made it a recompute and nothing measured it. Found
  by a read-only audit of beed156..HEAD, not by a profile. Four fixes,
  blind: the badge is stored and refreshed at data changes; the
  `CourseCode`, `AssignmentDeduplicator.normalize` and
  `ExamDetection.normalizedCourse` regexes are `static let`s; each
  rebuild parses every item's course identity once and buckets the
  comparison pool by it (safe because `announcementCoursesMatch` was
  already a plain equality of `announcementCourseIdentity`); and the view
  model coalesces a burst of publishes into one reload. The wrong fix is
  caching only inside `body`: the rebuild itself was tens of thousands of
  regex compiles per call. The rule: never put a computation that reads
  the ledger or scans all pairs in a SwiftUI `body` or a property `body`
  reads; store it and refresh it where the data changes.
- **Ed posts that "vanish" were deleted by the course-material sync, not
  by Ed.** Marco's megaphone showed no Ed posts for days while Olisa said
  Ed worked, and both were right: on 2026-10-23 Marco's phone read both
  of his Ed classes at 15:05, yet every one of its 35 Ed posts had been
  first stored at 15:05 (unchanged posts keep their old `fetchedAt`), so
  none had survived any earlier run. `CourseKnowledgeCollector` merged
  each re-synced class as a complete set, which removed its `.ed`
  documents, and saved the file at once. Ed's pass, which only starts
  after a hidden launch of up to ~40 s, put them back from
  `priorEdDocuments`. If the app left the screen in that window, or the Ed
  run failed, the file kept no Ed posts and the next run had nothing to
  restore. The fix is `merge(preservingKinds: [.ed])` in the collector: it
  never produces Ed documents, so it has no say over them. The wrong fixes
  look reasonable: saving later in the collector still loses everything on
  a crash between the two saves, and keeping a second copy of Ed posts for
  the megaphone would hide the bug from ask and the upload, which read the
  same file. The tell: an Ed post's `fetchedAt` equal to the latest sync
  for every post at once.
- **A card that stays "not done" after a real submission is usually a
  missing session, not a detection bug.** Marco's PHYS 0151 prelab,
  2026-10-18: handed in, still on the dashboard. Canvas submission state
  has exactly one source, the cookie-authenticated grades fetch
  (`AutoSyncCoordinator.refreshCanvasGrades`), and it returns at its
  first guard (`canUseGradeWatcher`) when no Canvas login is saved, while
  the cookieless calendar feed keeps the dashboard looking alive. The
  phone's state fits that: no saved login from 2026-10-10
  (`edTabCheckedAtByCanvasCourseV1` frozen at 14:23 UTC that day, no
  `debugRenewalLogV1` entry after 22:48 UTC; read by an earlier session,
  and the fix for the missing banner is `parked/missing-login-banner`).
  Whether that was this card's cause is not confirmed: it is not recorded
  whether Marco signed in again, or whether the prelab went to Canvas or
  Gradescope. Gradescope has the same shape and a worse ending: an empty
  Gradescope cookie set (24 hours without a successful sync) flips
  `isGradescopeConnected` off inside
  `AutoSyncCoordinator.syncConnectedServices` with no notice, and only the
  onboarding connect button ever turns it back on, so Gradescope status
  freezes for good (`needsGradescopeConnection` exists and nothing shows
  it). Read the session state first (Commands, the device reads;
  `submissionDiagnosticLines` on a DEBUG build). The wrong fixes:
  loosening `indicatesSubmitted` (a teacher's zero on a missing item would
  read as handed in) and shortening throttles (a fetch that never runs is
  not helped by running it more often).
- **A keyword scan must not read the item's own name.** Gradescope has no
  student API, so `GradescopeHTMLParser` decides "submitted" by scanning
  text for words like "graded", "submitted", "resubmit" and "uploaded",
  and the title cell was part of that text: "Graded Problem Set 3" whose
  status said "No Submission" read as handed in, its reminders
  cancelled. The detail-page check (`isCompletedAssignmentPage`) did the
  same with the page's heading, so fixing the row alone would have been
  undone one request later. Since 2026-10-18 both blank the title first
  (`removingTitle`), except a title that is itself part of a negative
  phrase ("Not"), where blanking would turn "Not Submitted" into
  "Submitted". The wrong fix is a longer negative-word list: it fights one
  title at a time.
- **Two Canvas assignment ids are two assignments, whatever the titles
  say.** `collapseCanvasDuplicates`' title/date pass hid module "Lab 3
  Report" (id 222) behind calendar "Lab 3" (id 111): a 0.667 title match,
  due hours apart. Assignment 222's own submission then reached no card,
  and a swipe on it was carried onto "Lab 3". Since 2026-10-18 that pass
  skips a pair whose ids are both known and differ; a row with no id is
  still matched by title as before. Ticks carried before the fix stay
  (Known gaps). The wrong fix is retuning `isLikelyDuplicate`, which moves
  every other dedup path for a problem that exists only when both ids are
  known. Gradescope rows carry no Canvas id, so the Canvas↔Gradescope
  pairing cannot use this veto.
- **One analytics cookie switches the 24-hour rule off, for good.**
  `SessionCookieStore.isExpired` is "something is saved, and `load()`
  returns nothing", and `load()` keeps any cookie whose own `expiresDate`
  is still ahead, whatever its age. Both harvests save more than the
  session: `CanvasLoginPane.connect()` keeps every cookie on
  `canvas.upenn.edu`, and `CanvasSessionRenewer` keeps every cookie whose
  domain contains "canvas". So Google Analytics' `_ga` (thirteen months)
  and `sso.canvaslms.com`'s `last_known_canvas_host` (a year) ride along,
  and from then on the set is never empty: `isExpired` reads false while
  `canvas_session` itself has been dropped as stale. No banner, no
  renew-on-open, and `hasCanvasCredentials` still true, so the app sends
  Canvas a request with analytics cookies and no session. It is the
  `fac110d` failure through a different door: the renewer only runs after
  a Grade Watcher 401. Read off Marco's phone on 2026-10-08, on the store
  build, with `-LHFSessionDiagnostics`: seven saved cookies, three "still
  fresh" (`_ga`, `_gid`, `last_known_canvas_host`), `isExpired: false`. One
  `-LHFAgeCanvasSession` launch then ran 55 seconds without any renewal;
  the next renewed in 9 seconds through the saved password and Duo's
  trust, started by the 401 and not by the rule. The tells: an aged launch
  with no `canvasSessionExpired false -> true` line in `debugRenewalLogV1`,
  and a "still fresh" count above zero when every session cookie is old.
  Whether a phone is in this state is a race at each harvest (was the
  analytics script done when the cookies were read), which is why one
  phone can have it and another not. The wrong fix is filtering the
  harvests alone: sets already saved on students' phones stay polluted,
  so the rule has to be decided at read time, by whether a fresh session
  cookie is left. Two things this ruled out on the same phone, the same
  day: the saved password was on file and worked, and the Canvas Student
  app (installed, 8.12.1) did not take the hidden renewer's return hop.
  Penn's app-association file now claims only `/canvas/login`.
  **Fixed at read time on 2026-10-27** (hardening plan A3, on
  `fix/duplicate-category-ids`): `SessionCookieStore.load` runs its old
  per-cookie pass and then `gatedOnLiveSession`: a Canvas set that once
  held a session-named cookie (`canvas_session`, `_normandy_session`)
  and has none fresh reads empty, so `isExpired` trips and renew-on-open
  runs; a set that never held one keeps the old rule, so an unknown
  school is never read as signed out; a fresh session cookie returns the
  whole set, analytics included. The harvests still save `_ga` on
  purpose (Olisa's `39b2fff` code, untouched), because the gate heals
  sets already on students' phones and a harvest filter never would. One
  tell above has moved: `debugRenewalLogV1`'s "still fresh" count is now
  taken after the gate, so a polluted phone reads 0 there, and the
  `-LHFSessionDiagnostics` lines, which now mark session cookies with
  `| session`, are what to read. Not yet run on a phone.
- **Nothing under `backend/` can be exercised from `swift test`**; run its deno
  tests separately (`cd backend && deno task test`, `deno task check`).
  `BackendServices.client` is nil under tests and in an unconfigured build, so
  the app is fully on-device there — a green test run proves nothing about the
  backend path.

- **A textually clean merge can put a line in the wrong place, and two
  lines of work can build the same thing under different names**
  (2026-10-20, merging `v8` with `v8-loud-alert-actions`). Both sides
  edited `SettingsPage.swift`: one added two debug sync-summary rows inside
  a "sign-in diagnostics" disclosure, the other deleted that disclosure and
  moved its contents. Git merged without a marker and the two rows landed
  inside the Release-visible "sign in to canvas" row, so a student's
  Settings would have shown them. The tell is that a file merged "cleanly"
  while the thing around the hunk had been deleted on one side; read the
  merged file around every hunk, not only the conflicts. The same merge
  found the owner's rule "announcement and Ed tasks vanish at their due
  time" written twice (`AppState.isExpired` widened, and
  `isHiddenAnnouncementTask`), and the Ed posts read twice (one loop that
  read them as Canvas-shaped announcements, one pass of their own with a
  different find id). Both would have compiled, passed their own tests and
  disagreed on a phone: a task moved by the student would reappear in one
  and not the other, and one Ed post would have made two finds under two
  ids. The fix was to pick one of each, and give the survivor what the
  other had that it lacked. The wrong fix is keeping both "for safety".
  Grep the diff of each side for the same noun before merging.
- **The async `didReceive` delegate form calls iOS's completion on the
  cooperative thread, and UIKit aborts.** Every tap on a Smooth notification
  (a reminder, a loud buzz, one of its buttons) killed the app: five crash
  reports read off Marco's phone on 2026-10-27, dated 2026-10-19 to 10-26,
  builds 12, 13 and 14. The tell is an `.ips` with `SIGABRT` (not
  `EXC_BREAKPOINT`) whose triggered thread is
  `com.apple.root.user-initiated-qos.cooperative`, running `@objc closure #1
  in NotificationResponseDelegate.userNotificationCenter(_:didReceive:)` into
  `_updateSnapshotAndStateRestorationWithAction`, which asserts it is on the
  main thread. The async form's thunk calls the completion handler wherever
  the async body ends, a cooperative-pool thread. Fixed on `release/3.3.1`
  with the completion-handler form, calling `completionHandler()` at the end
  of one `Task { @MainActor in }`. The wrong fixes: marking the method
  `@MainActor` (iOS calls it off-main, so Swift 6 kills it on entry, the
  background-refresh trap) and keeping the async form while hopping inside
  it (the thunk's completion still runs on the cooperative thread).

## Conventions

- **Comments explain *why*, at length, in prose.** Read `StoredAssignment.swift`,
  `SharedDefaults.swift` or `CourseCode.swift` for the register. Thin comments
  that restate the code are worse than none. When a fix is non-obvious, record
  what the *wrong* fix would have been.
- **Commits**: short imperative subject, then prose paragraphs explaining the
  reasoning and what was rejected. End with:
  `Co-Authored-By: Claude Opus 5 <noreply@anthropic.com>`
- Tests are `swift-testing` (`@Test` / `@Suite`), not XCTest.

## Branches

**You are on `degree-progress`** (2026-11-12): cut from `v12` at `4aadc3c` with
degree progress switched back on. **Since 2026-11-26 it also contains `v13`**
(the line after 3.5.0 (21): `v11` with the Sweeper page and the rest of
that release, merged with `v12`), merged in at Olisa's "fix it to look like
the most recent app store version right now" after his build showed the
old look. See its row in the table. The line's own account follows.

`v11` (2026-11-10): `v10` `4c136b2` plus the Sweeper page (header broom,
per-class lead time and sound) and the scroll fix for cards
(`CompletionSwipe.Axis`). Pushed at Marco's request; not merged into
`v10`. The unpushed `agent/connection-v11` work is separate and has not
been merged into it.
`v12` (2026-11-09 to 2026-11-12) was Olisa's line, `v10` plus the degree-progress
feature (below), **which is switched off since 2026-11-12**, plus ambassador mode;
on 2026-11-12 he handed it to Marco (`docs/HANDOFF_V12_MARCO_2026-11-12.md`, rewritten whole on 2026-11-22: the playbook, the two posts and the download count)
and it was merged into `v11` the same day (see the `v12` row). Before both, `v10`
(2026-11-03): `v9` plus `origin/v8` `7e004c5` plus
`phase0/extract-facts-bench`. Start at `docs/HANDOFF_V10_2026-11-04.md`
(it replaces the 2026-11-03 one). The 2026-11-04 composed-day work
(Phases 1-3) is committed on `v10`.
`design/grey-exams-striped-nosubmit` (2026-11-04 to 11-06): grey exam
cards, "in class" under the due value, source words only in the opened
card, squircle header buttons, no "older hidden" line. Merged into `v10`
(fast-forward) at Marco's go on 2026-11-06. His standing rule: design work
waits on its own branch until he approves it.
Before it, `v8` was the line. Marco's launch-prep work (2026-10-09/10) was merged
into it on 2026-10-10 through pull request 9, at Marco's instruction;
`v8-launch-prep` is the branch it was built on. So `v8` now carries work
most of which has not been on a phone (Known gaps), and whatever ships
from `v8` next ships with it. The rest is history, kept because some of
it holds work that exists nowhere else.

| Branch | What |
|---|---|
| `claude/friends-2026-12-19` | **2026-12-19, off `olisa/degree-tab` `3198c4f4`, pushed, no PR.** The backend for "friends in your classes" (Known gaps, first entry; `docs/FRIENDS_BACKEND.md`) and three front-end directions as mockups (`docs/friends-ui/index.html`). Backend plus, since the same evening, the phone side for direction C behind `FeatureFlags.friends = false`; nothing deployed. It also adds the `sql` job and result annotations to the `tests` workflow. Merge into the line only after Olisa and Marco have made the privacy decision in `docs/FRIENDS_BACKEND.md`; merging is harmless to the app (no phone code calls it) but puts an undeployed migration in `backend/supabase/migrations/`, so whoever next applies migrations must know it is there. |
| `olisa/degree-tab` | **2026-12-11, off Marco's `design/tab-bar-2026-12-08` `fe2b3b91`, local in the worktree `.claude/worktrees/marco-tab-bar`, uncommitted, not pushed.** Degree as the bar's third tab, alarm / megaphone / menu on home, the calendar and more tab removed, and the degree tab's three block views (What the app does, the first bottom-bar bullet). 5069 / 528 green. **It does not contain Olisa's uncommitted `degree-progress` work** (the plan board, grape what-ifs, the open what-if, which sit in the main checkout and edit degree files Marco's hub rewrote or deleted); bringing those across is a port, not a merge. |
| `design/tab-bar-2026-12-08` | **The new-UI line, pushed to origin 2026-12-11 for Olisa (Marco: "push this somewhere, so olisa can access").** Olisa's `origin/degree-progress` plus his finals work (merged at `519c21f`), then the bottom bar (home · wizard · more), the Profile split into Classes / Reminders / Settings, the wizard mascots, the more tab on ChatGPT's grid (Alarm, Degree, Classes, Reminders, Calendar), the Calendar page, the Sweeper pushed like the other tiles, and degree mode rebuilt as a hub (the stair miscount fix included). 5079 tests / 527 suites green at `4f19820`; on Marco's phone. Not merged into `v10`/`v11`; Marco intends to adopt it. Install with `scripts/build-to-phone.sh`. |
| `claude/degree-hub-61d0de` | **2026-12-09, merged into `design/tab-bar-2026-12-08`.** Degree mode redesigned to Marco's spec (What the app does → Degree → "The hub"), with the stair miscount fix ported from the `olisa-degree` worktree. |
| `design/selaron-entry` | **2026-11-28, off `degree-progress` `aa897af`, pushed, no PR; `degree-progress` (Penn Course Review) merged into it the same day and the result fast-forwarded onto `degree-progress`.** Design first, then built the same day at Olisa's word (option c, the foot of the stairs; What the app does → Degree). Merge into `degree-progress` only after he has tried it on his phone. The Selarón stairs way into degree mode: research, mockups and the proposal (What the app does → Degree → "The way in, proposed").  |
| `degree-progress` | **Where degree work continues (2026-11-12 onward).** Cut from `v12` `4aadc3c` at Olisa's ask: "keep v12 for the ambassador mode and work further on this in another branch". It differs from `v12` in one constant (`FeatureFlags.degreeProgress = true`), the "switched off" line removed from `docs/PRIVACY.md` and `docs/site/privacy.html`, its own name added to the `tests` workflow's push branches, and these notes. Everything else, ambassador mode included, was `v12`'s as of that commit. **On 2026-11-26 `v13` (`1c5c4f6`) was merged in** (`git merge origin/v13`: four files conflicted, `tests.yml`, `project.yml` and the two notes files; `AppState.swift` and `FeatureFlags.swift` merged without a marker and were read; the build number became 21), so it now carries the 3.5.0 (21) look and features with degree progress on. Later ambassador work lands on `v12` and has to be merged in here from time to time (`git merge origin/v12`; expect the flag, the privacy line and these notes to be the conflicts, and keep this branch's side of all three). Merging this branch back into the line switches degree progress on there, so do that only when Olisa says the feature is ready. Build it onto a phone with `git checkout degree-progress && git pull && bash scripts/build-to-phone.sh`. |
| `v13` | **The line after 3.5.0 (21), from 2026-11-24.** Cut from `v11` `141ac20` (the 3.5.0 (21) archive commit `0615d3a` plus two docs commits). Carries the McGraw Hill reader's groundwork ported from `feature/mcgraw-hill-reader` (no Sweeper exemption: the buzz-only rule covers Connect), the Chrome extension's 0.1.3 and 0.1.4 fixes and the harness from `v8` (`v8`'s four commits not in `v11`), and the five deferred 3.5.0 test-pass findings fixed (`docs/TEST_RELEASE_3.5.0_2026-11-22.md` → Closed on `v13`). Green on the runner 4536 / 479 at `a9384e4`, iOS build green, never on a phone. Not stamped: the version is chosen at release. Olisa works it from his own Mac. |
| `feature/mcgraw-hill-reader` | 2026-11-02, off `v8`, draft PR #20 into `v8`; superseded by `v13`, which carries its code. Do not merge it. |
| `claude/sweeper-build-0a4dd0` | **2026-11-18, off `claude/ambassador-header` `65d3558` with `claude/server-sweeper-3dea9b` merged in, local, not pushed; fast-forwarded into `claude/ambassador-header` the same day at Marco's word (equal to it at `b1a6aa8`).** The Sweeper accuracy work for 3.5.0, both releases of `docs/SWEEPER_ACCURACY_PLAN_2026-11-16.md` in the order of `docs/SWEEPER_BUILD_PLAN_2026-11-18.md`: the pure rules (`0233970`), cancel at observation and the last-hour poll (`ac4c6d1`), the `sweeper-wake` backend (`0916393`, hardened after review in `d612ed5`), the phone's registration and push wake (`2b846bc`). 4254/421 Swift, Deno 942, both iOS builds green; nothing deployed, nothing on a phone, no `aps-environment` entitlement until Olisa enables Push Notifications on the App ID. Merges into the release line at Marco's word. |
| `sweeper/force-quit-check` | **2026-11-21, off `claude/ambassador-header` `4bd49bc`, local, not pushed; merges into the release line at Marco's word.** The force-quit check built at Marco's "build it": the alert push (not deployed), the `LHFSweeperCheck` notification extension, the manifest and cookie copy, `excused`. 4352/439 green, unsigned iOS and macOS builds green, never on a phone. The other session on `claude/ambassador-header` was editing `AppState.swift`, `ContentView.swift` and the notification files uncommitted at the time, so this branch touches none of them; expect `project.pbxproj` to conflict with any hand edit there (regenerate, then restore `Smooth.app`). |
| `research/sweeper-force-quit` | **2026-11-21, off `claude/ambassador-header` `279b14f`, local; committed `48eea48` and cherry-picked onto `sweeper/force-quit-check`.** Research only: `docs/SWEEPER_FORCE_QUIT_RESEARCH_2026-11-21.md` (an alert push and a Notification Service Extension as the force-quit-proof cancel; AlarmKit-from-an-extension evidence and the two-hour device test that settles it; the planner `excused` gap) and its `ROADMAP.md` → Next entry. No code. |
| `claude/v12-isolate-ab8b22` | **2026-11-17, off `claude/ambassador-header` `05ee0a8`, local, not merged.** The agent connection switched off for 3.5.0 (`FeatureFlags.agentConnection = false`), its two leaks closed, its tests skipping while off, the review notes, listing and privacy text without it; `docs/V12_ISOLATION_2026-11-17.md` has the inventory and the route comparison. The session that started it merges at Marco's word. |
| `claude/ambassador-header` | **The release line for 3.5.0 (21) since 2026-11-17; since 2026-11-18 at `b1a6aa8` with the agent switch-off and the Sweeper accuracy work fast-forwarded in (Release state, above); local, not pushed, not merged into `v11`.** Began 2026-11-12, off the `v12` merge `82bea86`, as a design change waiting on Marco's approval. While signed in as an ambassador the dashboard title is a marigold medal and "Ambassador" with the wordmark's squiggle under it, in place of "Smooth {weekday}" (`ContentView.ambassadorTitle`; Marco's ask that day). Before sign-in nothing changes. The Debug build of `1a4ceaa` is on Marco's iPhone 17 Pro since 15:16 local, over the pre-stamp 3.4.1 (20) build of `f03dce0`; so the merged `v12` tree first reached his phone through this branch. 20 targeted tests green; the full gate was run on its base, not on it. |
| `claude/font-research-22067c` | 2026-11-11, off `v11-master`, docs only, merged into `v11-master` at `fee63ba`. The class-code font research and renders (`docs/FONT_RESEARCH_2026-11-11.md`). Safe to delete. |
| `claude/v11-ui-pass-84648c` | **2026-11-11, off `v11-master` `0936f29`, local, not merged.** Marco's UI pass: one Sweeper title with the switch row, the header button as an alarm glyph with a once-only new dot, the agent in its own Profile "agent" section, the slop cut; then the five asks of the same afternoon (the + and Sweeper swap colours, the "on" row under the title, hovering shapes on ask, a triple-tap backflip of the wordmark, a slightly larger header title), with Simulator photos in `docs/v11-ui/` and `docs/V11_UI_PHOTOS_2026-11-11.md`. The session that started it merges. |
| `claude/v11-test-backend-3b1f1b` | **2026-11-11, off `v11` `ee653d9`, local, not pushed, not merged.** The hostile test of the v11 backend (`docs/V11_TEST_BACKEND_2026-11-11.md`) and its fixes: the front's client-address header, the stray upload sweep, file-name and mime-type checks, `delete-account` in the agent runbook. Deno 898 green. Nothing deployed. The session that started it merges. |
| `claude/v11-phone-c7aaf2` | **2026-11-10, off `agent/connection-v11` `2503a3b`, local, not pushed, not merged.** The phone halves of v11 Phases 3 and 4: drafts polled onto the card, the review sheet, `CanvasSubmissionClient` with the attempt store, the "connected" confirmation and dashboard line (What the app does → "Drafts from an agent"). Compiled and tested; never on a phone, never against Canvas. The session that started it merges. |
| `v11` | **The line since 2026-11-10 (about 07:30 UTC, at Marco's "Yes, push to v11").** `origin/v11` was fast-forwarded from Marco's two commits (the Sweeper page, `CompletionSwipe.Axis`) to the merged tree `f8330ab`: all of `agent/connection-v11` (below) plus the night's three session branches. Marco's other thread pushes to it too; fetch before merging and never force-push. New work branches from here. |
| `agent/connection-v11` | **2026-11-08, off `research/agent-connection-v11` (so off `v10` `4c136b2`); pushed to origin under its own name on 2026-11-10 and merged into `v11` the same morning (equal to it at `f8330ab`).** The build session's branch: the Canvas submit spike (`f5da516`), the Phase 1 backend (`7ca84a5`: `agent-auth`, `mcp`, `agent-snapshot`, migration `20261108090000_agent_connection.sql`, the `AgentStore` contract with PostgREST and memory implementations, `scripts/serve-agent.ts`), the docs. A Claude Code sign-in completed end to end against the dev tunnel the same day (research §8). Never push to or merge into `v10` without Marco's approval. |
| `research/agent-connection-v11` | 2026-11-07/08, docs only, off `v10` `4c136b2`: the v11 agent-connection plan (`docs/AGENT_CONNECTION_PLAN_V11_2026-11-07.md`, revised to cloud-first and phone-submits on Marco's word), the research write-up (`docs/AGENT_CONNECTION_RESEARCH_2026-11-08.md`) and the brief for the build session (`docs/AGENT_CONNECTION_SESSION_PROMPT.md`). Supersedes `research/agent-canvas-via-smooth` (2026-10-30, also docs only). Nothing built. |
| `v12` | **Olisa's line, 2026-11-09 to 2026-11-12; merged into `v11` on 2026-11-12 at `4aadc3c` (the merge commit carries this line), `v11` the base.** `v10` at `4c136b2` plus the degree-progress research (`docs/DEGREE_PROGRESS_RESEARCH_2026-11-09.md`) and the degree feature. Built on 2026-11-09 against a guessed Degree Works host; rewritten on 2026-11-10 against what Olisa captured from his own Path@Penn session: `Degree/` in the Kit (`PathAuditDecoder`, `PathBridge`, `PathDegree`, `PathWhatIf`), `PathPortal`, `AppState+Degree`, `DegreeProgressView`, `DegreeWhatIfSheet`, `FeatureFlags.degreeProgress`. Green on the `tests` workflow, which runs on pushes to it, and built for iOS with `xcodebuild` on Olisa's Mac (Xcode 27.2) on 2026-11-10 (Test baseline); the Debug build of `d2f37a0` read a real audit on Olisa's iPhone 17 the same day (Known gaps). It did not contain `v11`, which branched from the same `v10` commit; the merge of 2026-11-12 (five documented conflicts, keep both; six Swift files read around every hunk, nothing out of place) brought it into `v11`, and 3.5.0 (21) ships with it. **Since 2026-11-11 it also carries ambassador mode and `smooth-ambassadors/`** (the `claude/new-session-b3ylkg` row below; What the app does → Profile → 8). **2026-11-22: `origin/v12` `8fc16c8`+ (the anonymous per-school install count) was merged into the release line `claude/ambassador-header`; `v12` itself is Olisa's and stays his.** |
| `claude/new-session-b3ylkg` | **2026-11-09, `v10` `4c136b2` plus two commits, meant to become `v11`.** (1) `smooth-ambassadors/`: the poster-scan tracker plus the campus ambassador system as a Cloudflare Worker + D1 (private pages per ambassador, tracked links, a founder view with a digest generator, 17 Miniflare tests), drafted here to move to a private repo. (2) **Ambassador mode in the app** (What the app does → Profile → 8): a code-based sign-in in Profile, today's post, a daily local reminder, the planner carve-out. 3697/357 green on the GitHub runner at `85d4234` and the unsigned iOS `xcodebuild` green at `674b89b` (2026-11-10, Test baseline); never on a phone, server not deployed. The Worker's legacy routes were matched to the live site the same day (dashboard byte-identical, `/api/stats` rows identical). Olisa or Marco creates `v11` from it. **2026-11-10, later:** the Sites source arrived as an archive; `scripts/build-sites.mjs` folds the ambassador system into the real single-file Worker (two edits to its `fetch`, a generated section, images byte-identical), `test/sites.test.mjs` runs the original and the edited artifact side by side (14 of 14; `npm test` 28 pass), and the public `/r/{ref}` links replaced the token-bearing ones (Traps). A zip went to Olisa for the ChatGPT session that deploys Sites. **2026-11-11:** deployed to the live Sites project by that session; existing routes and totals checked from here (Known gaps). **Merged into `v12` on 2026-11-11** ("do this in v12", Olisa): `v12` was merged into this branch first (two conflicts, both "each side added a line here": the `DashRoute` cases and these notes), the merged tree was run on the runner, and only then was `v12` moved to it. The "meant to become `v11`" above is history: `v11` is Marco's line and none of this is in it. **Later on 2026-11-11:** school-prefixed codes, then posters, the dashboard link, poster-idea uploads and the Smooth restyle of the ambassador website, all landed on `v12` once compiled (Test baseline). `scripts/build-to-phone.sh` came from the same day. **2026-11-12:** that update is live on the Sites project and was checked read-only from here (Known gaps). |
| `v10` | **Current line (2026-11-03 onward).** `v9` (the no-banner sign-in, the onboarding polish, the composed-day research) plus `origin/v8` `7e004c5` (the tree's recency and follow-up work) plus `phase0/extract-facts-bench`. The merge's Swift run is recorded under Test baseline. |
| `phase0/extract-facts-bench` | 2026-11-03, off `v9`: the extract-facts bench, prompt, schema and parser; the model decision (Haiku 5.5, `docs/EXTRACT_FACTS_BENCH_2026-11-03.md`). In `v10`. |
| `v9` | 2026-11-01 to 11-03: the no-banner sign-in and keepalive, proven on Marco's phone; the onboarding polish merged; the composed-day research. In `v10`. |
| `v8-merge-marco` | **The merge of seven of Marco's branches into `origin/v8` at `63b228f`, 2026-10-23; not compiled, not pushed, not yet fast-forwarded into `v8` (the plan is `docs/MERGE_PLAN_MARCO_2026-10-23.md`).** In order: `fix/submission-status` (the module-row id veto and the Gradescope title scan), `fix/canvas-signin-bulletproof` (the analytics-cookie diagnosis and `-LHFSessionDiagnostics`; no behaviour), `v8-launch-prep` (its handoff doc only), `parked/missing-login-banner` (the banner and renew-on-open when the cookie item is gone), `parked/gradescope-unverified-submission`, `v8-server-exam-dates` (needs a `sync` deploy from `v8`, v14 or later, before the app sees anything) and `codex/automatic-canvas-login` (the PennKey saved automatically after a verified sign-in; the vault becomes a repair tool; the owner's reversal of 2026-10-23, see Stay signed in). Not merged: `parked/launch-submission-refresh` (would also post turned-in and grade notices at launch on `v8`) and `parked/ask-course-sync-fixes` (conflicts with the 2026-10-23 announcement window). Docs conflicts resolved by keeping both sides with their dates. Deno 428/0 here; Swift predicted 2723, unverified. Safe to delete once it has compiled and been fast-forwarded. |
| `v8-merge-loud-alert` | **The merge of `origin/v8` (Olisa, 10 commits of 2026-10-19, through `55a9203`) and `origin/v8-loud-alert-actions` (Marco: `75dc7aa`, `e3f9af8`, `5cdb4cc`), 2026-10-20; fast-forwarded into `v8` at `4aab3eb` once it compiled green. Safe to delete.** Decisions made by the overseer: one Ed task pass (Marco's, given Olisa's posting day, twin check, quota stop and a summary), one past-due rule for announcement tasks (Marco's `isHiddenAnnouncementTask`; `isExpired` back to the `.event` rule), Olisa's retry cap, quota stop, back-off and summaries kept in the Canvas loop, Grade Watcher stays hidden, Marco's `project.yml` kept. Rows the brief `announcement-ed:` reading wrote stay as inert `.canvasAnnouncement` rows. |
| `v8-launch-prep` | **Marco's launch-prep work, on `v8` at `e2672eb`** (2026-10-09/10): source links on cards, the 10-minute reminder, assignment names in reminders, the sign-up backlog rule, the real announcements list with Ed rows, the ask search / excerpt / follow-up / citation work, the copy cut, saved due-date edits, deleting your own tasks, the widget fixes and ten small fixes. It does not change sign-in or the sync: `sync()`, `syncGradescope` and `connectCanvas` are byte-identical to `e2672eb`. Compiled for iOS; only the first four items have been on a phone. Merged into `v8` on 2026-10-10 (pull request 9); kept as a branch because these notes cite it. |
| `v8-announcements` | **Pushed to origin 2026-10-18 as one commit on `v8` at `beed156`; not merged into `v8`.** Grade Watcher hidden (flag off, code and the grade fetch kept), the megaphone in the header, Olisa's sign-in lines back under canvas in DEBUG builds, "sign in to canvas" when no login is saved, announcement and Ed tasks as cards (per class, hidden once past or stale, deletion-flagged, deduped), the megaphone sheet redesigned (found cards and the past 7 days of announcements under one class filter), exam cards from feed / announcements / syllabus, the loud 10-minute alert (with the time-sensitive entitlement), and "the vault". `v8-loud-alert` and `v8-exams` were folded in as patches, so those two branches hold nothing extra. Its four local WIP commits were squashed into that one commit before the push. 2230/206 green. The last build installed on Marco's phone predates the sheet and the rules; the current build waits on the phone being reachable. Sign-in and sync files are byte-identical to `v8`. |
| `v8-loud-alert-actions` | **Pushed to origin 2026-10-19 as one commit `e3f9af8` on `v8-announcements` at `75dc7aa`; no PR, not merged. The AlarmKit alarm (with its custom sound) is a second commit, pushed the same day.** "Berserk mode": "turned in" and "open in canvas" buttons on the loud 10-minute alert, with the notification delegate installed at launch, and on iOS 26 a real AlarmKit alarm in place of the buzzes (What the app does → Profile → reminders). A build from before the review fixes was installed on Marco's iPhone on 2026-10-19 at 15:21. Separate from `fix/submission-status`, which branches from the same commit. Sign-in and sync files are byte-identical to `75dc7aa`. |
| `fix/submission-status` | **Pushed to origin 2026-10-19 as one commit on `v8-announcements` at `75dc7aa`; no PR; merged into `v8-merge-marco` on 2026-10-23 (not compiled).** Why submitted work can read "not done" (Traps, the three 2026-10-18 entries; Known gaps, "Turned-in state"). Lands two accuracy fixes with their tests: module rows with a different Canvas assignment id no longer collapse into a calendar row (`AssignmentDeduplicator`), and a Gradescope assignment's name no longer counts as its status, on the list row or the detail page (`GradescopeHTMLParser.removingTitle`). Also pins section-override rows through `isCompleted` and corrects the `submittedCanvasAssignmentIDs` doc comment. `syncGradescope`, `sync()`, `connectCanvas` and every sign-in and sync file are byte-identical to `75dc7aa`. Mac tests and an iOS Debug compile only (Test baseline); never on a phone. |
| `parked/launch-submission-refresh` | **Parked, do not merge without Marco's say (Olisa's too: it moves his sync).** One commit `56d27b9` on `75dc7aa`, pushed to origin 2026-10-19 (no PR), 2233/207 green on its own: the iOS dashboard runs the session half of its refresh once at a cold launch, so a submission made since the last refresh is seen at once instead of after the first 5-minute tick. It also brings a full Gradescope scrape, the course-knowledge/Ed sync and the silent-renewal checks forward to launch, as a resume already does, and `fix/canvas-signin-bulletproof` edits the same `ContentView.refresh`. |
| `parked/gradescope-unverified-submission` | **Was parked; merged into `v8-merge-marco` on 2026-10-23 (not compiled).** One commit `5847e02` on `75dc7aa`, pushed to origin 2026-10-19 (no PR): a Gradescope detail page that fails to load (timeout, 5xx) keeps the row's last known "submitted" instead of turning it back to not done (`GradescopeClient.FetchReport`, `preservingUnverifiedSubmissions`). It edits one line of `syncGradescope`, the sync Marco said not to touch. 2240/206 green on its own. |
| `v8-server-exam-dates` | **Local, 2026-10-18, one commit on `75dc7aa` (the `v8-announcements` commit, pull request 10's head); not pushed; merged into `v8-merge-marco`, see that row.** (Merged into `v8-merge-marco` on 2026-10-23, Swift not compiled; Deno 428/0 there. The deploy note below still stands: `sync` v13 is live without it, v12's source plus the NUL guard; a deploy from `v8`, v14 or later, would carry this, with Olisa's go.) The exam dates `extract-profile` already stored now reach the app: `sync`'s manifest carries `examDates` per course (`profileRowToWire` and `isoDayOf` in `backend/supabase/functions/_shared/`, `backend/PROTOCOL.md`), `CourseProfileWire` and `CourseGradingProfile` keep them (decoded leniently, an older server or an old saved knowledge base still loads), and `SyllabusExamRows` prefers a dated server exam over the on-device parse under the same `syllabus-...` id. 2270/208 green; compiled for iOS (Debug, generic device); never on a phone. **The backend half needs a deploy before the app sees anything, and nobody has approved one.** It touches one function, `sync` (`node backend/scripts/deploy-function.mjs sync`): the other functions import the edited `_shared` files but do not call the changed code. A deploy is a production change to the live Supabase project, so it needs Marco's explicit go, and Olisa should be told first because `sync` is the call every install makes. The Deno tests for it were written but not run (no Deno on this Mac); the new cases were run only under Node 24 with a `Deno.test` shim. |
| `olisa-grade-watcher-beta` | Local, 2026-10-15, superseded: Olisa's `ba75e97` plus a grades button and a "beta" tag, uncommitted in `.claude/worktrees/olisa-latest`. Grade Watcher was removed three days later, so nothing there needs merging. |
| `parked/ask-course-sync-fixes` | **Parked, do not merge as is.** Fixes to the course-material sync written on 2026-10-09 and set aside when Marco said not to touch the sync: a half-failed sync no longer erasing documents, a 403 on one course no longer aborting all, 120 page bodies with the front page first. Its commit message lists what an independent review found still open, including one regression and two server-side prerequisites. |
| `parked/missing-login-banner` | **Merged into `v8-merge-marco` on 2026-10-23 (not compiled); it had been parked since 2026-10-18, written for Olisa to review.** On `v8` at `beed156` (2026-10-18). When the saved Canvas cookies are removed entirely (Grade Watcher's rejected fetch, the DEBUG "simulate canvas logout"), `SessionCookieStore.isExpired` reads false, so `canvasSessionExpired` stays false: no refresh banner, no renew-on-open, the saved PennKey password never used. Marco's phone sat signed out from 2026-10-10 to 2026-10-18 that way. The fix adds `canvasLoginEverCaptured` to `AppState` (persisted, set on a login or a renewal, cleared by disconnect, inferred once for older installs from a saved password, the stay-signed-in offer or saved cookies) and ORs a "login is missing" rule into `refreshCanvasSessionExpiredState`; `isExpired` is deliberately unchanged. 1994 tests / 190 suites green with `swift test --no-parallel`; the iOS Debug build succeeds; not run on a phone. |
| `v9` | **Current line (2026-11-01 onward).** `origin/v8` at `019e1a5` plus the probe-before-expired sign-in fix: the 24-hour cookie rule no longer decides "signed out" on its own, Canvas is asked first (`CanvasSessionProbe`), background and foreground renewals keep separate cooldown slots, a background timeout is `.timedOut`, and the refresh banner needs a real verdict. `docs/SIGNOUT_2026-11-01.md` is the record. 3420/328 green; on Marco's phone since 2026-11-02, where an aged launch answered `session probe: alive` with no banner (the cooldown-split and disconnect-during-probe checks are still unit-tested only). Since 2026-11-02 (`e9a2c71`) it also holds the owner's no-banner rule: the sign-out banner is gone for good, replaced by a quiet status line the clock can never trigger; silent re-login runs on every open; keepalive probes; the hidden renewer taps Duo's trust and push buttons itself. `ec926a9` merges Marco's `onboarding-polish-2026-10` (PR 19) into it. 3442/329 green; the no-banner build is on Marco's phone, device checks pending. New work branches from here. |
| `v8` | The line from 2026-10-02 to 2026-11-01; 3.4.0 (17) shipped from it. `V7` plus Ed Discussion ingestion (`docs/ED_DISCUSSION.md`), the sign-out fix, the Chrome extension's Swift half, the announcements-for-ask work, and, since 2026-10-23 21:23 (`fb3ed94`, Olisa's `v8-merge-marco`, `docs/MERGE_PLAN_MARCO_2026-10-23.md`), seven of Marco's branches (`fix/submission-status`, `fix/canvas-signin-bulletproof`, `v8-launch-prep`, `parked/missing-login-banner`, `parked/gradescope-unverified-submission`, `v8-server-exam-dates`, `codex/automatic-canvas-login` = PR #11) plus three fresh patches (`launch-refresh-rework`, `course-sync-salvage`, `ed-tabs-restore`). Its author did not compile it; compiled on Marco's Mac the same night: 2736/246 with one stale structure test (Test baseline). PR #13 (`fix/megaphone-every-class`) merges this tip and is the next thing to land. |
| `fix/megaphone-every-class` | **2026-10-23, off `v8` `a480eb1`, local only, for Olisa's review.** The megaphone fixes Marco asked for (every class, finished-twin finds, the keep-check, Ed staff posts by judgment), the `extract-announcement` relevance field and empty-answer fix (not deployed), and `fix/ed-posts-durable` merged in. Write-up: `docs/ED_AND_MEGAPHONE_PLAN.md`. 2719/246 green; not yet run on a phone. Built app kept at `build/megaphone/Smooth.app` in its worktree (`.claude/worktrees/megaphone`). |
| `fix/ed-posts-durable` | 2026-10-23, off `v8` `a480eb1`, local only (`d4b9a04`), merged into `fix/megaphone-every-class`. Ed posts are no longer deleted by the course-material collector or by a failed `/tabs` lookup. |
| `V7` | The line from 2026-09-23 to 2026-10-02. Contains all of `v6`, `v5`, `V7-polish` and `v8-features`: the session-persistence work, the Settings trim, the todo · all · prev switch and class filter, multi-school sign-in, and (2026-09-27, `df759f8`/`a16ea07`, from the since-deleted `v7-olisa-session`) Olisa's `39b2fff` session logic restored for Penn. 3.0.0 (11) was archived from `ddef468`. New work branches from here, and lands back here. |
| `v8-ann-rules` | **Local, 2026-10-18, off `v8-announcements` at the WIP commit `80c21ec`; not merged or pushed.** The announcement-task visibility rules (past tasks leave the dashboard instead of moving to prev, undated tasks age out after 7 days, same-day class reminders are not cards, the Ed pass reads only posts from the last 14 days). Written to be merged into `v8-announcements` as a patch, and applied there on 2026-10-18, so it holds nothing extra. 2207/203 green on its own; compiled for generic iOS (the phone was unreachable), not installed. |
| `origin/v8` (as of 2026-10-08) | Olisa's Ed Discussion work (four commits, 2026-10-02), on top of `origin/V7`; not merged. It rewrites the staleness line inside `SessionCookieStore.load` and adds a `.ed` service, so a sign-in fix that edits `load` will conflict with it. `origin/V7` is also one commit ahead of the 3.0.0 (11) source (`9769286`, DEBUG owner rows in Settings). Marco's note of 2026-10-08, kept for its dates; since 2026-10-10 `v8` is the line and carries all of it (see its row above). |
| `v8-dice-toggle` | `V7` as of 2026-09-24 with the dashboard's dice "pick one for me" button (`PickAssignmentSheet`, `DashboardViewModel.pickCandidates`). Kept on purpose, not for merging as-is; see `ROADMAP.md` → Tried and parked. |
| `v8-features`, `V7-polish` | Feature branches, fully merged into `V7` (fast-forward). Safe to delete. |
| `penn-data` | **Orphan branch, never merge (2026-11-26).** One JSON pack per undergraduate program (`packs/<CODE>.json`, `programs.json`), parsed from Path@Penn's public templates by `scripts/penn-catalog/build-packs.ts` on a runner. It keeps its history so a commit shows what Penn changed. The `degree-advisor` function reads it at the commit pinned in `_shared/degreePlanner/packData.ts`; moving the pin is a deploy and needs a person's go. |
| `penn-data-raw` | **Orphan branch, never merge (2026-11-26).** The raw templates (`programs/<CODE>.xml`), replaced whole (force-pushed) by each `[programs]` run. Fetch it to develop the parser: `git fetch origin penn-data-raw && git archive FETCH_HEAD \| tar -x -C <dir>`. |
| `update-manifest` | **Orphan branch, never merge.** Holds `lhf-update.json`, the live update policy the shipped app fetches from raw.githubusercontent.com; edit it from GitHub's web UI to lift or set a version floor. |
| `v6` | The line from 2026-09-16 to 2026-09-23: `v5` plus the gated Canvas access-token plumbing and stay-signed-in. In `V7`. |
| `v5` | The **App Store submission line** that uploaded 3.0.0 builds 7–9 (2026-09-06 to 2026-09-16): `assistant-ui` + `v3.5` + the ask knowledge engine, the backend, the Locust onboarding, the update gate, the Smooth redesign and dark mode. In `V7`. |
| `codex/redesign-v5`, `codex/fire-dark-mode`, `codex/smooth-header-layout`, `codex/assignment-pop-empty-celebration` | Marco's design branches (Smooth redesign, "after sunset" dark mode, header and completion polish); `docs/DARK_MODE_HANDOFF.md` and `docs/SMOOTH_INTRO_AND_APP_POLISH_HANDOFF.md` are his notes. Merged into `v5`. |
| `assistant-ui`, `onboarding-walk`, `update-gate` | ask and "the tree"; the Locust intro and onboarding walk; the update gate alone. All folded into `v5`. |
| `v3.5`, `v4`, `v3`, `claude/v4-github-repo-kvu0e0` | The 2.x era: the SwiftData ledger, Grade Watcher, readings-only courses, iCloud Tier 2, background refresh, the Mac tier, per-course reminders, semester rollover. Carried uploaded (never live) 2.0.x builds. In `v5`. |
| `origin/v2.5` | Former ship line, 1.1.1 build 3, Grade Watcher gated off. |
| `main` | Old: 1.0.0 App Store prep. Not the ship line. |
| `v2.75` | Unmerged macOS sidebar/landscape work that exists nowhere else. |

`claude/*` branches on the remote are agent working branches from August;
none is a ship line.

## Known gaps

- **Friends in your classes: the backend is built and not deployed, and no
  phone code exists** (2026-12-19, `claude/friends-2026-12-19`; green on the
  runner, Test baseline). Two functions (`penn-verify`, `friends`), twelve
  `friend_*` tables in migration `20261219090000_friends.sql`, and
  `delete-account` taught to remove them. Nothing has been applied to the
  live project, no secret exists (`LHF_FRIENDS_PEPPER`, `RESEND_API_KEY`,
  `LHF_FRIENDS_EMAIL_FROM`), no Resend account or sending domain, no APNs
  key. `docs/FRIENDS_BACKEND.md` is the design, the threat model and the
  deploy checklist; `backend/PROTOCOL.md` → "Friends" the contract;
  `docs/FRIENDS_PRIVACY_PROPOSED.md` the policy text, deliberately kept out
  of `docs/PRIVACY.md` until something ships. **It reverses the privacy
  posture for anyone who turns it on** (a named profile, a Penn email, a
  keyed hash of their number and their friend graph on the server), which
  is Olisa's and Marco's decision before any deploy. What no test can show:
  a real email through Resend, a real APNs push, the PostgREST store
  against a live database (its query shapes are pinned, its results are
  not), and whether `enrollments.last_seen_at` within 45 days is the right
  meaning of "current". Known weak points, on purpose: the name is the one
  Canvas shows, sent by the phone, so a modified client can lie; phone
  numbers are unverified and the first claimant holds one; a Canvas site
  named like a course code ("TAP 2028") passes the server's class filter.
  An independent read of the first version found one serious hole (a
  suspended or blocked student could leave and rejoin clean) and six smaller
  ones (`docs/FRIENDS_BACKEND.md` → Deletion, Threat model); the fix keeps
  keyed-hash markers of suspensions and blocks after a profile is deleted,
  which is the one thing this feature does not delete, and the proposed
  privacy text says so. A phone change does not reset matches, on purpose
  (a reset only on success would reveal whether a number is registered).
  Not built: adding a friend by link or QR, an admin screen (reports are
  read with documented SQL), a scheduled sweep (it runs inside `match`).
  The front end is three mockup directions (`docs/friends-ui/index.html`).
  **Olisa picked C on 2026-12-19** ("C, as recommended": the class sheet,
  with A's blue line in the opened card); Marco's word is not recorded.
  `docs/friends-ui/BUILD_SPEC_C.md` is the phone build spec.
  **The phone side is built the same day at his "Yes, build it", behind
  `FeatureFlags.friends = false`** (so nothing changes in the app until
  the flag is flipped, and a normal build makes no friends request): the
  Kit rules in `LowHangingFruitKit/Friends/` (E.164 and the hash, the name
  check, wire types, snapshot and cache, the "who took" question matcher),
  `FriendsClient`, the foreground pass in `AppState+Friends.swift`, and the
  screens (`ClassSheet`, `FriendSheet`, `FriendsPage`, `FriendsBoopBar`,
  `FriendsUIContext`; the count after a card's class code, the blue line
  in the opened card, counts in the class filter, the people count on
  degree rows, the degree chat answering "who took cis 2400?" on the phone
  with no request to the planner). DEBUG: `-LHFDemoData -LHFFriendsDemo`
  turns it on with invented friends; add `-LHFShowFriends`,
  `-LHFShowClassSheet` or `-LHFShowFriendSheet`. **Seen in the iOS
  simulator** on sample data: home with counts and the boop bar, the opened
  card's line, the class sheet (from the launch argument and from a tap on
  the code), the friend sheet, the Friends page, the degree row's count.
  **Not seen or not run**: the setup steps (email, code, number, contacts
  permission), the degree chat's local answer (typing into the field did
  not take in the simulator session; it is pinned by tests only), a boop
  sent, block and report, the long-press emoji row, the boop bar's swipe,
  dark mode, a phone, real contacts, real Canvas (the name read from
  `/api/v1/users/self/profile` and concluded courses copy
  `CanvasOwnSections`' request pattern and have never met Canvas), and any
  server. Building it changed the server once: a candidate in a `match`
  answer now carries the caller's own hash that matched, because without
  it the phone could only check a verified name against the whole address
  book. Left as built: the boop bar shows on every tab; the Friends page's
  title is lowercase where other pages capitalise; the class filter says
  "· 2 friends"; first and last name are asked only when Canvas gives none.
  **Later the same day, three asks of Olisa's** ("there should also be
  button for this in the top right of degree mode where you can see friends
  in each class and edit settings. you should also be able to set up a
  profile picture and boop people at this page", then "the term shouldn't
  be boop it should be 'tap'"): (1) every word a student reads is **"tap"**
  ("tap", "tap back", "tapped", "maya tapped you"); the wire action, the
  tables and the Swift names stay `boop`, and a test keeps "boop" out of
  `FriendsCopy`. (2) A `person.2.fill` squircle in the degree header, left
  of its two neighbours, pushes the Friends page (`showFriends` in
  `DegreeProgressView`). (3) The Friends page opens with the student's own
  picture and name, then "in your classes" (each class with its friends and
  a tap button beside each), the friends list with tap buttons, then the
  settings. (4) **Profile pictures**: `FriendAvatarImage.prepared` makes a
  256 px square JPEG of at most 60,000 bytes from the pixels (no source
  metadata); `avatar_set` / `avatar_delete` / `avatar` on the `friends`
  function; table `friend_avatars` (migration `20261219100000`, cascading
  from the profile, so removing it, leaving or deleting the account takes
  it away); served only to the owner and to people who already see them in
  their friends list, every other id getting the same `{jpeg: null}`.
  `FriendAvatarCache` keeps fetched pictures on the phone by id and
  version. Runner: Deno 1392 / 0, `friends: 51 checks passed`. In the
  simulator: the degree button opened the page, and "tap jordan" turned
  every row of his to "tapped". **Not tried**: picking a photo (the picker,
  the upload, a friend's picture drawing) and the long-press emoji row.
  Known: after a reinstall the student's own picture shows as initials
  until set again (status carries a version, the phone fetches by friend
  id); pictures are moderated only by report and suspension; the second
  migration must be applied before the functions are deployed, or `list`,
  `match` and `status` answer 500. The picture is new personal data:
  `docs/FRIENDS_PRIVACY_PROPOSED.md` and the privacy label section of
  `docs/FRIENDS_BACKEND.md` say so, and the live policy is unchanged.
  **Growth, 2026-12-19/20, Olisa: "by default, people should be in and
  have the ability to turn it off", then "all of your suggestions about
  leveraging growth, including the widgets, make those as well".** All
  still behind the flag, nothing deployed. (1) **On by default at the end
  of setup**: the setup's last step shows the switch on and "done" sends
  it; nobody is visible before that, an existing profile is never flipped,
  and the server's own default stays false. This reverses "opt-in, off by
  default"; `docs/FRIENDS_PRIVACY_PROPOSED.md` and "The privacy decision"
  in `docs/FRIENDS_BACKEND.md` say so. (2) **Invites the student sends**:
  an empty class sheet offers "invite someone in CIS 1210", any class
  sheet has "share to class chat", and Friends → "invite friends" lists
  the contacts not on Smooth with an invite button each
  (`FriendsInvitePage`, `FriendsInvite`, `FriendsNotOnSmooth`; the list is
  made on the phone, held in memory, and matched to friends by first name
  because the phone keeps no hash for a confirmed friend, so a contact who
  shares a friend's first name is left off it). The server never learns
  who was invited. The link is the App Store link:
  `FriendsInvite.useLandingPage` is false until someone confirms
  `docs/site/join.html` is hosted. (3) **Locked counts**: a student who
  finished setup with the switch off gets `locked: {code: n}` from `list`
  and `match` (counts only), the card shows the count, and the class sheet
  says "n friends in this class · turn on to see who"
  (`-LHFFriendsLockedDemo`). (4) **Joined**: a friend new since the last
  cached snapshot is announced once in a dashboard line and, when the app
  is not active, a local notification (`friends:joined:`); since the pass
  runs in the foreground the notification will rarely fire, and the
  server's `friend_joined` push (behind `LHF_FRIENDS_PUSH_ENABLED`) is the
  real carrier, which the phone does not handle yet. (5) **Registration
  season**: a cobalt line on the degree tab in Penn's windows, "n friends
  took classes you're planning · see who" (`FriendsRegistrationPrompt`,
  `-LHFFriendsRegDemo`). (6) **Share schedule**: a 1080×1920 image of the
  term's class codes with the wordmark (`FriendsScheduleCard`,
  `FriendsScheduleShare.swift`), from the degree term block and the Friends
  page. (7) **Widget**: `WidgetSnapshot.friendsToday`, drawn as "n friends
  in today's classes" on the medium and rectangular widgets. (8) **Term
  digest**: once per term, "n friends are in your classes this term"
  (`-LHFFriendsDigestDemo`). The agent that wrote 5 to 8 was cut off by a
  network error near its end; its work compiled, and the overseer fixed a
  duplicated test suite and two source scans. **5366 tests / 582 suites,
  the one known red; Deno 1397 / 0; simulator build green.** Seen in the
  simulator: the locked class sheet, the registration line, the digest
  line. **Not seen**: the setup flow with the switch on, any share sheet,
  the Messages composer, the invite list, the schedule image, the share
  glyph on the degree term block (not visible in the one screenshot
  taken), the widget line, a joined line. Not built, on purpose: a tap
  from a non-friend ("someone tapped you"), which needs strangers to be
  able to tap, and the ambassador tie-in, whose post bank is Olisa's two
  posts on a site this session cannot deploy.
  **2026-12-20, later.** Invites rotate between the lines Olisa picked
  (`FriendsInvite.messageOptions`, five for a class, two for the class
  chat; a line that says other people are already in the class is offered
  only when friends are; the pick is drawn once per sheet). The profile
  picture has a crop step at his word ("you should be able to choose the
  cropping and place the picture"): `FriendAvatarCropSheet` (drag and
  pinch inside the square), `FriendAvatarCrop` (Kit, the rect and clamp),
  `FriendAvatarImage.prepared(_:crop:)`. `docs/site/join.html` carries the
  logo for link previews and forwards to the App Store after 0.9 s; it has
  no host (the repo's Pages address answers 404), so invites still send
  the App Store link, whose preview is Apple's first screenshot. Whether
  Messages keeps the logo once the page forwards is unproven. Five tap
  animations were drawn for him to choose from (an artifact, not in the
  repo); none is built. 5376 tests / 583 suites, the one known red; on his
  phone. Unseen: the crop sheet's feel, every share sheet.
  **Peek** (Olisa's pick of the five, 2026-12-20): the first time a pending
  tap is shown while the app is active, the friend's picture leans in from
  the right edge with the emoji, waves three times and leaves, and the
  "tap back" bar is held until it has (`FriendsTapPeek.swift`,
  `FriendsTapArrival` in the Kit, announced ids in `friendsTapAnnouncedV1`).
  One haptic, none under Reduce Motion, `-LHFFriendsPeekDemo` replays it.
  Frames of it were seen in the simulator (picture in, hand mid-wave, bar
  held back); the motion itself was not watched. 5382 tests / 584 suites,
  the known red and the known ledger flake.
  **Same professor** (Olisa, 2026-12-20: "show you when your friends have,
  in the past, taken a class with the same professor"): a past class may
  carry its section (`section` on a `past_courses` item, from the Canvas
  concluded course's name; migration `20261220090000_friend_professors.sql`
  adds the column and the shared cache `friend_course_instructors`, public
  data with no user id). `_shared/friendProfessors.ts` reads Penn Labs'
  public course answer for the semester, keeps lecture instructors only,
  and `took` / `friend` answers mark `sameProfessor: true` when the
  friend's lecture instructor then is one of the caller's now (a section
  on each side, or every lecture section sharing one instructor). Only the
  mark is sent. At most 6 lookups a request; `LHF_FRIENDS_PROFESSORS=0`
  turns them off. Phone: a "same professor" tag in the class and friend
  sheets, and "maya took this with your professor" on an opened card when
  no friend is in the class now (`tookWithProfessor` on the snapshot, one
  `took` call per foreground pass). Deno 1420 / 0, `friends: 60 checks
  passed`, Swift 5391 / 585 with the one known red. Penn Labs' real answer
  for a past semester was read once from the Mac (2025C CIS-1210: sections
  with `activity` and `instructors[{id,name}]`) and matches the parser.
  Seen in the simulator: the tag on the class sheet. Unseen: the card
  line (every sample class has a friend in it), a real lookup. Known:
  `catalog.ts` was touched (`fetchPennLabsCourseJSON`), which `sync` and
  `ask` also bundle; a Canvas past course whose kept name has no section
  falls back to the one-instructor rule; three migrations now precede the
  functions at deploy.
  **Two phones in a box (2026-12-30, Olisa: "come up with a closed system
  in which you can test this feature's functionality and then improve on
  it"; he chose the two-simulator rig over a simulated campus).**
  `scripts/friends-box.sh up` starts `backend/scripts/serve-friends.ts`
  (the real `penn-verify` and `friends` handlers on 127.0.0.1:8787 over the
  in-memory store, codes written to a file where email would go, Penn Labs
  answered from `backend/test/fixtures/friends-box/`, a bearer `local-<name>`
  as the user; it refuses to start with Supabase credentials in the
  environment), boots two simulators as "alice" and "ben" with each other's
  number in Contacts, and launches the real app in a DEBUG box mode
  (`-LHFFriendsBox <url> -LHFFriendsBoxUser <name>`, `FriendsBox.swift`;
  while set, every backend call goes to the box and none to production).
  `code <email>`, `relaunch`, `state`, `down`. Deno 2.9 is at
  `~/.deno/bin/deno` on Olisa's Mac (not on PATH); the Deno suite can now
  run locally. **First run, driven by hand through the simulator:** setup
  on both phones (code, number, contacts, switch on at done), the mutual
  match and the name check, the count on the card, the class sheet with
  "same professor" from a real lookup against the fixture, a tap, the Peek
  on the other phone, tap back, the friend sheet, the invite share sheet
  with a rotated line, and a block that emptied both phones. **Found and
  changed:** (1) contacts were uploaded once a day, and the server keeps no
  number that is not a student's, so a friend who joined after you stayed
  invisible until your next upload: now hourly, and every 15 minutes for
  three days after setup or after an invite sheet opens
  (`FriendsPassRules.fastMatchSpacing`, `friendsFastMatchUntilV1`); (2) the
  later joiner sat as an undecided candidate, since `list` carries no hash
  to check a name against: a waiting candidate now triggers an upload in
  the same pass; (3) the class sheet's title repeated the code in lowercase
  when no name was known: "who's here"; (4) the friend sheet called a
  current class "took what you're planning": "took your classes"; (5) setup
  did not fit the half sheet on an iPhone 17: full height during setup.
  **Seen and not changed:** after "send code" and "check" the next field is
  not focused; a tap back shows on the first phone only at its next pass
  (up to ten minutes); the block confirmation shows no cancel button in the
  accessibility tree; the very first friend may not raise a "joined" line;
  a student who has not set up sees no hint on the dashboard that the
  class code is tappable. **Not run in the box yet:** the photo crop and
  upload, report, the not-on-smooth list and Messages, locked counts,
  leave and rejoin, hide a class, the widget. 5392 tests / 586 suites with
  three date-dependent reds outside friends (the two beside the known one
  appeared with the calendar reaching Dec 30, per a run of unmodified HEAD
  by the rig's builder; not investigated).
  **Second pass, the same day.** Run in the box: the photo (picker, drag,
  pinch, upload, the friend's phone drawing it), hiding a class, locked
  counts and "turn on to see who", report and block, leave, and a
  reinstalled phone picking its setup back up from the server. **Changed:**
  the class sheet is full height only while a setup step is unfinished (the
  locked view had inherited it); `@FocusState` moves the cursor to the code
  field after "send code" and to the number after "check"; opening the
  class sheet, the friend sheet or the Friends page, and a return to the
  foreground, run a light `list` refresh (`friendsRefreshTaps`, 20 s / 60 s)
  so "tapped" does not go stale; the launch `settings` read is skipped when
  the acknowledged switch matches; a student who has not set up gets one
  dismissible dashboard line, "see who's in your classes"; a dated empty
  snapshot is restored after a relaunch, so the first friend raises the
  joined line. **`nudge`** (server, `list` only): true when someone who has
  the caller's number has joined and the caller has no row back, with no
  identity and no count, so the earlier joiner uploads on the next open
  instead of within the hour; seen in the box (list, match, confirm on one
  relaunch). A nudge that outlives the upload it caused (a one-sided
  contact) is `spent` on the phone until a `list` comes back without it
  (`FriendsPassRules.nudgeIsNews` / `nudgeSpent`), or every pass would
  upload the address book. A mistake to remember: the server log prints two
  lines per request, and one photo upload was reported to Olisa as two.
  **Not run in the box:** the not-on-smooth list's Messages composer (a
  simulator cannot send texts), the widget, the stale-"tapped" refresh by
  hand, push.
  **System B, the simulated campus (2026-12-31).**
  `backend/scripts/friends-campus.ts` (`scripts/friends-campus.sh --students
  300 --seed 1`; `backend/test/friendsCampus.test.ts` runs 60 students on
  two seeds in CI) generates students, friend groups, contact lists and
  classes, drives the real handlers through adoption rounds, and checks
  every answer against an oracle built from the world, not from the server.
  300 students on three seeds and 1,000 on one: **0 violations** (mutual
  only, hidden both ways, blocks, leave, no enumeration, no foreign hash,
  section or email in any body); broken copies of the server are caught.
  **Changed because of it:** a third of students carried a nudge no upload
  could answer (a one-sided contact), which the phone's spent rule then
  silenced. `nudge` now means "matched you since your last upload"
  (`last_match_at` on the profile, migration `20261231090000`, **not run on
  Postgres from the Mac: no Docker image; CI's SQL job is the check**), and
  that count went to 0 with every earlier-and-new pair connected within two
  opens (93% before). Two doc errors fixed (the tap cap is a 24-hour window
  from the first tap and counts refused taps; "TAP 2028" does pass the
  server's class filter). **Its growth numbers are the model's, not
  Penn's:** about 95% of joined students see a friend even at 5% adoption
  because joiners are friends of joiners; half of class cards have a
  friend at full adoption. **Open, Olisa's:** a friend saved under an
  unrelated name ("Roomie") never connects; the model assumed 8% of cards
  and lost 15 to 17% of pairs.
  **Answered 2027-01-01: ask the student.** A saved name that does not
  match is no longer a silent `reject`: the pass keeps a
  `FriendsNameQuestion` in the snapshot and the Friends page shows "is this
  them?" (`"Roomie" · Ben Carter`, yes / no, three at a time). Yes is
  `confirm`, no is `reject`; the server is unchanged. The saved name never
  leaves the phone (a test scans request bodies, the widget snapshot and
  which source files name the field). A card with no name at all is still
  rejected; a waiting question does not count as a reason to upload; a
  contact asked about or answered yes to is kept out of "not on smooth"
  (`friendsConfirmedSavedNamesV1`, phone only). In the simulation the stuck
  share fell from 17% to 2 to 3% with four planted impostors refused; in
  the box one question was answered yes and the friend's "joined" line
  followed. `-LHFFriendsAskDemo` shows it on demo data. The box's course
  fixtures now stand for "now" whatever the date (the new year made the
  handlers ask for 2027A and "same professor" went quiet in the rig).
  5,417 tests / 591 suites green alone on Olisa's Mac that day, the three
  date-dependent reds of December gone with the date, unexplained.
- **Degree chat, second pass from real conversations (2026-12-13, later;
  uncommitted when written, server half NOT deployed).** Olisa asked "what
  classes do I have for next sem" and was told "2 cu planned" over 4.5 cu of
  registered classes: the brief listed only terms up to the current one under
  SEMESTERS and only planned courses under PLAN. Now a term ahead is listed
  as "(registered, not started)" and each PLAN line reads "N cu in all |
  registered: … | planned: …"; an applied in-progress course is "(in progress
  or registered)", not "(now)". **`-LHFDegreeAsk "<q1|q2;;q3>"`** (DEBUG,
  `AppState+DegreeAskScript.swift`) runs real conversations on a phone
  through `askDegreeAdvisor(editing:)`, which commits nothing and fetches no
  what-if, and writes `degree-ask-results.json` beside
  `degree-advisor-last.txt`; a DEBUG build also keeps the last request body
  as `degree-advisor-request.json` (real student data: never into the repo).
  Fifteen conversations on Olisa's phone against version 14 found: **every
  whole-plan question died with "CPU Time exceeded"** (the phone shows
  "couldn't reach smooth." after about 20 s). `solve()` rescanned every
  course on every greedy step, and version 14's dearer comparison pushed it
  past Supabase's CPU allowance; it is a max-heap now (0.5 s to 0.12 s warm
  on the captured request, identical output), with a cap on petition-pair
  solves and a compute budget that skips later detail passes. So version 14
  is broken for plan questions until the next deploy. Also: the prose scrub
  wiped true answers ("have I taken CIS 1210", "what am I taking right now"
  came back as the empty fallback) and now removes only sentences that
  recommend; a stray "</answer>" reached the phone and tags are stripped;
  "recommend a class for my math and natural science elective" was answered
  "check Path@Penn", so the old path gained a `lookup` round
  (`_shared/degreeSuggest.ts`): the model names attribute codes or subjects,
  the server reads Penn Labs' list, drops taken and unsuitable courses, ranks
  by sections, and a second call answers from CANDIDATES. Known: the phone
  may refuse an `add` of a candidate that is not in its own addable list;
  the lookup round and the heap have run only under the esbuild and node
  harness. The tell for the CPU fault: "CPU Time exceeded" then "shutdown"
  in `function_logs` with no "round 1 intent plan" line.
- **Degree AI accuracy pass (2026-12-13, `olisa/degree-tab`; written and
  tested on the Mac, the server half under an esbuild + node shim with no
  real Deno run or type-check, NOT deployed, not on a phone).** Marco was
  shown classes he had taken, odd classes, and long replies. Causes read from
  the code and from Olisa's own saved plan (PHYS 0050/0051 planned after PHYS
  0150/0151, KORN 0220, COML 0022): the planner broke ties by lowest course
  number and favoured half-credit courses; the server checked "taken" only
  in the planning engine, never for questions, edits, picks or prose; codes
  were compared as exact text; pointer rows ("see separate block", bare
  "courses") were tagged as requirements for the model to fill; the prompts
  asked for 150 and 170 words. Changed: answers are one or two sentences, 40
  words, clamped on the server (`clampAnswer`, `shapeAnswer` in
  `_shared/degreeTaken.ts`; never the email); a server taken set from
  `structured` (suffix and 3-digit legacy numbers folded) drops taken and
  duplicate adds on the old path and removes sentences recommending a taken
  course; the prompts carry a TAKEN line after the cached prefix; the planner
  drops, for swept (not Penn-named) candidates, independent study and the
  like, 0xxx courses below one taken in the subject, later language
  semesters in an untaken subject and zero-credit courses, and ranks ties by
  sample plan, Penn Labs `num_sections`, level fit, both terms, quality, code
  (`compareCourses`; ratio credit floor 1). Phone: the brief's ADDABLE, WORTH
  and printed options go through `DegreeTaken` built with the student's own
  audits, the pick path too; `DegreeAdvisor.isPointerRule` keeps pointer rows
  out of tags, `requirements` and STILL NEEDED ("See Appendix" rows stay);
  SEMESTERS says so when history is empty. The request shape is unchanged.
  Swift 5182 / 549 with only the known announcements red, iOS build green.
  Rejected: unioning registered into a completed term in `timeline()` (a
  dropped class would read as taken). Known limits: the scrub keeps any
  sentence with "have"/"counts"; the block-title pointer list is a guess; no
  equivalence table (CIS 1100 vs 1200); a plan already saved keeps its odd
  courses until re-planned. Pushed as `e11cbd39`; GitHub's Deno run passed
  and its type-check found no error in the changed files. **Deployed as
  `degree-advisor` version 14 on 2026-12-13 at Olisa's "deploy"** (from
  `e11cbd39`, which also carries the sample-plan ordering code; `PENN_DATA_REF`
  is unmoved, so no plan files are read). `OPTIONS` 200, unsigned POST 401.
  The Debug build of `e11cbd39` is on Olisa's iPhone; no question has been
  asked of version 14 yet. Marco's phone still needs a build.
- **The plan-drawing fix of 2026-11-26 is compiled and unseen on a phone;
  its server half is live (version 11) and unasked.** The build on Olisa's
  phone predates `299c116`, so until he rebuilds, a new plan respects his
  registered semesters but is still drawn the old way (the phone needs the
  new build to read `slotIds`). Unseen on a device: the rings and bars
  after a plan, the summary line, the tomato cu figure. Known limits: a slot
  whose id names a parent rule (the four-part form) may resolve to a rule the
  layout does not count, and then adds nothing; the degree part of a slot id
  is not checked, only block and rule; the percent text can read 100 while
  the arc stops short of the in-progress share, by design; in the "both"
  view the Wharton audit is the undeclared one, so concentration courses
  planned against a what-if add nothing to its ring there; closing the chat
  still lands on the what-if tab under "switch to management, bs", which
  read as confusing in the recording and is not changed; a registered course
  neither the audit nor the catalogue can price counts as 1 cu.
- **The coverage rings of 2026-11-27 are unseen on a phone, and the plan in
  Olisa's table predates them.** A plan stored before version 13 has no
  coverage and no stand-in, so his rings stay at the rule-count estimate and
  the Wharton ring stays "undeclared" until he asks the planner again on a
  build from `32ac695` or later. To watch for then: "≈ 100% with plan" (or
  the two by-target lines) on both rings; the Wharton ring captioned as the
  management what-if; the faded arc readable against the track in light and
  dark; the single-degree tab, which draws the declared audit and so does
  not take coverage for a degree planned against a what-if (it will read
  lower than "both", which may look like a disagreement). Known limits: the
  "· n planned" count on the bars still counts placed courses and chips, so
  it can sit beside a whole bar; a degree's 46 cu floor row is matched by
  label on the server; with a load that is not a stated fact, part of the
  best case's by-target gain is the 6.5 load, which the ring calls "if
  approved" (true: the load question is in the advisor list).
- **The plan fixes and the advisor questions of 2026-11-27 are unseen on a
  phone; their server half is live (version 12, 2026-11-27) and unasked.** Phone: `slotIndex` and the
  what-if stand-in are green on the runner; the advisor sheet was compiling
  when this was written (Test baseline has the result). A build older than
  `5b3bd0b` ignores `advisorQuestions`, so the row needs the rebuild; the new
  choice rule applies to every build at once. To watch for: the rings and "both"
  bar moving for the plan already in the table; the Wharton ring captioned
  "management (general) · what if"; a new plan finishing later than spring
  2028 with the best case named in the answer; "ask your advisor · N" under
  the plan line; an answer surviving a relaunch; "update plan" opening the
  chat from the table and from the full view (the half-second wait before
  the chat opens is a guess). Known limits: a yes or no on a double count
  acts on the pair of requirements, so another course fitting the same two
  is granted or refused with it; a first half of a senior project that is
  only registered, not taken, is not paired; answers for questions the
  server stops listing are kept and still sent; the chat's undo restores
  the earlier plan with its earlier answers; `fullSummer` is a scenario id
  the phone has never drawn (it shows unknown ids as a plain row); a
  question id longer than 200 characters would be dropped by the server's
  answer check. Still open from the plan itself: prerequisite order rests
  on the few rules written down, because Penn Labs leaves the field empty
  for most courses (Path@Penn's public course `details` route has
  `prereqs_from_cim` for some and nothing reads it yet).
- **The sign-in page of 2026-11-27 is compiled and unseen on a phone, and
  why Penn's page stalls after Duo is not known.** The build before it showed
  the new rule working as far as typing the PennKey and passing Duo (Olisa's
  log, Traps), then sat on a page at `weblogin.pennkey.upenn.edu`. With a
  live session the same hand-off page posts itself and the token arrives, so
  the page after a fresh PennKey and Duo is something else: a notice with a
  button, an error page, or a hand-off that fails in the popup. The next
  read of the degree log settles it ("page: forms … handoff … buttons …
  title …", "popup failed: …"); when it is known, automate it if it is a
  plain continue button, and the sheet stays as the fallback. To watch for
  on the phone: the sheet appearing about ten seconds after an ask, Penn's
  page being readable and tappable inside it (the popup is created at zero
  size and only laid out when hosted), the sheet closing by itself when the
  sign-in completes, and the answer continuing. Now that Duo remembers the
  phone, an AUTOMATIC attempt on opening Degree types the PennKey; if Penn's
  page stalls it too, that attempt fails after its wait and counts toward
  the two-failure ceiling unless an ask joins it and the sheet finishes it.
  Not checked: VoiceOver in the sheet, the keyboard over Penn's form, and
  what a rotated or split-screen iPad does.
- **Penn Course Review is live on the server and has never run on a phone**
  (2026-11-28 built; **deployed 2026-11-29 at Olisa's "deploy"**: migration
  `20261128090000_course_reviews.sql` applied through the Management API's
  `database/query` (both tables RLS on, no policies, anon cannot select, the
  `bump_course_review_uploads` function present), then `course-reviews`
  version 1 (`verify_jwt` on; `OPTIONS` 204, an unsigned POST 401;
  `degree-advisor` 13, `ask` 25 and `sync` 32 unchanged). Unknown until a phone runs it (the spec's
  live list): whether Platform shows a consent page the first time (then
  every attempt ends "consent" and nothing loads: the fix is to show that
  page to the student once, not to click it), whether the IdP page is
  `idp.` or `weblogin.`, whether the shared SSO session spares the PennKey,
  and the real response shapes. Read `debugDegreeLogV1` for "pcr:" lines.
  The "approve the duo push" status is not shown for a PCR sign-in.

- **The degree sign-in rule of 2026-11-26 is compiled, reviewed and unseen
  on a phone.** To watch for: the status "tap to sign in to path@penn" on
  opening Degree (expected while Duo does not remember the phone); a tap
  typing the PennKey, the buzz and "approve the duo push on this phone" on
  the degree screen and in the chat; the answer continuing by itself after
  the approval; "using path@penn's audit for … from today" on a second
  question; "try again". **Duo does not remember Olisa's phone** (the
  renewal log's "no-trust-cookie (trust none)" at 14:42 and 18:25 UTC that
  day), so until it does every sign-in is a push; after the next approved
  push read the degree log for "duo: trust tapped". If it is absent, Penn's
  prompt did not offer the remember step or `DuoPromptAutoTap`'s pattern
  missed it in the portal's popup; if present and the trust check still says
  none, the `browsertrust` tag is the suspect. Limits, from the review: a
  trust cookie Duo no longer honours still lets an automatic attempt type
  and push (then the hour applies, as before); `loadDegreePrograms` is
  automatic, so with no trust the what-if sheet's program list stays empty
  until the status line is tapped, and that tap does not reload the list;
  the rule that an ask types once rests on the ten-minute spacing of the
  automatic rule, not on a flag of its own. Not done, his call: keeping
  Penn's session cookie across launches in the Keychain, which would spare
  most sign-ins and needs a `docs/PRIVACY.md` change.
- **The first question to version 10 never reached the planner: the phone
  could not read the what-if audit (2026-11-26, about 22:22 UTC, Olisa's
  phone, the 3.5.0-stamped Debug build of `4869115`).** "plan out my classes
  to graduate by spring 2028 with cs degree and mgmt Wharton degree": the
  function log shows one request, `round 1 intent plan`, 4,016 ms, the
  primary model, so the server asked for `MGMT-BS-GEN`; about 80 seconds
  later the chat read "couldn't read path@penn's audit for management
  (general)". The same read worked on 2026-11-15. The cause is not read yet.
  The line covers five endings in `runWhatIf` / `fetchDegreeAdvisorWhatIf`
  (sign-in timed out, Duo not approved, no Canvas session, the PennKey fill
  held by the shared ten-minute budget, no audit from Penn), and the chat
  shows none of them. The guess that fits the timing: it was the build's
  first launch in ten days, the silent Canvas sign-in spent the PennKey
  budget at launch, and the portal's 60-second sign-in wait ran out behind
  it. `scripts/read-degree-log.sh` (new that day, device half never run)
  prints `debugDegreeLogV1` and settles it. Whatever it shows, the chat
  should say the reason and what to do, not one generic line; not changed
  yet. The engine, the packs and the corrected policy are therefore still
  unasked on a real audit.
- **The pack-driven planner (2026-11-26) is tested on synthetic audits
  only; it is live (version 10, 2026-11-26) and no real question has been
  asked of it.** The first one should be read in the function log: the
  `packs` field names the programs it joined, `pack_error` says why not. What a real audit will settle: whether the
  phone's block ids are Penn's `Req_id`s (then the join is exact; today it
  is by title, and a student on an older catalog year gets the current
  template's sharing rules with a note saying so); whether rule labels in
  a real audit match the template's (every synthetic one does). Olisa's
  run of `capture-audit-shape.js` answers the first. Known limits: the
  46-cu floor adds a row and a note but schedules no filler, so the finish
  term can be optimistic when it binds; a share limit stated in classes is
  read as that many cu; two overlays of one block (two CIS area lists) do
  not share a course with each other, although Degree Works would count
  it, because no Penn page read so far confirms the department means it;
  one course can still fill three slots of one degree when each pair may
  share (the planner checks pairs); the pack's exact eligibility lists
  and `Except` courses are not yet used to tighten a slot (the audit's own
  text still decides what a course may fill); caps (`MaxCredits 1 in
  ACCT @`) are not read from packs, the breadth rule is still the hand
  one; College, Nursing, minors and second majors join but no plan for
  them has been looked at; coordinated programs (M&T, LSM, Huntsman, NHCM)
  have no pack variant. `penn-data` is refreshed only by a `[programs]`
  commit; nothing watches Penn for changes yet. 4 rules in `RULES.md`
  were not found on any page read, and 20 are only partly verified.

- **The course-material sync failed on every run on `degree-progress` until
  2026-11-16, and the student's section was unknown for a renamed Canvas
  site.** Read off Olisa's iPhone 17: every sync on this branch's builds read
  `manifest failed · uploaded 0 · errors 25`, every Canvas request
  `cancelled`, because this branch never had Marco's `c5f8d2a` (v10,
  2026-11-10): the sync ran inside a view-bound task that SwiftUI cancels. It
  was cherry-picked here on 2026-11-16, and the first run after the install
  read `manifest ok · uploaded 200 · errors 7`, Ed `matched 4 · read 4`. The
  same day ask could not say when his accounting class meets: the site is
  "ACCT 1010 (Hail) - Fall 2026", so `courses.section` was empty and ask saw
  eight lectures. `CanvasOwnSections` now reads the student's own sections
  from `GET /api/v1/courses?include[]=sections`; Penn names them
  "8:30amACCT1010-001-Fall2026" (the meeting time glued to the code, so a
  pattern with a leading word break matched nothing; the first version did
  exactly that and settled five of eight sites). Built from the course's own
  code, it reads 001 for ACCT 1010 and 002 for LGST 1010. Not yet seen: the
  section reaching `courses.section` on the server, and the tree then naming
  Tue/Thu 8:30 in JMHH 240.

- **Nothing about McGraw Hill has been seen** (2026-11-24, `v13`). The
  host list in `McGrawHillTool` (`mheducation.com`, `aleks.com`,
  `mcgraw-hill.com`, `mhcampus.com`) is the research's guess, no reader
  client exists, and whether Canvas ever records `submitted_at` for
  finished Connect work is unknown. Brief 1 (`docs/mcgraw-hill/MARCO_BRIEFS.md`)
  is ready: Olisa runs it on his Mac with a friend who has a Connect class.
- **Two 3.5.0 test-pass findings left for a phone** (2026-11-22,
  `docs/TEST_RELEASE_3.5.0_2026-11-22.md` → Decisions). R-I1: a card drag
  that SwiftUI cancels never runs `onEnded`, so `swipeAxis` can stay
  `.horizontal` until the next drag on that card ends normally; not
  reproducible under `swift test`, and the swipe is proven on a phone, so it
  waits for a device check (fix: `@GestureState`). R-I3: with the agent flag
  off in 3.5.0, a phone that ran a `v11` build keeps its server work-list
  snapshot and its claude.ai connection live, and 3.5.0 has no control to
  turn them off short of a Canvas disconnect; Marco should disconnect the
  agent in claude.ai or have the row deleted. The same night's fixes (the
  anonymous post's retry, the overdue lesson's filters and 60-day cap, the
  practice cards, the install-count host and clock rules, the update list's
  bare-domain filter, contact ids and extensions, "1 user") are compiled and
  tested on the Mac only.

- **The install count (2026-11-22) has never run on a phone and is not in
  any released build; its server half is live.** Compiled and tested on the
  runner; the Worker half tested under Miniflare, beside the original site
  and against the scan backup, and reviewed for security. **Deployed the
  same day by the ChatGPT session**, which reported that live GET and POST
  requests to `/api/install` reached the Worker with `cf-connecting-ip`
  set by the platform (so the shared `noip` bucket is not in use and the
  300-a-day limit is per network as designed), scan totals unchanged and
  no test install recorded. Read from here afterwards, GETs only: `GET
  /api/install` is 405; a UVA ambassador's `plan.json` carries
  `numbers.schoolInstalls` 0 and `schoolInstallsRecent` 0; the page has
  the "uva downloads" tile; `/` and `/api/stats` answer with the same two
  totals above the 2026-11-10 backup as before and none below. A counted
  POST was deliberately not sent from here: there is no route that removes
  one. What is still unsettled: that `URLSession`'s request reaches the
  route from a phone; and the first real numbers, which should jump at Penn in the days after release
  as existing students update (`existing`) and then grow by `new`. Known
  limits: the number can be inflated by anyone who can script requests
  (300 a day per network per school; acceptable while it only motivates,
  not if anything is ever paid on it, where App Attest is the answer); a
  reinstall counts again; a student who typed a Canvas address outside the
  220-school catalog is not counted; a new catalog host needs
  `npm run gen:hosts` and a redeploy before it counts. Open decisions for
  Olisa and Marco before the build is submitted: the App Store privacy
  label (`docs/appstore/LISTING.md` → App Privacy) and the pasted review
  notes line (`REVIEW_NOTES.md`, top). `docs/site/privacy.html` carries
  the new section; whether the published policy page updates on a push or
  by hand was not checked.
- **Release 1 of the Sweeper accuracy work is on Marco's phone since
  2026-11-18, and its first live test failed: the alarm rang on work he had
  submitted with Smooth on screen, and no planner read ran.** At 21:48 UTC
  Marco edited Bonus Worksheet 10.3 (PHYS 0151) to 22:19, submitted it at
  about 21:55 with the dashboard open, and the Sweeper rang at 21:59. The
  phone's `sweeperCountsV1` had no `polls` and no `readsUnknown`, so
  `pollPlannerWindow` was never reached in eleven minutes inside the hour.
  `LastHourPollerWiringTests` (added the same evening) rebuilds the case
  through the real `LastHourPoller.start(state:scheduler:vm:)`, scheduler
  and view model, and polls on the first tick, so the rule is sound and the
  fault is in how the device runs the loop. Not found yet. Two things went
  on the phone that night (the Debug build that followed `ab5e592`): a
  DEBUG trace in the loop (Commands) and a backstop, every `settleAfterFetch`
  pass inside the hour makes one planner read (`pollInsideTheHour(source:
  .foreground)`, pinned by `LaunchRefreshStructureTests`), so a refresh pass
  reads even if the minute loop does not. The next test's `debugWakeLogV1`
  says what the loop saw. The "foreground register-failed" lines in that
  log are written by the refresh pass, not by a scene change, so they do
  not show whether the app was on screen. **Read on 2026-11-19 at 20:55
  UTC, the trace found the shape:** "poller stop" at 19:47:42 with no start
  after it, while two refresh passes ran at 20:53 (the same at 04:26 the
  day before), so the app was alive and refreshing with the poller stopped.
  `.onChange(of: scenePhase)` stopped it on `.inactive` (a system overlay,
  Face ID, the alarm's own alert, the app switcher) and nothing restarted
  it while the scene stayed inactive, or the later `.active` was never
  delivered. Since that evening (committed with this line) the poller
  stops only on `.background`, every `settleAfterFetch` pass restarts it if
  it is not running (`start` is idempotent), and the trace words carry the
  reason ("poller start active | task | settle", "poller stop background").
  Pinned by `LaunchRefreshStructureTests.pollerStopsOnlyInBackground`;
  installed on Marco's phone on 2026-11-21. **The second fault, read off
  the phone on 2026-11-21 at 20:50 UTC:** on 2026-11-21 at 03:54 UTC the
  loop logged "tick poll" and then nothing for 46 minutes while
  `readsUnknown` rose to 9 and `polls` stayed absent, so every read ended
  in `fetchPlannerWindowForPoll` returning nil: its guard was
  `hasCanvasCredentials`, which reads the clock-gated persisted jar
  (`SessionCookieStore.load`, empty a day after the last save), while the
  grades fetch guards on the live WebKit cookies merged with the jar
  (`AutoSyncCoordinator.canvasCookies(forHost:)`, `!cookies.isEmpty ||
  hasCanvasCredentials`). At night the poll decided it had no login and
  gave up, silently. Fixed the same day (the commit carrying this line):
  the poll fetches the live cookies first and uses the grades fetch's rule,
  and the nil branch writes "planner no-session" to the trace. Pinned by
  `LastHourPollerWiringTests.pollGuardShape` (a source scan; the WebKit
  store cannot be driven on the Mac). Not yet on a phone with an alarm
  inside the hour. The same read showed `wakesBG` 27 in a day and two
  cancellations at observation (one `grades`, one `structured`), so the
  background wake and the cancel path both run on a real phone. To see on Marco's
  phone, in this order: a DEBUG build with an item due inside the hour and
  an alarm set (the Sweeper page's countdown); submit it on canvas.upenn.edu
  with Smooth open; within about a minute `debugWakeLogV1` gains a `poll`
  line with `cancelled 1 request(s)` or more and the countdown card is gone,
  without waiting for the 15-minute grades throttle. Then the same with
  Smooth in the background for a `bg` line (a wake has never been watched on
  a phone; the plan's Phase 4 measurement, three lines in 48 hours, stands).
  Read `X-Rate-Limit-Remaining` and `X-Request-Cost` off the first real
  planner response and write them here. Unbuilt on purpose: the plan's
  zero-points and optional-title quiet rules (Marco's word list). The floor
  the plan names stays: a force-quit app with a website submission inside
  the last hour rings once; "turned in" on the alarm silences it.
- **The force-quit check has never run** (2026-11-21,
  `sweeper/force-quit-check`; What the app does → "The force-quit check").
  Unproven: whether a notification extension may cancel an AlarmKit alarm
  (the DEBUG widget probe gives a first answer without any push), whether
  `UNUserNotificationCenter` in the extension removes the app's pending
  requests, and how often the copied Canvas session is still alive when
  the push lands (an expired one is an unknown read, so the alarm rings).
  What a real test needs, beyond the server wake's own steps below: the new
  bundle id `com.lhf.lowhangingfruit.sweepercheck` registered (automatic
  signing does it), Push Notifications on the App ID and `aps-environment`
  in the app's entitlements, then one push from Apple's Push Notifications
  Console with `SWEEP_PUSH_BODY` to a DEBUG build launched with
  `-LHFSweepProbe` and force-quit, and the result read off the phone from
  `debugSweepCheckLogV1`. The alert push is not deployed; deploying
  `sweeper-wake` with it is a production change. Without Apple's filtering
  entitlement every check leaves a passive line until the app is next
  opened.
- **The server wake (Release 2) is built on both sides and verified on
  neither** (2026-11-18, `claude/sweeper-build-0a4dd0`; Deno 942, Swift
  green, the unsigned iOS build green). Nothing here has met Apple, a live
  Supabase project or a phone, and nothing can until these happen, in this
  order. **Olisa:** make the two APNs authentication keys in the developer
  portal (one Production, one Sandbox; Apple now scopes team keys per
  environment), set the Supabase function secrets `LHF_APNS_KEY_P8_PRODUCTION`,
  `LHF_APNS_KEY_ID_PRODUCTION`, `LHF_APNS_KEY_P8_SANDBOX`,
  `LHF_APNS_KEY_ID_SANDBOX`, `LHF_APNS_TEAM_ID` (`24A3TDB277`),
  `LHF_APNS_TOPIC` (`com.lhf.lowhangingfruit`) and `LHF_SWEEPER_TICK_SECRET`
  (a random value); enable Push Notifications on the App ID
  `com.lhf.lowhangingfruit`, then add `aps-environment` = `development` to
  `App/LHFApp.entitlements` beside the Time Sensitive key (deliberately
  not in this tree: without the capability the signed phone build would
  fail; Xcode rewrites it to `production` at archive, check the archived
  `.app` with `codesign -d --entitlements -`). **Marco or Olisa, on the
  project:** enable the `pg_cron` and `pg_net` extensions (Integrations →
  Cron), create the two Vault secrets `sweeper_wake_tick_url` (the
  function's `/tick` URL) and `sweeper_wake_tick_secret` (the same value as
  `LHF_SWEEPER_TICK_SECRET`), then at Marco's go run `node
  backend/scripts/deploy-sweeper.mjs` (the migration, `sweeper-wake`,
  `delete-account`) and `node backend/scripts/sweeper-wake-e2e.mjs`, whose
  first question is whether the Edge runtime's `fetch` reaches Apple over
  HTTP/2 (a fake token answering `400 BadDeviceToken` is yes; a status 0 is
  no, and then the send moves to the Vercel front, not built). **Marco, in
  App Store Connect:** the privacy label gains Identifiers → Device ID,
  "App Functionality", "Linked to the user", "not used for tracking"; the
  review notes carry the two silent-push sentences already. **Then the
  phone:** a Debug build registers (`environment: development`), the
  Sweeper page shows an alarm 20 minutes out, `sweeperCountsV1.moments.sent`
  rises, and `debugWakeLogV1` gains a `push` line within a minute of each
  of the two moments, or does not, which is also the measurement; then the
  laptop-submit case with Smooth closed but not force-quit. Until the
  entitlement exists every foreground logs `register-failed` and the app
  runs as Release 1; with the flag on nothing else changes. Known limits
  by design: the push wake has no Gradescope leg; `put` has no rate limit
  (PROTOCOL → Limitations); the cron job and the Vault reads have run on
  no database (postgres:16 in the Docker check has neither extension).
- **The agent connection is off in 3.5.0 (2026-11-17), and the off state has only been compiled and tested, not seen on a phone.** What to look at on a phone that ran a `v11` build (Marco's): no "drafted by claude" chip on Problem Set 7's card, no "submitted by you · drafted by claude" in prev, no "connected agent" section in Profile, and `smooth://link?c=…` opening nothing. The phone's `agentConnectionEnabledV1`, draft cache and attempt record stay on disk unread until a Canvas disconnect. The server still holds Marco's snapshot and connection; turning the feature back on later reads them as before. The entries below about the agent connection describe `v11`, where it stays.
- **The sliding upload expiry is live; a real cloud-session upload under it
  has not been watched** (deployed 2026-11-16 02:48 UTC from
  `claude/agent-debug-998a30` `afa64bb`: `agent-auth` v17, `mcp` v16,
  `agent-snapshot` v13, `delete-account` v20, the four agent migrations
  re-applied idempotent; the 14-step `agent-e2e.mjs` passed on production at
  02:50 UTC, uploads leg included). The versions jumped by more than one
  each since the 2026-11-11 record (`mcp` was v11), so someone deployed in
  between without a note here. Still to see by hand: a draft from a Claude
  cloud session, which should now arrive as a text draft (the tool text says
  so) or, as a slow chunked file, finish instead of expiring. The Management
  token in `~/lhf-bench/supabase.token` is Marco's own since 2026-11-15
  (mode 600, never printed); Olisa's old one is dead.
- **v11 backend, tested hostile on 2026-11-11, three deploys owed**
  (`docs/V11_TEST_BACKEND_2026-11-11.md`; branch `claude/v11-test-backend-3b1f1b`,
  nothing deployed). About 220 checks against production matched
  `backend/PROTOCOL.md`; the exceptions: (1) production `delete-account` is
  v13 of 2026-10-22, older than the agent connection, so account deletion
  and Canvas disconnect leave every open draft's file and staged upload in
  Storage (rows cascade; measured with a throwaway), against `docs/PRIVACY.md`;
  (2) behind the Vercel front every student shares one `/authorize` and
  `/register` rate-limit bucket (Supabase's gateway rewrites
  `x-forwarded-for` to Vercel's egress), so 60 requests an hour from anyone
  block every sign-in; (3) a PUT to the signed upload URL after the upload
  ended stores an object no row names, which survived the opt-out. (3), and
  `..` file names and unchecked `mime_type`, are fixed on the branch; (2) is
  fixed in code but needs `LHF_FRONT_CLIENT_IP_SECRET` and the front's
  `CLIENT_IP_SECRET` set; (1) needs only the deploy (`deploy-agent.mjs` now
  includes `delete-account`). Left as design items: the 20-open-draft cap
  overshoots under concurrency (70 at once made 25), `Retry-After: 60` on a
  fixed-hour window, no rate limit on `mcp`, a replayed code does not revoke
  the first redemption's tokens, and a lost refresh response costs the
  connection.
- **The agent connection is live and proven with one real client; the
  phone half of drafts, the submit itself and ChatGPT are not** (state on
  2026-11-10; `agent/connection-v11`, plus `claude/v11-backend-645aa0` on
  top of it, neither pushed). Live: the connector front
  (`smooth-agent.vercel.app`, 2026-11-08), `agent-auth` v5, `mcp` v3,
  `agent-snapshot` v3 with the hardening and drafts migrations
  (2026-11-10). Proven: Marco's claude.ai connected on 2026-11-09, his
  iPhone approved with the typed code, and Claude read his courses and work
  list; `backend/scripts/agent-e2e.mjs` walks the whole server path against
  production with a throwaway user, drafts included since 2026-11-10 (13 of
  13 steps: propose text and file, list and download, seen, declined,
  submitted, 409, opt-out). **Written and not deployed** (branch
  `claude/v11-backend-645aa0`): the sign-in page's "Connected to Smooth"
  state (Marco's ask) and explicit annotation hints on the read tools; no
  migration, `deploy-agent.mjs` then `agent-e2e.mjs`. **Untried:** the
  `smooth://link` tap from a phone, ChatGPT (whose plan rules are
  unconfirmed; `docs/CONNECTOR_LISTING_CHECKLIST_2026-11-10.md`), the Phase
  3 phone half (polling, the "drafted by Claude" chip, the review sheet),
  the submit spike (`-LHFSubmitSpike`, never run against Canvas), and what a
  model actually sends as `file_base64`. A finished draft's signed URL keeps
  serving the file for the rest of its 120 seconds (Traps). The assignment
  PDFs Claude needs to read a problem set are pooled by the phone since
  2026-11-10, but that pass has never run on Marco's phone because his
  manifest fails on the phone side (next entry). `agent-auth` never ships
  ahead of its migration (`deploy-agent.mjs` applies them first). The plan's
  "Open asks for Marco" (2026-11-10) is the list, and its first item is to
  tell Olisa about the 2026-11-10 sync changes.
- **Marco's course-material sync fails at the manifest on the phone,
  while the server answers 200** (2026-11-05 onward; read 2026-11-10,
  `docs/MANIFEST_FAILURE_2026-11-10.md`). Both manifest calls of
  2026-11-10 (03:53 and 05:45 UTC) were 200 in about 4.5 s with
  byte-identical 6 KB bodies, and the same request from a throwaway user
  decodes under every strict rule of `SyncManifestResponse`. So
  `BackendClient.send` throws after the server is done, most likely
  because the calling task is cancelled (the 11-05 run's "cancel…" error,
  every later Canvas call failing, `partial 5`). The reason sits only in
  memory (`trace.manifestError`); the summary line says `manifest failed`.
  Not fixed: the phone should write the error case into the summary, then
  hold the sync in an `AppState` task that a view's cancellation cannot
  reach. Handed to the dashboard-investigation session. Until then nothing
  uploads from his phone and the assignment-PDF pass never runs there.
- **The phone halves of Phases 3 and 4 are built, compiled and tested
  (2026-11-10, `claude/v11-phone-c7aaf2`, merged here), never on a phone and
  never against Canvas.** Phase 2 (the phone side) is on Marco's phone and
  worked; the phone halves of Phases 3 and 4 (drafts on the card, the review
  sheet, `CanvasSubmissionClient`, the attempt store, the "connected" state)
  are **built, compiled and tested (2026-11-10), never on a phone and never
  against Canvas** (What the app does, "Drafts from an agent"). Before any
  real submit: a Canvas sandbox course and assignment (text, URL and file) for
  the first run, never a graded assignment; open questions there: whether
  Canvas accepts the JSON body with `X-CSRF-Token` from URLSession at all (the
  spike never ran), whether `_csrf_token` is in the saved jar or only in the
  preflight's `Set-Cookie`, what Penn's upload slot answers (inst-fs 201 with
  an id, or a redirect), and whether `can_submit` is sent. Known limits: only
  the newest draft per item shows; a draft for an item not on the dashboard
  has no card and no notice; a definite failure (a 422, a refused upload) ends
  the draft for good, and the student asks the agent for another.
- **Ambassador mode (2026-11-09) has signed in on one phone, and little
  else is checked.** The Debug build of `v12` `76bc6a0` went onto
  Olisa's iPhone with `scripts/build-to-phone.sh` on 2026-11-12 (built,
  installed, launched, per his terminal). His screenshot the same morning
  shows the page signed in against the live server (the footer header
  reads "app · upenn"; the reminder row, the anonymous-app picker, the
  messages and feedback sections all drew), so a code is accepted and
  `plan.json` decodes on a device. He reported nothing about the posters
  section, the gallery or an idea upload. The job-first layout that
  followed (checklist removed, web page on top) and its website twin
  compiled on the runner and are not yet on the phone or deployed. **Read
  on 2026-11-18: the live site is still the second deploy**; the zip of
  2026-11-12 never went up, and the zip of 2026-11-18 replaces it. Until
  that one is deployed the app shows the old posts and none of the
  2026-11-18 sections, which is the correct quiet behaviour against an
  older server and also means nobody can try them. **On 2026-11-19 the
  Debug build of `v12` `7498f4d` went onto Olisa's iPhone** with
  `scripts/build-to-phone.sh` (built, installed, launched, per his
  terminal), and the live site read the same day was still the second
  deploy (`plan.json` had no `playbook`, `suggested` or `captures`; the
  page had no job box). So that build shows the job-first layout and the
  old posts, and hides every 2026-11-18 section; his first remark was that
  the messages still lacked his two posts, which is this and nothing in
  the app. **Later on 2026-11-19 the ChatGPT session deployed that zip**
  (its report: uploads, post results, the playbook and suggested posts
  passed live checks, test data removed). Read from here right after,
  read-only, no scan or `/r/` link opened: `plan.json` carries
  `playbook` (both examples, five steps), `suggested` and `captures`; the
  page has the job box and "what works"; `/` and `/api/stats` answer,
  with the same two totals above the 2026-11-10 backup as before and none
  below; `POST /` is 405 and an unknown code 404. So the build already on
  his phone shows those sections from its next plan fetch. **The
  two-posts change of the same day is a sixth zip, not deployed**: until
  it is, the live `messages` are still the six written ones and "today"
  is still a written post, which is exactly what he asked to be rid of.
  The app half of it (the reply row) needs a rebuild onto the phone.
  **That sixth zip went live within the hour** (read from here: `messages`
  is `question` and `list`, each with `reply`; `today` is one of the two
  with its reply; six tips). Olisa's phone still showed the six written
  messages minutes later and he asked twice for them to go: the app keeps
  a fetched plan for 30 minutes (`AmbassadorModel.staleAfter`) and had no
  way to ask again short of an action that refetches (changing the
  anonymous-app picker does). The page now has pull to refresh. The tell
  for next time: texts on the phone older than the live `plan.json` are a
  cached plan, not a failed deploy; and `refresh()` swallows every error,
  a decode failure included, so if a pull ever changes nothing, compare
  the live JSON's field types with `AmbassadorPlan.init(from:)` (done by
  hand that evening: they matched).
  **The 2026-11-18 sections have still not been reported on from a
  phone.** What only a phone settles: that the photo
  picker hands a screen recording over as a file (`PickedMovie`'s
  `FileRepresentation` was written without a compiler and has only been
  compiled, never run); that `AVAssetImageGenerator` cuts readable stills
  from a real iOS screen recording, and how long sixteen take on a
  two-minute clip (nothing shows progress while it reads beyond a
  spinner); that a still of a dark feed at 1200 pixels and 200 KB is
  legible; and the two sheets in dark mode. The stills are evenly spaced,
  not chosen: a fast scroll can land between posts, and near-duplicates
  are not dropped. On the website the upload script ran in desktop
  Chromium only, so iOS Safari and HEIC screenshots are untried. The
  founder page has no way to see how full the picture store is short of
  the 429. Unseen:
  the
  daily notification firing and surviving the next reschedule pass (the
  carve-out is unit-tested, the center is not), a cold launch from its
  tap landing on Profile → ambassador, the `smooth://ambassador` link
  from Safari, and the page in dark mode. The server half is **live since 2026-11-11** (Olisa
  gave the zip to the ChatGPT session that owns the Sites project; it
  reported the founder page, the ambassador API and post logging passing).
  Read from here the same day at 20:01 UTC, read-only, no scan link
  opened: the dashboard is the original page (apart from Cloudflare's
  injected script, as before), `/api/stats` still lists 62 rows with no
  total below the 2026-11-10 backup (two are one higher: `uva/ib`, the
  deploy's deliberate test scan, and UPenn `jester`, a scan from before
  the deploy since it has no timestamped row), posters serve, `POST /` is
  still 405, and an unknown code is a 404 on `plan.json` and on a POST.
  `/api/leaderboard` answers and shows UVA with one recent scan, so both
  things that could not be checked locally hold: the Sites runtime passes
  `waitUntil`, and (per the ChatGPT session) `FOUNDER_TOKEN` reaches
  `env`. One ambassador row exists at UPenn. Not seen: the founder page
  (the token is Olisa's and stays out of this repo and every chat), and a
  sign-in from the app, which needs a build of this branch on a phone
  because no released version has ambassador mode. Until 2026-11-10 this
  file said an undeployed server made sign-in say "couldn't reach
  smooth"; it was "that code didn't work", a 404 read as an unknown code.
  The backup of `scans` stays out of git. **The second update is live since 2026-11-12** (one zip:
  school-prefixed codes, poster ideas, the posters section, the restyled
  ambassador, sticker and founder pages; the ChatGPT session reported its
  own live checks passing and deleted its test idea). Read from here the
  same day, read-only, no scan or `/r/` link opened: `/` and `/api/stats`
  as before, with the same two totals above the 2026-11-10 backup and none
  below; `POST /` still 405; the font route serves `font/woff2` and 404s
  an unknown name; a test ambassador's code starts with `uva-`, its
  `plan.json` carries 12 posters, the dashboard link and `ideas`, its
  school total equals `/api/stats` for UVA, and no post text or sticker
  page holds the code; the page names no host but its own and keeps
  `noindex` and `no-referrer`. The page was also mirrored locally with
  the real posters and looked at in light and dark, which the earlier
  screenshots (placeholders) could not show. A test ambassador at UVA is
  left on the roster for testing; its code is deliberately not written
  here, because this repository is public. Not seen from here: the
  founder page and its ideas list (Olisa's token), an upload from a real
  browser or phone, and the app's poster rows against the live server.
  The app's gallery, photo picker and idea sheet compiled and passed on
  the runner; they are in the build on Olisa's phone since 2026-11-12 and
  have not been reported on. What the upload review left as
  notes: the type check reads only a file's first bytes (safe because the
  image is served with `nosniff` and a sandboxing CSP), and the founder
  page's image links hold the founder secret in their path, as the page's
  own address does. The review notes need a test code once a roster exists.
- **Degree progress is on in this branch and switched off on `v12`
  (2026-11-12), with the list below still open; it had read one real audit on one phone, and
  which degree it shows first was unsettled.** Read this entry before
  turning `FeatureFlags.degreeProgress` back on. On 2026-11-10 at 12:07 local
  the Debug build of `d2f37a0` (installed with `devicectl` over the store
  copy on Olisa's iPhone 17, launched with `-LHFShowDegree`) showed "read
  today", a 53% ring and Penn's requirement cards (major, general electives,
  SEAS writing, free electives, elective coursework, everything else). So the
  three things only a device could settle all passed, at least once:
  Cloudflare let the hidden WebView through, WebKit kept `window.opener`
  across Penn's SSO hosts so the popup handed the token back, and Penn
  accepted a curriculum entry from the record as `degreeInfo`. Whether a Duo
  push was needed is not recorded. What that run did **not** check: the
  numbers against Path@Penn's own page, the second degree's audit, any
  what-if, and a second read after the 24-hour token lapses.
  **Found from that run, and fixed the same afternoon** (green on the
  runner at `3a4822c`; not yet back on the phone): the
  screen opened on Artificial Intelligence, then showed a "no major, non
  degree" chip whose audit failed, a second Artificial Intelligence chip and
  a Wharton one; Olisa's major is Computer Science. `cur` is a history (the
  trap "`cur` on the Path@Penn record is a history"). `PathScripts.degrees`
  now keeps only the entries with no `end_term`, or one later than the
  latest term, folds a major-less fragment's `conc` into its degree and
  drops duplicates; `AppState.degreeSelection` opens on the first degree
  when the record's list changed, so the corrected build does not open on
  whichever stale chip was tapped last. Also changed from his screenshots:
  the "· catalog 202430" suffix beside the ring is gone ("tacky"), a degree
  is named by its code ("computer science, bse", not "bachelor of sci in
  engineering"), a chip shows the major alone (`DegreeGoals.chipTitles`),
  and a three-word key (`DegreeLegend`: done, in progress, left) sits under
  the ring because he asked what orange against green meant. Still open:
  Penn's own function for this, `foseStudentDataUtils.currentDegrees({
  verboseTitles, selectedTerm })`, has never been run and captured; when it
  has, it should replace the rule. His record lists a second live program
  in another school with no end term; whether that is a real second degree
  or a leftover is his to say, and the app shows it because Penn's record
  does. The ring read "53%" rather than "x of y cu" on both audits, so
  `PathAuditDecoder.creditTotals` did not find Penn's credit sentence in his
  DEGREE block; not looked at yet.
  **Seen on his phone on 2026-11-12 (a screenshot of the `degree-progress`
  `8198d56` build, progress tab, Computer Science selected):** "read today",
  two chips ("computer science" selected and "wharton ung prgm -
  undeclared", which runs off the edge), a 67% ring beside "computer
  science, bse", the three-word key, the "full view" button, and the
  semester table opened on fall 2026 at 6.5 cu with six classes each marked
  "· now" and an empty spring 2027 column with "+ course"; below it "major
  in computer science 10 of 23". So the history reader fills the current
  term on a device, the table draws in the progress tab, and the name, key
  and button are as built. He did not say whether the six classes are
  right, and the past columns, the what-if tab, the full view and a drag
  are still unreported. The second chip's text is Penn's own description of
  the major and wants a shorter form.
  **The dual-degree view (2026-11-12, `6f6f0c3`) is green on the runner and
  not on a phone.** What a phone will settle: that opening "both" reads the
  second degree's audit once and fills its ring; that the overall bar's
  count is believable beside the two rings; and that a planned class shows a
  line for each degree it fits. **His screenshot that evening settled the
  first two**: "both" showed 67% and 53% rings and "27 of 73" on the bar,
  so the second audit was read; the "counts in both" row listed 27 courses
  and he asked for it to go (removed in `7f9fc23`). An earlier screenshot
  the same day showed per-degree "fits" lines under planned spring classes.
  **Planned progress (`7f9fc23`) is in the same build on his phone since
  2026-11-13, unreported.** What his first look will settle: that the blue arc and the "≈ NN% with
  plan" line move when he adds a class in the table on the same screen;
  that the size of the move is believable (it depends on how many of his
  rules state a credit or course need, which no capture has counted); and
  that the planned chips inside a requirement are the classes he expects.
  **Plan with AI has answered one real question (2026-11-14, Olisa's phone,
  the `a8956fc` build against function version 1): it works end to end and
  failed the task** (the feature entry above has the exchange). Settled by
  it: the request reaches the function, a model answers "instantly", the
  strict JSON decodes, two validated adds landed in the plan and the card
  with `undo` drew. The fixes (`f86c778`) are green on the runner, **live on
  the server as version 2 since about 18:40 UTC on 2026-11-14** (his go;
  `ask` 21 and `sync` 29 untouched; it answers `OPTIONS` with 200 and an
  unsigned POST with 401) and not yet in a build on his phone. Version 2
  still serves the older build, which sends no `programs`. Unproven: no what-if round trip has run, and the model has not been asked
  for a whole plan under the new prompt. What the next question will
  settle: whether it asks for the finance audit, whether Penn answers the
  `new-program` audit for `FNCS-BS` at all (still the first what-if ever run
  on a device), how long two requests and a Penn read take together, how
  many courses it places, and which model answers
  (`lastDegreeAdvisorModelV1` in the App Group plist). Older notes on this
  entry follow.
  **Plan with AI (`a8956fc`, 2026-11-14) was green on the runner with its
  function live before any model had answered it.** `degree-advisor`
  version 1 was deployed on 2026-11-14 at about 17:49 UTC with Olisa's go
  (`NODE_USE_ENV_PROXY=1 node backend/scripts/deploy-function.mjs
  degree-advisor` from the cloud session, whose proxy supplies the
  management credential); `ask` (21) and `sync` (29) kept their versions.
  From here it answers `OPTIONS` with 200 and an unsigned POST with the
  gateway's 401, so it boots; a signed question cannot be sent from a cloud
  session (the network-secret trap), so the phone asks the first one. What
  the first real question will settle: that OpenRouter knows the primary
  model's id (never checked; a refusal falls back to the smaller model and
  logs one line); that a strict-schema answer comes back inside the wait a
  student will tolerate (it does not stream; the phone's timeout is the
  URL session's 60 s); how large the document is for his two audits (capped
  at 60,000 characters, options cut first); whether the model adds when
  asked a plain question, or declines to add when told to (the prompt's
  rule is words, not code); whether its picks are sensible, which no test
  can say; and what a day's use costs against the shared quota, since each
  message carries the whole document. Known limits: the brief is built on
  the main actor before each send; the chat cannot add a course Penn lists
  no option for; the sparkle button floats over the bottom of every tab;
  undo restores the whole earlier plan, so a hand edit made after the
  chat's edit is undone with it. Before a release: the privacy label and
  `REVIEW_NOTES.md` need this, and the opt-out question (there is no switch;
  not sending a message is the opt-out) is the owners' to settle.
  **The what-if search (`58e9391`, 2026-11-14 UTC) is green on the runner
  and not on a phone.** What a phone will settle: whether the on-device
  model answers at all from the sheet and how long it takes (it has only
  ever rephrased ask's answers; its reply here is free text parsed by
  `DegreeSearchAssist.terms`, proven on invented replies only); whether the
  keyboard focus lands in the field when the sheet opens; whether the real
  catalogue's 118 minor rows and 497 concentration rows fall under the
  right headings (the rules were written from counts and a handful of
  codes, never the full list); and, still, the first what-if run on a
  device, which the one-tap rows now depend on.
  **Guided planning (`c7f9ee9`, 2026-11-13) is installed on Olisa's iPhone
  (the Debug build of `18fa24b`, the same day). His screenshot that evening
  (what-if tab) shows it drawing:** six planned classes in spring 2027, five
  with a "+2%" badge and a per-degree "fits" line, one (CIS 4480) with its
  line and no badge, which is a course laid against a requirement that adds
  under half a point (an in-progress rule adds nothing by design). So the
  badges render and, as feared, they tie: every one reads +2%. He reported
  nothing else about it. What his first look will still settle: how many courses the sheet lists
  for his two audits and how long the list takes to appear (Penn's option
  lists have never been counted; the layout cache is there because they may
  be long); whether the "+N%" figures separate courses usefully or are all
  the same small number; whether a class he considers part of his degree
  shows greyed as "not on an open requirement" because Penn describes its
  requirement in words and lists no options (free electives are the likely
  case, and the line would then read as a wrong verdict); and whether the
  list wants grouping by requirement back, which the ranked list gave up.
  `DegreeOverall.fits` and `openGroups` stay in the Kit with their tests and
  are no longer used by a screen; the plan tab's summary line still counts
  with the older `coveredCount`. Known
  limits: a forced read (pull to refresh) now reads every degree's audit,
  so it takes about twice as long for him; the what-if tab still acts on
  the selected degree only, with no "both" there; and the labels in "fits"
  lines are the chip titles, so his Wharton lines read "fits · wharton ung
  prgm - undeclared · …" until that name is shortened.
  **Three changes of 2026-11-12 are installed on Olisa's iPhone (the Debug
  build of `degree-progress` `8198d56`) and only partly reported (above)**: the shelf and weekly read, the full view, and the what-if options
  row. What a phone will settle: that a chip tap between his two degrees
  shows the other audit at once (the first tap after the update still reads,
  because the old build kept one audit); that the full view picks a column
  count that fits his semesters on one screen, and that a drag works there;
  and the options row end to end, which is also **the first what-if ever
  run on a device**. For the row specifically: the info of a `…-BS`
  catalogue row has never been read, so whether Penn answers a `new-program`
  audit for it under his Wharton entry is unknown; his own entry's program
  code is an undeclared-specific one and the row's will differ. The few
  catalogue rows that look like `MAJR-BS-CONC` specialisations will show as
  chips with a parenthesis in the name if their titles follow the pattern
  seen elsewhere. The highlighted chip is remembered only while the screen
  is open; the percent on a chip is kept. A stale kept audit is replaced
  only after seven days or by pull to refresh, so a student who registers
  and opens the screen sees last week's audit until they pull.
  **The semester table is installed on Olisa's iPhone 17 (the Debug build of
  `v12` `748ced7`, 2026-11-11 evening, the first signed `xcodebuild` of the
  table, the history reader and the merged ambassador code), and nobody has
  reported what it shows yet.** Unknowns the first look will settle: whether the registration record still lists a course dropped
  in the current term (then the current column shows a class he is not
  taking; the fix is the row's two-letter field or a cross-check against the
  audit, whichever the evidence supports), whether a cross-listed course
  carries the same code in the record and in the audit (if not, its chip has
  no credits), and whether drag works inside the sideways scroll on a real
  touch screen. A planned semester that has since become the current one
  keeps its planned courses in the file but the table no longer shows them.
  Penn's own planner on his record holds five courses the app does not read.
  Not captured either: a record with a concentration or a minor (the `conc`
  / `minor` field names on a curriculum entry are inferred from the page's
  what-if rules), any program whose `prog_type` is not `major`, and a
  what-if run end to end. Known limits: the token lives 24 hours in the
  page, so the first read after that signs in again; a student whose saved
  PennKey Penn has rejected gets no degree read until the password is
  updated in Profile, because the portal types the PennKey under the silent
  Canvas renewer's own budget (`AppState.pathCredentialBudget`: never after
  a rejection, ten minutes between submissions by either, an hour after a
  failed one), and a rejection seen during a degree sign-in disables
  auto-login for Canvas too, as it should for one account; a page call that
  does not answer in 30 seconds (90 for the audit) is abandoned; the what-if
  for "add minor" appends the entry's major
  code as the minor, because that is what Penn's script does. Policy, still
  open from 2026-11-09: Apple 5.2.2 authorisation for reading a second Penn
  system with the saved PennKey
  (`docs/research/degree-progress/04-privacy-and-app-store.md`) and whether
  Penn ISC has a position; the privacy label and `REVIEW_NOTES.md` need a
  degree section before any upload.
- **ask could not give the owner his accounting class time, because the
  site's name carries no section number** (2026-11-15, Olisa's iPhone 17, a
  screen recording of the tree; the recording itself could not be read from
  the Mac, macOS blocks the Messages folder). His ACCT 1010 site is named
  "ACCT 1010 (Hail) - Fall 2026"; `CourseCode.parse` found no section, so
  `courses.section` stayed empty and ask's COURSE STRUCTURE block listed all
  eight ACCT 1010 lectures (Penn Labs' 2026C entry, read from the Mac the
  same day) at four time slots with none marked as his. Hail teaches 001
  (Tue/Thu 8:30-9:59) and 002 (10:15-11:44), both JMHH 240, so the
  instructor narrows it to two and no further. Fixed the same day, not on a
  phone: `CanvasOwnSections` reads `GET /api/v1/courses?include[]=sections
  &enrollment_state=active` with the student's session from
  `refreshCourseIntel`, keeps a number only when the student's sections
  name this site's own code and settle on exactly one number, and
  `canvasCourseSummaries` uses it only when the name has none
  (`canvasOwnSectionByCourseIDV1`, cleared on disconnect). Penn names the
  sections "8:30amACCT1010-001-Fall2026" (read off the phone 2026-11-16 with
  a one-off DEBUG record): the meeting time glued to the code, which the
  first parser's leading word break missed, so the pattern is now built from
  the site's own code (`sectionRegex(for:)`). On the `degree-progress` build
  the phone then read ACCT 1010 → 001 and LGST 1010 → 002 (Hail's 001 is
  Tue/Thu 8:30-9:59, JMHH 240). It reaches the server only through the
  manifest; not yet seen there or in an answer.
- **The course-material manifest failed on Olisa's phone, every Canvas
  request cancelled** (2026-11-15; explained 2026-11-16: the phone was
  running a `degree-progress` build, which lacked Marco's `c5f8d2a`; with it
  cherry-picked there, the next sync read `manifest ok · uploaded 200`). The summary at 13:54 Eastern
  read `ok · courses 8 · fetched 0 · partial 8 · docs 1319 · manifest
  failed · uploaded 0 · errors 25 · error kinds: assignments 8 · modules 8 ·
  pages 8 · announcements 1 · ed notes 1 · ed: matched 0 · read 0 ·
  restored 8 · dropped 0 · first failure other · couldn't read ed account:
  cancelled`, the same shape as 11:37 on the previous build. Every endpoint
  of every course failing at once with `cancelled` reads as the whole run's
  task being cancelled, not as eight servers failing; not investigated,
  and no fix guessed. Caveat: at 13:12 another session switched the shared
  checkout to `degree-progress`, so which build ran the 13:54 sync (the v10
  Debug build installed at 12:59, or a later `degree-progress` one) is not
  certain. A separate puzzle: the 12:51 run on the old build saved the
  knowledge file but its summary line kept only an "already syncing" skip.

- **A finished item whose completion is Canvas's alone has no swipe back
  in prev** (since 2026-11-06, `AppState.completionIsLockedByCanvas`,
  `DashItem.canMarkActive`). Before that the swipe was offered, did nothing
  (`overrideStructuredCompletionIfItWasTheOnlyReason` withdraws the
  override when Canvas says submitted) and the row hung mid-swipe because
  `DoneCardView` latched `didUndo` (Marco's phone, test report finding 6).
  A planner-tick or module completion can still be swiped back. Open: a
  student who wants to re-do submitted work has no way to make it active,
  by design; and the fix is unseen on a device.
- **"open in canvas" reaches the Canvas Student app through the
  `canvas-courses://` scheme, confirmed on Marco's phone 2026-11-06.** Marco
  had reported it "hasn't been" opening the app. With the 3.4.1 (18) Debug
  build and the console attached, four taps on a PHYS 0151 card each
  printed `LHF-LINK canOpenURL canvas-courses: false` (expected: the scheme
  is not in `LSApplicationQueriesSchemes`, which only gates `canOpenURL`)
  and `LHF-LINK scheme canvas.upenn.edu/courses/1949400/assignments/syllabus`:
  the universal link was refused (Penn's association file claims only
  `/canvas/login`) and `open(_:)` of the scheme URL opened Canvas Student,
  which Marco confirmed ("it takes you to it, which it did properly").
  `CanvasAppLink.result(for:)` is shared by cards, megaphone rows and, since
  2026-11-06, ask's answer links (which went to Safari by policy before).
  What failed for him earlier is unexplained; the two candidates stand: a
  card whose stored URL has no `#assignment_<id>` fragment keeps a
  calendar-shaped URL that `appURL` rejects and opens Safari by design, or
  an older build. The DEBUG `LHF-LINK` lines stay for the next report.
- **The 2026-11-05 bug-hunt fixes (facts, structured sources, silent
  re-login, backend) are on Marco's phone and looked right to him, and the
  `finish_fact_extraction` migration is not applied in production.** The
  Debug build from `8d2dd35` (3.4.0 (17)) was installed over the store copy
  on 2026-11-06 at 16:26 UTC: clean launch, no crash report, both session
  flags false, `factsCursorV1` 23, structured sources
  `completions=11 dueOverrides=14 missing=1`. Marco used it the same day
  and reported nothing wrong (2026-11-06, "I don't notice anything wrong
  with it"); that is a general pass, not a ticked list, so a cancelled
  card, a hand-edited date beating a fact, and a real re-login have still
  not been seen one by one. `docs/V10_BUG_HUNT_2026-11-05.md` → Status lists the 29
  items fixed and the 5 parked (per-user extraction cap; Olisa's Chrome
  extension items 29-31 and 33). Before the next `extract-facts` or `sync`
  deploy, run `node backend/scripts/deploy-facts.mjs --step 1` (it now
  applies both facts migrations, then deploys both functions); deploying
  the functions alone would make every extraction finish throw. The
  sign-in half (items 11-17) changes what a bounced login form means
  (`PennKeyLoginForm.credentialErrorWords` is a guess until the real
  identity-provider error element is captured on a device, read with
  `innerText` and visible nodes only), latches "cannot renew silently"
  only after three positive credential-less landings, and aborts the
  renewer on disconnect and school switch. Watch for on a phone: a
  wrongly disabled saved password after a Duo denial, and the sign-in row
  on a non-Penn install. Not fixed: the megaphone's changed row has no
  undo (item 5, half); Profile's "save pennkey" row does not reappear after
  a Keychain save failure when an older credential is still saved (item
  17).
- **Phases 1-3 of the composed day run on Marco's phone; the tree's
  applied-facts work and the time-frame resolver are installed there but
  unexercised.** On 2026-11-05 at 20:15 UTC the Debug build from `08b2e77`
  (today's `v10`, 3.4.0 (17)) was installed over the previous Debug build
  and launched; at 20:16 UTC `verify-facts-on-phone.sh` read
  `rows=0 completions=10 dismissals=0 dueOverrides=14 missing=1`,
  `structuredCompletedItemIDsV1` 12 (up from 11 the night before, so Canvas
  reported one more completed item; the set is additive), `factsCursorV1`
  still 23 (no new facts on the server), and no crash report newer than
  2026-10-26. The hourly course-material sync had not yet run on the new
  build at that read, and the phone left the cable before a second one. The
  last summary, from the previous build at 19:04 UTC the same day, was
  `manifest failed · uploaded 0 · errors 19 · first failure other ·
  couldn't read the tabs of 3 canvas course(s): cancel...`, against
  `manifest ok · errors 5` at 02:17 UTC: the same open sync item as Olisa's
  `errors 7`, now with a failed manifest once; not investigated (Olisa's
  sync). Still to do by eye on that build: `undo` on a fact-touched card,
  a hand-edited date winning over a fact's date, and the four tree
  questions in `docs/HANDOFF_V10_MARCO_2026-11-05.md` step 4.
  Earlier history of this entry:
  On 2026-11-04 at 20:15 UTC the Debug build from `034767b` (3.4.0 (17))
  was installed over the store copy on Marco's iPhone 17 Pro and launched;
  `verify-facts-on-phone.sh` then read
  `rows=0 completions=11 dismissals=0 dueOverrides=14 missing=1`,
  `factsCursorV1` absent (expected then: no manifest with facts fields yet),
  no crash report, Canvas session alive. So the structured-sources fetch and
  reconcile work against real Canvas; whether the 11 completions and 14
  section dates show correctly on cards has not been checked by eye. The
  card/megaphone fact changes are proven only by fixtures. The migration SQL, `rls.test.sql` and
  `claim_fact_extraction.test.sql` passed in a Docker Postgres on
  2026-11-04 (`backend/scripts/sql-check.sh`). A live probe on 2026-11-04
  showed OpenRouter accepting the exact production request for
  `anthropic/claude-haiku-5.5` (strict `json_schema`, `reasoning: low`,
  `provider: {data_collection: "deny", allow_fallbacks: true}`, no
  `require_parameters`), routed via Azure, returning `{"facts": []}` with 258
  reasoning tokens for $0.0002.
- **The facts backend is live (deployed 2026-11-05, 01:20-01:45 UTC, with
  Olisa's go and a personal access token from his account; the evening of
  2026-11-04 US Eastern) and has produced six facts, two of them wrong in
  kind.** `docs/DEPLOY_FACTS_2026-11-04.md` ends with the run record. The
  `sync` function is at version 17 and `extract-facts` at version 1; the
  secrets check found `OPENROUTER_API_KEY` set and `LHF_FACTS_MODEL`,
  `LHF_FACTS_DISABLED` and `FACTS_COURSE_MONTHLY_LIMIT` unset, so the
  defaults apply. The first extraction was triggered by hand for PHYS 0151
  (course 1949400), because extraction is scheduled only by a document
  upload and no phone had uploaded since the deploy: ten documents, all
  `done`, none rejected, about $0.0067 in total, 999-6264 ms each. Six facts
  came back (2 `new_task`, 3 `note`, 1 `needs_review`) and all six quotes
  were found verbatim in their documents. Two things are wrong:
  1. **Two `new_task` facts are tasks the owner does not want:** `new_task
     high "Final exam"`, supported only by the quote "Final exam:", and
     `new_task high "optional: Midterm 2 point redemption session in DRL
     A1"`. Marco's rule (2026-11-04): an announcement becomes a task only
     when it has clear action words, an assignment that needs to be
     submitted. Three prompt drafts were benched the same night
     (`docs/FACTS_PROMPT_OWNER_RULE_2026-11-05.md` has the tables, the
     drafts live in `docs/facts-prompt-drafts/`). Round 1 passed the gate
     (0 false tasks) but cut task recall from 71% to 47%, because Canvas
     module lines read "<Name> (file). Due <date>", a noun phrase and a
     date with no verb, which a strict "action words" rule rejects; round
     2 fell to 36% and added a false cancel. Marco ruled that a due date
     counts as action words, and **round 3 is what runs now**: deployed
     2026-11-05 02:03 UTC as `extract-facts` version 2 and `sync` version
     18 (`sync` bundles the same prompt, since it extracts right after an
     upload), then round 4 (stale posts: no reschedule or review flag
     from a post older than a week, no task for work already past) as
     `extract-facts` v5 and `sync` v21 at 21:13 UTC the same day, with
     Marco's go, after 702 Deno tests and three gate-passing bench runs
     (`docs/FACTS_PROMPT_OWNER_RULE_2026-11-05.md` → Round 4). Round 3 was
     deployed after 686 Deno tests and two bench runs with 0 false tasks
     and 0 false cancels, task recall 64% and 57% (the same prompt differs
     on 12 of 121 documents between runs, so single-run numbers are
     noisy). PHYS 0151's six old-rule facts were then deleted and the whole
     course re-extracted under round 3 (27 documents, 17 facts, $0.0178):
     one task (the final exam), 13 targeted notes, 3 review items, and the
     two unwanted tasks gone.
  2. **A stale document raises review noise.** The `needs_review` fact came
     from a September document ("Quiz 5 ... Sep 19th") read against today's
     index. No fix yet.
  Phone side, **proven 2026-11-05 02:17 UTC**: the phone's course-material
  sync is hourly and had last run at 01:15 UTC ("skipped: not stale"), so
  the app was relaunched when the hour was up; the manifest ran
  (`lastCourseKnowledgeSyncSummaryV1`: ok · courses 6 · manifest ok ·
  uploaded 0 · errors 5) and `factsCursorV1` read **23**, the highest seq
  on the server, so all 17 PHYS 0151 facts reached the phone in one pull.
  `structuredCompletedItemIDsV1` stayed at 11, so applying facts wrote no
  completion. Later that day Marco looked at the PHYS 0151 cards and reported the
  Midterm 2 notes and the Dec 14 final-exam task both showing. `undo` and
  the rule that a manual date edit wins over a fact remain untried on a
  device. The sync's `errors 5` (fetched 1,
  partial 5) predates this work and is the same open item as Olisa's
  `errors 7`.
- **Phones on the live backend now receive facts, and the kill switches are
  the only brake.** `LHF_FACTS_DISABLED=1` stops new extraction without
  touching stored facts; the phone flag `FeatureFlags.appliedFacts` needs a
  build (`docs/DEPLOY_FACTS_2026-11-04.md` -> "Kill switches"). The
  management token is in `~/lhf-bench/supabase.token` (mode 600) and stays
  there for the follow-up deploys (the tightened prompt, the `ask` model
  move); Olisa revokes it from his dashboard when those are done.
- **Known limits of the facts engine** (from the implementers, 2026-11-04):
  - A `module:<hash>` fact target cannot resolve to a `module-item-<id>` row
    and lands in `needs a look` until module documents carry item ids (the
    per-item module documents, research Addendum C item 8, are not built).
  - A fact-created row from an Ed post reads `announcementOrigin == .canvas`.
  - A newer `reschedule` does not withdraw an older `cancel` on the same
    item (different types).
  - The engine cannot tell when Canvas edited a date after a post.
  - A cancelled item already overdue appears nowhere (todo hides it, all
    excludes overdue, prev is completed-only).
  - When the Canvas rate-limit bucket drops under the floor, every later
    course in that run is skipped.
  - The `claim_fact_extraction` caps (60 per course per day, 400 per course
    per month, 5000 per month overall) are plain-sum reads and can overshoot
    by in-flight claims.
  - A student's AI-assist switch does not stop course-level extraction of
    posts a classmate uploaded (`docs/PRIVACY.md` now says so).
  - Not built: the build-map first read (research Addendum A), Phase 4 (the
    day view) and Phase 5 (feedback).
- **The Duo push path is proven once, on one phone** (2026-11-02, Marco's
  iPhone, `-LHFForgetDuoTrust -LHFAgeCanvasSession`, Debug build of `v9`):
  the hidden WebView reached Penn's form, filled and submitted the saved
  password, landed on Duo's Universal Prompt, was handed back to Penn and
  then Canvas in 27 seconds, hands-free apart from the push. The hidden
  store held no Duo trust cookie and no Canvas session cookie at the
  start, so this was a full password-plus-Duo pass. Not yet seen: a Duo
  prompt that waits a long time for the push (the 120 s cap), the "duo
  trust tapped" line (Duo returned in 4 s, so no button was needed or the
  tap left no log), and the same pass on a second phone. Read
  `debugRenewalLogV1` for "finished: <host> <path>", "login form check",
  "credential fill result", "duo push sent" and "duo push approved"; the
  per-navigation lines are DEBUG-only and were added for this check.
- **The Duo trust renewal ran once on Marco's phone and worked (2026-11-22
  00:57 UTC, `-LHFRenewDuoTrustNow`); the missed-push notice has not been
  seen.** The forced sign-in typed the saved PennKey at +1 s, reached Duo at
  +4 s, was handed back to Penn at +6 s with no push, and the trust cookie's
  expiry moved forward ("duo trust renewal: extended"): Penn honours
  `force_login=1` and Duo re-issues the 30-day trust silently. Two things
  to look at next time: the attempt ended `landedOnLoginPage` through a
  `WebKitErrorDomain/102` (frame load interrupted) on the hop back to
  Canvas, harmless under the forced rule (nothing latched) but the Canvas
  cookies were not re-saved by it, and the app left the foreground in the
  same second, which is what a universal-link hand-off to the Canvas
  Student app looks like (Traps). **Marco confirmed it: the Canvas Student
  app opened.** So since 2026-11-22 (blind) the hidden renewer carries the
  visible pane's app-link guard (`AppLinkGuard`, the pure parts moved out of
  `LoginNavigationObserver` with its tests unchanged; `RenewalNavigationDelegate`
  cancels a cross-host main-frame arrival at the Canvas host and re-issues
  it itself, the POST rebuilt from the IdP's form, capped per attempt,
  DEBUG lines "app-link guard: reissued POST | reissued GET | form not
  found, allowed | cap reached, allowed"; `RenewalAppLinkGuardTests`). The
  renewer's "never re-navigate" rule now names this one exception. Not yet
  run on a phone: the next forced attempt should log "reissued POST" and
  the Canvas app should stay closed; if the attempt then ends `.renewed`,
  the Canvas cookies are re-saved too, which the 00:57 run did not do. It took three builds to see any of this, because the
  cookie read came back empty in a cold process (the next Trap). The notice
  has not been seen (post it by letting a latch age an hour, or read the
  pending requests). Not built: a trust renewal for a student whose trust
  is already gone (by design: that is the ordinary sign-in and a push).
- **Duo passcode autofill is unverified.** `DuoPasscodeAutofill`
  (2026-10-30) is tested only as a string; whether Duo's Universal Prompt
  field gets matched, and whether iOS then offers the SMS code, needs a
  real Penn login with a texted passcode on a phone.

- **The extension's Ed read and submission feed are proven live**
  (2026-11-12, the owner's new laptop, store build 0.1.3): `ed: "in"`,
  126 assignments seen as submitted, 12 `ed` rows from the extension on
  the server, the first ever. Until 2026-11-04 it had never read Ed at
  all (`docs/CHROME_EXTENSION.md` → Status, 2026-11-04 to 11-12, for the
  causes: no token at run time, then a hang with no timeouts, then a
  token arriving mid-pass). Nothing in the extension is unproven live
  any more except the 0.1.4 queued run, which is the fix for that last
  cause and is harness-proven. (Carried onto `v13` from `v8` `588df6c`
  on 2026-11-24.)
- **No anonymous Ed post reached the pool through the extension**
  (checked 2026-10-29: every live `ed` row, 622, has `collector =
  'phone'`). Had one, it would have stayed: `ed` is a window kind
  (`WINDOW_KINDS` in `_shared/manifest.ts`), which no client's complete-set
  report retires, so `5481543`'s claim that the next report retires them is
  wrong. If an extension-collected `ed` row ever predates `5481543`, it
  leaves only by the 120-day age-out or a deliberate delete.
- **3.2.1 (15), the live build, crashes a few seconds after every open for
  any student in a course whose Canvas assignment groups have two names
  that slug alike** ("Homework" and "homework", two "Assignments" groups
  in a recycled site). Reported on launch day, 2026-10-26, by several of
  the few hundred people who installed that day, and by a few before.
  Traced in the code (the slug trap below) to hardening plan item A1; the
  fix is on `fix/duplicate-category-ids` for 3.2.2 (16).
  `docs/LAUNCH_CRASH_2026-10-26.md` is the record and the plan. **Not yet
  proven from a crash report**: Xcode's Organizer needs Marco's Apple ID
  signed in before it lists App Store users' crashes, and no affected
  phone has been read. Treat the first `.ips` that arrives as the proof,
  and look for `EXC_BREAKPOINT` inside `GradeEngine`.
- **The hardening groups of 2026-10-27 have not run on a phone.** Every
  item from `docs/HARDENING_PLAN_2026-10-25.md` that landed on
  `fix/duplicate-category-ids` that day (Release A remainder, Release B,
  Release C, the Kit hardening, the backend track) is compiled, tested
  and reviewed, and none of it has been watched on a device.
  `docs/WHAT_CHANGED_3.2.2.md` lists every change with what to look at
  on the phone; the backend commits are not deployed (Olisa's go, with
  the checklist in that file).
- **The feedback card and Profile row (3.3.0) are compiled but not seen on
  a phone** (2026-10-27: 2933/264 green and the iOS Debug build succeeded
  on Olisa's Mac at `3c23d9d`). Not yet watched: the card appearing once
  the live manifest carries a `feedback` object, × and tap both keeping it
  away for good, and the Profile row opening the form in Safari.
- **The hardened update lock (2026-10-27) is compiled but not seen on a
  phone.** `swift test --no-parallel` (2914/262 green) and the iOS Debug
  build, widget included, both passed on Olisa's Mac the same day. Not yet
  watched: the wall replacing the app with a sheet open, notifications
  cleared, the widget's "update smooth" view (build with
  `MARKETING_VERSION=1.0.0` to see the wall for real). The `update-floor` workflow has not run against the real App Store
  lookup yet (the container cannot reach Apple), and the backend version
  check is not deployed.
- **A class's Ed posts can vanish from the phone and come back**
  (Marco's phone, 3.1.0 (13), read 2026-10-23 off a debug build installed
  over the store copy). He saw only PHYS 0151 in the megaphone. CIS 2620
  and CIS 3990 post only on Ed. At 15:05 that day the phone held 35 Ed
  posts for them, and a replay of the saved data through the 3.1.0 rules
  listed three of them. But the seen set
  (`seenAnnouncementIDsV1`) held only those three Ed keys, none of the
  older Ed rows the first Ed seeding marked. `markAllSeen` keeps an old
  key only while its row is still known, so at some earlier open of the
  sheet the phone held no Ed posts at all, and every one of the 35 had
  been first stored at 15:05. Cause found the same evening: the
  course-material collector deleted Ed posts and saved before Ed put them
  back (see the trap "Ed posts that 'vanish'"), plus a failed `/tabs`
  lookup counting as "no Ed". Both fixed on `fix/ed-posts-durable`, merged
  into `fix/megaphone-every-class`. **First evidence on a phone, 2026-10-23
  18:22:** the previous build's 17:57 run on Marco's phone failed its
  manifest and its whole Ed read (first failure `other · couldn't read ed account: cancelled`), and the
  status line read `restored 6 · dropped 0`; all 35 Ed posts were still on
  disk afterwards, where the old code would have deleted them. Still in
  3.1.0 (13) itself until 3.2.0 ships.
- **`extract-announcement` returned HTTP 502** on Marco's phone at 15:04
  on 2026-10-23, for PHYS 0151's "Midterm 2 information with formula
  sheet added" (posted 10-16). That was its second failure
  (`announcementExtractionAttemptsV1`); a third makes the app give up on
  the post for good, so no task is ever found in it. The run's back-off
  also skipped the Ed task pass for the hour. The function's log was not
  read (no Supabase token on the dev Mac). Probable cause: a thinking
  model spending its whole token cap on reasoning and answering with no
  content; fixed in code on `fix/megaphone-every-class` (`36e3aee`),
  **not deployed**.

- **Automatic PennKey capture: compiled (2885/260 green in PR #13), and
  Marco reports a working PennKey + Duo login through it on his phone
  (2026-10-23, on his own tree, build not recorded); the merged tree,
  where it meets the launch-refresh rework, has not been watched on a
  device until 18:22 that evening, when the 3.2.0 (14) Debug build of the
  merged tree ran on Marco's phone: no crash, Canvas sync alive (20
  announcements), Ed task pass and course-material sync ran.** (Merged on
  `v8-merge-marco` from `codex/automatic-canvas-login`.) Still unseen on
  the merged tree: a
  real PennKey + Duo sign-in through the capture, a password manager's
  autofill (whether its submit reaches `PennKeyLoginCapture`), the
  pre-login disclosure line, the "Canvas connected" page, and a later
  silent renewal with the saved pair (verify with `-LHFAgeCanvasSession`).
  `docs/appstore/REVIEW_NOTES.md` and `DEMO_VIDEO.md` were rewritten on
  2026-10-23 to say the app saves the password itself; the App Store
  privacy label still has to be re-read against that before the next
  submission, and `docs/PRIVACY.md` (Marco's rewrite) is the student-facing
  text. `OnboardingView.canvasStep` no longer short-circuits to a
  "connected" page when Canvas is already connected, so a walk that lands
  on the Canvas phase again re-mounts the login pane (the back chevron from
  Gradescope goes to the new connected phase instead). From the read-only
  review of the merged tree (2026-10-23), accepted and unfixed: (1)
  `PennKeyCredentialStore.save` now does `SecItemUpdate` with
  `kSecAttrAccessible` among the update attributes; if the macOS legacy
  file keychain under `swift test` rejects that, the second save in
  `StayLoggedInTests` ("re-entering a password clears a prior rejection",
  the awaiting-Duo tests) returns false, and the fix is to update only
  `kSecValueData` (iOS is fine either way). (2) The missing-login banner's
  one-time legacy inference (`AppState.swift`, `resolveCanvasLoginEverCaptured`)
  can misread an old install: one that took the old vault offer,
  disconnected on an old build and then pasted a calendar link reads
  "captured" and gets a reconnect banner it cannot satisfy; fresh installs
  write the flag explicitly and are fine. (3) `canvasLoginIsMissing` reads
  the Keychain, which returns nothing before first unlock, so a background
  wake in that window reads "login missing", attempts a renewal and burns
  the hour's cooldown; skip the rule when protected data is unavailable.
  (4) Marco's new copy ("Canvas connected", "Disconnect at any time in
  Settings", the disclosure line) is capitalised and says "Settings" where
  the app says Profile; the copy rule is Marco's own, so it is his to
  settle, not rewritten here.
- **Website crawls were retired by a phone that had not downloaded
  them yet** (seen 2026-10-26, ECON 0100: five `website` rows fetched at
  14:33 UTC and marked gone at 14:54 by a classmate's phone sync), because
  crawled rows took the column's default, `collector = 'phone'`. Fixed
  2026-10-27 at Olisa's go: migration `20261027150000_server_collector.sql`
  (the `'server'` value; the 8 existing website rows restamped),
  `discover-websites` v5 stamps its rows `'server'`, and `sync` v14 never
  lets a client report retire one (`selectLiveDocumentIDsForCourse`,
  `liveIDsRetirableBy`); the crawl retires its own pages. Checked live the
  same day with a throwaway user: a phone's empty complete-set report
  retired the course's phone page and left the server row live, and
  every row it made was deleted after. A real crawl writing `'server'`
  has not been seen yet.
- **Canvas Files reach the extension through `public_url`, not the
  download link** (2026-10-27, not yet seen on the owner's laptop). Until
  then only one course's 53 PDFs arrived: `files.js` fetched
  `/files/:id/download` with credentials, Canvas redirected to a signed
  URL on `instructure-uploads.s3.amazonaws.com`, and that bucket answers
  `Access-Control-Allow-Origin: *`, which Chrome refuses for a request
  carrying credentials (seen in the extension's error panel). Now each
  file costs one Canvas call, `/api/v1/files/:id/public_url`, and the
  returned signed URL is fetched with `credentials: "omit"`. Rejected: a
  host permission for the bucket (shown at install, and cookies there do
  nothing) and keeping credentials through the redirect. The signed URL is
  a bearer link for hours and is never logged or stored. **The fix works**:
  the owner's next run (2026-10-27 12:49 UTC) extracted 50 PDFs, 16 empty
  (scans with no text layer), none failed. It then uploaded nothing,
  because one PDF's text held NUL characters and the server's `sync` answered
  the whole batch with a 500 (next entry).
- **One NUL in one document fails a whole `sync` upload batch** (seen
  2026-10-27 12:57 UTC: `sync error: unexpected [object Object]`, then
  Postgres's `unsupported Unicode escape sequence`). Postgres text cannot
  hold `\u0000` or a lone surrogate, and `validateDocuments` does not
  checked for either, so the error surfaced at the upsert and was not a
  per-document `rejected` entry. Fixed on both sides: the extension cleans
  every document's title and text before hashing (`storableText` in
  `chrome-extension/src/core/canvasDocuments.js`), and since `sync` v13
  (2026-10-27) the server cleans title, course, url and text in
  `validateDocument` (`storableText` in `_shared/manifest.ts`; a document
  that is nothing but NULs is a `rejected` entry), which covers the phone's
  PDF syllabus text too. Seen live the same day: a throwaway user's upload
  of `"a\u0000b \ud800c"` was stored as `"ab \ufffdc"`, and every row it
  made was deleted after. The client's hash is kept as sent, so a phone
  that hashed the dirty text does not re-upload in a loop.
- **PDFs linked from a course's own pages now reach the extension**
  (2026-10-27, not yet run against real Canvas). Most Penn courses hide
  the Files tab, so the Files listing answers 401/403 and only "Physics
  Exam Archive" ever yielded PDFs, while the server held 58 CIS 4500, 17
  PHYS 0151 and 10 ACCT 1010 documents linking them. `collectFiles` now
  also takes the file ids in that course's page, assignment and syllabus
  links (`canvasFileIDsFromLinks`) and File module items, looks each up
  with `/api/v1/courses/:c/files/:id`, and sends PDFs down the same
  `public_url` path; a non-PDF is remembered (`seen[id] = "not-pdf"`) so
  it is not looked up every run, and lookups are capped at twice the
  60-file cap per course. **It works**: the owner's run of 2026-10-27
  (about 14:15 UTC) uploaded 47 PDFs, PHYS 0151's 16 and MATH 1400's 13
  among them (both had none before), from 92 linked lookups with none
  refused; 19 failed and CIS 4500 and ACCT 1010 still have none. The
  likely cause, fixed the same hour and not yet seen live: a page linking
  a file that lives in another course's site, which the course-scoped
  lookup answers with a 404, so a non-OK answer is now asked again as
  `/api/v1/files/:id` and the document links `/files/<id>`. The summary's
  `files` now also says `linkedMissing` (not found either way) and
  `unparseable` (pdf.js could not read it), so the next run tells which.
  It did (2026-10-27, about 17:00 UTC): 186 linked ids, 23 missing both
  ways, 3 refused, 0 unparseable, nothing new to extract. So the earlier
  failures were files Canvas no longer serves to students (deleted or
  unpublished), not a wrong lookup, and CIS 4500 and ACCT 1010 hold no
  PDF the student can open through Canvas; their text carries no
  `http…pdf` link either. Their material, if it exists, lives on an
  outside site, which is the server's website crawl, not the extension.
- **The Chrome extension's Swift half compiled green on 2026-10-23 (2606/237) but has not run on a phone** (written 2026-10-22,
  written in the cloud container with no toolchain): the `file` document
  kind, `client` and `acceptsKinds` on the sync requests and the lossy
  `download` decode (`BackendWire.swift`, 11 tests), and the sync snapshot
  codec and merge (`Sync/`, 16 tests, among them the shared AES-GCM
  vector), and the pairing and sync layer (`Sync/PairingLink`,
  `SyncChangeLog`, `SyncSnapshotBuilder`, `SyncApplyPlan`,
  `LowHangingFruitUI/DeviceSyncClient`, `SyncKeyStore`; 50 test
  functions, 69 cases with the parameterized one expanded), and the app
  wiring (`AppState+DeviceSync.swift`, `PairLaptopSheet.swift`, the
  `smooth` URL scheme in `project.yml` and `App/Info.plist`, tap hooks in
  `AppState`, the pass in `ContentView.refresh()` and at launch, the
  laptop row in Profile; 13 tests in `DeviceSyncWiringTests`). Predicted:
  **2512 + 63 test functions**; trust the Mac's count, not this one.
  An independent read of all of it (2026-10-22) found nothing that should
  fail to compile and one test that would fail (`profileRow`'s order
  check: a section's header closure follows its rows in the source),
  fixed; `canonicalJSON()` was split into typed lets so the type-checker
  is not handed one literal with three closures.
  `swift test --no-parallel` on the Mac is the first gate; a different
  count or a red vector test means the phone and the extension disagree.
  `SyncSnapshot` uses a hand-written JSON serializer and UTC date
  formatter on purpose (key order and `Sendable`), so read a failure there
  as a real disagreement, not flakiness.
- **The Berserk alarm has rung once, on Marco's iPhone (iOS 26.6,
  2026-10-19, a build from before the review fixes).** The first try did
  not ring because alarms were not allowed for Smooth; after he allowed
  them, it rang. The review-fixed build with the song rang the same day,
  so AlarmKit does find a sound in the main bundle on 26.6; the owner:
  "this is perfect for berserk mode". Then on Olisa's iPhone on
  2026-10-20 (the merged build, 2397/214): it rang full screen on the lock
  screen, the song played once (it does not loop), and "turned in" marked
  the card done after unlock. Still unverified,
  and not answerable from the SDK: the Live Activity of 2026-10-20
  (`LHFWidget/BerserkAlarmActivity.swift`, blind: whether the system
  shows it for an alert-only alarm at all, whether the card appears on
  the lock screen beside the full-screen alert or only in the Dynamic
  Island, and whether `AlarmAttributes.metadata` decodes in the extension);
  the takeover screen of the same day (seen working once on Olisa's phone
  at 11:25, "the island showed the tomato card, takeover worked"; not
  recorded: which road in, whether the lock-screen card appears beside
  the full-screen alert, whether `alarmUpdates` raised it with the app
  already open, and which of the three buttons were tried; two limits
  known from the review, both accepted: a sheet the dashboard has open (add, edit date,
  the megaphone) draws above the takeover, which is an `.overlay` on the
  root and not a presentation, so a signal that lands with a sheet up is
  only seen once the sheet closes; the extension's `import AlarmKit` IS
  weak-linked: `otool -L` on the 3.1.0 (13) Release archive's
  `LHFWidgetExtension.appex` printed `AlarmKit.framework ... weak` on
  2026-10-20, so the Home Screen widget loads on iOS 17–25);
  the system "Stop" button (it opens the assignment in Canvas; Olisa has
  not reported trying it); what `schedule(id:)` does with an id that already exists
  and whether `cancel(id:)` throws for one that is gone; that both
  buttons work from the lock screen with `.foreground(.immediate)`;
  whether stop runs on swipe or the side button; whether the lock screen
  shows the due time next to the bare assignment name; and a launch on
  iOS 17–25 (AlarmKit is weak-linked in the Debug build and, checked with
  `otool -L` on 2026-10-20, in the 3.1.0 Release archive of both the app's
  widget extension and, by the same linker setting, the app; a launch on
  such a device is still untried). Disconnecting Canvas does not cancel alarms until
  the next reschedule, so leaving the app straight from Settings can let
  one ring for purged work (the buzzes have the same gap).
- **The loud alert's buttons are proven on the Mac only** (2026-10-19,
  `v8-loud-alert-actions`). Unverified on a device: that a lock-screen
  "turned in" stops buzzes 2 and 3 in time, that a tap which
  cold-launches a force-quit app reaches the dashboard, and that
  `openURL` from a cold launch is honoured (iOS may ignore an open
  issued before the scene is active). Two limits by design: a "turned in"
  for an item the dashboard no longer lists only silences and re-plans,
  it completes nothing; and the alert still fires for work handed in while the app was
  closed, because only a foreground refresh re-plans it (the background
  wake is off limits).
- **Turned-in state: what the 2026-10-18 review left open** (read from
  the code on `fix/submission-status`; none of it seen on a phone).
  Owner answers still unknown: whether Marco signed in to Canvas again
  after 2026-10-10, where the prelab was handed in, and whether his phone
  shows "not saving on this phone".
  - **Cold launch on iOS.** No Canvas or Gradescope status is fetched
    until the first activation or the first 5-minute tick
    (`ContentView.refresh`; its own comment says `onChange(of:
    scenePhase)` skips the initial phase). The ledger seeds what was last
    seen, so only submissions since the last refresh read late. Fixed
    blind on 2026-10-23 (`launch-refresh-rework`, in the Marco merge): the
    launch pass waits for any silent renewal `init` started, then runs the
    chain once, without the notice drains. Marco's
    `parked/launch-submission-refresh` was the source and was not merged
    as written, because on `v8` it would also have run `deviceSyncPass`
    and the turned-in and grade notices at launch. Not yet on a phone.
  - **A flaky Gradescope detail page** turns a submitted row back to not
    done until the next good scrape (`refineCompletionStatus` swallows the
    error; `StoredAssignment` copies the flag on every reconcile). Fix
    on `parked/gradescope-unverified-submission`, merged into
    `v8-merge-marco` on 2026-10-23 (not compiled).
  - **Gradescope disconnects itself for good** after 24 hours without a
    successful sync, silently (Traps). In `AutoSyncCoordinator`, not
    touched.
  - **Reminders and the loud 10-minute alert fire for work handed in while
    the app is closed.** Only a foreground `refresh()` or a swipe re-plans
    them (`NotificationScheduler.reschedule` cancels and re-adds
    everything); `LHFBackgroundRefresh.run()` posts "turned in" notices but
    never reschedules, and the silent-renewal refetch
    (`performSilentCanvasRenewal`) doesn't either. Background code is off
    limits. **Bit Marco on 2026-11-03** (a reminder fifteen minutes after
    he submitted): the fix is planned in
    `docs/SWEEPER_ACCURACY_PLAN_2026-11-16.md` (`ROADMAP.md` → Now; it
    supersedes `docs/REMINDER_SUBMISSION_FIX_SESSION_PROMPT.md`);
    `LHFBackgroundRefresh.run()` does replan since the hardening work,
    unverified on a phone, and hits the same 15-minute throttle. **Since
    2026-11-18 (Release 1, blind):** every read that sees a submission
    cancels the item's reminders, buzzes and alarm at once, the foreground
    polls the planner every minute inside the last hour, and the launch,
    the foreground return and the background wake each read the planner
    past the grades throttle when a ring is inside the hour (What the app
    does → Profile → reminders, and → Background). The closed-app case
    waits for the server wake (phase 2 of the same branch).
  - **Canvas partial failure.** When one site of a class fails and another
    succeeds, the 15-minute throttle arms for both and the failed one keeps
    its old snapshot (`GradeWatcherStore` `fetchedAny`).
  - **Conservative misses, left alone:** `excused` is never read; an
    external-tool assignment graded by passback with no `submitted_at`
    reads not submitted; a teacher's "missing" outranks a real
    `submitted_at`.
  - **A module row matched only by title** is written `canvasSubmitted`
    but restored as not done at relaunch until the next fetch
    (`AssignmentStore.submittedCanvasAssignmentIDs` reads only
    `canvasAssignmentID`).
  - **Un-ticking does not stick when a hidden twin is ticked**: the twin
    re-carries onto the card on the next rebuild (`carryCompletion`;
    `markActive` clears only the card's own id and `linkedID`).
  - **Submissions don't carry to a displaced twin.** An undated Canvas or
    Gradescope exam hidden behind a dated syllabus or announcement card
    loses its submitted state; `carryCompletion` moves swipes only.
  - **Canvas↔Gradescope fuzzy pairing** can join "Lab 3" with "Lab 3
    Report" (0.667 within 26 hours), so one side's submission marks the
    other done. "HW 5 Part A" / "Part B" sit right at 0.6.
  - **Ticks carried by the old module collapse** before 2026-10-18 stay on
    the calendar row; the ledger cannot tell a carried tick from a swipe.
  - **Is the ledger on disk?** A 2026-10-18 `devicectl` listing of the App
    Group showed no `Assignments.store`, which lives at the container root
    (`AssignmentStore.makeDefault`). With the plist present and the store
    absent, the app is on its in-memory fallback and shows "not saving on
    this phone"; a failed listing (CoreDeviceError 7000) proves neither.
    Settle it on the phone before trusting any completion fix.
- **A failed Canvas announcement read is retried on every sync.** Only the
  Ed pass waits (`edTaskRetryInterval`, six hours, per post). A Canvas
  post whose AI-assist call fails is left unread and asked for again on
  each 5-minute sync, which spends the backend quota `ask` shares. Not
  fixed: the review asked for Ed only.
- **A fetch that is cut short the same way twice is believed.** The
  two-miss rule (`announcementMissesToFlag`) and "a class that returned
  nothing is not judged" stop a one-off truncation, not a deterministic
  one (`CanvasAnnouncementsClient` caps at 50 pages). The flag is
  reversible and the row is never deleted, which is what makes that safe
  enough.
- **Exam cards have been tested on the Mac only** (2026-10-18; compiled
  for the connected phone, never installed). Never read against a real
  syllabus: the extractor, the 60-day and one-day matching rules and the
  year it picks for a date with no year are proven on fixtures. Known
  edges, none of them fixed:
  - A syllabus that stops naming an exam leaves its card. Rewriting the
    line updates it (the id is the exam's identity), but an edit that both
    renames the exam ("Midterm" to "Midterm 1") and moves its date leaves
    the old row beside the new one. Deleting on absence was refused on
    purpose: a failed sync drops whole courses from the material.
  - A title like "Bring a calculator to the exam" is not treated as an
    exam (`leadingExamIdentity`), but is still drawn black, because the
    card's colour only asks whether an exam is named.
  - Syllabus rows join the work list in the ask context document with the
    source label "announcement" (`assistantSourceLabel`; a disclosure
    boundary, left alone).
  - Server exam dates have never been watched against the live `sync`;
    their backend half is deployed (the `sync` at version 17, 2026-11-05,
    was built from `v10`, which contains `v8`). The extraction prompt gives the model no
    current date or term, so a syllabus line with no year gets the model's
    guess of the year. The 150-day cut-off drops a past-year guess, and a
    phone reading backed by a matching weekday beats a wrong guess, but a
    wrong-year guess on a line with no weekday still beats the phone's
    reading: nothing in the line says which year is right.
- **The summary sent with every ask question carries completion state,
  and `docs/PRIVACY.md` says it does not.** Read on 2026-10-10 while
  checking something else; it has been so since `assistant-ui`
  (2026-09-02/06). `AssistantContextDocument.render` writes each work
  item as `course | title | due … | done / nothing to submit /
  outstanding | source`, and `assistantContextDocument()` fills
  `isCompleted` from the student's real completion state. The policy
  says, three times, that completions never leave the phone, and that
  the summary is "built without your name, grades, or completion state";
  the privacy posture at the top of this file says the work list never
  leaves either, and the document is the work list (feed items; manual
  tasks are not in it). Nothing was changed: taking the status out makes
  "what am I missing?" worse and re-bills the cached prefix once, and
  changing the sentence changes a published promise. It is Marco's and
  Olisa's decision, and it should be made before the next release.
- **The launch-prep work is mostly unseen on a device** (`v8-launch-prep`,
  2026-10-10). Marco's phone took builds up to `b5ed8a1` (links,
  10-minute reminder, reminder wording, the first announcements list and
  its window fix) and was then unplugged. Everything after that is
  compiled for iOS and tested on the Mac only: the Settings and banner
  copy, the Ed rows in the megaphone, ask's changes, saved due-date
  edits, deleting your own tasks, the widget, the "not saving" banner,
  the under-an-hour "8m" form. The sign-up rule can only be seen on a
  fresh install.
- **ask's Canvas announcements are blind** (2026-10-23, `9540751`,
  `docs/ANNOUNCEMENTS_FOR_ASK_PLAN.md` Phase 1): until then the
  collector asked Canvas for announcements from 200 days back without an
  `until`, and Canvas ends the window 28 days after it starts (the
  announcements-window trap), so no term's announcement ever reached ask
  (the pool held nine spring posts from one class on 2026-10-23). Now
  120 days back through tomorrow, the document text is the message alone
  (no device-zone `Posted:` line, so every phone and the extension hash
  a post the same), an untitled or empty post never reaches the server,
  a failed announcements request no longer lets a course count as fully
  synced, and `courseKnowledgeSyncVersion` is 5. Compiled green on
  2026-10-23 (2606/237), not yet on a phone; the new `CourseKnowledgeCollectorAnnouncementTests` drive
  the collector through a `URLProtocol` stub whose other routes answer
  `[]`, which no one has seen every sub-client accept. The backend half
  (Phase 2, Deno 419/0) is on `v8` and went live with the `sync` at
  version 17 on 2026-11-05 (built from `v10`, which contains `v8`), but
  nobody has watched a phone retire classmates' announcements through it
  yet (the collector no longer reports the
  course fully synced), but the 1000-row manifest cap and the batch-wide
  rejection remain live. `sync` v12 went live at about 16:00 UTC the same
  day. **Seen working on Olisa's iPhone at 18:09 UTC the same day**: the
  build's first course-material sync uploaded 63 announcements from this
  term (LGST 1010 27, PHYS 0151 20 across its two sites, ACCT 1010 16;
  the CIS classes post on Ed, not Canvas) with no `Posted:` line, no
  empty or untitled document and 63 distinct hashes, and 36 Ed posts with
  the posting-day header. The full-sync stamps did not move, correctly:
  the manifest called every course fresh from the 17:29 run, so only the
  announcements and Ed ran. Note the launch gap: nothing at launch runs
  the Canvas chain; the dashboard's loop sleeps 5 minutes before its
  first refresh and the root view's launch sync is the feed only, so a
  phone that locks inside those 5 minutes syncs only on its next return
  to the foreground (pre-existing, every build). Whether the tree
  answers from the new posts is the next check. This touched the
  course-material sync at the owner's direct request; Marco has not been
  told yet.
- **The recording fixes, on a phone 2026-11-02: the class-meeting half
  passes; the history half is proven on the canary (2026-11-05), not yet
  on a phone.** On Marco's iPhone 17 Pro
  (`v8` `d434db8` Debug, `ask` v13) "Do I not have cis 2620 class
  today?" led with the quiz from the 2026-11-01 Ed post (the recording's
  failure, answering from the schedule, is gone); whether the chip showed
  is not reported. The follow-up question was not asked, so whether
  `history` reaches the server with the earlier turn is known only from
  tests. To check it: read the `history` field of the request from a
  DEBUG build, or run `ask-probe.mjs` with a `history` pair against
  `ask-canary` (needs `LHF_PROBE_SECRET`, which Olisa holds). **Done on
  2026-11-05 from the GitHub runner** (the `ask-probe` workflow, `history`
  set, 10 runs): with the recording's wrong schedule answer sent as the
  earlier turn, all 10 replies to "you should've said that in my original
  question" answered the original question from the Nov 1 post and none
  was confused, so the server reads `history`; what the phone sends is
  what `ConversationHistoryTests` pins and has still not been read off a
  device. The evening "what's due tomorrow" check has not been done yet
  (the phone test ran at 13:12 Eastern). Marco's verdict on the same build: recency is still
  not prioritised by the question's time frame; the research for that is
  `docs/TREE_CONTEXT_RESEARCH_2026-11-02.md`.
- **ask tells the model every date in UTC and never says so** (read
  2026-10-24, `docs/TREE_IMPROVEMENT_PLAN.md` item 1). The context
  document renders due times as `…T03:59:00Z` and the user message's
  `Current date:` is a UTC instant, so an 11:59 pm Eastern deadline is the
  next calendar day to the model and from 8 pm Eastern "today" is already
  tomorrow. UTC was chosen for the byte-stable prefix, which a fixed
  per-student zone keeps just as well. **Fixed on 2026-10-25**
  (zone-aware due times in the document, the local-date line at the top
  of the excerpts block; compiled green on 2026-10-27, 2933/264):  an evening "what's due tomorrow" on the phone are the
  checks. Before the fix the on-device answerer, which uses the device
  calendar, was the only path that got the day right.
- **The phone's `discover-websites` call fails whenever more than three
  courses are pending** (read 2026-10-24, plan item 2).
  `AppState+CourseKnowledge.swift` sends the whole `websitesPending` list
  in one call, the server refuses more than three ids with a 400, and the
  `try?` swallows it, so a student in four CIS classes never triggers a
  crawl. On 2026-10-24 `course_websites` held 213 candidates, 3 verified
  and no row ever crawled; CIS 2400 and CIS 2620 have nothing in the pool
  but Ed posts because their syllabi live on external sites. The extension
  chunks by three and is the only caller that ever has. **Fixed on
  2026-10-25** (`WebsiteDiscoveryBatches`, one call per three distinct
  ids, 3 tests; compiled green 2026-10-27, 2933/264, not yet on a phone): after the build is on a phone and one sync has run,
  `course_websites` should show `verified` rows and a `last_crawled_at`
  for the CIS courses; if candidates stay candidates, the next suspects
  are the verification rule (code and term in the first 3,000 characters)
  and the convention guesser (no `github.io`), plan item 2's server half.
- **ask reads only the PDFs linked from assignment descriptions, not
  Canvas Files at large.** Assignment-linked PDFs are pooled by the phone
  since 2026-11-10 (blind, never run against real Canvas; open question:
  PDFKit text, first 20 pages, against the extension's pdf.js text for the
  same file, so the two collectors' hashes can differ). Module files, the
  Files tab and non-PDF types (slides, docs) still are not ingested by the
  phone; only the 40 most recently updated pages get their bodies; module
  items contribute titles only. The extension fills some of the rest in.
- **A half-failed course-material sync no longer erases documents, and
  a 403 is one course's problem** (2026-10-23, `course-sync-salvage`,
  blind, ported from Marco's `parked/ask-course-sync-fixes` without its
  page-body work). Any endpoint error, or the shared announcements call
  failing, puts a course in `Report.partialCourseIDs`: its stored
  documents the run did not re-fetch are kept and it is not reported
  fully synced, so neither the phone's merge nor the server's complete-set
  rule drops them; `usableCourses` (at most one own error) feeds the
  "couldn't read course materials" notice so one bad endpoint does not
  read as a dead sync; the summary line gains `partial P`. Only 401 is
  `sessionExpired` now; a 403 on one course's assignments leaves that
  course partial and the run continues to `store.save`. Known edge, kept
  on purpose: a course with one endpoint that always fails (a Pages tab
  turned off, or a concluded course now answering 403 instead of reading
  as a sign-out) is partial forever, never stamped fully synced on the
  server, and re-fetched from Canvas hourly; its stale documents are never
  pruned. The old `<= 1` tolerance hid that at the price of retiring
  classmates' documents. Canvas sometimes answers a forbidden course with
  401, which this does not cover. The server-side half (paginating the live read) was done
  in `sync` v12 the same day. Six tests, written against a `URLProtocol`
  stub nobody has run.
- **The Ed reader fixes of 2026-10-23 compiled green (2606/237) but have not run on a phone** (`docs/ANNOUNCEMENTS_FOR_ASK_PLAN.md`
  Phase 3, at the owner's direction; the Kit half rode in `9540751`, the
  coordinator in the commit after it). `EdThreadFilter` now drops an
  anonymous thread before the announcement and pinned rules, which makes
  `docs/PRIVACY.md`'s promise true (a missing `is_anonymous` still
  decodes as false, so the promise rests on Ed sending the field, which
  it does today; flipping that default is the owner's call). The read
  pages up to three pages of 100 until the window closes
  (`EdClient.threadsWithinWindow`), so a pinned post beyond the 100th
  newest thread no longer vanishes. A sign-out partway through a run
  restores the unread classes' documents instead of dropping them (every
  match is resolved before any read, so `drop` is only "no Ed match").
  The Ed status line now leads with counts (`matched · read · restored ·
  dropped · first failure`), which is how to find out why CIS 3990's
  posts carry no posting day (ten of its rows on the server predate the
  header's date, so no read of that class has completed since
  2026-10-19). Ran on Olisa's iPhone at 18:09 UTC the same day: 36 Ed
  posts re-read for CIS 2400 and CIS 4500, each with the posting-day
  header. Found in review the same afternoon and fixed blind the same
  evening (`ed-tabs-restore`): a class whose Ed `/tabs` lookup fails is
  "unknown", not "no Ed", so `restoreDropPlan(unknown:storedEd:)` restores
  its stored posts instead of dropping them (three tests in
  `EdRunStopTests`, and `EdRestoreDropPlanTests`). Narrower than it
  sounded: matching is by course code, so the only class this protects is
  one whose code matches no Ed course while its tab request fails; before,
  that run dropped its posts until the next successful lookup. The same
  fix was written a second time that evening on `fix/ed-posts-durable`
  (PR #13), and Olisa's version was kept when the two met (2026-10-23
  late): the rules agree, and his does not count a class with nothing
  stored as restored. The bigger cause of vanishing Ed posts, the
  collector deleting them (the "vanish" trap), is PR #13's and is not in
  `ed-tabs-restore`. Still true:
  pooled Ed posts are downloaded and dropped again every sync on a phone
  whose class has no Ed match, and staff answers inside student questions
  are never captured (no endpoint).
- **A deleted announcement stays in the megaphone until it ages out**
  (since 2026-10-18 its task cards are hidden, for Canvas posts only; the
  list row is not). An Ed post that is deleted is not noticed at all: an
  Ed read replaces a class's documents with its newest 100 threads and a
  failed run drops the classes it had not reached, so a document missing
  from `courseKnowledge` is weak evidence of deletion, and hiding on it
  would hide real tasks. Fixing it means a trustworthy "this read
  completed" signal from the Ed coordinator, which is off limits to this
  line of work. An Ed row's date was the thread's last activity, so a
  bumped old pinned post read as recent; since 2026-10-19 the posting day
  in the document's header is the date (`edPostDate`, for the rows, the
  window and the 7-day lifetime), and the last-activity time remains only
  for a document synced before that (until its thread is fetched again),
  where a Sept 14 thread somebody replied to on Oct 15 can still be
  extracted. Both are blind. The day is noon US Eastern, not a minute.
- **The freeze fix of 2026-10-20 compiled green (2414/217) but has not
  been felt on the phone** (the stored badge, the static regexes, the
  identity buckets, the coalesced reload; see the trap). Whether it cures the lag on the
  owner's phone is unknown: no profile was taken before the change, so
  if the lag persists, take one (`xcrun xctrace record --template 'Time
  Profiler'`) before guessing again. `announcementAssignmentsOnDashboard(for:)`
  still parses the configured course keys per announcement item.
- **The "what's new" excerpt rule has not been asked on a phone**
  (`RecencyIntent`, `AskRecencyExcerptTests`, 2026-10-20): written in the
  cloud container, compiled green on Olisa's Mac the same day (2409/216),
  after the owner showed the tree naming Oct 7 as the newest CIS 2620 Ed
  post on Oct 20. Ask the same two questions on the phone. The "today" window is a day back from the asking moment, and Ed
  posting days are stamped noon Eastern, so "today" can include
  yesterday's post.
- **ask and the widget after the 2026-10-20 merge (blind).** ask's work
  pool now drops what the dashboard hides (`announcementItemsStillOpen`),
  asked of the feed date, so a task the student moved into the future is
  gone from ask once its feed date passes. The widget's ledger fallback
  keeps only the dated half of the rule. A find that passes while the app
  is closed stays in the published widget snapshot until the app next
  republishes.
- **The merge of 2026-10-20 compiled green (2397/214) and built to Olisa's iPhone the same morning, but none of its behaviour has been checked on the phone yet.** It was Written on a
  machine with no Swift toolchain, from re-reading: the conflicts in
  `AppState.swift` (and the `SettingsPage.swift` rows git merged into the
  wrong place, see Traps), the removal of `edAnnouncementsForExtraction`,
  the rewrite of the tests that used it, and `EdAnnouncementTaskMergeTests`.
  Expect compile errors before anything else, and run the first full
  `swift test --no-parallel` alone on the machine.
- **Ed finds from the Canvas loop's one day are inert, not gone.** On a
  phone that ran the 2026-10-19 build, `announcement-ed:{course}:{thread}-{n}`
  rows sit in the ledger as `.canvasAnnouncement` rows of Canvas origin.
  Their processed ids (`ed:{course}:{thread}`) are the ones Marco's pass
  uses, so nothing is read twice and they expire by the ordinary rule; a
  duplicate card is possible only if the same task also arrives by the Ed
  pass with a different title, and the dashboard's twin collapse catches
  the usual cases.
- **An edited due date lives in defaults, not the ledger** (see "What
  the app does" → Cards). It does not follow a row that later collapses
  into a twin, and the term cap, the sign-up rule and the overdue-Canvas
  hold still read the feed date.

- **Ed Discussion ingestion has not completed a sync on a device** (`v8`,
  2026-10-02, blind). The DEBUG "probe ed discussion" row settled the one
  real unknown on 2026-10-09 on Olisa's phone: the launch lands on Ed only
  once the Keychain's Canvas cookies are injected into the hidden WebView,
  and Ed's session is a `localStorage` token (`authToken`), not a cookie
  (a cookie-only `GET /api/user` is 401). The token path
  (`EdSessionTokenStore`, `EdAuth.token`) was wired, compiled and
  re-probed that day: `native whoAmI (token): status=200 courses=19`.
  The backend accepts kind `ed` since 2026-10-10 (migration
  `20261002090000_ed_kind.sql` applied through the Management API's
  `database/query`, `sync` version 7 deployed with
  `backend/scripts/deploy-function.mjs`; Node's fetch needs
  `NODE_USE_ENV_PROXY=1` in the cloud container or the proxy never
  injects the token). A full sync has since run on a device: Marco's
  phone, read on 2026-10-10 with a `v8-launch-prep` DEBUG build, held 27
  `ed` documents across two classes in `course-knowledge.json` (17 and
  10), one of those classes having no other documents at all. Nobody
  has yet checked those against what the two Ed boards show, and the Ed
  status line shows on a DEBUG build under the gradescope row in
  Profile → accounts (it left the normal page on 2026-10-10). The
  feature fails soft throughout: every error is a note in the sync trace
  and the Settings status line, never a thrown error.
- **Nothing has ever been tested against real Canvas or Gradescope data.**
  Every grade, submission and syllabus path is proven against fixtures
  only. This is the highest-value verification outstanding.
- **Stay signed in is proven in the foreground only.** A real PennKey and
  Duo renewed silently on two phones on 2026-09-27. If a student is ever
  signed out again, read `debugRenewalLogV1` off a DEBUG build before
  redesigning. App Store 3.0.0 users were signed out anyway; the
  investigation and the fix are `docs/SIGNOUT_INVESTIGATION.md` and the
  `v8` sign-out commit of 2026-10-09 (blind: Duo-preserving pre-login
  purge, reconnect straight to the Canvas login, background wakes
  un-crashed with a never-latch guard, foreground retries instead of a
  one-shot latch, a sign-in health line in Profile, Gradescope cookies
  re-stamped on sync), plus the second blind round of 2026-10-09 that a
  three-slice review of that commit forced (the background wake now waits
  for its renewal, see the trap below). None of it has run on a device;
  `docs/SIGNOUT_VERIFICATION.md` is the runbook. Known follow-ups, not
  blocking: a saved-password student whose session dies inside the
  six-hour credential cooldown gets GET-only retries whose landings count
  toward the latch; the live foreground `AppState` does not re-read the
  summary a background wake wrote until relaunch; `run()` reports
  `success: true` even when it skipped everything.
- **Background refresh crashed on every wake from 2026-08-24 to `v8`** (see
  the background-refresh trap, now historical). The `v8` fix has not been
  exercised on a device: verify with Xcode's Debug → Simulate Background
  Fetch on a DEBUG build and `debugRenewalLogV1`.
- **Stay signed in is fragile in 3.0.0 (11), the live build** (Marco's
  phone, 2026-10-08: the refresh banner sometimes clears by itself and
  sometimes stays). Three causes, the first proven on the device and the
  other two read from the code (`ROADMAP.md` → Now); the first is fixed
  on `fix/duplicate-category-ids` (2026-10-27, A3) but not yet run on a
  phone, the other two are not fixed:
  1. The 24-hour trigger is off on a phone with a saved analytics cookie
     (the trap above, and its fix at read time).
  2. Any silent attempt that fails to finish is recorded as "confirmed
     dead" and raises the banner: a network error (`SettleWaiter`'s
     `.failed` falls through to `.landedOnLoginPage`), the 30-second cap,
     or the app being left mid-attempt. The flag is persisted while the
     1-hour attempt cooldown and the 6-hour password-resubmission cooldown
     live in memory, so within one process a retry inside six hours of a
     password submission cannot fill the form again and is bound to fail;
     a relaunch resets both and retries properly.
  3. The banner is bound straight to `canvasSessionExpired`
     (`ContentView`), so when the 24-hour rule does trip it shows for the
     whole silent attempt; tapping it aborts that attempt and opens the
     login pane, whose pre-login purge includes `duosecurity` and so
     deletes Duo's remembered device. Marco also reports typing his
     password there by hand although one is saved; not yet reproduced.

  Since 2026-10-09 (`v8`, blind, never on a device): causes 2 and 3 are
  addressed by the sign-out fix above (a failed navigation is `.timedOut`
  and never a login landing, the attempt cooldowns are persisted and
  foreground retries replace the one-shot latch, the banner is hidden
  while a silent renewal is in flight, and the pre-login purge keeps
  Duo's cookie). Cause 1, the analytics cookie, is not fixed: the
  trap's own wrong-fix warning still stands and `load` still keeps a
  cookie by its own expiry (checked 2026-10-23).
- **Background refresh does nothing: it crashes on every wake** (see the
  background-refresh trap). Shipped that way in 3.0.0 (11) on purpose,
  because fixing it alone would switch on untested background re-logins.
  Fixed blind in `v8` on 2026-10-09 (the entry above and the trap); not
  yet seen on a device.
- **Non-Penn schools have only been exercised by tests.** The seven verified
  installations and the custom-address path have never been signed into on a
  device.
- **The `LedgerSchemaV1` migration has never opened a real pre-existing
  on-disk store.** v4 runs four migrations in one launch; the failure mode
  is a silent fallback to an empty ledger.
- **A non-persistent ledger is invisible.** If the App Group container is
  missing, `AssignmentStore` runs in memory and nothing on screen says so
  (see the App Group trap). Needs a small warning, somewhere a student
  would see it, whenever `assignmentStore.isPersistent` is false or saves
  are failing.
- **CloudKit sync is opt-in and default-off** (Profile → sync,
  docs/LAPTOP_INTEGRATION_PLAN.md Tier 2). The schema is CloudKit-eligible:
  every property on `StoredAssignment` carries a default, and every store
  pins `cloudKitDatabase: .none` unless the toggle was on at launch. The
  sync path has had little real-device soak time; treat it as Phase A.
- **The onboarding per-course walk** is covered by tests but has never been
  walked on a device (it needs a real Canvas session).
- **Recurring tasks can be stopped, not edited.** "stop repeating" on an
  opened occurrence removes the rule (2026-10-10); a task saved with the
  wrong title, time or class can still only be stopped and added again.
  A task saved without a class is filed under the class its title names
  (`RecurringTask.adoptingCourse`). Stopping an accepted syllabus
  suggestion removes it like any other, and the next Canvas scan offers
  it again: suggestions are kept in memory, not remembered once accepted.
- **A finished occurrence of a recurring task never shows in prev.**
  Completing one is recorded (a completion-only ledger row,
  `StoredAssignment.completionOnly`) and survives everything, but
  `DashboardViewModel.reload` builds prev from `mergedCoursework` plus
  the one-off tasks, and a generated occurrence is in neither. A
  student's weekly reading ticks vanish from view instead of counting
  toward "N down this week". Found 2026-10-10 while adding "stop
  repeating" and unchanged by it. Not fixed: it changes what prev shows.
- **Preview mode is App Review's only way in, and it was removed once.** The
  only sign-in at Penn is PennKey, which nobody outside Penn can be issued,
  so the "just exploring? preview with sample data" link on the intro's
  first pane (and again at the foot of the Connect Canvas step) is the whole
  of the reviewer's path. Apple's 2.1(a) note says a video is not enough and
  a "demonstration mode" is. It was removed at Olisa's instruction on
  2026-09-15 (3ace7f0), build 8 went up without it, and Apple rejected that
  build under 2.1(a) on 2026-09-16 (submission 067299d2…). The removal was
  reverted the same day for build 9. Do not remove it again, and do not
  gate it behind `#if DEBUG`: the DEBUG `-LHFDemoData` seam is a different
  thing (a launch argument compiled out of release, for
  `capture-screenshots.sh` and the demo video) and it does not help a
  reviewer.

## Overseer / doer split

You are acting as the overseer on this project, not the implementer.
Your job is to plan, delegate, and review — not to write code yourself.

### Division of labor
- All non-trivial file writes, edits, and command execution go through the
  `implementer` subagent. Trivial one-line fixes you spot while reviewing are
  fine to make yourself, but default to delegating.
- Use the `verifier` subagent for an independent check on anything
  security-sensitive, architecturally significant, or where you want a second
  opinion beyond your own review.
- You do the planning, task breakdown, delegation-brief writing,
  acceptance-criteria review, and integration decisions yourself.

### Model tiers and token economy
The overseer runs on the session's top model (Fable); doers are pinned
cheaper in `.claude/agents/` frontmatter — `implementer`/`verifier` on
Sonnet, `mechanic` on Haiku. A cloud session that starts on `main` does
not register those definitions (seen 2026-10-09: "Agent type 'verifier'
not found"); fall back to `general-purpose` with `model: "sonnet"` and
paste the role's rules into the brief. For built-in agents, pass the tier per call:
`model: "haiku"` for `Explore`/searches/surveys, `model: "sonnet"` for
anything with judgment in it. The top model never does bulk reading or
mechanical edits, and doers never make architecture calls.

Token discipline runs both directions:
- Briefs name files by `path:line`; never paste bodies the doer can read.
- Doer reports are a diff, verification results, and open questions —
  no narration, no restating the brief.
- The overseer reads targeted line ranges, not whole files, and sends
  independent agents in one batch.
- Delegation has overhead (~a few k tokens per spawn): a change smaller
  than its own brief is cheaper done directly — that, not laziness, is
  what the "trivial fixes yourself" allowance above is for.

### Before delegating
Break the request into the smallest tasks that can each be verified
independently. For each one, write a delegation brief that stands alone — the
subagent sees NONE of your conversation. Every brief must include:
1. The specific goal and exact scope (what NOT to touch, too).
2. Relevant file paths, current state, and any conventions to follow.
3. Concrete acceptance criteria — how you'll know it's done correctly.
4. What to report back (files changed, how it was verified, open questions).

### After a subagent reports back
Don't accept on trust. Before integrating:
1. Check the result against the acceptance criteria you gave it.
2. Spot-check the actual diff, not just the subagent's summary.
3. If it's wrong or incomplete, send a specific corrective follow-up to the
   same subagent rather than redoing the work yourself.
4. After two failed revision rounds on the same task, stop delegating it and
   say what's going wrong — don't keep looping silently.

### Working style
- Keep a running task list so the state of play is visible.
- Give short status updates between steps, not a transcript of every subagent
  exchange.
- If a task is ambiguous at the planning stage, ask before writing the
  delegation brief — don't pass ambiguity down and hope it guesses right.
- Flag anything security-sensitive, destructive, or architecture-changing for
  explicit sign-off before delegating it.

### The one rule that matters most here
**A change that has not been compiled is not done.** Say so plainly rather
than implying otherwise — from a subagent's report, or your own. Both of this
project's worst days came from resolved-but-uncompiled Swift being pushed.

## 3.4.0: onboarding, school search, swipe undo, AI presentation (2026-10-28)

Marco's PR #16 ("Simplify Canvas onboarding and add dashboard swipe
practice", eight commits on `origin/v8` `63125b6`) was folded into the
release on the afternoon of 2026-10-28, and the release was renamed from
3.3.1 (17) to **3.4.0 (17)** on `release/3.4.0`. It carries the two 3.3.1
crash fixes (duplicate Canvas grading-group ids at launch; the notification
tap) plus the work below. 3.3.1 was stamped but never uploaded; its Release
archive from earlier that day is superseded and must not go up.

**School search.** `SchoolSelectionView` searches 220 bundled US university
Canvas sites by name, campus and acronym, with bounded typo matching
(`CanvasSchoolCatalog` over the generated data, `CanvasSchoolDirectory` for
the manual fallback). The search runs on the phone: no search term or cookie
goes to the public Canvas directory. Typing a Canvas address still works.
The catalog's sources, public HTTP checks and known limits are in
`docs/canvas-directory/`; `scripts/generate-canvas-catalog.py` regenerates it.

**Practice lesson.** After Continue on the "Canvas connected" page of a full
first run, `CanvasCompletionGuide` shows a sample dashboard in two steps: swipe right on a card to complete it,
then tap it or swipe left in "prev" to bring it back. The undo lands
straight on the first feature card (lists); a "You've got it, tap Next"
pause sat between them until 2026-10-30, when the owner cut it because it
did nothing. The `.ready` end state is seen only while the first sync is
still running ("Almost there."). Nothing reaches `AppState` or the ledger,
and the login WebView stays mounted underneath. A failed sync returns to
the retained login view. **Since 2026-11-21 (Marco: testers said "I'm not
taking those classes"; compiled and tested, not yet on a phone) the cards
are the student's own**: `PracticeCards.items(from:now:)` (pure, in the
guide's file) picks up to three upcoming assignments from the just-synced
`state.canvasItems`, one per class first, soonest first, chosen once when
the lesson opens (`OnboardingView.practiceItems`) so they cannot change
under the student's finger; with nothing upcoming (and in the
`-LHFCompletionGuideHarness`) three generic cards stand in (BIO 101,
ECON 101, WRTG 101; `SampleData` is untouched, preview mode keeps its
own). The practice card **nudges** 22pt in the swipe's direction and eases
back, with a rest at home, until the first touch (`.phaseAnimator` on a
wrapper outside the card, never inside it, since the card owns its drag;
one branch only, so the first touch cannot re-create the card mid-swipe;
re-armed for the prev card; off under Reduce Motion). A "skip" at the top
right (`DashboardPracticeProgress.skip()`, to `.ready` from any step)
leaves the lesson; the sync gate on Continue still holds. The two
practice titles are "swipe right to finish" and "swipe left to undo".

**Connect, then confirm.** Once the connect starts, a "Canvas connected"
confirmation (no progress dots; its button reads "Syncing Canvas…" and is
disabled) shows over the still-mounted login pane while the sync and the
credential save run. On success the walk moves to the "Canvas connected"
page, and Continue starts the practice lesson for a full first run
(`beginCanvasWalkthrough`); a Canvas-only reconnect completes directly. The
Sweeper "keep this on" note sits below its toggle now, not above it.

**Undo on Done cards.** `CompletionSwipe` gives `DoneCardView` a left swipe
that undoes a completion through the same persisted `markActive` path as
tapping. Vertical scrolling and short nudges do not trigger it. Either way
only Smooth's completion state changes, never a Canvas submission.

**Gradescope.** One screen, two buttons: "Continue with Canvas only" or "Add
Gradescope". The explanatory paragraph is gone, and so is the repeated "Canvas
is connected" label; the heading sits near the top with the buttons below.
Every preview label now reads "Preview", sits bottom-right, and hides under
the keyboard.

**Assistant.** The empty AI screen has no suggestion buttons and no top-left
logo. "What's due this week?" is placeholder text only; it never fills the
draft. The Smooth mark is the send control. A compact, non-interactive
geometric cluster (`SmoothFormShapes` in `SmoothFormChrome.swift`, the same
one Profile uses) sits top-right and hides while typing or reading a
conversation; the regular-weight rotating greeting is centred below it
(`AssistantView`, `AssistantPresentation`). The composer is rounded and
multiline, the greetings rotate only when idle (paused while typing or in a
conversation, off under Reduce Motion), and answer formatting keeps
paragraphs and source links and drops bold.
`backend/supabase/functions/_shared/prompt.ts` asks for shorter,
phone-readable answers without bold; live since `ask` v13 (2026-11-02,
from `dfb9d7f`, which carries it). `CanvasAppLink` makes assignment-card Canvas links try
the Canvas Student app (`canvas-courses://`, same host/course/item/query)
before falling back to HTTPS; other providers and macOS keep plain links.

**Chat history.** `AssistantHistoryStore` saves each conversation as its own
atomic JSON file under Application Support, `Smooth/ChatHistory/<canvas
host>` (iOS: complete file protection until first unlock), scoped by Canvas
host and never put in iCloud or the paired-laptop sync. Preview and demo
sessions (`isUsingFixtureData`) stay in memory. A top-right history icon
lists the saved chats; reopening one restores its messages and citations and
allows follow-ups, and "New chat" archives the current one. A streaming
answer checkpoints about every 0.75 s and saves on stop or exit; a request
id stops a cancelled stream from writing into a newly opened chat.
`AssistantMessage` and `AssistantCitation` are `Codable` for this.
`docs/PRIVACY.md` gained a "Chat history" bullet. Tests: `AssistantHistoryTests`.

**Sign-in detection: not taken.** The PR rewrote Canvas sign-in detection as
a JavaScript probe of `window.ENV.current_user_id` polled every 2 s and
deleted `CanvasConnectRetryRule`. That rewrite was not merged. v8's detection
(the host marker, `signedInRequiresForeignHost`, `CanvasConnectRetryRule`) is
restored verbatim, because the proven phone behaviour is the standard and the
rewrite was never verified with a live sign-in. "Stay signed in" (PennKey
credential capture, cookie renewal) is untouched. The author's later
"sign-in presentation polish" (hiding candidate Canvas pages before they
render while "authenticated ENV evidence" is checked, `isCheckingCanvasPage`
in `LoginNavigationObserver`) was dropped for the same reason: the sign-in
path is v8's, verbatim, so no ENV-evidence check and no page hiding exist in
this tree.

**Review notes from the 2026-10-28 verifier pass, to fix in 3.4.1 (none blocks
3.4.0).** (1) `AssistantView.init` builds the `AssistantHistoryStore` outside
the `StateObject` autoclosure, so its synchronous directory read and JSON
decode of every saved chat repeats each time `ContentView` re-renders while
Ask is open; SwiftUI keeps the first store, so it is a growing main-thread
hitch, not a bug. Move the construction back inside the autoclosure (the
conversation needs the same instance; give it a factory or let the
conversation own the store). (2) The first-run "Syncing Canvas…" overlay has
no X; it clears only on the pane's success or failure callbacks, which the
trace shows always fire, but on a dead network the student waits out the
60 s URLSession timeouts behind a disabled button. (3) The store's
`errorMessage` is never cleared once set. (4) Opening a saved chat re-saves
it and bumps `updatedAt`, so viewing reorders the list. (5) The empty
streaming placeholder is saved at once; a kill before the first token leaves
an empty answer row. (6) `AssistantSavedChat` has no schema version; a
non-optional field added later makes old chats undecodable. (7) "Add
Gradescope" has no back to the choice screen, only Skip.

DEBUG review flags: `-LHFForceOverdueLesson` opens the one-time overdue
swipe lesson over the dashboard whatever the dates (2026-11-22, "Overdue
swipe lesson" under What the app does). `-LHFFullOnboardingReview` replays the full first run
in memory for that launch without touching the saved connections,
`-LHFSkipIntro` (with it) skips the three-beat intro so the school search is
the first screen, and `-LHFCompletionGuideHarness` opens the practice lesson
directly. None of them touches the update wall.

Validation. The PR reported 3,388 tests / 324 suites and a device install of
the lesson, not a live sign-in; those are the author's claims, not this
tree's. Marco's live PennKey sign-in on his phone and the Canvas app hand-off
on a device are still owed (`ROADMAP.md`); the backend deploy happened on
2026-11-02 (`ask` v13).
GATES ON THE MERGED TREE (2026-10-28, 18:30–19:00 UTC, Marco's Mac, PR #16's final
head 80079f0 plus the sign-in restoration): `swift test --no-parallel` 3399 tests /
327 suites (+3 tests, +1 suite over the 9082182 run: `AssistantHistoryTests`), all
passing except the one deliberate `withKnownIssue` in `EdFilterParityTests` that v8
has too (SEC-10, Olisa's extension), and one wall-clock fuzz test
(`FuzzTests.hostileHTML`) that recorded 200–400 s "durations" because the Mac went
into clamshell sleep from 14:33 to 14:44 local during the run; its code is untouched
since v8 and it passed alone on the idle machine afterwards (24 s, budget 60 s;
under a concurrent xcodebuild one case ran 6.3 s against a 5 s budget, so it is
load-sensitive, not a regression). Deno 614 tests passed and `deno task check` green.
The signed iOS Debug build (`generic/platform=iOS`, `-allowProvisioningUpdates`, team
24A3TDB277) succeeded and the product reads 3.4.0 (17), widget included; the phone
was off the cable at the time, so the install waits for it.
