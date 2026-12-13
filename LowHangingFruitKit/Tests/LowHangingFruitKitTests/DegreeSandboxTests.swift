import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// The Sandbox (2026-12-12, Olisa chose option B and named it "Sandbox"): the
// saved-plan store and rules (Kit, pure), the AppState wiring, and source pins
// for the screens, which no test can draw.

private func sandboxSource(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

private func repoFile(_ relative: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent(relative), encoding: .utf8)
}

private func plan(_ terms: [(String, [String])]) -> DegreePlan {
    DegreePlan(terms: terms.map { term, codes in
        PlannedTerm(termCode: term, courses: codes.map { PlannedCourse(code: $0, title: nil, credits: 1) })
    })
}

private func scratch() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("sandbox-\(UUID().uuidString)", isDirectory: true)
}

private let whole = Date(timeIntervalSince1970: 1_800_000_000)

private func entry(_ name: String = "philosophy", saved: Date = whole, plan p: DegreePlan? = nil,
                   baseline: DegreePlan = .empty) -> DegreeSandboxEntry {
    DegreeSandboxEntry(
        name: name, savedAt: saved, plan: p ?? plan([("202710", ["PHIL 1000"])]), baseline: baseline,
        audits: [DegreeSandboxAudit(degreeID: "d", label: name, audit: DegreeAudit(
            goals: DegreeGoals(school: "CAS", majors: ["PHIL"]), isWhatIf: true, percentComplete: nil,
            degreeLabel: nil, catalogYearLabel: nil, blocks: [], courses: [], fetchedAt: whole))],
        finishTerm: "202710")
}

@Suite("Degree sandbox: the store and rules")
struct DegreeSandboxStoreTests {
    @Test("a card's name drops the scaffolding and keeps what it would be")
    func cardNames() {
        #expect(DegreeSandbox.cardName("switch to computer engineering, bse") == "computer engineering")
        #expect(DegreeSandbox.cardName("switch to finance, bs") == "finance")
        #expect(DegreeSandbox.cardName("+ mathematics minor") == "+ mathematics minor")
        #expect(DegreeSandbox.cardName("cs + math minor") == "cs + math minor")
        #expect(DegreeSandbox.cardName("philosophy, politics and economics") == "philosophy, politics and economics")
        #expect(DegreeSandbox.cardName("") == "")
    }

    @Test("a name keeps one colour, whatever scaffolding it is written with")
    func cardColours() {
        let a = DegreeSandbox.cardColorIndex("switch to finance, bs", count: 6)
        #expect(a == DegreeSandbox.cardColorIndex("Finance", count: 6))
        #expect((0..<6).contains(a))
        #expect(DegreeSandbox.cardColorIndex("anything", count: 0) == 0)
    }

    @Test("a saved list round-trips through the file")
    func roundTrip() throws {
        let store = DegreeSandboxStore(directory: scratch())
        let list = [entry("a"), entry("b")]
        try store.save(list)
        #expect(store.load() == list)
    }

    @Test("a missing file is empty; garbage is moved aside; one damaged entry costs only itself")
    func lenient() throws {
        let dir = scratch()
        let store = DegreeSandboxStore(directory: dir)
        #expect(store.load().isEmpty)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.fileURL)
        #expect(store.load(now: whole).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        let moved = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(moved.contains { $0.hasPrefix("degree-sandbox.json.corrupt-") })
        // One entry with a broken body beside a good one.
        try store.save([entry("good")])
        var text = try String(contentsOf: store.fileURL, encoding: .utf8)
        text = text.replacingOccurrences(of: "\"entries\":[", with: "\"entries\":[{\"id\":5},")
        try Data(text.utf8).write(to: store.fileURL)
        #expect(store.load().map(\.name) == ["good"])
    }

    @Test("the cap refuses the thirteenth and never drops an older plan")
    func cap() {
        var list: [DegreeSandboxEntry] = []
        for index in 0..<DegreeSandbox.maxEntries {
            guard case .added(let next) = DegreeSandbox.adding(entry("p\(index)"), to: list) else {
                Issue.record("refused too early"); return
            }
            list = next
        }
        #expect(list.count == 12)
        #expect(DegreeSandbox.adding(entry("one more"), to: list) == .full)
        #expect(list.map(\.name).contains("p0"))
        #expect(DegreeSandbox.fullLine == "sandbox is full · delete one first")
    }

    @Test("delete removes one; clear removes the file and quarantined copies")
    func deleteAndClear() throws {
        let a = entry("a"), b = entry("b")
        #expect(DegreeSandbox.deleting(id: a.id, from: [a, b]) == [b])
        let dir = scratch()
        let store = DegreeSandboxStore(directory: dir)
        try store.save([a])
        try Data("x".utf8).write(to: dir.appendingPathComponent("degree-sandbox.json.corrupt-1"))
        store.clear()
        #expect((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) == [])
    }

    @Test("out of date means the live plan is no longer the baseline; locked-in is never out of date")
    func outOfDate() {
        let base = plan([("202710", ["CIS 1200"])])
        let saved = entry(baseline: base)
        #expect(!saved.isOutOfDate(current: base))
        #expect(saved.pageStatus(current: base) == .open)
        let changed = plan([("202710", ["CIS 1200", "MATH 1400"])])
        #expect(saved.isOutOfDate(current: changed))
        #expect(saved.pageStatus(current: changed) == .stale)
        #expect(saved.proposal.lockIn(current: changed) == .stale)
        let locked = DegreeSandbox.markingLockedIn(id: saved.id, in: [saved])[0]
        #expect(!locked.isOutOfDate(current: changed))
        #expect(locked.pageStatus(current: changed) == .lockedIn)
    }

    @Test("a card's pills are future terms in cu, capped with +n; the caption is relative and lower case")
    func cardParts() {
        let now = whole
        let first = DegreePlanMath.firstPlanTermCode(now: now)
        var terms: [(String, [String])] = [("200010", ["OLD 1000"])]
        var code = first
        for _ in 0..<8 { terms.append((code, ["A 100", "B 100"])); code = DegreePlanMath.nextTermCode(after: code) ?? code }
        let big = entry(plan: plan(terms))
        let pills = big.termPills(now: now)
        #expect(pills == Array(repeating: "2 cu", count: 6) + ["+2"])
        #expect(entry(saved: now.addingTimeInterval(-3 * 86_400)).savedCaption(now: now) == "saved 3 days ago")
        #expect(entry(saved: now.addingTimeInterval(-60)).savedCaption(now: now) == "saved just now")
        #expect(entry().finishText == "fall 2027" || entry().finishText?.hasSuffix("2027") == true)
    }

    @Test("the page opens on saved only when something is saved")
    func openingTab() {
        #expect(DegreeSandbox.opensOnSaved(count: 1))
        #expect(!DegreeSandbox.opensOnSaved(count: 0))
    }
}

@MainActor
@Suite("Degree sandbox: the live state")
struct DegreeSandboxStateTests {
    private func makeState(fixture: Bool) throws -> AppState {
        let suite = "DegreeSandboxStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(fixture)
        return state
    }

    private func held(_ state: AppState, base: DegreePlan, proposed: DegreePlan) -> UUID {
        var message = DegreeAdvisorMessage(
            id: UUID(), isUser: false, text: "here", changes: [], planBefore: nil, undone: false, failed: false)
        message.proposal = DegreeProposal(program: "philosophy", plan: proposed, baseline: base, audits: [])
        state.degreeAdvisorMessages = [message]
        return message.id
    }

    @Test("saving a proposal keeps it, once, on disk, and delete removes it")
    func saveAndDelete() throws {
        let state = try makeState(fixture: false)
        let base = plan([("202710", ["CIS 1200"])])
        state.degreePlan = base
        let id = held(state, base: base, proposed: plan([("202710", ["CIS 1200", "PHIL 1000"])]))
        #expect(state.saveDegreeProposalToSandbox(messageID: id) == .saved)
        #expect(state.saveDegreeProposalToSandbox(messageID: id) == .alreadySaved)
        #expect(state.degreeSandboxPlans.count == 1)
        #expect(state.degreeSandboxStore.load().count == 1)
        state.deleteDegreeSandboxPlan(id: state.degreeSandboxPlans[0].id)
        #expect(state.degreeSandboxPlans.isEmpty)
        #expect(state.degreeSandboxStore.load().isEmpty)
        #expect(state.saveDegreeProposalToSandbox(messageID: UUID()) == .gone)
    }

    @Test("the thirteenth save is refused")
    func full() throws {
        let state = try makeState(fixture: false)
        let base = plan([("202710", ["CIS 1200"])])
        state.degreePlan = base
        for index in 0..<12 {
            let id = held(state, base: base, proposed: plan([("202710", ["CIS 1200", "PHIL \(1000 + index)"])]))
            #expect(state.saveDegreeProposalToSandbox(messageID: id) == .saved)
        }
        let id = held(state, base: base, proposed: plan([("202710", ["CIS 1200", "PHIL 9999"])]))
        #expect(state.saveDegreeProposalToSandbox(messageID: id) == .full)
        #expect(state.degreeSandboxPlans.count == 12)
    }

    @Test("lock-in from a saved plan commits through the same path and keeps the entry as locked in")
    func lockIn() throws {
        let state = try makeState(fixture: true)
        let base = plan([("202710", ["CIS 1200"])])
        let proposed = plan([("202710", ["CIS 1200", "PHIL 1000"])])
        state.degreePlan = base
        let saved = entry(plan: proposed, baseline: base)
        state.degreeSandboxPlans = [saved]
        #expect(state.lockInDegreeSandboxPlan(id: saved.id) == .locked)
        #expect(state.degreePlan == proposed)
        #expect(state.degreeSandboxPlans.first?.status == .lockedIn)
        #expect(state.lockInDegreeSandboxPlan(id: saved.id) == .gone)
    }

    @Test("lock-in is refused when the plan changed since, and writes nothing")
    func lockInStale() throws {
        let state = try makeState(fixture: true)
        let base = plan([("202710", ["CIS 1200"])])
        let saved = entry(plan: plan([("202710", ["CIS 1200", "PHIL 1000"])]), baseline: base)
        let moved = plan([("202710", ["CIS 1200", "MATH 1400"])])
        state.degreePlan = moved
        state.degreeSandboxPlans = [saved]
        #expect(state.lockInDegreeSandboxPlan(id: saved.id) == .stale)
        #expect(state.degreePlan == moved)
        #expect(state.degreeSandboxPlans.first?.status == .open)
    }

    @Test("fixture data never writes the file")
    func fixtureInMemory() throws {
        let state = try makeState(fixture: true)
        let base = plan([("202710", ["CIS 1200"])])
        state.degreePlan = base
        let id = held(state, base: base, proposed: plan([("202710", ["CIS 1200", "PHIL 1000"])]))
        #expect(state.saveDegreeProposalToSandbox(messageID: id) == .saved)
        #expect(state.degreeSandboxPlans.count == 1)
        #expect(!FileManager.default.fileExists(atPath: state.degreeSandboxStore.fileURL.path))
    }

    @Test("clearing the degree data deletes the file and the list")
    func disconnectClears() throws {
        let state = try makeState(fixture: false)
        let base = plan([("202710", ["CIS 1200"])])
        state.degreePlan = base
        let id = held(state, base: base, proposed: plan([("202710", ["CIS 1200", "PHIL 1000"])]))
        _ = state.saveDegreeProposalToSandbox(messageID: id)
        #expect(FileManager.default.fileExists(atPath: state.degreeSandboxStore.fileURL.path))
        state.clearDegreeData()
        #expect(state.degreeSandboxPlans.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: state.degreeSandboxStore.fileURL.path))
    }
}

@Suite("Degree sandbox: the source")
struct DegreeSandboxSourceTests {
    @Test("the Schedule header has the sandbox button, labelled, and no shape cluster")
    func headerButton() throws {
        let hub = try sandboxSource("DegreeHubPage.swift")
        #expect(hub.contains("Button { open(.sandbox) }"))
        #expect(hub.contains(".accessibilityLabel(\"sandbox\")"))
        #expect(!hub.contains("SmoothFormShapes"))
        #expect(!hub.contains("try another major"))
        // Other pages keep the cluster.
        #expect(try sandboxSource("DegreeWhatsLeftPage.swift").contains("SmoothFormHeader("))
    }

    @Test("the Sandbox page: title, saved then browse, the opening rule, the card's parts, the existing search")
    func page() throws {
        let page = try sandboxSource("DegreeSandboxPage.swift")
        #expect(DegreeHubRoute.sandbox.title == "Sandbox")
        #expect(DegreeSandboxTab.allCases.map(\.label) == ["saved", "browse"])
        // 2026-12-12: tried majors live under saved, not browse.
        #expect(page.contains("DegreeSandbox.opensOnSaved(count: state.degreeSandboxPlans.count + tried.count)"))
        #expect(page.contains("triedCard(entry)"))
        #expect(!page.contains("SmoothSectionHeader(\"tried\""))
        #expect(page.contains("SmoothSegmentPicker("))
        #expect(page.contains("nothing saved yet"))
        // 2026-12-12: "+ new" is a menu: a blank plan, or browse.
        #expect(page.contains("Button(\"browse majors\") { picked = .browse }"))
        #expect(page.contains("Button(\"blank plan\")"))
        #expect(page.contains("Text(\"+ new\")"))
        // 2026-12-13: a delete happens at once and can be undone for 3 seconds.
        #expect(page.contains("state.deleteForUndo(target)"))
        #expect(page.contains("state.undoDegreeSandboxDelete(note.undo)"))
        #expect(page.contains("static let undoWindow: Duration = .seconds(3)"))
        #expect(page.contains("you just deleted"))
        // 2026-12-12: one line per card: name, the trailing finish term (or
        // "out of date" / "locked in"), and a strip of bars with no numbers.
        #expect(page.contains("card.name"))
        #expect(page.contains("card.trailing"))
        // Later the same day: a solid card with no bars drawn.
        #expect(!page.contains("card.bars"))
        #expect(page.contains("struct DegreeSandboxCard: View"))
        #expect(!page.contains("strokeBorder(Color.smoothRule"))
        #expect(!page.contains("card.caption"))
        #expect(!page.contains("card.pills"))
        #expect(page.contains("trailing = \"out of date\""))
        #expect(page.contains("trailing = \"locked in\""))
        #expect(page.contains("entry.termBars(now: now)"))
        #expect(!page.contains("out of date · ask again"))
        #expect(page.contains("DegreeWhatIfSearch("))
        // 2026-12-12: a tried card opens a schedule, never the requirements screen.
        #expect(!page.contains("DegreeAuditPage(entry: opened)"))
        #expect(page.contains("DegreeProposalPage(savedID: id)"))
        #expect(!page.contains("recommended"))
    }

    @Test("the proposal page runs lock this in, then one row of save to sandbox and not now, then the footnote; a saved plan can be deleted")
    func proposalButtons() throws {
        let page = try sandboxSource("DegreeProposalPage.swift")
        let lock = try #require(page.range(of: "Text(\"lock this in\")"))
        let save = try #require(page.range(of: "saveButton\n"))
        let notNow = try #require(page.range(of: "Text(\"not now\")"))
        let note = try #require(page.range(of: "Text(\"this changes your plan in smooth, not your major at penn\")"))
        #expect(lock.lowerBound < save.lowerBound)
        #expect(save.lowerBound < notNow.lowerBound)
        #expect(notNow.lowerBound < note.lowerBound)
        // The two links share one row; the only solid button is lock this in.
        let row = String(page[save.lowerBound..<notNow.lowerBound])
        #expect(row.contains("Spacer(minLength: 8)"))
        // The saved caption moved here from the card.
        #expect(page.contains("entry.savedCaption(now: Date())"))
        #expect(page.contains("\"save to sandbox\""))
        #expect(page.contains("confirmationDialog(\"delete this plan?\""))
        #expect(page.contains("state.deleteDegreeSandboxPlan(id: sourceID)"))
    }

    @Test("the demo seams and the privacy text")
    func demoAndPrivacy() throws {
        let progress = try sandboxSource("DegreeProgressView.swift")
        #expect(progress.contains("-LHFSandboxDemo"))
        #expect(progress.contains("-LHFShowSandbox"))
        #expect(try sandboxSource("AppState+DegreeSandbox.swift").contains("func installDegreeSandboxDemo("))
        #expect(try repoFile("docs/PRIVACY.md").contains("Sandbox (since 2026-12-12)"))
        #expect(try repoFile("docs/site/privacy.html").contains("Sandbox (since 2026-12-12)"))
    }
}


private func triedAudit(_ majors: [String], label: String = "switch to philosophy, ba") -> DegreeLabeledAudit {
    DegreeLabeledAudit(degreeID: "d", label: label, audit: DegreeAudit(
        goals: DegreeGoals(school: "CAS", majors: majors), isWhatIf: true, percentComplete: nil,
        degreeLabel: nil, catalogYearLabel: nil, blocks: [], courses: [], fetchedAt: whole))
}

@Suite("Degree sandbox: a tried major opens a schedule")
struct DegreeSandboxTriedTests {
    @Test("the question: switch or add wording, lower case, nothing recommended")
    func question() {
        let switched = DegreeSandbox.triedQuestion(label: "Switch to Philosophy, BA")
        #expect(switched == "plan the rest of my degree if i switched to philosophy, finishing as early as i can")
        let added = DegreeSandbox.triedQuestion(label: "+ math minor")
        #expect(added == "plan the rest of my degree if i added math minor, finishing as early as i can")
        #expect(DegreeSandbox.triedQuestion(label: "add finance concentration").contains("if i added finance concentration"))
        #expect(!switched.contains("recommend"))
    }

    @Test("the source key is stable and tells programs apart; an old file without it decodes")
    func key() throws {
        let a = DegreeSandbox.sourceKey(goals: DegreeGoals(school: "CAS", majors: ["PHIL"]))
        #expect(a == DegreeSandbox.sourceKey(goals: DegreeGoals(school: "CAS", majors: ["PHIL"])))
        #expect(a != DegreeSandbox.sourceKey(goals: DegreeGoals(school: "CAS", majors: ["MATH"])))
        #expect(a != DegreeSandbox.sourceKey(goals: DegreeGoals(school: "CAS", majors: ["PHIL"], minors: ["MATH"])))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var object = try JSONSerialization.jsonObject(
            with: encoder.encode(entry())) as! [String: Any]
        object.removeValue(forKey: "sourceKey")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let old = try decoder.decode(DegreeSandboxEntry.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.sourceKey == nil)
    }

    @Test("a tried major with a saved schedule is not listed twice")
    func dedupe() {
        let phil = triedAudit(["PHIL"])
        let math = triedAudit(["MATH"], label: "switch to math")
        var saved = entry()
        saved.sourceKey = DegreeSandbox.sourceKey(goals: phil.audit.goals)
        #expect(DegreeSandbox.unsavedTried([phil, math], saved: [saved]).map(\.label) == [math.label])
        #expect(DegreeSandbox.unsavedTried([phil, math], saved: [entry()]).count == 2)
    }

    @MainActor
    @Test("a blank plan copies the student's plan, takes a name, and leaves the real plan alone")
    func blankPlan() throws {
        let suite = "DegreeSandboxBlankTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(true)
        state.loadDegreePlanIfNeeded()
        let before = state.degreePlan
        guard case .saved(let id) = state.createDegreeSandboxPlan(name: "  Double Major  ") else {
            Issue.record("expected saved"); return
        }
        let entry = try #require(state.degreeSandboxPlan(id: id))
        #expect(entry.name == "double major")
        #expect(entry.plan == state.degreePlan)
        #expect(entry.baseline == state.degreePlan)
        #expect(state.degreePlan == before)
        guard case .saved(let other) = state.createDegreeSandboxPlan(name: "") else {
            Issue.record("expected saved"); return
        }
        #expect(state.degreeSandboxPlan(id: other)?.name == "my plan")
        state.deleteDegreeSandboxPlan(id: id)
        #expect(state.degreeSandboxPlan(id: id) == nil)
        #expect(state.degreeSandboxPlans.count == 1)
    }

    @MainActor
    @Test("fixture planning saves once and a second call returns the same entry")
    func fixturePlanning() async throws {
        let suite = "DegreeSandboxTriedTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(true)
        let tried = triedAudit(["PHIL"])
        let first = await state.planTriedMajor(tried)
        guard case .saved(let id) = first else { Issue.record("expected saved, got \(first)"); return }
        let second = await state.planTriedMajor(tried)
        #expect(second == .saved(id))
        #expect(state.degreeSandboxPlans.count == 1)
        #expect(state.degreeSandboxPlans[0].name == "philosophy")
        #expect(state.degreeAdvisorMessages.isEmpty)
    }

    @Test("source pins: the page plans, the method leaves the chat and the plan alone")
    func pins() throws {
        let page = try sandboxSource("DegreeSandboxPage.swift")
        #expect(page.contains("planTriedMajor("))
        #expect(!page.contains("DegreeAuditPage(entry: opened)"))
        let state = try sandboxSource("AppState+DegreeSandbox.swift")
        let start = try #require(state.range(of: "func planTriedMajor("))
        let end = try #require(state.range(of: "func deleteDegreeSandboxPlan("))
        let body = String(state[start.lowerBound..<end.lowerBound])
        #expect(!body.contains("degreeAdvisorMessages.append"))
        #expect(!body.contains("commitDegreePlan"))
        #expect(try sandboxSource("DegreeProposalPage.swift").contains("see requirements"))
    }
}

@Suite("Sandbox swipe to delete")
struct DegreeSandboxSwipeDeleteTests {
    private func source() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/DegreeSandboxPage.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("every Sandbox card is wrapped in the swipe, and a swipe can never open the card")
    func wired() throws {
        let text = try source()
        #expect(text.contains("DegreeSwipeToDelete(enabled: !editing, onTap:"))
        // The dashboard's own rules, never a second set of thresholds.
        #expect(text.contains("CompletionSwipe.acceptsCompletion("))
        #expect(text.contains("CompletionSwipe.axis("))
        // The scroll keeps the touch.
        #expect(text.contains(".simultaneousGesture(drag"))
        // No card is a Button: a button under the drag fires when the finger
        // lifts, which opened a plan at the end of a swipe.
        let saved = try #require(text.range(of: "private var savedTab"))
        let helper = try #require(text.range(of: "private func deletable"))
        #expect(!text[saved.lowerBound..<helper.lowerBound].contains("Button { savedRoute"))
        #expect(!text.contains("Button { plan(entry, key: key) }"))
        #expect(text.contains(".onTapGesture { if !swiping { onTap() } }"))
    }

    @MainActor
    @Test("a deleted saved plan comes back where it was; a deleted tried major comes back too")
    func undo() throws {
        let suite = "DegreeSandboxSwipeDeleteTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(true)
        state.loadDegreePlanIfNeeded()
        state.loadDegreeSandboxIfNeeded()
        guard case .saved(let first) = state.createDegreeSandboxPlan(name: "one"),
              case .saved = state.createDegreeSandboxPlan(name: "two") else {
            Issue.record("could not create plans"); return
        }
        let before = state.degreeSandboxPlans
        let token = try #require(state.deleteForUndo(.saved(first)))
        #expect(!state.degreeSandboxPlans.contains { $0.id == first })
        state.undoDegreeSandboxDelete(token)
        #expect(state.degreeSandboxPlans == before)
        // Undoing twice adds nothing.
        state.undoDegreeSandboxDelete(token)
        #expect(state.degreeSandboxPlans == before)
        // Nothing to delete, nothing to undo.
        #expect(state.deleteForUndo(.saved(UUID())) == nil)

        if let audit = state.degree.whatIfs.first {
            let kept = state.degree.whatIfs
            let tried = try #require(state.deleteForUndo(.tried(audit.goals)))
            #expect(!state.degree.whatIfs.contains { $0.goals == audit.goals })
            state.undoDegreeSandboxDelete(tried)
            #expect(state.degree.whatIfs == kept)
        }
    }
}

@Suite("Browse: a program's page")
struct DegreeProgramCheckTests {
    private func source(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test("a row in browse opens the program's page; the list runs nothing itself")
    func wiring() throws {
        let sandbox = try source("DegreeSandboxPage.swift")
        #expect(sandbox.contains("onOpen: { programRoute = $0 }"))
        #expect(sandbox.contains("DegreeProgramCheckPage(entry: entry)"))
        #expect(sandbox.contains(".pathSignInSheet(enabled: programRoute == nil)"))
        let page = try source("DegreeProgramCheckPage.swift")
        // The circle opens Penn's audit; both buttons go through the Sandbox's own planner call.
        #expect(page.contains("DegreeAuditPage(entry: check.replace)"))
        #expect(page.contains("state.planTriedMajor(audit)"))
        // One heading and one word per square; the major is only a VoiceOver hint.
        #expect(page.contains("Text(\"make a plan\")"))
        #expect(page.contains("title: \"replace\""))
        #expect(page.contains("title: \"add\""))
        #expect(page.contains("Text(busy ? \"planning…\" : title)"))
        #expect(!page.contains("Text(detail)"))
        // "add to" is offered only when Penn's rules allow one.
        #expect(page.contains("if check.addPlan != nil"))
        // Two squares side by side, each with its own symbol.
        #expect(page.contains("symbol: \"arrow.left.arrow.right\""))
        #expect(page.contains("symbol: \"plus\""))
        #expect(page.contains("Color.clear.aspectRatio(1, contentMode: .fit)"))
        #expect(page.contains("DegreeProgramLoading(still: reduceMotion)"))
        // The percent is Penn's ring figure, never a new estimate.
        #expect(page.contains("DegreeProgressMath.ring(for: check.replace.audit).fraction"))
    }

    @MainActor
    @Test("the demo answers with an audit for the row and can plan it")
    func fixtureCheck() async throws {
        let suite = "DegreeProgramCheckTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(true)
        guard FeatureFlags.degreeProgress else { return }
        let programs = await state.loadDegreePrograms()
        let entries = state.degreeProgramEntries(programs)
        let entry = try #require(entries.first)
        // Once to load the demo's degree; then the look under test starts
        // from a settled list of tried majors and nothing held.
        _ = await state.checkDegreeProgram(entry)
        state.degreePeekAudits = [:]
        let triedBefore = state.degree.whatIfs
        let result = await state.checkDegreeProgram(entry)
        guard case .ready(let check) = result else { Issue.record("expected ready, got \(result)"); return }
        #expect(check.replace.audit.isWhatIf)
        #expect(!check.currentName.isEmpty)
        // A look files nothing: no tried major, no saved plan.
        #expect(state.degree.whatIfs == triedBefore)
        #expect(state.degreeSandboxPlans.isEmpty)
        // A second look reuses the held audit.
        #expect(await state.checkDegreeProgram(entry) == result)
        #expect(state.degree.whatIfs == triedBefore)
        let made = await state.planTriedMajor(check.replace)
        guard case .saved = made else { Issue.record("expected a saved plan, got \(made)"); return }
        #expect(state.degreeSandboxPlans.count == 1)
    }
}
