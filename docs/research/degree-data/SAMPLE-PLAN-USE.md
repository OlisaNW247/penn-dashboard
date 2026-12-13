# Plans of study in the planner, and pins (2026-12-13)

Server only. No Swift, no request-shape change. Nothing deployed; nothing published to `penn-data`.

## What was built

1. `scripts/penn-catalog/build-plans.ts` walks the catalog's program index, reads each degree page's `table.sc_plangrid` and writes `plans/<PROGRAM-CODE>.json` into an `--out` directory outside the repo. The parser is `backend/supabase/functions/_shared/degreePlanner/planGrid.ts` (pure, tested on invented HTML). The real markup differs from what SAMPLE-PLANS.md describes: rows sit directly under the table (no `tbody`), the subtotal row is `tr.plangridsum`, the grand total `tr.plangridtotal`, and "A or B" alternatives are several anchors in one `td.codecol` (a `div.blockindent` after a `br`).
2. Catalog page to program code is by title only (`mapTitleToCodes`): same credential and same word set, or, for a page with no parenthetical, every program of the same base name and credential (the concentrations of one major share one grid). Anything else is left out and listed in `report.json`.
3. `loadSamplePlans` (packData.ts) fetches `plans/<CODE>.json` under the pinned ref, only for degrees whose program matched EXACTLY (a school-and-degree fallback would name another major's grid). Never throws, silent on 404, bounded by the engine deadline and a 2 s ceiling, cached like packs. A file that fails `validSamplePlan` is absent.
4. The planner (`planner.ts`, `samplePlan.ts`) uses a grid as ordering preference only. Courses the grid names are scheduled in grid order (courses it does not name wait), may be steered to the grid's season, may not be placed before the grid's position shifted to where the student is, and, with one degree and no stated load, are held to the grid's unit count per term. These are extra schedule variants. A variant is eligible only if it places everything the plain schedule does and finishes no later; among eligible ones the schedule with the fewest pairs in reverse grid order wins, then the fewest courses off the grid's season (ties go to the grid), so a grid can never cost a semester and every hard rule (prerequisites, caps, registered terms, senior pair, summers) is untouched. No grid, or a grid naming nothing relevant: the output is identical to before (tested by JSON equality).
5. Pins and term limits (below).

## Feedback handling, as found

- An instruction about specific courses or terms ("move CIS 3200 to fall 2027") is classified `edit` by the first model call and takes the OLD path: the model returns `actions` and the phone applies them to the live plan. The engine is not involved, and the model, not code, decides whether the move is legal.
- A re-plan ("plan again, but ...") is intent `plan`. The engine starts from the audits every time and its only handles on the student's words were `targetTerm`, `maxLoad`, `allowSummer`, `waive`, `avoid`, `prefer`. `prefer` is a tie-break only. Nothing could say "this course in this term" or "this term light". The phone sends no current plan and no earlier instructions in `structured`, so a follow-up that changes one thing re-plans from nothing and any earlier instruction survives only if the model repeats it.
- Added (all additive): intent fields `pins: [{code, term}]` and `termLoads: [{term, maxCu}]` (strict schema, lenient parse, absent from `params` when empty). The instructions tell the model to carry earlier pins, limits, `avoid` and `prefer` forward from the conversation, because the history reaches the model and the engine remembers nothing. In the engine a pin reserves the course's credits in its term before anything else is placed, is checked against offering, prerequisites and room, and a course that cannot go there is placed normally and the plan says why ("could not put CIS 3200 in fall 2027 (it is not offered then); it is in spring 2028"). A pinned course no open requirement needs is not added (the plan says so). A term limit is a hard cap on that term (registered credits count against it). Pins on the senior project pair are refused with a note: the pair's fall-then-spring rule is the rule.

## What would still need the phone

True persistence of pins across turns needs the phone to send, with each `structured` request, the pins and term limits it has accumulated (or the current plan table) instead of relying on the model to repeat them from the chat history. That changes the request shape, so it was not done. Until then the model is the memory, which is reliable inside one conversation and gone when the chat closes. The `edit` path (a few explicit moves on an existing plan) is unchanged and still depends on the model and the phone's own checks.

## To publish (a person's steps)

1. `git show origin/penn-data:programs.json > <dir>/programs.json`; run `deno run --allow-net --allow-read --allow-write=<out> scripts/penn-catalog/build-plans.ts --out <out> --programs <dir>/programs.json`.
2. Look at `<out>/report.json` (unmapped pages, grids without codes) and a few files.
3. Put `<out>/plans/*.json` on the `penn-data` branch under `plans/` (a new commit; the branch keeps history), then set `PENN_DATA_REF` in `packData.ts` to that commit and deploy `degree-advisor` at the owner's go. Until the ref moves, no plan file is read and nothing changes.
