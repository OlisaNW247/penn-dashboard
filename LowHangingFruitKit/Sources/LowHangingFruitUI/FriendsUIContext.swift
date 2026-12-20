import SwiftUI
import LowHangingFruitKit
import ImageIO

// What the friends hints need from the app without the cards and rows knowing
// about `AppState` (cards stay usable in previews, as `courseNameOverrides`
// does). `ContentView` builds one when `friendsAvailable` and puts it in the
// environment; the default is "off" and every consumer draws exactly what it
// drew before the feature existed.

/// How the class sheet is opened: from a class the student has now, or from a
/// planned class on the degree page, where "took it" leads.
enum FriendsClassMode: Hashable, Sendable {
    case here
    case tookIt
}

/// The one sheet slot friends uses, so opening a class from a friend (or the
/// other way round) swaps the sheet and never stacks one on another.
enum FriendsSheetTarget: Identifiable, Hashable {
    case classSheet(code: String, mode: FriendsClassMode)
    case friend(id: String)

    var id: String {
        switch self {
        case .classSheet(let code, let mode): return "class:\(code):\(mode)"
        case .friend(let id): return "friend:\(id)"
        }
    }
}

/// Precomputed from the snapshot when it changes, never in a view's `body`:
/// the count after each class code, and the short names for the opened card's
/// line. Keyed by the normalised code (`FriendsCourseCode.normalize`).
struct FriendsCardIndex: Equatable {
    var counts: [String: Int] = [:]
    var names: [String: [String]] = [:]
    /// Friends per class while the switch is off (counts only).
    var locked: [String: Int] = [:]
    /// Friends who took the class with the student's professor, from the
    /// snapshot's one `took` call.
    var professor: [String: [String]] = [:]

    static let empty = FriendsCardIndex()

    static func make(from snapshot: FriendsSnapshot) -> FriendsCardIndex {
        var counts: [String: Int] = [:]
        var names: [String: [String]] = [:]
        for friend in snapshot.friends {
            let short = snapshot.shortName(of: friend.person)
            var seen = Set<String>()
            for shared in friend.shared {
                guard let key = FriendsCourseCode.normalize(shared.code), seen.insert(key).inserted else { continue }
                counts[key, default: 0] += 1
                names[key, default: []].append(short)
            }
        }
        var locked: [String: Int] = [:]
        for (code, n) in snapshot.locked {
            if let key = FriendsCourseCode.normalize(code), n > 0 { locked[key] = n }
        }
        var professor: [String: [String]] = [:]
        for (code, list) in snapshot.tookWithProfessor {
            if let key = FriendsCourseCode.normalize(code), !list.isEmpty { professor[key] = list }
        }
        return FriendsCardIndex(counts: counts, names: names, locked: locked, professor: professor)
    }

    /// The number after the code: friends when there are any, else the
    /// locked count, so a card still says "· 2" with the switch off.
    func hintCount(for code: String) -> Int {
        let shown = count(for: code)
        if shown > 0 { return shown }
        return FriendsCourseCode.normalize(code).flatMap { locked[$0] } ?? 0
    }

    func count(for code: String) -> Int {
        FriendsCourseCode.normalize(code).flatMap { counts[$0] } ?? 0
    }

    func professorNames(for code: String) -> [String] {
        FriendsCourseCode.normalize(code).flatMap { professor[$0] } ?? []
    }

    /// The opened card's line: current friends first, else the professor line.
    func cardLine(for code: String) -> String? {
        FriendsCopy.cardLine(here: names(for: code), professor: professorNames(for: code))
    }

    func names(for code: String) -> [String] {
        FriendsCourseCode.normalize(code).flatMap { names[$0] } ?? []
    }
}

struct FriendsUIContext: @unchecked Sendable {
    var isOn = false
    var index = FriendsCardIndex.empty
    var openClass: (String, FriendsClassMode) -> Void = { _, _ in }
    var openFriend: (String) -> Void = { _ in }
    /// One call per term shown, made from a `.task` (`AppState.friendsWhoTook`).
    var loadTook: ([String]) async -> [FriendsTookCourse] = { _ in [] }

    static let off = FriendsUIContext()
}

private struct FriendsUIContextKey: EnvironmentKey {
    static let defaultValue = FriendsUIContext.off
}

extension EnvironmentValues {
    var friendsUI: FriendsUIContext {
        get { self[FriendsUIContextKey.self] }
        set { self[FriendsUIContextKey.self] = newValue }
    }
}

// MARK: - Shared pieces

/// Initials in a cobalt squircle: continuous corners at 0.32 × size, like the
/// header's buttons. Friend colour is cobalt everywhere.
struct FriendsFace: View {
    let first: String
    let last: String
    var size: CGFloat = 38

    var body: some View {
        Text(Self.initials(first: first, last: last))
            .font(.lhfSans(size * 0.4, weight: .bold))
            .foregroundStyle(Color.smoothCobaltInk)
            .frame(width: size, height: size)
            .background(Color.smoothCobalt.opacity(0.30),
                        in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }

    nonisolated static func initials(first: String, last: String) -> String {
        [first, last].compactMap { $0.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } }
            .joined()
    }
}

/// A person's picture in the same continuous-corner squircle the initials sit
/// in, once it is loaded; the initials until then (and always when the person
/// has none). The picture is looked up in a `.task` keyed on the version, never
/// in `body`, and decoded with ImageIO so it needs no UIKit or AppKit branch.
struct FriendAvatarView: View {
    @EnvironmentObject private var state: AppState

    let id: String
    let version: Int?
    let first: String
    let last: String
    var size: CGFloat = 38

    @State private var picture: CGImage?

    var body: some View {
        ZStack {
            FriendsFace(first: first, last: last, size: size)
            if let picture {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            }
        }
        .frame(width: size, height: size)
        .task(id: "\(id)-\(version ?? -1)") {
            guard let version else { picture = nil; return }
            let data = await state.friendAvatar(id: id, version: version)
            picture = data.flatMap(Self.decode)
        }
    }

    nonisolated static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

/// "tap", "tap back" or the muted "tapped 👋". One tap sends 👋; a long press
/// asks for the six-emoji row. Gestures, not a `Button`, so the long press has
/// somewhere to go.
struct FriendsBoopButton: View {
    let state: FriendsBoopState
    let onTap: () -> Void
    let onLongPress: () -> Void
    var name: String = ""

    var body: some View {
        switch state {
        case .waiting:
            Text(FriendsCopy.booped)
                .font(.lhfMono(11))
                .foregroundStyle(Color.smoothMuted)
                .accessibilityLabel("tapped \(name), waiting for a tap back")
        case .canSend, .canReply:
            Text(state == .canReply ? FriendsCopy.boopBack : FriendsCopy.boop)
                .font(.lhfSans(14, weight: .bold))
                .foregroundStyle(Color.smoothCobaltInk)
                .padding(.horizontal, 13)
                .frame(height: 34)
                .background(Color.smoothCobalt.opacity(0.30), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .onTapGesture(perform: onTap)
                .onLongPressGesture(minimumDuration: 0.4, perform: onLongPress)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(state == .canReply ? FriendsCopy.boopBack : FriendsCopy.boop) \(name)")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onTap() }
                .accessibilityAction(named: "choose an emoji") { onLongPress() }
        }
    }
}

/// The six emoji a long press offers.
struct FriendsEmojiRow: View {
    let onPick: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(FriendsCopy.emoji, id: \.self) { emoji in
                Button { onPick(emoji) } label: {
                    Text(emoji)
                        .font(.system(size: 22))
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Color.smoothSurface.opacity(0.5),
                                    in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(FriendsCopy.boopLabel(emoji))
            }
        }
        .padding(.vertical, 6)
    }
}

/// A person's name as a cobalt chip (the degree chat's answer).
struct FriendsNameChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.lhfSans(14, weight: .bold))
            .foregroundStyle(Color.smoothCobaltInk)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.smoothCobalt.opacity(0.30), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// One hairline-separated row of the sheets and the page.
struct FriendsRowShell<Leading: View, Trailing: View>: View {
    var pad: CGFloat = 10
    var border = true
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading()
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, pad)
        .overlay(alignment: .bottom) {
            if border { Rectangle().fill(Color.smoothRule.opacity(0.35)).frame(height: 1) }
        }
    }
}

/// The small mono label above a section.
struct FriendsSectionLabel: View {
    let text: String
    var body: some View {
        SmoothSectionHeader(text, accent: .smoothCobaltInk)
            .padding(.top, 18)
            .padding(.bottom, 6)
    }
}

// MARK: - The host

/// Everything `ContentView` needs to carry friends, kept out of its already
/// long `body`: the environment context, the one sheet, the precomputed index
/// (rebuilt when the snapshot changes, never in a body) and the cache load.
/// With `friendsAvailable` false the context is `.off` and no sheet is shown.
struct FriendsHost: ViewModifier {
    @EnvironmentObject var state: AppState
    @Binding var target: FriendsSheetTarget?
    @State private var index = FriendsCardIndex.empty

    func body(content: Content) -> some View {
        let context = state.friendsAvailable
            ? state.friendsUIContext(index: index, open: { target = $0 })
            : FriendsUIContext.off
        return content
            .environment(\.friendsUI, context)
            .onAppear {
                state.loadFriendsCacheIfNeeded()
                index = FriendsCardIndex.make(from: state.friends)
            }
            .onChange(of: state.friends) { _, snapshot in index = FriendsCardIndex.make(from: snapshot) }
            .sheet(item: $target) { item in
                if state.friendsAvailable {
                    switch item {
                    case .classSheet(let code, let mode):
                        ClassSheet(code: code, mode: mode)
                            .environmentObject(state)
                            .environment(\.friendsUI, context)
                    case .friend(let id):
                        FriendSheet(id: id)
                            .environmentObject(state)
                            .environment(\.friendsUI, context)
                    }
                }
            }
    }
}

/// The small cobalt "same professor" tag on a took row.
struct SameProfessorTag: View {
    var body: some View {
        Text(FriendsCopy.sameProfessor)
            .font(.lhfSans(11, weight: .bold))
            .foregroundStyle(Color.smoothCobaltInk)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.smoothCobalt.opacity(0.30), in: Capsule())
    }
}

/// A took row's trailing side: the "same professor" tag when flagged, then the
/// term. One accessibility element, so VoiceOver reads the tag with the term
/// as part of the row.
struct FriendsTookTrailing: View {
    var term: String?
    var sameProfessor: Bool

    var body: some View {
        HStack(spacing: 8) {
            if sameProfessor { SameProfessorTag() }
            if let term {
                Text(term.lowercased())
                    .font(.lhfMono(12))
                    .foregroundStyle(Color.smoothMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
