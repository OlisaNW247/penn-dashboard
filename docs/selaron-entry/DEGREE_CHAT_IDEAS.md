# Degree mode, talked through: ideas (2026-11-28)

Ideas and mockups only, at Olisa's word ("only come up with ideas and mock
ups for now"). Nothing here is built; the phone still runs the pure-yellow
build of `04e6078`. Mockups: `docs/selaron-entry/degree-chat-mockups.html`
(published privately as https://claude.ai/artifact/NFSr3czWgJJsd2YtyNTXG7).
All data in them is invented.

His asks, verbatim: "remove the display of when someone would finish. this is
a unique problem I have as a dual degree student and most college students
just expect to finish in spring 2028. maybe just display it in a different
way. Have the staircase animation be slower and have spring 2028 or whenever
the students wants to finish at the top of the staircase. also explore making
the actual page simpler ... the primary method of organizing things should be
talking with the AI so brainstorm ways to encourage the user to interact with
the AI as ways of planning the degree, analyzing what ifs and pondering
switches".

## 1. The foot: the goal, not a forecast

Replace "would finish spring 2029" with position and goal: steps lit (solid
lemon) for semesters behind and now, outlined for those ahead, a dot on the
current step, and "step 5 of 8 · ⚑ spring 2028". Under "go enjoy life": the
stairs and "⚑ spring 2028 ↑". The goal is the student's: the eighth fall or
spring semester from their first (`DegreeAdvisor.finishSemesters = 8`, the
rule the advisor brief's FINISH line already uses) until they tell the AI
another (the planner already returns a `targetTerm` for a named goal). A plan
that cannot reach the goal is said inside the conversation, never on the
dashboard. Considered and set aside: "class of 2028" (can differ from the goal
for dual-degree and transfer students), "degree ↑" alone, a percent.

Known issue: outlined lemon on white paper is faint (lemon on white is
1.5:1); before building, the outline needs a darker yellow in light mode.

## 2. A slower climb with the goal at the top

First entry each term 2.4 s: the steps rise over 1.5 s (about 190 ms apart for
eight), behind-and-now solid, ahead outlined; "⚑ spring 2028" lands above the
top step at 1.4 to 1.8 s with "you are here" on the current step; hold to
2.0 s; fade to 2.4 s. After that, 1.2 s with the same shape. A tap ends it, a
3 s watchdog backs it, Reduce Motion keeps the 180 ms cross-fade. Today's
build: 1.4 / 0.7 s.

## 3. A simpler page, led by talking

The earlier research ruled a chat-first front door out (blank prompts make
people do the asking; a tutor chat went largely unused). Every idea here keeps
three guards against that: the AI speaks first, every answer ends in tappable
replies, and a small staircase header answers "where am I" without typing.

Ideas: the AI opens with a briefing; replies built from the student's state
("fill spring 2027", "what if i switch to finance?", "can i finish early?");
tapping anything on the page asks the AI about it, with manual edits behind
"edit by hand"; what-ifs answered as two staircases side by side; an "i'm
thinking about…" pondering mode that asks what pulls the student toward a
switch; plans as cards to accept ("use this" / "not now") instead of landing at
once; the goal set by talking; advisor questions raised as the AI's turn; the
conversation kept for the term ("last time you were weighing finance"); a
registration-time line on the foot ("plan spring 2027 ↑"); hold to talk with
ask's on-device dictation; and, off the first screen, the per-degree bars, the
"≈ with plan" figures, the callout and the advisor row (Penn's percent and the
requirement cards one tap behind the stairs, "what's left?").

Three ways to put it together:

- **A, the conversation is the page.** Staircase header, the talk, a docked
  composer; the road shown as cards when it matters and as "see the whole
  plan".
- **B, the road with one question on top.** Today's road as a plain list, the
  headline replaced by the AI's briefing with replies, a docked composer
  instead of the sparkle button; tapping a semester talks about it.
- **C, two staircases.** Built for pondering switches: your stairs and the
  other program's side by side, the talk below.

**Recommended: A, with C's two staircases as its what-if card**, the foot as
in 1 and the slower climb as in 2. It reverses the earlier report's choice of
the road as the front door, at his direction; the road survives as "see the
whole plan".

## Open questions

1. The goal: the eighth semester by default, then whatever the student tells
   the AI, or should the app ask once?
2. When a plan cannot reach the goal, does the AI open with it or wait?
3. AI plans: land at once with undo (today) or a card to accept first?
4. Keep the conversation for the term, or start fresh each visit?
5. Is 2.4 s right for the first climb of a term?
6. A, B or C?
