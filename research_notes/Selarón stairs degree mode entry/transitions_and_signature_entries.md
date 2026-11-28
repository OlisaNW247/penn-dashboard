# Transitions and signature entries into a mode (for a degree-planning screen entry on iPhone)

Note on coverage: ~14 tool calls. Official Apple HIG and NN/g were read directly. Named-app case studies (Wallet, Headspace, Duolingo, Arc, Things, Snap, Fitness, Wrapped, Calm, Airbnb, Slack) and the WWDC transcripts were NOT found with citable specifics; they are listed under Gaps rather than guessed.

## Duration research: how long can a signature transition last before it annoys?

### Takeaway
NN/g puts most animations at 100-500 ms, substantial screen changes at 200-300 ms, and says 500 ms starts to feel like a drag. Apple's HIG says to keep motion brief, avoid it on frequent interactions, and never make people wait for it. A longer brand moment (roughly 700-1000 ms, the Material "extra-long" range) is a deliberate exception that the evidence only supports if it is skippable and rare.

### Cited Findings
- Most animations should run 100-500 ms; aim for "the shortest time that an animation can take without being jarring"; animations are more often too long than too short — [NN/g, Animation duration](https://nngroup.com/articles/animation-duration)
- ~100 ms for simple feedback; 200-300 ms for substantial screen changes such as a modal moving into view; 400 ms is "a very slow animation" for big movements across large screens; at 500 ms animations "start to feel like a real drag" — [NN/g](https://nngroup.com/articles/animation-duration)
- Entering objects usually need a subtly longer duration than exiting (example 300 ms in vs 200-250 ms out); too-slow animations "become intrusive and feel like a delay"; frequent animations should be subtler and shorter. NN/g's article does not address mobile vs desktop — [NN/g](https://nngroup.com/articles/animation-duration)
- Apple HIG Motion: "Aim for brevity and precision in feedback animations"; "generally avoid adding motion to UI interactions that occur frequently"; "Let people cancel motion... don't make people wait for an animation to complete before they can do anything, especially if they have to experience the animation more than once"; add motion purposefully, don't let it overshadow; make motion optional, don't use it as the only way to communicate important information — [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion.md)
- Material guidance: transitions should not be jarringly fast nor so slow users feel they're waiting; larger screens may use slightly longer durations; Material 3 customization example pairs standard easing at 300 ms (quick, functional) with emphasized easing at 650 ms (long, stylized) — [Material motion customization / speed](https://m2.material.io/go/design-easing), [material.io customization](https://material.io/design/motion/customization.html)
- Material 3 duration scale per secondary sources: Short1 50 ms up to ExtraLong4 1000 ms (ExtraLong1 700 ms). Secondary sources only; conflicting third-party scale also exists — [bevy_material_ui tokens](https://docs.rs/crate/bevy_material_ui/latest/source/src/tokens.rs)
- Response-time limits (Nielsen): ~0.1 s feels instantaneous, ~1 s keeps flow of thought, ~10 s upper limit of attention. Seen only second-hand in these searches — [skill-wiki summary](https://skill-wiki.github.io/atom/frontend-design/fact-duration-perception-thresholds)
- Doherty threshold: 1982 IBM paper (Doherty and Thadani) moved the response-time target from 2 s to 400 ms; productivity rose more than proportionally as response time fell. The 400 ms figure is a practical rule of thumb, not a verified cognitive constant — [Laws of UX](https://lawsofux.com/doherty-threshold/), [Kent Beck on the eyeblink](https://newsletter.kentbeck.com/p/the-precious-eyeblink?open=false)
- Splash/launch: Apple says "Launch instantly"; a launch screen "isn't an opportunity for artistic expression" and shouldn't advertise; if you need a splash/brand screen, show it at the start of onboarding (or once launch completes if no onboarding) — [Apple HIG: Launching](https://developer.apple.com/design/human-interface-guidelines/launching.md)
- Splash-skip evidence is thin: one 2025 survey (splash ads in China) found a responsive, prominent skip option raised sense of control and attitudes, while a very salient skip button also built a skipping habit that lowered attitudes. About ads, not brand animation — [Behaviour & Information Technology 2025](https://ideas.repec.org/a/taf/tbitxx/v44y2025i13p3165-3179.html)
- Loading-as-entertainment/skeletons: evidence mixed. Viget (2017, n=136): skeleton perceived longest (2.82 s) vs spinner 2.41 s vs blank 2.29 s; later tests (Chung, Mejtoft et al. ECCE 2018) found small advantages for skeletons, and first-time users did better with spinners; skeletons suit familiar interfaces and short waits; left-to-right shimmer perceived shorter than pulsing — [Viget](https://viget.com/articles/a-bone-to-pick-with-skeleton-screens), [UX Collective](https://uxdesign.cc/what-you-should-know-about-skeleton-screens-a820c45a571a). Note the Viget (2017) figures are old and from a secondary summary.

### Inferences
- For a mode-entry moment the defensible budget is: functional transition 300-400 ms; a signature flourish up to ~600-800 ms only if the destination is already interactive underneath and it can be tapped through. Anything approaching 1 s should be first-time-only. This is an inference from NN/g + HIG + Material, not a tested number.
- Since NN/g calls 500 ms a drag and Apple says don't make people wait on repeats, the repeat experience should be near the 200-300 ms band.
- Skeleton/placeholder content under a transition is justified mostly when data is genuinely loading; evidence that it beats a plain spinner is weak.

### Gaps
- No study found specifically testing brand animations on mode entry or splash duration thresholds (e.g. "annoying after N seconds").
- Official Material 3 duration-token page was not read directly; scale values are secondary.
- Original Doherty paper not read.

## First time vs repeat, and how named apps handle signature entries

### Takeaway
The only authoritative statement found is Apple's: animation people experience more than once must not make them wait. No citable evidence was found about how Wallet, Headspace, Duolingo, Arc, Things, Snap, Fitness, Spotify Wrapped, Calm, Airbnb or Slack shorten or skip repeats.

### Cited Findings
- Apple HIG: don't add motion to frequent interactions; let people cancel motion, especially if experienced more than once — [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion.md)
- Apple's own example of a good transition: on visionOS a panorama in Photos "quickly and smoothly expands to fill the space... without making them wait" — [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion.md)
- Apple recommends restoring prior state on relaunch so people don't retrace steps — [Apple HIG: Launching](https://developer.apple.com/design/human-interface-guidelines/launching.md)
- Duolingo: sources found describe Rive character state machines (poses, 20+ mouth shapes) and a Rive blog on its Lily video call, but say nothing about lesson-start duration or skipping — [Duolingo blog: visemes](https://blog.duolingo.com/world-character-visemes), [Rive on Lily](https://rive.app/blog/duolingo-s-ai-powered-video-call-brings-lily-to-life)

### Inferences
- A sensible pattern consistent with Apple's guidance: full version once (first entry per install, or first per semester/major change), then a short (~250-350 ms) version that preserves the same motif (e.g. same shape/colour continuity) on repeats. Marked as design inference, not sourced practice.
- Spotify Wrapped / Fitness ring-closing are annual or event-driven moments, so they are not good precedents for something entered repeatedly (inference; unsourced).

### Gaps
- Nothing citable on Apple Wallet, Headspace breathing intro, Arc, Things 3, Snapchat swipes, Fitness rings, Instagram Stories, Spotify Wrapped, Calm, Airbnb Lottie moments, Slack launch. Would need designer interviews/teardowns; not found in these searches.
- No data on whether such apps vary the animation by visit count.

## Skipping, interruptibility, never blocking

### Takeaway
Apple's guidance is explicit: let people cancel motion and don't gate interaction on animation. Apple's iOS 18 zoom transition is designed to be continuously interactive, and WWDC guidance says be ready for a new transition to begin at any moment. Practical caveat: the zoom transition has open interruption bugs in iOS 26.

### Cited Findings
- Apple HIG: "Let people cancel motion... don't make people wait for an animation to complete before they can do anything" — [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion.md)
- WWDC18 "Designing Fluid Interfaces" (session 803): principle that interfaces should reflect people's ability to keep redirecting motion; iPhone X's gestural UI was built fully redirectable; community summaries phrase it as responsive, interruptible, redirectable; springs are good models because they're fast and natural and handle interruption (Gitter sample, third-party) — [WWDC18 803](https://developer.apple.com/videos/play/wwdc2018/803/?time=39), [Nathan Gitter](https://medium.com/@nathangitter/building-fluid-interfaces-ios-swift-9732bb934bf5). Only transcript fragments seen; check the video for exact wording.
- WWDC24 "Enhance your UI animations and transitions" (10145): zoom transition is continuously interactive (grab and drag mid-transition); use `matchedTransitionSource` plus `navigationTransition(.zoom)` with same id and namespace; "be ready for a new transition to start at any moment"; for gesture-driven animation, animate on change and on end to keep continuous velocity — [WWDC24 10145](https://developer.apple.com/videos/play/wwdc2024/10145?time=310), [notes](https://wwdcnotes.com/documentation/wwdc24-10145-enhance-your-ui-animations-and-transitions/)
- Known bugs: interrupting a zoom navigation transition can make the source view disappear — reported as an iOS 26 regression (fine on iOS 18), still reported on 26.3; related swipe-back/geometry glitches on iOS 26 — [Apple Developer Forums 796805](https://developer.apple.com/forums/thread/796805?page=2), [807208](https://developer.apple.com/forums/thread/807208), [807715](https://developer.apple.com/forums/thread/807715), [810944](https://developer.apple.com/forums/thread/810944)
- Apple engineer reply on one thread: the iOS 18 zoom animation changed after the initial beta and can't be recovered — [forum 774573](https://developer.apple.com/forums/thread/774573)

### Inferences
- "Never blocks" design: mount and load the destination view immediately; run the animation as an overlay/transition on top; destination accepts touches from frame one; any tap or gesture finishes (jumps to end state) or reverses the animation.
- Because zoom interruption is flaky on iOS 26, a custom overlay animation that is not a navigation transition, or a plain fade, is lower risk for a signature entry; test interruption on current iOS.

### Gaps
- No Apple transcript text read in full for the "make the destination load underneath" principle; this is design inference.
- Did not find Apple's "Animate with springs" (WWDC23) specifics.

## Accessibility

### Takeaway
Honour Reduce Motion by replacing motion with a short dissolve/fade; treat the signature animation as decoration, never the sole carrier of information; announce the screen change for VoiceOver without delaying it.

### Cited Findings
- Apple HIG: system components adjust motion for accessibility settings; make motion optional and don't use it as the only way to convey important information; supplement with haptics/audio — [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion.md)
- HIG (visionOS section, but principle general): if movement communicates nothing useful, fade out before moving and fade in after; use instantaneous changes during a quick fade-out rather than rotation; gratuitous animation can make people "physically uncomfortable" — [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion.md)
- App Store Connect Reduced Motion criteria: a reduced-motion alternative should avoid motion or at least reduce full-screen motion, e.g. a dissolve, highlight fade or color shift — [App Store Connect Help](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/reduced-motion-evaluation-criteria)
- "Prefer Cross-Fade Transitions" is a sub-setting that appears when Reduce Motion is on and swaps sliding transitions for dissolves; off by default even with Reduce Motion enabled (so Reduce Motion alone may still show slides) — [WWDC19 244](https://developer.apple.com/videos/play/wwdc2019/244/?time=400), [Gadget Hacks](https://ios.gadgethacks.com/how-to/set-cross-fade-animations-ios-13-for-smoother-lateral-transitions-menus-apps-0200100)
- Community commentary on Apple's vestibular accessibility gaps: [Michael Tsai](https://mjtsai.com/blog/2024/11/11/the-ongoing-battle-for-vestibular-accessibility/), [Revert to Saved](https://reverttosaved.com/2024/11/09/the-ongoing-battle-for-vestibular-accessibility-on-iphone-on-android-and-beyond/) (opinion pieces; not read in full)
- Smashing Magazine recommends opacity fades/crossfades as the reduced-motion replacement — [Smashing](https://www.smashingmagazine.com/2020/09/design-reduced-motion-sensitivities)

### Inferences
- Reduce Motion variant: no zoom/parallax/scale/rotation; ~200 ms cross-fade, same end state, same total interactivity. Also consider honouring Prefer Cross-Fade Transitions when Reduce Motion is on.
- VoiceOver: don't play or wait on the animation; post a screen-changed accessibility notification with the destination title and move focus to it right away. Any text in the moment should use Dynamic Type or be decorative-only (hidden from accessibility). Not sourced in these searches; standard iOS practice from general knowledge.

### Gaps
- Did not retrieve Apple's SwiftUI/UIKit docs for `accessibilityReduceMotion`, `UIAccessibility.prefersCrossFadeTransitions` or `UIAccessibility.post(.screenChanged)`; verify names before implementing.
- No sourced vestibular study on zoom/parallax thresholds.

## Failure modes: slow device or animation failure

### Takeaway
No sourced guidance found; the safe pattern follows from the non-blocking rule above.

### Cited Findings
- Apple HIG: launching should be instant and people "sometimes don't want to wait more than a couple of seconds"; restore state — [Apple HIG: Launching](https://developer.apple.com/design/human-interface-guidelines/launching.md)
- Apple HIG: don't make people wait for animation to complete — [Apple HIG: Motion](https://developer.apple.com/design/human-interface-guidelines/motion.md)
- iOS 26 zoom-transition interruption bugs (see above) are a concrete example of a signature transition failing visually — [forum 796805](https://developer.apple.com/forums/thread/796805?page=2)

### Inferences
- Navigation state should change first and unconditionally; animation is a cosmetic layer. Add a watchdog (e.g. force end state after ~1.5x intended duration), drop to cross-fade or instant on low-power mode / dropped frames, and never tie the destination's availability to an animation completion callback.
- Pre-warm assets (images, Lottie/Rive, shapes) or draw procedurally so the first run doesn't hitch.

### Gaps
- No sourced data on low-power-mode or slow-device handling of animations, nor on animation-completion-callback failure rates.
