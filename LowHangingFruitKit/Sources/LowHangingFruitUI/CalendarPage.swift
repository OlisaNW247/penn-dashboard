import SwiftUI
import LowHangingFruitKit

// MARK: – The calendar (2026-12-08, first draft)
//
// Marco asked for "a calendar view". The dashboard is already a chronological
// list (todo, all, prev), so a calendar earns its place only by showing what a
// list cannot: which days are heavy. That is why this is a month grid with a
// dot per item and the chosen day's cards under it, and not a third way of
// scrolling the same list. The layouts set aside (a week strip with an
// agenda, a scrolling term timeline) are footnotes on the design canvas of the
// same day. Marco's pick for where it lives (relayed the same night): a
// "calendar" tile on the more page that pushes `CalendarPage`, a page with
// its own title row like Classes and Reminders. Not on the home switch, and
// not a toggle inside "all". The host wiring (the tile, the route, the
// destination) is left to the merge, a few lines given in the commit message.
//
// What it draws, and why:
// - A dot per item, in its class's colour (`courseAccent(for:)`, the class
//   filter menu's own swatches, so the menu is the legend). A finished item
//   is a plain ring: done work still happened that day, but it should not
//   read as work. Cancelled items get no dot (they are not work either) and
//   are still listed under the grid with their caveat, as "all" lists them.
// - A past day that still holds open work has its number in the overdue ink.
//   That is the whole of "late" on the grid: no word, no badge.
// - Under the grid, the chosen day's cards are the dashboard's own cards
//   (`AssignmentCardView`, `DoneCardView`) with the dashboard's own actions,
//   so a swipe here completes work exactly as it does on home. The cards keep
//   their due-date tint; only the dots speak in class colours. Two colour
//   systems on one screen is a known cost: on a calendar the position already
//   says when, so the dot's colour is free to say which class.
//
// Known limit: the class palette has six colours and classes are hashed into
// it, so two classes can share a colour (in the sample data three do). The
// grid is still right about how much is due; only "which class" can blur.

/// What the list under the grid shows: one day, or the work with no date.
enum CalendarSelection: Hashable {
    case day(CalendarDay)
    case undated
}

/// The dashboard's card actions, bundled so the calendar takes the same ones
/// the timeline does (`TimelineSectionView`) without a dozen parameters. Every
/// one defaults to nothing, so a preview or a render can pass none.
struct CalendarActions {
    /// A swipe finished: take the card off (after its exit animation).
    var complete: (DashItem) -> Void = { _ in }
    /// A swipe was accepted: write the completion down now
    /// (`AssignmentCardView.onCommit`).
    var commit: (DashItem) -> Void = { _ in }
    /// "edit date" on an opened card.
    var edit: (DashItem) -> Void = { _ in }
    /// The student confirmed removing their own task.
    var remove: (DashItem) -> Void = { _ in }
    /// `undo` on a card a fact changed.
    var undo: (DashItem) -> Void = { _ in }
    /// "review and submit" on a card with an agent's draft.
    var reviewDraft: (DashItem) -> Void = { _ in }
    /// The first open of a card with an agent's draft.
    var draftOpened: (DashItem) -> Void = { _ in }
    /// A finished card tapped or swiped back to open (`DoneCardView`).
    var uncomplete: (DashItem) -> Void = { _ in }
}

/// The month grid and the chosen day's cards, with no scroll view of its own
/// (`CalendarPage` is the page around it, and gives it its scroll view and
/// title row), so the same grid could sit in another scrolling page later.
struct CalendarMonthView: View {
    /// The dashboard's items (`DashboardViewModel.items`): open and finished,
    /// already term-capped and with the sign-up backlog held back.
    let items: [DashItem]
    /// A class filter (a course key), nil for every class. Read only when
    /// `classFilterSelection` is nil.
    var classFilter: String? = nil
    /// The classes the filter menu offers, (key, display name), sorted by the
    /// caller as the dashboard sorts them. Empty, the default, draws no menu.
    var courses: [(key: String, name: String)] = []
    /// The filter as a binding the month row's menu can change. Given, it is
    /// what the grid filters by, and the dashboard's own menu and chip are
    /// drawn: the menu's coloured swatches are the dots' legend.
    var classFilterSelection: Binding<String?>? = nil
    var actions = CalendarActions()
    /// The clock and the student's calendar. Injectable so a render or a test
    /// can draw a fixed day; the app passes neither.
    var now: Date = Date()
    var calendar: Calendar = .current

    /// Nil means "the month today is in", so the grid follows the clock
    /// across midnight on the last of the month until the student pages.
    @State private var shownMonth: CalendarDay?
    /// Nil means `CalendarDays.defaultSelection` for the shown month.
    @State private var selection: CalendarSelection?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var today: CalendarDay { CalendarDay(now, calendar: calendar) }
    private var month: CalendarDay { shownMonth ?? today.firstOfMonth }

    var body: some View {
        let filter = classFilterSelection?.wrappedValue ?? classFilter
        let visible = CalendarMonthView.visibleItems(items, classFilter: filter)
        let grouped = CalendarDays.group(visible, calendar: calendar) { $0.due }
        let grid = CalendarDays.monthGrid(containing: month, calendar: calendar)
        let chosen = selection ?? .day(CalendarDays.defaultSelection(
            in: month, today: today, daysWithItems: Set(grouped.byDay.keys)))
        let undatedOpen = grouped.undated.filter { !$0.isCompleted }

        return VStack(alignment: .leading, spacing: 8) {
            monthHeader(chosen: chosen)
            if let selection = classFilterSelection, let key = selection.wrappedValue {
                ClassFilterChip(name: courses.first { $0.key == key }?.name ?? key) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { selection.wrappedValue = nil }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            weekdayRow
            monthGrid(grid, grouped: grouped, chosen: chosen)
                .id(month)
                .transition(.opacity)
                // Simultaneous, never `.gesture`: inside the dashboard's
                // ScrollView a plain drag would take the scroll from every
                // touch that starts on the grid (the trap `CompletionSwipe`
                // documents for the cards).
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24).onEnded { value in
                        let dx = value.translation.width, dy = value.translation.height
                        guard abs(dx) > 60, abs(dx) > 2 * abs(dy) else { return }
                        page(by: dx < 0 ? 1 : -1)
                    }
                )
            if !undatedOpen.isEmpty {
                undatedChip(count: undatedOpen.count, chosen: chosen)
                    .padding(.top, 2)
            }
            dayList(chosen: chosen, grouped: grouped, undated: undatedOpen)
                .padding(.top, 10)
        }
    }

    /// The dashboard's class filter, applied the way `ContentView` applies it
    /// to the timeline: the course key on the assignment, exactly.
    nonisolated static func visibleItems(_ items: [DashItem], classFilter: String?) -> [DashItem] {
        guard let classFilter else { return items }
        return items.filter { $0.assignment.course == classFilter }
    }

    // MARK: Header

    private func monthHeader(chosen: CalendarSelection) -> some View {
        HStack(spacing: 2) {
            Text(monthTitle)
                .font(.lhfSerif(22))
                .foregroundStyle(Color.smoothInk)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if shownMonth != nil || chosen != .day(today) {
                Button { jumpToToday() } label: {
                    Text("today")
                        .font(.lhfSans(13, weight: .medium))
                        .foregroundStyle(Color.smoothInk)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(SmoothSegmentStyle.track, in: Capsule())
                        .overlay { Capsule().stroke(SmoothSegmentStyle.trackStroke, lineWidth: 1) }
                        .contentShape(Rectangle().inset(by: -7))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 4)
            }
            chevron("chevron.left", label: "previous month") { page(by: -1) }
            chevron("chevron.right", label: "next month") { page(by: 1) }
            if let selection = classFilterSelection, !courses.isEmpty {
                ClassFilterMenu(courses: courses, selection: selection)
                    .padding(.leading, 6)
            }
        }
    }

    /// "december", or "january 2027" once the month is in another year.
    private var monthTitle: String {
        let names = calendar.standaloneMonthSymbols
        let name = names.indices.contains(month.month - 1) ? names[month.month - 1] : ""
        let title = month.year == today.year ? name : "\(name) \(month.year)"
        return title.lowercased()
    }

    private func chevron(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.smoothInk)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var weekdayRow: some View {
        HStack(spacing: 2) {
            ForEach(Array(CalendarDays.weekdayInitials(calendar: calendar).enumerated()), id: \.offset) { _, letter in
                Text(letter)
                    .font(.lhfMono(10))
                    .foregroundStyle(Color.smoothMuted)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Grid

    private func monthGrid(_ grid: CalendarDays.MonthGrid,
                           grouped: CalendarDays.Grouped<DashItem>,
                           chosen: CalendarSelection) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(grid.weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 2) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        if let day {
                            dayCell(day, items: grouped.items(on: day), isChosen: chosen == .day(day))
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: Self.cellHeight)
                        }
                    }
                }
            }
        }
    }

    private static let cellHeight: CGFloat = 46

    private func dayCell(_ day: CalendarDay, items: [DashItem], isChosen: Bool) -> some View {
        let open = items.filter { !$0.isCompleted && !$0.isFactCancelled }.sorted(by: DashItem.isOrderedByDueDate)
        let doneCount = items.filter(\.isCompleted).count
        let marks = CalendarDays.marks(open: open.map(\.assignment.course), doneCount: doneCount)
        let isToday = day == today
        let isOverdue = CalendarDays.isOverdue(day, today: today, openCount: open.count)

        return Button { choose(.day(day)) } label: {
            VStack(spacing: 4) {
                dayNumber(day, isToday: isToday, isOverdue: isOverdue)
                marksRow(marks.marks, overflow: marks.overflow)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.cellHeight)
            .background {
                if isChosen {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(SmoothSegmentStyle.selectedFill)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cellLabel(day, isToday: isToday, open: open.count, done: doneCount, overdue: isOverdue))
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }

    @ViewBuilder
    private func dayNumber(_ day: CalendarDay, isToday: Bool, isOverdue: Bool) -> some View {
        let text = Text("\(day.day)").font(.lhfSans(15, weight: isToday || isOverdue ? .bold : .medium))
        if isToday {
            text
                .foregroundStyle(Color.smoothPaper)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.smoothInk))
        } else {
            text
                .foregroundStyle(isOverdue ? Color.smoothTomatoInk : (day < today ? Color.smoothMuted : Color.smoothInk))
                .frame(height: 26)
        }
    }

    private func marksRow(_ marks: [CalendarDays.Mark], overflow: Bool) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                switch mark {
                case .open(let course):
                    Circle()
                        .fill(courseAccent(for: course))
                        // A hairline so lemon still reads on white paper.
                        .overlay { Circle().stroke(Color.smoothInk.opacity(0.14), lineWidth: 0.5) }
                        .frame(width: 6, height: 6)
                case .done:
                    Circle()
                        .stroke(Color.smoothMuted, lineWidth: 1.25)
                        .frame(width: 5, height: 5)
                }
            }
            if overflow {
                Text("+")
                    .font(.lhfMono(8, weight: .bold))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
        .frame(height: 7)
    }

    private func cellLabel(_ day: CalendarDay, isToday: Bool, open: Int, done: Int, overdue: Bool) -> String {
        var parts = [isToday ? "today, \(spokenDate(day))" : spokenDate(day)]
        if open > 0 { parts.append(overdue ? "\(open) overdue" : "\(open) due") }
        if done > 0 { parts.append("\(done) done") }
        return parts.joined(separator: ", ")
    }

    /// "Wednesday, December 9".
    private func spokenDate(_ day: CalendarDay) -> String {
        let weekday = day.start(in: calendar).map { calendar.component(.weekday, from: $0) } ?? 1
        let weekdays = calendar.weekdaySymbols, months = calendar.monthSymbols
        let w = weekdays.indices.contains(weekday - 1) ? weekdays[weekday - 1] : ""
        let m = months.indices.contains(day.month - 1) ? months[day.month - 1] : ""
        return "\(w), \(m) \(day.day)"
    }

    private func undatedChip(count: Int, chosen: CalendarSelection) -> some View {
        let isChosen = chosen == .undated
        return Button { choose(.undated) } label: {
            Text("no date \u{00B7} \(count)")
                .font(.lhfSans(13, weight: isChosen ? .semibold : .medium))
                .foregroundStyle(isChosen ? SmoothSegmentStyle.selectedText : SmoothSegmentStyle.unselectedText)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(isChosen ? SmoothSegmentStyle.selectedFill : SmoothSegmentStyle.track, in: Capsule())
                .overlay { Capsule().stroke(SmoothSegmentStyle.trackStroke, lineWidth: 1) }
                .contentShape(Rectangle().inset(by: -7))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) with no date")
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }

    // MARK: The chosen day's cards

    @ViewBuilder
    private func dayList(chosen: CalendarSelection,
                         grouped: CalendarDays.Grouped<DashItem>,
                         undated: [DashItem]) -> some View {
        let listed: [DashItem] = {
            switch chosen {
            case .day(let day): return grouped.items(on: day)
            case .undated: return undated
            }
        }()
        let open = listed.filter { !$0.isCompleted }.sorted(by: DashItem.isOrderedByDueDate)
        let done = listed.filter(\.isCompleted).sorted(by: DashItem.isOrderedByDueDate)

        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(label: sectionLabel(chosen))
            if open.isEmpty && done.isEmpty {
                Text("nothing due")
                    .font(.lhfSans(13))
                    .foregroundStyle(Color.smoothMuted)
                    .padding(.horizontal, 4)
            }
            ForEach(open) { item in
                AssignmentCardView(
                    item: item,
                    onComplete: { actions.complete(item) },
                    onCommit: { actions.commit(item) },
                    onEdit: { actions.edit(item) },
                    onRemove: { actions.remove(item) },
                    onUndo: { actions.undo(item) },
                    onReviewDraft: { actions.reviewDraft(item) },
                    onDraftOpened: { actions.draftOpened(item) },
                    isExamOverride: item.examStyleOverride
                )
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .move(edge: .top)),
                    removal: .opacity.combined(with: .scale(scale: 0.95))
                ))
            }
            ForEach(done) { item in
                DoneCardView(item: item, dayLabel: nil, onTap: { actions.uncomplete(item) })
                    .transition(.opacity)
            }
        }
    }

    /// "today", "tomorrow", "yesterday", "no date", else "wed dec 9".
    /// `SectionHeader` sets it in capitals, as on home.
    private func sectionLabel(_ chosen: CalendarSelection) -> String {
        guard case .day(let day) = chosen else { return "no date" }
        if day == today { return "today" }
        if day == today.adding(days: 1, calendar: calendar) { return "tomorrow" }
        if day == today.adding(days: -1, calendar: calendar) { return "yesterday" }
        let weekday = day.start(in: calendar).map { calendar.component(.weekday, from: $0) } ?? 1
        let weekdays = calendar.shortWeekdaySymbols, months = calendar.shortMonthSymbols
        let w = weekdays.indices.contains(weekday - 1) ? weekdays[weekday - 1] : ""
        let m = months.indices.contains(day.month - 1) ? months[day.month - 1] : ""
        return "\(w) \(m) \(day.day)".lowercased()
    }

    // MARK: Moving around

    private func choose(_ next: CalendarSelection) {
        guard next != selection else { return }
        lhfHapticLight()
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85)) {
            selection = next
        }
    }

    private func page(by months: Int) {
        lhfHapticLight()
        let next = CalendarDays.month(months, from: month, calendar: calendar)
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
            shownMonth = next == today.firstOfMonth ? nil : next
            selection = nil
        }
    }

    private func jumpToToday() {
        lhfHapticLight()
        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
            shownMonth = nil
            selection = nil
        }
    }
}

/// The calendar as a page of its own, pushed from its tile on the more page
/// (Marco's pick, 2026-12-08). Built like `ClassesPage` and `RemindersPage`:
/// the system's back chevron and an empty inline title in the bar, then
/// `SmoothFormHeader` as the page's own title row ("Calendar" beside the
/// four shapes, in the tile's grape with a marigold spark). A pushed page
/// covers the tab bar, so the grid and the day's cards get the whole height.
///
/// The class filter belongs to the page and starts from whatever the host
/// passes (the dashboard's, so a student filtered to one class on home opens
/// the calendar the same way); changing it here never changes home's. The
/// month row shows the dashboard's own filter menu, whose swatches explain
/// the dots, and its chip says when a filter is on, so a filtered month
/// never reads as an empty one.
struct CalendarPage: View {
    let items: [DashItem]
    var courses: [(key: String, name: String)] = []
    var actions = CalendarActions()
    var now: Date = Date()
    var calendar: Calendar = .current

    @State private var classFilter: String?

    init(items: [DashItem],
         courses: [(key: String, name: String)] = [],
         classFilter: String? = nil,
         actions: CalendarActions = CalendarActions(),
         now: Date = Date(),
         calendar: Calendar = .current) {
        self.items = items
        self.courses = courses
        self.actions = actions
        self.now = now
        self.calendar = calendar
        _classFilter = State(initialValue: classFilter)
    }

    /// The page's title and the tile's colours, in one place so the tile and
    /// the page cannot drift apart when the tile is wired in.
    static let title = "Calendar"
    static let accent: Color = .smoothGrape
    static let spark: Color = .smoothMarigold

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SmoothFormHeader(title: Self.title, accent: Self.accent, spark: Self.spark)
                    // `ClassesPage`'s header sits 4pt inside the form's row
                    // edge; 2pt more here lands the title on the same line.
                    .padding(.horizontal, 2)
                CalendarMonthView(items: items, courses: courses, classFilterSelection: $classFilter,
                                  actions: actions, now: now, calendar: calendar)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 32)
        }
        .background(Color.smoothPaper.ignoresSafeArea())
        .navigationTitle("")
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }
}

/// The sample classes, as the dashboard would hand them to the page.
private func previewCourses(_ items: [DashItem]) -> [(key: String, name: String)] {
    Set(items.map(\.assignment.course)).sorted().map { (key: $0, name: $0) }
}

#Preview("calendar") {
    let items = SampleData.items()
    NavigationStack {
        CalendarPage(items: items, courses: previewCourses(items))
    }
}

#Preview("calendar, after sunset") {
    let items = SampleData.items()
    NavigationStack {
        CalendarPage(items: items, courses: previewCourses(items))
    }
    .preferredColorScheme(.dark)
}
