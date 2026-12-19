import SwiftUI
import WebKit
import LowHangingFruitKit
import os
#if os(iOS)
import UIKit
#endif

/// First-run welcome flow. Blocks the dashboard until Canvas is connected. The
/// Canvas calendar feed URL is captured automatically from the logged-in
/// session — the user never pastes it.
///
/// Styled to match the LHF redesign (greige surface, white cards, serif
/// wordmark). Logins are presented inline (the view swaps to the WebView).
///
/// **This used to be one long scrolling checklist** — a single screen with a
/// name field and four cards ("Connect Canvas", "Connect Gradescope", "Choose
/// your classes", a per-course reminder walk) that each opened a full-screen
/// pane and, on completion or cancel, dropped the student straight back on
/// the same checklist. That hub-and-spoke shape read as a chore list rather
/// than a walk: everything was visible at once, nothing signaled how far
/// along you were, and "Connect Gradescope" sat at the same visual weight as
/// the one connection that actually matters, so an optional step could look
/// exactly as urgent as the required one. It is now a straight line — one
/// step, one screen, one ask instead of a checklist a student re-reads after
/// every pane. The first setup screen now asks for the student's institution,
/// then opens that institution's Canvas sign-in. If
/// a future change needs the old "see everything, do it in any order" shape
/// back, that is a deliberate reversion, not a bug fix — write down why,
/// the way this comment does.
struct OnboardingView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The notification step reads and writes the exact same global lead-time
    /// settings Settings → Reminders and Profile → Notifications do,
    /// which means it has to be the *same instance* those screens will later
    /// see — `NotificationScheduler`'s published properties are loaded from
    /// `UserDefaults.lhf` once, at `init`, and never re-read afterward,
    /// so a scheduler this view constructed for itself would go stale the
    /// moment `RootCore` handed `ContentView` its own separate instance at
    /// the onboarding → dashboard handoff, and Profile would show whatever
    /// was on disk *before* this step ran rather than what the student just
    /// chose. So this is `@EnvironmentObject`, supplied by the same
    /// `RootCore` that owns the one scheduler for the rest of the app's
    /// lifetime (see `RootView.swift`), not a locally-owned `@StateObject`.
    @EnvironmentObject var scheduler: NotificationScheduler
    /// Set while the calendar block's system prompt or sign-in is up.
    @State private var calendarConnecting = false
    @State private var phase: Phase = .schoolSelection
    @State private var canvasConnectionNotice: String?
    @State private var isKeyboardVisible = false
    @State private var showsCompletionGuide = false
    @State private var showsCanvasConfirmation = false
    @State private var completionGuideReady = false
    /// The lesson's cards, picked once when the lesson opens from the
    /// assignments the first sync fetched, so they cannot change under the
    /// student's finger while the lesson is on screen.
    @State private var practiceItems: [DashItem] = []
    /// The school the student tapped while a different one was already
    /// chosen, held here until they answer the "switch school?" dialog.
    /// `CanvasInstallation` is `Identifiable`, but the dialog is driven by a
    /// plain Bool plus this stored value so cancelling can simply drop it.
    @State private var pendingInstallation: CanvasInstallation?
    @State private var showSwitchSchoolConfirmation = false

    /// One case per screen in the linear walk, plus the per-course walk that
    /// can follow it. Order here is the order a student walks them in; there
    /// is no case for "the hub" any more; see this type's doc comment for
    /// what used to live there.
    /// Internal rather than private so `ReconnectPaneTests` can pin
    /// `initialPhase(for:hasChosenSchool:)`.
    enum Phase: Hashable {
        case schoolSelection
        case canvasLogin
        case canvasConnected
        case gradescopeChoice
        case gradescopeLogin
        case reminders
    }

    /// Where the walk starts. A pure rule so it can be tested.
    ///
    /// A Canvas **reconnect** (`.canvas`) for a student who has already picked
    /// a school starts at that school's login, not at the picker. The picker
    /// is not harmless: choosing any school other than the current one calls
    /// `AppState.selectCanvasInstallation`, which runs `disconnectCanvas()`
    /// and with it deletes the saved PennKey password, the cookies and Duo's
    /// remember-device trust (`docs/SIGNOUT_INVESTIGATION.md`, H6). A student
    /// who only wanted to sign back in must not be one stray tap from that.
    /// The picker stays reachable through the login pane's explicit back
    /// action. A first run (no school chosen yet) still starts at the picker,
    /// and `.full` always does, since it is the whole walk.
    ///
    /// `nonisolated` for the same reason as `GradeCourseCardView.decidedText`
    /// (CLAUDE.md, Swift 6 trap): a static on a `View` is main-actor
    /// isolated otherwise, and tests call this off the main actor.
    nonisolated static func initialPhase(
        for destination: AppState.OnboardingDestination,
        hasChosenSchool: Bool
    ) -> Phase {
        switch destination {
        case .gradescope:
            return .gradescopeLogin
        case .canvas:
            return hasChosenSchool ? .canvasLogin : .schoolSelection
        case .full:
            return .schoolSelection
        }
    }

    /// Whether picking `picked` must be confirmed first. Switching to a
    /// different school after one was already chosen runs
    /// `AppState.selectCanvasInstallation` -> `disconnectCanvas()`, which
    /// deletes the saved PennKey password, the cookies and Duo's trust, and
    /// the picker is one back-chevron from the reconnect login pane, so a
    /// stray tap must not do that silently. Re-picking the current school is a
    /// no-op in AppState and needs no question; a first run (nothing chosen
    /// yet) has nothing to lose.
    ///
    /// `nonisolated` for the same reason as `initialPhase` above.
    nonisolated static func needsSwitchConfirmation(
        picked: CanvasInstallation,
        current: CanvasInstallation,
        hasChosenSchool: Bool
    ) -> Bool {
        hasChosenSchool && picked != current
    }

    /// The body text of the "switch school?" dialog. The school name is the
    /// public institution name, never a URL or credential.
    nonisolated static func switchSchoolMessage(currentSchoolName: String) -> String {
        "this signs you out of \(currentSchoolName) and forgets your saved password and duo trust."
    }

    /// `hasChosenSchool` is `AppState.hasChosenCanvasInstallation`, passed by
    /// `RootView`; it defaults to false (a first run) so no caller has to
    /// read defaults from inside a view initializer.
    init(
        destination: AppState.OnboardingDestination = .full,
        hasChosenSchool: Bool = false
    ) {
        #if DEBUG
        let initialPhase: Phase = ProcessInfo.processInfo.arguments.contains("-LHFRemindersOnboardingHarness")
            ? .reminders
            : Self.initialPhase(for: destination, hasChosenSchool: hasChosenSchool)
        #else
        let initialPhase: Phase = Self.initialPhase(for: destination, hasChosenSchool: hasChosenSchool)
        #endif
        _phase = State(initialValue: initialPhase)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-LHFCompletionGuideHarness") {
            _showsCompletionGuide = State(initialValue: true)
            _completionGuideReady = State(initialValue: true)
            _practiceItems = State(initialValue: PracticeCards.items(from: [], now: Date()))
        }
        #endif
    }

    var body: some View {
        ZStack {
            stepContent
                .id(phase)
                .transition(.opacity)
                .allowsHitTesting(!showsCompletionGuide && !showsCanvasConfirmation)
                .accessibilityHidden(showsCompletionGuide || showsCanvasConfirmation)
            if showsCanvasConfirmation {
                connectedStep(step: 1, message: "Canvas connected",
                              detail: "Disconnect at any time in Settings",
                              isReady: false, onBack: nil, onContinue: {})
            }
            if showsCompletionGuide {
                CanvasCompletionGuide(items: practiceItems, isReady: completionGuideReady, notice: canvasConnectionNotice) {
                    guard completionGuideReady else { return }
                    showsCompletionGuide = false
                    advancePastCanvasStep()
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: phase)
        #if os(iOS)
        // Keyboard notifications cover both native search/address fields and
        // Canvas's web login fields. Removing the whole inset also frees its
        // padding, rather than leaving an empty panel above the keyboard.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardVisible = false
        }
        #endif
            // The walk has to declare that it fills. `RootCore` hosts this
            // inside a `ZStack` — it shares that stack with the splash — and a
            // ZStack centres any child that reports back a smaller size than
            // the proposal it was handed. Several steps embed login panes whose
            // content is intrinsically sized rather than expanding, so without
            // this the entire step, chrome included, floats vertically centred
            // while its `.ignoresSafeArea()` background still paints
            // full-bleed. That combination is deceptive: the screen looks like
            // a correctly coloured full-screen view with a third of its top
            // mysteriously empty and the back chevron and progress dots
            // stranded partway down, rather than like a view that is simply
            // too short. Two earlier fixes went hunting inside the panes for
            // the missing height; the height was never missing, the step just
            // never claimed it.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .confirmationDialog("switch school?",
                                isPresented: $showSwitchSchoolConfirmation,
                                titleVisibility: .visible) {
                Button("switch", role: .destructive) {
                    confirmSchoolSwitch()
                }
                Button("cancel", role: .cancel) {
                    pendingInstallation = nil
                }
            } message: {
                Text(Self.switchSchoolMessage(currentSchoolName: state.canvasInstallation.name))
            }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch phase {
        case .schoolSelection:
            schoolSelectionStep
        case .canvasLogin:
            canvasStep
        case .canvasConnected:
            connectedStep(step: 1, message: "Canvas connected",
                          detail: "Disconnect at any time in Settings",
                          notice: canvasConnectionNotice, onBack: nil,
                          onContinue: beginCanvasWalkthrough)
        case .gradescopeChoice:
            gradescopeChoiceStep
        case .gradescopeLogin:
            gradescopeStep
        case .reminders:
            remindersStep
        }
    }

    /// The class list is deliberately not part of first-run setup. Canvas can
    /// still be filling it in when this screen appears, so asking the student
    /// to curate that partial snapshot makes missing classes look intentional.
    /// Class visibility and per-course reminders remain available in Settings
    /// once the first sync has had time to settle.
    private func finishOnboarding() {
        OnboardingCourseSetup.markCompleted()
        if reduceMotion {
            state.completeOnboarding()
        } else {
            withAnimation(.easeInOut(duration: 0.24)) {
                state.completeOnboarding()
            }
        }
    }

    // MARK: - Connect Canvas (required, not skippable)

    private var schoolSelectionStep: some View {
        VStack(spacing: 0) {
            if state.isReconnecting { topBar(onBack: nil) }
            SchoolSelectionView { school in
                lhfHapticLight()
                chooseSchool(school)
            }
        }
        // The reviewer's door lives on this pane only (owner, 2026-10-30): a
        // student at the real Canvas login should see nothing but the login.
        // App Review depends on it (2.1(a) rejection, `c999c38`); keep it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !(state.isReconnecting || state.hasCompletedOnboarding) {
                previewFooter
            }
        }
    }

    /// The one path from the picker (a listed school or a typed address) to
    /// `selectCanvasInstallation`. A different school than the current one,
    /// after a school was already chosen, goes through the confirmation
    /// dialog first; everything else proceeds as before.
    private func chooseSchool(_ installation: CanvasInstallation) {
        if Self.needsSwitchConfirmation(picked: installation,
                                        current: state.canvasInstallation,
                                        hasChosenSchool: state.hasChosenCanvasInstallation) {
            pendingInstallation = installation
            showSwitchSchoolConfirmation = true
            return
        }
        state.selectCanvasInstallation(installation)
        phase = .canvasLogin
    }

    /// The destructive answer to the dialog: take the stored pick and do
    /// what `chooseSchool` would have done without the question.
    private func confirmSchoolSwitch() {
        guard let installation = pendingInstallation else { return }
        pendingInstallation = nil
        state.selectCanvasInstallation(installation)
        phase = .canvasLogin
    }

    /// The login pane stays mounted until verified connection and credential saving
    /// finish. Confirmation is a separate phase, not a reaction to partial state.
    private var canvasStep: some View {
        CanvasLoginPane(
            installation: state.canvasInstallation,
            onConnected: canvasConnected,
            onSyncStarted: {
                canvasConnectionNotice = nil
                completionGuideReady = false
                showsCanvasConfirmation = true
            },
            onConnectionFailed: { showsCompletionGuide = false; showsCanvasConfirmation = false }
        )
            .environmentObject(state)
            .safeAreaInset(edge: .top, spacing: 0) {
                loginHeader(
                    title: "Sign in to \(state.canvasInstallation.name)",
                    onBack: { if !state.isCanvasDiscoveryLoading { phase = .schoolSelection } }
                )
            }
            .background(Color.v2Bg.ignoresSafeArea())
    }

    /// Same door as `IntroView.previewLink`, on the screen a reviewer
    /// actually lands on after skipping the intro.
    @ViewBuilder
    private var previewFooter: some View {
        if !isKeyboardVisible {
            HStack {
                Spacer()
                Button {
                    lhfHapticLight()
                    state.enterPreviewMode()
                } label: {
                    Text("Preview")
                        .font(.lhfSans(14, weight: .semibold))
                        .foregroundStyle(Color.v2Ink)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .background(Color.v2ToggleBg, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Preview")
                .accessibilityHint("Explore a demo dashboard without logging in")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(Color.v2Bg)
        }
    }

    /// Only the current login can advance to connection confirmation.
    nonisolated static func acceptsCanvasConnection(in phase: Phase, alreadyReady: Bool) -> Bool {
        phase == .canvasLogin && !alreadyReady
    }

    private func canvasConnected(_ notice: String?) {
        guard Self.acceptsCanvasConnection(in: phase, alreadyReady: completionGuideReady) else { return }
        canvasConnectionNotice = notice
        completionGuideReady = true
        phase = .canvasConnected
        showsCanvasConfirmation = false
    }

    private func beginCanvasWalkthrough() {
        if state.onboardingDestination == .full {
            practiceItems = PracticeCards.items(from: state.canvasItems, now: Date())
            showsCompletionGuide = true
            // A student who just did the practice lesson has been taught the
            // swipe, so the one-time overdue lesson never shows on a fresh install.
            OverdueSwipeLessonStore().markShown()
        } else {
            advancePastCanvasStep()
        }
    }

    private func advancePastCanvasStep() {
        if state.onboardingDestination == .canvas {
            state.completeOnboarding()
        } else {
            phase = .gradescopeChoice
        }
    }

    // MARK: - Step 2: Connect Gradescope (optional, skippable)

    @ViewBuilder
    private var gradescopeChoiceStep: some View {
        if state.isGradescopeConnected && !state.gradescopeNeedsReauth {
            gradescopeStep
        } else {
            gradescopeInvitation
        }
    }

    private var gradescopeInvitation: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 24) {
                    Text("Do you use Gradescope?")
                        .font(.lhfSerif(34))
                        .foregroundStyle(Color.v2Ink)
                        .multilineTextAlignment(.center)
                    Spacer(minLength: 48)
                    // The dots sit 14 above the first button, as on the
                    // other footers; the outer stack spaces by 24.
                    VStack(spacing: 14) {
                        progressDots(current: 2)
                        Button(action: gradescopeSkipped) {
                            Text("Continue with Canvas only")
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(Color.v2Ink, in: Capsule())
                        }
                        .foregroundStyle(Color.v2ToggleActiveTx)
                    }
                    Button { phase = .gradescopeLogin } label: {
                        Text("Add Gradescope")
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color.v2Card, in: Capsule())
                    }
                    .foregroundStyle(Color.v2Ink)
                }
                .font(.headline)
                .multilineTextAlignment(.center)
                .buttonStyle(.plain)
                .frame(minHeight: max(0, geometry.size.height - max(48, geometry.size.height * 0.2) - 48))
                .padding(.horizontal, 24)
                .padding(.top, max(48, geometry.size.height * 0.2))
                .padding(.bottom, 48)
            }
        }
        .background(Color.v2Bg.ignoresSafeArea())
    }

    @ViewBuilder
    private var gradescopeStep: some View {
        // `!state.gradescopeNeedsReauth`: a connected Gradescope whose server
        // stopped recognising this phone (`GradescopeReauthRule`) still has
        // `isGradescopeConnected` true on purpose (its rows, cookies and
        // syncing carry on), and the "reconnect gradescope" banner opens this
        // step as a cover. Without the second half that cover showed
        // "gradescope is connected." and a continue button, a dead end that
        // could never clear the verdict. First-time connect and a disconnected
        // Gradescope are unchanged.
        if state.isGradescopeConnected && !state.gradescopeNeedsReauth {
            connectedStep(
                step: 2,
                message: "gradescope is connected.",
                onBack: { phase = .gradescopeChoice },
                onContinue: gradescopeConnected
            )
        } else {
            GradescopeLoginPane(
                onConnected: gradescopeConnected
            )
            .environmentObject(state)
            .safeAreaInset(edge: .top, spacing: 0) {
                loginHeader(
                    title: "Connect Gradescope",
                    skip: (label: "Skip", action: gradescopeSkipped)
                )
            }
            .background(Color.v2Bg.ignoresSafeArea())
        }
    }

    private func gradescopeConnected() {
        if state.onboardingDestination == .gradescope {
            state.completeOnboarding()
        } else {
            phase = .reminders
        }
    }

    private func gradescopeSkipped() {
        if state.onboardingDestination == .gradescope {
            state.completeOnboarding()
        } else {
            phase = .reminders
        }
    }

    // MARK: - Step 3: pick notifications (optional, always reachable forward)

    /// Writes directly into the shared scheduler used by Settings and
    /// Profile, so onboarding never creates a second notification preference.
    private var remindersStep: some View {
        VStack(spacing: 0) {
            topBar(onBack: { phase = .gradescopeChoice })

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    remindersHeadline
                    leadTimeSection
                    notificationExtrasSection
                    sweeperSection
                    calendarSection
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
            }

            remindersFooter
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.v2Bg.ignoresSafeArea())
    }

    private var remindersHeadline: some View {
        Text("Pick your notifications")
            .font(.lhfSerif(34))
            .foregroundStyle(Color.v2Ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var leadTimeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SmoothSectionHeader("remind me", accent: .smoothCobalt)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                alignment: .leading,
                spacing: 10
            ) {
                // Not `offered`: the first-run grid keeps its four pills (see
                // `LeadOffset.onboardingOffered` for why "10 minutes before"
                // is left to Profile).
                ForEach(NotificationScheduler.LeadOffset.onboardingOffered) { offset in
                    leadTimePill(offset)
                }
            }

        }
    }

    /// Tomato is the same accent Settings' own "reminders" section is tinted
    /// with (`SettingsPage.remindersSection`'s `.smoothSectionBackground(.smoothTomato)`)
    /// — picked to match that section rather than to taste, so this screen's
    /// lead-time picker and Settings' later read as the same feature. The
    /// unselected border is a faint wash of that same tomato, never
    /// `Color.v2Divider`/`smoothRule` — that tan is a different, unrelated
    /// token that happens to be visually close enough to pass a glance, which
    /// is exactly the trap CLAUDE.md's "no tan smoothRule borders" line
    /// exists to head off.
    private func leadTimePill(_ offset: NotificationScheduler.LeadOffset) -> some View {
        let isOn = scheduler.leadOffsets.contains(offset)
        return Button {
            lhfHapticLight()
            scheduler.setOffset(offset, on: !isOn)
        } label: {
            Text(offset.label)
                .font(.lhfSans(14, weight: .semibold))
                .foregroundStyle(isOn ? Color.smoothTomatoInk : Color.v2Ink)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(isOn ? Color.smoothTomato.opacity(0.26) : Color.v2Card)
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Color.smoothTomato.opacity(isOn ? 0.55 : 0.18), lineWidth: 1)
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }

    /// Submission confirmations live directly below the lead times so the
    /// first-run default is visible rather than hidden until Profile.
    private var notificationExtrasSection: some View {
        VStack(spacing: 10) {
            notificationOption(
                title: "turned in notifications",
                isOn: Binding(
                    get: { scheduler.turnedInEnabled },
                    set: { scheduler.setTurnedInEnabled($0) }
                )
            )
        }
    }

    /// The loud 10-minute alert under its student-facing name, "Smooth
    /// Sweeper". The owner first asked for a page of its own (2026-10-20,
    /// morning) and, seeing it on the phone beside this one, had the two
    /// combined the same day: it is one more choice about being reminded, so
    /// it lives with the others. The switch is the same preference Profile →
    /// reminders shows under the same name (`NotificationScheduler.
    /// loudAlertEnabled`, on by default), written to the shared scheduler so
    /// onboarding never keeps a second copy. It never fires while reminders
    /// are off (`performReschedule` guards on `isEnabled`), which is why it
    /// sits on the page whose buttons ask for notification permission. The
    /// limit: a student who taps "skip reminders for now" with the switch on
    /// has a sweeper that cannot ring until reminders are turned on in
    /// Profile, exactly as before this section existed. Tomato because that
    /// is the sweeper's colour (the takeover screen and the alarm's island
    /// card are tomato).
    private var sweeperSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SmoothSectionHeader("smooth sweeper", accent: .smoothTomato)
            // Owner trimmed this to one line on 2026-10-30.
            Text("an alarm 10 minutes before anything you haven't turned in.")
                .font(.lhfSans(17))
                .foregroundStyle(Color.v2Ink)
                .fixedSize(horizontal: false, vertical: true)
            notificationOption(
                title: "Smooth Sweeper",
                isOn: Binding(
                    get: { scheduler.loudAlertEnabled },
                    set: {
                        scheduler.setLoudAlertEnabled($0)
                        scheduler.rescheduleAfterPreferenceChange()
                    }
                )
            )
        }
    }

    /// Calendar sync's offer (2026-12-19): skippable, below the sweeper, and
    /// nothing the footer's buttons wait on. Connecting writes nothing yet
    /// (the dashboard is not loaded; the first pass after the sync does it)
    /// and the default is exams, so there is no picker here. Cobalt, the
    /// Calendar page's colour. Hidden in preview and demo, where nothing may
    /// reach a real calendar.
    @ViewBuilder
    private var calendarSection: some View {
        if state.calendarSyncAvailable {
            VStack(alignment: .leading, spacing: 10) {
                SmoothSectionHeader(CalendarSyncCopy.prompt, accent: .smoothCobalt)
                if let provider = state.calendarSync.provider {
                    Text(CalendarSyncCopy.name(of: provider))
                        .font(.lhfSans(15, weight: .semibold))
                        .foregroundStyle(Color.v2Ink)
                        .padding(.horizontal, 15)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                } else {
                    HStack(spacing: 10) {
                        CalendarConnectButtons(working: calendarConnecting) { provider in
                            guard !calendarConnecting else { return }
                            calendarConnecting = true
                            Task {
                                _ = await state.connectCalendar(provider)
                                calendarConnecting = false
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.lhfSans(14, weight: .semibold))
                        .foregroundStyle(Color.v2Ink)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(Color.smoothCobalt.opacity(0.18))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .strokeBorder(Color.smoothCobalt.opacity(0.45), lineWidth: 1)
                                )
                        )
                    }
                }
            }
        }
    }

    private func notificationOption(
        title: String,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(.lhfSans(15, weight: .semibold))
                .foregroundStyle(Color.v2Ink)
        }
        .toggleStyle(.switch)
        // Cobalt: the same `.tint` `SettingsPage.smoothFormChrome` applies to
        // every toggle in the app, reminders included, regardless of which
        // pastel a given section's background happens to be tinted.
        .tint(Color.smoothCobalt)
        .padding(.horizontal, 15)
        .frame(minHeight: 64)
        .background(Color.v2Card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    /// Two ways off this screen, and each means something different:
    /// "turn on reminders" requests authorization (a no-op if already
    /// granted or denied — see below) and proceeds; "skip reminders for now"
    /// proceeds without ever requesting it, leaving `scheduler.isEnabled`
    /// however it already was. Both go straight to the dashboard; class setup
    /// is intentionally deferred until Canvas has finished its first sync.
    ///
    /// Denial is never treated as an error here. `requestAuthorization`
    /// (inside `scheduler.setEnabled`) resolves immediately either way —
    /// granted, denied, or already-decided — and this screen proceeds on
    /// every outcome. Blocking onboarding on a permission the student is
    /// entitled to refuse would be the actual bug.
    private var remindersFooter: some View {
        VStack(spacing: 10) {
            progressDots(current: 3)

            Button {
                lhfHapticLight()
                Task {
                    await scheduler.setEnabled(true)
                    finishOnboarding()
                }
            } label: {
                Text("turn on reminders")
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.v2ToggleActiveTx)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Capsule().fill(Color.v2Ink))
            }
            .buttonStyle(.plain)

            Button {
                finishOnboarding()
            } label: {
                Text("skip reminders for now")
                    .font(.lhfSans(12, weight: .medium))
                    .foregroundStyle(Color.v2DateText)
                    .underline()
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    // MARK: - Shared chrome

    private func loginHeader(
        title: String,
        onBack: (() -> Void)? = nil,
        skip: (label: String, action: () -> Void)? = nil
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.v2Ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("choose another school")
            }
            Text(title)
                .font(.lhfSerif(onBack == nil ? 34 : 24))
                .foregroundStyle(Color.v2Ink)

            Spacer(minLength: 0)

            if let skip {
                Button(skip.label, action: skip.action)
                    .buttonStyle(.plain)
                    .font(.lhfSans(14, weight: .medium))
                    .foregroundStyle(Color.v2DateText)
            }

            reconnectCloseButton
        }
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .background(Color.v2Bg)
    }

    /// The way out of a reconnect cover: an `xmark` at the trailing end of the
    /// header or top bar of every step the cover can show (the Canvas sign-in,
    /// the school picker, the Gradescope step, and the confirmation panes). It
    /// closes the cover and nothing else, so the student is back on the
    /// dashboard they left. Absent everywhere else: the root walk has nothing
    /// to return to. No text, per the app's copy rule; the accessibility label
    /// carries the word.
    ///
    /// No fixed frame, on purpose: `loginHeader` aligns on the title's text
    /// baseline, which a framed image would shift, so it is sized like the
    /// back chevron beside it and given a larger touch area instead.
    @ViewBuilder
    private var reconnectCloseButton: some View {
        if state.isReconnecting {
            Button {
                lhfHapticLight()
                state.dismissReconnect()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.v2Ink)
                    .contentShape(Rectangle().inset(by: -12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("close")
        }
    }

    /// Shared back/skip chrome for the non-login steps.
    private func topBar(
        onBack: (() -> Void)?,
        skip: (label: String, action: () -> Void)? = nil
    ) -> some View {
        HStack {
            backButton(onBack)
                .frame(width: 44, height: 32, alignment: .leading)
            Spacer()
            HStack(spacing: 16) {
                // The 44x32 placeholder `skipButton` returns for "no skip"
                // keeps the bar's height; while a reconnect cover shows the
                // close control instead it would only add dead space beside it.
                if skip != nil || !state.isReconnecting {
                    skipButton(skip)
                }
                reconnectCloseButton
            }
            .frame(minWidth: 44, minHeight: 32, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    @ViewBuilder
    private func backButton(_ onBack: (() -> Void)?) -> some View {
        if let onBack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.v2Ink)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("back")
        } else {
            Color.clear
        }
    }

    @ViewBuilder
    private func skipButton(_ skip: (label: String, action: () -> Void)?) -> some View {
        if let skip {
            Button(action: skip.action) {
                Text(skip.label)
                    .font(.lhfSans(13, weight: .medium))
                    .foregroundStyle(Color.v2DateText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(skip.label)
        } else {
            // Sized here, at the source. `Color.clear` has no intrinsic size
            // and expands to fill whatever it is offered, and the caller's
            // `.frame(minWidth:minHeight:)` sets a floor, not a ceiling — so
            // an unsized placeholder stretched to the full height on offer,
            // inflating the whole `topBar` HStack. On device that centred the
            // back chevron a third of the way down the screen and pushed
            // everything below the top bar down with it, which read as a
            // broken, half-empty step rather than as an oversized spacer.
            // Three separate fixes went looking for that missing height in
            // the login panes before the cause turned out to be an invisible
            // placeholder in the chrome.
            Color.clear.frame(width: 44, height: 32)
        }
    }

    /// Three dots, with the current step filled in green — the same
    /// vocabulary `IntroView.dots` uses, just re-tinted: `IntroView` marks
    /// its current page in ink, this walk marks it in `v2SpineGreen`, the
    /// app's one accent color, to read as progress made rather than merely
    /// "which page."
    private func progressDots(current: Int) -> some View {
        HStack(spacing: 7) {
            ForEach(1...3, id: \.self) { index in
                Circle()
                    .fill(index == current ? Color.v2SpineGreen : Color.v2Ink.opacity(0.15))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityHidden(true)
    }

    /// Shown instead of the live login pane when a required/optional
    /// connection step is revisited after it already succeeded earlier in
    /// this same walk (via the back chevron on a later step) — see
    /// `canvasStep`'s doc comment for why re-mounting the pane itself would
    /// be the wrong fix.
    private func connectedStep(
        step: Int,
        message: String,
        detail: String? = nil,
        notice: String? = nil,
        isReady: Bool = true,
        onBack: (() -> Void)?,
        onContinue: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            topBar(onBack: onBack)

            Spacer()

            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(Color.v2SpineGreen)
                Text(message)
                    .font(.lhfSans(15, weight: .semibold))
                    .foregroundStyle(Color.v2Ink)
                if let detail {
                    Text(detail)
                        .font(.lhfSans(14))
                        .foregroundStyle(Color.v2DateText)
                }
                if let notice {
                    Text(notice)
                        .font(.lhfSans(13))
                        .foregroundStyle(Color.smoothTomatoInk)
                }
            }

            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)

            Spacer()

            VStack(spacing: 14) {
                progressDots(current: step)

                Button(action: onContinue) {
                    Text(isReady ? "continue" : "Syncing Canvas…")
                        .font(.lhfSans(15, weight: .semibold))
                        .foregroundStyle(Color.v2ToggleActiveTx)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(Color.v2Ink))
                }
                .buttonStyle(.plain)
                .disabled(!isReady)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.v2Bg.ignoresSafeArea())
    }
}

// MARK: - Canvas login pane

/// What the Canvas login pane does when a connect attempt comes back
/// unconnected, as a pure rule so a test can pin it without a WebView.
///
/// Two things pull against each other. At Penn, `39b2fff`'s rule is that a
/// failed connect never calls `LoginNavigationObserver.reset()`: that also
/// zeroes `autoLoginAttempts`, the counter that holds the saved PennKey
/// password to one auto-submission per pane appearance, and resetting it with
/// the pane still mid-Duo lets a re-rendered credential form be filled a
/// second time. So Penn only ever shows the failure and waits for the student.
/// Everywhere else the reset is what brings the login page back after a
/// custom host commits its landing page before a session exists, and it is
/// also a loop: a single sign-on that bounces straight back to Canvas arrives
/// "signed in", fails to connect, is reset, bounces back, and so on with a
/// spinner behind it. Two automatic resets per pane lifetime is enough for
/// the landing-page case (one is the bounce, the second is a slow cookie
/// write) and a hard stop for the loop; after that the student has the
/// "try again" button and the "I've finished signing in" button.
///
/// The wrong fix is a longer cap or a timer between resets: a bouncing
/// sign-on is not a timing problem, and a loop that eventually ends is still
/// a loop the student sits behind.
enum CanvasConnectRetryRule {

    /// The most automatic reset-and-retry cycles one pane lifetime gets at a
    /// school other than Penn.
    static let maxAutomaticResets = 2

    enum FailedConnectAction: Equatable {
        /// Leave the observer (and so its auto-login counter) alone: show the
        /// failure and the retry control. Penn always, and any other school
        /// once the cap is spent.
        case showFailureKeepingCounter
        /// `LoginNavigationObserver.reset()` and let the page come back.
        case resetAndRetry
    }

    nonisolated static func failedConnectAction(
        for installation: CanvasInstallation,
        automaticResetsSoFar: Int
    ) -> FailedConnectAction {
        if installation.id == CanvasInstallation.penn.id { return .showFailureKeepingCounter }
        return automaticResetsSoFar < maxAutomaticResets ? .resetAndRetry : .showFailureKeepingCounter
    }
}

/// Canvas login WebView whose "Connect" action captures the ICS feed URL,
/// syncs Canvas, and scans for requirements in one step.
private struct CanvasLoginPane: View {
    @EnvironmentObject private var state: AppState
    let installation: CanvasInstallation
    let onConnected: (String?) -> Void
    let onSyncStarted: () -> Void
    let onConnectionFailed: () -> Void

    @State private var paneActive = false
    @State private var isReadingCookies = false
    @State private var isPurging = true
    @State private var message: String?
    /// True once a connect has failed with the observer's
    /// `reachedSignedInDestination` still latched. That flag is `private(set)`
    /// and its only clearer, `reset()`, also zeroes the auto-login counter
    /// (see `CanvasConnectRetryRule`), so the pane keeps its own record that
    /// the destination no longer means "connecting": without it the body kept
    /// showing the spinner forever, with no message and no button, because
    /// `onChange` only fires on a change and the flag never changed back.
    @State private var connectFailed = false
    /// How many times a failed connect has already reset the observer and
    /// retried by itself in this pane's lifetime
    /// (`CanvasConnectRetryRule.maxAutomaticResets`).
    @State private var automaticResets = 0
    @StateObject private var navObserver: LoginNavigationObserver

    init(installation: CanvasInstallation, onConnected: @escaping (String?) -> Void,
         onSyncStarted: @escaping () -> Void, onConnectionFailed: @escaping () -> Void) {
        self.installation = installation
        self.onConnected = onConnected
        self.onSyncStarted = onSyncStarted
        self.onConnectionFailed = onConnectionFailed
        let observer = LoginNavigationObserver()
        observer.credentialCapture = installation.id == CanvasInstallation.penn.id ? PennKeyLoginCapture() : nil
        observer.signedInHostMarker = installation.host
        // Canvas Student can claim universal links for the Canvas host, which
        // hijacks the SAML return hop away from this WebView on a device
        // that has it installed — see `appLinkGuardHost`'s doc comment.
        // Gradescope's pane below leaves this `nil`: no Gradescope iOS app
        // claims those links, so there is nothing to guard against there.
        observer.appLinkGuardHost = installation.host
        // Avoid treating an institution's public landing page as a completed
        // login. Normal SSO flows auto-connect after leaving and returning;
        // Canvas-local/guest logins use the explicit "finished" button below.
        observer.signedInRequiresForeignHost = true
        _navObserver = StateObject(wrappedValue: observer)
    }

    /// Penn loads 39b2fff's own literal starting URL, verbatim — that build
    /// went straight at the SAML entry point rather than Canvas's bare
    /// origin, and that exact starting point is part of what a real phone
    /// has run unchanged for a week. Every other installation is newer than
    /// that build and never had a hand-picked SAML path to begin with
    /// (Cornell's login even starts on a different HOST —
    /// `CanvasInstallation.verifiedSchools`), so it starts at
    /// `installation.loginURL`, the origin multi-school sign-in already
    /// resolves per school, and lets that school's own Canvas redirect to
    /// whatever its SSO actually needs.
    private var startURL: URL {
        installation.id == CanvasInstallation.penn.id
            ? URL(string: "https://canvas.upenn.edu/login/saml")!
            : installation.loginURL
    }

    var body: some View {
        Group {
            if isPurging || isReadingCookies || (navObserver.reachedSignedInDestination && !connectFailed) {
                VStack {
                    Spacer()
                    ProgressView()
                        .accessibilityLabel(isPurging ? "Preparing Canvas sign-in" : "Connecting Canvas")
                    Spacer()
                }
            } else {
                VStack(spacing: 0) {
                    if let message {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(message)
                                .font(.lhfSans(12, weight: .medium))
                                .foregroundStyle(Color.smoothTomatoInk)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button("try again", action: reloadLogin)
                                .font(.lhfSans(12, weight: .semibold))
                                .foregroundStyle(Color.smoothTomatoInk)
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.smoothTomato.opacity(0.13))
                    }
                    if installation.id == CanvasInstallation.penn.id {
                        Text("Signing in securely saves your PennKey on this device so Smooth can reconnect. Disconnect at any time in Settings.")
                            .font(.lhfSans(12))
                            .foregroundStyle(Color.v2DateText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                    LoginWebView(
                        url: startURL,
                        store: LoginDataStores.canvas,
                        navigationObserver: navObserver
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Button("I've finished signing in", action: connect)
                        .font(.lhfSans(14, weight: .semibold))
                        .foregroundStyle(Color.v2ToggleActiveTx)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.v2Ink)
                        .buttonStyle(.plain)
                }
            }
        }
        .background(Color.v2Bg.ignoresSafeArea())
        .onChange(of: navObserver.reachedSignedInDestination) { _, reachedDestination in
            if reachedDestination {
                connect()
            }
        }
        .task {
            // `preLoginPurgeDomainHints`, not `websiteDataDomainHints`: this
            // pane runs on every manual reconnect, and the full list includes
            // Duo. Purging Duo here deletes its remember-device cookie, so
            // the hidden `CanvasSessionRenewer`'s next pass stops at Duo
            // (`.needsDuo`) and latches the session dead
            // (`docs/SIGNOUT_INVESTIGATION.md`, H2). Canvas and the identity
            // provider are still cleared so a half-dead session cannot bounce
            // the login. Disconnect keeps the full list and still wipes Duo.
            await WebsiteDataReset.purgeWebsiteData(
                matchingDomainContains: installation.preLoginPurgeDomainHints,
                in: LoginDataStores.canvas
            )
            isPurging = false
        }
        // Session-longevity Layer 2 guard (`CanvasSessionRenewer`): this pane
        // reads from and writes into `LoginDataStores.canvas` the same live,
        // persistent store the background silent-renewal attempt would use,
        // so it must never run while this pane is on screen. Set true as
        // soon as the pane appears (before the purge/WebView above even
        // starts) and cleared on disappear — there's no separate teardown
        // path for this pane beyond SwiftUI removing it from the tree
        // (`OnboardingView`'s `phase` switch), which `onDisappear` covers.
        .onAppear {
            paneActive = true
            state.isCanvasLoginPaneActive = true
            // Belt-and-suspenders (2026-09-21 review): `navObserver` is a
            // fresh `LoginNavigationObserver()` every time this pane gets a
            // NEW identity in the view tree. Each `restartOnboarding()` call
            // builds a brand-new `OnboardingView`: as the reconnect cover
            // `ContentView` presents for a single-service reconnect, or, for
            // the whole walk and the exit from preview, by swapping
            // `RootView.mainContent`'s top-level branch from `ContentView`.
            // Nothing in this file reuses the same pane instance across two
            // separate login attempts today, so `autoLoginAttempts` already
            // starts at 0 for every real attempt without this call. It's here
            // anyway, cheap and idempotent on a fresh observer, in case that
            // stops being true later — a stale attempt count of 1 carried
            // over from a previous login would make the very FIRST real
            // sighting of the credential form on a new attempt read as a
            // rejection.
            navObserver.reset()
            // "Stay signed in" visible-pane auto-fill (CLAUDE.md's "stay
            // signed in" entry). Handed to the observer only when
            // `AppState.canAutoLogin` says the feature is actually usable
            // right now — off, missing credentials, or an unresolved prior
            // rejection all mean this pane behaves exactly as it did before
            // this feature existed, with the student typing their password
            // in by hand as always. `.rejected` is the one outcome this pane
            // reacts to; `.submitted` needs no handling here because success
            // is already what `reachedSignedInDestination`'s own
            // `onChange`/`connect()` path reports.
            if state.canAutoLogin, let credentials = PennKeyCredentialStore.load() {
                navObserver.autoLoginCredentials = credentials
            }
            navObserver.onAutoLoginOutcome = { event in
                switch event {
                case .submitted:
                    break
                case .rejected:
                    state.noteAutoLoginRejected()
                }
            }
        }
        .onDisappear {
            paneActive = false
            state.isCanvasLoginPaneActive = false
            navObserver.credentialCapture?.finish()
            navObserver.autoLoginCredentials = nil
        }
#if os(macOS)
        .frame(minWidth: 860, minHeight: 620)
#endif
    }

    private func connect() {
        guard !isReadingCookies else { return }
        message = nil
        isReadingCookies = true
        // Keep this pane mounted beneath the guide: it owns credential
        // capture and finishes secure storage after the Canvas sync returns.
        #if os(iOS)
        navObserver.webView?.endEditing(true)
        #endif
        onSyncStarted()
        // Must read from the SAME store instance the WebView above was
        // configured with (`LoginDataStores.canvas`), not `.default()` — see
        // that type's doc comment. Reading the wrong store returns an empty
        // cookie list and every login reports "No session was found yet".
        LoginDataStores.canvas.httpCookieStore.getAllCookies { cookies in
            // Read once to discover the calendar-feed URL, but also persisted
            // (Keychain, same treatment as Gradescope's) so Grade Watcher's
            // cookie-authed refresh survives relaunches — `WKWebsiteDataStore`
            // drops session cookies like Canvas's/Penn SSO's between launches.
            // Penn's capture filter is 39b2fff's own literal substring check,
            // verbatim, since that build's capture is the byte-for-byte
            // behavior a real phone has run for a week — see
            // `CanvasSessionRenewer.isCanvasSessionCookie`'s doc comment for
            // the same reasoning applied to the renewer's own harvest. Every
            // other installation is newer than that build and never ran this
            // rule in the field, so it keeps the host-aware match multi-school
            // sign-in shipped with.
            let canvasCookies = installation.id == CanvasInstallation.penn.id
                ? cookies.filter { $0.domain.localizedCaseInsensitiveContains("canvas.upenn.edu") }
                : cookies.filter { cookie in
                    let domain = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    return installation.host == domain || installation.host.hasSuffix("." + domain)
                }
            SessionCookieStore.save(canvasCookies, service: .canvas)
            Task { @MainActor in
                guard paneActive else { return }
                let connected = await state.connectCanvas(cookies: canvasCookies)
                // No `paneActive` guard here, on purpose (review of
                // 2026-10-23). A student who taps back while the connect is
                // in flight has still connected Canvas: the cookies are saved
                // and `connectCanvas` succeeded. Returning early at this point
                // left that install connected with no "login captured" note
                // and, since the automatic save, no PennKey saved either, so
                // the banner rule and the silent renewer both had nothing to
                // work with until the next interactive login. The state
                // bookkeeping below belongs to the connection, not to the
                // pane; only the UI hand-off (`onConnected`) still checks the
                // pane is on screen.
                isReadingCookies = false
                if connected {
                    var persistenceNotice: String?
                    if let capture = navObserver.credentialCapture {
                        if let credentials = capture.take() {
                            if !state.enableStayLoggedIn(username: credentials.username, password: credentials.password) {
                                persistenceNotice = "Canvas is connected, but secure credential storage failed. Reconnect in Settings to try again."
                            }
                        } else if !state.canAutoLogin {
                            persistenceNotice = "Canvas is connected using your current session. Automatic reconnection needs a PennKey password sign-in."
                        }
                        capture.finish()
                    }
                    // A connect that actually succeeded is proof the session
                    // is alive — clear any earlier "confirmed dead" sticky
                    // record (AppState.canvasSessionConfirmedDead) so it
                    // can't leave a stale reconnect banner up over a session
                    // the user just re-established by hand. Deliberately
                    // INSIDE the success branch: this button can be tapped
                    // mid-Duo with no cookies captured yet (the retry
                    // message below exists for exactly that), and clearing a
                    // server-side-proven dead record on a failed connect
                    // would reopen the silent no-banner state the sticky
                    // flag exists to close.
                    state.noteCanvasLoginSessionCaptured()

                    // Token support remains optional per institution. Credential saving
                    // above is independent of whether the school permits token minting.
                    if installation.id == CanvasInstallation.penn.id,
                       FeatureFlags.canvasAccessTokens,
                       let webView = navObserver.webView,
                       CanvasAccessTokenPolicy.needsMint(existing: CanvasAccessTokenStore.load(), now: Date()) {
                        let outgoing = CanvasAccessTokenStore.load()
                        switch await CanvasAccessTokenMinter.mint(in: webView) {
                        case let .success(token):
                            state.noteCanvasAccessTokenMinted(token)
                            if let outgoing {
                                // Best-effort, detached so a slow/failed
                                // revoke of the OLD token can never delay
                                // reaching the dashboard — the new token is
                                // already saved and in use by the time this
                                // starts.
                                Task.detached {
                                    await CanvasAccessTokenMinter.revoke(outgoing)
                                }
                            }
                        case let .failure(failure):
                            let status: Int?
                            switch failure {
                            case let .httpStatus(code, _): status = code
                            case .malformed: status = nil
                            }
                            // Canvas can refuse to mint outright (Penn is
                            // known to gate student tokens off entirely,
                            // 403) — logging the status and moving on is the
                            // whole of the handling. The login above already
                            // succeeded on cookies, and nothing about this
                            // failure should be allowed to look like a
                            // failed Canvas connection to the student.
                            state.noteCanvasAccessTokenMintFailed(status: status)
                        }
                    }

                    guard paneActive else { return }
                    onConnected(persistenceNotice)
                } else {
                    // The student's own fixed sentence, never the raw sync
                    // error (`state.error` can be a bare `localizedDescription`;
                    // DashboardSmallFixesTests pins this since 9e1ccae).
                    message = "couldn't sign in. try again."
                    switch CanvasConnectRetryRule.failedConnectAction(
                        for: installation,
                        automaticResetsSoFar: automaticResets
                    ) {
                    case .resetAndRetry:
                        // A custom host can commit its landing page before a
                        // session exists. Return to the WebView instead of
                        // leaving the pane behind an endless progress
                        // spinner, at most twice (`CanvasConnectRetryRule`).
                        automaticResets += 1
                        navObserver.reset()
                        onConnectionFailed()
                    case .showFailureKeepingCounter:
                        // Penn, or any school whose retries are spent. Never
                        // `navObserver.reset()` here: at Penn a failed connect
                        // stays as `39b2fff`, the build that has kept a real
                        // phone signed in, left it, because `reset()` zeroes
                        // `autoLoginAttempts`, the counter that holds the
                        // saved PennKey password to one auto-submission per
                        // pane appearance, and resetting it while the pane is
                        // still mid-Duo would let a re-rendered credential
                        // form be auto-filled a second time. The counter is
                        // the part of `39b2fff` worth keeping; its spinner is
                        // not (it had the same dead end, where the destination
                        // flag stays latched and the spinner never clears). So
                        // the pane records that the connect failed and shows
                        // the WebView again, with the message and "try again"
                        // above it.
                        connectFailed = true
                        onConnectionFailed()
                    }
                }
            }
        }
    }

    /// "try again": loads the login start URL into the WebView already on
    /// screen. It does not touch the observer's counters, for the reason in
    /// `connect()`'s failure branch, and it does not call `connect()`: a
    /// reload is a new sign-in, and if it lands signed in the student's
    /// "I've finished signing in" button, below the page, completes it.
    private func reloadLogin() {
        message = nil
        navObserver.webView?.load(
            URLRequest(url: startURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)
        )
    }
}

// MARK: - Gradescope login pane

/// Gradescope login WebView. Unlike Canvas (a cookieless feed), Gradescope has
/// no public feed, so we persist the login cookies and replay them each sync.
private struct GradescopeLoginPane: View {
    @EnvironmentObject private var state: AppState
    let onConnected: () -> Void

    @State private var isReadingCookies = false
    @State private var isPurging = true
    @StateObject private var navObserver: LoginNavigationObserver = {
        let observer = LoginNavigationObserver()
        observer.signedInHostMarker = "gradescope.com"
        observer.signedInRequiresForeignHost = false
        return observer
    }()

    private static let gradescopeLoginDomainHints = ["gradescope"]

    var body: some View {
        Group {
            if isPurging || isReadingCookies || navObserver.reachedSignedInDestination {
                VStack {
                    Spacer()
                    ProgressView()
                        .accessibilityLabel(isPurging ? "Preparing Gradescope sign-in" : "Connecting Gradescope")
                    Spacer()
                }
            } else {
                LoginWebView(
                    url: URL(string: "https://www.gradescope.com/login")!,
                    store: LoginDataStores.gradescope,
                    navigationObserver: navObserver
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.v2Bg.ignoresSafeArea())
        .onChange(of: navObserver.reachedSignedInDestination) { _, reachedDestination in
            if reachedDestination {
                connect()
            }
        }
        .task {
            await WebsiteDataReset.purgeWebsiteData(
                matchingDomainContains: Self.gradescopeLoginDomainHints,
                in: LoginDataStores.gradescope
            )
            isPurging = false
        }
#if os(macOS)
        .frame(minWidth: 860, minHeight: 620)
#endif
    }

    private func connect() {
        guard !isReadingCookies else { return }
        isReadingCookies = true
        // Same store the WebView above uses — see `LoginDataStores`' doc comment.
        LoginDataStores.gradescope.httpCookieStore.getAllCookies { cookies in
            let gradescopeCookies = cookies.filter { $0.domain.localizedCaseInsensitiveContains("gradescope") }
            SessionCookieStore.save(gradescopeCookies, service: .gradescope)
            Task { @MainActor in
                isReadingCookies = false
                guard !gradescopeCookies.isEmpty else { return }
                await state.syncGradescope(cookies: gradescopeCookies)
                // `isGradescopeConnected` alone is not "signed in": during a
                // reconnect (hardening plan A4) the flag is already true, and
                // the saved `gradescopeNeedsReauth` verdict is what opened
                // this pane, so a login that finished with the sync still
                // refused would close the cover and bring the banner straight
                // back. Same condition as the step's own "connected" branch.
                if state.isGradescopeConnected && !state.gradescopeNeedsReauth {
                    onConnected()
                }
            }
        }
    }
}

// MARK: - Shared WebView (cross-platform)

#if os(macOS)
private struct LoginWebView: NSViewRepresentable {
    let url: URL
    let store: WKWebsiteDataStore
    let navigationObserver: LoginNavigationObserver

    func makeNSView(context: Context) -> WKWebView {
        makeWebView(url: url, store: store, navigationObserver: navigationObserver)
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#else
private struct LoginWebView: UIViewRepresentable {
    let url: URL
    let store: WKWebsiteDataStore
    let navigationObserver: LoginNavigationObserver

    func makeUIView(context: Context) -> WKWebView {
        makeWebView(url: url, store: store, navigationObserver: navigationObserver)
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#endif

/// Shared WKWebView setup used by both platform representables. WKWebView and
/// its default cookie store exist on iOS and macOS alike.
///
/// The owning pane purges its pre-login cookie/cache state before creating
/// this view, so cleanup cannot race an in-flight navigation.
///
/// Two further hardening pieces (docs/CANVAS_LOGIN_DIAGNOSIS.md items 1a/1d):
/// - `allowsBackForwardNavigationGestures = false` prevents revisiting and
///   resubmitting an already-consumed sign-in form. Navigation stays linear;
///   Gradescope's optional exit remains the native Skip button above the web
///   view.
/// - `customUserAgent` — a genuine Mobile Safari UA for this device/iOS
///   version (`LoginUserAgent.mobileSafari`), since Safari itself logs into
///   Canvas fine on the same device but `WKWebView`'s default UA is missing
///   Safari's own version tokens, which is exactly the kind of thing
///   fingerprinting/bot-protection keys on.
///
/// Loads with `.reloadIgnoringLocalAndRemoteCacheData` so a previously cached
/// copy of the login/redirect chain (with a stale embedded flow-execution
/// token) can never be replayed instead of hitting the network.
@MainActor
private func makeWebView(url: URL, store: WKWebsiteDataStore, navigationObserver: LoginNavigationObserver) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = store
    navigationObserver.credentialCapture?.install(in: configuration.userContentController)
    DuoPasscodeAutofill.install(in: configuration.userContentController)
    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.allowsBackForwardNavigationGestures = false
    // UA experiment concluded 2026-08-22: spoof off changed nothing (0/3,
    // identical failure signature), so the UA is exonerated for the Stale
    // Request bug and restored for its original purpose (Duo's browser
    // gating). The actual culprit the same round's action log exposed: the
    // PennKey form POST fires twice — see LoginNavigationObserver's
    // duplicate-POST suppression.
    webView.customUserAgent = LoginUserAgent.mobileSafari
    // Observe-only (docs/CANVAS_LOGIN_DIAGNOSIS.md item 3a) — see
    // `LoginNavigationObserver`'s doc comment. The pane's `@StateObject` keeps
    // this instance alive; `WKWebView.navigationDelegate` is a weak reference.
    webView.navigationDelegate = navigationObserver
    navigationObserver.startURL = url
    // Lets `CanvasLoginPane.connect()` reach this exact WebView after a
    // successful login to run `CanvasAccessTokenMinter.mint(in:)` — see
    // `LoginNavigationObserver.webView`'s doc comment. Harmless for the
    // Gradescope pane, which shares this function but never reads the
    // property back.
    navigationObserver.webView = webView
    // One-line dispatch probe: WebKit delivers the response-policy callback
    // (the only source of HTTP statuses in the redirect log) purely based on
    // this respondsToSelector check. Its @objc exposure has silently failed
    // twice, so assert it out loud on every WebView creation — "false" in
    // the console means the redirect log is back to titles only.
    let respondsToPolicy = navigationObserver.responds(
        to: Selector(("webView:decidePolicyForNavigationResponse:decisionHandler:"))
    )
    Logger(subsystem: Bundle.main.bundleIdentifier ?? "LHF", category: "login-redirects")
        .info("delegate responds to decidePolicyForNavigationResponse: \(respondsToPolicy, privacy: .public)")
    webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData))
    return webView
}

#if DEBUG
#Preview {
    OnboardingView()
        .environmentObject(AppState())
        .environmentObject(NotificationScheduler())
        .frame(width: 393, height: 852)
}
#endif
