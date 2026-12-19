import SwiftUI
import LowHangingFruitKit

/// The "classes" page (2026-12-08; the more tab's tile, home's header menu
/// item since 2026-12-11): the Canvas and Gradescope
/// accounts, then the class list. Marco, copying ChatGPT's grid page, split
/// the one Profile page into tiles and asked for this one to hold "canvas,
/// gradescope and the classes you have selected from settings".
///
/// Every row here moved verbatim out of `SettingsPage`, which was Profile
/// until that day: the accounts section (connect, disconnect, "sign in to
/// canvas", "update password", "save pennkey", the laptop row, the server
/// deletion's retry line, and the DEBUG sign-in health and sync lines under
/// their account rows), and `ProfileClassesSection` with its "add recurring
/// task" sheet. The two live together because both answer "what is Smooth
/// reading for me"; the reminder settings went to `RemindersPage` and the
/// app's own preferences to `SettingsPage`.
///
/// The disconnect confirmation, the PennKey sheet and the sign-in rules are
/// unchanged, and so are the pure helpers the tests call
/// (`healthLines`, `showsSignInToCanvas`, `showsSavePennKey`); only their
/// owner's name changed. It owns no `NavigationStack`: it is pushed onto the
/// dashboard's (`ContentView.DashRoute.classes`). Its class list had a degree
/// row until 2026-12-11, when degree mode became the bar's third tab.
struct ClassesPage: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showRecurring = false
    /// Which service the "are you sure" confirmation is up for, if any.
    /// Disconnecting throws away a login the user can only get back by passing
    /// SSO again, so it asks first.
    @State private var disconnecting: DisconnectTarget?
    /// Presents `PennKeyCredentialsSheet` — set true by the "stay signed in"
    /// toggle's own binding when it's flipped ON (the sheet's own save is
    /// what actually calls `AppState.enableStayLoggedIn`; see
    /// `stayLoggedInRows`) and by its "update password" button after a
    /// rejection.
    @State private var showStayLoggedInSheet = false
    /// Whether a PennKey is on file, read from the Keychain once on appearing
    /// and again when `PennKeyCredentialsSheet` closes, never from `body`.
    /// `nil` until the first read, so the "save pennkey" row cannot flash up
    /// for the student who already has one saved.
    @State private var pennKeyCredentialSaved: Bool?
    /// Shown under the accounts rows when the server-side delete that
    /// disconnecting Canvas triggers didn't go through.
    @State private var backendDataDeletionError: String?

    enum DisconnectTarget: String, Identifiable {
        case canvas, gradescope
        var id: String { rawValue }
        /// Used only in the confirmation's title, which the app writes in
        /// lowercase like every other title; no place that needs capitals
        /// reads it.
        var label: String { self == .canvas ? "canvas" : "gradescope" }
        var message: String {
            switch self {
            case .canvas:
                return "removes your canvas login and saved password from this phone, and deletes your class data from smooth's server."
            case .gradescope:
                return "removes your gradescope login and its synced work."
            }
        }
    }

    var body: some View {
        Form {
            Section {
                SmoothFormHeader(
                    title: "Classes",
                    accent: .smoothTeal,
                    spark: .smoothGrape
                )
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            .listRowSeparator(.hidden)

            Section {
                if state.isPreviewMode {
                    // Every row below calls `restartOnboarding()`, which
                    // silently drops preview mode — the reviewer's only way
                    // to see a populated app without Penn SSO, which they
                    // cannot pass. Left as two ordinary rows, "canvas" would
                    // read "not connected" in preview (there's no real
                    // login), so a reviewer poking at Profile the way
                    // REVIEW_NOTES.md tells them to would tap it expecting
                    // to see connection status and get ejected instead, with
                    // no way back short of reinstalling. One clearly-labelled
                    // exit, so leaving the demo is always deliberate. See
                    // `c999c38` — this collapsed row is that same fix,
                    // restored after a later Settings/Profile merge dropped
                    // it along with the rest of the old two-row layout.
                    Button {
                        dismiss()
                        state.restartOnboarding()
                    } label: {
                        Label("exit preview", systemImage: "arrow.right.circle")
                    }
                } else {
                    accountRow(label: "canvas",
                               connected: state.isCanvasConnected,
                               working: state.isLoading || state.isCanvasDiscoveryLoading,
                               disconnect: .canvas)
                    signInToCanvasRow
                    // Debug builds only (see `signInHealthRows`): back directly
                    // under the canvas row, where they sat before the copy cut
                    // of 2026-10-10 moved them into a collapsed disclosure.
                    // The co-owner asked for them in plain view again. A
                    // Release build never compiles them, so no student sees
                    // any of it.
                    //
                    // Since 2026-10-20 they are also behind
                    // `FeatureFlags.profileDiagnostics`, off at the owner's
                    // request ("I just don't want the debug diagnostics to be
                    // visible to the user in this version"); flipping the
                    // flag brings them back in a debug build.
                    #if DEBUG
                    if FeatureFlags.profileDiagnostics {
                        signInHealthRows
                    }
                    #endif
                    accountRow(label: "gradescope",
                               connected: state.isGradescopeConnected,
                               working: state.isGradescopeLoading,
                               disconnect: .gradescope)
                    // Same flag as the sign-in lines above: the ed status and
                    // the three sync summaries are off since 2026-10-20.
                    #if DEBUG
                    if FeatureFlags.profileDiagnostics {
                        edDiscussionStatusRow
                    }
                    if FeatureFlags.profileDiagnostics {
                        syncSummaryRows
                    }
                    #endif
                    stayLoggedInRows
                    savePennKeyRow
                    // Only while a pairing key is held; pairing starts from
                    // the laptop's QR code.
                    ProfileLaptopRow()
                    if let backendDataDeletionError {
                        Label(backendDataDeletionError, systemImage: "exclamationmark.triangle")
                            .font(.lhfSecondary(12))
                            .foregroundStyle(Color.smoothTomatoInk)
                    }
                }
            } header: {
                SmoothSectionHeader("accounts", accent: .smoothCobalt)
            }
            .smoothSectionBackground(.smoothTeal)

            ProfileClassesSection { showRecurring = true }
        }
        .formStyle(.grouped)
        .font(.lhfSecondary(15))
        .foregroundStyle(Color.smoothInk)
        .smoothFormChrome(accent: .smoothTeal)
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .sheet(isPresented: $showRecurring) {
            RecurringTaskSheet().environmentObject(state)
        }
        .sheet(isPresented: $showStayLoggedInSheet) {
            PennKeyCredentialsSheet().environmentObject(state)
        }
        .alert(item: $disconnecting) { target in
            Alert(
                title: Text("disconnect \(target.label)?"),
                message: Text(target == .canvas && state.calendarSync.provider != nil
                              ? target.message + " " + CalendarSyncCopy.canvasDisconnectAddition
                              : target.message),
                primaryButton: .destructive(Text("disconnect")) {
                    switch target {
                    case .canvas:
                        state.disconnectCanvas()
                        // `delete-account` removes the laptop links on the
                        // server; the key and change times go from this phone.
                        state.forgetPairedLaptopLocally()
                        deleteServerData()
                    case .gradescope:
                        state.disconnectGradescope()
                    }
                },
                secondaryButton: .cancel()
            )
        }
        .task {
            state.refreshPairedLaptop()
            refreshPennKeyCredentialSaved()
        }
        .onChange(of: showStayLoggedInSheet) { _, _ in
            refreshPennKeyCredentialSaved()
        }
        .lhfSheetTheme()
        .frame(minWidth: 360, minHeight: 420)
    }

    /// "Delete my class data" used to be its own button (under
    /// troubleshooting, which is gone). It now rides on disconnecting
    /// Canvas: the student who takes their Canvas login off the device is
    /// the student who wants their server rows gone too, and docs/PRIVACY.md
    /// says so. A failure is reported here rather than swallowed, since
    /// the disconnect itself has already happened by then.
    ///
    /// The line is the truth about what happens next, and no longer asks the
    /// student to do anything: a request that did not get through is
    /// remembered and retried by the app (`PendingBackendDeletion`), so the
    /// old instruction to reconnect and disconnect again was wrong, and
    /// following it would have cancelled the retry. It shows only while that
    /// retry is still pending. A refusal no retry will change drops the
    /// record, and a line promising a retry would then be false.
    private func deleteServerData() {
        guard BackendServices.client != nil else { return }
        backendDataDeletionError = nil
        Task {
            if !(await state.deleteBackendData()), PendingBackendDeletion.isPending() {
                backendDataDeletionError = "couldn't reach smooth \u{00B7} will retry"
            }
        }
    }

    /// The pure text behind `signInHealthRows`, split out so a test can pin
    /// the wording and the "nothing secret on screen" rule without a Keychain
    /// or an `AppState`. Inputs are booleans, one date and the persisted
    /// renewal summary (outcome word, time, context), never cookies, URLs or
    /// credentials, so no line here can carry one. `locale` and `timeZone`
    /// are parameters only so a test can fix them; the app passes the
    /// student's own.
    ///
    /// The Duo line is left out until the first cookie read has finished
    /// (`hasReadDuo`): before that there is nothing to report, and "not
    /// trusted yet" would be a claim the app hasn't checked.
    nonisolated static func healthLines(passwordSaved: Bool,
                                        passwordRejected: Bool,
                                        awaitingDuo: Bool,
                                        hasReadDuo: Bool,
                                        duoTrustExpiry: Date?,
                                        lastRenewalSummary: String?,
                                        locale: Locale = .current,
                                        timeZone: TimeZone = .current) -> [String] {
        var lines: [String] = []
        lines.append(passwordLine(saved: passwordSaved,
                                  rejected: passwordRejected,
                                  awaitingDuo: awaitingDuo))
        if let duo = duoLine(hasRead: hasReadDuo, expiry: duoTrustExpiry) {
            lines.append(duo)
        }
        if let renewal = lastRenewalLine(fromSummary: lastRenewalSummary,
                                         locale: locale,
                                         timeZone: timeZone) {
            lines.append(renewal)
        }
        return lines
    }

    /// The password line. Having a password in the Keychain is not the same as
    /// it working: after Penn rejects it (the "update password" banner) or
    /// while Duo is waiting on the student, "smooth signs in for you" would be
    /// untrue, so those two states say what is actually going on. Rejection
    /// wins when both are set, since it is the one the student has to act on
    /// first. Both only matter when a password is saved at all.
    nonisolated static func passwordLine(saved: Bool, rejected: Bool, awaitingDuo: Bool) -> String {
        guard saved else {
            return "no pennkey password saved \u{2014} you'll sign in by hand when canvas logs you out"
        }
        if rejected {
            return "pennkey password saved \u{2014} penn rejected it, update it below"
        }
        if awaitingDuo {
            return "pennkey password saved \u{2014} duo needs you to sign in once"
        }
        return "pennkey password saved \u{2014} smooth signs in for you"
    }

    /// The Duo line, or `nil` before the first cookie read. `expiry` is only
    /// used as "a live Duo cookie exists", which is the trusted / not trusted
    /// decision. No date is shown on purpose: the cookie's own expiry is
    /// about 399 days out, but Penn's remember window is about 30 days and
    /// is enforced server-side, so printing the cookie date would promise
    /// trust more than a year too long.
    nonisolated static func duoLine(hasRead: Bool, expiry: Date?) -> String? {
        guard hasRead else { return nil }
        guard expiry != nil else {
            return "duo: not trusted yet \u{2014} tap yes, this is my device next time duo asks"
        }
        return "duo remembers this phone \u{2014} penn asks again about every 30 days"
    }

    /// The last-sign-in line, rendered from the persisted summary
    /// ("<outcome> \u{00B7} <yyyy-MM-dd HH:mm> \u{00B7} <foreground|background>",
    /// see `AppState.renewalSummary`) so the stored format stays what the
    /// retry policy parses. The raw case name ("landedOnLoginPage") means
    /// nothing to a student, so it is mapped to plain words, and the stored
    /// POSIX timestamp is re-parsed and shown in the student's own locale.
    /// `nil` when there is no summary or its outcome is unrecognised; a
    /// missing or unreadable time or context just drops that part rather than
    /// hiding the outcome.
    nonisolated static func lastRenewalLine(fromSummary summary: String?,
                                            locale: Locale,
                                            timeZone: TimeZone) -> String? {
        guard let summary, let kind = AppState.renewalOutcomeKind(fromSummary: summary) else {
            return nil
        }
        let fields = summary.components(separatedBy: " \u{00B7} ")
        var line = "last silent sign-in: \(AppState.plainRenewalDescription(kind: kind))"
        if fields.count > 1 {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.timeZone = timeZone
            parser.dateFormat = "yyyy-MM-dd HH:mm"
            if let date = parser.date(from: fields[1]) {
                let display = DateFormatter()
                display.locale = locale
                display.timeZone = timeZone
                display.dateStyle = .medium
                display.timeStyle = .short
                line += ", \(display.string(from: date))"
            }
        }
        if fields.count > 2, let context = AppState.RenewalContext(rawValue: fields[2]) {
            line += context == .background ? " (in the background)" : " (foreground)"
        }
        return line
    }

    #if DEBUG
    // Every row in this block is off since 2026-10-20 behind
    // `FeatureFlags.profileDiagnostics` (see the call sites in `body`); the
    // views stay so the flag is a one-line way back.

    /// Read-only sign-in health (Penn only, shown while Canvas is connected):
    /// is a PennKey password saved, is Duo trusting this phone, and how the
    /// last silent sign-in went. The old troubleshooting section was removed
    /// in 56fdefa, so an affected student could only describe a banner ("it
    /// logged me out"); these three lines are what tells the sign-out causes
    /// apart (docs/SIGNOUT_INVESTIGATION.md). No buttons and no secrets: the
    /// summaries are outcome words and times, never a cookie value, URL or
    /// credential.
    ///
    /// Debug builds only, directly under the canvas account row. The copy
    /// cut of 2026-10-10 moved them into a collapsed "sign-in diagnostics"
    /// disclosure because a student read them as a "whole yap about Canvas";
    /// on 2026-10-18 the co-owner asked for them back in plain view, as they
    /// were at `ba75e97`. The `#if DEBUG` is what keeps a student from ever
    /// seeing them, so the wrong fix is un-gating them, and the other wrong
    /// fix is deleting the strings: `SignInHealthTests` pins them. The one
    /// thing a student can act on, a rejected password, has its own line and
    /// its "update password" button in `stayLoggedInRows`.
    @ViewBuilder
    private var signInHealthRows: some View {
        if showsSignInHealth {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Self.healthLines(passwordSaved: state.isPennKeyPasswordSaved,
                                         passwordRejected: state.autoLoginDisabledReason != nil,
                                         awaitingDuo: state.autoLoginAwaitingDuo,
                                         hasReadDuo: state.hasRefreshedDuoSummary,
                                         duoTrustExpiry: state.duoTrustExpiry,
                                         lastRenewalSummary: state.lastSilentRenewalSummary),
                        id: \.self) { line in
                    Text(line)
                        .font(.lhfSecondary(12))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var showsSignInHealth: Bool {
        state.isCanvasConnected && state.canvasInstallation.id == CanvasInstallation.penn.id
    }

    /// The Ed Discussion status, under the gradescope row in debug builds
    /// (where it sat at `ba75e97`). Read-only on purpose: Ed is signed in
    /// through the Canvas login with nothing for the student to do, so a
    /// button here would have nothing to press. Penn only, since ingestion is
    /// (`refreshCourseKnowledge`).
    private var showsEdDiscussionStatus: Bool {
        FeatureFlags.edDiscussion && state.canvasInstallation.id == CanvasInstallation.penn.id
    }

    @ViewBuilder
    private var edDiscussionStatusRow: some View {
        if showsEdDiscussionStatus {
            VStack(alignment: .leading, spacing: 2) {
                Label("ed discussion", systemImage: "bubble.left.and.text.bubble.right")
                Text(state.edDiscussionStatus ?? "checks your classes' ed pages after canvas syncs")
                    .font(.lhfSecondary(12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// The last announcement sync, Ed task pass and course-material sync, one
    /// read-only line each (counts and words only; see
    /// `AppState.lastAnnouncementSyncSummary`, `lastEdTaskSyncSummary`,
    /// `lastCourseKnowledgeSyncSummary`). Debug builds only, with the other
    /// sign-in diagnostics: they were first inside a collapsed "sign-in
    /// diagnostics" disclosure (2026-10-19), and when the accounts section took
    /// those rows back into plain view (2026-10-18, the other line of work) they
    /// came along. They must never be reachable from a Release build: a
    /// student reads them as a "whole yap".
    @ViewBuilder
    private var syncSummaryRows: some View {
        syncSummaryRow(label: "announcements", icon: "megaphone", summary: state.lastAnnouncementSyncSummary)
        syncSummaryRow(label: "ed tasks", icon: "bubble.left.and.text.bubble.right", summary: state.lastEdTaskSyncSummary)
        syncSummaryRow(label: "course material", icon: "books.vertical", summary: state.lastCourseKnowledgeSyncSummary)
    }

    private func syncSummaryRow(label: String, icon: String, summary: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(label, systemImage: icon)
            Text(summary ?? "not run yet")
                .font(.lhfSecondary(12))
                .foregroundStyle(.secondary)
        }
    }
    #endif

    /// Whether the accounts section offers "sign in to canvas": Canvas counts
    /// as connected (a calendar feed is saved) but no login session is, and
    /// this is not the reviewer's preview. Pure so a test can pin it.
    ///
    /// `isLinkOnly` is `AppState.canvasIsLinkOnly`, which already excludes
    /// fixture data; preview is checked again here because the section hides
    /// every account row in preview and "exit preview" is that mode's only
    /// way out.
    nonisolated static func showsSignInToCanvas(isLinkOnly: Bool, isPreviewMode: Bool) -> Bool {
        isLinkOnly && !isPreviewMode
    }

    /// A way back into the Canvas login when none is saved. It ships in
    /// Release. In this state `SessionCookieStore.isExpired` is false (it
    /// needs something saved to call it expired), so the dashboard raises no
    /// "reconnect canvas" banner, and Grade Watcher's own "reconnect canvas"
    /// button, the only other route here, went away with the grades button on
    /// 2026-10-18. Without this row a student whose saved session was deleted,
    /// or who pasted a calendar link, has a dashboard that still lists work
    /// from the feed and no way to get the login back (auto-submitted state,
    /// "turned in" notices and ask's course material all need it) short of
    /// disconnecting Canvas and starting over. The wrong fix is to make the
    /// "canvas" row itself reconnect: that row's tap means disconnect once
    /// Canvas shows "connected", and it must keep meaning that.
    ///
    /// Same hand-off as `accountRow`: leave the page, then restart onboarding
    /// at the Canvas step.
    @ViewBuilder
    private var signInToCanvasRow: some View {
        if Self.showsSignInToCanvas(isLinkOnly: state.canvasIsLinkOnly, isPreviewMode: state.isPreviewMode) {
            Button("sign in to canvas") {
                dismiss()
                state.restartOnboarding(for: .canvas)
            }
        }
    }

    /// "Stay signed in" repair row, inside the "accounts" section. The
    /// password itself is only ever entered in `PennKeyCredentialsSheet`,
    /// offered after an interactive Canvas login; this row appears only when
    /// Penn rejected the stored password and auto-login switched itself off.
    @ViewBuilder
    private var stayLoggedInRows: some View {
        // No on/off toggle any more (owner's call, 2026-09-24): staying
        // signed in is simply how Smooth works once a password has been
        // saved from the sign-in offer. What remains is the repair path —
        // without it a rejected password could never be re-entered.
        if state.autoLoginDisabledReason != nil {
            // The stored reason (`AppState.noteAutoLoginRejected`) is a whole
            // sentence; the row only needs to say what happened, and the
            // button under it says what to do.
            Text("pennkey password rejected")
                .font(.lhfSecondary(12))
                .foregroundStyle(Color.smoothTomatoInk)
            Button("update password") {
                showStayLoggedInSheet = true
            }
        }
    }

    /// Whether the accounts section offers "save pennkey": Canvas is connected
    /// at Penn and no PennKey is on file. Pure so a test can pin it.
    ///
    /// The password vault used to be reachable from exactly one place, the
    /// "update password" button, and that appears only after Penn has
    /// rejected a password that was saved. A student who skipped or lost the
    /// save (the automatic one after a Canvas sign-in can fail, and says so
    /// once) had no way to put a PennKey back, so every Duo-free renewal was
    /// off for good. Penn only, because the sheet asks for a PennKey and no
    /// other school may ever see it. The wrong fix is to show it whenever
    /// `autoLoginDisabledReason` is set: a rejection already has its own row,
    /// and a missing credential is a different state.
    ///
    /// `saveFailed` covers the one case "nothing on file" missed. When a
    /// Keychain write fails, the dashboard's status line says "couldn't save
    /// pennkey, try again in profile", and a student who already had an older
    /// password saved was sent here to find no row, because a credential was
    /// still on file. The same row now also appears while the last save
    /// failed; a successful re-save through the sheet clears the flag. The
    /// wrong fix is a second, differently worded row for the retry: it is
    /// the same action, and the copy stays minimal.
    nonisolated static func showsSavePennKey(
        installation: CanvasInstallation,
        isCanvasConnected: Bool,
        credentialSaved: Bool,
        saveFailed: Bool
    ) -> Bool {
        installation.id == CanvasInstallation.penn.id && isCanvasConnected && (!credentialSaved || saveFailed)
    }

    @ViewBuilder
    private var savePennKeyRow: some View {
        if let saved = pennKeyCredentialSaved,
           Self.showsSavePennKey(installation: state.canvasInstallation,
                                 isCanvasConnected: state.isCanvasConnected,
                                 credentialSaved: saved,
                                 saveFailed: state.credentialSaveFailed) {
            Button("save pennkey") {
                showStayLoggedInSheet = true
            }
        }
    }

    private func refreshPennKeyCredentialSaved() {
        pennKeyCredentialSaved = PennKeyCredentialStore.hasCredentials
    }

    /// One tappable source row. Its trailing status says what is true; tapping
    /// the row performs the only relevant action: connect or disconnect.
    private func accountRow(label: String,
                            connected: Bool,
                            working: Bool,
                            disconnect target: DisconnectTarget) -> some View {
        Button {
            guard !working else { return }
            if connected {
                disconnecting = target
            } else {
                dismiss()
                state.restartOnboarding(for: target == .canvas ? .canvas : .gradescope)
            }
        } label: {
            HStack(spacing: 10) {
                if working {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: connected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(connected ? Color.smoothTeal : Color.smoothMuted)
                }
                Text(label)
                    .foregroundStyle(Color.smoothInk)
                Spacer()
                Text(working ? "checking" : (connected ? "connected" : "not connected"))
                    .font(.lhfSecondary(12, weight: .medium))
                    .foregroundStyle(Color.smoothMuted)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
        .buttonStyle(.plain)
        .disabled(working)
        .accessibilityElement(children: .combine)
        .accessibilityHint(connected ? "double tap to disconnect" : "double tap to connect")
    }
}
