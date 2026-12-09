import SwiftUI
import LowHangingFruitKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The more tab's "reminders" page (2026-12-08): the global reminder
/// settings, then the per-class notifications. Marco split Profile into the
/// more grid's tiles that day, copying ChatGPT's grid page; this tile holds
/// what Profile called "reminders" and "notifications".
///
/// Both sections moved verbatim: `remindersSection` out of `SettingsPage`
/// (due-date reminders on or off, the lead times, "turned in"
/// confirmations, the "notifications are off in system settings" line) and
/// `ProfileNotificationsSection` whole (the announcement "ai assist" opt-out,
/// per-class reminders, lead times, announcements on the dashboard, items
/// with nothing to submit). They stay one page, global first, because every
/// class row inherits the global times until it is given its own, and the
/// notifications section's own comments are written around that order.
///
/// `docs/PRIVACY.md` names this page as where the "ai assist" opt-out lives
/// (More → reminders → notifications); moving the switch means changing
/// that sentence in the same commit.
struct RemindersPage: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var scheduler: NotificationScheduler

    var body: some View {
        Form {
            Section {
                SmoothFormHeader(
                    title: "Reminders",
                    accent: .smoothCobalt,
                    spark: .smoothTomato
                )
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            .listRowSeparator(.hidden)

            remindersSection
            ProfileNotificationsSection()
        }
        .formStyle(.grouped)
        .font(.lhfSecondary(15))
        .foregroundStyle(Color.smoothInk)
        .smoothFormChrome(accent: .smoothCobalt)
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .task {
            await scheduler.refreshAuthStatus()
        }
        .lhfSheetTheme()
        .frame(minWidth: 360, minHeight: 420)
    }

    // MARK: Reminders

    /// The **global** reminder configuration: whether due-date reminders run at
    /// all and which lead times they use. v4's Profile tab
    /// adds a per-class layer that inherits from exactly these values and
    /// overrides them class by class, which is why they stay in Settings rather
    /// than following the class list over to Profile — this is the default a
    /// student sets once, not the per-course tuning they revisit.
    @ViewBuilder
    private var remindersSection: some View {
        Section {
            Toggle("due-date reminders", isOn: Binding(
                get: { scheduler.isEnabled },
                set: { newValue in
                    Task {
                        await scheduler.setEnabled(newValue)
                        // Saving the switch is not enough: with the app
                        // backgrounded while still on this page, nothing else
                        // re-plans until the student is back on the dashboard
                        // (`ContentView` reschedules when its path empties).
                        // Same path the per-class switches use. Runs after the
                        // await so the permission answer is in; turning
                        // reminders off makes it a no-op, since `setEnabled`
                        // has already cleared what was pending.
                        scheduler.rescheduleAfterPreferenceChange()
                    }
                }
            ))

            if scheduler.isEnabled {
                if scheduler.authStatus == .denied {
                    Label("notifications are off in system settings.", systemImage: "bell.slash")
                        .font(.lhfSecondary(12))
                        .foregroundStyle(Color.v2DateText)
                    Button("open settings") { openSystemNotificationSettings() }
                } else {
                    ForEach(NotificationScheduler.LeadOffset.offered) { offset in
                        Toggle(offset.label, isOn: Binding(
                            get: { scheduler.leadOffsets.contains(offset) },
                            set: {
                                scheduler.setOffset(offset, on: $0)
                                // Same reason as the master switch above.
                                scheduler.rescheduleAfterPreferenceChange()
                            }
                        ))
                    }

                    // All five off is a saved choice ("no lead-time reminders"),
                    // and it looks identical to a list nobody has set up yet.
                    // Same words, icon and colour as the per-class list.
                    if !scheduler.hasActiveLeadTimes {
                        Label("no reminder times", systemImage: "exclamationmark.triangle")
                            .font(.lhfSecondary(12))
                            .foregroundStyle(Color.v2SpineAmber)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Toggle("\u{201C}turned in\u{201D} confirmations", isOn: Binding(
                        get: { scheduler.turnedInEnabled },
                        set: { scheduler.setTurnedInEnabled($0) }
                    ))

                }
            }
        } header: {
            SmoothSectionHeader("reminders", accent: .smoothCobalt)
        }
        .smoothSectionBackground(.smoothTomato)
    }

    private func openSystemNotificationSettings() {
#if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
#elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
            NSWorkspace.shared.open(url)
        }
#endif
    }
}
