import SwiftUI
import LowHangingFruitKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
#if os(macOS)
import ServiceManagement
#endif

/// Settings (2026-12-08): the page behind the gear at the top right of the
/// more tab, in the manner of ChatGPT's. Until that day this type was the
/// whole of Profile; Marco split Profile into the more grid's tiles and
/// asked for a settings page holding "appearance, ambassador mode, send
/// feedback, privacy policy", in that order. The rows of the old page that
/// have no tile of their own follow them, so nothing was dropped: your name,
/// iCloud sync (with "open at login" on the Mac), the connected-agent rows,
/// and the DEBUG testing section. The accounts and the class list went to
/// `ClassesPage`; reminders and notifications to `RemindersPage`.
///
/// Every row kept its copy and its behaviour; only the order and the page
/// changed. "send feedback" is no longer the last row, which the
/// 2026-10-27 rule asked of Profile: Marco's list puts it third here, and
/// `VisualStructureTests` pins this page's order instead.
///
/// It owns no `NavigationStack`; it is pushed onto the dashboard's
/// (`ContentView.DashRoute.settings`), and `-LHFShowSettings` lands on it.
struct SettingsPage: View {
    @EnvironmentObject var state: AppState
    /// Ambassador mode's state, for the one row below that opens it
    /// (`ambassadorSection`). Shared for the reason its doc comment gives.
    @ObservedObject private var ambassador = AmbassadorModel.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.feedbackFormURL) private var feedbackFormURL
    #if DEBUG
    /// Drives the "simulate canvas logout" DEBUG row below — `nil` result
    /// with `isRunning == false` is the row's resting state (never shown
    /// yet this launch); `isRunning` shows a spinner in its place; a
    /// non-nil result persists until the next tap, which resets it back to
    /// `nil` before the new attempt starts so a stale result never lingers
    /// alongside the fresh spinner.
    @State private var isSimulatingCanvasLogout = false
    @State private var simulateCanvasLogoutResult: String?
    /// Same resting/running/result shape as the pair above, for the
    /// "probe ed discussion" row (`AppState.probeEdDiscussionForTesting()`).
    @State private var isProbingEdDiscussion = false
    @State private var probeEdDiscussionResult: String?
    @State private var didCopyProbeEdDiscussionResult = false
    #endif
    #if os(macOS)
    /// Bumped after every `SMAppService` register/unregister call so the
    /// toggle below re-reads `.status` — that call doesn't publish anything
    /// itself, and the toggle's `get` has no other reason to be re-evaluated.
    @State private var loginItemRefreshNonce = 0
    #endif

    /// The one privacy policy the app already links to, beside the
    /// connected-agent switch (`AgentConnectionCopy.privacyURL`): one policy,
    /// one address, so the two rows can never point at different texts.
    nonisolated static let privacyPolicyURL = AgentConnectionCopy.privacyURL

    var body: some View {
        Form {
            Section {
                SmoothFormHeader(
                    title: "Settings",
                    accent: .smoothGrape,
                    spark: .smoothTeal
                )
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            .listRowSeparator(.hidden)

            // Marco's four, in his order (2026-12-08): appearance, ambassador
            // mode, send feedback, privacy policy.
            Section {
                Picker("appearance", selection: Binding(
                    get: { state.appearanceMode },
                    set: { state.setAppearanceMode($0) }
                )) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                SmoothSectionHeader("appearance", accent: .smoothCobalt)
            }
            .smoothSectionBackground(.smoothCobalt)

            ambassadorSection

            // The link is the live notice's when the manifest has one, else
            // the default form; no query parameters are ever added (see
            // `FeedbackForm`).
            Section {
                Button {
                    openURL(feedbackFormURL)
                } label: {
                    HStack {
                        Text("send feedback")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .foregroundStyle(Color.v2DateText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                SmoothSectionHeader("feedback", accent: .smoothCobalt)
            }
            .smoothSectionBackground(.smoothCobalt)

            // One row and no header: "privacy" over "privacy policy" would
            // say the same word twice, and the copy rule is the least text
            // that works.
            Section {
                if let url = URL(string: Self.privacyPolicyURL) {
                    Button {
                        openURL(url)
                    } label: {
                        HStack {
                            Text("privacy policy")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .foregroundStyle(Color.v2DateText)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .smoothSectionBackground(.smoothCobalt)

            // What the old Profile held that has no tile of its own, after
            // Marco's four (the master session's brief, 2026-12-08).
            Section {
                TextField("your name", text: Binding(
                    get: { state.userName },
                    set: { state.updateName($0) }
                ))
            } header: {
                SmoothSectionHeader("your name", accent: .smoothCobalt)
            }
            .smoothSectionBackground(.smoothLemon)

            iCloudSyncSection

            // "agent", its own section (Marco, 2026-11-11: "Connected agent
            // should be a different block in profile under agent"). It sat
            // inside accounts for a day, where the switch read as one more
            // account row. It followed accounts on Profile; since
            // 2026-12-08 accounts are on the classes page and this is here,
            // with the rest of what has no tile. Hidden while
            // `FeatureFlags.agentConnection` is off.
            if state.canUseAgentConnection {
                Section {
                    ProfileAgentRows()
                } header: {
                    SmoothSectionHeader(AgentConnectionCopy.sectionHeader, accent: .smoothCobalt)
                }
                .smoothSectionBackground(.smoothGrape)
            }

            // Debug builds only, last on the page (on Profile too). The
            // troubleshooting section was removed from
            // Settings on purpose so students never see it, but these two rows
            // compile out of every Release build and are the owner's only way
            // to run the Ed Discussion recon probe (docs/ED_DISCUSSION.md,
            // phase 0) and the silent-renewal simulation on a real device.
            //
            // Since 2026-10-20 the whole section is behind
            // `FeatureFlags.profileDiagnostics`, off at the owner's request:
            // he does not want the debug diagnostics visible in this
            // version. Flip the flag to get the section back in a debug
            // build; the rows below are untouched.
            #if DEBUG
            if FeatureFlags.profileDiagnostics {
                Section {
                    simulateCanvasLogoutRow
                    probeEdDiscussionRow
                } header: {
                    SmoothSectionHeader("testing (debug build only)", accent: .smoothCobalt)
                }
                .smoothSectionBackground(.smoothCobalt)
            }
            #endif
        }
        .formStyle(.grouped)
        .font(.lhfSecondary(15))
        .foregroundStyle(Color.smoothInk)
        .smoothFormChrome(accent: .smoothGrape)
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .lhfSheetTheme()
        .frame(minWidth: 360, minHeight: 420)
    }

    // MARK: Ambassador mode

    /// One row: "ambassador mode", with who is signed in or "sign in", that
    /// pushes `AmbassadorPage` (2026-11-09). A row and not the page's
    /// controls inline, because the page is a whole feature (a code, a daily
    /// post, numbers, a reminder schedule) and every other student, the ones
    /// who are not one of the founders' friends, should see one quiet line
    /// they can ignore. Second on this page since 2026-12-08, after
    /// appearance, because Marco listed it second; the more grid's
    /// ambassador tile went the same day, so this row and the header's
    /// "Ambassador" title are the ways in (`VisualStructureTests` pins the
    /// order).
    @ViewBuilder
    private var ambassadorSection: some View {
        Section {
            // A button and not a NavigationLink: the page is its own
            // destination (`path = [.ambassador]`, Marco 2026-11-22), so back
            // goes to the tab it was opened from and not through this page,
            // as it went to the dashboard and not through Profile before
            // 2026-12-08. A reminder tap and a `smooth://ambassador` link
            // take the same road (`AmbassadorModel.requestOpen`).
            Button {
                AmbassadorModel.shared.requestOpen()
            } label: {
                HStack {
                    Text("ambassador mode")
                    Spacer()
                    Text(ambassador.statusLine)
                        .font(.lhfSecondary(12, weight: .medium))
                        .foregroundStyle(Color.smoothMuted)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.v2DateText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            SmoothSectionHeader("ambassador", accent: .smoothCobalt)
        }
        .smoothSectionBackground(.smoothGrape)
    }

    // MARK: iCloud sync

    /// Settings → "Sync between my devices" (docs/LAPTOP_INTEGRATION_PLAN.md
    /// Tier 2), placed between Reminders and the macOS section so it reads
    /// as one more per-device preference rather than a headline feature —
    /// matching that plan's own caution to ship it "behind a Settings
    /// toggle... default off for one release."
    @ViewBuilder
    private var iCloudSyncSection: some View {
        Section {
            Toggle("sync between my devices", isOn: Binding(
                get: { state.cloudSyncEnabled },
                set: { state.setCloudSyncEnabled($0) }
            ))

            // Priority order matters here, not just presence: a toggle
            // flipped THIS session hasn't actually reconfigured
            // `assignmentStore` yet (see `AppState.cloudSyncEnabledAtLaunch`),
            // so "takes effect next launch" must win over both other lines —
            // otherwise a student who just turned sync on would see "Sync is
            // on" immediately, which isn't true until they relaunch.
            if state.cloudSyncEnabled != state.cloudSyncEnabledAtLaunch {
                Text("restart to apply")
                    .font(.lhfSecondary(12))
                    .foregroundStyle(Color.v2DateText)
            } else if state.cloudSyncEnabled, state.assignmentStore?.storageFailureReason != nil {
                // The store's own sentence (`AssignmentStore.storageFailureReason`)
                // is a paragraph about CloudKit; the student can do nothing
                // with it, so only the fact is shown.
                Text("icloud sync unavailable")
                    .font(.lhfSecondary(12))
                    .foregroundStyle(Color.smoothTomatoInk)
            }

            #if os(macOS)
            Toggle("open at login", isOn: Binding(
                get: {
                    _ = loginItemRefreshNonce
                    return SMAppService.mainApp.status == .enabled
                },
                set: { newValue in
                    if newValue {
                        try? SMAppService.mainApp.register()
                    } else {
                        try? SMAppService.mainApp.unregister()
                    }
                    loginItemRefreshNonce += 1
                }
            ))
            #endif

            if let notice = Self.syncSectionMessage(notice: state.syncNotice, error: state.error) {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.lhfSecondary(12))
                    .foregroundStyle(Color.smoothMarigoldInk)
            }
        } header: {
            SmoothSectionHeader("sync", accent: .smoothCobalt)
        }
        .smoothSectionBackground(.smoothCobalt)
    }

    /// What the sync section prints, or `nil` for nothing. The two inputs are
    /// `AppState.syncNotice` and `AppState.error`, whose sentences are written
    /// in sync code and carry system error text a student cannot act on, so
    /// the page shows one fixed line for any failure instead of repeating
    /// them. The scan's all-clear ("Canvas Scan connected. No recurring ...")
    /// also arrives through `syncNotice`; it is good news, drew a warning
    /// triangle, and is dropped here. It is recognised by its opening words
    /// because the sentence is assigned in `AppState.scanCanvasRequirements`,
    /// which this copy pass may not edit; `SettingsCopyTests` fails if the
    /// two ever drift apart. The error is looked at even when the notice is
    /// the all-clear, so a real failure is never hidden behind it.
    nonisolated static func syncSectionMessage(notice: String?, error: String?) -> String? {
        let failures = [notice, error]
            .compactMap { $0 }
            .filter { !$0.isEmpty && !$0.hasPrefix(scanAllClearNoticePrefix) }
        return failures.isEmpty ? nil : "couldn't sync"
    }

    /// The opening words of the scan's success notice; see `syncSectionMessage`.
    nonisolated static let scanAllClearNoticePrefix = "Canvas Scan connected"

    #if DEBUG
    /// Owner-only "stay signed in" test seam (CLAUDE.md's "stay signed in"
    /// section, and `AppState.simulateCanvasLogoutForTesting()`'s own doc
    /// comment for the mechanism). Testing that feature against a REAL
    /// expiry means waiting roughly a day for Canvas's cookie to age out;
    /// this button kills the session on the spot so the owner can watch the
    /// whole silent-renewal chain — cookie purge, IdP-session purge (Duo's
    /// own cookie deliberately spared), throttle reset, renewal attempt —
    /// run in one tap on a real phone with a real Canvas login. Compiles out
    /// of every Release build; nothing here is reachable by a student.
    @ViewBuilder
    private var simulateCanvasLogoutRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                runSimulateCanvasLogout()
            } label: {
                if isSimulatingCanvasLogout {
                    HStack {
                        ProgressView()
                        Text("simulating canvas logout…")
                    }
                } else {
                    Label("simulate canvas logout", systemImage: "bolt.slash")
                }
            }
            .buttonStyle(.borderless)
            .disabled(isSimulatingCanvasLogout)

            if let simulateCanvasLogoutResult, !isSimulatingCanvasLogout {
                Text(simulateCanvasLogoutResult)
                    .font(.lhfSecondary(12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A second tap while one attempt is still running is blocked by
    /// `.disabled(isSimulatingCanvasLogout)` above, rather than by anything
    /// in `AppState` — there's exactly one owner tapping this button, so a
    /// UI-level guard is enough; `CanvasSessionRenewer`'s own `isInFlight`
    /// guard (untouched by `resetThrottlesForTesting()`) would catch a
    /// genuine race anyway. The stale result is cleared before the new
    /// attempt starts, not after, so the row never shows an old string
    /// under a fresh spinner.
    private func runSimulateCanvasLogout() {
        simulateCanvasLogoutResult = nil
        isSimulatingCanvasLogout = true
        Task {
            let result = await state.simulateCanvasLogoutForTesting()
            simulateCanvasLogoutResult = result
            isSimulatingCanvasLogout = false
        }
    }

    /// Owner-only "probe ed discussion" row (CLAUDE.md's own name for this
    /// diagnostic) — see `AppState.probeEdDiscussionForTesting()`'s doc
    /// comment for what it actually does and the privacy rule it's built
    /// under (names only, never a storage/cookie value). Same
    /// resting/running/result shape as `simulateCanvasLogoutRow` above, plus
    /// a small "copy" button: the full report (per-course tab list, hop
    /// list, storage/cookie key names) is long enough that reading it off a
    /// phone screen is awkward, so `.textSelection(.enabled)` alone isn't
    /// enough to get it somewhere more useful.
    @ViewBuilder
    private var probeEdDiscussionRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                runProbeEdDiscussion()
            } label: {
                if isProbingEdDiscussion {
                    HStack {
                        ProgressView()
                        Text("probing ed discussion…")
                    }
                } else {
                    Label("probe ed discussion", systemImage: "bubble.left.and.text.bubble.right")
                }
            }
            .buttonStyle(.borderless)
            .disabled(isProbingEdDiscussion)

            if let probeEdDiscussionResult, !isProbingEdDiscussion {
                Text(probeEdDiscussionResult)
                    .font(.lhfSecondary(12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                Button {
                    copyProbeEdDiscussionResult()
                } label: {
                    Label(
                        didCopyProbeEdDiscussionResult ? "copied" : "copy probe result",
                        systemImage: didCopyProbeEdDiscussionResult ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.borderless)
                .font(.lhfSecondary(12))
            }
        }
    }

    /// Same single-flight guard as `runSimulateCanvasLogout` above, and the
    /// same reason for clearing the stale result before the new attempt
    /// starts rather than after.
    private func runProbeEdDiscussion() {
        probeEdDiscussionResult = nil
        didCopyProbeEdDiscussionResult = false
        isProbingEdDiscussion = true
        Task {
            let result = await state.probeEdDiscussionForTesting()
            probeEdDiscussionResult = result
            isProbingEdDiscussion = false
        }
    }

    /// Copies this row's own result string to the pasteboard. The old
    /// `copyDiagnostics()` this mirrored no longer exists on this page;
    /// the UIKit / AppKit branches are unchanged.
    private func copyProbeEdDiscussionResult() {
        guard let probeEdDiscussionResult else { return }
        #if canImport(UIKit)
        UIPasteboard.general.string = probeEdDiscussionResult
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(probeEdDiscussionResult, forType: .string)
        #endif
        didCopyProbeEdDiscussionResult = true
    }
    #endif
}
