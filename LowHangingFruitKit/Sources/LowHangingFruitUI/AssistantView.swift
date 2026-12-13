import SwiftUI
import LowHangingFruitKit

/// Questions and source-backed answers about the student’s classes.
struct AssistantView: View {
    /// Course codes drive the suggested questions, so the fruit on the tree
    /// name classes the student actually takes.
    var courseCodes: [String] = []

    /// The rendered syllabus/deadline/announcement document, handed straight
    /// through into every `AssistantContext` this screen builds. Building it
    /// is somebody else's job — this view only carries it from init to
    /// `ask(_:)`, the same way it already carries `courseCodes`. Empty by
    /// default so every existing call site (`ContentView`, both `#Preview`s
    /// below) keeps compiling unchanged.
    var contextDocument: String = ""

    @StateObject private var conversation: AssistantConversation
    @StateObject private var history: AssistantHistoryStore
    @State private var showsHistory = false
    @State private var draft = ""
    @State private var sendPulse: Double = 0
    @State private var greetingIndex = 0
    /// Which mascot stands at the top: wiz, prof or sage (2026-12-08). A
    /// preference, kept in `UserDefaults.lhf`; the owl is the default.
    @AppStorage(WizardMascot.storageKey, store: UserDefaults.lhf)
    private var mascotRaw = WizardMascot.default.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composerFocused: Bool
    #if os(iOS)
    /// Dictation is iOS-only (on-device recognition, see `VoiceDictationRules`).
    @StateObject private var dictation = VoiceDictationController()
    /// The field's text at the moment listening began. The transcript is the
    /// recogniser's whole result so far, so each update is merged onto this
    /// and not onto the field's current text, which would repeat the words.
    @State private var draftBeforeListening = ""
    @Environment(\.scenePhase) private var scenePhase
    #endif


    /// Picks the responder once, at construction, rather than the view
    /// re-checking on every render: whether a backend is configured shouldn't
    /// flip a conversation already under way from one backend to another
    /// mid-chat. A backend that becomes configured after this screen opened
    /// takes effect the next time `ask` is opened, exactly like `AppState`'s
    /// own "toggle on AND backend present" checks (see
    /// `refreshAnnouncementWatcher`) only take effect on the next sync, not
    /// retroactively on one in flight.
    /// Synced course materials and the dashboard's work items, both read by
    /// the responders through `AssistantContext`. Defaulted so previews and
    /// the existing call sites compile unchanged.
    var knowledge: CourseKnowledgeBase = .empty
    var work: [WorkItem] = []
    var userName: String = ""
    /// The student's Canvas host (`AppState.canvasBaseURL.host`), the one
    /// place besides Ed Discussion a link in an answer may open
    /// (`AnswerLinkPolicy`). `nil` in previews, where only Ed passes.
    var canvasHost: String? = nil
    /// True when this is the bottom bar's ask page (2026-12-08) rather than a
    /// pushed screen. It then sits in the dashboard's navigation root, where
    /// a `.toolbar` or title mode would leak buttons onto the dashboard's own
    /// bar, so the two buttons are drawn in a top row inside the page.
    var embeddedInTab = false
    /// Told whether the chat is empty, so the host can rebuild an empty chat
    /// on a fresh snapshot of the student's data when the tab is reopened.
    var onFreshChange: ((Bool) -> Void)? = nil

    /// Without a configured backend (`BackendServices.client` is `nil` —
    /// true for every student who hasn't been enrolled against LHF's server,
    /// and always true under tests) the on-device answerer takes the
    /// conversation: exact answers from the dashboard's own items, retrieval
    /// over synced course materials, no network. With a backend,
    /// `BackendAssistantResponder` does — and gets the same retrieved
    /// passages in its per-turn request, falling back to the on-device
    /// answerer itself if the server call fails. The scripted stand-in is
    /// used only when there is nothing at all to answer from (previews).
    init(
        courseCodes: [String] = [],
        contextDocument: String = "",
        knowledge: CourseKnowledgeBase = .empty,
        work: [WorkItem] = [],
        userName: String = "",
        canvasHost: String? = nil,
        allowBackend: Bool = true,
        preferScripted: Bool = false,
        savesHistory: Bool = false,
        embeddedInTab: Bool = false,
        onFreshChange: ((Bool) -> Void)? = nil
    ) {
        self.embeddedInTab = embeddedInTab
        self.onFreshChange = onFreshChange
        self.courseCodes = courseCodes
        self.contextDocument = contextDocument
        self.knowledge = knowledge
        self.work = work
        self.userName = userName
        self.canvasHost = canvasHost
        let responder: AssistantResponder
        if allowBackend, !preferScripted, let client = BackendServices.client, !(knowledge.isEmpty && work.isEmpty) {
            responder = BackendAssistantResponder(client: client, fallback: OnDeviceAssistantResponder())
        } else if preferScripted || (knowledge.isEmpty && work.isEmpty) {
            responder = ScriptedAssistantResponder()
        } else {
            responder = OnDeviceAssistantResponder()
        }
        let history = AssistantHistoryStore(scope: savesHistory ? (canvasHost ?? "local") : nil)
        _history = StateObject(wrappedValue: history)
        _conversation = StateObject(wrappedValue: AssistantConversation(responder: responder, history: history))
    }

    var body: some View {
        ZStack {
            Color.v2Bg.ignoresSafeArea()
            if conversation.isFresh {
                // The shape cluster that sat above the greeting is gone
                // (2026-12-08): the mascot at the top is the page's mark now,
                // and two mascots would be one too many. The greeting stays.
                greetingBlock
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .modifier(ComposerKeyboardDismissal(focus: $composerFocused, tap: false, swipeDown: true))
            } else {
                // No title over the transcript any more: the "wizard" pill
                // names the page, and the old title above the chat said it twice.
                transcript
            }
        }
        // Marco, 2026-12-08: "you can't click off the AI once you start
        // typing". `ContentView` hides the bottom bar while the keyboard is
        // up, so with the field focused there was no way out of the page. A
        // tap anywhere above the composer now ends editing, which brings the
        // bar back. Applied here, before the composer's inset, so the
        // composer is not inside it and a tap in the field never closes it.
        // `ContentView`'s keyboard rule is untouched.
        .modifier(ComposerKeyboardDismissal(focus: $composerFocused))
        .safeAreaInset(edge: .bottom) { composer }
        // Gives the on-device sentence embedding a head start before the
        // student's first question — see `SentenceEmbeddingProvider`'s doc
        // comment for the two-minute frozen-cursor bug this and
        // `AppState.init`'s matching call guard against. `warmUp()` is
        // idempotent, so opening this screen twice in one launch (or after
        // `AppState.init` already called it) costs nothing.
        .task { SentenceEmbeddingProvider.shared.warmUp() }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: conversation.isFresh)
        .task(id: conversation.isFresh && !composerFocused && !reduceMotion) {
            guard conversation.isFresh && !composerFocused && !reduceMotion else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(7)) } catch { return }
                withAnimation(.easeInOut(duration: 0.35)) { greetingIndex = (greetingIndex + 1) % 3 }
            }
        }
        #if os(iOS)
        .modifier(InlineTitleIfPushed(embedded: embeddedInTab))
        #endif
        .modifier(PushedToolbar(embedded: embeddedInTab, buttons: { actionButtons }))
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .onAppear { onFreshChange?(conversation.isFresh) }
        .onChange(of: conversation.isFresh) { _, fresh in onFreshChange?(fresh) }
        .sheet(isPresented: $showsHistory) {
            AssistantHistoryView(store: history, onSelect: { chat in
                conversation.open(chat)
                draft = ""
                showsHistory = false
            }, onNew: {
                conversation.clear()
                draft = ""
                showsHistory = false
            })
        }
        .onDisappear { conversation.stop() }
        .safeAreaInset(edge: .top) {
            if let error = history.errorMessage {
                Text(error).font(.lhfSans(12)).foregroundStyle(Color.smoothTomatoInk)
                    .padding(.horizontal, 22)
            }
        }
    }

    /// New chat (only once there is a chat) and history, for a pushed
    /// screen's toolbar. The tab draws the same two actions in its top row,
    /// one each side of the mascot (`header`).
    private var actionButtons: some View {
        HStack(spacing: 16) {
            if !conversation.isFresh {
                Button(action: startNewChat) { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("New chat")
            }
            Button(action: openHistory) { Image(systemName: "line.3.horizontal") }
                .accessibilityLabel("Chat history")
        }
        .foregroundStyle(Color.v2Ink)
    }

    private func startNewChat() {
        conversation.clear()
        draft = ""
        composerFocused = false
    }

    private func openHistory() {
        composerFocused = false
        conversation.saveToHistory()
        showsHistory = true
    }

    // MARK: Header

    /// The top of the page (2026-12-08): the mascot standing on its name tag
    /// in the middle, after ChatGPT's agent page. Tapping the mascot or its
    /// tag opens the menu of all three (`WizardBadge`).
    ///
    /// History is the top-right button, three lines like Claude's chat list
    /// (Marco, the same day: the rewind clock it had did not make sense). It
    /// stands where every tab's top-right button stands, so moving between
    /// tabs moves nothing there: a 52pt squircle, its top 18pt down and its
    /// trailing edge 36pt in from the screen's right (the spot the
    /// dashboard's megaphone and the more page's gear took until 2026-12-11). New chat is
    /// its mirror on the left, and only exists once there is a chat. The
    /// badge sits on its own layer, centred, so a button coming or going
    /// never moves it. A pushed screen keeps both buttons in its toolbar and
    /// shows only the mascot here.
    ///
    /// The mascot bobs while the fresh screen waits, and stops while the
    /// student types, once a conversation is under way, and under Reduce
    /// Motion: the rule the shape cluster it replaces hovered by.
    private var header: some View {
        ZStack(alignment: .top) {
            WizardBadge(mascot: mascot, hovers: conversation.isFresh && !composerFocused && !reduceMotion)
                // 6, not the 10 the 56pt owl had: the 30% larger mascots of
                // the same day already make the header 19pt taller, and the
                // transcript and the greeting sit below it (the inset moves
                // them down by itself).
                .padding(.top, embeddedInTab ? 6 : 4)
            if embeddedInTab {
                HStack(spacing: 0) {
                    if !conversation.isFresh {
                        cornerButton("square.and.pencil", label: "New chat", action: startNewChat)
                    }
                    Spacer(minLength: 0)
                    cornerButton("line.3.horizontal", label: "Chat history", action: openHistory)
                }
                .padding(.horizontal, Self.topRightInset)
                .padding(.top, Self.cornerTop)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 8)
        .background(
            // The transcript scrolls under the header. Solid paper behind
            // the mascot and its tag, fading only in the last strip below
            // them, like the composer's fade, so answer text never runs
            // behind the mascot's name.
            LinearGradient(
                stops: [
                    .init(color: Color.v2Bg, location: 0),
                    .init(color: Color.v2Bg, location: 0.86),
                    .init(color: Color.v2Bg.opacity(0), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
        )
        .contentShape(Rectangle())
        .modifier(ComposerKeyboardDismissal(focus: $composerFocused))
    }

    /// The history button's spot: its trailing edge this far in from the
    /// screen's right. It was `ContentView.topRightInset`, shared with the
    /// dashboard's megaphone and the more tab's gear, so that all three
    /// stood in one place (2026-12-09). On 2026-12-11 the dashboard's header
    /// became three 42pt buttons flush with the control row, and the more tab
    /// went, so the sharing ended; this page keeps its own 36pt and 52pt
    /// button exactly as they were.
    private static let topRightInset: CGFloat = 36
    /// And its top this far down from the top of the page.
    private static let cornerTop: CGFloat = 18
    /// The dashboard header's squircle size, so the two buttons match the
    /// megaphone they stand in for.
    private static let cornerSize: CGFloat = 52
    private static let cornerShape = RoundedRectangle(cornerRadius: cornerSize * 0.32, style: .continuous)
    /// Grape: ask's own colour in the app, as marigold is the megaphone's.
    private static let cornerAccent = Color.smoothGrape

    /// The stored mascot as a binding the badge's menu can set.
    private var mascot: Binding<WizardMascot> {
        Binding(get: { WizardMascot.stored(mascotRaw) }, set: { mascotRaw = $0.rawValue })
    }

    /// One of the two corner buttons, drawn like the dashboard's header
    /// button: a continuous-cornered squircle (0.32 of its side) with an 18%
    /// wash of its accent, no outline, and an ink glyph.
    private func cornerButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .frame(width: Self.cornerSize, height: Self.cornerSize)
                .background(Self.cornerShape.fill(Self.cornerAccent.opacity(0.18)))
                .contentShape(Self.cornerShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Greeting

    private var greetingBlock: some View {
        Text(greeting)
            .font(.lhfSans(32, weight: .regular))
            .foregroundStyle(Color.v2Ink)
            .multilineTextAlignment(.center)
            .id(greetingIndex)
            .transition(.opacity)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
    }

    private var greeting: String {
        AssistantFlourish.greeting(
            AssistantPresentation.greeting(index: greetingIndex, date: Date()),
            index: greetingIndex,
            mascot: WizardMascot.stored(mascotRaw)
        )
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(conversation.messages) { message in
                        row(for: message).id(message.id)
                    }
                    // Anchor for the auto-scroll. Scrolling to the last
                    // *message* stops short while that message is still
                    // growing, which is exactly when you need the scroll.
                    Color.clear.frame(height: 1).id(Self.bottomAnchor)
                }
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            #if os(iOS)
            // Dragging the chat down pulls the keyboard down with the finger
            // (2026-12-08: with the keyboard up the bottom bar is hidden, so
            // this and the tap rule are the ways back to it).
            .scrollDismissesKeyboard(.interactively)
            #endif
            .onChange(of: conversation.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
                }
            }
            .onChange(of: conversation.messages.last?.text.count ?? 0) { _, _ in
                // Follow the text as it streams. Unanimated: animating every
                // word arrival fights the next one and the list judders.
                proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
            }
        }
    }

    private static let bottomAnchor = "assistant-bottom"

    @ViewBuilder
    private func row(for message: AssistantMessage) -> some View {
        switch message.role {
        case .student:
            HStack {
                Spacer(minLength: 44)
                Text(message.text)
                    .font(.lhfSans(15))
                    .foregroundStyle(Color.v2ToggleActiveTx)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .fill(Color.v2Ink)
                    )
            }
        case .assistant:
            answer(message)
        }
    }

    private func answer(_ message: AssistantMessage) -> some View {
        HStack(alignment: .top, spacing: 13) {
            // The provenance spine. Same vocabulary as the assignment cards.
            Capsule()
                .fill(Color.v2SpinePurple)
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 12) {
                if message.text.isEmpty && message.isStreaming {
                    pickingIndicator
                } else {
                    Text(body(of: message))
                        .font(.lhfSans(17, weight: .regular))
                        .foregroundStyle(Color.v2Ink)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        // Only the answer's own links are filtered; the chips
                        // below keep the system default (`AnswerLinkPolicy`).
                        .environment(\.openURL, AnswerLinkPolicy.openURLAction(canvasHost: canvasHost))
                }

                if !message.citations.isEmpty && !message.isStreaming {
                    citations(message.citations)
                        .transition(.opacity)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeOut(duration: 0.2), value: message.isStreaming)
    }

    /// Answer text, with inline markdown resolved — but only once the answer
    /// has finished arriving.
    ///
    /// Parsing mid-stream is the trap here: a half-delivered `*before*` is an
    /// unmatched asterisk, and the parser either renders the literal star or
    /// swallows text as an open emphasis run, so the paragraph flickers as it
    /// streams. Plain text while streaming and one parse at the end is stable,
    /// and it matters beyond the script — a real model emits markdown, and
    /// without this the student reads raw asterisks.
    private func body(of message: AssistantMessage) -> AttributedString {
        guard !message.isStreaming else {
            // U+258C, a half-block, standing in for a cursor.
            return AttributedString(message.text + "\u{258C}")
        }
        return AssistantPresentation.answer(message.text)
    }

    /// "picking…" — three dots that fill in sequence. Named after what the
    /// screen is pretending to do, which is worth more than a spinner.
    private var pickingIndicator: some View {
        HStack(spacing: 7) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Color.v2SpinePurple)
                    .frame(width: 6, height: 6)
                    .opacity(0.35)
                    .modifier(PulseModifier(delay: Double(index) * 0.18))
            }
            Text("Thinking…")
                .font(.lhfSans(13))
                .foregroundStyle(Color.v2CourseCode)
                .padding(.leading, 3)
        }
        .padding(.vertical, 4)
    }

    private func citations(_ list: [AssistantCitation]) -> some View {
        // Two chips fit side by side on every phone the app supports; three,
        // or one long one, do not. `ViewThatFits` picks without a custom flow
        // layout and without a horizontal scroller inside a vertical one.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 7) { ForEach(list) { citationChip($0) } }
            VStack(alignment: .leading, spacing: 7) { ForEach(list) { citationChip($0) } }
        }
    }

    /// A chip without a URL is the plain text it has always been. One with a
    /// URL is a `Link` to the source, marked by a small arrow and no extra
    /// words (the chip already says what it is). The capsule keeps its size;
    /// only the hit area grows, to 44pt tall, the same floor the card's own
    /// "open in canvas" link uses. `Link`, not a tap gesture, for the reason
    /// `AssignmentCardView` gives: a real control is accessible as a link and
    /// claims the touch cleanly.
    @ViewBuilder
    private func citationChip(_ citation: AssistantCitation) -> some View {
        let linked = citation.url != nil
        let capsule = HStack(spacing: 5) {
            Circle()
                .fill(Color.v2SpinePurple.opacity(0.55))
                .frame(width: 5, height: 5)
            Text(citation.course.lowercased())
                .font(.lhfSans(11, weight: .medium))
                .foregroundStyle(Color.v2DateText)
            Text(citation.detail.map { "\(citation.source) · \($0)" } ?? citation.source)
                .font(.lhfSans(11))
                .foregroundStyle(Color.v2CourseCode)
            if linked {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.v2CourseCode)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.v2Ink.opacity(0.05)))

        if let url = citation.url {
            Link(destination: url) {
                capsule
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("opens the source")
        } else {
            capsule.accessibilityElement(children: .combine)
        }
    }

    // MARK: Composer

    private var composer: some View {
        HStack(spacing: 11) {
            HStack(spacing: 8) {
                TextField(AssistantFlourish.placeholder, text: $draft, axis: .vertical)
                    .font(.lhfSans(16, weight: .regular))
                    .foregroundStyle(Color.v2Ink)
                    .lineLimit(1...4)
                    .focused($composerFocused)
                    .submitLabel(.send)
                    .onSubmit { ask(draft) }
                    .padding(.vertical, 12)
                #if os(iOS)
                micButton
                #endif
            }
            // The vertical padding sits on the field, not the row, so the
            // 44pt mic does not make the capsule taller than it was; the
            // trailing inset shrinks when the mic is there so its hit area
            // does not widen the capsule's right edge.
            .padding(.leading, 17)
            .padding(.trailing, composerTrailingInset)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.v2Card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.v2Divider, lineWidth: 1)
                    )
            )
            #if os(iOS)
            // Words only ever land in the field; nothing here sends them.
            .onChange(of: dictation.transcript) { _, t in draft = VoiceDictationRules.merged(draft: draftBeforeListening, transcript: t) }
            // Taken when listening actually begins, not at the tap: the first
            // tap may go through a permission prompt and the draft can change.
            .onChange(of: dictation.isListening) { _, on in if on { draftBeforeListening = draft } }
            // Typing while listening would be overwritten by the next partial.
            .onChange(of: composerFocused) { _, focused in if focused && dictation.isListening { dictation.stop() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { dictation.stop() } }
            .onDisappear { dictation.stop() }
            #endif

            sendButton
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(
            // A soft fade rather than a hard bar, so the tree and the
            // transcript pass underneath instead of being cut off by a line.
            LinearGradient(
                colors: [Color.v2Bg.opacity(0), Color.v2Bg.opacity(0.92), Color.v2Bg],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    private var composerTrailingInset: CGFloat {
        #if os(iOS)
        return dictation.availability == .hidden ? 17 : 6
        #else
        return 17
        #endif
    }

    #if os(iOS)
    /// Absent entirely when the phone cannot recognise speech on-device.
    /// Tapping starts listening and tapping again stops; the dictated words
    /// stream into the field and the student sends them as usual.
    @ViewBuilder
    private var micButton: some View {
        if dictation.availability != .hidden {
            Button {
                if !dictation.isListening { composerFocused = false }
                dictation.toggle()
            } label: {
                Image(systemName: dictation.isListening ? "waveform" : "mic")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(dictation.isListening ? Color.smoothTomato : Color.v2DateText)
                    .symbolEffect(.variableColor.iterative, isActive: dictation.isListening)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(conversation.isResponding)
            .accessibilityLabel(dictation.isListening ? "stop listening" : "dictate")
        }
    }
    #endif

    /// The send control is the fruit, and pressing it picks it: the persimmon
    /// detaches, tips, and falls out of the button while a fresh one fades in
    /// behind. It is a half-second of nonsense that makes the app's own name
    /// into the verb for sending a question, which is worth the fifteen lines.
    private var sendButton: some View {
        Button {
            if conversation.isResponding {
                conversation.stop()
            } else {
                ask(draft)
            }
        } label: {
            ZStack {
                if conversation.isResponding {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.v2Ink)
                        .frame(width: 13, height: 13)
                } else {
                    SmoothStarMark(size: 46)
                        .scaleEffect(sendPulse > 0 ? 0.72 : 1)
                        .rotationEffect(.degrees(sendPulse * 12))
                        .grayscale(canSend ? 0 : 0.35)
                        .opacity(canSend ? 1 : 0.72)
                }
            }
            .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .disabled(!canSend && !conversation.isResponding)
        .accessibilityLabel(conversation.isResponding ? "stop" : "send")
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Sending

    private func ask(_ prompt: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        withAnimation(.spring(response: 0.3, dampingFraction: 0.62)) { sendPulse = 1 }
        Task {
            try? await Task.sleep(nanoseconds: 340_000_000)
            sendPulse = 0
        }

        #if os(iOS)
        if dictation.isListening { dictation.stop() }
        #endif
        draft = ""
        composerFocused = false
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            conversation.send(
                trimmed,
                context: AssistantContext(
                    courseCodes: courseCodes,
                    contextDocument: contextDocument,
                    timeZone: .current,
                    knowledge: knowledge,
                    work: work,
                    userName: userName
                )
            )
        }
    }


}

/// A dot that fades up and back on a loop, offset by `delay` so a row of them
/// reads as a wave rather than a blink.
private struct PulseModifier: ViewModifier {
    var delay: Double
    @State private var on = false

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0.28)
            .animation(
                .easeInOut(duration: 0.55).repeatForever(autoreverses: true).delay(delay),
                value: on
            )
            .onAppear { on = true }
    }
}

#if DEBUG
#Preview("ask — empty") {
    NavigationStack {
        AssistantView(courseCodes: ["PHYS 0151", "PSYC 1010", "ACCT 1010", "CIS 1200"])
    }
}

#Preview("ask — dark") {
    NavigationStack {
        AssistantView(courseCodes: ["PHYS 0151", "PSYC 1010", "ACCT 1010", "CIS 1200"])
    }
    .preferredColorScheme(.dark)
}
#endif

#if os(iOS)
/// The inline title mode only applies to a pushed screen.
private struct InlineTitleIfPushed: ViewModifier {
    let embedded: Bool
    func body(content: Content) -> some View {
        if embedded { content } else { content.navigationBarTitleDisplayMode(.inline) }
    }
}
#endif

/// The small emoji at the end of the page's example text (Marco,
/// 2026-12-08: "for the example texts with the ai like: Ask a question about
/// your classes. Or just add some like design element to this ai page"). One
/// emoji each, and the first greeting's is the chosen mascot's own, which is
/// the page's one touch that follows the mascot.
///
/// Display only. None of this text is ever sent: the placeholder is a hint
/// in an empty field (the send button is off while the field is empty), the
/// greeting is a heading, and the page has no suggestion buttons whose text
/// could become the question. So there is nothing to strip before `ask`.
enum AssistantFlourish {
    /// The composer's example question, plain since 2026-12-09 (Marco:
    /// "remove the emoji at the end of the 'what's due this week?'"); the
    /// greeting keeps its emoji.
    static let placeholder = "What’s due this week?"

    /// The greeting with its emoji: the mascot's own on the first line (the
    /// one about classes), a sparkle on the second, a sun on the weekday.
    static func greeting(_ text: String, index: Int, mascot: WizardMascot) -> String {
        let emoji: String
        switch index % 3 {
        case 0: emoji = mascot.emoji
        case 1: emoji = "✨"
        default: emoji = "☀️"
        }
        return "\(text) \(emoji)"
    }
}

/// Closing the keyboard from outside the composer (2026-12-08, Marco: "you
/// can't click off the AI once you start typing").
///
/// The rule is pure so a test can hold it: a finished drag on the empty
/// fresh screen closes the keyboard when it went mostly downward by at least
/// `swipeDistance`. The transcript does not need it: its scroll view already
/// dismisses interactively, following the finger, and a second, all-or-
/// nothing rule on the same drag would fight that.
enum AssistantKeyboard {
    static let swipeDistance: CGFloat = 24

    static func swipeDismisses(translation: CGSize) -> Bool {
        translation.height >= swipeDistance && translation.height > abs(translation.width)
    }
}

/// Ends the composer's editing on a tap (and, on the empty screen, a swipe
/// down) anywhere it is applied. The gestures are simultaneous, so they add
/// to what the touched view does and take nothing away: a scroll still
/// scrolls, a source chip still opens its source, and a tap on plain text or
/// the background does nothing else at all. The closures only ever write
/// `false` to the focus; nothing here sends, clears or opens anything.
/// iOS only: on the Mac there is no on-screen keyboard to trap anybody, and
/// a click outside a field already ends editing.
private struct ComposerKeyboardDismissal: ViewModifier {
    var focus: FocusState<Bool>.Binding
    var tap: Bool = true
    var swipeDown: Bool = false

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .simultaneousGesture(TapGesture().onEnded { focus.wrappedValue = false }, including: tap ? .all : .subviews)
            .simultaneousGesture(
                DragGesture(minimumDistance: 12).onEnded { value in
                    if AssistantKeyboard.swipeDismisses(translation: value.translation) { focus.wrappedValue = false }
                },
                including: swipeDown ? .all : .subviews
            )
        #else
        content
        #endif
    }
}

/// The history/new-chat toolbar, only for a pushed screen (see
/// `AssistantView.embeddedInTab`).
private struct PushedToolbar<Buttons: View>: ViewModifier {
    let embedded: Bool
    @ViewBuilder let buttons: () -> Buttons
    func body(content: Content) -> some View {
        if embedded {
            content
        } else {
            content.toolbar {
                ToolbarItem(placement: .primaryAction) { buttons() }
            }
        }
    }
}
