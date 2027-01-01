import Foundation
import LowHangingFruitKit

// Friends in your classes (docs/friends-ui/BUILD_SPEC_C.md, backend/PROTOCOL.md
// → Friends). The phone half that is not drawing: availability, the pass, and
// the actions the screens call.
//
// What the pass does, in order, foreground only and at most every ten minutes:
// ask the server whether this student is set up (`status`, once a launch), and
// stop quietly if not; once a day read the contacts (when allowed), hash each
// number and send the hashes in batches of 1,000 to `match`, otherwise just ask
// for `list`; for every candidate (someone who has the student as a contact and
// whom the student has as one) compare the name they typed with the contact
// cards and `confirm`, or keep a question for the student when the names
// disagree ("is this them?", answered on the Friends page); send the classes the student took when they
// changed; publish the snapshot and keep it in a file. Every failure is silent:
// friends is a small extra, never something the dashboard waits on or
// apologises for.
//
// What never leaves the phone: contact names (read for one comparison; the one
// kept is the saved name inside an unanswered question, in the friends file and
// nowhere else), raw phone numbers (only SHA-256 of the E.164 form), and the
// student's own grades, work or completions. Nothing here runs from a
// background wake: `friendsPass` refuses one, and the refresh files never name
// it (a test scans them).

/// How an action ended, for the screen to show one short line.
enum FriendsResult: Equatable {
    case ok
    case failed(FriendsError)

    var error: FriendsError? {
        if case .failed(let error) = self { return error }
        return nil
    }
}

extension AppState {
    nonisolated static let friendsLastFullMatchKey = "friendsLastFullMatchAtV1"
    /// Until when contacts are uploaded on the faster spacing (after setup or
    /// an invite), so a friend who joins because of this student shows up in
    /// minutes and not the next day.
    nonisolated static let friendsFastMatchUntilKey = "friendsFastMatchUntilV1"
    /// Saved contact names the student said yes to in "is this them?". Never
    /// sent anywhere; cleared with the rest of the friends state.
    nonisolated static let friendsConfirmedSavedNamesKey = "friendsConfirmedSavedNamesV1"
    var friendsConfirmedSavedNames: Set<String> {
        Set(friendsDefaults.stringArray(forKey: Self.friendsConfirmedSavedNamesKey) ?? [])
    }
    /// The next `list` after an upload checks whether the nudge survived it,
    /// and a nudge that did is ignored: see `FriendsPassRules.nudgeDecision`.
    nonisolated static let friendsNudgeSpentKey = "friendsNudgeSpentV1"
    nonisolated static let friendsPastSignatureKey = "friendsPastCoursesSignatureV1"
    /// Set once a profile may exist on the server, so a Canvas disconnect only
    /// makes a `leave` call for someone who ever used friends.
    nonisolated static let friendsEverUsedKey = "friendsEverUsedV1"

    // MARK: Availability

    /// The DEBUG launch argument that shows the screens on invented friends
    /// with the flag off. Honoured only with demo data.
    var friendsDemoArgument: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-LHFFriendsDemo")
        #else
        return false
        #endif
    }

    /// `-LHFFriendsLockedDemo`: with the two demo arguments, starts with the
    /// switch off and sample locked counts.
    var friendsLockedDemoArgument: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-LHFFriendsLockedDemo")
        #else
        return false
        #endif
    }

    /// Whether friends answers from invented data. The same as
    /// `isUsingFixtureData`, except in the DEBUG box (`FriendsBoxMode`), where
    /// the classes are demo data and friends is real.
    var friendsUsesFixtures: Bool {
        #if DEBUG
        if FriendsBoxMode.current != nil { return false }
        #endif
        return isUsingFixtureData
    }

    /// The live client, or the test's fake.
    var friendsAPI: (any FriendsAPI)? {
        if let friendsAPIOverride { return friendsAPIOverride }
        return BackendServices.client.map { LiveFriendsClient(client: $0) }
    }

    /// Whether friends exists on this install: the flag, a Penn install past
    /// onboarding and a backend client, or fixture data (the
    /// `degreeAdvisorAvailable` shape). Off for every ordinary state while the
    /// flag is false.
    var friendsAvailable: Bool {
        if let friendsAvailableOverrideForTesting { return friendsAvailableOverrideForTesting }
        #if DEBUG
        if FriendsBoxMode.current != nil { return friendsAPI != nil }
        #endif
        return FriendsPassRules.isAvailable(
            flag: FeatureFlags.friends,
            demoArgument: friendsDemoArgument,
            isFixtureData: isUsingFixtureData,
            isPenn: canvasInstallation.id == CanvasInstallation.penn.id,
            pastOnboarding: !needsOnboarding,
            hasBackend: friendsAPI != nil)
    }

    /// Canvas, for the name and the concluded courses.
    var friendsCanvas: any FriendsCanvasReading {
        if let friendsCanvasOverride { return friendsCanvasOverride }
        #if DEBUG
        if let box = FriendsBoxMode.current { return FriendsBoxCanvas(box: box) }
        #endif
        return LiveFriendsCanvasReader(baseURL: canvasBaseURL, host: canvasInstallation.host)
    }

    // MARK: Names

    /// The typed-name fallback: the first name the student typed in onboarding
    /// (`userName`), used only when Canvas gives no name and the caller passed
    /// none. "there" is the placeholder the greeting uses when nothing
    /// was typed. Split on the first space: one word is a first name with no
    /// last name, which `friendsSaveProfile` refuses, because the server wants
    /// both parts and the setup screen must ask for the rest.
    var friendsSuggestedName: (first: String, last: String) { Self.friendsSplitName(userName) }

    /// "Maya Chen" is ("Maya", "Chen"); "Maya" is ("Maya", ""); nothing, or the
    /// greeting's "there", is empty.
    nonisolated static func friendsSplitName(_ raw: String) -> (first: String, last: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "there" else { return ("", "") }
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        return (String(parts[0]), parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : "")
    }

    // MARK: Cache

    func loadFriendsCacheIfNeeded() {
        guard !friendsCacheLoaded else { return }
        friendsCacheLoaded = true
        guard friendsAvailable, !friendsUsesFixtures, friends.isEmpty else { return }
        let cached = friendsCache.load()
        // Not `isEmpty`: a dated snapshot with nobody in it means a pass has
        // already run, and dropping it made the first friend after a relaunch
        // look like a first fill, so the two-phone run never announced them.
        if cached != .empty { friends = cached }
    }

    private func publishFriends(_ snapshot: FriendsSnapshot, persist: Bool = true) {
        if snapshot != friends { friends = snapshot }
        if persist, !friendsUsesFixtures {
            friendsCache.save(snapshot)
            // The widget's "friends today" line follows the snapshot.
            publishWidgetSnapshot()
        }
    }

    /// Everything friends kept on this phone, gone: the file, the published
    /// state, the pass's small facts. Does not talk to the server.
    func clearFriendsLocally() {
        friendsGeneration += 1
        friendsCache.clear()
        clearFriendAvatars()
        friends = .empty
        friendsSetup = .empty
        friendsCacheLoaded = false
        lastFriendsPassAt = nil
        lastFriendsListAt = nil
        lastFriendsNudgePassAt = nil
        friendsIntroDismissed = false
        friendsDefaults.removeObject(forKey: FriendsIntro.dismissedKey)
        friendsAckedSettings = nil
        friendsDefaults.removeObject(forKey: Self.friendsLastFullMatchKey)
        friendsDefaults.removeObject(forKey: Self.friendsFastMatchUntilKey)
        friendsDefaults.removeObject(forKey: Self.friendsConfirmedSavedNamesKey)
        friendsDefaults.removeObject(forKey: Self.friendsNudgeSpentKey)
        friendsDefaults.removeObject(forKey: Self.friendsPastSignatureKey)
        friendsDefaults.removeObject(forKey: Self.friendsEverUsedKey)
        friendsDefaults.removeObject(forKey: FriendsJoined.announcedKey)
        friendsDefaults.removeObject(forKey: FriendsTapArrival.announcedKey)
        friendsTapAnnouncedMemory = []
        friendsTapHeldID = nil
        friendsAnsweringQuestions = []
        friendsInvitable = []
        friendsInvited = []
        friendsJoinedNotice = nil
        friendsJoinedToNotify = []
        friendsDefaults.removeObject(forKey: FriendsTermDigest.shownKey)
        friendsDefaults.removeObject(forKey: FriendsRegistrationPrompt.dismissedKey)
        friendsDigestNotice = nil
        // The widget drops its line with the data it came from.
        publishWidgetSnapshot()
    }

    /// The Canvas disconnect's half: leave on the server if a profile may
    /// exist, then forget. Ungated by the flag (a build with the flag off must
    /// still clean up after one that had it on).
    func leaveFriendsOnDisconnect() {
        let used = friendsDefaults.bool(forKey: Self.friendsEverUsedKey)
        if used, !friendsUsesFixtures, let api = friendsAPI {
            Task { _ = try? await api.leave() }
        }
        clearFriendsLocally()
    }

    // MARK: Contacts permission

    func refreshFriendsContactsPermission() {
        let allowed = friendsContacts.authorization == .authorized
        if friendsSetup.contactsAllowed != allowed { friendsSetup.contactsAllowed = allowed }
    }

    /// The setup step's "allow contacts". The only place the system prompt can
    /// appear. Then runs a full pass, so friends show at once.
    @discardableResult
    func friendsAllowContacts() async -> Bool {
        if friendsUsesFixtures {
            friendsSetup.contactsAllowed = true
            return true
        }
        if friendsContacts.authorization == .notDetermined { _ = await friendsContacts.requestAccess() }
        refreshFriendsContactsPermission()
        if friendsSetup.contactsAllowed { await friendsPass(force: true) }
        return friendsSetup.contactsAllowed
    }

    // MARK: The pass

    /// One quiet round. A no-op unless friends is available, in a background
    /// wake, inside the ten-minute throttle (unless forced), or while another
    /// pass runs. Fixture data publishes the sample friends and makes no
    /// request.
    /// Reads one `list` answer's nudge: news unless an earlier upload already
    /// failed to answer it. `checkingAfterUpload` is the one `list` made right
    /// after a nudge-driven upload.
    @discardableResult
    func friendsNudgeIsNews(_ nudge: Bool, checkingAfterUpload: Bool = false) -> Bool {
        let wasSpent = friendsDefaults.bool(forKey: Self.friendsNudgeSpentKey)
        let news = !checkingAfterUpload && FriendsPassRules.nudgeIsNews(nudge: nudge, spent: wasSpent)
        friendsDefaults.set(
            FriendsPassRules.nudgeSpent(after: nudge, wasSpent: wasSpent, checkingAfterUpload: checkingAfterUpload),
            forKey: Self.friendsNudgeSpentKey)
        return news
    }

    func friendsPass(force: Bool = false, nudgeDriven: Bool = false, now: Date = Date()) async {
        guard FriendsPassRules.shouldStart(
            available: friendsAvailable, isBackground: renewalContext == .background,
            isRunning: isFriendsPassRunning, lastRun: lastFriendsPassAt, now: now, force: force)
        else { return }
        isFriendsPassRunning = true
        lastFriendsPassAt = now
        defer { isFriendsPassRunning = false }

        if friendsUsesFixtures {
            applyFriendsFixture(now: now)
            return
        }
        guard let api = friendsAPI else { return }
        loadFriendsCacheIfNeeded()
        let generation = friendsGeneration
        let answersAtStart = friendsAnswerCount
        refreshFriendsContactsPermission()

        friendsIntroDismissed = friendsDefaults.bool(forKey: FriendsIntro.dismissedKey)

        // Where the student stands, once a launch.
        if !friendsSetup.loaded {
            guard let status = try? await api.status(), generation == friendsGeneration else { return }
            friendsSetup.apply(status)
            if status.verified {
                friendsDefaults.set(true, forKey: Self.friendsEverUsedKey)
                // `status` carries no hidden list, so it is asked for only
                // when the phone holds none or the switch no longer agrees:
                // the two-phone run showed a `settings` call on every launch.
                if let acked = friendsAckedSettings, acked.visible == status.visible {
                    friendsSetup.hiddenCourses = acked.hiddenCourses
                } else if let settings = try? await api.settings(visible: nil, hiddenCourses: nil),
                          generation == friendsGeneration {
                    friendsSetup.hiddenCourses = settings.hiddenCourses
                    friendsAckedSettings = settings
                }
            }
        }
        // Until verified, named, holding a number and visible, the server answers
        // the empty shape; there is nothing to do and nothing to say.
        guard friendsSetup.isActive else {
            // Finished setup with the switch off: the server answers counts
            // only (`locked`), which the cards and the page show as a hint.
            // Stamped with no date so the first fill after the switch goes on
            // is a first fill and announces nobody.
            if friendsSetup.isSwitchedOff, let list = try? await api.list(), generation == friendsGeneration,
               !list.locked.isEmpty || !friends.locked.isEmpty {
                publishFriends(FriendsSnapshot(candidates: [], friends: [], boops: [], updatedAt: nil, locked: list.locked))
            }
            return
        }

        var index: FriendsContactIndex?
        var list: FriendsList?
        var matchedHashes: [String: String] = [:]
        let lastFull = friendsDefaults.object(forKey: Self.friendsLastFullMatchKey) as? Double
        var fullDue = FriendsPassRules.fullMatchDue(
            lastFull: lastFull.map { Date(timeIntervalSince1970: $0) }, now: now, force: force,
            fastUntil: (friendsDefaults.object(forKey: Self.friendsFastMatchUntilKey) as? Double)
                .map { Date(timeIntervalSince1970: $0) })

        // A candidate the list shows cannot be decided from `list` alone: the
        // name check needs the hash this phone uploaded, which only a `match`
        // answer carries. Seen with two phones on the local rig (2026-12-30):
        // the later joiner sat as an undecided candidate until the next spaced
        // upload. A waiting candidate is therefore a reason to upload now.
        var uploadedForNudge = nudgeDriven
        if !fullDue, friendsSetup.contactsAllowed, let early = try? await api.list() {
            guard generation == friendsGeneration else { return }
            list = early
            // A nudge is the other half of the same run: the earlier joiner
            // has no candidate yet and would not upload for up to an hour.
            if friendsNudgeIsNews(early.nudge) { fullDue = true; uploadedForNudge = true }
            if FriendsPassRules.candidatesNeedUpload(early.candidates.map(\.id),
                                                     asked: Set(friends.questions.map(\.id))) {
                fullDue = true
            }
        }

        if friendsSetup.contactsAllowed, fullDue, let cards = try? await friendsContacts.readContacts() {
            let built = FriendsContactIndex(cards: cards)
            index = built
            var failed = false
            for batch in FriendsPassRules.batches(of: built.hashes) {
                do {
                    let answer = try await api.match(hashes: batch)
                    list = answer
                    // Each batch tags only the candidates whose number is in
                    // that batch, and the last answer is the one kept, so the
                    // tags of earlier batches are gathered as they arrive.
                    matchedHashes.merge(answer.candidateHashes) { _, new in new }
                } catch { failed = true; break }
                guard generation == friendsGeneration else { return }
            }
            if !failed { friendsDefaults.set(now.timeIntervalSince1970, forKey: Self.friendsLastFullMatchKey) }
        }
        if list == nil { list = try? await api.list() }
        // The check that keeps a one-sided contact from costing an upload on
        // every pass: if the nudge outlived the upload it caused, it is spent.
        if uploadedForNudge, let check = try? await api.list() {
            guard generation == friendsGeneration else { return }
            friendsNudgeIsNews(check.nudge, checkingAfterUpload: true)
            list = check
        }
        guard var current = list, generation == friendsGeneration else { return }
        lastFriendsListAt = now

        // The name check. The server tags a candidate found by this upload with
        // the uploaded hash that matched, so its name is compared with the
        // contact card(s) saved under that one number. Agreement confirms.
        // Disagreement asks the student: rejecting is permanent and silent, and
        // a friend saved as "Roomie" would never connect. A number whose cards
        // carry no name leaves nothing to ask with and is rejected. A candidate
        // with no tag (from `list`, or found by an earlier upload) is left
        // undecided: no confirm, no reject, no question.
        var asked: [FriendsNameQuestion] = []
        var agreed = Set<String>()
        if let index, !current.candidates.isEmpty {
            var decided = false
            for candidate in current.candidates {
                guard let hash = matchedHashes[candidate.id] else { continue }
                if index.hasCard(matching: candidate, hash: hash) {
                    agreed.insert(candidate.id)
                    try? await api.confirm(userId: candidate.id)
                } else if let saved = index.savedName(for: hash) {
                    asked.append(FriendsNameQuestion(id: candidate.id, firstName: candidate.firstName,
                                                     lastName: candidate.lastName, savedName: saved))
                    continue
                } else {
                    try? await api.reject(userId: candidate.id)
                }
                decided = true
                guard generation == friendsGeneration else { return }
            }
            if decided, let refreshed = try? await api.list() { current = refreshed }
        }
        // The student may have answered while this pass was out, and the list
        // in hand would then put the answered person back: ask again.
        if answersAtStart != friendsAnswerCount, let fresh = try? await api.list() { current = fresh }
        guard generation == friendsGeneration else { return }
        let previous = friends
        var next = FriendsSnapshot(list: current, at: now)
        // The list answer knows nothing of professors; keep what the last
        // `took` call found until this pass's call replaces it.
        next.tookWithProfessor = previous.tookWithProfessor
        next.questions = FriendsNameQuestion.carried(previous.questions, asked: asked, agreed: agreed,
                                                     candidates: current.candidates)
        let joinedThisPass = recordFriendsJoined(previous: previous, current: next)
        recordFriendsTermDigest(snapshot: next, now: now, joinedThisPass: joinedThisPass)
        publishFriends(next)

        await refreshFriendsProfessorLine(generation: generation)
        await uploadFriendsPastCoursesIfChanged(api: api, generation: generation, now: now)
    }

    /// Re-reads `list` and nothing else (no contacts, no `took`), so "tapped"
    /// does not sit on a phone until the next ten-minute pass after the friend
    /// has tapped back, as it did in the two-phone run. A friend who turns up
    /// here is announced here, or the next pass would find them already in the
    /// snapshot and never say so.
    func friendsRefreshTaps(minimumAge: TimeInterval = FriendsPassRules.lightRefreshSpacing,
                            now: Date = Date()) async {
        guard friendsAvailable, !friendsUsesFixtures, renewalContext != .background,
              friendsSetup.isActive, friends.updatedAt != nil, !isFriendsPassRunning,
              FriendsPassRules.lightRefreshDue(last: lastFriendsListAt, now: now, minimum: minimumAge),
              let api = friendsAPI else { return }
        lastFriendsListAt = now
        let generation = friendsGeneration
        let previous = friends
        guard let list = try? await api.list() else { return }
        // Anything that changed while the request was out (a tap, a block, a
        // pass, the switch) is newer than this answer.
        guard generation == friendsGeneration, friendsSetup.isActive, !isFriendsPassRunning,
              friends == previous else { return }
        var next = FriendsSnapshot(list: list, at: now)
        next.tookWithProfessor = previous.tookWithProfessor
        next.questions = FriendsNameQuestion.carried(previous.questions, candidates: list.candidates)
        // The app is in front, so the dashboard line is enough: no notification
        // is left queued for a later pass to post.
        if recordFriendsJoined(previous: previous, current: next) { friendsJoinedToNotify.removeLast() }
        publishFriends(next)
        // Someone who has this student's number joined (two-phone run): run a
        // whole pass now, past both spacings, so the upload goes.
        if friendsSetup.contactsAllowed,
           FriendsPassRules.nudgePassDue(nudge: friendsNudgeIsNews(list.nudge), last: lastFriendsNudgePassAt, now: now) {
            lastFriendsNudgePassAt = now
            await friendsPass(force: true, nudgeDriven: true, now: now)
        }
    }

    // MARK: "is this them?"

    /// The student's yes or no to a saved name that did not match. Yes confirms
    /// and re-reads the list, so a friend who was already waiting appears at
    /// once and is announced like any new one. No rejects, which the server
    /// keeps for good. A failed call leaves the row where it was.
    func friendsAnswerNameQuestion(_ id: String, yes: Bool) async -> FriendsResult {
        guard let question = friends.questions.first(where: { $0.id == id }),
              friendsAnsweringQuestions.insert(id).inserted else { return .ok }
        defer { friendsAnsweringQuestions.remove(id) }
        let generation = friendsGeneration
        if !friendsUsesFixtures {
            guard let api = friendsAPI else { return .failed(.offline) }
            do {
                if yes { try await api.confirm(userId: id) } else { try await api.reject(userId: id) }
            } catch {
                return .failed(FriendsError.map(error, call: .other))
            }
        }
        guard generation == friendsGeneration else { return .ok }
        friendsAnswerCount += 1
        // Remembered on the phone only, so this contact is not offered an
        // invite later: the saved name still does not match the friend's.
        if yes, !friendsUsesFixtures {
            friendsDefaults.set(Array(friendsConfirmedSavedNames.union([question.savedName])).sorted(),
                                forKey: Self.friendsConfirmedSavedNamesKey)
        }
        var next = friends
        next.questions.removeAll { $0.id == id }
        next.candidates.removeAll { $0.id == id }
        if yes, friendsUsesFixtures { next.friends.append(SampleData.friendsAnswered(question)) }
        publishFriends(next)
        if yes { await friendsRefreshTaps(minimumAge: 0) }
        return .ok
    }

    /// `-LHFFriendsAskDemo`: with the two demo arguments, one question on the
    /// sample friends, answered in memory.
    var friendsAskDemoArgument: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-LHFFriendsAskDemo")
        #else
        return false
        #endif
    }

    // MARK: Settings the server has acknowledged

    nonisolated static let friendsAckedSettingsKey = "friendsAckedSettingsV1"

    /// The switch and hidden list as the server last answered them. In the
    /// friends defaults and not the snapshot file, because turning the switch
    /// off clears that file and must not forget the hidden list.
    var friendsAckedSettings: FriendsSettings? {
        get {
            guard let stored = friendsDefaults.dictionary(forKey: Self.friendsAckedSettingsKey),
                  let visible = stored["visible"] as? Bool, let hidden = stored["hidden"] as? [String]
            else { return nil }
            return FriendsSettings(visible: visible, hiddenCourses: hidden)
        }
        set {
            guard let newValue else { return friendsDefaults.removeObject(forKey: Self.friendsAckedSettingsKey) }
            friendsDefaults.set(["visible": newValue.visible, "hidden": newValue.hiddenCourses] as [String: Any],
                                forKey: Self.friendsAckedSettingsKey)
        }
    }

    // MARK: The line for a student who has not set up

    func dismissFriendsIntro() {
        friendsDefaults.set(true, forKey: FriendsIntro.dismissedKey)
        friendsIntroDismissed = true
    }

    /// The classes taken before this term from the degree screen's history.
    /// Empty until a degree read has happened. One of the two sources of the
    /// upload; see `friendsAllPastCourses`.
    func friendsPastCourses(now: Date = Date()) -> [PastCourse] {
        #if DEBUG
        // The box's demo degree history is not this simulated student's: only
        // the classes named on the launch line count.
        if FriendsBoxMode.current != nil { return [] }
        #endif
        return PastCourses.extract(fromTimeline: degree.history, before: Term(date: now))
    }

    /// Degree history joined with Canvas's concluded courses, deduplicated by
    /// (code, term). A Canvas failure leaves the degree list as it was, with
    /// no sign of it.
    func friendsAllPastCourses(now: Date = Date()) async -> [PastCourse] {
        let fromDegree = friendsPastCourses(now: now)
        guard let sites = await friendsCanvas.concludedCourses() else { return fromDegree }
        let fromCanvas = PastCourses.extract(
            fromCanvas: sites.map { (descriptor: $0.descriptor, termCode: $0.termCode) },
            before: Term(date: now))
        return PastCourses.finalize(fromDegree + fromCanvas)
    }

    /// The opened card's "took this with your professor" data: ONE `took` call
    /// for the current class codes, cached with the snapshot. An empty answer
    /// (a failed call looks the same) keeps what was there.
    private func refreshFriendsProfessorLine(generation: Int) async {
        let codes = Array(Set(selectedCanvasCourseIDs().values.compactMap(FriendsCourseCode.normalize))).sorted()
        guard !codes.isEmpty else { return }
        let answer = await friendsWhoTook(codes: codes)
        guard !answer.isEmpty, generation == friendsGeneration else { return }
        var updated = friends
        updated.tookWithProfessor = friends.professorNames(from: answer)
        publishFriends(updated)
    }

    private func uploadFriendsPastCoursesIfChanged(api: any FriendsAPI, generation: Int, now: Date) async {
        // Only a visible student uploads, so only then is Canvas asked.
        guard friendsSetup.visible else { return }
        let courses = await friendsAllPastCourses(now: now)
        guard generation == friendsGeneration else { return }
        let signature = PastCourses.signature(courses)
        let stored = friendsDefaults.string(forKey: Self.friendsPastSignatureKey)
        guard signature != (stored ?? "") else { return }
        guard (try? await api.pastCourses(courses)) != nil, generation == friendsGeneration else { return }
        friendsDefaults.set(signature, forKey: Self.friendsPastSignatureKey)
    }

    private func applyFriendsFixture(now: Date) {
        if friends.friends.isEmpty && friends.candidates.isEmpty && friends.locked.isEmpty {
            if friendsLockedDemoArgument {
                friends = SampleData.friendsLockedSnapshot()
                friendsSetup = SampleData.friendsSetup(visible: false)
            } else {
                friends = SampleData.friendsSnapshot(now: now)
                friends.tookWithProfessor = friends.professorNames(from: SampleData.friendsTook(codes: ["CIS 1210"]))
                if friendsAskDemoArgument { SampleData.addFriendsQuestion(to: &friends) }
            }
        }
        if !friendsSetup.loaded { friendsSetup = SampleData.friendsSetup() }
        // `-LHFFriendsDigestDemo`: the term digest on the sample friends, shown
        // without writing the "shown" key so it returns on every launch.
        if friendsDigestDemoArgument, friendsDigestNotice == nil {
            let n = FriendsTermDigest.friendsInClasses(friends)
            if n > 0 { friendsDigestNotice = FriendsCopy.termDigest(n) }
        }
    }

    // MARK: Setup actions

    /// Mails a six-digit code to a Penn address.
    func friendsSendCode(email: String) async -> FriendsResult {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if friendsUsesFixtures { return .ok }
        guard let api = friendsAPI else { return .failed(.offline) }
        do {
            try await api.sendCode(email: address)
            // Setup has started, so the dashboard stops offering it.
            dismissFriendsIntro()
            return .ok
        } catch {
            return .failed(FriendsError.map(error, call: .send))
        }
    }

    /// Checks the code. On success the student is verified and the setup is
    /// re-read so the name and number state are the server's.
    func friendsCheckCode(email: String, code: String) async -> FriendsResult {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digits = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if friendsUsesFixtures {
            friendsSetup.verified = true
            friendsSetup.loaded = true
            return .ok
        }
        guard let api = friendsAPI else { return .failed(.offline) }
        do {
            try await api.checkCode(email: address, code: digits)
        } catch {
            return .failed(FriendsError.map(error, call: .check))
        }
        friendsDefaults.set(true, forKey: Self.friendsEverUsedKey)
        if let status = try? await api.status() {
            friendsSetup.apply(status)
        } else {
            friendsSetup.loaded = true
            friendsSetup.verified = true
        }
        refreshFriendsContactsPermission()
        return .ok
    }

    /// Saves the student's name (once; the server locks a change for thirty
    /// days) and a hash of their number. The name is the one Canvas shows when
    /// it can be read, else the one passed in (the setup screen asks for it),
    /// else the typed one the app holds (`friendsSuggestedName`); both a first
    /// and a last name are needed. A name the server already holds is not sent
    /// again. The name is never logged.
    func friendsSaveProfile(phone: String, firstName: String? = nil, lastName: String? = nil) async -> FriendsResult {
        guard let e164 = PhoneE164.normalize(phone) else { return .failed(.badNumber) }
        let suggested = friendsSuggestedName
        let canvasName = friendsUsesFixtures ? nil : await friendsCanvas.selfName()
        let first = (canvasName?.first ?? firstName ?? suggested.first).trimmingCharacters(in: .whitespacesAndNewlines)
        let last = (canvasName?.last ?? lastName ?? suggested.last).trimmingCharacters(in: .whitespacesAndNewlines)
        let held = (friendsSetup.firstName ?? "", friendsSetup.lastName ?? "")
        let serverHasName = !held.0.isEmpty && !held.1.isEmpty
        let sameAsHeld = held.0.caseInsensitiveCompare(first) == .orderedSame
            && held.1.caseInsensitiveCompare(last) == .orderedSame
        if !serverHasName, first.isEmpty || last.isEmpty { return .failed(.needsName) }
        let sendName = !(serverHasName && (sameAsHeld || first.isEmpty || last.isEmpty))

        if friendsUsesFixtures {
            friendsSetup.hasPhone = true
            return .ok
        }
        guard let api = friendsAPI else { return .failed(.offline) }
        do {
            try await api.saveProfile(firstName: sendName ? first : nil, lastName: sendName ? last : nil,
                                      phoneHash: PhoneE164.hash(e164), classYear: nil)
        } catch {
            return .failed(FriendsError.map(error, call: .profile(nameSent: sendName)))
        }
        friendsSetup.hasPhone = true
        if sendName { friendsSetup.firstName = first; friendsSetup.lastName = last }
        // A student who just joined is the likeliest to have friends joining
        // in the next days, so their contacts are uploaded on the fast spacing.
        friendsStartFastMatching()
        return .ok
    }

    /// "show me to my contacts". Turning it on runs a full pass; turning it off
    /// also forgets the friends on this phone (the server drops the classes).
    func friendsSetVisible(_ on: Bool) async -> FriendsResult {
        if friendsUsesFixtures {
            friendsSetup.visible = on
            // The locked demo: turning the switch on reveals the sample friends.
            if on, friends.friends.isEmpty, !friends.locked.isEmpty { friends = SampleData.friendsSnapshot() }
            return .ok
        }
        guard let api = friendsAPI else { return .failed(.offline) }
        let generation = friendsGeneration
        if friendsSetup.visible == on, friendsAckedSettings?.visible == on { return .ok }
        do {
            let answer = try await api.settings(visible: on, hiddenCourses: nil)
            guard generation == friendsGeneration else { return .ok }
            friendsAckedSettings = answer
            friendsSetup.visible = answer.visible
            friendsSetup.hiddenCourses = answer.hiddenCourses
        } catch {
            // The server may or may not have taken it: ask again next time.
            friendsAckedSettings = nil
            return .failed(FriendsError.map(error, call: .settings(visibleOn: on)))
        }
        if on {
            await friendsPass(force: true)
        } else {
            friendsCache.clear()
            clearFriendAvatars()
            friends = .empty
            friendsDefaults.removeObject(forKey: Self.friendsPastSignatureKey)
        }
        return .ok
    }

    /// "show me in this class" is the on side: `hidden: false`.
    func friendsSetHidden(code: String, hidden: Bool) async -> FriendsResult {
        guard let key = FriendsCourseCode.normalize(code) else { return .failed(.badRequest) }
        var codes = friendsSetup.hiddenCourses.filter { FriendsCourseCode.normalize($0) != key }
        if hidden { codes.append(key) }
        if friendsUsesFixtures {
            friendsSetup.hiddenCourses = codes
            return .ok
        }
        guard let api = friendsAPI else { return .failed(.offline) }
        if let acked = friendsAckedSettings, Set(acked.hiddenCourses) == Set(codes) {
            friendsSetup.hiddenCourses = codes
            return .ok
        }
        let generation = friendsGeneration
        do {
            let answer = try await api.settings(visible: nil, hiddenCourses: codes)
            guard generation == friendsGeneration else { return .ok }
            friendsSetup.hiddenCourses = answer.hiddenCourses
            friendsAckedSettings = answer
            return .ok
        } catch {
            friendsAckedSettings = nil
            return .failed(FriendsError.map(error, call: .settings(visibleOn: false)))
        }
    }

    // MARK: Reading

    /// Friends in a class now. From the server when it can be asked (by Canvas
    /// course id when known), else from the snapshot.
    func friendsInCourse(code: String, courseID: String? = nil) async -> [FriendsPerson] {
        let local = friends.friends(in: code).map(\.person)
        if friendsUsesFixtures { return local }
        guard let api = friendsAPI, friendsSetup.isActive else { return local }
        if let people = try? await api.course(courseId: courseID, code: courseID == nil ? FriendsCourseCode.normalize(code) : nil) {
            return people
        }
        return local
    }

    /// Who took and who is taking each of up to 60 codes.
    func friendsWhoTook(codes: [String]) async -> [FriendsTookCourse] {
        var seen = Set<String>()
        let normal = codes.compactMap(FriendsCourseCode.normalize).filter { seen.insert($0).inserted }
        guard !normal.isEmpty else { return [] }
        if friendsUsesFixtures { return SampleData.friendsTook(codes: normal) }
        guard let api = friendsAPI, friendsSetup.isActive else { return [] }
        return (try? await api.took(codes: Array(normal.prefix(60)))) ?? []
    }

    func friendDetail(id: String) async -> FriendsDetail? {
        if friendsUsesFixtures { return SampleData.friendsDetail(id: id) }
        guard let api = friendsAPI else { return nil }
        return try? await api.friend(userId: id)
    }

    /// The degree chat's "who took cis 2400?": answered here, from the server's
    /// `took` and the snapshot, with no model and nothing sent to the advisor.
    /// Nil when the question is not one of those.
    func friendsAnswer(to question: String) async -> FriendsQuestion.Answer? {
        guard friendsAvailable, let codes = FriendsQuestion.codes(in: question) else { return nil }
        let took = await friendsWhoTook(codes: codes)
        return FriendsQuestion.answer(codes: codes, took: took, snapshot: friends)
    }

    // MARK: Boops, blocks, reports

    /// One tap sends 👋; a long press picks another from the server's list.
    func boop(_ id: String, emoji: String = "👋") async -> FriendsResult {
        if !friendsUsesFixtures {
            guard let api = friendsAPI else { return .failed(.offline) }
            do { try await api.boop(userId: id, emoji: emoji) } catch {
                return .failed(FriendsError.map(error, call: .boop))
            }
        }
        var next = friends
        next.friends = next.friends.map { friend in
            guard friend.id == id else { return friend }
            return FriendsFriend(id: friend.id, firstName: friend.firstName, lastName: friend.lastName,
                                 classYear: friend.classYear, shared: friend.shared, boop: .waiting,
                                 avatar: friend.avatar)
        }
        // Replying answers the boop that was waiting.
        next.boops.removeAll { $0.from == id }
        publishFriends(next)
        return .ok
    }

    /// The dark bar was dismissed or answered: those boops are seen.
    func markBoopsSeen(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        var next = friends
        next.boops.removeAll { ids.contains($0.from) }
        publishFriends(next)
        guard !friendsUsesFixtures, let api = friendsAPI else { return }
        try? await api.boopsSeen(userIds: ids)
    }

    func block(_ id: String) async -> FriendsResult {
        if !friendsUsesFixtures {
            guard let api = friendsAPI else { return .failed(.offline) }
            do { try await api.block(userId: id) } catch { return .failed(FriendsError.map(error, call: .other)) }
        }
        dropFromSnapshot(id)
        return .ok
    }

    func friendsUnblock(_ id: String) async -> FriendsResult {
        if friendsUsesFixtures { return .ok }
        guard let api = friendsAPI else { return .failed(.offline) }
        do {
            try await api.unblock(userId: id)
            return .ok
        } catch {
            return .failed(FriendsError.map(error, call: .other))
        }
    }

    func friendsBlocked() async -> [FriendsPerson] {
        if friendsUsesFixtures { return [] }
        guard let api = friendsAPI else { return [] }
        return (try? await api.blocks()) ?? []
    }

    /// Reporting also blocks, on the server; the phone drops the person too.
    func report(_ id: String, reason: FriendsReportReason, note: String? = nil) async -> FriendsResult {
        if !friendsUsesFixtures {
            guard let api = friendsAPI else { return .failed(.offline) }
            let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                try await api.report(userId: id, reason: reason, note: (trimmed?.isEmpty ?? true) ? nil : String(trimmed!.prefix(500)))
            } catch {
                return .failed(FriendsError.map(error, call: .other))
            }
        }
        dropFromSnapshot(id)
        return .ok
    }

    private func dropFromSnapshot(_ id: String) {
        var next = friends
        next.friends.removeAll { $0.id == id }
        next.candidates.removeAll { $0.id == id }
        next.questions.removeAll { $0.id == id }
        next.boops.removeAll { $0.from == id }
        publishFriends(next)
    }

    // MARK: Leaving

    /// "leave friends": the server deletes the profile and every row about it,
    /// and the phone forgets the cache and the setup. If the server cannot be
    /// reached the phone does not pretend: it stays as it was.
    func leaveFriends() async -> FriendsResult {
        if !friendsUsesFixtures {
            guard let api = friendsAPI else { return .failed(.offline) }
            do { try await api.leave() } catch { return .failed(FriendsError.map(error, call: .other)) }
        }
        clearFriendsLocally()
        return .ok
    }
}
