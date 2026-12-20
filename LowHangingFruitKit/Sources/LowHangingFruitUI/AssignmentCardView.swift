import SwiftUI
import LowHangingFruitKit

/// An active assignment rendered as a saturated Smooth ticket. The fill, the
/// section label, and the compact value all describe when it is due.
///
/// **Completing is a swipe right, not a tap.** Tapping the body used to
/// complete the assignment, which put the app's only destructive-feeling action
/// on its largest, most casually-touched target — a card brushed while scrolling
/// filed real work as done. Tapping now expands the card, and completing takes a
/// deliberate horizontal drag past a threshold.
///
/// **The gesture is written around a bug this file has already caused.** A card
/// once carried a zero-distance drag gesture, which swallowed the enclosing
/// ScrollView's pan and left the list unable to scroll at all (commit
/// `4fab17d`). So the drag here demands 18pt of travel before it engages *and*
/// ignores any drag whose vertical component dominates, which leaves an ordinary
/// scroll to the ScrollView. Expanding is a tap *gesture* rather than a `Button`
/// for a related reason: a Button consumes the whole touch sequence, so the
/// swipe never reached the card and a horizontal drag merely expanded it.
///
/// The calendar button is gone from the collapsed card. It sat permanently in
/// the corner competing with the due date for the same glance, for an action
/// almost nobody takes on any given card; it now lives in the expanded state,
/// which is the moment you have actually asked about this one assignment.
struct AssignmentCardView: View {
    let item: DashItem
    /// Called once the exit animation has finished. This is what takes the card
    /// off the list, so it cannot be called earlier without losing the
    /// animation: the card is gone the moment the list stops holding it.
    let onComplete: () -> Void
    /// Called the instant a swipe is accepted, before any animation starts and
    /// before `onComplete`. This is the place to write the completion down.
    ///
    /// The swipe used to save only when `onComplete` ran, 0.38 seconds after
    /// the finger lifted (0.18 with reduced motion), so a process that ended
    /// inside that window (the phone dying, the app swiped away) lost a
    /// completion the student had just made and been shown (hardening plan
    /// 2026-10-25, B10: UCR-14). A caller that persists here must not also
    /// remove the card here: persisting through the path that rebuilds the
    /// dashboard would take the card off the list at once, and with it the
    /// exit animation. It needs a write that stops at the ledger.
    ///
    /// **Who passes one.** The dashboard's timeline does (`TimelineSectionView`
    /// from `ContentView`, through `DashboardViewModel.commitCompletion` to
    /// `AppState.commitCompletion`). The megaphone sheet's cards
    /// (`AnnouncementFindsView`) do not, so a swipe there still saves when
    /// `onComplete` runs, 0.38 seconds late: UCR-14 is open for that surface.
    ///
    /// Defaulted to nothing, so every construction site that does not pass one
    /// behaves exactly as it did.
    var onCommit: () -> Void = {}
    let onEdit: () -> Void
    /// Called after the student confirms removing their own task
    /// (`item.removal`). Defaulted so previews and every other construction
    /// site, which never offer the button, need not pass one.
    var onRemove: () -> Void = {}
    /// Takes back what facts from the server did to this card
    /// (`AppState.rejectFacts`). Nil, the default, offers no `undo`: the
    /// megaphone's found cards and previews pass none.
    var onUndo: (() -> Void)? = nil
    /// "review and submit" (or "check canvas") on a card with an agent's
    /// draft. Nil offers nothing, so the megaphone and previews show none.
    var onReviewDraft: (() -> Void)? = nil
    /// Called the first time this card is opened while it carries a draft,
    /// which is what marks the draft `seen` on the server.
    var onDraftOpened: (() -> Void)? = nil
    /// The dashboard's own verdict on whether this item is an exam, for when
    /// it knows better than the title does (an exam that arrived from an
    /// announcement or the syllabus under some other name). Nil, the default
    /// for every current call site, leaves the title to decide.
    var isExamOverride: Bool? = nil
    /// Marks the card "NEW" beside its class, for the megaphone sheet's found
    /// list, where a task the student has not seen yet says so. False for every
    /// other caller, so the dashboard's cards draw exactly as before.
    var isNew: Bool = false

    @Environment(\.openURL) private var openURL
    @Environment(\.courseNameOverrides) private var courseNameOverrides
    /// Friends (direction C): nothing unless the dashboard put a context in
    /// the environment, so every other caller draws what it always drew.
    @Environment(\.friendsUI) private var friendsUI

    @State private var confirmingRemoval = false
    @State private var exitOpacity: Double = 1
    @State private var exitOffset: CGFloat = 0
    @State private var exitScale: CGFloat = 1
    @State private var dragX: CGFloat = 0
    @State private var isExpanded = false

    /// A card a server fact created carries the model's whole title, padded
    /// with the when and where. Collapsed, it reads as the name alone; opened,
    /// the full title shows. Display only; the ledger row keeps the fact's
    /// words, and every other row is untouched.
    private var displayTitle: String {
        let title = item.assignment.title
        guard !isExpanded, AppState.isFactRow(item.assignment) else { return title }
        return FactTitle.short(item.assignment.title)
    }
    @State private var isCompleting = false
    @State private var paperScatter = false
    @State private var isArmed = false
    /// Held for one drag; see `CompletionSwipe.Axis`.
    @State private var swipeAxis: CompletionSwipe.Axis = .undecided
    /// True while a drag is live; a cancelled drag never calls `onEnded`, but
    /// this resets, and its change clears `swipeAxis` (R-I1).
    @GestureState private var dragIsLive = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let corner: CGFloat = 18

    /// A compact thumb nudge, rather than the old near-full-card pull. Fast
    /// flicks can complete a little earlier through predicted-end translation.
    private let completeThreshold: CGFloat = 68

    /// Past the threshold the card stops following the finger. Without a cap a
    /// long drag pulls the card off its own row and the reveal behind it reads
    /// as a second, empty card.
    private let maxDrag: CGFloat = 86

    private var dragProgress: CGFloat {
        min(abs(dragX) / completeThreshold, 1)
    }

    // MARK: Exam styling
    //
    // An exam is the only card that leaves the urgency ramp: a soft warm grey
    // with ordinary dark type in light mode and cream type after sunset
    // (`SmoothExamPalette`). Owner's call 2026-11-04: the previous near-black
    // card was the loudest thing on screen; grey sets exams apart from
    // homework without shouting. Everything else about the card is unchanged,
    // so the spine, `DueState` and the caveat logic still say what they always
    // said. The decision is made here and nowhere else: every colour below
    // asks `isExam`, so the dashboard can later set `isExamOverride` and the
    // whole card follows. Reading `smoothInk` directly in any new text on this
    // card would skip the exam palette's secondary and destructive shades,
    // which is the drift this indirection exists to prevent.

    private var isExam: Bool {
        ExamDetection.isExam(title: item.assignment.title, override: isExamOverride)
    }

    /// Titles, the due value, the full date and the card's controls.
    private var primaryTextColor: Color {
        isExam ? .smoothExamText : .smoothInk
    }

    /// The quieter line: caveat, the secondary due value, "adjusted".
    private var secondaryTextColor: Color {
        isExam ? .smoothExamTextSecondary : Color.smoothInk.opacity(0.68)
    }

    private func courseCodeColor(now: Date) -> Color {
        isExam ? .smoothExamTextSecondary : smoothTaskTextAccent(item.due, now: now)
    }

    private func cardFill(now: Date) -> Color {
        isExam ? .smoothExamFill : smoothTaskFill(item.due, now: now)
    }

    var body: some View {
        let now = Date()
        let state = item.state(now: now)

        return ZStack(alignment: .leading) {
            card(now: now)
                .offset(x: dragX)
                // The card only lifts enough to separate from the page. The
                // prior stretch/rotation treatment made a routine action feel
                // rubbery and fought the quiet paper language of the dashboard.
                .scaleEffect(exitScale * (1 - (0.003 * dragProgress)))
                .offset(y: -1.5 * dragProgress)
                .shadow(
                    color: Color.smoothInk.opacity(Double(dragProgress) * 0.08),
                    radius: 2 + (4 * dragProgress),
                    x: 0,
                    y: 2 + (2 * dragProgress)
                )
        }
        .opacity(exitOpacity)
        .offset(y: exitOffset)
        .overlay(alignment: .leading) {
            if isCompleting && !reduceMotion {
                completionScatterView
                    .padding(.leading, 24)
                    .allowsHitTesting(false)
            }
        }
        // Simultaneous, not `.gesture`: the ScrollView must always get the
        // touch too, or a scroll that starts on a card dies (CompletionSwipe.Axis).
        .simultaneousGesture(completeDrag(state: state))
        .onChange(of: dragIsLive) { _, live in
            if !live { swipeAxis = .undecided }
        }
        // Swipe is invisible to VoiceOver, so completing needs a spoken action
        // of its own. Without this the feature would simply not exist for
        // anyone navigating by rotor.
        .accessibilityAction(named: "mark complete") { triggerComplete(state: state) }
    }

    // MARK: The card

    private func card(now: Date) -> some View {
        // Deliberately a tap gesture, not a Button. A Button consumes the
        // touch sequence, so the swipe below never reached the card.
        VStack(alignment: .leading, spacing: 0) {
            content(now: now)
            if isExpanded { expandedDetail(now: now) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                isExpanded.toggle()
            }
            lhfHapticLight()
            if isExpanded, let draft = item.agentDraft, draft.isUnseen { onDraftOpened?() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(isExpanded ? "double tap to collapse" : "double tap for details")
        .background {
            cardFill(now: now)
        }
        .accessibilityValue(
            [item.showsNothingToSubmit ? "nothing to submit" : nil, item.sourceText]
                .compactMap { $0 }.joined(separator: ", ")
        )
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private func content(now: Date) -> some View {
        let value = smoothDueValue(item.due, now: now)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                // Bold: the course is how you find your way around this list.
                // Scanning for "the CIS one" is the actual reading pattern, and
                // at 9pt regular it was the faintest thing on the card.
                //
                // Readings/events used to carry a small book glyph here (a
                // second, separate way of saying "nothing to turn in") until
                // the owner's device pass found it and the caveat below
                // stating the same fact for two different reasons — one icon
                // vocabulary, one text vocabulary, for one idea. The caveat
                // is now the single marker (see `DashItem.showsNothingToSubmit`);
                // this row is back to being plain course-code text.
                HStack(spacing: 6) {
                    if friendsUI.isOn {
                        friendsCodeButton(now: now)
                    } else {
                        Text(item.assignment.displayCourse(overrides: courseNameOverrides).uppercased())
                            .font(.lhfCourseCode(10))
                            .tracking(Font.courseCodeTracking)
                            .foregroundStyle(courseCodeColor(now: now))
                    }
                    if isNew {
                        // The header badge's own tomato, so "unread" is one
                        // colour across the app; its type is the paper colour
                        // on the fill, as there, which holds on the exam
                        // card's inverted ground too.
                        Text("NEW")
                            .font(.lhfMono(8, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(Color.smoothPaper)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.smoothTomato))
                    }
                }

                Text(displayTitle)
                    .font(.lhfAssignmentTitle(20))
                    .foregroundStyle(primaryTextColor)
                    .lineLimit(isExpanded ? nil : 1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: isExpanded)

                // One small line under the title for the item's status
                // (`DashItem.caveatText`: cancelled / moved / changed). Where
                // the card came from ("from ed", "from syllabus", "from
                // announcements") moved into the opened card on 2026-11-06 at
                // the owner's call (`DashItem.sourceText`, in
                // `expandedDetail`), to keep collapsed cards one height.
                // "Nothing to submit" is not a line here either: it reads
                // "in class" under the due value (`secondaryLabel`), where
                // "late" sits. VoiceOver hears "nothing to submit", and the
                // source, through the card's accessibility value.
                //
                // The agent's chip ("drafted by claude", or "submitted by you
                // · drafted by claude" in prev) rides the same line in grape,
                // the agent's colour (the ask accent), so the one thing to act
                // on is found without opening the card. On the exam card's
                // inverted ground it keeps the secondary colour, which is the
                // one that reads there.
                if item.caveatText != nil {
                    caveatLine
                        .font(.lhfSecondary(9, weight: .semibold))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            // The due date is the one thing this card exists to tell you, and
            // it used to be 11pt beside a calendar glyph of equal weight. With
            // the glyph gone it takes the corner outright.
            VStack(alignment: .trailing, spacing: 3) {
                Text(value.primary)
                    .font(.lhfMono(18, weight: .medium))
                    .foregroundStyle(primaryTextColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let secondary = value.secondaryLabel(
                    nothingToSubmit: item.nothingToSubmitLabel
                ) {
                    Text(secondary)
                        .font(.lhfMono(8.5, weight: .semibold))
                        .foregroundStyle(secondaryTextColor)
                }
                // A fact moved the date: the old one stays, small and struck
                // through, so the change is visible and not just trusted.
                if let from = item.fact?.movedFrom, item.dueOverride == nil {
                    Text(from.formatted(.dateTime.month(.abbreviated).day()).lowercased())
                        .font(.lhfMono(8.5))
                        .strikethrough()
                        .foregroundStyle(secondaryTextColor)
                        .accessibilityLabel("was \(fullDueText(from))")
                }
                if item.dueOverride != nil {
                    Text("adjusted")
                        .font(.lhfMono(8.5))
                        .foregroundStyle(secondaryTextColor)
                }
            }
            // One element that says it is the due time, instead of a bare
            // "Tue" / "5h" / "late" read as three unrelated fragments.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(dueAccessibilityLabel(item.due, adjusted: item.dueOverride != nil, now: now))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Expanded

    // MARK: Friends (direction C, `docs/friends-ui/BUILD_SPEC_C.md`)

    /// "maya, jordan are in this class", or when nobody is in it now "maya took
    /// this with your professor", from the precomputed index.
    private var friendsLine: String? {
        friendsUI.index.cardLine(for: item.assignment.course)
    }

    /// The class code with "· n" after it, a button that opens the class
    /// sheet. A `Button`, like "edit date", so the touch is claimed here and
    /// the card's own open/close tap and swipe are untouched.
    private func friendsCodeButton(now: Date) -> some View {
        let count = friendsUI.index.hintCount(for: item.assignment.course)
        let code = item.assignment.displayCourse(overrides: courseNameOverrides).uppercased()
        return Button { friendsUI.openClass(item.assignment.course, .here) } label: {
            HStack(spacing: 5) {
                Text(code)
                    .font(.lhfCourseCode(10))
                    .tracking(Font.courseCodeTracking)
                    .foregroundStyle(courseCodeColor(now: now))
                if let hint = FriendsCopy.cardHint(count: count) {
                    Text(hint)
                        .font(.lhfCourseCode(10))
                        .tracking(Font.courseCodeTracking)
                        .foregroundStyle(secondaryTextColor)
                }
            }
            .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel([code, count > 0 ? FriendsCopy.friendsInClass(count) : nil]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("opens this class")
    }

    /// Shown only once the card is opened. This is where the calendar went: at
    /// this point the student has singled this assignment out, so a date control
    /// is what they are most likely to want and costs nothing when collapsed.
    private func expandedDetail(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(fullDueText(item.due))
                    .font(.lhfAssignmentTitle(12.5))
                    .foregroundStyle(primaryTextColor)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                if let onUndo, let fact = item.fact, !fact.factIDs.isEmpty {
                    Button { onUndo() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 12, weight: .medium))
                            Text("undo")
                                .font(.lhfAssignmentTitle(12))
                        }
                        .foregroundStyle(primaryTextColor)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("undo this change")
                }

                Button { onEdit() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 12, weight: .medium))
                        Text("edit date")
                            .font(.lhfAssignmentTitle(12))
                    }
                    .foregroundStyle(primaryTextColor)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("edit due date")
            }
            .padding(.top, 10)

            if friendsUI.isOn, let friendsLine {
                Button { friendsUI.openClass(item.assignment.course, .here) } label: {
                    Text(friendsLine)
                        .font(.lhfSans(13, weight: .medium))
                        .foregroundStyle(Color.smoothCobaltInk)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .accessibilityLabel(friendsLine)
                .accessibilityHint("opens this class")
            }

            if let source = item.sourceText {
                Text(source)
                    .font(.lhfSecondary(9, weight: .semibold))
                    .foregroundStyle(secondaryTextColor)
                    .padding(.top, 4)
            }

            if let rooms = item.roomText {
                Text(rooms)
                    .font(.lhfSecondary(9, weight: .semibold))
                    .foregroundStyle(secondaryTextColor)
                    .padding(.top, 2)
            }

            if let draft = item.agentDraft, let onReviewDraft {
                agentDraftRow(draft, onReview: onReviewDraft)
            }

            // Facts that changed this card: the instructor's own words, one
            // line each, opening the post they came from where it is known.
            // The details are the same `Link` shape as the source links
            // below, for the same reason (a bare gesture would collapse the
            // card on its way out).
            if let fact = item.fact {
                ForEach(fact.details) { detail in
                    factDetailRow(detail)
                }
            }

            // One link per page this item came from (`Assignment.sourceLinks`:
            // zero for manual work, two for a Canvas+Gradescope pair). A
            // `Link`, not a tap gesture, for the same reason "edit date" is a
            // `Button`: a control that is a view of its own claims the touch
            // before the card's expand/collapse tap above it does, and a drag
            // that begins on it is still the card's swipe. A bare gesture
            // here would collapse the card on its way to Safari. The 44pt
            // floor is on the height only, so the target stays as wide as its
            // words and the empty space beside it still collapses the card.
            ForEach(item.assignment.sourceLinks) { link in
                Link(destination: link.url) {
                    HStack(spacing: 5) {
                        Text(link.label)
                            .font(.lhfAssignmentTitle(12))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .medium))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(primaryTextColor)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .environment(\.openURL, link.label == SourceLink.canvasLabel ? CanvasAppLink.action : openURL)
                .accessibilityHint("opens the original page")
            }

            // Only on the student's own work (`OwnTaskRemoval`): "delete" on a
            // one-off task, "stop repeating" on an occurrence of a recurring
            // one. A `Button` with a 44pt-tall target for the same reason as
            // the controls above, and the dialog is attached to it so a
            // confirmation on iPad and Mac anchors to the button. Tapping it
            // only asks; the task goes once the destructive choice is made.
            if let removal = item.removal {
                Button { confirmingRemoval = true } label: {
                    Text(removal.buttonLabel)
                        .font(.lhfAssignmentTitle(12))
                        .foregroundStyle(isExam ? Color.smoothExamDestructive : Color.smoothTomatoInk)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(removal.accessibilityLabel)
                .confirmationDialog(
                    removal.confirmationTitle,
                    isPresented: $confirmingRemoval,
                    titleVisibility: .visible
                ) {
                    Button(removal.confirmLabel, role: .destructive) { onRemove() }
                    Button(OwnTaskRemoval.cancelLabel, role: .cancel) {}
                }
            }

            // No "nothing to submit" text here: "in class" under the due
            // value already says it, and repeating it would make the card
            // taller.
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var caveatLine: Text {
        let chipColor = isExam ? secondaryTextColor : Color.smoothGrapeInk
        let facts = item.factCaveatText.map { Text($0).foregroundStyle(secondaryTextColor) }
        let chip = item.agentChipText.map { Text($0).foregroundStyle(chipColor) }
        switch (facts, chip) {
        case let (f?, c?): return f + Text(" \u{00B7} ").foregroundStyle(secondaryTextColor) + c
        case let (f?, nil): return f
        case let (nil, c?): return c
        case (nil, nil): return Text("")
        }
    }

    /// The agent's draft in the opened card: a few lines of it, then the one
    /// button. A `Button` for the same reason as "edit date": a control of
    /// its own claims the touch before the card's collapse tap does.
    private func agentDraftRow(_ draft: AgentDraftDisplay, onReview: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let preview = draft.preview {
                Text(preview)
                    .font(.lhfSecondary(12))
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Drawn like "edit date" and "undo": a glyph, then the words.
            Button { onReview() } label: {
                HStack(spacing: 5) {
                    Image(systemName: draft.checkCanvas ? "questionmark.circle" : "paperplane")
                        .font(.system(size: 12, weight: .medium))
                        .accessibilityHidden(true)
                    Text(draft.checkCanvas ? AgentConnectionCopy.checkCanvas : AgentConnectionCopy.reviewAndSubmit)
                        .font(.lhfAssignmentTitle(12))
                }
                .foregroundStyle(primaryTextColor)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 6)
    }

    @ViewBuilder
    private func factDetailRow(_ detail: FactItemDisplay.Detail) -> some View {
        if !detail.text.isEmpty {
            let line = HStack(spacing: 5) {
                Text(detail.text)
                    .font(.lhfSecondary(12))
                    .foregroundStyle(secondaryTextColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if detail.postURL != nil {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(secondaryTextColor)
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, 6)
            .contentShape(Rectangle())
            if let url = detail.postURL {
                Link(destination: url) { line }
                    .buttonStyle(.plain)
                    .environment(\.openURL, CanvasAppLink.action)
                    .accessibilityHint("opens the original page")
            } else {
                line
            }
        }
    }

    private func fullDueText(_ due: Date?) -> String {
        guard let due else { return "no due date" }
        // An exam the app found with a date and no time is stored at the end
        // of its day, the way every all-day entry is (`AllDayDueMoment`), and
        // reading that back as "11:59 pm" would state a time nobody wrote. Only
        // for a found exam (`isExamOverride`): a feed entry keeps the text it
        // has always had, and a time the student set themselves is not the
        // marker (it ends in :00).
        let hidesTime = isExamOverride == true && AllDayDueMoment.isEndOfDay(due)
        return due.formatted(date: .complete, time: hidesTime ? .omitted : .shortened).lowercased()
    }

    // MARK: Swipe to complete

    private func completeDrag(state: DueState) -> some Gesture {
        DragGesture(minimumDistance: 18, coordinateSpace: .local)
            .updating($dragIsLive) { _, live, _ in live = true }
            .onChanged { value in
                // Vertical intent belongs to the ScrollView, for the whole
                // drag: decided once, so a scroll that drifts sideways never
                // starts moving the card while the list moves under it.
                if swipeAxis == .undecided {
                    swipeAxis = CompletionSwipe.axis(
                        width: value.translation.width,
                        height: value.translation.height
                    )
                }
                guard swipeAxis == .horizontal else { return }
                let nextDrag = min(max(-maxDrag, value.translation.width), maxDrag)
                let nextArmed = abs(nextDrag) >= completeThreshold
                if nextArmed && !isArmed { lhfHapticLight() }
                isArmed = nextArmed
                dragX = nextDrag
            }
            .onEnded { value in
                let wasHorizontal = swipeAxis == .horizontal
                swipeAxis = .undecided
                guard wasHorizontal else { return }
                // Either direction clears a card (owner's rule, 2026-11-12);
                // the thresholds live in `CompletionSwipe.acceptsCompletion`.
                if CompletionSwipe.acceptsCompletion(
                    horizontal: value.translation.width,
                    vertical: value.translation.height,
                    predicted: value.predictedEndTranslation.width
                ) {
                    triggerComplete(state: state)
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                        dragX = 0
                        isArmed = false
                    }
                }
            }
    }

    private func triggerComplete(state: DueState) {
        guard !isCompleting else { return }
        isCompleting = true
        // The exit continues the way the card was pulled.
        let side: CGFloat = dragX < 0 ? -1 : 1
        // Save first, then animate: the completion is recorded before the card
        // starts to leave, not when it has finished leaving (`onCommit`). Kept
        // above both animation branches below so neither can run without it.
        onCommit()
        lhfHaptic(for: state)

        if reduceMotion {
            withAnimation(.easeOut(duration: 0.18)) {
                dragX = side * maxDrag
                exitOpacity = 0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { onComplete() }
            return
        }

        // One clean beat: let the card settle after the swipe, release a few
        // pieces of the same paper used by the empty state, and make room for
        // the next assignment. There is no label or confirmation icon.
        withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
            dragX = side * (completeThreshold + 3)
            exitScale = 1.006
        }
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                paperScatter = true
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            withAnimation(.easeOut(duration: 0.22)) {
                dragX = side * (completeThreshold + 6)
                exitScale = 0.94
                exitOffset = -6
                exitOpacity = 0
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { onComplete() }
    }

    /// Six small, geometric paper pieces echo the empty-dashboard celebration
    /// without replaying its full confetti moment for every assignment.
    private var completionScatterView: some View {
        ZStack {
            ForEach(Array(Self.scatterPieces.enumerated()), id: \.offset) { index, piece in
                CompletionPaperPiece(shape: piece.shape)
                    .foregroundStyle(piece.color)
                    .offset(paperScatter ? piece.destination : .zero)
                    .rotationEffect(.degrees(paperScatter ? piece.rotation : 0))
                    .scaleEffect(paperScatter ? 1 : 0.2)
                    .opacity(paperScatter ? 0 : piece.opacity)
                    .animation(
                        .easeOut(duration: 0.32).delay(Double(index) * 0.014),
                        value: paperScatter
                    )
            }
        }
    }

    private static let scatterPieces: [CompletionPaper] = [
        .init(destination: .init(width: -13, height: -24), rotation: -38, color: .smoothTomato, shape: .ticket, opacity: 0.9),
        .init(destination: .init(width: 9, height: -31), rotation: 44, color: .smoothMarigold, shape: .dash, opacity: 0.86),
        .init(destination: .init(width: 29, height: -17), rotation: -28, color: .smoothCobalt, shape: .dot, opacity: 0.82),
        .init(destination: .init(width: 31, height: 12), rotation: 52, color: .smoothTeal, shape: .ticket, opacity: 0.88),
        .init(destination: .init(width: 6, height: 28), rotation: -48, color: .smoothGrape, shape: .dash, opacity: 0.82),
        .init(destination: .init(width: -18, height: 20), rotation: 30, color: .smoothLemon, shape: .dot, opacity: 0.86),
    ]
}

private struct CompletionPaper {
    enum Shape { case ticket, dash, dot }
    let destination: CGSize
    let rotation: Double
    let color: Color
    let shape: Shape
    let opacity: Double
}

private struct CompletionPaperPiece: View {
    let shape: CompletionPaper.Shape

    var body: some View {
        Group {
            switch shape {
            case .ticket:
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .frame(width: 10, height: 6)
            case .dash:
                Capsule().frame(width: 10, height: 3)
            case .dot:
                Circle().frame(width: 5, height: 5)
            }
        }
    }
}

#if DEBUG
#Preview("Active cards") {
    ScrollView {
        VStack(spacing: 12) {
            ForEach(SampleData.items().filter { !$0.isCompleted }) { item in
                AssignmentCardView(item: item, onComplete: {}, onEdit: {})
            }
        }
        .padding(16)
    }
    .background(Color.v2Bg)
}
#endif
