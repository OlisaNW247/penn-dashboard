# Prompt for a new session: opening degree mode, after the Escadaria Selarón

Paste everything below the line into a new Claude Code session on this repository.

---

I want degree mode in Smooth to celebrate and champion the Escadaria Selarón, Jorge Selarón's tiled stairs in Lapa, Rio de Janeiro. The homage should show most in **how a student opens the mode**. This session is about the UI and design of that entry. It is not about planner logic or data.

## Read first

Check out `degree-progress` and work on a new branch cut from it, `design/selaron-entry`. Design work waits on its own branch until it is approved. Then read:

1. **`CLAUDE.md`**, top to bottom. The project rules are there (commit identity, the copy rule, no model names in commits). Under "What the app does":
   - the **Dashboard** bullet covers the header, the control row and the cards;
   - the **Degree** bullet covers the screen you are designing the way into. Its first sub-bullet, "The road", is the current design.
2. **`ROADMAP.md`**.
3. **`reports/Degree mode design directions.md`**: why "the road" was chosen. It is a vertical path of semesters from the past to a finish flag, which is already a staircase in spirit.
4. **`LowHangingFruitKit/Sources/LowHangingFruitUI/RedesignTokens.swift`**: Smooth's palette (tomato, marigold, lemon, teal, cobalt, grape), the "after sunset" dark mode and the bundled fonts. Selarón's red, green, yellow and blue sit close to this palette. Work out where they meet rather than bolting on a second palette.
5. **`smooth-prototype/`**: Marco's dependency-free HTML tester, with the real fonts. Reuse its fonts and register for mockups.

## How the mode opens today, and what is around it

Check every point against the code; it wins over this list.

- Degree mode is **Penn only** (`state.degreeFeatureAvailable`). It is behind `FeatureFlags.degreeProgress`, which is on in this branch.
- **The only way in** is the first row of Profile → classes (`ProfileClassesSection.swift`, `degreeRow`). It pushes `DashRoute.degree` onto `ContentView`'s `NavigationStack`. `-LHFShowDegree` opens it directly in a DEBUG build.
- **The destination** is `DegreeProgressView.swift`, which hosts `DegreeRoadView.swift`. It shows a headline ("would finish · spring 2029"), bars per degree, and then the semesters as a road. A grape sparkle button bottom-right opens "plan with ai".
- **The dashboard** (`ContentView.swift`):
  - The header holds the wordmark and three 42pt squircle buttons: Sweeper, megaphone and profile.
  - Under it sits a full-width todo · all · prev switch, then the cards.
  - **ask's floating button occupies the bottom-right corner**: the `ZStack(alignment: .bottomTrailing)` near the top of `body`. **The bottom-left corner is empty.**
- **Gesture conflicts**, which matter for the swipe option:
  - A card completes on a swipe **left or right** (`CompletionSwipe.swift`, `acceptsCompletion`). A horizontal drag that starts on a card already means something.
  - The card's drag uses `.simultaneousGesture` with a direction decided once per drag, so vertical scrolling stays smooth (Traps: "A card's swipe `DragGesture`…").
  - Every pushed screen has the system back swipe from the left edge.
  - iOS keeps the top and bottom edges for Notification Center, Control Center and the home indicator.

## What I want from you

1. **Deep research** with the deep-research skill. Save the notes and the report under `research_notes/` and `reports/`, as the earlier degree research did. Cover:
   - **The stairs.** Their history and the man: Selarón began in 1990, there are 215 steps over about 125 m, and he called it "my madness and my homage to the Brazilian people". Cover his death in 2013 and what the stairs mean in Rio today.
   - **The visual grammar of the tiles.** The colours, the tiles sent from more than 60 countries, the recurring self-portrait tiles, and how the composition changes as you climb.
   - **Homage versus appropriation.** How to credit him, what not to copy (his tile artworks and other people's contributed tiles are their work, so draw original tiles inspired by the grammar, never traced from photos), and how Brazilian voices talk about outsiders using the stairs.
   - **iOS gesture conventions and how to avoid the conflicts above.** Edge swipes, swipes on empty space, discoverability.
   - **Transition and loading-screen craft.** How long a signature entry can last before it annoys, whether it should play every time or shorten after the first, skipping it, and Reduce Motion, VoiceOver and Dynamic Type.
   - **How other apps do signature entries:** Duolingo, Headspace, Arc, Things, Apple Wallet, Snapchat's swipes, and any others worth studying.
2. **Explore the two options I have in mind, in depth:**
   - **(a)** A **stair button in the bottom-left corner** of the dashboard, mirroring ask's button on the right.
   - **(b)** A **swipe left from the dashboard** into a **quick stair loading screen**, then degree mode. Solve the conflict with card swipes honestly. If it has to be an edge swipe or a swipe on the header, say so.
3. **Invent a third option** that is genuinely different from both.
4. **Mockups.** Use the Artifact tool and start with `quickstart`. For each option, show:
   - the dashboard before;
   - the gesture or tap;
   - the stair moment, frame by frame or animated;
   - landing on the road;
   - light and dark;
   - what Reduce Motion gets.

   The stair moment should hand off visually into the road, for example the stairs becoming the semester path.
5. **A recommendation**, with its reasons, and the open questions I need to answer.

## Constraints

- **Do not change Swift code.** Mockups and a written spec only, until I pick an option. When I pick, write the build spec: files, the gesture rule as a pure function, tests and timing.
- The entry must never slow down a student in a hurry. Keep it short, skippable and never blocking, and the mode must still open if the animation fails.
- **Copy:** lowercase and as few words as possible (CLAUDE.md → the copy rule). Credit Selarón somewhere that is quiet but real.
- Never use real student data in mockups. Invent course codes and semesters.
- Do not touch sign-in, sync, the backend or `degree-advisor`.
- Commit as `OlisaNW247` (see CLAUDE.md), push only to your design branch, and open no pull request unless I ask.
- Update `CLAUDE.md` and `ROADMAP.md` with what you leave behind.
