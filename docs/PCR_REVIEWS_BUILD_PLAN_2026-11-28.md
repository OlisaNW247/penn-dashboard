# Penn Course Review in degree mode: build plan (2026-11-28)

Olisa, 2026-11-28: "I want the use of the students penn key to sign in and
retrieve this data. I also want this data saved in our database." His answers
the same day:
- **Course-level data only.** No score tied to a named instructor, no comments.
- **Sign in only when it costs nothing.** An automatic attempt only while Duo
  remembers the phone; a student's own tap in degree mode may sign in (and so
  may send a push).
- **Pooled, shown only to Penn students.** Data is pooled server-side for every
  install, and shown only in installs signed in to Penn Canvas, never in preview
  or demo mode.

The background is `reports/Penn Course Review data for Smooth.md`, and the
sign-in and API shapes are in `docs/research/pcr-signin-spec.md` (from source;
live checks listed there). Accepted risk, recorded at his word: Penn Labs gates
this data behind a login, and storing it and showing it to other students is
redistribution they have not approved.

## Shape

1. **Phone, `PCRPortal`.** A hidden `WKWebView` on the Canvas login data store,
   so Penn's SSO session and Duo trust carry over. It runs Penn Labs' own login:
   `penncoursereview.com/accounts/login/?next=/`, then platform.pennlabs.org, then
   the PennKey IdP and Duo, then back. All hops are top level, so there is no
   popup. The saved PennKey is typed only under `PathPortal.mayFillCredential`
   with the same shared budget as Path@Penn and the Canvas renewer. Signed in
   means `GET /accounts/me/` answers 200; read the status only, because the body
   holds the PennKey and name.

   An allowlisted page script then fetches `/api/review/course/{CODE}` (and
   `/api/review/course_plots/{CODE}` when `registration_metrics` is true)
   same-origin. It copies only allowlisted keys across: never `instructors`, and
   never anything from `/accounts/me/`.
2. **Backend, `course-reviews`.** A new Edge Function and a table,
   `course_reviews`, keyed by Penn Labs' canonical code. The table holds no user
   id. A per-user daily upload counter lives in its own table. `get` returns the
   stored rows for the codes asked, plus the codes it wants fetched (missing, or
   older than 45 days, at most 15). `put` validates and upserts.
3. **Phone, `AppState+CourseReviews`.** Asks `get`, keeps the rows in
   `course-reviews.json`, and runs the portal for `wanted` when the gate and the
   fill rule allow, then `put`s. A 404 from Penn Course Review is uploaded as
   `missing` so nobody asks for that code again for 45 days.
4. **Display.**
   - **The road:** each future or current semester stop gets an "≈ work N" line,
     the sum of `workRequired` for its rated courses (an app estimate, so it
     carries "≈", with "n of m rated" when some are unrated).
   - **The semester sheet and the add sheet:** a muted "pcr · work 2.7 ·
     difficulty 3.1" line per course. These are Penn Course Review's own numbers,
     so they carry no "≈" and are shown to one decimal.
   - **Never:** inside "+N%", as a sort, or with a colour or word that judges
     them. The words "average", "recommended", "graduate", "on track" and
     "eligible" stay out.
5. **Docs.** `docs/PRIVACY.md` and `docs/site/privacy.html`, `backend/PROTOCOL.md`,
   `CLAUDE.md` and `ROADMAP.md`.

## Not in this build

Instructor-level numbers, comments, use in the planner's tie-breaks or in ask,
the "closed" seat tag. The planner can read `course_reviews` server-side later.
