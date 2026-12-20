import Foundation

/// Shared constants for the App Group bridge between the main app and the
/// widget extension. Both processes read this file (via LowHangingFruitKit),
/// so it's the single source of truth for the group id and snapshot filename.
public enum WidgetSharing {
    /// The identifier iOS uses, and the one every entitlement carried before
    /// the Mac App Store build existed.
    static let bareAppGroupID = "group.com.lhf.lowhangingfruit"

    /// macOS requires an app group to begin with the team identifier. A
    /// sandboxed Mac app — which is what the Mac App Store demands — can only
    /// open the prefixed container; ask it for the bare id and it hands back
    /// nil, at which point the ledger silently degrades to memory and looks
    /// completely normal until a relaunch loses everything.
    ///
    /// The team id is the same one `project.yml` sets as `DEVELOPMENT_TEAM`.
    static let teamPrefixedAppGroupID = "24A3TDB277.group.com.lhf.lowhangingfruit"

    /// Which identifier this process should use.
    ///
    /// Pure and injectable because the interesting cases can't be reproduced on
    /// a dev Mac: the real inputs are a sandbox marker and a container probe.
    ///
    /// The sandbox check is doing load-bearing work. Probing the container
    /// alone cannot tell the two builds apart — an UNSANDBOXED macOS process
    /// resolves a container for practically any group id it asks about, with or
    /// without the entitlement (the same quirk `SharedDefaults.isTestRunner`
    /// exists to defend against). So an unsandboxed dev build would "resolve"
    /// the prefixed container too, silently move off the ledger it has been
    /// writing to, and read as data loss. Only a sandboxed process is offered
    /// the prefixed id at all.
    static func resolveAppGroupID(
        isTestRunner: Bool,
        isSandboxed: Bool,
        prefixedContainerResolves: () -> Bool
    ) -> String {
        // A test runner must never reach a real container — see
        // `SharedDefaults.isTestRunner` for what that cost us once already.
        guard !isTestRunner else { return bareAppGroupID }
        guard isSandboxed else { return bareAppGroupID }
        return prefixedContainerResolves() ? teamPrefixedAppGroupID : bareAppGroupID
    }

    #if os(macOS)
    /// Resolved once per process: the answer can't change while the app runs,
    /// and this sits on the path of every ledger and defaults read.
    public static let appGroupID: String = resolveAppGroupID(
        isTestRunner: SharedDefaults.isTestRunner,
        // Set by the system for every sandboxed macOS process, and absent
        // otherwise.
        isSandboxed: ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil,
        prefixedContainerResolves: {
            FileManager.default
                .containerURL(forSecurityApplicationGroupIdentifier: teamPrefixedAppGroupID) != nil
        }
    )
    #else
    public static let appGroupID = bareAppGroupID
    #endif

    static let snapshotFilename = "widget-snapshot.json"
}

/// One row of the widget's "next due" list. Deliberately a small subset of
/// `Assignment` — just enough to render a widget, so the JSON blob stays
/// cheap to write on every dashboard rebuild and cheap to read on every
/// widget timeline refresh.
public struct WidgetItem: Codable, Hashable, Sendable {
    public let title: String
    public let course: String
    public let dueAt: Date?

    public init(title: String, course: String, dueAt: Date?) {
        self.title = title
        self.course = course
        self.dueAt = dueAt
    }
}

/// The full payload the app writes and the widget reads. `generatedAt` lets a
/// future version show "as of" staleness if a refresh silently fails.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public let items: [WidgetItem]
    public let generatedAt: Date
    /// Distinct friends in classes with work due today (friends in your
    /// classes); nil when the feature is unavailable or the student's switch is
    /// off. Optional on purpose: the synthesized decoder reads a missing key as
    /// nil, so a snapshot an older app wrote still decodes here, and an older
    /// widget ignores the key. Counts only, never a name.
    public let friendsToday: Int?

    public init(items: [WidgetItem], generatedAt: Date, friendsToday: Int? = nil) {
        self.items = items
        self.generatedAt = generatedAt
        self.friendsToday = friendsToday
    }

    public static let empty = WidgetSnapshot(items: [], generatedAt: .distantPast)
}

/// Reads and writes the widget snapshot to the shared App Group container.
/// Every operation is nil-safe / non-throwing by design: the widget extension
/// runs as a separate process and must never crash because the app hasn't
/// written yet, the App Group isn't configured, or the file is briefly mid-write.
public enum WidgetSnapshotStore {
    private static func fileURL() -> URL? {
        // Test runners resolve the container on macOS despite having no
        // entitlement (see `SharedDefaults.isTestRunner`) — never let a test
        // overwrite the real widget's snapshot file.
        guard !SharedDefaults.isTestRunner else { return nil }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: WidgetSharing.appGroupID)?
            .appendingPathComponent(WidgetSharing.snapshotFilename)
    }

    /// Writes the snapshot atomically. Silently does nothing if the App Group
    /// container is unavailable or encoding fails — the widget just keeps
    /// showing its last-known (or empty) state.
    public static func write(_ snapshot: WidgetSnapshot) {
        guard let url = fileURL() else { return }
        write(snapshot, to: url)
    }

    /// Testable seam: the same atomic write against an explicit file, so tests
    /// exercise the real encode/decode round trip in a temp directory without
    /// ever resolving the App Group container.
    static func write(_ snapshot: WidgetSnapshot, to url: URL) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Reads the last-written snapshot, or nil if none exists yet, the App
    /// Group isn't configured, or the file can't be decoded.
    public static func read() -> WidgetSnapshot? {
        guard let url = fileURL() else { return nil }
        return read(from: url)
    }

    /// Testable seam for `read()`: nil for a missing file and for an
    /// unreadable one alike, because neither tells the widget anything the app
    /// said.
    static func read(from url: URL) -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
        else { return nil }
        return snapshot
    }

    /// What the widget should show right now: the app's published snapshot
    /// when there is one, otherwise a view derived straight from the ledger.
    ///
    /// **A published snapshot is trusted even when it is empty.** The app
    /// publishes the same lists the dashboard shows, and an empty list is a
    /// real answer: the student is caught up, or the first-sync hold is
    /// withholding overdue work it has not verified yet, or every remaining
    /// item is hidden, deduplicated or marked "nothing to submit". This used
    /// to treat an empty snapshot as "no snapshot" and read the ledger
    /// instead, which put exactly those raw rows (the deduplicated twin, the
    /// held item, the reading with nothing to submit) on a widget beside a
    /// dashboard that deliberately hid them. The ledger cannot reproduce the
    /// dashboard's filtering (see `LedgerWidgetReader`), so it may only stand
    /// in where the app has said nothing at all.
    ///
    /// "Said nothing at all" is exactly: no snapshot file, or one that does
    /// not decode (a newer or older schema, a damaged file, an App Group that
    /// does not resolve). Those are the install-or-update window the fallback
    /// was written for, and `read` already collapses them to nil.
    ///
    /// There is deliberately no staleness rule. The app republishes on every
    /// dashboard rebuild, so a snapshot only ages while the app is closed, and
    /// an old snapshot is still the dashboard's last word, which the raw
    /// ledger never is. Age would only be needed to tell "never published"
    /// from "published empty", and the file's existence already does that.
    /// Items in an old snapshot whose due time has since passed stay on the
    /// widget as overdue, as they do on the dashboard; `WidgetTimelinePlanner`
    /// only schedules the re-render at that moment.
    public static func current(now: Date = Date()) -> WidgetSnapshot {
        current(snapshotURL: fileURL()) {
            LedgerWidgetReader.snapshot(now: now)
        }
    }

    /// Testable seam for `current(now:)`. `ledger` is a closure so a test can
    /// prove it is never even called when a snapshot was published.
    static func current(
        snapshotURL: URL?,
        ledger: () -> WidgetSnapshot?
    ) -> WidgetSnapshot {
        if let snapshotURL, let published = read(from: snapshotURL) {
            return published
        }
        return ledger() ?? .empty
    }
}

/// The widget's own copy of the app's due-date urgency banding. Intentionally
/// duplicated (not shared code) — the widget extension target can't import
/// LowHangingFruitUI, so these thresholds and colors are kept in sync BY HAND
/// with `DueState` in RedesignTokens.swift. If those thresholds change, update
/// both.
public enum WidgetUrgency: String, Codable, Sendable {
    case overdue
    case today
    case soon
    case later

    public init(due: Date?, now: Date = Date()) {
        guard let due else { self = .later; return }
        let s = due.timeIntervalSince(now)
        if s < 0 { self = .overdue }
        else if s < 86_400 { self = .today }
        else if s < 86_400 * 4 { self = .soon }
        else { self = .later }
    }

    /// Matches the app's urgency spine palette (overdue/today/soon/later) —
    /// `DueState.spineColor` in RedesignTokens.swift, which is
    /// smoothTomato/smoothMarigold/smoothCobalt/smoothTeal.
    public var spineHex: UInt32 {
        switch self {
        case .overdue: return 0xF07256
        case .today: return 0xF7A844
        case .soon: return 0x699AE7
        case .later: return 0x40B3A5
        }
    }

    /// The darker "ink" partner for each urgency color, used where the widget
    /// draws text directly on a pastel tint of `spineHex` (the course code on
    /// the Home Screen card treatment) so it stays legible against the fill.
    /// Mirrors the *light-mode* value of `smoothTomatoInk`/`smoothMarigoldInk`/
    /// `smoothCobaltInk`/`smoothTealInk` in RedesignTokens.swift — the widget
    /// has no light/dark appearance system of its own (see `Palette` in
    /// NextDueWidgetViews.swift), so only the light variant is duplicated
    /// here rather than introducing one.
    public var inkHex: UInt32 {
        switch self {
        case .overdue: return 0xB63B23
        case .today: return 0x985700
        case .soon: return 0x345EA8
        case .later: return 0x176D65
        }
    }

    public var emoji: String {
        switch self {
        case .overdue: return "🔴"
        case .today: return "🟠"
        case .soon: return "🔵"
        case .later: return "🟢"
        }
    }
}
