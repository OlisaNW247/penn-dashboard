import SwiftUI
import LowHangingFruitKit

/// When the stair moment plays as degree mode's intro: once, for the first
/// audit, and never again (Marco, 2026-12-09: "That animation it shows should
/// only play at the start"). Pure apart from the one defaults key, so the rule
/// is tested without a view.
///
/// "The first audit" means the one the start page's button asked for. A
/// student who already had an audit on the phone when this build arrived goes
/// straight to the hub and never sees it (they had the old dashboard entry),
/// and a student who leaves the page before Penn answers does not see it
/// either: the moment is a reveal of the hub, not a thing to catch up on. The
/// flag is a display preference: not synced, and not cleared when Canvas is
/// disconnected, so a second "Audit my degree" after a disconnect is plain.
enum DegreeIntro {
    static let playedKey = "degreeIntroPlayedV1"

    /// The audit the button asked for has landed, and the intro never played.
    nonisolated static func shouldPlay(requested: Bool, alreadyPlayed: Bool, hasAudit: Bool) -> Bool {
        requested && hasAudit && !alreadyPlayed
    }

    /// The moment in full, a cross-fade under Reduce Motion, nothing under
    /// VoiceOver. Never the short form: it plays once.
    nonisolated static func variant(voiceOver: Bool, reduceMotion: Bool) -> StairMomentVariant {
        if voiceOver { return .none }
        return reduceMotion ? .crossFade : .full
    }

    static func hasPlayed(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: playedKey)
    }

    static func markPlayed(_ defaults: UserDefaults) {
        defaults.set(true, forKey: playedKey)
    }
}

/// Degree mode before any audit: the page's title and one button. Nothing is
/// read from Penn until the student taps it, and the tap is their own ask, so
/// the portal may type the saved PennKey and Duo may push. While the read runs
/// the button waits and the status line says what Penn is doing (reading,
/// approve the Duo push, finish signing in); a failure leaves the button to
/// try again.
///
/// The title is "Degree", the tile's word, capitalised like Classes and
/// Reminders; the button's words are Marco's. The page used to be the
/// conversation with an empty stair header and a "read path@penn" capsule.
struct DegreeStartPage: View {
    @EnvironmentObject var state: AppState
    let onAudit: () -> Void

    static let title = "Degree"
    static let buttonTitle = "Audit my degree"

    private var busy: Bool {
        switch state.degreeStatus {
        case .reading, .waitingForDuo, .finishSigningIn: return true
        default: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SmoothFormHeader(title: Self.title, accent: .smoothLemon, spark: .smoothCobalt)
            Spacer(minLength: 24)
            Button(action: onAudit) {
                HStack(spacing: 10) {
                    if busy {
                        ProgressView().controlSize(.small).tint(Color.smoothInk)
                    }
                    Text(Self.buttonTitle)
                        .font(.lhfSans(18, weight: .semibold))
                        .foregroundStyle(Color.smoothInk)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Color.smoothLemon,
                            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(DegreePressStyle())
            .disabled(busy)
            .accessibilityLabel(Self.buttonTitle)
            DegreeStatusLine()
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
            Spacer(minLength: 24)
            Spacer(minLength: 24)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.smoothPaper.ignoresSafeArea())
    }
}

/// The press feel of the more grid's tiles, for the degree pages' large
/// buttons (`MoreGridView`'s own style is private to its file).
struct DegreePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
