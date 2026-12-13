import SwiftUI
import LowHangingFruitKit

/// The degree chat's composer, shared (2026-12-12): the white rounded field
/// with the mic inside it and a plain arrow that appears only while there is
/// something to send. It moved here out of `DegreeConversationView` so the
/// proposal page's "change this plan" is the same control and not a copy of
/// 100 lines. Dictation is the wizard's: words stream into the field and
/// nothing sends by itself; with no on-device recognition the mic is not drawn
/// at all. The host owns the dictation controller (it must stop it when it
/// sends or disappears) and the focus state (it clears focus when it sends).
struct DegreeComposerBar: View {
    @Environment(\.scenePhase) private var scenePhase

    let placeholder: String
    @Binding var draft: String
    let canSend: Bool
    let busy: Bool
    var focused: FocusState<Bool>.Binding
    let onSend: () -> Void
#if os(iOS)
    @ObservedObject var dictation: VoiceDictationController
    @State private var draftBeforeListening = ""

    init(placeholder: String, draft: Binding<String>, canSend: Bool, busy: Bool,
         focused: FocusState<Bool>.Binding, dictation: VoiceDictationController,
         onSend: @escaping () -> Void) {
        self.placeholder = placeholder
        self._draft = draft
        self.canSend = canSend
        self.busy = busy
        self.focused = focused
        self.dictation = dictation
        self.onSend = onSend
    }
#else
    init(placeholder: String, draft: Binding<String>, canSend: Bool, busy: Bool,
         focused: FocusState<Bool>.Binding, onSend: @escaping () -> Void) {
        self.placeholder = placeholder
        self._draft = draft
        self.canSend = canSend
        self.busy = busy
        self.focused = focused
        self.onSend = onSend
    }
#endif

    var body: some View {
        HStack(spacing: 11) {
            HStack(spacing: 8) {
                TextField(placeholder, text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.lhfSans(16, weight: .regular))
                    .foregroundStyle(Color.v2Ink)
                    .lineLimit(1...4)
                    .focused(focused)
                    .submitLabel(.send)
                    .onSubmit { onSend() }
                    .padding(.vertical, 12)
#if os(iOS)
                micButton
#endif
                // The send control lives inside the field and only while
                // there is something to send (2026-12-12, Olisa: "that
                // rainbow circle thing to the right of the chat needs to be
                // removed"). The star was the send button, so it could not
                // simply go: a dictated message has no return key to send it.
                if canSend {
                    Button { onSend() } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Color.v2Bg)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.v2Ink))
                            .frame(width: 40, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("send")
                }
            }
            .padding(.leading, 17)
            .padding(.trailing, trailingInset)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.v2Card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.v2Divider, lineWidth: 1)
                    )
            )
#if os(iOS)
            .onChange(of: dictation.transcript) { _, text in
                draft = VoiceDictationRules.merged(draft: draftBeforeListening, transcript: text)
            }
            .onChange(of: dictation.isListening) { _, on in if on { draftBeforeListening = draft } }
            .onChange(of: focused.wrappedValue) { _, isFocused in if isFocused && dictation.isListening { dictation.stop() } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { dictation.stop() } }
#endif
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(
            LinearGradient(
                colors: [Color.v2Bg.opacity(0), Color.v2Bg.opacity(0.92), Color.v2Bg],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }

    private var trailingInset: CGFloat {
#if os(iOS)
        return dictation.availability == .hidden ? 17 : 6
#else
        return 17
#endif
    }

#if os(iOS)
    @ViewBuilder
    private var micButton: some View {
        if dictation.availability != .hidden {
            Button {
                if !dictation.isListening { focused.wrappedValue = false }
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
            .disabled(busy)
            .accessibilityLabel(dictation.isListening ? "stop listening" : "dictate")
        }
    }
#endif
}
