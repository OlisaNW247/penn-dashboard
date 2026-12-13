import Foundation

// The Sandbox (2026-12-12, Olisa chose option B of three layouts and named it:
// "I want this to be called Sandbox ... the sandbox button should be on the top
// right of the degree page"). A saved plan is a `DegreeProposal` the student
// chose to keep without locking it in: "you can see your past plans that you
// may not have put into action but you still want saved".
//
// Everything here is pure except `DegreeSandboxStore`, which is one small JSON
// file on the phone (never iCloud, the laptop sync or the backend). A saved
// entry keeps the audits its plan was made against because the proposal page
// draws its titles and credits from them; they are the student's own data and
// stay on the phone. The wrong fix is keeping only the plan and re-reading
// Penn when the page opens: that is a sign-in (and possibly a Duo push) for
// looking at something already seen.

/// One audit as the sandbox keeps it. `DegreeLabeledAudit` is not `Codable`,
/// and giving it a conformance would put a wire shape on a type the whole
/// degree feature passes around, so the file's own mirror carries it.
public struct DegreeSandboxAudit: Codable, Sendable, Equatable {
    public let degreeID: String
    public let label: String
    public let audit: DegreeAudit

    public init(degreeID: String, label: String, audit: DegreeAudit) {
        self.degreeID = degreeID
        self.label = label
        self.audit = audit
    }

    public init(_ labeled: DegreeLabeledAudit) {
        self.init(degreeID: labeled.degreeID, label: labeled.label, audit: labeled.audit)
    }

    public var labeled: DegreeLabeledAudit {
        DegreeLabeledAudit(degreeID: degreeID, label: label, audit: audit)
    }
}

public struct DegreeSandboxEntry: Codable, Sendable, Equatable, Identifiable {
    public enum Status: String, Codable, Sendable { case open, lockedIn }

    public let id: UUID
    /// The program name by default ("philosophy").
    public var name: String
    public let savedAt: Date
    public let plan: DegreePlan
    /// The student's plan when the proposal was made, for the out-of-date rule
    /// and the lock-in guard.
    public let baseline: DegreePlan
    public let audits: [DegreeSandboxAudit]
    /// The semester code the plan ends in, when known.
    public let finishTerm: String?
    public var status: Status
    /// Which tried major this schedule was made for (`DegreeSandbox.sourceKey`),
    /// 2026-12-12. Optional so a `degree-sandbox.json` written before it loads
    /// unchanged (a synthesized decoder reads a missing optional as nil).
    public var sourceKey: String?

    public init(
        id: UUID = UUID(), name: String, savedAt: Date, plan: DegreePlan, baseline: DegreePlan,
        audits: [DegreeSandboxAudit], finishTerm: String?, status: Status = .open, sourceKey: String? = nil
    ) {
        self.sourceKey = sourceKey
        self.id = id
        self.name = name
        self.savedAt = savedAt
        self.plan = plan
        self.baseline = baseline
        self.audits = audits
        self.finishTerm = finishTerm
        self.status = status
    }

    /// A saved copy of a proposal.
    public init(proposal: DegreeProposal, id: UUID = UUID(), savedAt: Date, name: String? = nil,
                sourceKey: String? = nil) {
        self.init(id: id, name: name ?? proposal.program, savedAt: savedAt, plan: proposal.plan,
                  baseline: proposal.baseline, audits: proposal.audits.map(DegreeSandboxAudit.init),
                  finishTerm: proposal.finishTerm, sourceKey: sourceKey)
    }

    /// The proposal the page draws and locks in.
    public var proposal: DegreeProposal {
        DegreeProposal(program: name, plan: plan, baseline: baseline, audits: audits.map(\.labeled))
    }

    /// Out of date: still open and the student's plan is no longer the one it
    /// was proposed beside (the same comparison as `lockIn(current:)`). A plan
    /// that was locked in is never "out of date"; it says "locked in".
    public func isOutOfDate(current: DegreePlan) -> Bool {
        status == .open && !proposal.canLockIn(against: current)
    }

    /// The status the proposal page uses for this entry.
    public func pageStatus(current: DegreePlan) -> DegreeProposalStatus {
        if status == .lockedIn { return .lockedIn }
        return isOutOfDate(current: current) ? .stale : .open
    }

    /// "finishes fall 2027", or nil.
    public var finishText: String? {
        finishTerm.map { DegreePlanMath.termLabel($0).lowercased() }
    }

    /// One "N cu" pill per future term, up to `limit`, then "+n". Terms from
    /// the semester after `now`'s on; an empty term has no pill.
    public func termPills(now: Date, limit: Int = 6, calendar: Calendar = .current) -> [String] {
        let first = DegreePlanMath.firstPlanTermCode(now: now, calendar: calendar)
        let pills: [String] = plan.terms
            .filter { $0.termCode >= first && !$0.courses.isEmpty }
            .map { "\(DegreePlanSummary.creditsText($0.courses.reduce(0) { $0 + $1.credits })) cu" }
        guard pills.count > limit else { return pills }
        return Array(pills.prefix(limit)) + ["+\(pills.count - limit)"]
    }

    /// One bar per future term, up to `limit`, as a fraction of the tallest a
    /// term can be: a term's cu over 6.5 (or over the plan's own largest
    /// term when that is bigger), so equal terms draw equal bars and a lighter
    /// term draws a shorter one. No numbers go with them (2026-12-12, Olisa's
    /// declutter of the saved cards).
    public func termBars(now: Date, limit: Int = 8, calendar: Calendar = .current) -> [Double] {
        let first = DegreePlanMath.firstPlanTermCode(now: now, calendar: calendar)
        let totals = plan.terms
            .filter { $0.termCode >= first && !$0.courses.isEmpty }
            .map { $0.courses.reduce(0) { $0 + $1.credits } }
            .prefix(limit)
        let ceiling = max(6.5, totals.max() ?? 0)
        return totals.map { min(1, max(0, $0 / ceiling)) }
    }

    /// "saved just now", "saved 3 days ago", lower case, for the card.
    public func savedCaption(now: Date) -> String {
        let seconds = now.timeIntervalSince(savedAt)
        if seconds < 3600 { return "saved just now" }
        let hours = Int(seconds / 3600)
        if hours < 24 { return "saved \(hours) hour\(hours == 1 ? "" : "s") ago" }
        let days = hours / 24
        if days < 14 { return "saved \(days) day\(days == 1 ? "" : "s") ago" }
        let weeks = days / 7
        if days < 60 { return "saved \(weeks) weeks ago" }
        let months = max(2, days / 30)
        return "saved \(months) months ago"
    }
}

public enum DegreeSandbox {
    /// Twelve plans. The thirteenth is refused, never made room for by
    /// dropping the oldest: a student's saved plan must not vanish because of
    /// a save they made later.
    public static let maxEntries = 12
    public static let fullLine = "sandbox is full · delete one first"
    public static let version = 1

    public enum AddResult: Equatable {
        case added([DegreeSandboxEntry])
        case full
    }

    /// Newest first.
    public static func adding(_ entry: DegreeSandboxEntry, to entries: [DegreeSandboxEntry]) -> AddResult {
        guard entries.count < maxEntries else { return .full }
        return .added([entry] + entries)
    }

    public static func deleting(id: UUID, from entries: [DegreeSandboxEntry]) -> [DegreeSandboxEntry] {
        entries.filter { $0.id != id }
    }

    public static func markingLockedIn(id: UUID, in entries: [DegreeSandboxEntry]) -> [DegreeSandboxEntry] {
        entries.map { entry in
            guard entry.id == id else { return entry }
            var copy = entry
            copy.status = .lockedIn
            return copy
        }
    }

    /// The entry with its proposed plan replaced (2026-12-12, Olisa: "you should
    /// be able to edit proposed plans both manually ... and through the chat").
    /// Only the plan and the finish term change; the baseline, the audits, the
    /// name and the source key stay exactly as they were, because the baseline
    /// is what "lock this in" compares the live plan to. The wrong fix is
    /// rebuilding the entry from a fresh `DegreeProposal`, which would take the
    /// baseline from whatever the plan is now and let a plan that changed
    /// since be locked over. A locked-in entry is history and never changes,
    /// and an unknown id changes nothing.
    public static func replacingPlan(id: UUID, plan: DegreePlan, in entries: [DegreeSandboxEntry]) -> [DegreeSandboxEntry] {
        entries.map { entry in
            guard entry.id == id, entry.status == .open else { return entry }
            let finish = DegreeProposal(program: entry.name, plan: plan, baseline: entry.baseline, audits: []).finishTerm
            return DegreeSandboxEntry(
                id: entry.id, name: entry.name, savedAt: entry.savedAt, plan: plan, baseline: entry.baseline,
                audits: entry.audits, finishTerm: finish, status: entry.status, sourceKey: entry.sourceKey)
        }
    }

    /// One line for what an edit did to a proposed plan: "+2 · 1 moved · 1
    /// dropped", counted by course code. Nil when nothing changed. A course in
    /// both plans under different terms is moved, not added and dropped.
    public static func changeSummary(from old: DegreePlan, to new: DegreePlan) -> String? {
        func placed(_ plan: DegreePlan) -> [String: String] {
            var out: [String: String] = [:]
            for term in plan.terms {
                for course in term.courses { out[DegreePlanMath.normalizedCode(course.code)] = term.termCode }
            }
            return out
        }
        let before = placed(old), after = placed(new)
        let added = after.keys.filter { before[$0] == nil }.count
        let dropped = before.keys.filter { after[$0] == nil }.count
        let moved = after.filter { before[$0.key] != nil && before[$0.key] != $0.value }.count
        var parts: [String] = []
        if added > 0 { parts.append("+\(added)") }
        if moved > 0 { parts.append("\(moved) moved") }
        if dropped > 0 { parts.append("\(dropped) dropped") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The saved entry, if any, that is this very proposal (same plan, same
    /// baseline, same program), so the proposal page can say "saved".
    public static func entry(matching proposal: DegreeProposal, in entries: [DegreeSandboxEntry]) -> DegreeSandboxEntry? {
        entries.first { $0.name == proposal.program && $0.plan == proposal.plan && $0.baseline == proposal.baseline }
    }

    /// A card's name with the scaffolding off (2026-12-12, Olisa: "declutter
    /// each of the cards"): "switch to computer engineering, bse" reads
    /// "computer engineering". A leading "switch to" and a trailing degree
    /// code go; an "add"/"+" stays, because it says the plan keeps the major.
    public static func cardName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespaces)
        if name.lowercased().hasPrefix("switch to ") { name = String(name.dropFirst(10)) }
        if let comma = name.lastIndex(of: ",") {
            let tail = name[name.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty, tail.count <= 4, tail.allSatisfy({ $0.isLetter }) {
                name = String(name[..<comma])
            }
        }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? raw : name
    }

    /// Which of `count` card colours a name gets: the same name is the same
    /// colour on every launch and in the chat (never `hashValue`, which is
    /// seeded per process).
    public static func cardColorIndex(_ name: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let sum = cardName(name).lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 1_000_003 }
        return sum % count
    }

    /// A stable key for a tried major: the what-if audit's own program
    /// identity (2026-12-12), so a schedule made for it is found again without
    /// a network call. Built from the goals, never the label, which changes
    /// with the degree it is tried from.
    public static func sourceKey(goals: DegreeGoals) -> String {
        [goals.school ?? "", goals.college ?? "", goals.program ?? "", goals.degree ?? "",
         goals.majors.joined(separator: "+"), goals.concentrations.joined(separator: "+"),
         goals.minors.joined(separator: "+"), goals.catalogYear ?? ""].joined(separator: "|")
    }

    /// The saved schedule made for this key, if any.
    public static func entry(forSourceKey key: String, in entries: [DegreeSandboxEntry]) -> DegreeSandboxEntry? {
        entries.first { $0.sourceKey == key }
    }

    /// The question a tap on a tried major sends (2026-12-12, Olisa: "what
    /// should come up is a schedule of classes ... the most efficient schedule
    /// of classes if I was trying to pursue this hypothetical"). Fixed words,
    /// lower case; an add says "if i added", anything else "if i switched to".
    public static func triedQuestion(label: String) -> String {
        let lower = label.trimmingCharacters(in: .whitespaces).lowercased()
        let name = cardName(label).lowercased()
        let adding = lower.hasPrefix("+") || lower.hasPrefix("add")
        let cleaned = adding ? name.replacingOccurrences(of: "^(\\+|add)\\s*", with: "", options: .regularExpression) : name
        let verb = adding ? "if i added" : "if i switched to"
        return "plan the rest of my degree \(verb) \(cleaned), finishing as early as i can"
    }

    /// Tried rows still worth listing: those with no saved schedule of their
    /// own, so a tried major is never listed twice.
    public static func unsavedTried(_ tried: [DegreeLabeledAudit], saved: [DegreeSandboxEntry]) -> [DegreeLabeledAudit] {
        let keys = Set(saved.compactMap(\.sourceKey))
        return tried.filter { !keys.contains(sourceKey(goals: $0.audit.goals)) }
    }

    /// The opening tab: saved when something is saved, else browse.
    public static func opensOnSaved(count: Int) -> Bool { count > 0 }
}

/// `degree-sandbox.json` beside `degree-plan.json`, written the way
/// `DegreePlanStore` writes (atomic, complete-until-first-auth protection,
/// backed up with the phone since the student chose to keep these, never in
/// iCloud sync). Decoding is per entry: one damaged entry costs itself, not
/// the other eleven.
public struct DegreeSandboxStore: Sendable {
    private static let fileName = "degree-sandbox.json"

    public let fileURL: URL

    public static func `default`() -> DegreeSandboxStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return DegreeSandboxStore(directory: base.appendingPathComponent("LowHangingFruit", isDirectory: true))
    }

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent(Self.fileName)
    }

    private struct File: Codable {
        var version: Int
        var entries: [Lossy]
    }

    private struct Lossy: Codable {
        let entry: DegreeSandboxEntry?
        init(_ entry: DegreeSandboxEntry) { self.entry = entry }
        init(from decoder: Decoder) throws { entry = try? DegreeSandboxEntry(from: decoder) }
        func encode(to encoder: Encoder) throws { try entry?.encode(to: encoder) }
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// A missing file is empty. A file that does not decode at all is moved to
    /// `degree-sandbox.json.corrupt-<unix>` and the list is empty; a file
    /// whose entries decode one by one keeps the good ones.
    public func load(now: Date = Date()) -> [DegreeSandboxEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        if let file = try? Self.decoder().decode(File.self, from: data) {
            return Array(file.entries.compactMap(\.entry).prefix(DegreeSandbox.maxEntries))
        }
        let fileManager = FileManager.default
        let stamp = Int(now.timeIntervalSince1970)
        var destination = fileURL.appendingPathExtension("corrupt-\(stamp)")
        var attempt = 1
        while fileManager.fileExists(atPath: destination.path) {
            attempt += 1
            destination = fileURL.appendingPathExtension("corrupt-\(stamp)-\(attempt)")
        }
        try? fileManager.moveItem(at: fileURL, to: destination)
        return []
    }

    public func save(_ entries: [DegreeSandboxEntry]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let file = File(version: DegreeSandbox.version, entries: entries.map(Lossy.init))
        try encoder.encode(file).write(to: fileURL, options: .atomic)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path)
        #endif
    }

    /// Removes the file and any quarantined copies (Canvas disconnect, through
    /// `clearDegreeData`).
    public func clear() {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: fileURL)
        let directory = fileURL.deletingLastPathComponent()
        let prefix = Self.fileName + ".corrupt-"
        if let names = try? fileManager.contentsOfDirectory(atPath: directory.path) {
            for name in names where name.hasPrefix(prefix) {
                try? fileManager.removeItem(at: directory.appendingPathComponent(name))
            }
        }
    }
}
