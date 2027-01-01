import Foundation
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

/// "is this them?": a name that disagrees asks the student where it used to
/// reject, and the saved name that makes the question never leaves the phone.
@Suite("Friends: ask the student", .serialized)
@MainActor
struct FriendsAskTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private static let ben = FriendsPerson(id: "u-ben", firstName: "Ben", lastName: "Carter")
    private static let friend = FriendsFriend(id: "u-ben", firstName: "Ben", lastName: "Carter",
                                              shared: [FriendsSharedClass(code: "CIS 1210")])
    private static let cards = [ContactCard(givenName: "Roomie", familyName: "", phoneNumbers: ["2155550101"])]
    private static let tags = ["u-ben": PhoneE164.hashOfRaw("2155550101")!]
    private static let candidate = FriendsList(candidates: [ben], friends: [], boops: [])

    private func makeAPI(failing: Set<String> = []) -> FakeFriendsAPI {
        FakeFriendsAPI(match: FriendsList(candidates: [Self.ben], friends: [], boops: [], candidateHashes: Self.tags),
                       list: Self.candidate, failing: failing)
    }

    private func makeState(api: FakeFriendsAPI, cards: [ContactCard] = FriendsAskTests.cards,
                           dir: URL? = nil, suite: String = "FriendsAskTests.\(UUID().uuidString)",
                           fixture: Bool = false) throws -> (AppState, URL) {
        let defaults = UserDefaults(suiteName: suite)!
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(fixture)
        let directory = dir
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("friends-ask-\(UUID().uuidString)")
        state.friendsAvailableOverrideForTesting = true
        state.friendsAPIOverride = api
        state.friendsContacts = FakeContacts(cards: cards)
        state.friendsCanvasOverride = FakeFriendsCanvas()
        state.friendsDefaults = defaults
        state.friendsCache = FriendsCache(directory: directory)
        return (state, directory)
    }

    @Test("a name that disagrees asks, and neither confirms nor rejects")
    func mismatchAsks() async throws {
        let api = makeAPI()
        let (state, dir) = try makeState(api: api)
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        #expect(api.count("confirm") == 0 && api.count("reject") == 0)
        #expect(state.friends.questions == [FriendsNameQuestion(id: "u-ben", firstName: "Ben", lastName: "Carter",
                                                                savedName: "Roomie")])
    }

    @Test("yes confirms, the friend appears and is announced, and the question is gone")
    func yes() async throws {
        let api = makeAPI()
        api.afterDecision = FriendsList(candidates: [], friends: [Self.friend], boops: [])
        let (state, dir) = try makeState(api: api)
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        #expect(await state.friendsAnswerNameQuestion("u-ben", yes: true) == .ok)
        #expect(api.count("confirm") == 1 && api.count("reject") == 0)
        #expect(state.friends.questions.isEmpty)
        #expect(state.friends.friends.map(\.id) == ["u-ben"])
        #expect(state.friendsJoinedNotice?.id == "u-ben")
    }

    @Test("no rejects, and the question never returns on the next pass")
    func no() async throws {
        let api = makeAPI()
        api.afterDecision = .empty
        let (state, dir) = try makeState(api: api)
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        #expect(await state.friendsAnswerNameQuestion("u-ben", yes: false) == .ok)
        #expect(api.count("reject") == 1 && api.count("confirm") == 0)
        #expect(state.friends.questions.isEmpty)
        await state.friendsPass(force: true, now: now.addingTimeInterval(4_000))
        #expect(state.friends.questions.isEmpty && state.friends.candidates.isEmpty)
        #expect(api.count("reject") == 1)
    }

    @Test("a failed answer leaves the row")
    func failedAnswer() async throws {
        let api = makeAPI(failing: ["confirm", "reject"])
        let (state, dir) = try makeState(api: api)
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        #expect(await state.friendsAnswerNameQuestion("u-ben", yes: true) == .failed(.offline))
        #expect(await state.friendsAnswerNameQuestion("u-ben", yes: false) == .failed(.offline))
        #expect(state.friends.questions.map(\.id) == ["u-ben"])
    }

    @Test("a waiting question does not make the next pass upload the address book, and survives it")
    func waitingDoesNotUpload() async throws {
        let api = makeAPI()
        let (state, dir) = try makeState(api: api)
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        await state.friendsPass(now: now.addingTimeInterval(700))
        #expect(api.count("match") == 1)
        #expect(state.friends.questions.map(\.id) == ["u-ben"])
    }

    @Test("questions survive a rebuilt AppState, and leaving or disconnecting clears them")
    func persisted() async throws {
        let suite = "FriendsAskTests.\(UUID().uuidString)"
        let api = makeAPI()
        let (state, dir) = try makeState(api: api, suite: suite)
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        let (again, _) = try makeState(api: api, dir: dir, suite: suite)
        again.loadFriendsCacheIfNeeded()
        #expect(again.friends.questions.map(\.savedName) == ["Roomie"])
        again.clearFriendsLocally()
        #expect(again.friends.questions.isEmpty && FriendsCache(directory: dir).load().questions.isEmpty)
    }

    @Test("the saved name is in no request body and in nothing the widget is given")
    func savedNameStaysHome() async throws {
        let api = makeAPI()
        api.afterDecision = FriendsList(candidates: [], friends: [Self.friend], boops: [])
        let (state, dir) = try makeState(api: api)
        defer { try? FileManager.default.removeItem(at: dir) }
        await state.friendsPass(now: now)
        _ = await state.friendsAnswerNameQuestion("u-ben", yes: true)
        #expect(api.count("confirm") == 1)
        for body in api.allBodies { #expect(!body.lowercased().contains("roomie"), "\(body)") }
        let widget = WidgetSnapshot(items: [], generatedAt: now, friendsToday: state.widgetFriendsToday(now: now))
        let encoded = String(decoding: try JSONEncoder().encode(widget), as: UTF8.self)
        #expect(!encoded.lowercased().contains("roomie"))

        // The shape behind it: only the question, the pass that makes it and
        // the screens that draw it ever name the field.
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var naming = Set<String>()
        for case let url as URL in files.allObjects where url.pathExtension == "swift" {
            if try String(contentsOf: url, encoding: .utf8).contains("savedName") { naming.insert(url.lastPathComponent) }
        }
        #expect(naming == ["FriendsState.swift", "AppState+Friends.swift", "FriendsPage.swift",
                           "SampleData+Friends.swift",
                           // Reads it to keep such a contact out of the invite
                           // list, which is built and kept on the phone.
                           "AppState+FriendsInvite.swift"])
    }

    @Test("the page shows three at a time and the rest wait")
    func threeShown() throws {
        #expect(FriendsNameQuestion.shownCap == 3)
        let page = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/LowHangingFruitUI/FriendsPage.swift")
        #expect(try String(contentsOf: page, encoding: .utf8)
            .contains("questions.prefix(FriendsNameQuestion.shownCap)"))
        #expect(FriendsCopy.nameQuestion(saved: "Roomie", first: "Ben", last: "Carter") == "\"Roomie\" · Ben Carter")
    }

    @Test("carried questions keep their order, and drop when the candidate goes or the name agrees")
    func carried() {
        func q(_ id: String, _ saved: String) -> FriendsNameQuestion {
            FriendsNameQuestion(id: id, firstName: id, lastName: "", savedName: saved)
        }
        func p(_ id: String) -> FriendsPerson { FriendsPerson(id: id, firstName: id, lastName: "") }
        let old = [q("a", "1"), q("b", "2")]
        let next = FriendsNameQuestion.carried(old, asked: [q("c", "3"), q("a", "4")], candidates: [p("a"), p("b"), p("c")])
        #expect(next.map(\.id) == ["a", "b", "c"] && next.map(\.savedName) == ["4", "2", "3"])
        #expect(FriendsNameQuestion.carried(old, candidates: [p("b")]).map(\.id) == ["b"])
        #expect(FriendsNameQuestion.carried(old, agreed: ["a"], candidates: [p("a"), p("b")]).map(\.id) == ["b"])
    }

    @Test("in the demo the question is answered in memory, with no request")
    func demo() async throws {
        let api = makeAPI()
        let (state, dir) = try makeState(api: api, fixture: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var snapshot = SampleData.friendsSnapshot(now: now)
        SampleData.addFriendsQuestion(to: &snapshot)
        state.friends = snapshot
        #expect(await state.friendsAnswerNameQuestion("demo-ben", yes: true) == .ok)
        #expect(state.friends.questions.isEmpty && state.friends.friend(id: "demo-ben") != nil)
        #expect(api.allActions.isEmpty)
    }
}
