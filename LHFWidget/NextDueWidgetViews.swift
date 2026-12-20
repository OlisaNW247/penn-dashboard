import WidgetKit
import SwiftUI
import UIKit
import LowHangingFruitKit

// The widget extension can't import LowHangingFruitUI (see project.yml), so
// this is a small, deliberate duplicate of `Color(hex:)` from DesignSystem.swift.
extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >>  8) & 0xFF) / 255
        let b = Double( hex        & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }

    /// A color that resolves to `light` or `dark` hex based on the active
    /// interface style at draw time. A trimmed duplicate of
    /// `Color.dynamic(light:dark:)` in RedesignTokens.swift — the widget
    /// extension can't import LowHangingFruitUI (see project.yml) to reach
    /// that one directly, but a widget's `.containerBackground` and text
    /// need the same trait-collection-backed provider so system dark mode
    /// doesn't have to be threaded through every view by hand.
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light))
        })
    }
}

/// The app's Smooth palette, scoped to what the widget needs. Kept in one
/// place so the Home Screen views read as calm and consistent with the main
/// app.
///
/// These mirror `v2Bg`/`v2Ink`/`v2DateText` (paper/ink/muted) in
/// RedesignTokens.swift, light and dark. The widget extension can't import
/// LowHangingFruitUI (see project.yml), so the hex pairs are duplicated here
/// rather than shared — keep them in step by hand if the app's tokens move.
private enum Palette {
    static let paper = Color.dynamic(light: 0xFFFFFF, dark: 0x0B1020)
    static let ink = Color.dynamic(light: 0x1B1714, dark: 0xF8F1E5)
    static let courseGrey = Color.dynamic(light: 0x7C7060, dark: 0xAEB8CF)
}

struct NextDueEntryView: View {
    let entry: NextDueEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Group {
            if entry.updateRequired {
                UpdateRequiredWidgetView(family: family)
            } else {
                content
            }
        }
        // A widget's frame is fixed by the system, unlike a screen the app
        // can scroll, so past `.xxLarge` the Small/Medium layouts would
        // clip or overlap rather than reflow. `lineLimit`/
        // `minimumScaleFactor` on individual labels handle the rest.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    @ViewBuilder
    private var content: some View {
        Group {
            switch family {
            case .systemSmall:
                SmallView(item: entry.snapshot.items.first)
            case .systemMedium:
                MediumView(items: Array(entry.snapshot.items.prefix(FriendsToday.line(entry.snapshot.friendsToday) == nil ? 3 : 2)), friendsToday: entry.snapshot.friendsToday)
            case .accessoryInline:
                InlineView(item: entry.snapshot.items.first)
            case .accessoryCircular:
                CircularView(items: entry.snapshot.items)
            case .accessoryRectangular:
                RectangularView(items: Array(entry.snapshot.items.prefix(2)), friendsToday: entry.snapshot.friendsToday)
            default:
                SmallView(item: entry.snapshot.items.first)
            }
        }
    }
}

// MARK: - Below the update floor

/// What every family shows while the app is below the enforced version floor
/// (`UpdateGateStore`): no assignments, just the instruction.
private struct UpdateRequiredWidgetView: View {
    let family: WidgetFamily

    var body: some View {
        if family == .accessoryInline {
            Text("update smooth")
        } else {
            Text("update smooth")
                .font(.system(.footnote, design: .rounded).weight(.medium))
                .foregroundStyle(Palette.courseGrey)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .containerBackground(Palette.paper, for: .widget)
        }
    }
}

// MARK: - Home Screen: Small

private struct SmallView: View {
    let item: WidgetItem?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { background }
    }

    /// The Smooth card treatment, painted as the widget's own container
    /// background: opaque paper with a pastel tint of the urgency color on
    /// top, echoing `smoothTaskFill` (accent.opacity(0.26)) in
    /// RedesignTokens.swift. It has to live here rather than as a
    /// `.background` on the content stack: WidgetKit insets content by the
    /// system content margins, so a tint on the content paints a
    /// square-cornered pastel box floating inside a white widget, where the
    /// container background fills edge to edge under the system's own
    /// rounded mask — the way a dashboard card fills its whole shape. The old
    /// 4pt urgency spine is gone for the same reason it left the dashboard:
    /// the tint now carries the urgency.
    @ViewBuilder
    private var background: some View {
        ZStack {
            Palette.paper
            if let item {
                Color(hex: WidgetUrgency(due: item.dueAt).spineHex).opacity(0.26)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let item {
            let urgency = WidgetUrgency(due: item.dueAt)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.course.uppercased())
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                    .tracking(0.8)
                    // The darker ink partner, not the flat course grey — this
                    // sits on the pastel tint below, mirroring the Smooth
                    // card (AssignmentCardView) where the course code is
                    // colored to the urgency's ink shade.
                    .foregroundStyle(Color(hex: urgency.inkHex))
                Text(item.title)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let due = item.dueAt {
                    Text(due, style: .relative)
                        .font(.system(.caption, design: .monospaced).weight(.medium))
                        .foregroundStyle(Color(hex: urgency.spineHex))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack {
                Spacer()
                Text("all clear")
                    .font(.system(.footnote, design: .rounded).weight(.medium))
                    .foregroundStyle(Palette.courseGrey)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(12)
        }
    }
}

// MARK: - Home Screen: Medium

private struct MediumView: View {
    let items: [WidgetItem]
    /// Friends in today's classes; a quiet last line when there is room.
    var friendsToday: Int?

    var body: some View {
        Group {
            if items.isEmpty {
                emptyState
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(items, id: \.self) { item in
                        NextDueRow(item: item)
                    }
                    // Three rows fill the widget, so the entry passes two
                    // when this line is there.
                    if let line = FriendsToday.line(friendsToday) {
                        Text(line)
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(Palette.courseGrey)
                            .lineLimit(1)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .containerBackground(Palette.paper, for: .widget)
    }

    private var emptyState: some View {
        VStack {
            Spacer()
            Text("all clear")
                .font(.system(.footnote, design: .rounded).weight(.medium))
                .foregroundStyle(Palette.courseGrey)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One row of the medium widget's up-to-three list: an urgency dot, the
/// course + title, and a live relative due time.
private struct NextDueRow: View {
    let item: WidgetItem

    private var urgency: WidgetUrgency { WidgetUrgency(due: item.dueAt) }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color(hex: urgency.spineHex))
                .frame(width: 6, height: 6)
            Text(item.course)
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .foregroundStyle(Color(hex: urgency.inkHex))
            Text(item.title)
                .font(.system(.footnote, design: .rounded).weight(.medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let due = item.dueAt {
                Text(due, style: .relative)
                    .font(.system(.caption2, design: .monospaced).weight(.medium))
                    .foregroundStyle(Color(hex: urgency.spineHex))
            }
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 5)
        // Same Smooth card treatment as the Small widget's single item: a
        // pastel tint of the urgency color behind the row, with the course
        // code recolored to its darker ink so it stays legible on the tint.
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(hex: urgency.spineHex).opacity(0.26))
        )
    }
}

// MARK: - Lock Screen: Inline

private struct InlineView: View {
    let item: WidgetItem?

    var body: some View {
        if let item {
            let urgency = WidgetUrgency(due: item.dueAt)
            if let due = item.dueAt {
                Text("\(urgency.emoji) \(item.title) · \(due, style: .relative)")
            } else {
                Text("\(urgency.emoji) \(item.title)")
            }
        } else {
            Text("smooth · all clear")
        }
    }
}

// MARK: - Lock Screen: Circular

/// Accessory widgets render monochrome regardless of the colors we set, so
/// this leans on a number + label rather than the spine palette.
private struct CircularView: View {
    let items: [WidgetItem]

    private var dueWithin24h: Int {
        let now = Date()
        return items.filter { item in
            guard let due = item.dueAt else { return false }
            let s = due.timeIntervalSince(now)
            return s >= 0 && s < 86_400
        }.count
    }

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if dueWithin24h > 0 {
                VStack(spacing: 0) {
                    Text("\(dueWithin24h)")
                        .font(.system(.title3, design: .monospaced).weight(.bold))
                    Text("due")
                        .font(.system(.caption2, design: .rounded))
                }
            } else {
                Image(systemName: "tray")
                    .font(.system(.title2))
            }
        }
    }
}

// MARK: - Lock Screen: Rectangular

private struct RectangularView: View {
    let items: [WidgetItem]
    var friendsToday: Int?

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(alignment: .leading, spacing: 2) {
                if let first = items.first {
                    firstLine(for: first)
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .lineLimit(1)
                    if items.count > 1 {
                        Text(items[1].title)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if let line = FriendsToday.line(friendsToday) {
                        Text(line)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("all clear")
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func firstLine(for item: WidgetItem) -> Text {
        // Accessory widgets render monochrome, so — unlike the color-spined
        // Home Screen — the urgency emoji is the only cue that separates an
        // overdue item from an upcoming one here.
        let dot = Text("\(WidgetUrgency(due: item.dueAt).emoji) ")
        guard let due = item.dueAt else { return dot + Text(item.title) }
        return dot + Text("\(item.title) · \(due, style: .relative)")
    }
}
