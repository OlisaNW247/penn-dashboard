# Build spec: degree mode as a conversation (2026-11-28)

Olisa, 2026-11-28: "I like all your suggestions about conversation page
actually. redesign entire page based of what I said earlier as well as all
your conversation based suggestions." Earlier the same day: "the primary
method of organizing things should be talking with the AI ... planning the
degree, analyzing what ifs and pondering switches", and the ball on the
stairs for where you are. The ideas are in `DEGREE_CHAT_IDEAS.md` (direction
A, with C's two staircases as the what-if card); the mockups in
`degree-chat-mockups.html`.

Branch `design/selaron-entry`. Builds on the ball-on-the-stairs revision
(`StairPosition`, the foot, the climb). Nothing here touches sign-in, sync,
the backend, `degree-advisor`'s server side, the planner, or Penn reads
beyond what the chat already does.

## One deliberate exception to "all suggestions"

"Plans as cards you accept" is built as cards, **not** as accept-first. The
chat's own design record (`DegreeAdvisorView`'s doc comment) holds Olisa's
earlier rule: a confirmation on every edit "undoes the ask that it add
courses for you". So AI edits still land at once; each lands as a card with
**keep** (folds the card) and **undo** (today's undo). Say so in the closing
note to him; it is his to reverse.

## The page, top to bottom

`DegreeProgressView` becomes the conversation. The road, the bars, the "≈
with plan" figures, the callout, the advisor row, the headline and the
sparkle button leave the first screen (they move to "the whole plan", below).

1. **Top bar**: back (system), and a `⋯` menu: "the whole plan", "what's
   left", "try another major" (today's what-if sheet), "official audit ↗",
   "stairs after jorge selarón" (the credit sheet). Pull to refresh stays
   (it re-reads the audit, as today).
2. **Stair header** (`DegreeStairHeader`): the stairs with the ball (the
   foot's drawing, larger: about 120×48 pt), and beside it
   `step 5 of 8 · goal` (mono, muted), the goal term large (`lhfSerif(30)`),
   and the degree name(s) under it (`computer science, bse` or `2 degrees`).
   - tap a **step** → asks about that semester (sends "what's in spring
     2027?" for a planned/future step, "how did fall 2025 count?" for a past
     one; wording in the Kit, `DegreeConversation.stepQuestion`);
   - tap the **goal** → a local message from smooth, "when do you want to
     finish?", with chips for the four fall/spring terms from one before the
     current goal to two after; a tap sets the goal (below) and smooth answers
     locally "goal set: fall 2028." (no network);
   - tap the **degree name** → "what's left" (Penn's requirement cards).
   Reduce Motion: the header never animates.
3. **The conversation** (scrolls): the briefing first, then the kept
   conversation, then new turns. Messages render as today's chat rows
   (user bubble ink, smooth bubble grape-tint), with today's plan card,
   email disclosure, retry and failure lines, restyled to the page.
4. **Replies under the latest smooth message**: two to five chips. Tapping a
   chip that is a full question sends it; a chip ending in "…" prefills the
   composer and focuses it.
5. **Composer**, docked at the bottom over the safe area: a field "ask about
   your degree…", a mic (iOS, on-device dictation, the ask screen's
   `VoiceDictationController` and rules: words stream into the field, nothing
   sends by itself, hidden where on-device recognition is unavailable), and a
   send button (grape). While a reply is coming: the stage line ("planning…")
   in place of the chips and the send disabled.

The stair moment still plays over the whole page on entry from the foot.

## The briefing (pure, Kit: `DegreeConversation.briefing`)

Written on the phone from what the screen already knows; no model call on
open. Inputs: `StairPosition?`, the road (`DegreeRoad`), open advisor
questions, whether the plan's last term is after the goal, the last user
question kept from earlier this term (if any), the registration window (if
any).

- line 1: "you're on step 5 of 8, goal spring 2028." (no position:
  "let's look at your degree.")
- then at most two of, in this order:
  - plan past goal: "your plan ends fall 2028, after your goal."
  - registration window: "registration for spring 2027 is coming up."
  - road next step room: "spring 2027 has room for 1 more."
  - road next step plan-the-rest: "nothing's planned after spring 2027."
  - advisor: "2 questions for your advisor are open."
- kept conversation: first, a line "last time: “what if i switch to finance?”"
  with a chip "pick it up" that resends that question.

Replies (`DegreeConversation.replies`), at most five, in order:
- the state's own: "plan spring 2027" (registration window or room), "plan
  the rest" (nothing planned), "fit my plan to my goal" (plan past goal),
  "my advisor questions" (opens today's advisor questions sheet, which keeps
  yes / no and "copy for my advisor");
- then always: "what if i switch to…", "i'm thinking about…", "can i finish
  early?", "add a minor…".

## What-ifs as two staircases

When a reply was answered with a what-if audit (the chat's existing round
trip that reads Penn's what-if and sets `activeAudits`), the reply carries a
**two-staircase card**: left "yours · <declared degree>", right "what if ·
<program>", each with the stairs (same position and goal; the history is the
same) and under it the number of open requirements (rules not met, Penn's own
state, from the audit's blocks; the Kit already counts rules for the old
bars, reuse it). Chips under the card: "what carries over?", "keep
exploring…", "back to my degree" (clears `activeAudits`, local).
"i'm thinking about…" prefills "i'm thinking about switching to " so the AI
gets a pondering question; nothing else is special about it.

## The goal

Stored as `degreeGoalTermV1` (`UserDefaults.lhf`), the student's word. Set by
the goal chips, and by the planner when its response carries a `targetTerm`
(the student named one in words). `StairPosition.make` takes, in order: the
stored goal, the plan summary's `targetTerm`, the eighth semester. Clearing:
with the rest of the degree data on Canvas disconnect.

## Memory for the term

The conversation is kept on the phone for the current term
(`StairMomentPlan.termKey`), in `degree-conversation.json` beside the plan
(Application Support, `.atomic`, complete-until-first-unlock on iOS): role,
text, the changes summary and the plan lines, never the audits. A new term
starts it fresh. Deleted on Canvas disconnect with the degree data. Nothing
new leaves the phone: the chat already sends the conversation's last turns
with each question. **`docs/PRIVACY.md` → Degree progress → Plan with AI
gains one sentence in the same commit** ("the conversation is kept on this
phone until the term ends or you disconnect canvas").

## The registration nudge (pure: `DegreeConversation.registrationTerm(now:)`)

Penn's advance registration runs in late October to mid November (for
spring) and late March to mid April (for fall). The rule: Oct 20 to Nov 20 →
the coming spring; Mar 20 to Apr 20 → the coming fall; otherwise nil. Dates
are an approximation and the doc comment says so. While in a window:
- the dashboard foot's line reads "plan spring 2027 ↑" (card) instead of the
  step line; the quiet foot under "go enjoy life" is unchanged;
- the briefing adds its line and the first reply is "plan spring 2027".
No notification, ever.

## The whole plan, and what's left

- "the whole plan" pushes today's road (`DegreeRoadView` with its headline,
  bars, semesters, sheets) as its own page, unchanged, so nothing the road
  does is lost. Its own sparkle button is removed there too (the conversation
  is one back away).
- "what's left" pushes the requirement cards (today's `DegreeRequirementsPage`
  for one degree; for two, a short list of the degrees, each opening its
  page).

## Kept as they are

The advisor questions sheet, the what-if sheet, the semester sheet (reached
from the whole plan), undo, retry, the planner run state, the credit sheet,
the moment overlay, the first-frame paper cover.

## Tests (swift-testing)

Kit `DegreeConversationTests`: briefing line 1 with and without a position;
the order and the two-line cap of the extra lines; each condition; the kept
conversation line; replies order, the five cap, prefill vs send kinds;
`stepQuestion` for past/now/future; registration windows at every boundary
(Oct 19/20, Nov 20/21, Mar 19/20, Apr 20/21, the year rolling for the
spring); the goal precedence in `StairPosition.make`; the goal chips' four
terms; the two-staircase open-requirement counts on fixture audits.

UI wiring scans: `DegreeProgressView` no longer contains the bars, the
callout or the sparkle button; it contains the composer and the stair
header; the whole-plan page contains `DegreeRoadView`; the conversation file
is deleted on disconnect (scan the disconnect path); `docs/PRIVACY.md`
contains the new sentence; no "would finish" on the page's first screen.

A conversation-store test: round trip, a new term starts empty, a corrupt
file reads empty.

## Not built

Accept-first plan cards (see the exception above); an AI-written briefing
(the briefing is local and free on purpose); push notifications.

## As built (2026-11-28)

Built in full as specced; compiled and tested on the Mac (4888 tests / 508
suites green, unsigned iOS build succeeded), never on a phone.

Where things are: the rules are Kit (`DegreeConversation.swift`: briefing,
replies, step questions, goal chips, registration, the what-if counts;
`DegreeGoalStore`; `DegreeConversationStore` for the file; `StairPosition.make`
gained `storedGoalTermCode`). The page is `DegreeProgressView` (top bar, menu,
sheets, the moment) around `DegreeConversationView` (stair header, messages,
chips, composer). The whole plan and what's left are `DegreeWholePlanPage` and
`DegreeWhatsLeftPage` in `DegreeProgressView.swift`. State helpers are in
`AppState+DegreeConversation.swift`.

Deviations and choices:

- **The old chat sheet is retired.** `DegreeAdvisorView` is no longer a view:
  it is a namespace for the pure text the page and the planner still use
  (`planLines`, `scenarioText`, `creditsText`, `starters`, `copyToPasteboard`).
  `starters` has no caller on the page (the chips replaced the starter
  questions) and stays only for its test.
- **The status line stays** in the top bar beside the menu ("read today",
  "couldn't read path@penn · retry"): the retry has nowhere else to live. The
  big "degree" title is gone.
- **The first-screen disclosure stays**: "sends your audit and plan to smooth's
  server to answer. nothing is stored." sits under the briefing until the first
  question, as the sheet's empty state did, since a chip or a step also sends.
- **No backend, no composer**: the composer and the sending chips wait for
  `degreeAdvisorAvailable`, as the sparkle button did. The goal chooser works
  without it.
- **The Reduce Motion still band** that sat above the old road is gone; the
  stair header is the page's stair and never animates.
- **Restored cards are plain.** A kept conversation stores the card's rows as
  text (changes summary, plan rows), so after a relaunch a card shows its rows
  without "keep" or "undo" (the edits themselves are not kept). Kept lines
  restored this way are sent as turns with the next question, like any earlier
  turns.
- **"last time"** appears only when the page opens with nothing yet in memory
  and the store holds this term's lines; coming back to the page in the same
  run continues the conversation with no such line.
- **The goal** is also set when the planner's reply names a target term
  (`finishDegreeAdvisor`, the student's own word wins until they name another);
  the dashboard's foot redraws through `AppState.degreeGoalTerm`.
- **Registration nudge** uses the card on the foot only; its accessibility
  label is unchanged.
- Programs are loaded when the page opens (the sheet did it when the chat
  opened), under the same automatic-attempt rule as the other opening reads.

Only a phone can say: how the header's step targets feel under a thumb (about
10 pt wide each at 12 steps), whether the sheet-less composer rides the
keyboard cleanly, the dictation mic in the docked field, the two-staircase card
at small widths, the stair moment landing on this page instead of the road, and
whether grape-tint bubbles with ink user bubbles read well in dark mode.
