import SwiftUI
import LowHangingFruitKit

extension AppState {
    /// The exams the Calendar page's strip counts, from the dashboard's own
    /// list: every card the dashboard draws as an exam that has a date and
    /// was not cancelled by a fact. Finished ones count too (a week that was
    /// heavy stays drawn heavy once it is behind you). Pure.
    nonisolated static func examWeekExams(items: [DashItem], timeZone: TimeZone) -> [ExamWeeks.Exam] {
        items.compactMap { item in
            guard !item.isFactCancelled, let due = item.due,
                  ExamDetection.isExam(title: item.assignment.title, override: item.examStyleOverride)
            else { return nil }
            return ExamWeeks.Exam(course: item.assignment.course, title: item.assignment.title,
                                  day: CalendarDay.string(for: due, in: timeZone))
        }
    }

    /// The strip for today. Penn's term table decides the weeks at Penn;
    /// any other school gets the next sixteen.
    nonisolated static func examWeekStrip(items: [DashItem], isPenn: Bool, now: Date, timeZone: TimeZone) -> ExamWeeks.Strip {
        let today = CalendarDay.string(for: now, in: timeZone)
        let term = isPenn ? ExamWeeks.term(in: PennTermDates.terms, today: today) : nil
        return ExamWeeks.strip(exams: examWeekExams(items: items, timeZone: timeZone), term: term, today: today)
    }
}

/// The semester strip at the top of the Calendar page (option A of
/// 2026-12-19): one block per week, shaded by exam count, a dot under this
/// week, and the tapped week's exams listed underneath. It reads only the
/// dashboard's items; nothing here touches the student's calendar.
struct ExamWeeksStrip: View {
    let strip: ExamWeeks.Strip
    @State private var selectedID: String?

    private var selected: ExamWeeks.Week? {
        strip.weeks.first { $0.id == selectedID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(strip.title)
                    .font(.lhfSecondary(17, weight: .semibold))
                    .foregroundStyle(Color.smoothInk)
                Text(strip.summary)
                    .font(.lhfMono(11))
                    .foregroundStyle(Color.smoothMuted)
            }

            // One group per month, its name centred over its own weeks and
            // a wider gap between months than between weeks (Olisa's pick,
            // option A of 2026-12-31: the labels under the strip "look out
            // of place"). A group's width follows its week count, so every
            // block in the strip stays the same width.
            GeometryReader { proxy in
                let groups = ExamWeeks.monthGroups(strip.weeks)
                let weekGap: CGFloat = 3
                let monthGap: CGFloat = 8
                let count = CGFloat(max(strip.weeks.count, 1))
                let gaps = CGFloat(max(groups.count - 1, 0)) * monthGap
                    + CGFloat(max(strip.weeks.count - groups.count, 0)) * weekGap
                let block = max((proxy.size.width - gaps) / count, 2)
                HStack(alignment: .top, spacing: monthGap) {
                    ForEach(groups) { group in
                        VStack(spacing: 5) {
                            Text(group.label)
                                .font(.lhfMono(10))
                                .foregroundStyle(Color.smoothMuted)
                                .fixedSize()
                                .frame(height: 12)
                            HStack(alignment: .top, spacing: weekGap) {
                                ForEach(group.weeks) { week in
                                    weekButton(week).frame(width: block)
                                }
                            }
                        }
                    }
                }
            }
            .frame(height: 12 + 5 + 36 + 3 + 4)

            if let week = selected {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Text(week.rangeLabel)
                            .font(.lhfSecondary(16, weight: .semibold))
                            .foregroundStyle(Color.smoothInk)
                        Spacer(minLength: 8)
                        Text(week.countLabel)
                            .font(.lhfMono(11, weight: .bold))
                            .foregroundStyle(week.exams.isEmpty ? Color.smoothMuted : Color.smoothTomatoInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(week.exams.isEmpty
                                    ? Color.smoothInk.opacity(0.06)
                                    : Color.smoothTomato.opacity(0.18))
                            )
                    }
                    .padding(.bottom, 8)
                    ForEach(week.exams, id: \.self) { exam in
                        Rectangle().fill(Color.smoothInk.opacity(0.08)).frame(height: 1)
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(ExamWeeks.shortDayLabel(exam.day))
                                .font(.lhfMono(11))
                                .foregroundStyle(Color.smoothMuted)
                                .frame(width: 48, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(exam.course)
                                    .font(.lhfSecondary(14, weight: .semibold))
                                    .foregroundStyle(Color.smoothInk)
                                Text(exam.title.lowercased())
                                    .font(.lhfSecondary(13))
                                    .foregroundStyle(Color.smoothMuted)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 7)
                        .accessibilityElement(children: .combine)
                    }
                }
            } else if strip.weeks.contains(where: { !$0.exams.isEmpty }) {
                Text(ExamWeeksStripCopy.hint)
                    .font(.lhfMono(11))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
        .padding(.vertical, 6)
        .onAppear { if selectedID == nil { selectedID = strip.suggestedWeekID } }
    }

    private func weekButton(_ week: ExamWeeks.Week) -> some View {
        Button {
            selectedID = selectedID == week.id ? nil : week.id
        } label: {
            VStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Self.fill(for: week))
                    .frame(height: 36)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.smoothInk, lineWidth: selectedID == week.id ? 1.5 : 0)
                    )
                Circle()
                    .fill(week.isCurrent ? Color.smoothInk : Color.clear)
                    .frame(width: 4, height: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(week.rangeLabel), \(week.countLabel)\(week.isCurrent ? ", this week" : "")")
    }

    /// Tomato by count, on a plain ink wash for a week with no exam so that
    /// "none" and "one" never read as the same block. A week behind you
    /// keeps its colour, a step fainter.
    static func fill(for week: ExamWeeks.Week) -> Color {
        let strength: Double
        switch week.level {
        case .none: return Color.smoothInk.opacity(week.isPast ? 0.04 : 0.08)
        case .one: strength = 0.38
        case .busy: strength = 0.68
        case .heavy: strength = 1
        }
        return Color.smoothTomato.opacity(week.isPast ? strength * 0.6 : strength)
    }
}

enum ExamWeeksStripCopy {
    static let header = "exam weeks"
    static let hint = "tap a week to see its exams"
}
