# Revision 2026-11-28 (2): the ball on the stairs

Olisa, 2026-11-28, looking at the mockup of the quiet foot: "for the stairs
alone I really like the idea of having the ball on the stairs represent where
you are currently. I think then for the intro animation you can have the ball
climb step by step until where you are currently in your journey. build this".
This section wins over everything below it.

**Position** (`StairPosition`, Kit, pure). One step per fall or spring
semester, summers never counted (the rule of the advisor's FINISH line). The
first step is the earliest fall or spring term in the degree history with a
non-empty course list; the goal is the plan summary's `targetTerm` when it is a
fall or spring code at or after the first term, else the eighth semester from
the first (`DegreeAdvisor.finishSemesters`). `current` counts semesters from the
first through the term `now` is in (a summer counts as the spring before it),
`total` runs to the goal, at least `current`, at most 12 (a longer ask ends at
the twelfth step). Nil with no such history. Read from the stored snapshot and
plan only; the dashboard adds no network read.

**The foot.** `total` steps (8 outlined with no ball and no position): steps up
to the current one solid `smoothLemon`, steps after it outlined 1.2 pt
(`smoothLemonInk` at 0.55 in light mode, `smoothLemon` in dark), a `smoothInk`
ball (7 pt card, 6 pt quiet) on the current step. Card: stairs 84 x 34 on the
left, "degree" over "step 5 of 8 · ⚑ spring 2028", chevron. Quiet: stairs
140 x 30 and "⚑ spring 2028 ↑". No position: "degree" / "degree ↑".
VoiceOver: "degree, step 5 of 8, goal spring 2028".

**The moment.**

| | rise | per hop | hold | fade | cap |
|---|---|---|---|---|---|
| full (first entry each term) | 0.9 s | 0.32 s | 0.5 s | 0.45 s | 4.0 s |
| short (later entries) | 0.15 s | 0.16 s | 0.3 s | 0.35 s | 2.0 s |

Steps rise outlined; the ball appears on step 1 at the end of the rise and hops
(ease-in-out, a 10 pt arc) to the current step; each step turns solid when the
ball lands on it; the goal label fades in over 0.25 s above the top step as the
ball lands, with "you are here" by the ball; hold; the overlay fades while the
stair drifts up 24 pt. A long climb shortens each hop to fit the cap. Reduce
Motion (cross-fade, 0.18 s) and VoiceOver (none) are unchanged; a tap ends it;
the watchdog is the longest moment (4.0 s) plus 0.8 s. The timeline is pure
(`StairMomentPlan.frame(at:variant:current:)`).

**Removed:** the forecast ("would finish ...", "your plan ends ...", "N
semesters ↑"), `StairFoot.line` / `trailing`, the road-derived step count of
the old moment, the 1.4 s / 0.7 s timings and the 1.8 s watchdog.

# Revision 2026-11-28: pure yellow, a simpler and longer moment

Olisa, 2026-11-28, after trying the first build: "I want the steps to be pure
yellow get rid of the red. I also want a simpler design. Additionally the
current animation opening the steps should be simpler and longer as well."

What the build is now (this section wins over everything below it):

- **Every tile is `smoothLemon`**, in the foot's strip, the moment, the Reduce
  Motion band and the credit sheet's band. Tiles read as tiled through grout:
  a 1.5 pt gap with the `smoothPaper` ground showing between them (night
  ground in dark mode, as `smoothPaper` resolves).
- **Two phases.** *Rise*: the steps rise one at a time from the bottom-left to
  the top-right; each is a column of yellow tiles growing upward from the
  baseline (scaleY 0 to 1, anchored at the bottom, ease-out cubic), starts
  spaced evenly so the last step lands exactly at the end of the phase. The
  stair is centred, about 80% of the view's width, its baseline 120 pt above
  the bottom, step heights (i+1)/stepCount of about 45% of the view's height,
  tiles near-square at about 13 pt. *Fade*: the whole overlay (paper ground and
  stair) fades 1 to 0 while the stair drifts up 24 pt and scales to 0.96; the
  road, laid out underneath from the first frame, shows through.
- **Timings.** `.full` 1.4 s (rise 0 to 0.95, fade 0.95 to 1.4); `.short` 0.7 s
  (rise 0 to 0.42, fade 0.42 to 0.7); `.crossFade` unchanged (180 ms paper
  cover fading); `.none` unchanged. Watchdog 1.8 s. A tap still ends it at once.
  **1.4 s is longer than the research's 600 to 800 ms ceiling, by the owner's
  choice**; the tap and the watchdog still guarantee the moment can never
  block the road.
- `StairMomentFrame` is `{ rise, fade, finished }` plus the pure
  `StairMomentPlan.stepRise(step:stepCount:rise:)`.
- **Removed:** the red side band, the teal and cobalt accents, the eight
  motifs and their drawing code, the state-coloured top tiles and the ink
  edges, `StairTile.Kind`, `StairLook`, the assemble / quarter-turn / lie-down
  phases, and the road-row anchors (`StairStopAnchorKey`, the
  `anchorPreference` in `DegreeRoadView`, the `overlayPreferenceValue` in
  `DegreeProgressView`, which is a plain `.overlay` now). Nothing lands on the
  rows any more.
- **Kept:** the step count from the road (done and term stops, clamped 3 to 9;
  6 with no audit), the variant rule (first entry each term full, otherwise
  short; Reduce Motion cross-fade; VoiceOver none), `stairMomentFullTermV1`,
  `-LHFStairMomentAlwaysFull`, the no-animation push, the first-frame paper
  cover, the watchdog, the tap, the foot and its placement, and the credit.

Everything below is the first build's spec. Where it describes red, motifs,
state tiles, anchors, the assemble / turn / lie phases or the 680 / 320 ms
timings, it is **superseded** by this section and kept for the record.

---

# Build spec: the foot of the stairs (2026-11-28), first build (partly superseded, see above)

Olisa, 2026-11-28: "build this based off what you would recommend so I can
test it out on my phone. Go based off all your recommendations." So this
builds option c from `README.md` with every recommendation taken as decided:

- the foot under the list in **todo and all, not prev**;
- **tap only**; the pull past the end of the list is not built (it would race
  the scroll view's rubber band, and the tap is the way in);
- **the quiet foot under "go enjoy life"**, fading up after the celebration;
- **yellow leads** (Smooth's lemon), his red a side band;
- the **long moment (680 ms) the first time each term**, the short one (320 ms)
  after; Reduce Motion a 180 ms cross-fade and a still tile band; VoiceOver no
  overlay;
- the **credit** on the degree screen, linking to Portuguese Wikipedia's page on
  the stairs (a public, non-commercial page);
- the **Profile row stays** and opens degree mode plainly, with no moment.

Branch `design/selaron-entry`. Nothing here touches sign-in, sync, the backend,
`degree-advisor`, the planner, the cards or `CompletionSwipe`.

## Kit (pure, tested): `LowHangingFruitKit/Degree/StairMoment.swift`

```swift
public enum StairMomentVariant: Sendable, Equatable { case full, short, crossFade, none }

public enum StairMomentPlan {
    // durations, seconds
    public static let fullDuration = 0.68, shortDuration = 0.32
    public static let crossFadeDuration = 0.18, watchdog = 0.8

    /// VoiceOver → .none; Reduce Motion → .crossFade; a term not yet seen → .full;
    /// otherwise .short.
    public static func variant(voiceOver: Bool, reduceMotion: Bool,
                               lastFullTermKey: String?, now: Date, calendar: Calendar) -> StairMomentVariant

    /// "2026-spring" (Jan–May), "2026-summer" (Jun–Jul), "2026-fall" (Aug–Dec).
    public static func termKey(for date: Date, calendar: Calendar) -> String

    /// Phase progress at elapsed `t` for a variant, each clamped 0...1 and eased
    /// (ease-in-out cubic; `assemble` per tile uses a small overshoot in the view).
    public static func frame(at t: Double, variant: StairMomentVariant) -> StairMomentFrame
}

public struct StairMomentFrame: Sendable, Equatable {
    public let assemble: Double   // 0...1, full only (short starts at 1)
    public let turn: Double       // quarter turn progress
    public let lie: Double        // step-to-row progress
    public let road: Double       // the road's opacity under the overlay
    public let tiles: Double      // the overlay's opacity (1 → 0)
    public let finished: Bool     // t >= duration
}
```

Timings (ms): full: assemble 0–300, turn 300–470, lie 430–640, road 500–680,
tiles fade 560–680. Short: assemble done at 0, turn 0–140, lie 100–260, road
140–300, tiles fade 220–320. crossFade: road 0–180, tiles 0 throughout (the
overlay is a paper-coloured cover fading out). none: finished at 0.

```swift
public struct StairTile: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case side, field, teal, cobalt, motif(Int), state }
    public let step: Int, row: Int, column: Int, rows: Int
    public let kind: Kind
}

extension StairMomentPlan {
    public static let columnsPerStep = 3
    /// Tiles for `stepCount` steps; step i has (i + 1) * rowsPerStep rows.
    /// column 0 is the side band: `.side` (red) except ~10% `.field`.
    /// columns 1–2: the top row of column 1 is `.state`; the rest of the top row
    /// `.field`; otherwise ~80% `.field`, ~8% `.teal`/`.cobalt`, ~10% `.motif(0..<8)`.
    /// Deterministic: a fixed integer hash of (step, row, column), no RNG.
    public static func tiles(stepCount: Int, rowsPerStep: Int = 4) -> [StairTile]
}
```

The foot's rules, same file:

```swift
public enum StairFootPlacement: Sendable, Equatable { case none, underList, quietUnderCelebration }

public enum StairFoot {
    /// featureAvailable false → .none; tab .prev → .none.
    /// sections non-empty → .underList.
    /// sections empty: status caughtUp and nothing awaiting the Canvas check → .quietUnderCelebration;
    /// loading, error, or awaiting → .none.
    public static func placement(featureAvailable: Bool, tab: Tab, sectionsEmpty: Bool,
                                 status: Status, awaitingCanvasCheck: Bool) -> StairFootPlacement
    public enum Tab: Sendable { case todo, all, prev }
    public enum Status: Sendable { case loading, error, caughtUp }

    /// .finish(term, n, checked: true) → "would finish spring 2029";
    /// checked false → "your plan ends spring 2029"; .noPlan or nil → nil.
    public static func line(_ headline: DegreeRoadHeadline?) -> String?
    /// "5 semesters ↑" from `DegreeRoad.semestersText`, or "degree ↑" when nil.
    public static func trailing(_ headline: DegreeRoadHeadline?) -> String
    /// The quiet form under the celebration: "spring 2029 ↑", or "degree ↑".
    public static func quietLine(_ headline: DegreeRoadHeadline?) -> String
}
```

Term labels come from `DegreePlanMath.termLabel`.

## UI

### `StairTilesView` (new, `LowHangingFruitUI/StairTiles.swift`)

The one drawing shared by the foot, the moment and the band: a `Canvas` that
draws `StairTile`s. Colours, no new tokens: `.field` `smoothLemon`, `.side`
`smoothTomatoInk`, `.teal` `smoothTeal`, `.cobalt` `smoothCobalt`, `.state` the
road's state colour (done `smoothTeal`, now and registered `smoothMarigold` with a
1.2 pt `smoothInk` edge, planned `smoothCobalt`, finish `smoothInk`), grout
`smoothRule`. Motifs: eight original geometric marks drawn in code (dot, rhombus,
five-point star, four petals, a three-step stair, double chevron, ring with a
dot, split square), `smoothLemonInk`/`smoothTealInk`/`smoothCobaltInk` on a
lemon/teal/cobalt tile. Nothing figurative. `accessibilityHidden(true)`.

### The foot (`DegreeStairFootView`, new)

- `.underList`: a 16 pt continuous-corner card on `smoothSurface`, padding 12:
  top line "degree" (`lhfSans(13, .semibold)`) and the trailing text
  (`lhfMono(10)`, `smoothMuted`); a 30 pt tall six-step tiled strip
  (`StairTilesView` in a low step shape, state tiles left to right: done,
  now, registered, planned…); bottom line the `line(...)` text (`lhfSans(12)`)
  and a `›`, omitted when `line` is nil.
- `.quietUnderCelebration`: no card, no "degree" word: the strip (centred,
  200 pt wide) and the quiet line in `lhfMono(10)`, `smoothMuted`. It fades in
  0.8 s after it appears (easeOut 0.3 s), instantly under Reduce Motion.
- The whole foot is one `Button`. Accessibility label "degree, would finish
  spring 2029" (or "degree"), trait button.
- Tap: `state.pendingStairEntry = true`, then append `.degree` to the
  dashboard's `path` **inside a transaction with animations disabled** (the
  overlay is the transition), except under VoiceOver, where it is an ordinary
  animated push and `pendingStairEntry` stays false.

### Where it goes in `ContentView`

- Compute the headline **off `body`**: `@State private var stairHeadline:
  DegreeRoadHeadline?`, refreshed in `.task(id:)` keyed on something cheap that
  changes with the plan (the plan's `Equatable` value or a hash of it) and on
  appear, from `state.degreeRoad.headline`. Never call `state.degreeRoad` in
  `body` (Traps: the freeze from a computation in `body`). Call
  `state.loadDegreePlanIfNeeded()` first, on appear, only when
  `state.degreeFeatureAvailable`.
- Place the foot **after** `listContent`, outside `timeline(...)`'s sections,
  in the scroll view's `VStack`. Pin it to the bottom of the visible scroll
  area when the list is short: wrap `listContent` and the foot in a
  `VStack(spacing: 0) { listContent; Spacer(minLength: 16); foot }` given a
  minimum height of the scroll view's visible height minus the existing top
  (8) and bottom (112) padding (`containerRelativeFrame(.vertical)` or a
  measured height). When the last card leaves, the foot does not move.
- The placement comes from `StairFoot.placement(...)` with the tab (`filter`),
  whether the visible sections are empty (the same filtered sections the
  timeline gets), `emptyStateStatus`, and `!state.awaitingCanvasCheck.isEmpty`.
  Expose a small mapping from the private `DashboardStatus` to `StairFoot.Status`.
- Nothing else in `ContentView` changes: not `timeline`, not the empty states'
  conditions, not the cards.

### The moment (`StairMomentOverlay`, new) in `DegreeProgressView`

- `DegreeProgressView` reads `state.pendingStairEntry` in `onAppear`, clears it,
  and if it was true picks the variant with `StairMomentPlan.variant` (VoiceOver
  from `UIAccessibility.isVoiceOverRunning` on iOS, `accessibilityReduceMotion`
  from the environment, `lastFullTermKey` from `UserDefaults.lhf`
  `stairMomentFullTermV1`, written when a `.full` plays). DEBUG:
  `-LHFStairMomentAlwaysFull` forces `.full`. Profile → classes → degree never
  sets the flag, so it opens plainly.
- The road is laid out and visible under the overlay from frame 0. The overlay
  is `.overlay` on the whole view, `TimelineView(.animation)` driving `frame(at:)`.
- Drawing, in the overlay's own coordinate space:
  - ground: `smoothPaper` at opacity `tiles * (1 - 0.6 * lie)`;
  - the stair: `stepCount` = the number of `.done` and `.term` stops on the road
    (at least 3, at most 9; with no audit, 6). Columns 30 pt wide, rows 10 pt,
    step i's height (i + 1) × 4 rows, bottom-left at (46, height − 100) for a
    full entry: it grows from the foot's position (bottom centre) with a scale
    0.18 → 1 over the first 220 ms;
  - tiles pop in during assemble: tile delay = step × 28 ms + row × 7 ms (+30 ms
    for the state tile), each a 110 ms ease-out-back scale;
  - turn: the whole stair rotates 90° clockwise about the view's centre;
  - lie: each tile moves from its rotated position to its step's **road row**:
    the row rectangles come from an anchor preference
    (`StairStopAnchorKey: [Int: Anchor<CGRect>]`, index = order of `.done`/`.term`
    stops) set on those rows in `DegreeRoadView.stopRow`. Inside the row, tiles
    spread along the row's width (u = (row + .5)/rows, v = (column + .5)/3) and
    shrink; the state tile lands on the row's dot (left, 28 pt) at 15 pt and
    rounds to a circle. Steps with no anchor (scrolled away) lie down to evenly
    spaced rows below the last known one;
  - `road` drives nothing (the road is simply under the fading overlay); `tiles`
    is the overlay's opacity.
  - crossFade: a `smoothPaper` cover fading 1 → 0 over 180 ms; no tiles.
- A tap anywhere on the overlay ends it at once. The overlay takes hits only
  while running; when finished it is removed from the hierarchy.
- Watchdog: a `.task` sleeping `StairMomentPlan.watchdog` sets finished, whatever
  the timeline says. If anything fails, the road is already there.
- VoiceOver: no overlay; focus lands on the headline as today.

### The still band (Reduce Motion only)

When `accessibilityReduceMotion` is on, a 6 pt tall band of tiles
(`StairTilesView`, one row, lemon-led) sits at the top of the degree screen's
scroll content, above the headline. Not shown otherwise.

### The credit

Under the existing footer link in `DegreeProgressView.footer`, a second line,
`lhfSans(12)`, `smoothMuted`: **"stairs after jorge selarón, rio ›"**, a
`Button` opening `SelaronCreditSheet` (medium detent on iOS):

- a 12 pt high tile band;
- "inspired by the escadaria selarón in rio de janeiro, made by jorge selarón
  (1947–2013) with tiles from visitors around the world." (`lhfSans(15)`);
- "not affiliated with his estate or the city." (`lhfSans(13)`, muted);
- `Link("escadaria selarón ↗", destination: URL(string:
  "https://pt.wikipedia.org/wiki/Escadaria_Selar%C3%B3n")!)`.

Nothing about how he died. "Selarón" is never a feature name anywhere in the UI.

## State

- `AppState.pendingStairEntry: Bool` (memory only, `@Published` not needed:
  read once on appear; a plain stored var is enough if `AppState` allows it).
- `UserDefaults.lhf` `stairMomentFullTermV1`: the term key of the last full
  moment. Not synced, not cleared on disconnect (it is a display preference).

## Tests (`swift-testing`)

Kit, `StairMomentPlanTests`:
- the variant table (VoiceOver beats Reduce Motion beats the term rule; nil key →
  full; same term → short; next term → full);
- `termKey` boundaries (May 31 spring, Jun 1 summer, Jul 31 summer, Aug 1 fall,
  Dec 31 fall, Jan 1 spring of the next year);
- `frame(at:)`: t = 0 and t = duration for each variant (full ends with tiles 0,
  road 1, finished), phases monotonic in t, `.none` finished at 0;
- `tiles`: deterministic across calls; exactly one `.state` per step; every
  column-0 tile is `.side` or `.field`; field tiles outnumber side tiles
  (yellow leads); motif indexes in 0..<8;
- `StairFoot.placement` truth table (prev none; feature off none; loading,
  error, awaiting none when empty; caughtUp empty → quiet; non-empty → underList
  even while loading);
- `line`/`trailing`/`quietLine` texts.

UI, `StairFootWiringTests` (source scans, as the repo's other wiring tests do):
- `ContentView` places the foot outside `timeline(` (the string
  `DegreeStairFootView` does not appear inside the `timeline` function's body);
- `ContentView.body` does not call `state.degreeRoad`;
- `DegreeProgressView` contains the credit string and the Wikipedia URL, and no
  word "died", "death", "suicide";
- `StairMomentOverlay` contains a watchdog `Task.sleep` and a tap that ends it;
- `CompletionSwipe.swift` does not mention the stair.

## Timing summary

| | full | short | Reduce Motion | VoiceOver |
|---|---|---|---|---|
| when | first entry from the foot each term | later entries from the foot | always, from the foot | always |
| length | 680 ms | 320 ms | 180 ms | 0 |
| push animation | none (the overlay is the transition) | none | none | system push |
| ends early | any tap; 800 ms watchdog | same | same | n/a |

## Not built

The pull past the end of the list; the foot in prev; the stair glyph button (a);
the edge swipe (b); a Portuguese credit (needs a native reader first).
