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

Options: `--n 300`, `--seed 1`, `--tier fixture|pack|both`, `--out <dir>`,
`--only s42` (rerun one student and print its findings; use the same `--tier`
and default seed rules, the id is the seed).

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
resolved by picking N children, because the audit shape has no such notion;
conditions and subject-restricted attributes are dropped). Each finding is
tagged with its tier. Traps planted by seed: (a) a cross-listed twin was
taken, (b) a course written "CIS1210" in the history only, (c) one registered
for next term, (d) part II taken while part I is open, (e) a half-credit
course, (f) everything met.

## Rules

Eligibility is read by the simulator's own code (`catalogIndex.ts`), never by
the planner's matcher.

| rule | meaning |
|---|---|
| repeat-taken | planned a course on the record, by code or cross-listing (fail); same title only (warn) |
| duplicate | the same or a cross-listed course twice (fail); identical titles (warn). Same-title numbers 10 apart are two halves of one course and allowed |
| not-in-catalog | planned a course in none of the three semesters read; fail when an offered course also fits the rule |
| not-offered | planned in a season it was not seen in (warn) |
| wrong-slot | filed under a requirement that does not accept it |
| overfill | more filed than a requirement still needs, or filed under a met one |
| sequence | II not after I, I after II was taken, or a named prerequisite later (warn) |
| below-level | a 1000-level course after two 2000+ in the subject, unless the rule names it (warn) |
| odd-course | independent study, research or a 6000+ number the rule does not name (warn) |
| load | planned plus registered over the chosen scenario's or the student's maximum |
| avoid | planned a course the student asked to avoid |
| missed-fill | the planner said nothing fits, but a course does (warn). A lower bound: only courses the simulator has attributes for are seen |
| unstable | two runs, two schedules |
| crash, timeout | threw; over 5 s |

"Uncheckable" counts filings whose rule the reader cannot interpret; they are
never reported as findings.

## Limits

The planner stops its later passes after 450 ms of compute. The runner freezes
that clock so results do not depend on the machine; production can differ on a
slow isolate. The CIS technical-elective list's "unrestricted" courses are
accepted for technical electives.
