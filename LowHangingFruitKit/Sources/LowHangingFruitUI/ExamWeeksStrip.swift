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

            let months = ExamWeeks.monthLabels(strip.weeks)
            HStack(alignment: .top, spacing: 3) {
                ForEach(Array(strip.weeks.enumerated()), id: \.element.id) { index, week in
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
                            // The month, under the week that starts it. It is
                            // wider than a block, so it is drawn over the
                            // row and not inside the block's own width.
                            Color.clear
                                .frame(height: 13)
                                .overlay(alignment: .leading) {
                                    Text(months.indices.contains(index) ? months[index] : "")
                                        .font(.lhfMono(10))
                                        .foregroundStyle(Color.smoothMuted)
                                        .fixedSize()
                                }
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(week.rangeLabel), \(week.countLabel)\(week.isCurrent ? ", this week" : "")")
                }
            }

            if let week = selected {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(week.rangeLabel) · \(week.countLabel)")
                        .font(.lhfMono(11, weight: .bold))
                        .foregroundStyle(week.level >= .busy ? Color.smoothTomatoInk : Color.smoothInk)
                    ForEach(week.exams, id: \.self) { exam in
                        Text("\(ExamWeeks.dayLabel(exam.day)) · \(exam.course) · \(exam.title.lowercased())")
                            .font(.lhfSecondary(13))
                            .foregroundStyle(Color.smoothInk)
                            .fixedSize(horizontal: false, vertical: true)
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
