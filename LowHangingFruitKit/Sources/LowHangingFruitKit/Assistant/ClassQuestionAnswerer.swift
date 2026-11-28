import Foundation

/// The assistant's reply, ready for the UI or for the on-device model to polish.
public struct AssistantAnswer: Sendable, Hashable {
    public let text: String
    public let sources: [SourceReference]
    public let question: ParsedQuestion
    /// Passages the answer was drawn from, when retrieval was involved. These
    /// are what the on-device model is allowed to rephrase from.
    public let grounding: [SearchHit]
    /// True when the deterministic text is exact (dates, counts, lists) and
    /// should not be rephrased by a model.
    public let isExact: Bool

    public init(text: String, sources: [SourceReference], question: ParsedQuestion, grounding: [SearchHit] = [], isExact: Bool) {
        self.text = text
        self.sources = sources
        self.question = question
        self.grounding = grounding
        self.isExact = isExact
    }
}

/// Answers class questions from the student's own data with no model at all:
/// structured questions (what's due, when is X, did I submit) are computed
/// from assignments; policy and content questions are answered by retrieval
/// over the course knowledge base. Works on every device the app supports.
public struct ClassQuestionAnswerer: Sendable {
    public let context: AskKnowledgeContext
    public static let maxListItems = 8

    /// The whole answer when there is nothing to answer from. Sync is
    /// automatic (there is no "sync" button to point a student at), and the
    /// owner wants the shortest true thing, so this names the state and
    /// nothing else.
    private static let nothingSynced = "Nothing synced yet."

    public init(context: AskKnowledgeContext) {
        self.context = context
    }

    public func answer(_ question: String) -> AssistantAnswer {
        let parsed = QuestionParser.parse(question, courses: context.courses)
        switch parsed.intent {
        case .help:
            return help(parsed)
        case .courseList:
            return courseList(parsed)
        case let .upcomingWork(window, kind):
            return upcomingWork(parsed, window: window, kind: kind, countOnly: false)
        case let .howMany(window, kind):
            return upcomingWork(parsed, window: window, kind: kind, countOnly: true)
        case let .nextItem(kind):
            return nextItem(parsed, kind: kind)
        case let .itemDetail(query):
            return itemDetail(parsed, query: query)
        case let .submissionStatus(query):
            return submissionStatus(parsed, query: query)
        case .overdue:
            return overdue(parsed)
        case .recentAnnouncements:
            return recentAnnouncements(parsed)
        case let .lookup(query):
            return lookup(parsed, query: query)
        }
    }

    /// Starter chips for the Ask screen.
    public static func suggestedQuestions(for context: AskKnowledgeContext) -> [String] {
        var questions = ["What's due this week?", "When is my next exam?", "Anything overdue?"]
        if let course = context.courses.first {
            questions.append("What's the late policy in \(course.code)?")
        }
        if !announcementDocuments(in: context.knowledge).isEmpty {
            questions.append("Latest announcements")
        }
        return questions
    }

    /// What "latest announcements" draws on: every Canvas announcement, plus
    /// the Ed Discussion posts that are announcements or pinned posts. A
    /// plain staff post on Ed is course material, not news, so it is not
    /// listed. A class whose only synced material is Ed has announcements
    /// all the same; counting Canvas alone hid the chip and answered "no
    /// announcements" for it, which was false.
    private static func announcementDocuments(in knowledge: CourseKnowledgeBase) -> [CourseDocument] {
        knowledge.documents.filter { doc in
            switch doc.kind {
            case .announcement: return true
            case .ed: return EdDocumentHeader.parse(doc.text).isAnnouncementOrPinned
            default: return false
            }
        }
    }

    // MARK: - Structured answers

    private func help(_ parsed: ParsedQuestion) -> AssistantAnswer {
        let lines = [
            "1. What's due this week?",
            "2. When is my next midterm?",
            "3. Did I submit the lab?",
            "4. What's the late policy in \(context.courses.first?.code ?? "a course")?",
            "5. Latest announcements",
        ]
        return AssistantAnswer(text: lines.joined(separator: "\n"), sources: [], question: parsed, isExact: true)
    }

    private func courseList(_ parsed: ParsedQuestion) -> AssistantAnswer {
        let courses = context.courses
        guard !courses.isEmpty else {
            return AssistantAnswer(text: "No classes yet.", sources: [], question: parsed, isExact: true)
        }
        var lines = ["You're in \(courses.count) course\(courses.count == 1 ? "" : "s"):"]
        for (index, course) in courses.enumerated() {
            let name = course.name == course.code ? "" : " · \(course.name)"
            lines.append("\(index + 1). \(course.code)\(name)")
        }
        let refs = courses.compactMap { course -> SourceReference? in
            guard let url = course.url else { return nil }
            return SourceReference(title: course.name, course: course.code, kind: "course", url: url)
        }
        return AssistantAnswer(text: lines.joined(separator: "\n"), sources: refs, question: parsed, isExact: true)
    }

    private func upcomingWork(_ parsed: ParsedQuestion, window: DateWindow, kind: WorkKindFilter, countOnly: Bool) -> AssistantAnswer {
        let interval = window.interval(now: context.now, calendar: context.calendar)
        let matches = openItems(course: parsed.course)
            .filter { kind.matches($0) }
            .filter { item in
                guard let due = item.dueAt else { return false }
                return interval.contains(due)
            }
            .sorted(by: byDue)

        let scope = parsed.course.map { " for \($0.code)" } ?? ""
        let what = kind == .any ? "thing" : kind.label
        if matches.isEmpty {
            let overdueCount = overdueItems(course: parsed.course).count
            let nothing = kind == .any ? "due" : what + "-related due"
            var text = "Nothing \(nothing) \(window.label)\(scope)."
            if overdueCount > 0 {
                text += " You do have \(overdueCount) overdue item\(overdueCount == 1 ? "" : "s"). Ask \"anything overdue?\" to see \(overdueCount == 1 ? "it" : "them")."
            }
            return AssistantAnswer(text: text, sources: [], question: parsed, isExact: true)
        }

        var lines = ["\(matches.count) \(what)\(matches.count == 1 ? "" : "s") due \(window.label)\(scope):"]
        if !countOnly || matches.count <= Self.maxListItems {
            lines.append(contentsOf: numbered(matches))
        }
        let next = matches[0]
        if let due = next.dueAt {
            lines.append("Next up: \(next.title) (\(next.course)), \(relative(due)).")
        }
        return AssistantAnswer(text: lines.joined(separator: "\n"), sources: sources(for: Array(matches.prefix(3))), question: parsed, isExact: true)
    }

    /// A date for an answer. An all-day entry (a syllabus exam, stored at
    /// 23:59:59, `AllDayDueMoment`) is the day with "(all day)": "at 11:59 PM"
    /// told a student their final was a late-night deadline.
    private func whenText(_ date: Date, long: Bool) -> String {
        if AllDayDueMoment.isEndOfDay(date, calendar: context.calendar) {
            return DateText.dayOnly(date, calendar: context.calendar) + " (all day)"
        }
        return long ? DateText.long(date, calendar: context.calendar) : DateText.short(date, calendar: context.calendar)
    }

    private func nextItem(_ parsed: ParsedQuestion, kind: WorkKindFilter) -> AssistantAnswer {
        // Course-less calendar entries (university holidays, "no class"
        // days) are never a student's coursework, and the ICS feed
        // sometimes ships the same entry twice — an all-day copy and a
        // timed one. Both surfaced together in a real "next exam" answer
        // (see `ExamDetector`'s header); filter and dedupe before picking
        // "next".
        let upcoming = dedupeSameDayTitle(
            openItems(course: parsed.course, includeCompleted: true)
                .filter { kind.matches($0) }
                .filter(\.hasKnownCourse)
                .filter { ($0.dueAt ?? .distantPast) >= context.now }
        ).sorted(by: byDue)

        if let next = upcoming.first, let due = next.dueAt {
            var text = "Your next \(kind.label) is \(next.title) for \(next.course): \(whenText(due, long: true)) (\(relative(due)))."
            if upcoming.count > 1, let after = upcoming[1].dueAt {
                text += "\nAfter that: \(upcoming[1].title) (\(upcoming[1].course)), \(whenText(after, long: false))."
            }
            return AssistantAnswer(text: text, sources: sources(for: Array(upcoming.prefix(2))), question: parsed, isExact: true)
        }

        // Canvas may know about an exam the calendar feed doesn't carry yet.
        let docs = assignmentDocuments(course: parsed.course)
            .filter { doc in
                let asItem = WorkItem(id: doc.id, course: doc.course, title: doc.title, kind: .assignment, dueAt: doc.dueAt, url: doc.url, isCompleted: false)
                return kind.matches(asItem) && (doc.dueAt ?? .distantPast) >= context.now
            }
            .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
        if let doc = docs.first, let due = doc.dueAt {
            let text = "Your next \(kind.label) is \(doc.title) for \(doc.course): \(DateText.long(due, calendar: context.calendar)) (\(relative(due)))."
            return AssistantAnswer(text: text, sources: [SourceReference(document: doc)], question: parsed, isExact: true)
        }

        // Fall back to the syllabus, which often lists exam dates as prose.
        let query = "\(kind.label) date schedule \(parsed.original)"
        let hits = search(query, parsed: parsed, kinds: [.syllabus, .page, .announcement, .ed, .module, .website, .file])
        if let best = hits.first {
            let scope = parsed.course.map { " for \($0.code)" } ?? ""
            let text = "No dated \(kind.label)\(scope) yet. From the \(best.document.course) \(best.document.kind.label):\n\(excerpt(best.passage.text, query: query))"
            return AssistantAnswer(text: text, sources: sources(for: hits), question: parsed, grounding: hits, isExact: false)
        }
        let scope = parsed.course.map { " for \($0.code)" } ?? ""
        return AssistantAnswer(text: "No upcoming \(kind.pluralLabel)\(scope).", sources: [], question: parsed, isExact: true)
    }

    private func itemDetail(_ parsed: ParsedQuestion, query: String) -> AssistantAnswer {
        let candidates = openItems(course: parsed.course, includeCompleted: true, includeCancelled: true)
        if let item = bestItem(matching: query, in: candidates) {
            var text: String
            if let due = item.dueAt {
                text = "\(item.title) (\(item.course)) is due \(DateText.long(due, calendar: context.calendar)), \(relative(due))."
            } else {
                text = "\(item.title) (\(item.course)) has no due date on Canvas."
            }
            if item.isCancelled { text += " It has been cancelled." }
            if item.isCompleted { text += " You've marked it done." }
            var refs = sources(for: [item])
            // Add the assignment description from Canvas when we have it.
            if let doc = assignmentDocument(for: item), let detail = description(of: doc) {
                text += "\n\(detail)"
                refs = [SourceReference(document: doc)]
            }
            return AssistantAnswer(text: text, sources: refs, question: parsed, isExact: true)
        }

        // Not on the calendar feed: try assignment documents, then retrieval.
        if let doc = bestDocument(matching: query, in: assignmentDocuments(course: parsed.course)) {
            var text: String
            if let due = doc.dueAt {
                text = "\(doc.title) (\(doc.course)) is due \(DateText.long(due, calendar: context.calendar)), \(relative(due))."
            } else {
                text = "\(doc.title) (\(doc.course)) has no due date on Canvas."
            }
            if let submitted = doc.submitted { text += submitted ? " Canvas shows it as submitted." : " Canvas shows it as not submitted." }
            if let detail = description(of: doc) { text += "\n\(detail)" }
            return AssistantAnswer(text: text, sources: [SourceReference(document: doc)], question: parsed, isExact: true)
        }
        return lookup(parsed, query: parsed.original)
    }

    private func submissionStatus(_ parsed: ParsedQuestion, query: String) -> AssistantAnswer {
        let docs = assignmentDocuments(course: parsed.course).filter { $0.submitted != nil }
        if query.isEmpty {
            let pending = docs
                .filter { $0.submitted == false && ($0.dueAt ?? .distantFuture) >= context.now.addingTimeInterval(-7 * 86_400) }
                .sorted { ($0.dueAt ?? .distantFuture) < ($1.dueAt ?? .distantFuture) }
            if docs.isEmpty {
                return AssistantAnswer(text: Self.nothingSynced, sources: [], question: parsed, isExact: true)
            }
            if pending.isEmpty {
                return AssistantAnswer(text: "Everything due recently shows as submitted on Canvas.", sources: [], question: parsed, isExact: true)
            }
            var lines = ["\(pending.count) assignment\(pending.count == 1 ? "" : "s") not yet submitted:"]
            for (index, doc) in pending.prefix(Self.maxListItems).enumerated() {
                let due = doc.dueAt.map { " · " + DateText.short($0, calendar: context.calendar) } ?? ""
                lines.append("\(index + 1). \(doc.course) · \(doc.title)\(due)")
            }
            return AssistantAnswer(text: lines.joined(separator: "\n"), sources: pending.prefix(3).map(SourceReference.init(document:)), question: parsed, isExact: true)
        }

        if let doc = bestDocument(matching: query, in: docs) {
            let state = doc.submitted == true ? "Yes. Canvas shows \(doc.title) (\(doc.course)) as submitted." : "Not yet. Canvas shows \(doc.title) (\(doc.course)) as not submitted."
            var text = state
            if doc.submitted == false, let due = doc.dueAt { text += " It's due \(DateText.long(due, calendar: context.calendar)), \(relative(due))." }
            return AssistantAnswer(text: text, sources: [SourceReference(document: doc)], question: parsed, isExact: true)
        }
        if let item = bestItem(matching: query, in: openItems(course: parsed.course, includeCompleted: true)) {
            let text = item.isCompleted
                ? "You marked \(item.title) (\(item.course)) done in LHF. Canvas hasn't reported a submission for it yet."
                : "\(item.title) (\(item.course)) isn't marked done, and I don't have Canvas submission data for it yet."
            return AssistantAnswer(text: text, sources: sources(for: [item]), question: parsed, isExact: true)
        }
        return AssistantAnswer(text: "Couldn't match \"\(query)\".", sources: [], question: parsed, isExact: true)
    }

    private func overdue(_ parsed: ParsedQuestion) -> AssistantAnswer {
        let items = overdueItems(course: parsed.course)
        let scope = parsed.course.map { " for \($0.code)" } ?? ""
        guard !items.isEmpty else {
            return AssistantAnswer(text: "Nothing overdue\(scope). Nice.", sources: [], question: parsed, isExact: true)
        }
        var lines = ["\(items.count) overdue item\(items.count == 1 ? "" : "s")\(scope):"]
        lines.append(contentsOf: numbered(items))
        lines.append("Oldest first. Knock out #1 and ask again.")
        return AssistantAnswer(text: lines.joined(separator: "\n"), sources: sources(for: Array(items.prefix(3))), question: parsed, isExact: true)
    }

    private func recentAnnouncements(_ parsed: ParsedQuestion) -> AssistantAnswer {
        // Canvas announcements and Ed announcements/pinned posts in one list,
        // newest first by their own date. Equal dates fall back to the id so
        // the order never depends on the sort's choice between ties. "Their
        // own date" is the one shown beside each line, the day an Ed post was
        // posted (`shownPostedAt`), not Ed's last-activity time: sorting on
        // one and printing the other would list dates out of order.
        let announcements = Self.announcementDocuments(in: context.knowledge)
            .filter { doc in parsed.course.map { CourseMatcher.sameCourse(doc.course, as: $0) } ?? true }
            .sorted { lhs, rhs in
                let l = lhs.shownPostedAt ?? lhs.fetchedAt
                let r = rhs.shownPostedAt ?? rhs.fetchedAt
                return l != r ? l > r : lhs.id < rhs.id
            }
        let scope = parsed.course.map { " for \($0.code)" } ?? ""
        guard !announcements.isEmpty else {
            let text = context.knowledge.isEmpty ? Self.nothingSynced : "No announcements\(scope) yet."
            return AssistantAnswer(text: text, sources: [], question: parsed, isExact: true)
        }
        var lines = ["Latest announcements\(scope):"]
        let top = Array(announcements.prefix(3))
        for (index, doc) in top.enumerated() {
            let when = doc.shownPostedAt.map { " (" + DateText.dayOnly($0, calendar: context.calendar) + ")" } ?? ""
            let body = firstSentence(of: bodyText(of: doc), limit: 160)
            lines.append("\(index + 1). \(doc.course) · \(doc.title)\(when): \(body)")
        }
        let grounding = top.enumerated().map { index, doc in
            SearchHit(passage: Passage(documentID: doc.id, ordinal: 0, text: String(bodyText(of: doc).prefix(900))), document: doc, score: Double(3 - index))
        }
        return AssistantAnswer(text: lines.joined(separator: "\n"), sources: top.map(SourceReference.init(document:)), question: parsed, grounding: grounding, isExact: false)
    }

    private func lookup(_ parsed: ParsedQuestion, query: String) -> AssistantAnswer {
        if context.knowledge.isEmpty {
            return AssistantAnswer(text: Self.nothingSynced, sources: [], question: parsed, isExact: true)
        }
        let hits = search(query, parsed: parsed, kinds: nil)
        guard let best = hits.first else {
            return AssistantAnswer(text: "Couldn't find that.", sources: [], question: parsed, isExact: true)
        }
        var lines = ["From the \(best.document.course) \(best.document.kind.label) \"\(componentLabel(best))\(best.document.title)\":", excerpt(best.passage.text, query: query)]
        if hits.count > 1, hits[1].document.id != best.document.id {
            let second = hits[1]
            lines.append("Also, the \(second.document.course) \(second.document.kind.label) \"\(componentLabel(second))\(second.document.title)\" says: \(excerpt(second.passage.text, query: query, maxSentences: 1))")
        }
        return AssistantAnswer(text: lines.joined(separator: "\n"), sources: sources(for: hits), question: parsed, grounding: hits, isExact: false)
    }

    // MARK: - Data helpers

    /// A cancelled item is not outstanding work, so every list, "next" and
    /// "overdue" answer drops it unless the caller asks by name
    /// (`includeCancelled`, used by the direct item lookup, which then says
    /// it was cancelled). The on-device pool used to carry no cancellation at
    /// all, so ask listed a cancelled quiz as due while the card was gone.
    private func openItems(course: CourseSummary?, includeCompleted: Bool = false, includeCancelled: Bool = false) -> [WorkItem] {
        context.items.filter { item in
            (includeCancelled || !item.isCancelled)
                && (includeCompleted || !item.isCompleted)
                && (course.map { CourseMatcher.sameCourse(item.course, as: $0) } ?? true)
        }
    }

    private func overdueItems(course: CourseSummary?) -> [WorkItem] {
        openItems(course: course)
            .filter { ($0.dueAt ?? .distantFuture) < context.now }
            .sorted(by: byDue)
    }

    private func assignmentDocuments(course: CourseSummary?) -> [CourseDocument] {
        context.knowledge.documents(ofKind: .assignment)
            .filter { doc in course.map { CourseMatcher.sameCourse(doc.course, as: $0) } ?? true }
    }

    private func assignmentDocument(for item: WorkItem) -> CourseDocument? {
        let itemID = item.url?.lastPathComponent
        return context.knowledge.documents(ofKind: .assignment).first { doc in
            (itemID != nil && doc.sourceID == itemID && CourseMatcher.sameCourse(item.course, as: CourseSummary(courseID: doc.courseID, code: doc.course, name: doc.course, url: nil)))
                || (doc.title.caseInsensitiveCompare(item.title) == .orderedSame && CourseMatcher.normalize(doc.course) == CourseMatcher.normalize(item.course))
        }
    }

    private func search(_ query: String, parsed: ParsedQuestion, kinds: Set<CourseDocument.Kind>?) -> [SearchHit] {
        // A course's display code can span more than one Canvas site (PHYS
        // 0151's lecture and lab), so scoping by a single `courseID` — the
        // old behavior — silently searched only whichever one site a
        // dictionary-style lookup happened to keep. `courseIDs(forCode:)`
        // returns every site sharing the code. An empty result means "the
        // question names a course `context.knowledge` hasn't synced yet,"
        // not "matches nothing" — same as the old `courseID == nil` branch
        // below, which is why an empty set is passed through as `nil`
        // (unscoped) rather than as a scope that excludes everything.
        //
        // A question that names no course may be a follow-up ("and for the
        // final?"): `FollowUpRetrieval` then lends this search the course the
        // nearest earlier question that named one (looking back a few
        // questions), and, for a short fragment, the previous question's
        // words. This is the only place the earlier questions are used. The
        // structured answers above still read `parsed.course` alone, so
        // "what's due this week?" asked right after a CIS 2400 question
        // still lists every course. And only the *scope* is borrowed, never
        // the post-filter below: that filter exists for a course the student
        // named but has no synced materials for, and a guessed course with no
        // materials should fall back to searching everything instead.
        let followUp = FollowUpRetrieval.resolve(
            question: query,
            previousQuestion: context.previousQuestion,
            olderQuestions: context.olderQuestions,
            courses: context.courses
        )
        let namesOwnCourse = parsed.course != nil
        let courseIDs = (parsed.course ?? followUp.course).map { context.knowledge.courseIDs(forCode: $0.code) }
        let scopedIDs = (courseIDs?.isEmpty ?? true) ? nil : courseIDs
        let searchText = namesOwnCourse ? query : followUp.query
        let preferredComponent = DocumentComponent.mentioned(in: query)
        func topHits(limit: Int) -> [SearchHit] {
            var hits = context.search.search(searchText, courseIDs: scopedIDs, kinds: kinds, preferredComponent: preferredComponent, limit: limit)
            if scopedIDs == nil, let course = parsed.course {
                hits = hits.filter { CourseMatcher.sameCourse($0.document.course, as: course) }
            }
            return hits
        }
        var hits = topHits(limit: Self.hitLimit)
        // An Ed post that is only a picture (or only a header) matches on its
        // title and category words and then has nothing to show, but as the
        // best hit it would be the whole answer. When one turns up, search
        // deeper and let the next hits take the places; a search with nothing
        // to skip runs exactly as it always did. The documents are untouched:
        // this only decides what this one answer is drawn from.
        if hits.contains(where: \.isTextlessEdPost) {
            hits = Array(topHits(limit: Self.hitLimit * 3).filter { !$0.isTextlessEdPost }.prefix(Self.hitLimit))
        }
        // Passages go on to the answer text and to the on-device model as
        // grounding; an Ed passage's `[ed · reason] category` line is
        // bookkeeping for the index and the server's model, not something to
        // show a student or to have a model echo back.
        return hits.map(\.withoutEdHeader)
    }

    /// How many passages a lookup keeps; the answer uses the first two and
    /// the source chips the rest.
    private static let hitLimit = 4

    /// Token-overlap match of a free-text mention against item titles. Numbers
    /// must match exactly ("pset 5" never matches "PSet 6").
    private func bestItem(matching query: String, in items: [WorkItem]) -> WorkItem? {
        bestMatch(query: query, candidates: items.map { ($0, $0.title) })
    }

    private func bestDocument(matching query: String, in docs: [CourseDocument]) -> CourseDocument? {
        bestMatch(query: query, candidates: docs.map { ($0, $0.title) })
    }

    private func bestMatch<T>(query: String, candidates: [(T, String)]) -> T? {
        let queryTokens = Set(TextTokenizer.tokens(query, minLength: 1))
        guard !queryTokens.isEmpty else { return nil }
        let queryNumbers = queryTokens.filter { $0.allSatisfy(\.isNumber) }
        var best: (T, Double)?
        for (candidate, title) in candidates {
            let titleTokens = Set(TextTokenizer.tokens(title, minLength: 1))
            let titleNumbers = titleTokens.filter { $0.allSatisfy(\.isNumber) }
            if !queryNumbers.isEmpty, queryNumbers.isDisjoint(with: titleNumbers) { continue }
            if queryNumbers.isEmpty, !titleNumbers.isEmpty, queryTokens.count == 1 { continue }
            let overlap = Double(queryTokens.intersection(titleTokens).count)
            guard overlap > 0 else { continue }
            let score = overlap / Double(queryTokens.count) + (queryNumbers.isEmpty ? 0 : 0.5)
            if score >= 0.5, score > (best?.1 ?? 0) { best = (candidate, score) }
        }
        return best?.0
    }

    // MARK: - Text helpers

    private func numbered(_ items: [WorkItem]) -> [String] {
        var lines: [String] = []
        for (index, item) in items.prefix(Self.maxListItems).enumerated() {
            let due = item.dueAt.map { DateText.short($0, calendar: context.calendar) } ?? "no due date"
            lines.append("\(index + 1). \(item.course) · \(item.title) · \(due)")
        }
        if items.count > Self.maxListItems {
            lines.append("…and \(items.count - Self.maxListItems) more. Ask about one course to narrow it down.")
        }
        return lines
    }

    private func sources(for items: [WorkItem]) -> [SourceReference] {
        items.compactMap { item in
            guard let url = item.url else { return nil }
            return SourceReference(title: item.title, course: item.course, kind: item.kind.rawValue, url: url)
        }
    }

    /// "[lab] " / "[recitation] " / "[lecture] " ahead of a titled excerpt so
    /// a student (and the model, when this text is echoed back to it) can
    /// tell a lab syllabus from a lecture syllabus in a multi-component
    /// course. Empty for `.general`, which is most documents and shouldn't
    /// look labelled as if it were part of a split.
    private func componentLabel(_ hit: SearchHit) -> String {
        guard hit.component != .general,
              DocumentComponent.courseIsSplit(code: hit.document.course, in: context.knowledge)
        else { return "" }
        return "[\(hit.component.label)] "
    }

    private func sources(for hits: [SearchHit]) -> [SourceReference] {
        var seen: Set<String> = []
        return hits.compactMap { hit in
            guard seen.insert(hit.document.id).inserted else { return nil }
            return SourceReference(document: hit.document)
        }
    }

    private func byDue(_ a: WorkItem, _ b: WorkItem) -> Bool {
        (a.dueAt ?? .distantFuture) < (b.dueAt ?? .distantFuture)
    }

    /// Collapses items that share a normalized title and calendar day,
    /// keeping the copy with a time of day. Canvas's ICS export (or the
    /// university calendar it re-exports) sometimes lists the same event
    /// twice for one day — an all-day placeholder and a timed copy — and
    /// without this an item like a holiday notice showed up as both
    /// "next" and "after that" in the same answer. Preserves input order
    /// otherwise, so callers can sort after deduping.
    private func dedupeSameDayTitle(_ items: [WorkItem]) -> [WorkItem] {
        var order: [String] = []
        var kept: [String: WorkItem] = [:]
        for item in items {
            let titleKey = item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let due = item.dueAt else {
                // Nothing to collide on; keep every undated item.
                let key = "nodate:\(item.id)"
                kept[key] = item
                order.append(key)
                continue
            }
            let startOfDay = context.calendar.startOfDay(for: due)
            let key = "\(titleKey)|\(startOfDay.timeIntervalSinceReferenceDate)"
            if let existing = kept[key] {
                let existingHasTime = existing.dueAt.map { $0 != startOfDay } ?? false
                let newHasTime = due != startOfDay
                if !existingHasTime, newHasTime { kept[key] = item }
            } else {
                kept[key] = item
                order.append(key)
            }
        }
        return order.compactMap { kept[$0] }
    }

    /// "in 2 days", "in 3 hours", "4 days ago".
    func relative(_ date: Date) -> String {
        let seconds = date.timeIntervalSince(context.now)
        let past = seconds < 0
        let magnitude = abs(seconds)
        let value: String
        if magnitude < 3600 {
            let minutes = max(1, Int(magnitude / 60))
            value = "\(minutes) minute\(minutes == 1 ? "" : "s")"
        } else if magnitude < 86_400 {
            let hours = Int(magnitude / 3600)
            value = "\(hours) hour\(hours == 1 ? "" : "s")"
        } else {
            let days = Int((magnitude / 86_400).rounded())
            value = "\(days) day\(days == 1 ? "" : "s")"
        }
        return past ? "\(value) ago" : "in \(value)"
    }

    /// The document body without the "Due:/Points:/Status:" header lines the
    /// builder prepends for assignments.
    ///
    /// An Ed document is different: its header is the one `[ed · reason]
    /// category` line `EdDocumentBuilder` writes (`EdDocumentHeader` reads
    /// it back), and the rest is the staff member's own text. That text is
    /// shown whole. Running it through the line filter below would drop a
    /// line of the post that merely starts with "Due: " or "Status: ", which
    /// an announcement about a deadline is likely to have.
    private func bodyText(of doc: CourseDocument) -> String {
        if doc.kind == .ed { return EdDocumentHeader.parse(doc.text).body }
        return doc.text
            .components(separatedBy: "\n")
            .filter { !($0.hasPrefix("Due: ") || $0.hasPrefix("Points: ") || $0.hasPrefix("Status: ") || $0.hasPrefix("Posted: ")) }
            .joined(separator: "\n")
    }

    private func description(of doc: CourseDocument) -> String? {
        let body = bodyText(of: doc).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        return "Canvas says: " + firstSentence(of: body, limit: 260)
    }

    func firstSentence(of text: String, limit: Int) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        let sentence = flat.split(whereSeparator: { ".!?".contains($0) }).first.map(String.init) ?? flat
        let trimmed = sentence.trimmingCharacters(in: .whitespaces)
        if trimmed.count <= limit { return trimmed + (flat.count > trimmed.count ? "." : "") }
        return String(trimmed.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Up to `maxSentences` sentences from a passage, favoring the ones that
    /// contain the query's words, capped at ~320 characters.
    func excerpt(_ text: String, query: String, maxSentences: Int = 2) -> String {
        let queryTokens = Set(TextTokenizer.tokens(query))
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        let sentences = flat
            .split(whereSeparator: { ".!?".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count > 12 }
        guard !sentences.isEmpty else { return String(flat.prefix(320)) }

        // The best sentence is the one where the question's words make up the
        // largest share of it — "Attendance is not taken" beats "Late policy:
        // each student has four late days…" for an attendance question even
        // though both contain one query word. The sentence after it comes
        // along as context, because policy prose states the rule in one
        // sentence and the exception in the next.
        var bestIndex = 0
        var bestScore: (matches: Double, density: Double) = (-1, -1)
        for (index, sentence) in sentences.enumerated() {
            let tokens = TextTokenizer.tokens(sentence)
            let matches = Double(Set(tokens).intersection(queryTokens).count)
            let density = tokens.isEmpty ? 0 : matches / Double(tokens.count)
            if matches > bestScore.matches || (matches == bestScore.matches && density > bestScore.density) {
                bestScore = (matches, density)
                bestIndex = index
            }
        }
        let end = min(bestIndex + maxSentences, sentences.count)
        var result = sentences[bestIndex..<end].joined(separator: ". ") + "."
        if result.count > 320 {
            result = String(result.prefix(317)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return result
    }
}
