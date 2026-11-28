# Finals at Penn, and what Smooth knows about them (2026-11-28)

Research and plan. **Built the same day on `finals/registrar-exams`** (both steps; not deployed, never on a phone). One correction found while building: some courses hold the final through their recitations, each in its own room (ECON 0100: lectures list none, every recitation lists Fri Dec 11, 12-2 PM), so recitations are read too. Code references
are to `origin/v13` at `1c5c4f6` (the newest shipping line;
`degree-progress` contains it plus degree work). Labels: **read** = fetched
and read directly, **summary** = search summary only, **inferred**.

## 1. How finals work at Penn

**The one authoritative source is Path@Penn, per section, and it is public.**
- The Registrar's page (now under SRFS) says the in-person exam schedule and
  rooms live in each section's details in Path@Penn, not on a list or PDF.
  https://srfs.upenn.edu/registration-catalog-calendar/final-exams **read**
- Path@Penn's public course search API answers without a PennKey. Each
  section's `details` record has an **`exam_time`** field, HTML like
  "Thursday, December 10, 2026: 9:00am to 11:00am in CHEM 102" and one
  paragraph per room. **read**: `POST https://courses.upenn.edu/api/?page=fose&route=details`,
  body `{"group":"code:CIS 2400","key":"crn:61720","srcdb":"202630"}`.
  `route=search` with a keyword gives the CRNs. `srcdb` 202630 is Fall 2026.
- A sample of 26 Fall 2026 sections, read 2026-11-28:
  - Lecture sections carry the exam. Recitations and labs are empty, for
    example CIS 1600 201, PHYS 0151 151-154. **read**
  - Several lecture sections share one sitting and split across rooms, for
    example MATH 1400 002: CHEM 102 *and* MEYH B1. Which student goes to
    which room is not in the data. **read**
  - Some lectures are empty although the course has a final, for example
    ECON 0100 001-003 and ACCT 1010 001-004, while ECON 0100 601 (evening)
    has one. So an empty field means "not on the Registrar's schedule". It
    does not mean "no final". **read** (the meaning is **inferred**)
- **Timing.**
  - Instructors requested exam slots by Sep 4, 2026.
  - The schedule and rooms were published Fri Oct 2, 2026, "approximately six
    weeks into the term", from registration data at the end of add/swap.
    **read** (same SRFS page)
  - In Fall 2023 the schedule appeared Oct 6.
    https://www.thedp.com/article/2023/11/penn-fall-2023-final-exam-schedule-frustration **read**
- **Changes.** The page calls day and time "fairly stable", says room
  assignments may change, and tells students to check Path periodically.
  Nothing marks a revision. **read**
- **Slots.** 9-11, 12-2, 3-5 and 6-8. **read**
- **Fall 2026 dates.**
  - Last class Dec 7; reading days Dec 8-9 (**summary**).
  - Finals Thu Dec 10 to Thu Dec 17, weekdays only (**read**).
  - Postponed exams Jan 21-27, 2027, with a published PDF:
    https://srfs.upenn.edu/sites/default/files/publisher/Fall%202026%20Postponed%20Exam%20Schedule_112526.pdf
    (URL **read**, contents not read).

**Rules** (Almanac, "Rules Governing Final Examinations",
https://almanac.upenn.edu/articles/rules-governing-final-examinations-v71-n16,
**read**; the Pennbook copy at catalog.upenn.edu returned 403 to the
researcher, so whether this is the current text is unconfirmed):
- Finals, take-homes included, are held only in the final period: never in
  the last week of classes or on reading days.
- An exam is two hours at most unless a dean approves.
- Penn's rule is **more than two finals in one calendar day**, not "three in
  24 hours". In that case the middle exam may be postponed: by agreement
  during the period, otherwise in the postponed period. A take-home due on a
  two-exam day moves one day.
- Illness, a death in the family or a religious observance: postponed period
  only, with the dean's permission.
- An instructor needs the dean's permission to move an exam.
- School differences: only LPS is documented (finals on the class night). No
  College, SEAS, Wharton or Nursing differences were found, and no
  undergraduate/graduate difference.

**Where else it shows up.**
- Syllabi name a final before the schedule exists, often as "TBA" or as the
  whole finals period.
- Canvas announcements and Ed posts confirm the sitting, split rooms by last
  name, or announce a take-home.
- Email Smooth cannot see.
- Penn Labs: `penn-courses` `models.py` has no exam field (**read**), so
  `catalog.ts`'s source never had it.
- Accommodated exams (Weingarten) are scheduled separately (**summary**).

**Which source should win** (proposed; resolved in code, never by the model):
1. An instructor's post (announcement or Ed) newer than the Registrar read,
   that names this course's final with a different day, time or room. Moving
   an exam needs the dean, so this is rare and deliberate. Room splits ("A-L
   in DRLB A1") live only here.
2. Otherwise the Registrar's `exam_time` for the student's section, with its
   "as of" date.
3. Otherwise the syllabus, said as "the syllabus says". A syllabus date
   inside Dec 10-17 is believable; "finals week" alone is a range, not a
   sitting.
4. Otherwise "not on the Registrar's schedule yet". After Oct 2 that reads
   "no Registrar-scheduled final for your section: it may be a take-home, a
   project, or set by the instructor; check the syllabus or ask them".

## 2. Where finals are in Smooth today, end to end

Paths: K = `LowHangingFruitKit/Sources/LowHangingFruitKit`, UI =
`…/LowHangingFruitUI`, B = `backend/supabase/functions`.

**The Registrar's schedule never enters Smooth.**
- `B/_shared/catalog.ts:20-66` keeps weekly meetings only.
- `B/_shared/prompt.ts:89-92` tells the model the structure block "never
  holds exam rooms".

**Exam cards** (three roads, one card):
- "Final Exam Date: Dec 15", "Final exam schedule…" and "Final Exam Period…"
  make no card. The word after "exam" is a blocker:
  `K/Models/ExamDetection.swift:247-249`.
- "finals" or "Final Exams" without a number is dropped as a plural
  category: `K/Syllabus/SyllabusExamExtractor.swift:241`.
- "Final Exam: Dec 14-22" becomes Dec 14 all day, and the end of the range is
  lost: `SyllabusExamExtractor.swift:334-336`, `286-300`.
- "9-11am" keeps 9am only (`SyllabusExamExtractor.swift:502-530`). A timed
  final then **leaves the dashboard and ask's work list at its start time**,
  mid-exam: `UI/AppState+AnnouncementTaskRules.swift:126`,
  `UI/AppState.swift:2145-2155`.
- TBA makes no card and no placeholder (`SyllabusExamExtractor.swift:244`,
  `SyllabusExamRows.swift:227`).
- No room is ever stored: no field on `ExamCandidate` or `Assignment`
  (`K/Models/Assignment.swift:74-104`).
- The phone reads syllabus, home page and pages only (`SyllabusExamRows.swift:60`).
- The server's `examDates` is live and reaches the phone and ask (Branches,
  `sync` v32). It keeps only `{name, date-day, text}`, so time and room
  survive only inside the quote: `B/_shared/db.ts:767-774`,
  `B/_shared/profile.ts:283-318`. Its input is syllabus, pages and websites,
  never posts: `B/extract-profile/index.ts:38`.

**ask:**
- An all-day final reads as a deadline:
  - In the context document it is `due …T23:59:59`, no all-day flag:
    `K/Assistant/AssistantContextDocument.swift:322-340`.
  - On-device it reads "at 11:59 PM": `K/Assistant/ClassQuestionAnswerer.swift:173`.
- "when's my final" on-device becomes "your next exam", which may be a
  midterm or another class: `K/Assistant/QuestionIntent.swift:262-264`.
- `AskTimeFrame` files it as a `policy` question (`K/Knowledge/CourseSearch.swift:268`).
  Policy mode admits a post only if it has a policy word, so "the final is
  moved to DRLB A1" can be dropped: `K/Assistant/AskExcerptBudget.swift:37-51`.
- Retrieval itself works. `my` and `when` are stopwords, "finals" stems to
  "final", and "final" adds "exam" (`K/Knowledge/QueryExpansion.swift:41-51`).
  The other direction is missing: "exam" never adds "final".
- The prompt has nothing on the finals period, the two-a-day rule, or saying
  "not announced yet" (`B/_shared/prompt.ts:42-46`).
- `extract-facts` has no exam time or room fact. A room change yields no
  fact (`B/_shared/facts.ts:20`, `112-116`).

**Not measured:** how many pooled documents mention a final this term. There
is no Supabase management token on this Mac (`~/lhf-bench/supabase.token` is
absent), so no row was counted.

## 3. Proposal: server first, because it reaches every installed copy at once

Finals start Dec 10, twelve days out. ask runs on the server and the phone
already sends each course code and section. So a server-only change answers
finals questions for every live 3.5.0 install, with no App Store review.

**Step 1: server, ships this week** (needs Olisa's go to deploy `sync` and
`ask`).
- In `catalog.ts`, for each enrolled Penn course, read Path@Penn's public
  `search` for the semester's lecture sections, then `details` for each.
  Keep `exam_time` per section as `{ day, start, end, rooms[], text }`,
  stored in `catalog_courses.components` jsonb next to the meetings (no
  migration; the same key-presence refetch rule as `room`).
- Refresh the exam fields when they are older than 12 hours, during
  Oct 1-Dec 17 and Mar 1-May 17. A failure keeps the last value and never
  fails the manifest (the jsonb trap).
- In `ask`'s COURSE STRUCTURE, give each course one line:
  "Final exam (Path@Penn, read Nov 28): Thu Dec 10, 9:00-11:00am, CHEM 102
  or CHEM 109 (the student's section)". It may say "not on the Registrar's
  schedule for section 002 as of Nov 28". With no known section it lists the
  distinct sittings across lecture sections.
- Prompt: the finals period and postponed period dates (the server already
  computes the semester, `academicSemester`); the more-than-two-a-day rule
  and how to ask for a postponement; the precedence above (a newer
  instructor post beats the Registrar line, and the answer names both); and
  "never say there is no final, say it is not on the Registrar's schedule".
- Delete the "never holds exam rooms" sentence.
- What leaves the phone does not change: Smooth reads a public, course-level
  schedule. `docs/PRIVACY.md` gains one sentence saying exam times come from
  Path@Penn's public search.
- Risk: whether Supabase's Edge runtime can reach `courses.upenn.edu`
  (Cloudflare fronts it). The Mac and a GitHub runner can; the Edge runtime
  is untested. If it is blocked, the fallback is a scheduled GitHub Actions
  job that writes the exam table, like `penn-data`.
- Tests: Deno, against the sampled fixtures.

**Step 2: phone, 3.5.1** (needs a Mac build by Marco and an App Store
release; may land during finals).
- A Registrar final becomes an exam card with its room and end time, under
  the order above.
- A timed exam leaves the dashboard at its *end*, not its start.
- "Final Exam Date:" and "Final Exam:" lines make a card.
- An all-day exam is never shown or sent as 11:59 pm.
- On-device, "when's my final" means the final, not the next exam.
- Exam questions admit posts that mention the final.
- "exam" also pulls "final" in query expansion.
- Each item is a pure Kit change with swift-testing tests, compiled on the
  `tests` workflow.

**What step 1 leaves out:**
- No card on the dashboard.
- No reminder.
- No room split by last name.
- Accommodated (Weingarten) exams.
- A take-home's due time.
- Courses outside Penn.

## 4. Test script for the phone, after step 1 is live

Ask the tree these and check against Path@Penn's section details for each
class:
1. "When is my CIS 2620 final?" should give the day, 2-hour window and room,
   saying it comes from Path@Penn with the date read. CIS 2620 001: Tue
   Dec 15, 9-11am, DRLB A1.
2. "Where is my MATH 1400 final?" should give the room or rooms, saying to
   check with the professor when there are two.
3. "Do I have more than two finals in one day?" should list the finals by
   day, say yes or no correctly, and explain the postponement rule.
4. "When is my ACCT 1010 final?" should say it is not on the Registrar's
   schedule for your section and point to the syllabus or the professor. It
   must not say "no final", and it must not give a weekly class room.
5. "When is finals week?" should answer Dec 10-17, with reading days Dec 8-9.
6. "What if I'm sick for my final?" should describe the postponed period,
   Jan 21-27, with the dean's permission.
