# Degree planner simulator

Runs the planner (`runEngine`) over invented students and checks every plan
against what the generator knows is true. No real student data is involved.
It measures; it always exits 0 after a full run.

## Run it

From `backend/`, with Node 22.7 or newer (`--experimental-transform-types`,
because `planner.ts` uses a TypeScript parameter property that plain type
stripping refuses):

    node --experimental-transform-types --no-warnings sim/degree/run.ts --record   # needs the network, once
    node --experimental-transform-types --no-warnings sim/degree/run.ts --replay   # offline, the default

Or with Deno: `deno run --allow-net --allow-read --allow-write --allow-env sim/degree/run.ts`
(not tried yet).

Two other runs, both over the larger `snapshot/penn-all.json.gz` (add
`--record` to refresh it):

    node --experimental-transform-types --no-warnings sim/degree/run.ts --replay --every-program   # every program pack, 3 students each
    node --experimental-transform-types --no-warnings sim/degree/run.ts --replay --answer-key      # against Penn's plans of study
    node --experimental-transform-types --no-warnings sim/degree/review.ts                         # 24 readable plans in out/review2/
    node --experimental-transform-types --no-warnings sim/degree/review.ts <name>                  # or in out/<name>/

`--every-program` takes `--per-program K` (students at 4%, 50% and 90%) and
adds a per-program table to the scorecard. `--answer-key` plans a brand-new
student of each program whose published grid names at least 8 courses, once as
production runs today and once with the plan files served where the engine
looks for them. The plan files are in `snapshot/plans.json.gz`, built by
`scripts/penn-catalog/build-plans.ts --out <dir>` (run from the repository
root) and then `bundlePlans("<dir>/plans", "sim/degree/snapshot/plans.json.gz")`
from `answerKey.ts`. Nothing is published.

Options: `--n 300`, `--seed 1`, `--tier fixture|pack|both`, `--out <dir>`,
`--only s42` (rerun one student and print its findings; use the same `--tier`
and default seed rules, the id is the seed).

Every student is also planned with the tidying passes switched off
(`tidyControl`), for the tidy-later rule. The scorecard counts the tidying
steps the planner's own safety check threw away. Some students (seeds ending
3 or 7) pin a course or limit one term. `test/degree_postpass.test.ts` fuzzes
the same safety on 1500 invented requests.

`--baseline <dir>` also runs every student through another copy of the planner
(the path of its `degreePlanner` directory, for example one extracted with
`git archive HEAD backend/supabase/functions/_shared`) and adds a finish-term
comparison to the scorecard: earlier, same, later because owed course units are
now counted, later otherwise, lost, and the same for the last term that holds a
course.

Output in `out/` (gitignored): `scorecard.md`, `scorecard.json`, and
`failures/<id>.json` with the student, the plan and the findings.
`snapshot/penn.json.gz` holds Penn's recorded answers, with course
descriptions and section lists dropped. Delete it to record afresh. A changed
generator can ask for new URLs, so record again after changing one; a replay
that lists misses is not comparable.

`--only` in replay reproduces a student's plan and findings (the count of
alternatives quoted in a `not-in-catalog` line can differ a little). A record run is followed by replay
passes until nothing is missing, and the scorecard comes from replay.

## Students

`fixture` students (about 60%) start from the synthetic audits in
`test/fixtures`. `pack` students are built from Penn's published program
templates; that conversion is lower fidelity (a "choose N of" group is
recorded as taken in only the N children the generator follows;
conditions and subject-restricted attributes are dropped). A "choose N of"
group keeps every alternative in the audit and carries Penn's count in
`needCourses`, as the phone sends it. Each finding is tagged with its tier. Traps planted by seed: (a) a cross-listed twin was
taken, (b) a course written "CIS1210" in the history only, (c) one registered
for next term, (d) part II taken while part I is open, (e) a half-credit
course, (f) everything met.

## Rules

Eligibility is read by the simulator's own code (`catalogIndex.ts`), never by
the planner's matcher.

| rule | meaning |
|---|---|
| equivalent | two versions of one course: undergraduate and graduate number, or with and without its lab (fail) |
| language-order, language-jump | two levels of a language (a multiple of 100 apart: 0100, 0200; not 0100 and 0160, which are separate tracks) out of order; a 200-level or higher language course with nothing before it (warn) |
| halves-order | the second half of a numbered pair, senior design II or a named sequence (physics across its with- and without-lab numbers, intro to proofs before algebra and analysis, and so on) not after the first; a lab before its lecture (warn) |
| level-order | a higher level of a subject scheduled before a lower one (warn; many are harmless) |
| unfit-pick | a pick the rule does not name: Nursing course outside Nursing, a lab on its own, a graduate thesis (warn) |
| bare-title | a course with no title to show (warn) |
| short-reads-complete | course units still owed but a degree reads as fully covered (fail) |
| finish-early | a finish term with no room for the units still owed (fail) |
| senior-early | senior project, design or thesis earlier than the fall before the last spring of the chosen scenario's finish (that fall and spring, with one more fall after them, is allowed) (warn) |
| record-has-option | a course planned for a requirement that lists one already on the record and applied nowhere (fail) |
| foundation-late | the major's own introductory course (or a second-year one left to the last two terms) sits two or more fall/spring terms after a breadth-only course it could have traded places with (warn) |
| part-without-first | a second half with its first neither on the record nor planned, though a requirement lists the first, or the first is the same title ten numbers below (warn) |
| lopsided | more than four courses of one subject in a term, or 2 cu or less before a full term while units are owed (warn) |
| vague-wording | a sentence the student cannot act on: time-outs, "could not be placed" with no cause (warn) |
| silent-gap | the graduation check (below) found something unmet that the planner did not report, and the plan still names a finish term |
| double-count | one course counted twice where the sharing rules do not allow it |
| repeat-taken | planned a course on the record, by code or cross-listing (fail); same title only (warn) |
| duplicate | the same or a cross-listed course twice (fail); identical titles (warn). Same-title numbers 10 apart, or ending A and B, are two halves of one course and allowed |
| not-in-catalog | planned a course in none of the three semesters read; fail when an offered course also fits the rule |
| not-offered | planned in a season it was not seen in (warn) |
| wrong-slot | filed under a requirement that does not accept it |
| overfill | more filed than a requirement still needs, or filed under a met one |
| sequence | II not after I, I after II was taken, or a named prerequisite later (warn) |
| below-level | a 1000-level course after two 2000+ in the subject, unless the rule names it (warn) |
| odd-course | independent study, research or a 6000+ number the rule does not name (warn) |
| load | planned plus registered over the chosen scenario's, the student's or the term's maximum; 2 cu in a summer, 4 only in the fuller scenarios |
| pair-split | the halves of two-semester senior work not a fall and the spring after |
| writing-late | the first-year writing seminar after the first two fall or spring terms with room for it (warn) |
| tidy-later | the plan finishes later than the same student's plan with tidying switched off |
| avoid | planned a course the student asked to avoid |
| missed-fill | the planner said nothing fits, but a course does (warn). A lower bound: only courses the simulator has attributes for are seen |
| unstable | two runs, two schedules |
| crash, timeout | threw; over 5 s |

"Uncheckable" counts filings whose rule the reader cannot interpret; they are
never reported as findings.

## Graduation check

`graduation.ts` takes the audit plus everything the plan schedules and decides,
with its own reading of the rules, whether every requirement and the degree's
course-unit total are met: `graduates`, `honest-gap` (unmet and the planner
said so), `silent-gap` (unmet, not said, finish term given) or `uncheckable`.
The total comes from the program template's DEGREE block, or 46 for a dual
degree with Engineering; a minor on its own has no total.

## Limits

The planner stops its later passes after 450 ms of compute. The runner freezes
that clock so results do not depend on the machine; production can differ on a
slow isolate. The CIS technical-elective list's "unrestricted" courses are
accepted for technical electives.
