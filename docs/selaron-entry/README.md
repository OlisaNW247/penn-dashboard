# Opening degree mode by the stairs

Design record for the way into degree mode, in homage to Jorge Selarón's
Escadaria Selarón in Lapa, Rio de Janeiro. Branch `design/selaron-entry`,
cut from `degree-progress` on 2026-11-28. **Nothing here is built and no
Swift was changed.** This is a proposal waiting on Olisa's pick; the build
spec is written after the pick.

- Mockups, playable, light and dark, Reduce Motion: `docs/selaron-entry/mockups.html`
  (published privately as https://claude.ai/artifact/PkieHZFUUNGSgaetLnWfys).
- Research: `reports/Selarón stairs degree mode entry.md`, notes in
  `research_notes/Selarón stairs degree mode entry/`.
- All course codes, semesters and percents in the mockups are invented.

## Where it starts from (checked against the code, 2026-11-28)

- Degree mode is Penn only (`state.degreeFeatureAvailable`) and behind
  `FeatureFlags.degreeProgress`, on in this branch.
- The only way in is the first row of Profile → classes
  (`ProfileClassesSection.degreeRow`, a `NavigationLink(value: .degree)`).
  `-LHFShowDegree` opens it in DEBUG.
- The destination is `DegreeProgressView` hosting `DegreeRoadView`: a
  headline, a bar per degree, the semesters as a vertical road from the
  folded past at the top to the finish flag at the bottom.
- The dashboard (`ContentView.body`): a `ZStack(alignment: .bottomTrailing)`
  with ask's 60 pt star (`assistantButton`, padding 22 / 24) in the
  bottom-right corner; the bottom-left corner is empty. The list is a
  `ScrollView` of `listContent` with 112 pt of bottom padding.
- Cards complete on a swipe left or right (`CompletionSwipe.acceptsCompletion`),
  attached with `.simultaneousGesture` and a direction decided once per drag.

## The grammar, and where it meets Smooth's palette

What the research supports (text sources only; nobody measured photos):
he began with the flag's blue, green and yellow, added red last (his
favourite) on the **sides** of the steps, filled the field with mixed tiles,
mostly donated, and never called it finished. About 300 hand-painted tiles
show a pregnant woman he never explained; that motif, his likeness, his
signature and every donated tile are other people's work and stay out.

Smooth already owns the colours, so nothing is added to `RedesignTokens`:

| his | Smooth | where in the stair |
|---|---|---|
| red (now a thin side band, see below) | `smoothTomatoInk` (B63B23 light; tomato-ish E0573C in the after-sunset mock) | the step's side wall |
| flag green | `smoothTeal` | step tiles, and "done" |
| flag yellow | `smoothLemon` (marigold for "now") | step tiles |
| flag blue | `smoothCobalt` | step tiles, and "planned" |
| grout | paper / night ground | between tiles |

The top tile of each step is that semester's **state colour on the road**
(teal done, marigold now and registered, cobalt planned, ink finish). That is
the hand-off: when the stair lies down, each step's top tile settles on its
own stop's marker.

Original motifs, drawn for Smooth from plain geometry (dot, the flag's
rhombus, star, four-petal, step, chevron, ring, split square): about one red
tile in seven carries one. Nothing is traced from a photograph.

### Yellow leads (revised 2026-11-28, Olisa: "focus on the yellow signifying brazil and make sure the yellow fits with smooth colors")

Yellow is the colour that says Brazil, so it fills the steps; his red shrinks
to a thin side band (one tile column in three); green and blue are accents.
The yellow is Smooth's own `smoothLemon` (F5D353, hue 47°), not the flag's
gold (FEDD00, hue 52°, fully saturated) and not `smoothMarigold` (F7A844,
hue 34°, too orange and already "now"). Lemon is five degrees from the
flag's gold and a little softer, so it sits with tomato, teal and cobalt
instead of glowing over them. Three rules:

- **Solid, never a wash.** A 16% lemon disc behind the empty-todo art read
  as a muddy halo after sunset, which is why `SmoothTodoEmptyState` turns
  that disc cobalt in dark mode (owner's call, 2026-09-25). Solid lemon on
  the night ground is clean (12.7:1).
- **Never carrying words on white.** Lemon on white paper is 1.5:1, so
  yellow tiles there sit on a darker grout (E2D3B2 in the mockup) and any
  mark on yellow is `smoothLemonInk`.
- **"Now" keeps an edge.** Marigold among lemon tiles is close, so the
  now and registered state tiles get a 1.2 pt ink edge.

## The stair moment (shared by every option)

1. **The tiles go up** (0-300 ms): steps build from the past (bottom left,
   the Lapa end) to the finish (top right), each step 28 ms after the last,
   tiles bottom to top 7 ms apart, each with a small overshoot; the state tile
   lands last. In option a or c the stair grows out of the button or the foot.
2. **A quarter turn** (300-470 ms): the stair turns 90° clockwise. Up-and-right
   becomes down-the-screen: past at the top, finish at the bottom, the road's
   own order. (This is why the turn exists; the road is not reordered.)
3. **It lies down** (430-640 ms): each step stretches into its stop's row; the
   red side tiles thin out; the state tile becomes the stop's marker.
4. **The road** fades up from 500 ms; tiles are gone by 680 ms.

Rules, from the research:

- The road is pushed and built at frame 0; the stair is an overlay. A tap
  anywhere jumps to the end; the overlay never takes input otherwise. If the
  overlay fails or stalls, a watchdog ends it at 800 ms. Do not use
  `navigationTransition(.zoom)` for this: interrupting it can make the source
  view vanish on iOS 26 (Apple forum reports).
- **680 ms the first time, 320 ms after** (the turn and the lie-down only,
  stair already built). NN/g: 400 ms is "very slow" and 500 ms "starts to
  feel like a real drag" for frequent motion; Apple: never make people wait
  for an animation they see more than once. Degree mode is opened a few times
  a semester, which is what earns the long version at all.
- **Reduce Motion**: a 180 ms cross-fade, and a still band of tiles across
  the top of the road (6 pt) so the homage is still there.
- **VoiceOver**: no animation; the push is announced as "degree" and focus
  lands on the headline. **Dynamic Type**: the moment has no text.
- Back from degree mode is the ordinary back swipe; no stair on the way out.

## The three options

### a. A stair button, bottom left

A 52 pt round button mirroring ask's star, its face a three-step stair of
five tiles. Tap, and the stair grows out of it. Found without teaching, works
with every assistive technology, the homage is seen daily as an icon. Against:
a second permanent floating button for something used a few times a semester,
and the last card's padding has to clear both corners.

### b. A swipe left, from the edge or the header

A swipe left that starts on a card already completes the card, so a swipe
"anywhere" is not possible. Honest version: the drag must **start** in a
22 pt strip at the right edge (at the root of the stack nothing of the
system's lives there on iPhone; the iOS 26 content back-swipe only exists on
pushed screens) or on the header row. The stair builds under the finger;
past 40% of the width or a flick over 600 pt/s commits; earlier release lets
the tiles fall back. A 4 pt tiled sliver on the right edge is the only
chrome; a one-time hint teaches it. Apple's HIG requires a visible
alternative (the Profile row) and an accessibility action ("degree").

The ownership rule would be a pure function, decided once per drag:

```swift
enum DashboardDragOwner { case card, stair, scroll }
static func owner(start: CGPoint, translation: CGSize, screenWidth: CGFloat,
                  headerMaxY: CGFloat) -> DashboardDragOwner?  // nil until 12 pt of travel
```

`CompletionSwipe` would have to refuse any drag the rule gives to `.stair`.
SwiftUI gesture priority inside a `ScrollView` has regressed on iOS 18 and
26 (forum reports), so this is the riskiest of the three.

### c. The foot of the stairs (new)

The dashboard ends where the stairs begin. Under the last card in todo and
all, and under the "all clear" empty state, sits one low tiled step with one
fact: "would finish spring 2029" and "5 semesters ↑" (from `degreeRoad`'s
headline; "degree" alone when there is no plan). Tap it to climb; optionally,
pulling up past the end of the list builds the stair tile by tile and commits
at a threshold. No new button, no hidden gesture, no touch on the cards. Todo
is short (overdue and the next two days), so the foot is usually visible at
rest. Against: in "all" it is a long scroll away; and a pull past the end is
a rubber band students know from refresh, so it must feel different.

### The foot and "go enjoy life"

The foot changes nothing about **when** "go enjoy life" appears. That stays
`ContentView.timeline`'s rule: the visible tab has no sections,
`emptyStateStatus` is `.caughtUp` (not loading, no sync error), and
`state.awaitingCanvasCheck` is empty. todo then shows `SmoothTodoEmptyState`
(confetti, the lemon disc, "go enjoy life", "nothing due soon"); all shows
`allDoneState`; prev has its own `DoneView`. The foot is not a card and is
added after `timeline(...)`, outside the sections, so it cannot keep the
celebration away or bring it early. What changes is only what sits under it:

- The celebration goes first. The foot waits until the confetti and the
  title have landed (about 0.8 s; the title's own delay is 0.12 s and its
  spring about 0.7 s), then fades up quietly: tiles and "spring 2029 ↑",
  no "degree" label, no card. Under Reduce Motion it is simply there.
- It does not argue with the message. "go enjoy life" says leave; on the
  empty screen the foot is a quiet promise, not a prompt.
- It does not jump. When the last card is swiped away, the foot stays pinned
  to the bottom of the list's space (the scroll content gets a minimum
  height), so it never slides up behind the leaving card or the confetti.
- Never on a false empty: no foot while loading, after a failed sync, or
  while "checking canvas…" shows, exactly where there is no celebration.
  Not Penn, or the feature off: nothing changes.

## Recommendation

**c, the foot of the stairs, with the moment as above and the Profile row
kept.** It is the only option with no permanent chrome and no hidden gesture,
it shows a real fact before the tap, and it is the stairs' own geography: you
start in the street and climb. a spends a screen corner on something used a
few times a term. b has to be carved out of a surface where a swipe already
means "done", and a mis-owned swipe there finishes a card by mistake. If a test
shows students do not find the foot, put a's icon on the foot, not a second
floating button.

## Credit

On the road, under Penn's line, small and lowercase: `stairs after jorge
selarón, rio ↗`. It opens a short sheet: "inspired by the escadaria selarón in
rio de janeiro, made by jorge selarón (1947–2013) with tiles from visitors
around the world. not affiliated with his estate or the city." Portuguese
draft (for a native speaker): "inspirado na escadaria selarón, no rio de
janeiro, obra do artista chileno jorge selarón (1947–2013), feita com azulejos
de visitantes de todo o mundo. sem vínculo com o espólio do artista ou com a
prefeitura." Say nothing about how he died. Never use "Selarón" as a feature
name. The research found no one who holds his rights now; the stair as drawn
here is a pattern in his grammar, not a picture of the place, and if it ever
becomes a picture of the place it needs a Brazilian IP lawyer first.

## Open questions for Olisa

1. Which option: c as recommended, a, b, or c with a's icon on the foot?
1. Yellow as the lead at Smooth's lemon (as drawn), or closer to the flag's gold?
1. Under "go enjoy life": the quiet foot as drawn, or no foot there at all?
2. The long moment on the first entry each term, the short one otherwise, or
   the long one once per install?
3. The foot in prev too, or todo and all only?
4. The credit link: Wikipedia's page on the stairs, or the guides' restoration
   project (Liguia's "Selarón Pedaço(s) do Mundo")?
5. A Brazilian reader for the Portuguese, and do you want a lawyer's read now
   or only if the drawing gets closer to the real stairs?
6. The pull past the end: wanted, or the tap alone?

## What the build spec will cover once picked

Files (for c: a `DegreeStairFoot` view at the end of `listContent`, a
`DegreeStairMoment` overlay hosted by `DegreeProgressView`, a pure
`StairMomentPlan` in the Kit for tiles, timing and the first-or-repeat rule,
and its seen-state in `UserDefaults.lhf`), the overscroll rule as a pure
function with its threshold, tests (timing table, the Reduce Motion path, the
watchdog end state, copy pins, a source scan that the cards' gestures are
untouched), and the timings above.
