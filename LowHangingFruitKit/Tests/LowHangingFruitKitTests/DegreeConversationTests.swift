import Foundation
import Testing
@testable import LowHangingFruitKit

@Suite("Degree conversation")
struct DegreeConversationTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private let position = StairPosition(current: 5, total: 8, goalTermCode: "202810")

    private func road(
        headline: DegreeRoadHeadline = .noPlan, stops: [DegreeRoadStop] = [], next: DegreeRoadNextStep? = nil
    ) -> DegreeRoad {
        DegreeRoad(headline: headline, sooner: nil, stops: stops, nextStep: next, nextStepStopID: nil)
    }

    private func termStop(_ code: String, _ state: DegreeRoadTermState = .planned, classes: Int = 4) -> DegreeRoadStop {
        DegreeRoadStop(id: code, kind: .term(
            termCode: code, state: state, classes: classes, credits: 4, overLimit: false, isFinish: false))
    }

    private func brief(
        position: StairPosition? = nil, road: DegreeRoad? = nil, open: Int = 0, last: String? = nil,
        registration: String? = nil
    ) -> DegreeConversation.Briefing {
        DegreeConversation.briefing(
            position: position, road: road ?? self.road(), openAdvisorQuestions: open,
            lastQuestion: last, registrationTerm: registration)
    }

    // MARK: Briefing

    @Test("line 1 names the step and the goal, or invites a look without a position")
    func leadLine() {
        #expect(brief(position: position).lead == "you're on step 5 of 8, goal spring 2028.")
        #expect(brief(position: nil).lead == "let's look at your degree.")
    }

    @Test("each extra line, alone")
    func eachExtra() {
        let past = road(headline: .finish(termCode: "202830", semestersToGo: 4, checked: true))
        #expect(brief(position: position, road: past).extras == ["your plan ends fall 2028, after your goal."])
        #expect(brief(registration: "202710").extras == ["registration for spring 2027 is coming up."])
        let room = road(next: .room(termCode: "202710", more: 1))
        #expect(brief(road: room).extras == ["spring 2027 has room for 1 more."])
        let none = road(headline: .finish(termCode: "202710", semestersToGo: 1, checked: false),
                        stops: [termStop("202630", .now), termStop("202710")], next: .planTheRest)
        #expect(brief(road: none).extras == ["nothing's planned after spring 2027."])
        #expect(brief(open: 2).extras == ["2 questions for your advisor are open."])
        #expect(brief(open: 1).extras == ["1 question for your advisor is open."])
    }

    @Test("no extras when nothing applies, and a plan that ends on the goal is not after it")
    func noExtras() {
        let onGoal = road(headline: .finish(termCode: "202810", semestersToGo: 3, checked: true))
        #expect(brief(position: position, road: onGoal).extras.isEmpty)
        #expect(!DegreeConversation.planEndsAfterGoal(road: onGoal, position: position))
        #expect(!DegreeConversation.planEndsAfterGoal(road: onGoal, position: nil))
        #expect(!DegreeConversation.planEndsAfterGoal(road: road(), position: position))
    }

    @Test("at most two extras, in the spec's order")
    func order() {
        let r = road(headline: .finish(termCode: "202830", semestersToGo: 4, checked: true),
                     next: .room(termCode: "202710", more: 2))
        let all = brief(position: position, road: r, open: 3, registration: "202710")
        #expect(all.extras == ["your plan ends fall 2028, after your goal.",
                               "registration for spring 2027 is coming up."])
        let noPast = brief(position: position, road: road(next: .room(termCode: "202710", more: 2)),
                           open: 3, registration: "202710")
        #expect(noPast.extras == ["registration for spring 2027 is coming up.", "spring 2027 has room for 2 more."])
        let tail = brief(road: road(next: .room(termCode: "202710", more: 2)), open: 3)
        #expect(tail.extras == ["spring 2027 has room for 2 more.", "3 questions for your advisor are open."])
        #expect(DegreeConversation.Briefing.maxExtras == 2)
    }

    @Test("a kept question from earlier this term comes first, with a chip that resends it")
    func lastTime() {
        let b = brief(position: position, last: "  what if i switch to finance?  ")
        #expect(b.lastTime?.line == "last time: “what if i switch to finance?”")
        #expect(b.lastTime?.question == "what if i switch to finance?")
        #expect(DegreeConversation.Briefing.pickItUp == "pick it up")
        #expect(brief(last: "   ").lastTime == nil)
        #expect(brief().lastTime == nil)
    }

    // MARK: Replies

    @Test("replies: the state's own first, then the four that are always there")
    func repliesOrder() {
        let always = ["what if i switch to…", "i'm thinking about…", "can i finish early?", "add a minor…"]
        let plain = DegreeConversation.replies(
            position: position, road: road(), openAdvisorQuestions: 0, registrationTerm: nil)
        #expect(plain.map(\.label) == always)

        let room = DegreeConversation.replies(
            position: position, road: road(next: .room(termCode: "202710", more: 1)),
            openAdvisorQuestions: 0, registrationTerm: nil)
        #expect(room.first?.label == "plan spring 2027")

        let reg = DegreeConversation.replies(
            position: position, road: road(), openAdvisorQuestions: 0, registrationTerm: "202710")
        #expect(reg.first?.label == "plan spring 2027")
        #expect(reg.first?.kind == .send)
    }

    @Test("replies are capped at five and the state's own chips win the slots")
    func repliesCap() {
        let past = road(headline: .finish(termCode: "202830", semestersToGo: 4, checked: true), next: .planTheRest)
        let r = DegreeConversation.replies(
            position: position, road: past, openAdvisorQuestions: 2, registrationTerm: "202710")
        #expect(r.count == DegreeConversation.maxReplies)
        #expect(r.map(\.label) == ["plan spring 2027", "plan the rest", "fit my plan to my goal",
                                   "my advisor questions", "what if i switch to…"])
        #expect(r[1].message == "plan the rest of my degree")
        #expect(r[3].kind == .advisorQuestions)
    }

    @Test("a chip that ends in an ellipsis prefills; a full question sends")
    func repliesKinds() {
        let r = DegreeConversation.replies(
            position: nil, road: road(), openAdvisorQuestions: 0, registrationTerm: nil)
        for reply in r {
            #expect(reply.label.hasSuffix("…") == (reply.kind == .prefill), "\(reply.label)")
        }
        #expect(r.first { $0.label == "i'm thinking about…" }?.message == "i'm thinking about switching to ")
        #expect(r.first { $0.label == "can i finish early?" }?.kind == .send)
    }

    @Test("the what-if card's chips: send, prefill, and a local one")
    func whatIfChips() {
        let chips = DegreeConversation.whatIfReplies()
        #expect(chips.map(\.label) == ["what carries over?", "keep exploring…", "back to my degree"])
        #expect(chips.map(\.kind) == [.send, .prefill, .clearWhatIf])
    }

    // MARK: Steps and the goal

    @Test("a step's term, counting back from the goal")
    func stepTerms() {
        #expect(DegreeConversation.termCode(ofStep: 8, in: position) == "202810")
        #expect(DegreeConversation.termCode(ofStep: 5, in: position) == "202630")
        #expect(DegreeConversation.termCode(ofStep: 1, in: position) == "202430")
        #expect(DegreeConversation.termCode(ofStep: 0, in: position) == nil)
        #expect(DegreeConversation.termCode(ofStep: 9, in: position) == nil)
    }

    @Test("stepQuestion: a past step asks how it counted, now and ahead ask what is in it")
    func stepQuestions() {
        #expect(DegreeConversation.stepQuestion(step: 2, position: position) == "how did spring 2025 count?")
        #expect(DegreeConversation.stepQuestion(step: 4, position: position) == "how did spring 2026 count?")
        #expect(DegreeConversation.stepQuestion(step: 5, position: position) == "what's in fall 2026?")
        #expect(DegreeConversation.stepQuestion(step: 6, position: position) == "what's in spring 2027?")
        #expect(DegreeConversation.stepQuestion(step: 8, position: position) == "what's in spring 2028?")
        #expect(DegreeConversation.stepQuestion(step: 12, position: position) == nil)
    }

    @Test("the goal chips: one before, the goal, two after, fall and spring only")
    func goalChips() {
        #expect(DegreeConversation.goalChips(goalTermCode: "202810") == ["202730", "202810", "202830", "202910"])
        #expect(DegreeConversation.goalChips(goalTermCode: "202830") == ["202810", "202830", "202910", "202930"])
        #expect(DegreeConversation.goalChips(goalTermCode: "bogus").isEmpty)
        #expect(DegreeConversation.goalSetLine("202830") == "goal set: fall 2028.")
    }

    @Test("the goal's precedence: the stored word, then the plan summary's target, then the eighth")
    func goalPrecedence() {
        let history: [String: [String]] = ["202430": ["CIS 1200"], "202510": ["CIS 1600"], "202530": ["CIS 2400"],
                                            "202610": ["CIS 2620"]]
        func goal(stored: String?, target: String?) -> String? {
            StairPosition.make(history: history, storedGoalTermCode: stored, targetTermCode: target,
                               now: date(2026, 11, 28), calendar: cal)?.goalTermCode
        }
        #expect(goal(stored: nil, target: nil) == "202810")
        #expect(goal(stored: nil, target: "202830") == "202830")
        #expect(goal(stored: "202730", target: "202830") == "202730")
        // An invalid stored goal (summer, before the first term, junk) is passed over.
        #expect(goal(stored: "202720", target: "202830") == "202830")
        #expect(goal(stored: "202310", target: "202830") == "202830")
        #expect(goal(stored: "junk", target: nil) == "202810")
        // Both invalid: the eighth semester.
        #expect(goal(stored: "202720", target: "202420") == "202810")
    }

    @Test("the stored goal keeps only fall and spring codes")
    func goalStore() {
        let suite = "DegreeConversationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(DegreeGoalStore.load(defaults) == nil)
        #expect(!DegreeGoalStore.save("202720", to: defaults))
        #expect(!DegreeGoalStore.save("nope", to: defaults))
        #expect(DegreeGoalStore.save("202830", to: defaults))
        #expect(DegreeGoalStore.load(defaults) == "202830")
        #expect(DegreeGoalStore.key == "degreeGoalTermV1")
        DegreeGoalStore.clear(defaults)
        #expect(DegreeGoalStore.load(defaults) == nil)
    }

    // MARK: Registration

    @Test("registration windows at every boundary")
    func registration() {
        func term(_ y: Int, _ m: Int, _ d: Int) -> String? {
            DegreeConversation.registrationTerm(now: date(y, m, d), calendar: cal)
        }
        // The coming spring, Oct 20 to Nov 20 inclusive; the year rolls.
        #expect(term(2026, 10, 19) == nil)
        #expect(term(2026, 10, 20) == "202710")
        #expect(term(2026, 11, 20) == "202710")
        #expect(term(2026, 11, 21) == nil)
        // The coming fall, Mar 20 to Apr 20 inclusive.
        #expect(term(2027, 3, 19) == nil)
        #expect(term(2027, 3, 20) == "202730")
        #expect(term(2027, 4, 20) == "202730")
        #expect(term(2027, 4, 21) == nil)
        #expect(term(2026, 11, 28) == nil)
        #expect(term(2026, 7, 4) == nil)
        #expect(DegreeConversation.footNudge("202710") == "plan spring 2027 ↑")
    }

    // MARK: The two staircases

    private func course(_ code: String) -> AuditCourse {
        AuditCourse(code: code, title: "t", credits: 1, termCode: nil, isInProgress: false, isTransfer: false)
    }

    private func rule(_ id: String, _ status: RuleStatus, children: [AuditRule] = []) -> AuditRule {
        AuditRule(id: id, label: "rule \(id)", ruleType: "Subset", percentComplete: nil, status: status,
                  needCourses: nil, needCredits: nil, appliedCount: nil, appliedCredits: nil,
                  applied: [], advice: [], adviceText: nil, children: children)
    }

    private func audit(_ rules: [AuditRule], whatIf: Bool = false) -> DegreeAudit {
        let block = AuditBlock(id: "B", type: "MAJOR", value: "B", title: "Major", percentComplete: nil, rules: rules)
        return DegreeAudit(goals: DegreeGoals(), isWhatIf: whatIf, percentComplete: nil, degreeLabel: nil,
                           catalogYearLabel: nil, blocks: [block], courses: [],
                           fetchedAt: Date(timeIntervalSince1970: 0))
    }

    @Test("open requirements are Penn's rules not met: open and in progress, never notes")
    func openCounts() {
        let a = audit([rule("1", .met), rule("2", .open, children: [rule("2a", .inProgress), rule("2b", .met)]),
                       rule("3", .info), rule("4", .open)])
        #expect(DegreeConversation.openRequirements(in: a) == 3)
        #expect(DegreeConversation.openRequirements(in: audit([])) == 0)
    }

    @Test("the card pairs the declared degree with the what-if that replaced it")
    func comparison() {
        let cs = DegreeLabeledAudit(degreeID: "cs", label: "computer science",
                                    audit: audit([rule("1", .open), rule("2", .open), rule("3", .met)]))
        let wh = DegreeLabeledAudit(degreeID: "wh", label: "wharton", audit: audit([rule("1", .met)]))
        let swapped = DegreeLabeledAudit(
            degreeID: "wh", label: "finance" + DegreeAdvisor.whatIfLabelSuffix,
            audit: audit([rule("1", .open), rule("2", .inProgress), rule("3", .open), rule("4", .met)], whatIf: true))
        let card = DegreeConversation.comparison(declared: [cs, wh], used: [cs, swapped])
        #expect(card == DegreeConversation.WhatIfComparison(
            yoursLabel: "wharton", yoursOpen: 0, whatIfLabel: "finance", whatIfOpen: 3))
        // A what-if for a degree the student has no entry for compares with the first declared one.
        let extra = DegreeLabeledAudit(degreeID: "new", label: "math", audit: audit([rule("1", .open)], whatIf: true))
        let other = DegreeConversation.comparison(declared: [cs, wh], used: [cs, wh, extra])
        #expect(other?.yoursLabel == "computer science")
        #expect(other?.yoursOpen == 2)
        #expect(other?.whatIfOpen == 1)
        // No what-if among the audits used: no card.
        #expect(DegreeConversation.comparison(declared: [cs], used: [cs]) == nil)
        #expect(DegreeConversation.comparison(declared: [], used: [swapped]) == nil)
    }
}

@Suite("Degree conversation store")
struct DegreeConversationStoreTests {
    private func scratch() -> DegreeConversationStore {
        DegreeConversationStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("degree-conversation-test-\(UUID().uuidString)", isDirectory: true))
    }

    private let lines = [
        DegreeConversationRecord.Line(role: "user", text: "what if i switch to finance?"),
        DegreeConversationRecord.Line(role: "assistant", text: "i read penn's audit.", lines: ["added CIS 4710"]),
        DegreeConversationRecord.Line(role: "smooth", text: "goal set: fall 2028."),
    ]

    @Test("a round trip keeps role, text and the card's rows")
    func roundTrip() throws {
        let store = scratch()
        defer { store.clear() }
        try store.save(termKey: "2026-fall", messages: lines)
        #expect(store.load(termKey: "2026-fall") == lines)
    }

    @Test("a new term starts empty")
    func newTerm() throws {
        let store = scratch()
        defer { store.clear() }
        try store.save(termKey: "2026-fall", messages: lines)
        #expect(store.load(termKey: "2027-spring").isEmpty)
    }

    @Test("a missing or corrupt file reads empty, and the corrupt one is removed")
    func corrupt() throws {
        let store = scratch()
        defer { store.clear() }
        #expect(store.load(termKey: "2026-fall").isEmpty)
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: store.fileURL)
        #expect(store.load(termKey: "2026-fall").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test("a long chat keeps its newest lines, and clear deletes the file")
    func capsAndClear() throws {
        let store = scratch()
        let many = (0..<(DegreeConversationStore.maxLines + 20)).map {
            DegreeConversationRecord.Line(role: "user", text: "q\($0)")
        }
        try store.save(termKey: "k", messages: many)
        let back = store.load(termKey: "k")
        #expect(back.count == DegreeConversationStore.maxLines)
        #expect(back.last?.text == "q\(DegreeConversationStore.maxLines + 19)")
        store.clear()
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(store.fileURL.lastPathComponent == "degree-conversation.json")
    }
}
