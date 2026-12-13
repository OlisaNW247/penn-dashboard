import Foundation
import LowHangingFruitKit

// The Sandbox's state (2026-12-12, Olisa chose option B and named it
// "Sandbox"). Saved plans are `DegreeSandboxEntry`s (Kit, pure) kept in
// `degree-sandbox.json`; this file is the part that touches the live plan and
// the chat's messages. Locking in from a saved plan goes through the same
// `commitDegreePlan` the chat's proposal uses and is refused when the plan
// changed since the proposal.

/// What "save to sandbox" did.
enum DegreeSandboxSaveResult: Equatable {
    case saved
    case alreadySaved
    case full
    case gone
}

/// What tapping a tried major did (2026-12-12).
enum DegreeSandboxPlanResult: Equatable {
    case saved(UUID)
    case failed(String)
}

enum DegreeSandboxDeleteTarget: Equatable {
    case saved(UUID)
    case tried(DegreeGoals)
}

enum DegreeSandboxUndo: Equatable {
    struct TriedSlot: Equatable {
        /// nil is the selected degree's own list; else the shelf's degree id.
        let shelf: String?
        let index: Int
        let audit: DegreeAudit
    }
    case saved(DegreeSandboxEntry, Int)
    case tried([TriedSlot])
}

extension AppState {
    func loadDegreeSandboxIfNeeded() {
        guard !degreeSandboxLoaded else { return }
        degreeSandboxLoaded = true
        if isUsingFixtureData { return }
        degreeSandboxPlans = degreeSandboxStore.load()
    }

    private func persistDegreeSandbox() {
        guard !isUsingFixtureData else { return }
        try? degreeSandboxStore.save(degreeSandboxPlans)
    }

    /// Keeps the chat message's proposal in the sandbox without locking it in.
    @discardableResult
    func saveDegreeProposalToSandbox(messageID: UUID, now: Date = Date()) -> DegreeSandboxSaveResult {
        guard let held = degreeProposal(forMessage: messageID) else { return .gone }
        loadDegreeSandboxIfNeeded()
        if DegreeSandbox.entry(matching: held.proposal, in: degreeSandboxPlans) != nil { return .alreadySaved }
        let entry = DegreeSandboxEntry(proposal: held.proposal, savedAt: now)
        switch DegreeSandbox.adding(entry, to: degreeSandboxPlans) {
        case .full: return .full
        case .added(let next):
            degreeSandboxPlans = next
            persistDegreeSandbox()
            return .saved
        }
    }

    /// A schedule for a tried major (2026-12-12, Olisa: "When I click one of
    /// those solid-color plans, what should come up is a schedule of classes
    /// ... instead of a 'what's left' type screen"). A schedule already saved
    /// for it is returned with no network call. Otherwise the planner is asked
    /// the way the chat asks for a what-if (the kept audit standing in for the
    /// degree it replaces, no earlier turns), and a proposal in the reply is
    /// saved to the sandbox. It never touches the chat's messages or the
    /// student's own plan: the wrong version asks through the chat view and
    /// leaves a question and an answer behind that the student never typed.
    func planTriedMajor(_ entry: DegreeLabeledAudit, now: Date = Date()) async -> DegreeSandboxPlanResult {
        loadDegreeSandboxIfNeeded()
        let key = DegreeSandbox.sourceKey(goals: entry.audit.goals)
        if let kept = DegreeSandbox.entry(forSourceKey: key, in: degreeSandboxPlans) { return .saved(kept.id) }
        let name = DegreeSandbox.cardName(entry.label)
        let proposal: DegreeProposal
        if isUsingFixtureData {
            proposal = fixtureTriedProposal(entry, name: name, now: now)
        } else {
            loadDegreePlanIfNeeded()
            let audits = Self.degreeAdvisorAudits(degreeOwnAudits, replacing: entry.degreeID,
                                                  with: entry.audit, name: name)
            let reply = await askDegreeAdvisor(question: DegreeSandbox.triedQuestion(label: entry.label),
                                               turns: [], audits: audits)
            guard let made = reply.proposal else {
                let line = reply.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                return .failed(line.isEmpty ? "couldn't make a schedule. try again." : line)
            }
            proposal = made
        }
        // Another tap may have saved it while the planner worked.
        if let kept = DegreeSandbox.entry(forSourceKey: key, in: degreeSandboxPlans) { return .saved(kept.id) }
        let saved = DegreeSandboxEntry(proposal: proposal, savedAt: now, name: name, sourceKey: key)
        switch DegreeSandbox.adding(saved, to: degreeSandboxPlans) {
        case .full: return .failed(DegreeSandbox.fullLine)
        case .added(let next):
            degreeSandboxPlans = next
            persistDegreeSandbox()
            return .saved(saved.id)
        }
    }

    /// The demo's schedule for a tried major: two invented courses, so the tap
    /// works offline and in preview.
    private func fixtureTriedProposal(_ entry: DegreeLabeledAudit, name: String, now: Date) -> DegreeProposal {
        let first = DegreePlanMath.firstPlanTermCode(now: now)
        let second = DegreePlanMath.nextTermCode(after: first) ?? first
        var plan = DegreePlanMath.ensuringTerm(second, in: DegreePlanMath.ensuringTerm(first, in: degreePlan))
        plan = DegreePlanMath.adding(PlannedCourse(code: "XXXX 1000", title: "Introduction", credits: 1), to: first, in: plan)
        plan = DegreePlanMath.adding(PlannedCourse(code: "XXXX 2000", title: "Core", credits: 1), to: second, in: plan)
        return DegreeProposal(program: name, plan: plan, baseline: degreePlan,
                              audits: [DegreeLabeledAudit(degreeID: entry.degreeID, label: name, audit: entry.audit)])
    }

    /// A plan the student builds by hand (2026-12-12, Olisa: "options to add
    /// plans in the sandbox and manually cook them up"). It starts as a copy
    /// of their own plan, against their own audits, so what is taken and
    /// registered is already in place and only the future is theirs to
    /// change; the baseline is the plan it was copied from, so "lock this in"
    /// works while their real plan has not moved. No network call.
    func createDegreeSandboxPlan(name raw: String, now: Date = Date()) -> DegreeSandboxPlanResult {
        loadDegreeSandboxIfNeeded()
        loadDegreePlanIfNeeded()
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let name = trimmed.isEmpty ? "my plan" : String(trimmed.prefix(40))
        let proposal = DegreeProposal(program: name, plan: degreePlan, baseline: degreePlan,
                                      audits: degreeOwnAudits)
        let entry = DegreeSandboxEntry(proposal: proposal, savedAt: now, name: name)
        switch DegreeSandbox.adding(entry, to: degreeSandboxPlans) {
        case .full: return .failed(DegreeSandbox.fullLine)
        case .added(let next):
            degreeSandboxPlans = next
            persistDegreeSandbox()
            return .saved(entry.id)
        }
    }

    func deleteDegreeSandboxPlan(id: UUID) {
        degreeSandboxPlans = DegreeSandbox.deleting(id: id, from: degreeSandboxPlans)
        persistDegreeSandbox()
    }

    /// Deletes a Sandbox card at once and returns what puts it back
    /// (2026-12-13, Olisa: after a swipe "you should see a little pop up
    /// saying 'you just deleted this plan' and give you the option to undo
    /// for 3 seconds"). The undo holds the removed thing and where it sat,
    /// never a snapshot of the whole list: a refresh or a save landing inside
    /// the three seconds must survive the undo.
    func deleteForUndo(_ target: DegreeSandboxDeleteTarget) -> DegreeSandboxUndo? {
        switch target {
        case .saved(let id):
            guard let index = degreeSandboxPlans.firstIndex(where: { $0.id == id }) else { return nil }
            let entry = degreeSandboxPlans[index]
            deleteDegreeSandboxPlan(id: id)
            return .saved(entry, index)
        case .tried(let goals):
            var removed: [DegreeSandboxUndo.TriedSlot] = []
            for (index, audit) in degree.whatIfs.enumerated() where audit.goals == goals {
                removed.append(.init(shelf: nil, index: index, audit: audit))
            }
            for (key, shelf) in degree.shelved {
                for (index, audit) in shelf.whatIfs.enumerated() where audit.goals == goals {
                    removed.append(.init(shelf: key, index: index, audit: audit))
                }
            }
            guard !removed.isEmpty else { return nil }
            forgetTriedMajor(goals: goals)
            return .tried(removed)
        }
    }

    func undoDegreeSandboxDelete(_ undo: DegreeSandboxUndo) {
        switch undo {
        case .saved(let entry, let index):
            guard !degreeSandboxPlans.contains(where: { $0.id == entry.id }) else { return }
            degreeSandboxPlans.insert(entry, at: min(index, degreeSandboxPlans.count))
            persistDegreeSandbox()
        case .tried(let slots):
            restoreTriedMajor(slots)
        }
    }

    /// Replaces a saved plan's proposed schedule (2026-12-12, Olisa: "you should
    /// be able to edit proposed plans both manually ... and through the chat").
    /// Never touches `degreePlan`: a proposal is edited in place and only
    /// "lock this in" writes the student's own plan. The baseline stays the
    /// original one (`DegreeSandbox.replacingPlan`), so an edited entry can
    /// still be locked in while the student's plan has not changed. A locked-in
    /// or unknown entry is left alone.
    func updateDegreeSandboxPlan(id: UUID, plan: DegreePlan) {
        let next = DegreeSandbox.replacingPlan(id: id, plan: plan, in: degreeSandboxPlans)
        guard next != degreeSandboxPlans else { return }
        degreeSandboxPlans = next
        persistDegreeSandbox()
    }

    /// The Sandbox entry a proposal from the chat is edited as: the one already
    /// saved for it, else a fresh save. Nil when the Sandbox is full (the page
    /// then says so and does not edit) or the message is gone.
    func degreeSandboxEntryForEditing(messageID: UUID) -> (id: UUID?, result: DegreeSandboxSaveResult) {
        guard let held = degreeProposal(forMessage: messageID) else { return (nil, .gone) }
        loadDegreeSandboxIfNeeded()
        if let kept = DegreeSandbox.entry(matching: held.proposal, in: degreeSandboxPlans) { return (kept.id, .alreadySaved) }
        let result = saveDegreeProposalToSandbox(messageID: messageID)
        guard result == .saved,
              let made = DegreeSandbox.entry(matching: held.proposal, in: degreeSandboxPlans) else { return (nil, result) }
        return (made.id, result)
    }

    func degreeSandboxPlan(id: UUID) -> DegreeSandboxEntry? {
        degreeSandboxPlans.first { $0.id == id }
    }

    /// Commits a saved plan as the student's own: the chat's lock-in, with
    /// the same guard. The entry stays, marked "locked in".
    @discardableResult
    func lockInDegreeSandboxPlan(id: UUID) -> DegreeLockResult {
        guard let entry = degreeSandboxPlan(id: id), entry.status == .open else { return .gone }
        switch entry.proposal.lockIn(current: degreePlan) {
        case .commit(let plan):
            commitDegreePlan(plan)
            degreeSandboxPlans = DegreeSandbox.markingLockedIn(id: id, in: degreeSandboxPlans)
            persistDegreeSandbox()
            return .locked
        case .stale:
            return .stale
        }
    }

#if DEBUG
    /// `-LHFSandboxDemo`: two invented saved plans, in memory, so the saved
    /// tab can be looked at. Invented data only.
    func installDegreeSandboxDemo(now: Date = Date()) {
        guard degreeSandboxPlans.isEmpty else { return }
        degreeSandboxLoaded = true
        let first = DegreePlanMath.firstPlanTermCode(now: now)
        let second = DegreePlanMath.nextTermCode(after: first) ?? first
        let third = DegreePlanMath.nextTermCode(after: second) ?? second
        func plan(_ terms: [(String, [(String, Double)])]) -> DegreePlan {
            var out = degreePlan
            for (code, courses) in terms {
                out = DegreePlanMath.ensuringTerm(code, in: out)
                for (name, credits) in courses {
                    out = DegreePlanMath.adding(PlannedCourse(code: name, title: nil, credits: credits), to: code, in: out)
                }
            }
            return out
        }
        let phil = plan([(first, [("PHIL 1000", 1), ("PHIL 2100", 1)]), (second, [("PHIL 2400", 1)])])
        let cs = plan([(first, [("CIS 1200", 1), ("MATH 2400", 1)]), (second, [("CIS 1210", 1)]),
                       (third, [("CIS 2400", 1), ("MATH 1410", 1)])])
        degreeSandboxPlans = [
            DegreeSandboxEntry(name: "philosophy", savedAt: now.addingTimeInterval(-3 * 86_400), plan: phil,
                               baseline: degreePlan, audits: [], finishTerm: second),
            DegreeSandboxEntry(name: "cs + math minor", savedAt: now.addingTimeInterval(-9 * 86_400), plan: cs,
                               baseline: degreePlan, audits: [], finishTerm: third),
        ]
    }
#endif
}

// MARK: - Checking a program from browse

/// What the browse page shows for one catalogue row once Penn has answered:
/// the audit for "this instead of my major" (the percent in the circle), and
/// the change that would add it beside the major, when Penn's rules allow one.
struct DegreeProgramCheck: Equatable {
    let replace: DegreeLabeledAudit
    let addPlan: PathWhatIfPlan?
    /// The student's own major, in the chip's words ("computer science").
    let currentName: String
}

enum DegreeProgramCheckResult: Equatable {
    case ready(DegreeProgramCheck)
    case failed(String)
}

extension AppState {
    /// Runs Penn's what-if for a catalogue row as a replacement of the
    /// student's major (2026-12-13, Olisa: "in the browse section when you
    /// click on a concentration or major it should show you percentage of
    /// requirements completed"). One sign-in and two page calls at most; a
    /// what-if for the same goals kept inside the staleness window is used
    /// without a second audit read. The percent is Penn's, never this app's.
    func checkDegreeProgram(_ entry: DegreeProgramEntry, now: Date = Date()) async -> DegreeProgramCheckResult {
        if let id = entry.degreeID, id != selectedStudentDegree?.id {
            await selectDegree(id, userInitiated: true)
        }
        // The demo answers at once; hold it a moment so the wait is seen there too.
        if isUsingFixtureData && !SharedDefaults.isTestRunner {
            try? await Task.sleep(for: .seconds(2.5))
        }
        let plans = await degreeWhatIfPlans(for: entry.listing.code)
        guard let replace = plans.first(where: { $0.change == .newProgram }) else {
            return .failed(degreeStatus.line(now: now) ?? Self.degreeFailedLine)
        }
        // A look is not a try (2026-12-13, Olisa: "just opening ... a major or
        // a concentration and seeing your percentage and then clicking back,
        // it shouldn't automatically put a plan in your sandbox"): the audit
        // is held for this run of the app and never filed among the tried
        // majors. Only "make a plan" puts anything in the Sandbox.
        let kept = degreePeekAudits[replace.goals] ?? degree.whatIfs.first { $0.goals == replace.goals }
        var audit = kept.flatMap { now.timeIntervalSince($0.fetchedAt) < Self.degreeStaleAfter ? $0 : nil }
        if audit == nil { audit = await peekWhatIf(replace) }
        guard let audit else {
            return .failed(degreeStatus.line(now: now) ?? Self.degreeFailedLine)
        }
        let add = plans.first { $0.change != .newProgram }
        return .ready(DegreeProgramCheck(replace: labeled(audit), addPlan: add,
                                         currentName: selectedDegreeChipTitle))
    }

    /// Runs the "add it beside my major" what-if and returns its audit, also
    /// without filing it.
    func runDegreeProgramAdd(_ plan: PathWhatIfPlan) async -> DegreeLabeledAudit? {
        await peekWhatIf(plan).map(labeled)
    }

    /// An audit labelled as the Sandbox labels a tried major.
    private func labeled(_ audit: DegreeAudit) -> DegreeLabeledAudit {
        let label = DegreeWhatIf.headline(current: degree.current?.goals, target: audit.goals,
                                          descriptions: degreeDescriptions)
        return DegreeLabeledAudit(degreeID: selectedStudentDegree?.id ?? "", label: label, audit: audit)
    }

    private var selectedDegreeChipTitle: String {
        let degrees = degree.degrees
        let titles = DegreeGoals.chipTitles(for: degrees.map { $0.goals }, descriptions: degreeDescriptions)
        guard let id = selectedStudentDegree?.id,
              let index = degrees.firstIndex(where: { $0.id == id }), index < titles.count else {
            return "your major"
        }
        return titles[index].lowercased()
    }
}
