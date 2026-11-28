import Foundation
import LowHangingFruitKit
import os

/// Stage-by-stage trace of one ask, so a stuck cursor on a device can be
/// read off the Xcode console instead of reasoned about: filter the console
/// on "ask-trace". Public-privacy strings only; never the question or the
/// context, which are the student's own.
let askTrace = Logger(subsystem: Bundle.main.bundleIdentifier ?? "LHF", category: "ask-trace")

// MARK: – The one place LHF sends class data off-device
//
// Every other file in this Kit keeps the student's syllabi, deadlines and
// announcements on the phone. This one does not: `reply(to:context:)` POSTs
// `context.contextDocument` — the rendered syllabus/deadline/announcement
// text `AssistantContext` carries — plus the question being asked, to LHF's
// own backend (`backend/PROTOCOL.md`), which forwards it to a model through
// OpenRouter. This replaces the earlier design, where the same call went
// straight from the device to Anthropic using a key the student had to paste
// into Settings themselves; there is no student-supplied key anymore, and
// this file never touches `AnthropicKeyStore`.
//
// What travels and what doesn't is `backend/PROTOCOL.md`'s job to define,
// not this file's, but the short version its "Principles" section commits
// to: Canvas credentials never reach the server (this Kit fetches material
// with the student's own cookies and uploads only the extracted text);
// only course-level material is shared, never grades, completions,
// submission state, the student's name, or a transcript of past questions;
// identity is an anonymous Supabase user id, nothing more; and — the reason
// `fallback` exists on this type at all — offline, over quota, or with the
// backend down, `ask` keeps answering from the phone exactly as it does
// when no backend is configured in the first place. A student who never has
// a reachable backend (an unconfigured build, a test run, a dead network)
// is still fully on-device, every single time.
struct BackendAssistantResponder: AssistantResponder, Sendable {
    /// The backend call. Never constructed directly against a placeholder
    /// configuration — see `BackendServices.client`, which is `nil` exactly
    /// when this type shouldn't exist at all.
    let client: BackendClient

    /// Where an answer comes from when the backend can't produce one this
    /// turn: no reachable network, a dropped connection before any text
    /// arrived, the daily/monthly quota, or a malformed response. Injected
    /// (not a bare `OnDeviceAssistantResponder()` inside `reply`) so a test
    /// could hand this type a differently-configured fallback without
    /// touching its own logic, mirroring why `ClaudeAssistantResponder` took
    /// `session: URLSession` as a parameter rather than hard-coding
    /// `.shared`.
    let fallback: OnDeviceAssistantResponder

    init(client: BackendClient, fallback: OnDeviceAssistantResponder = OnDeviceAssistantResponder()) {
        self.client = client
        self.fallback = fallback
    }

    func reply(to prompt: String, context: AssistantContext) -> AsyncStream<AssistantChunk> {
        let client = client
        let fallback = fallback

        return AsyncStream { continuation in
            // `.detached`, not a plain `Task { }`, and `Self.makeRequest`
            // moved inside it rather than built above on the caller's own
            // actor: `makeRequest` → `retrievedExcerpts` builds a fresh
            // `CourseSearch(knowledge:)` (tokenising every synced document
            // into a BM25 index) and calls `.search`, whose `rerank` used to
            // call `NLEmbedding.sentenceEmbedding(for:)` straight off —
            // exactly the call that froze the ask screen for two minutes on
            // a fresh install while iOS fetched the embedding asset (see
            // `SentenceEmbeddingProvider`'s doc comment). `reply` is called
            // synchronously from `AssistantConversation.send`, which is
            // `@MainActor`, so anything done in this function's body before
            // an `AsyncStream`'s producing task starts runs on the main
            // actor and freezes the whole app, not just this screen. A plain
            // (non-detached) `Task { }` here would not have been enough on
            // its own — it still inherits the enclosing main-actor context
            // for its body — so both changes (detached, and moving the
            // request build inside) are needed together.
            let task = Task.detached(priority: .userInitiated) {
                askTrace.info("1 reply task started; building request")
                let prepared = Self.prepareRequest(question: prompt, context: context)
                let request = prepared.request
                // The class count and the size of the excerpts retrieved for
                // this question describe the student's classes and the
                // question; the rest of the trace is about the stream, and
                // stays public (SEC-17).
                askTrace.info("2 request built: \(request.excerpts.count, privacy: .private) excerpt chars, \(request.courseIDs.count, privacy: .private) courses")
                await Self.run(
                    request: request,
                    excerptSources: prepared.sources,
                    prompt: prompt,
                    context: context,
                    client: client,
                    fallback: fallback,
                    continuation: continuation
                )
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The actual network turn plus the on-device handoff. A `static`
    /// function taking every dependency as a parameter (no `self`), for the
    /// same reason the predecessor this was built from did the same: it
    /// keeps the pure parsing logic it calls out to
    /// (`AskStreamEvent.parse(line:)`, `SourcesBlockSplitter`,
    /// `makeRequest`) reachable and testable without this network-touching
    /// half getting dragged along.
    private static func run(
        request: AskRequest,
        excerptSources: [ExcerptSource],
        prompt: String,
        context: AssistantContext,
        client: BackendClient,
        fallback: OnDeviceAssistantResponder,
        continuation: AsyncStream<AssistantChunk>.Continuation
    ) async {
        let bytes: URLSession.AsyncBytes
        do {
            bytes = try await client.askStream(request)
            askTrace.info("5 stream open; waiting for first event")
        } catch {
            askTrace.error("5x askStream threw: \(String(describing: error), privacy: .public)")
            // Nothing has streamed yet — `client.askStream` either failed to
            // authenticate, get a 2xx status, or open the connection at all,
            // which by construction happens before this function has had
            // any chance to yield a single character. Every failure reaching
            // here, not only the four `backend/PROTOCOL.md` calls out by
            // name (quota, transport, an unreachable/unconfigured backend,
            // an HTTP error), gets the same treatment: apologize once, then
            // let the on-device answerer finish the job, because
            // `BackendError.unauthorized`/`.decoding` leave the student in
            // exactly the same "no answer yet" spot as the others do, and
            // principle 5 in `backend/PROTOCOL.md` ("the on-device answerer
            // is the fallback") doesn't carve out an exception for them.
            if !Task.isCancelled {
                continuation.yield(.text(friendlyMessage(for: error) + "\n\n"))
                await forward(fallback.reply(to: prompt, context: context), to: continuation)
            }
            continuation.finish()
            return
        }

        var splitter = SourcesBlockSplitter()
        // Counts only, never content: a real phone (2026-09-14) parsed exactly
        // one event from a stream the server had spent 35 s writing, and the
        // trace could not say whether the lines never arrived, arrived but
        // did not parse, or parsed as deltas whose text the splitter held.
        var linesRead = 0
        var dataLinesUnparsed = 0
        var deltaEvents = 0
        var textChars = 0
        var lastEvent = "none"
        // Set only in the `.done` case below, never inferred from `lastEvent`
        // (a string meant for the trace log, not for branching on) — see the
        // no-text handoff after the parsing loop.
        var endedInDone = false

        do {
            parsing: for try await line in bytes.lines {
                if Task.isCancelled { break }
                linesRead += 1
                guard let event = AskStreamEvent.parse(line: line) else {
                    if line.hasPrefix("data:") { dataLinesUnparsed += 1 }
                    continue
                }
                askTrace.info("6 event received")
                switch event {
                case let .delta(text):
                    deltaEvents += 1
                    lastEvent = "delta"
                    let visible = splitter.feed(text)
                    textChars += visible.count
                    if !visible.isEmpty { continuation.yield(.text(visible)) }
                case let .done(promptTokens, completionTokens, cachedTokens):
                    lastEvent = "done(prompt \(promptTokens), completion \(completionTokens), cached \(cachedTokens))"
                    endedInDone = true
                    break parsing
                case let .error(code, _):
                    lastEvent = "error(\(code))"
                    // An error arriving mid-stream (a 200 that later gives
                    // up) is different from `client.askStream` throwing:
                    // some of the answer may already be on screen, so this
                    // does not hand off to `fallback` the way a pre-stream
                    // failure does — layering a whole second, differently-
                    // sourced answer under a partial one would read as two
                    // answers glued together, not one interrupted answer.
                    // A short apology appended to whatever already rendered
                    // is the same shape of outcome `ClaudeAssistantResponder`
                    // chose for a mid-stream connection drop, just phrased
                    // instead of silent.
                    continuation.yield(.text(midStreamErrorMessage(for: code)))
                    break parsing
                }
            }
        } catch {
            // The connection dropped mid-stream. Whatever text already made
            // it to `continuation.yield` above stays on screen — `stop()` in
            // `AssistantConversation` treats a cut-off answer as something
            // to keep, not discard, and a mid-stream network failure should
            // read the same way rather than as a wiped answer.
            lastEvent = "threw(\(String(describing: type(of: error))))"
        }

        if !Task.isCancelled {
            let trailing = splitter.finish()
            textChars += trailing.count
            if !trailing.isEmpty { continuation.yield(.text(trailing)) }
            if !splitter.citations.isEmpty {
                // The model names a source by course, kind and a few words;
                // only the phone knows which documents it just sent, so a
                // citation that unambiguously names one of them gets that
                // document's link here, and every other stays plain text.
                continuation.yield(.citations(CitationLinks.resolve(splitter.citations, against: excerptSources)))
            }
        }

        // A real phone (2026-09-14) hit exactly this: the server sent
        // nothing but `done` — the model spent its whole token budget
        // reasoning and never emitted an answer — and the student was left
        // staring at an empty bubble. That is not a mid-stream `error`
        // event (the `.error` case above already owns that path, appending
        // its apology to whatever partial text rendered) and it is not the
        // pre-stream `catch` above either: the connection opened and closed
        // cleanly, `done`, with nothing to show for it. The wrong fix is
        // showing the empty bubble with a retry button — that leaves the
        // student with nothing while an on-device answer, built from the
        // same synced course materials and the dashboard's own items, is
        // sitting right there unused. So an empty `done` gets the same
        // on-device handoff a pre-stream failure gets, with the same plain
        // notice (there is no connection or quota to blame, and no reason
        // worth showing).
        if !Task.isCancelled, endedInDone, textChars == 0, splitter.citations.isEmpty {
            askTrace.info("6e stream ended with no text; answering on-device")
            continuation.yield(.text(fallbackNotice + "\n\n"))
            await forward(fallback.reply(to: prompt, context: context), to: continuation)
        }

        askTrace.info("7 stream finished: \(linesRead, privacy: .public) lines, \(dataLinesUnparsed, privacy: .public) data lines unparsed, \(deltaEvents, privacy: .public) deltas, \(textChars, privacy: .public) visible chars, \(splitter.citations.count, privacy: .public) citations, last \(lastEvent, privacy: .public), cancelled \(Task.isCancelled, privacy: .public)")
        continuation.finish()
    }

    /// Drains `stream` onto `continuation`, chunk for chunk, stopping early
    /// if the outer stream has already been cancelled. The seam
    /// `run(...)`'s pre-stream failure branch uses to hand the rest of the
    /// answer to `fallback` without the caller (`AssistantView`) ever
    /// learning two different responders were involved in one reply.
    private static func forward(
        _ stream: AsyncStream<AssistantChunk>,
        to continuation: AsyncStream<AssistantChunk>.Continuation
    ) async {
        for await chunk in stream {
            if Task.isCancelled { break }
            continuation.yield(chunk)
        }
    }

    // MARK: - Request construction (pure — no network, fully unit-testable)

    /// The one seam every request-shape test in
    /// `BackendAssistantResponderTests` drives. Free of `client`/`fallback`
    /// so a test can call it directly without constructing a real
    /// responder — the same reason `ClaudeAssistantResponder
    /// .buildRequestBody` was `static`.
    static func makeRequest(question: String, context: AssistantContext) -> AskRequest {
        prepareRequest(question: question, context: context).request
    }

    /// `makeRequest` plus the documents its excerpts came from, from one
    /// retrieval. The request is exactly what `makeRequest` returns, field
    /// for field, and is all that goes on the wire; `sources` stays on the
    /// phone for the turn, so the answer's citations can be linked
    /// (`CitationLinks.resolve`) without the server returning a URL or the
    /// request growing a field.
    static func prepareRequest(question: String, context: AssistantContext) -> (request: AskRequest, sources: [ExcerptSource]) {
        let block = excerptBlock(question: question, context: context)
        let request = AskRequest(
            question: question,
            contextDocument: context.contextDocument,
            excerpts: block.text,
            askedAt: context.askedAt,
            courseIDs: context.knowledge.courses.map(\.courseID),
            history: context.history
        )
        return (request, block.sources)
    }

    /// How many passages ride along with a question, how long each may be,
    /// and how many may come from one document.
    ///
    /// The server does no retrieval of its own: the model answers from the
    /// passages the phone picks, and the context document tells it to say the
    /// policy "isn't in the app's records" unless an excerpt states it. So the
    /// size of this channel is the size of what ask can know about a question.
    ///
    /// It used to be four passages cut at 700 characters. A passage is
    /// chunked at 160 to 220 words (`PassageChunker`), which is roughly 1,000
    /// to 1,400 characters, so the cut dropped the back third to half of
    /// nearly every passage. Policy prose keeps its exception in the back half
    /// ("... late work loses 10% per day, except for the final project"), so
    /// the model was shown the rule without the clause that changes it, or the
    /// top of a grading table without its last rows, and where the answer
    /// sat in the cut part it was told, correctly from where it stood, that no
    /// excerpt stated it. Four passages also meant a syllabus whose answer
    /// spans three sections (grading, attendance, the exam schedule) could
    /// supply at most two of them (`CourseSearch`'s default `perDocument`),
    /// so the third section never arrived at all.
    ///
    /// Eight whole passages at up to 1,500 characters is at most about 12,000
    /// characters, around 3,000 tokens per question, against roughly 700
    /// before. The server caps neither the field nor its token count: it
    /// refuses only a request body over 6 MB, and its daily limit counts
    /// requests (40 per user by default), not tokens. The excerpts sit after
    /// the cache breakpoint, so they cost input tokens on that turn and never
    /// disturb the cached prefix. 1,500 is above what the chunker's 220-word
    /// cap normally produces, so a passage arrives whole; the cut below is
    /// for the rare longer one.
    static let excerptLimit = 8
    static let excerptCharacterLimit = 1500
    static let excerptsPerDocument = 3

    /// `text` unchanged when it fits in `limit` characters, otherwise cut at
    /// the last space at or before the limit. A cut in the middle of a word
    /// ("... within 24 ho") hands the model a fragment it may read as a
    /// different number or word; ending on a whole word reads as a cut. One
    /// unbroken run longer than the limit (a URL) has no space to cut at and
    /// is cut at the limit, since dropping it entirely would be worse.
    static func cutAtWordBoundary(_ text: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard text.count > limit else { return text }
        let head = text.prefix(limit)
        func trimmed(_ part: Substring) -> String {
            var end = part.endIndex
            while end > part.startIndex, part[part.index(before: end)].isWhitespace {
                end = part.index(before: end)
            }
            return String(part[part.startIndex..<end])
        }
        // The cut already falls between words when the next character is a
        // space; otherwise it is inside a word, so back up to the space before.
        let next = text[text.index(text.startIndex, offsetBy: limit)]
        if next.isWhitespace {
            let result = trimmed(head)
            return result.isEmpty ? String(head) : result
        }
        if let lastSpace = head.lastIndex(where: \.isWhitespace) {
            let result = trimmed(head[head.startIndex..<lastSpace])
            if !result.isEmpty { return result }
        }
        return String(head)
    }

    /// The passages of the student's synced course materials that best match
    /// the question, rendered as a block for the `excerpts` field. When
    /// nothing has been synced or nothing matches, the block is only its first
    /// line, the student's local date and time (`localDateLine`), and the
    /// server's system prompt is told that policy text is then simply absent.
    ///
    /// Retrieval happens on-device rather than sending every synced document
    /// to the server on purpose: putting every syllabus in `contextDocument`
    /// would work, but it would change on every sync and re-bill the whole
    /// cached prefix server-side, and a four-course corpus is tens of
    /// thousands of tokens the question almost never needs. The few matched
    /// passages sent as `excerpts` (see `excerptLimit` for how many and what
    /// they cost) change with every question and sit after the cache
    /// breakpoint, so they cost nothing in cache terms.
    ///
    /// A follow-up is retrieved with the help of the questions before it
    /// (`FollowUpRetrieval`): "and for the final?" searches the course an
    /// earlier question named, and a short one also borrows the previous
    /// question's words. That choice is all the earlier questions do to the
    /// excerpts: the output never mentions them. They are not added to the
    /// `question`. (Until 2026-11-02 they were not sent at all; the
    /// conversation now reaches the server separately, as `context.history`
    /// in the request's `history`, which is the model's memory of the chat and
    /// has nothing to do with which passages are retrieved.)
    static func retrievedExcerpts(question: String, context: AssistantContext) -> String {
        excerptBlock(question: question, context: context).text
    }

    /// The rendered `excerpts` text and, in the same order as its numbered
    /// lines, the document each line came from.
    struct ExcerptBlock: Sendable {
        let text: String
        let sources: [ExcerptSource]
    }

    static func excerptBlock(question: String, context: AssistantContext) -> ExcerptBlock {
        // Always first, whether or not anything was retrieved: this block is
        // the only phone-controlled text that lands in the server's user
        // message after the cached prefix (`Current date: <askedAt in UTC>`,
        // then this, then the question), so it is where the model learns the
        // student's own day. An empty block used to be the empty string, which
        // the server treats as "no excerpts" and leaves out; it is now this
        // one line, so a question with no hits still gets its date right.
        let localLine = localDateLine(askedAt: context.askedAt, timeZone: context.timeZone)
        guard !context.knowledge.isEmpty else {
            // No materials to search, but a deadline question is answered from
            // the work list, and its computed list needs no materials. Every
            // other question keeps the one line, as before.
            if case .dueOn(let range) = AskTimeFrame.resolve(question: question, now: context.askedAt, timeZone: context.timeZone) {
                let due = AskExcerptBudget.dueList(work: context.work, range: range, timeZone: context.timeZone)
                return ExcerptBlock(text: ([localLine] + due).joined(separator: "\n"), sources: [])
            }
            return ExcerptBlock(text: localLine, sources: [])
        }
        let courses = context.knowledge.courses
        let followUp = FollowUpRetrieval.resolve(
            question: question,
            previousQuestion: context.previousQuestion,
            olderQuestions: context.olderQuestions,
            courses: courses
        )
        // A course's display code can span more than one Canvas site (PHYS
        // 0151's lecture and lab), so scoping retrieval by a single
        // `courseID` — the old behavior — silently searched only whichever
        // one site a dictionary-style lookup happened to keep.
        // `courseIDs(forCode:)` returns every site sharing the code; `nil`
        // (a question that doesn't name a course, and follows no question
        // that did) stays unscoped exactly as before.
        let courseIDs = followUp.course.map { context.knowledge.courseIDs(forCode: $0.code) }
        // The component ("the lab late policy") is read from the question as
        // typed: an inherited course is a guess about the subject, but a
        // lab/lecture word in the earlier question is not a claim about this
        // one.
        let preferredComponent = DocumentComponent.mentioned(in: question)
        // What the question is about in time, decided once on the merged
        // query (so "what about in the past week" after a news question is a
        // 7-day window, as before) and in the student's zone. It does two
        // jobs: the search weighs freshness (or the syllabus) by it, and its
        // `recencyIntent` decides which posts lead below. `dueOn` and the
        // standing-rule intents leave the newest-posts rule alone.
        let timeFrame = AskTimeFrame.resolve(question: followUp.query, now: context.askedAt, timeZone: context.timeZone)
        let search = CourseSearch(knowledge: context.knowledge)
        func topHits(limit: Int) -> [SearchHit] {
            search.search(
                followUp.query,
                courseIDs: courseIDs,
                preferredComponent: preferredComponent,
                limit: limit,
                perDocument: excerptsPerDocument,
                intent: timeFrame,
                now: context.askedAt
            )
        }
        // Computed lines that follow the date line, per intent (research
        // Part 3 steps 3 and 5). They sit in this per-question block and never
        // in the cached context document, which stays byte-stable.
        var computedLines: [String] = []
        // The authority rule of a class-meeting question: the last line of the
        // block, so it is the last thing read before the server's `QUESTION:`.
        var closingRule: String?
        switch timeFrame {
        case .dueOn(let range):
            computedLines = AskExcerptBudget.dueList(work: context.work, range: range, timeZone: context.timeZone)
        case .classMeeting(let range):
            computedLines = WeeklyScheduleLine.lines(
                entries: WeeklyScheduleLine.entries(knowledge: context.knowledge, courseIDs: courseIDs),
                day: range?.start ?? context.askedAt,
                dayString: range?.firstDay,
                timeZone: context.timeZone,
                scoped: courseIDs != nil
            )
            closingRule = meetingAuthorityRule
        case .recentNews, .policy, .specific:
            break
        }
        var hits = topHits(limit: excerptLimit)
        // An Ed post that is only a picture matches on its title and category
        // words and then has nothing to say, but it still takes one of the
        // eight slots. When one turns up, search deeper and let the next hits
        // take the places, so the common case (nothing to skip) runs exactly
        // the search it always did. Three times the limit is enough headroom
        // for a class whose board is mostly screenshots; if even that runs
        // dry the excerpts are simply fewer. The documents are not touched:
        // this only decides what rides along with one question.
        if hits.contains(where: \.isTextlessEdPost) {
            hits = Array(topHits(limit: excerptLimit * 3).filter { !$0.isTextlessEdPost }.prefix(excerptLimit))
        }
        // A standing-rule question keeps four slots for the syllabus, pages
        // and files, and lets a dated post in only when it speaks in policy
        // words (`AskExcerptBudget.policySelection` says why). It searches
        // deeper than the limit so the reservation has something to choose from.
        if case .policy = timeFrame {
            let deep = topHits(limit: excerptLimit * 3).filter { !$0.isTextlessEdPost }
            hits = AskExcerptBudget.policySelection(deep, limit: excerptLimit, question: followUp.query)
        }
        // A question about the newest posts is answered from the newest posts,
        // not from whichever posts share its words (`RecencyIntent` says why).
        // They go first, newest first, and the BM25 hits fill what is left, so
        // a question that does not ask about recency never reaches this branch
        // and keeps byte-for-byte the excerpts it always had.
        //
        // A class-meeting question (`RecencyIntent.Kind.meeting`, 2026-11-02)
        // takes the same road with a smaller pick and its own note. Its note
        // is emitted even when the window holds no post, because that is the
        // case it exists for: the model must say "no post from the last 14
        // days mentions a change" instead of reading the registrar's weekly
        // schedule as proof that nothing was announced.
        var recencyNote: String?
        if let intent = timeFrame.recencyIntent {
            let picks = recencyPicks(intent: intent, courseIDs: courseIDs, context: context)
            if intent.kind == .meeting { recencyNote = meetingExcerptNote }
            if !picks.isEmpty {
                if intent.kind == .news { recencyNote = recencyExcerptNote }
                let picked = Set(picks.map(\.document.id))
                let fill = hits.filter { !picked.contains($0.document.id) }.prefix(max(excerptLimit - picks.count, 0))
                hits = picks + Array(fill)
            }
        }
        guard !hits.isEmpty else {
            // Nothing to number, but a meeting question still needs its note:
            // an empty block would leave the model with only the registrar's
            // schedule and the confidence that came with it.
            guard let recencyNote else {
                return ExcerptBlock(text: ([localLine] + computedLines).joined(separator: "\n"), sources: [])
            }
            var parts: [String] = [localLine]
            parts.append(contentsOf: computedLines)
            parts.append("RETRIEVED EXCERPTS (from the student's synced course materials):")
            parts.append(recencyNote)
            if let closingRule { parts.append(closingRule) }
            return ExcerptBlock(text: parts.joined(separator: "\n"), sources: [])
        }
        // Labelled only for courses that are actually split (a lecture
        // syllabus and a lab syllabus, whether on one Canvas site or two)
        // so the model can tell the two apart — see
        // `DocumentComponent.courseIsSplit(code:in:)`. Computed once per
        // display code, not per hit: the check re-derives every site
        // sharing the code and reads every document of each.
        var splitByCourse: [String: Bool] = [:]
        for hit in hits where splitByCourse[hit.document.course] == nil {
            splitByCourse[hit.document.course] = DocumentComponent.courseIsSplit(code: hit.document.course, in: context.knowledge)
        }
        let lines = hits.enumerated().map { index, hit -> String in
            let body = cutAtWordBoundary(structuredExcerptBody(hit.passage.text), limit: excerptCharacterLimit)
            let labelled = hit.component != .general && (splitByCourse[hit.document.course] ?? false)
            let componentTag = labelled ? "[\(hit.component.label)] · " : ""
            let postedTag = PassageSituating.dateLabel(for: hit.document, askedAt: context.askedAt, in: context.timeZone).map { "\($0) · " } ?? ""
            return "[\(index + 1)] \(hit.document.course) · \(hit.document.kind.label) · \(postedTag)\(componentTag)\"\(hit.document.title)\": \(body)"
        }
        var header = ["RETRIEVED EXCERPTS (from the student's synced course materials):"]
        if hits.contains(where: { $0.document.kind == .ed }) { header.append(edExcerptNote) }
        if let recencyNote { header.append(recencyNote) }
        var all: [String] = [localLine]
        all.append(contentsOf: computedLines)
        all.append(contentsOf: header)
        all.append(contentsOf: lines)
        if let closingRule { all.append(closingRule) }
        return ExcerptBlock(
            text: all.joined(separator: "\n"),
            sources: hits.map { ExcerptSource(document: $0.document) }
        )
    }

    /// A passage's text with its line structure kept, for the excerpt line it
    /// rides in. Until 2026-10-25 every newline became a space, which turned a
    /// grading table ("Homework | 20%" over three rows) and a list of dates
    /// into one run of words, and the model could not tell where a row ended
    /// ("Homework 20% Midterm 25% Final 30%"). Now a newline stays, and every
    /// continuation line is indented two spaces: the numbered lines start with
    /// `[`, and the indent is what keeps `[2] ...` the only thing that can
    /// begin a line at the left edge, so the boundaries between excerpts stay
    /// as plain as before (the tests, and anything else reading the block, find
    /// the excerpts by that prefix). Runs of three or more newlines collapse
    /// to two first, and a blank line is not indented, so a passage full of
    /// spacing cannot balloon or leave lines of nothing but spaces. The wrong
    /// fix is a bare `"\n"` to `"\n  "`: it would indent the blank lines too.
    ///
    /// `cutAtWordBoundary` runs on the result, and treats a newline as the
    /// whitespace it is, so a cut inside a line still ends on a whole word
    /// and a cut right after a line break drops the break.
    static func structuredExcerptBody(_ text: String) -> String {
        var collapsed = text
        while collapsed.contains("\n\n\n") {
            collapsed = collapsed.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        let lines = collapsed.components(separatedBy: "\n")
        return lines.enumerated().map { index, line in
            index == 0 || line.isEmpty ? line : "  " + line
        }.joined(separator: "\n")
    }

    /// The first line of every excerpts block: the student's local date and
    /// time, built from `askedAt` (never the clock) and the student's zone,
    /// for example `The student's local date and time: Friday, October 23,
    /// 2026, 9:15 PM (America/New_York, UTC-04:00). Due times in the work list
    /// carry this offset; "today" and "tomorrow" mean the student's calendar
    /// day.` Added 2026-10-25 with the zone-aware context document: the
    /// document's due times now carry the student's UTC offset, and this is the
    /// line that says what "now" is in the same zone. It rides here and not in
    /// the cached document because it changes with every question; the
    /// excerpts sit after the cache breakpoint, so it costs the prefix nothing.
    ///
    /// `en_US_POSIX` with an explicit pattern, not a localized style: on
    /// iOS 17 and later the `.short` time style in `en_US` writes a narrow
    /// no-break space before "PM", which a pattern in `en_US_POSIX` does not.
    /// The offset is that of `askedAt` itself, so it is right across a
    /// daylight-saving change, and a zone with a half-hour offset reads
    /// `UTC+05:30`.
    static func localDateLine(askedAt: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, MMMM d, yyyy, h:mm a"
        let seconds = timeZone.secondsFromGMT(for: askedAt)
        let magnitude = abs(seconds)
        func twoDigits(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        let hours = twoDigits(magnitude / 3600)
        let minutes = twoDigits((magnitude % 3600) / 60)
        let offset = "UTC\(seconds < 0 ? "-" : "+")\(hours):\(minutes)"
        return "The student's local date and time: \(formatter.string(from: askedAt)) (\(timeZone.identifier), \(offset)). Due times in the work list carry this offset; \"today\" and \"tomorrow\" mean the student's calendar day."
    }

    /// The one line that follows the `RETRIEVED EXCERPTS` header, only when an
    /// excerpt below it is an Ed Discussion post. The server's prompt knows
    /// "excerpts" but not their kinds, so without this a model sees
    /// `· ed discussion ·` and has to guess what it is and how far to trust
    /// it. Must not start with `[`: the excerpt lines do, and the tests (and
    /// anything reading the block) tell the two apart by that.
    static let edExcerptNote = "Excerpts labelled \"ed discussion\" are posts by course staff on the class's Ed board, and carry the date they were posted."

    /// The line that follows the header (and the Ed note) only when the
    /// newest-posts rule put documents at the top. Static text: it names no
    /// date and no count, so the excerpts stay a function of the question and
    /// `askedAt` alone. It must not start with `[`, like the Ed note.
    static let recencyExcerptNote = "The newest posts in the window asked about come first, newest first; a post's date is the day it was posted."

    /// The header note for a class-meeting question (`RecencyIntent.Kind
    /// .meeting`), in place of `recencyExcerptNote`. Static text, no date and
    /// no count. It tells the model which source wins when a post and the
    /// registrar's weekly schedule disagree (the post), and what to say when
    /// no post speaks to the meeting: the wrong wording is "nothing was
    /// announced", which is a claim about the whole board when only the last
    /// 14 days were read. Must not start with `[`.
    static let meetingExcerptNote = "The class's newest posts from the last 14 days, if any, come first. Answer whether the class meets from those posts before the registrar's weekly schedule: a post that cancels or moves a meeting overrides the schedule. If no post above mentions a change, say that no post from the last 14 days mentions one rather than asserting that nothing was announced."

    /// How many of the eight excerpt slots a class-meeting question gives to
    /// the newest posts. Fewer than the news rule's whole eight, so BM25 still
    /// brings the schedule and the syllabus's attendance text alongside.
    static let meetingPickLimit = 4

    /// The last line of a class-meeting block, right before the server's
    /// `QUESTION:`, where a conflict between two sources is resolved (the
    /// research's step 5, after the GPT-4.1 prompting guide). It must be the
    /// last line: `meetingExcerptNote` above says the same thing early, where
    /// the model has not yet read the posts. Must not start with `[`.
    static let meetingAuthorityRule = "Authority rule: a dated post newer than the weekly schedule overrides it. If no post from the last 14 days mentions a change, say that the schedule stands and that no post mentions a change."

    /// The newest dated Ed posts and Canvas announcements in scope, newest
    /// first, at most `excerptLimit`, each as the first passage of its
    /// document (a post is short, and its head carries the news).
    ///
    /// Scope is the question's course when it has one and every course
    /// otherwise, with no unscoped retry: BM25 retries a scope that found
    /// nothing because the scope may have been a wrong guess, but "the newest
    /// posts in the class I named" has a true empty answer. A post with no
    /// known date is never picked, since it cannot be placed in a window or
    /// ordered, and a picture-only Ed post is never picked for the same reason
    /// the search skips it (`SearchHit.isTextlessEdPost`).
    ///
    /// With a window, only posts inside it qualify, measured back from
    /// `askedAt` (never the clock). If nothing is inside it, the three newest
    /// posts stand in regardless: the model then sees that the latest post is
    /// from Oct 18 and can say so, where an empty block would invite it to
    /// invent a recent one or to claim there are none at all. A class-meeting
    /// question (`.meeting`) takes at most `meetingPickLimit` and has no such
    /// stand-in: an empty window is an empty pick.
    static func recencyPicks(intent: RecencyIntent, courseIDs: Set<String>?, context: AssistantContext) -> [SearchHit] {
        let dated: [(document: CourseDocument, posted: Date)] = context.knowledge.documents.compactMap { document -> (document: CourseDocument, posted: Date)? in
            guard document.kind == .ed || document.kind == .announcement else { return nil }
            if let courseIDs, !courseIDs.contains(document.courseID) { return nil }
            if document.kind == .ed, EdDocumentHeader.carriesNoText(document.text) { return nil }
            guard let posted = document.shownPostedAt else { return nil }
            return (document, posted)
        }
        let newestFirst = dated.sorted { lhs, rhs in
            if lhs.posted != rhs.posted { return lhs.posted > rhs.posted }
            if lhs.document.title != rhs.document.title { return lhs.document.title < rhs.document.title }
            return lhs.document.id < rhs.document.id
        }
        var chosen = newestFirst
        if let days = intent.windowDays {
            let earliest = context.askedAt.addingTimeInterval(-Double(days) * 86_400)
            chosen = newestFirst.filter { $0.posted >= earliest }
            // The three-newest stand-in is for "what's new": the model then
            // sees the latest post is from Oct 18 and says so. A meeting
            // question wants the opposite: a post from last month says
            // nothing about this week's lecture, so an empty window picks
            // nothing and the meeting note carries the "none found" answer.
            if chosen.isEmpty, intent.kind == .news { chosen = Array(newestFirst.prefix(3)) }
        }
        // News picks stop at `AskExcerptBudget.newsPickLimit` so two BM25 hits
        // survive beside them.
        let pickLimit = intent.kind == .meeting ? meetingPickLimit : AskExcerptBudget.newsPickLimit
        var seen = Set<String>()
        var hits: [SearchHit] = []
        for item in chosen {
            guard hits.count < pickLimit, seen.insert(item.document.id).inserted,
                  let passage = PassageChunker.passages(for: item.document).first
            else { continue }
            hits.append(SearchHit(
                passage: passage, document: item.document, score: 0,
                component: DocumentComponent.component(of: item.document, in: context.knowledge)
            ))
        }
        return hits
    }

    // The excerpt date label (`posted 2026-11-01 (yesterday)`, `updated
    // 2026-10-14 (31 days ago)`) is `PassageSituating.dateLabel`, in the
    // student's own zone (`context.timeZone`). It replaced `postedLabel`
    // (2026-11-14), which printed `Oct 3` with no year or age, for Ed posts
    // and announcements only, in a fixed Eastern zone.


    // MARK: - The `<sources>` splitter

    /// Splits the model's incrementally-arriving text into what's safe to
    /// show immediately and what belongs to the trailing `<sources>...
    /// </sources>` block, and parses that block into `AssistantCitation`s
    /// once it's complete.
    ///
    /// **The failure mode this exists to prevent:** a naive implementation
    /// forwards every character the model emits straight to the screen.
    /// Since the opening delimiter is plain text the model was merely
    /// instructed to produce, the student would see `<sou`, then `<sourc`,
    /// then `<sources>` itself, then the raw `COURSE|kind|detail` syntax,
    /// appear in the transcript for a moment before this code could ever
    /// recognize and retract it — a flicker of the assistant's internal
    /// formatting leaking through, then getting yanked back. Buffering any
    /// text that could still turn into the opening tag, and only releasing
    /// it once it's provably *not* going to become one, is what keeps that
    /// off the screen entirely instead of removing it after the fact.
    ///
    /// A struct, not a class: every `feed` call is a pure transformation of
    /// this value's own state into (new state, text safe to show now),
    /// which is what makes it directly unit-testable one chunk at a time
    /// without any streaming machinery in the test.
    ///
    /// Moved here unchanged from `ClaudeAssistantResponder` — the server
    /// passes model text through untouched (`backend/PROTOCOL.md`'s `ask`
    /// section) and is instructed to end with the same `<sources>
    /// COURSE|kind|detail;…</sources>` line the previous, direct-to-
    /// Anthropic path produced, so nothing about this splitter needed to
    /// change to keep working against the new backend.
    struct SourcesBlockSplitter: Sendable {
        private static let openTag = "<sources>"
        private static let closeTag = "</sources>"

        /// A prefix of `openTag` that arrived but hasn't yet been proven to
        /// continue into the full tag or to be ordinary text. Invariant:
        /// `openTag.hasPrefix(pending)` always holds.
        private var pending = ""
        /// Once the opening tag has fully matched, everything received is
        /// swallowed into here (never shown) until the closing tag is found.
        private var blockBuffer: String?

        private(set) var citations: [AssistantCitation] = []

        /// Feeds one chunk of newly-arrived text and returns the portion of
        /// it (plus anything still owed from a previous call) that is safe
        /// to display now.
        mutating func feed(_ chunk: String) -> String {
            if blockBuffer != nil {
                return consumeInsideBlock(chunk)
            }
            return consumeLookingForOpenTag(pending + chunk)
        }

        /// Called once the stream ends. Anything still sitting in `pending`
        /// at that point was a candidate opening tag that never got the
        /// chance to complete — the stream simply stopped mid-match — so it
        /// was never going to become the tag and belongs on screen after
        /// all, same as `a < b` never continuing into `<sources>` mid-chunk.
        /// A block that opened but never closed (a truncated/cancelled
        /// stream) is dropped rather than flushed: showing the raw
        /// `COURSE|kind|detail` syntax the delimiter exists to hide would be
        /// a worse outcome than showing nothing.
        mutating func finish() -> String {
            defer {
                pending = ""
                blockBuffer = nil
            }
            return blockBuffer == nil ? pending : ""
        }

        /// Scans `text` (already `pending` + new chunk, `pending` cleared by
        /// the caller's read of `feed`) a character at a time. `matchLen` at
        /// each position is how much of `openTag` this position agrees with:
        /// a full match hands the remainder off to `consumeInsideBlock`, a
        /// match that exactly exhausts what's left of `text` is buffered as
        /// the new `pending` (it might still complete on the next chunk),
        /// and anything else is a false start — advance by exactly one
        /// character and keep scanning, because a later `<` in the same
        /// chunk (`"a << sources>"`) can still be a real opening tag even
        /// though an earlier one wasn't.
        private mutating func consumeLookingForOpenTag(_ text: String) -> String {
            pending = ""
            var visible = ""
            var index = text.startIndex
            while index < text.endIndex {
                let remaining = text[index...]
                let matchLen = Self.commonPrefixCount(remaining, Self.openTag)

                if matchLen == Self.openTag.count {
                    let afterTag = text.index(index, offsetBy: Self.openTag.count)
                    blockBuffer = ""
                    visible += consumeInsideBlock(String(text[afterTag...]))
                    return visible
                }
                if matchLen > 0, matchLen == remaining.count {
                    // Whole remainder agrees with a prefix of the tag and
                    // ran out — genuinely ambiguous until more text arrives.
                    pending = String(remaining)
                    return visible
                }
                visible.append(text[index])
                index = text.index(after: index)
            }
            return visible
        }

        /// Inside an opening tag that has already fully matched. Looks for
        /// `closeTag` in the accumulated buffer; nothing here is ever
        /// returned as visible text, since everything between the tags is
        /// the citation syntax the student should never see.
        private mutating func consumeInsideBlock(_ chunk: String) -> String {
            let combined = (blockBuffer ?? "") + chunk
            guard let closeRange = combined.range(of: Self.closeTag) else {
                blockBuffer = combined
                return ""
            }
            let content = String(combined[combined.startIndex..<closeRange.lowerBound])
            citations = Self.parseCitations(content)
            blockBuffer = nil
            // Per the system prompt the model emits nothing after the
            // closing tag, but if it ever did, that text re-enters the
            // ordinary open-tag scan rather than being dropped silently.
            let rest = String(combined[closeRange.upperBound...])
            return rest.isEmpty ? "" : consumeLookingForOpenTag(rest)
        }

        /// How many leading elements two strings share. `Substring`/`String`
        /// compared directly rather than converted to `[Character]` first —
        /// both are already `Collection`s of `Character`, so this needs
        /// nothing beyond that shared conformance.
        private static func commonPrefixCount<A: StringProtocol, B: StringProtocol>(_ a: A, _ b: B) -> Int {
            var count = 0
            var aIndex = a.startIndex
            var bIndex = b.startIndex
            while aIndex < a.endIndex, bIndex < b.endIndex, a[aIndex] == b[bIndex] {
                count += 1
                aIndex = a.index(after: aIndex)
                bIndex = b.index(after: bIndex)
            }
            return count
        }

        /// Parses `"COURSE|kind|detail; COURSE|kind|detail"` into
        /// citations. An entry that doesn't split into exactly three
        /// pipe-separated, non-empty course/kind parts is skipped rather
        /// than crashing or half-populating a citation — the model produced
        /// this text freehand, not through a schema, so a malformed entry
        /// is an expected occasional shape, not a bug to trap on.
        static func parseCitations(_ raw: String) -> [AssistantCitation] {
            raw.split(separator: ";").compactMap { entry -> AssistantCitation? in
                let parts = entry.split(separator: "|", omittingEmptySubsequences: false)
                guard parts.count == 3 else { return nil }
                let course = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let kind = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !course.isEmpty, !kind.isEmpty else { return nil }
                return AssistantCitation(course: course, source: kind, detail: detail.isEmpty ? nil : detail)
            }
        }
    }

    // MARK: - Friendly error messages

    /// What the student is told when the answer comes from the phone instead
    /// of the server. `docs/PRIVACY.md` describes the fallback, so the app
    /// says so every time; it says nothing else. The owner's rule is "as
    /// simple as possible", and a status code, "couldn't verify your
    /// session" or "something went wrong building the request" is something a
    /// student cannot act on. The reason is not lost: `askTrace` logs the
    /// thrown error (`5x askStream threw`) and the empty-answer case
    /// (`6e stream ended with no text`) for whoever is reading the console.
    static let fallbackNotice = "answering from your phone."

    /// The one case that differs: a student who has used the day's questions
    /// can do something about it (wait until tomorrow), so it is named.
    static let quotaFallbackNotice = "daily limit reached. " + fallbackNotice

    /// Followed immediately by the on-device answer, never left standing
    /// alone. Rewritten from `ClaudeAssistantResponder.friendlyMessage(for:)`
    /// to drop every mention of an API key: there is no student-managed
    /// credential left to point at. Every error but the quota maps to the
    /// same text on purpose; the switch stays exhaustive (no `default`) so a
    /// new `BackendError` case has to be given a decision here.
    static func friendlyMessage(for error: BackendError) -> String {
        switch error {
        case .quotaExceeded:
            return quotaFallbackNotice
        case .notConfigured, .unauthorized, .http, .transport, .decoding:
            return fallbackNotice
        }
    }

    /// `client.askStream` only ever throws `BackendError`, but the `catch`
    /// in `run(...)` is typed `Error` (Swift has no `catch` clause that
    /// narrows to one concrete error type while still binding it), so this
    /// overload does the narrowing once instead of every call site
    /// repeating an `as?` and a fallback case.
    private static func friendlyMessage(for error: Error) -> String {
        guard let backendError = error as? BackendError else { return friendlyMessage(for: .transport) }
        return friendlyMessage(for: backendError)
    }

    /// One plain line appended after whatever text already rendered when
    /// the stream itself reports an `error` event (`backend/PROTOCOL.md`'s
    /// `data: {"type":"error",...}`) rather than ending in `done`: it says
    /// the answer stopped (or why, for the quota) and nothing more, in the
    /// same lower-case voice as `fallbackNotice`. No parentheses and no
    /// apology: the owner's rule is "as simple as possible". Keyed off
    /// `code`, not the free-text `message` the server sends: `message` is
    /// meant for logs, and echoing server-authored text straight to the
    /// transcript is exactly the kind of thing this Kit avoids doing with
    /// any text it didn't compose itself.
    static func midStreamErrorMessage(for code: String) -> String {
        switch code {
        case "quota_exceeded":
            return "\n\ndaily limit reached."
        default:
            return "\n\nanswer cut off."
        }
    }
}
