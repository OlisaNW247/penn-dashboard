# iOS gesture conventions for a "swipe left from the dashboard into another mode" gesture (iOS 26)

## Apple HIG: what it says about custom gestures, system gestures, alternatives, accessibility

### Takeaway
The HIG allows a custom shortcut gesture but only as a supplement: it must be discoverable, distinct, and never the only way to reach an important feature. It also says to avoid conflicts with system-UI gestures and to give people more than one way to interact.

### Cited Findings
- "Give people more than one way to interact with your app... Don't assume that people can use a specific gesture to perform a given task" (Switch Control, voice, keyboard named). — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)
- Custom gestures should be "Discoverable; Straightforward to perform; Distinct from other gestures; Not the only way to perform an important action in your app." — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)
- "Use shortcut gestures to supplement standard gestures, not replace them" — the HIG's example is the Back button plus an edge-swipe shortcut: people "need simple, familiar ways to navigate... even if it means an extra tap or two." — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)
- "Avoid using a familiar gesture like tap or swipe to perform an action that's unique to your app." Standard swipe = "reveal actions and controls; dismiss views; scroll." — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)
- "Avoid conflicting with gestures that access system UI"; "Offer moments in your app to help people quickly learn and perform custom gestures"; "if you're finding it difficult to use simple language and graphics to describe a gesture, it may mean people will find the gesture difficult to learn." — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)
- "Indicate when a gesture isn't available" so people don't think the app froze. — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)
- The iOS/iPadOS section of the HIG lists no edge-swipe specifics beyond the above; the page's change log shows macOS touch guidance was added October 28, 2026 (iOS text appears unchanged). — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)

### Inferences
- A swipe-left-to-degree-mode gesture is acceptable under the HIG only if degree mode is also reachable by a visible control (button, menu item, or the floating button's neighbour) — otherwise it violates "not the only way."
- Swipe left is a standard "reveal actions" gesture in lists, and the cards already use it to complete. Reusing it for navigation is the kind of overloading the HIG warns about; the gesture must be spatially distinct (different region), not just directionally.

### Gaps
- HIG page does not enumerate which iPhone screen edges are reserved (home indicator, top-edge Notification Center/Control Center); I did not find a primary Apple source listing the exact edge zones. Accessibility HIG page and WWDC sessions on gestures not fetched.

## iOS 26 back gesture from anywhere: does it conflict with a horizontal swipe at a NavigationStack root?

### Takeaway
iOS 26 added a content-area interactive pop (swipe right from anywhere) as `interactiveContentPopGestureRecognizer`, which works only when there is something to pop and not when the touch starts on an interactive element. At the root of a stack there is nothing to pop, so a swipe LEFT (and right) is unaffected by it; but the new recognizer is a known source of conflict with custom horizontal swipes on pushed screens.

### Cited Findings
- iOS 26 beta 1: "you no longer have to start the rightward swipe at the very edge of the screen"; it does not trigger if the touch starts on an interactive element; initially supported in system apps and some third-party apps. — [MacRumors](https://www.macrumors.com/2025/06/10/ios-26-tweaks-swipe-back-gesture/)
- `UINavigationController.interactiveContentPopGestureRecognizer` is new in iOS 26: it "recognizes on the entire content area of the navigation controller in cases that are not covered by the interactive pop gesture recognizer and initiates an interactive pop. This property should only be used to set up failure requirements with it." — [Apple Developer Forums thread 791605](https://developer.apple.com/forums/thread/791605) (quoting Apple docs)
- Forum answer (unverified "I believe"): disable both `interactivePopGestureRecognizer` and `interactiveContentPopGestureRecognizer` to free horizontal swipes, which also disables swipe-back. — [Apple Developer Forums 791605](https://developer.apple.com/forums/thread/791605)
- A developer reported that in a map view on iOS 26 swiping left-to-right from anywhere but the far side causes the UI to try to pop the view controller. — [Apple Developer Forums 803771](https://developer.apple.com/forums/thread/803771) (as summarized by search result; thread not opened)

### Inferences
- At the root of the NavigationStack the pop recognizers have nothing to pop, so they should not fire; a left swipe on the dashboard is rightward-pop-neutral. But the mode screen, if pushed, would be the screen whose own back swipe (right) naturally mirrors "swipe left to enter", which is a coherent spatial model — and iOS 26's from-anywhere back gesture now makes that return swipe work without edge precision.
- If the "other mode" is presented by pushing, a horizontal-swipe-on-content inside it (e.g. the card swipes, if reused there) would compete with the new content pop; disabling it is a trade-off (loses system back).

### Gaps
- Not verified: whether the recognizers are inactive at the stack root in SwiftUI `NavigationStack` (inferred, not tested); right-edge-specific behavior (the system uses the leading edge for back; I did not find a source on the trailing edge being "free"); RTL behavior.

## Do other apps use side swipes to switch modes, and what happened when they changed them?

### Takeaway
Evidence found is thin and partly contradictory; no solid source that Instagram removed swipe-to-camera. Instagram's navigation has shifted around swipe gestures, and users reported muscle-memory complaints.

### Cited Findings
- A 2018 UX case study describes the Instagram feed as swipe left → messages, swipe right → camera. — [UX Collective](https://uxdesign.cc/improving-instagram-video-experience-by-adding-gesture-support-f40bf429569c) (as summarized by search; not opened)
- A user report: swiping right lands on a camera-permission screen and gets stuck — shows a swipe-triggered mode can strand people. — [Blind thread](https://www.teamblind.com/post/stuck-after-swiping-right-on-instagram-2ezjydjx) (anecdotal)
- Reports that Instagram's new layout (reels/DMs in tab bar, swipe between tabs) broke years-old "swipe right anywhere to get DMs" muscle memory; one outlet says swipe right from home still reaches camera/upload — sources conflict on current behavior. — [Minter.io](https://minter.io/blog/instagram-launches-new-app-navigation-system-update/), [Online Marketing](https://onlinemarketing.de/social-media-marketing/swipen-auf-instagram-neue-navigation-fuer-kult-app) (search snippets only)
- Instagram retired the Stories swipe-up-for-links gesture in 2021 in favor of link stickers (a visible control replacing a hidden gesture). — [9to5Mac](https://9to5mac.com/2021/08/23/instagram-ditching-swipe-up-gesture-links-will-replace-with-stickers/)

### Inferences
- The only real lessons here: (a) swipe-to-mode gestures get entrenched as muscle memory, and removing/moving them draws complaints; (b) Instagram's swipe-up link gesture was replaced by a visible control — consistent with HIG "not the only way."

### Gaps
- No usable sourced information on Snapchat, Tinder, Twitter/X, Things, or Arc Search swipe-to-mode behavior; I did not verify "Instagram removed swipe-to-camera" (search found no confirmation). Right-screen-edge pan conventions (`UIScreenEdgePanGestureRecognizer` right edge) not sourced.

## Coexisting with horizontal-swipe cards in SwiftUI (direction locking, gesture priority, UIGestureRecognizerRepresentable)

### Takeaway
SwiftUI drag-vs-scroll resolution is fragile, with multiple reports of regressions on iOS 18 and iOS 26; the safest design is to give the mode switch a gesture region that does not overlap the cards, and to arbitrate with a UIKit recognizer if needed.

### Cited Findings
- Common fix: switch a child's drag from `.gesture` to `.simultaneousGesture` to restore scrolling; reason: `.gesture` ordering vs `.simultaneousGesture`. — [Apple Forums 760035](https://developer.apple.com/forums/thread/760035), [Daniel Saidi](https://www.danielsaidi.com/blog/2022/11/16/using-complex-gestures-in-a-scroll-view)
- `simultaneousGesture`/`highPriorityGesture` sometimes have no effect inside ScrollViews; drags starting vertically are captured by the scroll view. — [Apple Forums 655465](https://developer.apple.com/forums/thread/655465)
- iOS 26/Xcode 26 reports: `simultaneousGesture` stopped working inside a ScrollView; scroll/gesture breakage in a chat view that worked on iOS 18. — [Apple Forums 802903](https://developer.apple.com/forums/thread/802903), [794212](https://developer.apple.com/forums/thread/794212)
- Other suggestions: `gesture(_:including:)`, attaching to an overlay, temporarily disabling scrolling. — [DEV Community](https://dev.to/sebastienlato/swiftui-gesture-system-internals-1j6b)

### Inferences
- The existing card swipe (left or right completes) already consumes the horizontal axis over the list. A page-level swipe-left would race the cards' drags whenever it starts on a card; a "swipe on empty space/header only" or a dedicated handle avoids this entirely.
- Directional lock early (axis decided once per drag) is the project's own pattern (`CompletionSwipe.Axis`); a mode swipe would need a higher distance threshold or a start-region restriction to avoid completing a card by accident.

### Gaps
- `UIGestureRecognizerRepresentable`: could not fetch Apple's doc content (only the title came back); I did not verify availability, delegate or failure-requirement API. Treat as unverified. No sourced confirmation of a SwiftUI-level API for requiring a failure relationship with the UIKit nav recognizers.

## Discoverability and alternatives

### Takeaway
Hidden swipes are known to be poorly signified; research on iOS "swipe-revealed hidden widgets" finds they are well-known to many users but lack signifiers. Pair any swipe with a visible control and a teaching moment.

### Cited Findings
- Pong & Malacria's iOS study (28-participant lab study plus online survey): swhidgets are "globally appreciated and relatively well known... although there is still room for improvement"; iOS's existing ones show "lack of signifier." — [HAL](https://hal.archives-ouvertes.fr/hal-02293836), [Lille thesis](https://pepite-depot.univ-lille.fr/LIBRE/EDSPI/2020/50376-2020-Pong.pdf)
- A 2023 Lille thesis tests animated screen transitions to aid discovery of swipe-revealed widgets; results show large between-participant variation. — [Lille thesis 2023](https://pepite-depot.univ-lille.fr/LIBRE/EDMADIS/2023/2023ULILB045.pdf) (snippet)
- Gestures that differ only by movement properties (e.g. horizontal vs vertical swipe) are hard to discover and remember. — [arXiv 1806.06084](https://arxiv.org/pdf/1806.06084)
- Practitioner pieces say gestures stay hidden unless users already know them and explicit animated hints help. — [UX Planet](https://uxplanet.org/how-to-communicate-hidden-gestures-in-mobile-app-e55397f4006b), [Adobe XD blog](https://blog.adobe.com/en/publish/2016/05/19/in-app-gestures-and-mobile-app-user-experience)
- HIG: offer in-app moments to learn custom gestures. — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)

### Inferences
- Reasonable aids: a peeking edge handle/tab on the trailing edge, a one-time coach mark or animated nudge (the app already has a nudging practice card that respects Reduce Motion), and a visible entry button as the primary route.

### Gaps
- NN/g's article could not be fetched (404 at the guessed URL; search surfaced no NN/g page) and I found no Luke Wroblewski source. Reduce Motion specifics for gesture hints not sourced; the HIG's accessibility/motion pages not fetched.

## VoiceOver, Switch Control, Reduce Motion

### Takeaway
VoiceOver reserves swipes (including three-finger scrolling), so custom swipe gestures aren't reachable by VoiceOver users unless exposed as accessibility actions; a visible button is the required equivalent.

### Cited Findings
- HIG: don't assume a specific gesture; people use voice, keyboard, Switch Control. — [HIG: Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures.md)
- VoiceOver users scroll lists with a three-finger swipe; adjustable elements can override the custom-actions gesture; `accessibilityScroll(_:)` can be overridden to map the three-finger swipe to custom paging (with focus caveats). — [Apple Forums 781557](https://developer.apple.com/forums/thread/781557), [Apple Forums 780065](https://developer.apple.com/forums/thread/780065) (search snippets)
- Alternatives to a gesture: `.accessibilityAction(named:)`, `.accessibilityAdjustableAction`, context menus. (Illustrative sketch from the fetch tool, not an Apple page.)

### Inferences
- Add `.accessibilityAction(named: "Open degree mode")` on the dashboard container or ensure the visible button is in the accessibility tree; skip any three-finger or two-finger custom gesture.

### Gaps
- Nothing found on Reduce Motion rules for swipe hints beyond the app's own convention; Switch Control behavior with edge swipes not sourced.
