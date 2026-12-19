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
    let runSync: () async -> Void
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

            if let provider = state.calendarSync.provider {
                connectedSection(provider)
            } else {
                connectSection
            }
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
            CalendarChoicePicker(
                options: CalendarSyncChoice.options(classesAvailable: state.calendarClassesAvailable),
                selection: Binding(
                    get: { state.calendarSync.choice.effective(classesAvailable: state.calendarClassesAvailable) },
                    set: { choice in
                        state.setCalendarChoice(choice)
                        Task { await runSync() }
                    }))
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))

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

/// The capsule switch over only the options on offer. `SmoothSegmentPicker`
/// draws every case of its enum, and "classes + exams" must not be drawn
/// while classes are unavailable; this draws the same switch (the same
/// `SmoothSegmentStyle`) over a given list.
struct CalendarChoicePicker: View {
    let options: [CalendarSyncChoice]
    @Binding var selection: CalendarSyncChoice

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isActive = option == selection
                Text(option.label)
                    .font(.lhfSans(14, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? SmoothSegmentStyle.selectedText : SmoothSegmentStyle.unselectedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background {
                        if isActive { Capsule().fill(SmoothSegmentStyle.selectedFill) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard option != selection else { return }
                        lhfHapticLight()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = option }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
            }
        }
        .frame(maxWidth: .infinity)
        .background(SmoothSegmentStyle.track, in: Capsule())
        .overlay { Capsule().stroke(SmoothSegmentStyle.trackStroke, lineWidth: SmoothSegmentStyle.trackStrokeWidth) }
    }
}
