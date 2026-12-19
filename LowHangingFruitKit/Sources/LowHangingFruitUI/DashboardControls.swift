import SwiftUI
import LowHangingFruitKit

/// The dashboard's view switch: todo · all · prev, always visible, with a
/// highlight that slides to the one you're on. It takes every point of the
/// row the buttons to its right don't need — the widest, easiest target on
/// the screen for the thing students do most — and the buttons sit flush
/// right. (It was briefly a "todo ▾" menu, which hid two of the three
/// views behind an extra tap; the dice button that shared this row lives
/// on in the `v8-dice-toggle` branch.)
struct DashViewPicker: View {
    @Binding var selection: DashFilter

    var body: some View {
        SmoothSegmentPicker(selection: $selection) { $0.label }
    }
}

/// How the capsule switch looks, in one place (2026-12-08), so the style can
/// be swapped without touching the switch or the bar.
///
/// Marco, on the old cream track: the options you are not on should be
/// "whited out instead of lightly colored". The same evening the home-polish
/// pass also turned the highlight into a 7% grey wash, and on seeing the
/// options page he set the rule plainly: "the picked one is filled, the other
/// ones are white". On the phone the white track did not work ("nah the
/// white bar doesn't work, change it back, just make the colors both
/// slightly lighter"), so the cream track is back and both colours are a
/// step lighter than they were: the cream at 0.42 instead of 0.58, the tan
/// highlight and outline at 0.55 instead of 0.72. The highlight still fills
/// the option to the outline (no inner padding), which he asked for the same
/// night. An outlined, unfilled highlight was an early wrong reading and was
/// never shipped. The bottom bar's pill wears `selectedFill`, so the two
/// controls change together.
///
/// Until 2026-12-08: track `smoothSurface` at 0.58 (cream), stroke and
/// highlight `smoothRule` at 0.72 (tan).
enum SmoothSegmentStyle {
    /// Under the options you are not on: the cream, a step lighter.
    static let track: Color = Color.smoothSurface.opacity(0.42)
    /// The capsule's edge, the same tan as the highlight.
    static let trackStroke: Color = Color.smoothRule.opacity(0.55)
    static let trackStrokeWidth: CGFloat = 1.25
    /// The option you are on, filled, and the bottom bar's pill.
    static let selectedFill: Color = Color.smoothRule.opacity(0.55)
    static let selectedText: Color = .smoothInk
    static let unselectedText: Color = .smoothMuted
}

/// The capsule switch itself, generic over its options so the megaphone sheet
/// (to-do · brief) wears the same control as the dashboard.
struct SmoothSegmentPicker<Option: Hashable & CaseIterable & Identifiable>: View
    where Option.AllCases: RandomAccessCollection {
    @Binding var selection: Option
    let label: (Option) -> String
    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Option.allCases) { filter in
                let isActive = filter == selection
                Text(label(filter))
                    .font(.lhfSans(14, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? SmoothSegmentStyle.selectedText : SmoothSegmentStyle.unselectedText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background {
                        if isActive {
                            Capsule()
                                .fill(SmoothSegmentStyle.selectedFill)
                                .matchedGeometryEffect(id: "active", in: indicator)
                        }
                    }
                    // The highlight fills the switch's whole 38pt height and
                    // meets the outline (Marco, 2026-12-08: "remove the space
                    // between the fill and the borderline, it should touch"),
                    // so the track has no inner padding any more; the switch
                    // is still 38pt overall, level with the row's 38pt
                    // buttons. Until then a 32pt highlight sat 3pt inside it.
                    // The tap target reaches the 44pt minimum by padding out
                    // to 44, capturing that as the hit shape, then padding
                    // back in by the same amount so the reported layout size
                    // — and therefore the row's height and every sibling's
                    // position — is unchanged. (`contentShape` fixes the hit
                    // region to the view's bounds at the point it's applied,
                    // before the negative padding shrinks what's reported
                    // to the parent for layout.)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    .padding(.vertical, -3)
                    .onTapGesture { select(filter) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(label(filter))
                    .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
            }
        }
        .frame(maxWidth: .infinity)
        .background(SmoothSegmentStyle.track, in: Capsule())
        .overlay { Capsule().stroke(SmoothSegmentStyle.trackStroke, lineWidth: SmoothSegmentStyle.trackStrokeWidth) }
    }

    private func select(_ filter: Option) {
        guard filter != selection else { return }
        lhfHapticLight()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            selection = filter
        }
    }
}

/// "Sort by class": narrows every view — todo, all and prev — to one
/// course. A menu rather than a row of chips because a student has five or
/// six classes and the row has room for one 38pt button. The icon fills in
/// while a class is picked, and `ClassFilterChip` under the row says which
/// one and clears it, so a filtered list never looks like missing work.
struct ClassFilterMenu: View {
    /// (course key, display name), already sorted by the caller.
    let courses: [(key: String, name: String)]
    @Binding var selection: String?
    /// Open-item count per course key, for the "PHYS 151 · 3" line. Optional
    /// and defaults empty: a caller with no cheap way to count just gets the
    /// plain name back, same as before.
    var counts: [String: Int] = [:]
    /// Friends in each class (direction C) come from the environment's
    /// precomputed index; with friends off it is empty and every title is as
    /// it was.
    @Environment(\.friendsUI) private var friendsUI

    var body: some View {
        Menu {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { selection = nil }
            } label: {
                if selection == nil {
                    Label("all classes", systemImage: "checkmark")
                } else {
                    Text("all classes")
                }
            }
            Divider()
            ForEach(courses, id: \.key) { course in
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { selection = course.key }
                } label: {
                    // A colored dot per class via `Label`'s image slot. iOS
                    // renders an SF Symbol's own fill in a Menu row (it isn't
                    // forced to the menu's monochrome tint the way a text
                    // label is), so this is the one place in the picker that
                    // can show the accent without a custom row.
                    if selection == course.key {
                        Label(menuTitle(course), systemImage: "checkmark")
                    } else {
                        Label {
                            Text(menuTitle(course))
                        } icon: {
                            Image(systemName: "circle.fill")
                                .foregroundStyle(courseAccent(for: course.key))
                        }
                    }
                }
            }
        } label: {
            // Cobalt as the fill and its ink partner for the glyph, the same
            // pairing as the add button beside it (tomato). The glyph used to
            // be the cobalt pastel itself on a 16% tint of it, which left the
            // control barely blue at a glance; the pastels are fills, and
            // type or glyphs on them use their ink.
            DashCircleIcon(
                systemName: selection == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill",
                foreground: Color.smoothCobaltInk,
                fill: Color.smoothCobalt.opacity(selection == nil ? 0.30 : 0.46)
            )
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(selection.map { "filtered to \($0)" } ?? "filter by class")
    }

    private func menuTitle(_ course: (key: String, name: String)) -> String {
        let base: String
        if let count = counts[course.key] { base = "\(course.name) · \(count)" } else { base = course.name }
        let friends = friendsUI.isOn ? friendsUI.index.count(for: course.key) : 0
        guard friends > 0 else { return base }
        return "\(base) · \(friends) \(friends == 1 ? "friend" : "friends")"
    }
}

/// Shown under the control row only while a class filter is on.
struct ClassFilterChip: View {
    let name: String
    /// The chip's tint and the colour of its type. Cobalt, as on the
    /// dashboard, unless the caller has a class to show in its own colour (the
    /// megaphone sheet did, until it drew class bubbles instead).
    var accent: Color = .smoothCobalt
    var ink: Color = .smoothCobalt
    let onClear: () -> Void

    var body: some View {
        Button(action: onClear) {
            HStack(spacing: 6) {
                Text(name.uppercased())
                    .font(.lhfMono(10, weight: .semibold))
                    .tracking(1)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(accent.opacity(0.14)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("clear \(name) filter")
    }
}

/// The 38pt circle every button on the control row shares. The header's
/// buttons are squircles (owner's call, 2026-11-06), but the owner kept the
/// filter and add buttons round after seeing both on the phone: the control
/// row reads as part of the list, the header as the app's own chrome.
struct DashCircleIcon: View {
    let systemName: String
    let foreground: Color
    let fill: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(foreground)
            .frame(width: 38, height: 38)
            .background(Circle().fill(fill))
            // Drawn circle stays 38pt; the hit region is a 44pt circle
            // (inset by -3 on all sides = +6 diameter) so it reaches the
            // minimum without widening the frame the control row lays out
            // — that would nudge every sibling in the row's HStack.
            .contentShape(Circle().inset(by: -3))
    }
}

/// The "open in place" row prev uses for "earlier this semester": a title,
/// a count, a chevron that turns.
struct DisclosureRow: View {
    let title: String
    let count: Int
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button {
            lhfHapticLight()
            action()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.lhfMono(11, weight: .semibold))
                    .tracking(0.4)
                Text("\(count)")
                    .font(.lhfMono(11, weight: .semibold))
                    .foregroundStyle(Color.smoothMuted)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .foregroundStyle(Color.smoothInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Capsule().fill(Color.smoothInk.opacity(0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityHint(isOpen ? "hides them" : "shows them")
    }
}
