import Foundation

// The degree page as a conversation (2026-11-28, `docs/selaron-entry/
// CONVERSATION_PAGE_SPEC.md`). Everything the page decides before a model is
// asked lives here, pure: what smooth says when the page opens (the briefing,
// written on the phone from what the screen already knows, so opening costs no
// request), which chips sit under the latest message, what tapping a step on
// the stair asks, when registration is near, the four goal chips, and the two
// numbers under the what-if card's staircases. The views only draw what these
// functions return, so a test can pin every rule without a screen.
//
// Nothing here says a course counts toward anything or that a plan is
// acceptable: the briefing reports a position and a gap, the same way the foot
// of the stairs does.

public enum DegreeConversation {
    // MARK: Starters

    // MARK: Registration

    /// The term whose advance registration is near, as a term code, or nil.
    ///
    /// Penn's advance registration runs from late October to mid November for
    /// the coming spring and from late March to mid April for the coming fall.
    /// These windows are an approximation of those dates, not Penn's calendar:
    /// Oct 20 to Nov 20 and Mar 20 to Apr 20, both ends inclusive. A wrong
    /// guess costs one line on the foot and one chip, so a published calendar
    /// feed would be more machinery than the nudge deserves. There is never a
    /// notification.
    public static func registrationTerm(now: Date, calendar: Calendar) -> String? {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        let monthDay = month * 100 + day
        if monthDay >= 1020 && monthDay <= 1120 {
            return DegreePlanMath.termCode(of: Term(year: year + 1, season: .spring))
        }
        if monthDay >= 320 && monthDay <= 420 {
            return DegreePlanMath.termCode(of: Term(year: year, season: .fall))
        }
        return nil
    }

    /// The dashboard foot's line while registration is near: "plan spring 2027 ↑".
    public static func footNudge(_ termCode: String) -> String {
        "plan \(DegreePlanMath.termLabel(termCode)) ↑"
    }

    // MARK: Briefing

    /// What smooth says first. `lastTime` is set only when an earlier question
    /// of this term was kept on the phone.
    public struct Briefing: Sendable, Equatable {
        public struct LastTime: Sendable, Equatable {
            /// `last time: “what if i switch to finance?”`
            public let line: String
            /// The question the "pick it up" chip sends again.
            public let question: String
        }
        public let lastTime: LastTime?
        public let lead: String
        /// At most two, in the spec's order.
        public let extras: [String]
        /// The chip beside the last-time line.
        public static let pickItUp = "pick it up"
        public static let maxExtras = 2
    }

    /// The open questions' sentence: "2 questions for your advisor are open."
    static func advisorLine(_ open: Int) -> String {
        open == 1 ? "1 question for your advisor is open." : "\(open) questions for your advisor are open."
    }

    /// The last semester the road shows with classes in it (registered or
    /// planned), the anchor of "nothing's planned after …".
    static func lastTermWithClasses(_ road: DegreeRoad) -> String? {
        var found: String?
        for stop in road.stops {
            if case .term(let code, let state, let classes, _, _, _) = stop.kind,
               state != .empty, classes > 0 {
                found = code
            }
        }
        return found
    }

    /// The term the road finishes in, when it has a finish.
    static func planEnd(_ road: DegreeRoad) -> String? {
        if case .finish(let code, _, _) = road.headline { return code }
        return nil
    }

    /// Whether the plan's last term falls after the goal. False without both.
    public static func planEndsAfterGoal(road: DegreeRoad, position: StairPosition?) -> Bool {
        guard let position, let end = planEnd(road) else { return false }
        return end > position.goalTermCode
    }

    public static func briefing(
        position: StairPosition?, road: DegreeRoad, openAdvisorQuestions: Int,
        lastQuestion: String?, registrationTerm: String?
    ) -> Briefing {
        let lead: String
        if let position {
            lead = "you're on step \(position.current) of \(position.total), goal "
                + DegreePlanMath.termLabel(position.goalTermCode) + "."
        } else {
            lead = "let's look at your degree."
        }

        var extras: [String] = []
        if planEndsAfterGoal(road: road, position: position), let end = planEnd(road) {
            extras.append("your plan ends \(DegreePlanMath.termLabel(end)), after your goal.")
        }
        if let registrationTerm {
            extras.append("registration for \(DegreePlanMath.termLabel(registrationTerm)) is coming up.")
        }
        switch road.nextStep {
        case .room(let code, let more)?:
            extras.append("\(DegreePlanMath.termLabel(code)) has room for \(more) more.")
        case .planTheRest?:
            if let last = lastTermWithClasses(road) {
                extras.append("nothing's planned after \(DegreePlanMath.termLabel(last)).")
            }
        default:
            break
        }
        if openAdvisorQuestions > 0 {
            extras.append(advisorLine(openAdvisorQuestions))
        }

        var lastTime: Briefing.LastTime?
        if let question = lastQuestion?.trimmingCharacters(in: .whitespacesAndNewlines), !question.isEmpty {
            lastTime = Briefing.LastTime(line: "last time: “\(question)”", question: question)
        }
        return Briefing(
            lastTime: lastTime, lead: lead, extras: Array(extras.prefix(Briefing.maxExtras)))
    }

    // MARK: Replies

    /// A chip under the latest smooth message.
    public struct Reply: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable, Equatable {
            /// A full question: tapping sends `message`.
            case send
            /// A beginning the student finishes: tapping puts `message` in the
            /// composer and focuses it. The label ends in "…".
            case prefill
            /// Opens the advisor questions sheet (yes / no, copy for the advisor).
            case advisorQuestions
            /// Local: clears the what-if the chat was reading, no request.
            case clearWhatIf
        }
        public let label: String
        public let kind: Kind
        /// What is sent or prefilled; the label itself unless it differs.
        public let message: String
        public var id: String { label }

        public init(label: String, kind: Kind, message: String? = nil) {
            self.label = label
            self.kind = kind
            self.message = message ?? label
        }
    }

    public static let maxReplies = 5

    /// The state's own chips first (plan the registration term or the room, plan
    /// the rest, fit the plan to the goal, the advisor's questions), then the
    /// four that are always there. Capped at five, in that order.
    public static func replies(
        position: StairPosition?, road: DegreeRoad, openAdvisorQuestions: Int,
        registrationTerm: String?, planTheRestPrompt: String = "plan the rest of my degree"
    ) -> [Reply] {
        var out: [Reply] = []
        if let registrationTerm {
            out.append(Reply(label: "plan \(DegreePlanMath.termLabel(registrationTerm))", kind: .send))
        } else if case .room(let code, _)? = road.nextStep {
            out.append(Reply(label: "plan \(DegreePlanMath.termLabel(code))", kind: .send))
        }
        if case .planTheRest? = road.nextStep {
            out.append(Reply(label: "plan the rest", kind: .send, message: planTheRestPrompt))
        }
        if planEndsAfterGoal(road: road, position: position) {
            out.append(Reply(label: "fit my plan to my goal", kind: .send))
        }
        if openAdvisorQuestions > 0 {
            out.append(Reply(label: "my advisor questions", kind: .advisorQuestions))
        }
        out.append(Reply(label: "what if i switch to…", kind: .prefill, message: "what if i switch to "))
        out.append(Reply(label: "i'm thinking about…", kind: .prefill, message: "i'm thinking about switching to "))
        out.append(Reply(label: "can i finish early?", kind: .send))
        out.append(Reply(label: "add a minor…", kind: .prefill, message: "add a minor in "))
        return Array(out.prefix(maxReplies))
    }

    /// The chips under a what-if card: the first sends, the second prefills,
    /// the last is local and clears the what-if.
    public static let whatIfCarryOver = "what carries over?"
    public static let whatIfKeepExploring = "keep exploring…"
    public static let whatIfBack = "back to my degree"

    public static func whatIfReplies() -> [Reply] {
        [Reply(label: whatIfCarryOver, kind: .send),
         Reply(label: whatIfKeepExploring, kind: .prefill, message: "what if i switch to "),
         Reply(label: whatIfBack, kind: .clearWhatIf)]
    }

    // MARK: The stair header's taps

    /// The term code of a step: steps are the fall and spring semesters ending at
    /// the goal, so step `total` is the goal and each one before it is the
    /// semester before. Nil for a step outside 1...total.
    public static func termCode(ofStep step: Int, in position: StairPosition) -> String? {
        guard step >= 1, step <= position.total else { return nil }
        var code = position.goalTermCode
        for _ in 0..<(position.total - step) {
            guard let before = previousTermCode(before: code) else { return nil }
            code = before
        }
        return code
    }

    /// The fall or spring before `code`, skipping summer.
    public static func previousTermCode(before code: String) -> String? {
        guard let term = Term(code: code) else { return nil }
        switch term.season {
        case .fall: return DegreePlanMath.termCode(of: Term(year: term.year, season: .spring))
        case .spring, .summer: return DegreePlanMath.termCode(of: Term(year: term.year - 1, season: .fall))
        }
    }

    /// What tapping a step asks: how a finished semester counted, or what is in
    /// the current or a coming one. Nil when the step has no term.
    public static func stepQuestion(step: Int, position: StairPosition) -> String? {
        guard let code = termCode(ofStep: step, in: position) else { return nil }
        let label = DegreePlanMath.termLabel(code)
        if step < position.current { return "how did \(label) count?" }
        return "what's in \(label)?"
    }

    // MARK: The goal

    /// Four fall or spring terms: one before the current goal, the goal, and two
    /// after. Nil-safe: a goal that is not a term code gives no chips.
    public static func goalChips(goalTermCode: String) -> [String] {
        guard Term(code: goalTermCode) != nil else { return [] }
        var codes: [String] = []
        if let before = previousTermCode(before: goalTermCode) { codes.append(before) }
        var code = goalTermCode
        codes.append(code)
        for _ in 0..<2 {
            guard let next = DegreePlanMath.nextTermCode(after: code) else { break }
            code = next
            codes.append(code)
        }
        return codes
    }

    public static let goalQuestion = "when do you want to finish?"

    public static func goalSetLine(_ code: String) -> String {
        "goal set: \(DegreePlanMath.termLabel(code))."
    }

    // MARK: What-if card

    /// Rules Penn's own audit shows as not met: open plus in progress, `.info`
    /// notes left out (`DegreeAudit.ruleCounts`, the count the old bars used).
    public static func openRequirements(in audit: DegreeAudit) -> Int {
        let counts = audit.ruleCounts
        return counts.inProgress + counts.open
    }

    /// The two staircases' captions and counts.
    public struct WhatIfComparison: Sendable, Equatable {
        public let yoursLabel: String
        public let yoursOpen: Int
        public let whatIfLabel: String
        public let whatIfOpen: Int
    }

    /// Builds the card from the audits the round trip answered against: the one
    /// that is a what-if on the right, and on the left the declared audit it
    /// stands in for (same degree id), else the first declared one. Nil when no
    /// what-if is among them or the student declared nothing readable.
    public static func comparison(
        declared: [DegreeLabeledAudit], used: [DegreeLabeledAudit]
    ) -> WhatIfComparison? {
        guard let whatIf = used.first(where: {
            $0.audit.isWhatIf || $0.label.hasSuffix(DegreeAdvisor.whatIfLabelSuffix)
        }) else { return nil }
        guard let yours = declared.first(where: { $0.degreeID == whatIf.degreeID }) ?? declared.first else {
            return nil
        }
        var name = whatIf.label
        if name.hasSuffix(DegreeAdvisor.whatIfLabelSuffix) {
            name = String(name.dropLast(DegreeAdvisor.whatIfLabelSuffix.count))
        }
        let own = yours.label.isEmpty ? "your degree" : yours.label
        return WhatIfComparison(
            yoursLabel: own, yoursOpen: openRequirements(in: yours.audit),
            whatIfLabel: name.isEmpty ? "what if" : name, whatIfOpen: openRequirements(in: whatIf.audit))
    }
}

/// The student's own word for when they finish (`degreeGoalTermV1`). It wins
/// over what the planner read from a sentence, which wins over the eighth
/// semester (`StairPosition.make`). Only a fall or spring term code is kept.
public enum DegreeGoalStore {
    public static let key = "degreeGoalTermV1"

    public static func isValid(_ code: String) -> Bool {
        guard let term = Term(code: code) else { return false }
        return term.season != .summer
    }

    public static func load(_ defaults: UserDefaults) -> String? {
        guard let code = defaults.string(forKey: key), isValid(code) else { return nil }
        return code
    }

    @discardableResult
    public static func save(_ code: String, to defaults: UserDefaults) -> Bool {
        guard isValid(code) else { return false }
        defaults.set(code, forKey: key)
        return true
    }

    public static func clear(_ defaults: UserDefaults) {
        defaults.removeObject(forKey: key)
    }
}
