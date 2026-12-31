import SwiftUI
import LowHangingFruitKit

/// Home's "Calendar" page (2026-12-19): connect Apple Calendar or Google
/// Calendar and choose what Smooth writes there. Not the old in-app month
/// grid, which is gone; this is the setting for the "Smooth" calendar that
/// `AppState.calendarSyncPass` keeps up to date.
///
/// The look is `RemindersPage`'s (title row, grouped form, section header,
/// tinted section background) in cobalt, this feature's colour. Words are
/// `CalendarSyncCopy`'s. A choice or a connect runs a pass at once through
/// `runSync`, which is the dashboard's own list handed in, so the page never
/// reads the ledger itself.
struct CalendarSyncPage: View {
    @EnvironmentObject var state: AppState
    /// The dashboard's own list, for the exam-weeks strip. Never the ledger.
    var items: [DashItem] = []
    let runSync: () async -> Void
    @State private var examWeeks: ExamWeeks.Strip?
    @State private var confirmingDisconnect = false
    @State private var working = false

    var body: some View {
        Form {
            Section {
                SmoothFormHeader(title: CalendarSyncCopy.pageTitle, accent: .smoothCobalt, spark: .smoothLemon)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            .listRowSeparator(.hidden)

            if let examWeeks {
                Section {
                    ExamWeeksStrip(strip: examWeeks)
                } header: {
                    SmoothSectionHeader(ExamWeeksStripCopy.header, accent: .smoothTomato)
                }
                .smoothSectionBackground(.smoothTomato)
            }

            if let provider = state.calendarSync.provider {
                connectedSection(provider)
            } else {
                connectSection
            }
        }
        // Computed here and not in `body`: it runs the exam detector over
        // every card (the badge-in-body trap).
        .task(id: items.map(\.id)) {
            #if DEBUG
            if let stored = ExamWeeksHarness.strip(arguments: ProcessInfo.processInfo.arguments) {
                examWeeks = stored
                return
            }
            #endif
            examWeeks = AppState.examWeekStrip(
                items: items, isPenn: state.canvasInstallation.id == CanvasInstallation.penn.id, now: Date(), timeZone: .current)
        }
        .formStyle(.grouped)
        .font(.lhfSecondary(15))
        .foregroundStyle(Color.smoothInk)
        .smoothFormChrome(accent: .smoothCobalt)
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
        .alert(CalendarSyncCopy.removeTitle, isPresented: $confirmingDisconnect) {
            Button(CalendarSyncCopy.remove, role: .destructive) { disconnect(removingEvents: true) }
            Button(CalendarSyncCopy.keep) { disconnect(removingEvents: false) }
            Button(CalendarSyncCopy.cancel, role: .cancel) {}
        }
        .lhfSheetTheme()
        .frame(minWidth: 360, minHeight: 420)
    }

    // MARK: Not connected

    private var connectSection: some View {
        Section {
            CalendarConnectButtons(working: working) { provider in connect(provider) }
        } header: {
            SmoothSectionHeader(CalendarSyncCopy.prompt, accent: .smoothCobalt)
        }
        .smoothSectionBackground(.smoothCobalt)
    }

    // MARK: Connected

    @ViewBuilder
    private func connectedSection(_ provider: CalendarProvider) -> some View {
        Section {
            Toggle(CalendarSyncCopy.examsToggle, isOn: Binding(
                get: { effectiveChoice.includesExams },
                set: { setChoice(exams: $0, classes: effectiveChoice.includesClasses) }))

            if state.calendarClassesAvailable {
                Toggle(CalendarSyncCopy.classesToggle, isOn: Binding(
                    get: { effectiveChoice.includesClasses },
                    set: { setChoice(exams: effectiveChoice.includesExams, classes: $0) }))
            }

            HStack {
                Text(CalendarSyncCopy.name(of: provider))
                Spacer()
                Button(CalendarSyncCopy.disconnect) { confirmingDisconnect = true }
                    .foregroundStyle(Color.smoothMuted)
            }

            if state.calendarSync.needsReconnect {
                HStack {
                    Text(CalendarSyncCopy.reconnectLine)
                        .font(.lhfSecondary(12))
                        .foregroundStyle(Color.v2DateText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(CalendarSyncCopy.reconnect) { connect(provider) }
                        .disabled(working)
                }
            }
        } header: {
            SmoothSectionHeader(CalendarSyncCopy.choiceHeader, accent: .smoothCobalt)
        }
        .smoothSectionBackground(.smoothCobalt)
    }

    // MARK: Actions

    private var effectiveChoice: CalendarSyncChoice {
        state.calendarSync.choice.effective(classesAvailable: state.calendarClassesAvailable)
    }

    private func setChoice(exams: Bool, classes: Bool) {
        state.setCalendarChoice(CalendarSyncChoice(exams: exams, classes: classes))
        Task { await runSync() }
    }

    private func connect(_ provider: CalendarProvider) {
        guard !working else { return }
        working = true
        Task {
            if await state.connectCalendar(provider) { await runSync() }
            working = false
        }
    }

    private func disconnect(removingEvents: Bool) {
        Task { await state.disconnectCalendar(removingEvents: removingEvents) }
    }
}

/// The two connect buttons, shared by the page and the onboarding block.
/// Google appears only when it is ready (`GoogleCalendarConfig.isReady`).
struct CalendarConnectButtons: View {
    var working: Bool
    var connect: (CalendarProvider) -> Void

    var body: some View {
        Button(CalendarSyncCopy.apple) { connect(.apple) }
            .disabled(working)
        if GoogleCalendarConfig.isReady {
            Button(CalendarSyncCopy.google) { connect(.google) }
                .disabled(working)
        }
    }
}
