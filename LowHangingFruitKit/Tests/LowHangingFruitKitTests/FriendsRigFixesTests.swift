import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// What the two-simulator run against a local server turned up.

@Suite("Friends: rules from the two-phone run")
struct FriendsRigRuleTests {
    @Test("full height for the setup steps only, not for the locked view or a finished setup")
    func height() {
        #expect(ClassSheet.fullHeight(needsSetup: true, showsLocked: false))
        #expect(!ClassSheet.fullHeight(needsSetup: true, showsLocked: true))
        #expect(!ClassSheet.fullHeight(needsSetup: false, showsLocked: false))
    }

    @Test("the light refresh waits out its spacing")
    func spacing() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func due(_ ago: TimeInterval?, _ minimum: TimeInterval) -> Bool {
            FriendsPassRules.lightRefreshDue(last: ago.map { now.addingTimeInterval(-$0) }, now: now, minimum: minimum)
        }
        #expect(due(nil, 20))
        #expect(!due(19, 20))
        #expect(due(20, 20))
        #expect(!due(59, FriendsPassRules.foregroundRefreshSpacing))
        #expect(due(60, FriendsPassRules.foregroundRefreshSpacing))
        #expect(due(-5, 20))
    }

    @Test("the intro line shows only to a student known not to have started, and never beside another line")
    func intro() {
        func show(available: Bool = true, loaded: Bool = true, verified: Bool = false,
                  dismissed: Bool = false, other: Bool = false) -> Bool {
            FriendsIntro.shouldShow(available: available, setupLoaded: loaded, verified: verified,
                                    dismissed: dismissed, otherLine: other)
        }
        #expect(show())
        #expect(!show(available: false))
        #expect(!show(loaded: false))
        #expect(!show(verified: true))
        #expect(!show(dismissed: true))
        #expect(!show(other: true))
        #expect(FriendsCopy.seeWhosInYourClasses == "see who's in your classes")
    }
}

@MainActor
@Suite("Friends: the pass after the two-phone run", .serialized)
struct FriendsRigPassTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)

    private func defaults() -> UserDefaults {
        let suite = "FriendsRigTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("friends-rig-\(UUID().uuidString)")
    }

    private func makeState(api: FakeFriendsAPI, defaults: UserDefaults? = nil, dir: URL? = nil) throws -> AppState {
        let defaults = defaults ?? self.defaults()
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(false)
        state.friendsAvailableOverrideForTesting = true
        state.friendsAPIOverride = api
        state.friendsContacts = FakeContacts(authorization: .denied)
        state.friendsCanvasOverride = FakeFriendsCanvas()
        state.friendsDefaults = defaults
        state.friendsCache = FriendsCache(directory: dir ?? directory())
        state.friendAvatarCache = FriendAvatarCache(directory: directory())
        return state
    }

    private func friend(_ id: String, _ name: String, boop: FriendsBoopState = .canSend) -> FriendsFriend {
        FriendsFriend(id: id, firstName: name, lastName: "Z",
                      shared: [FriendsSharedClass(code: "CIS 1210")], boop: boop)
    }

    private func list(_ friends: [FriendsFriend]) -> FriendsList {
        FriendsList(candidates: [], friends: friends, boops: [])
    }

    private func picture() -> Data {
        let context = CGContext(data: nil, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return out as Data
    }

    @Test("a second use of a photo while one is uploading sends nothing")
    func oneUpload() async throws {
        let api = FakeFriendsAPI()
        let state = try makeState(api: api)
        let data = picture()
        api.duringAvatarSet = { _ = await state.friendsSetAvatar(data) }
        #expect(await state.friendsSetAvatar(data) == .ok)
        #expect(api.count("avatar_set") == 1)
        // The next photo, after the first is done, goes as usual.
        api.duringAvatarSet = nil
        #expect(await state.friendsSetAvatar(data) == .ok)
        #expect(api.count("avatar_set") == 2)
    }

    @Test("the light refresh asks list only, at most every 20 seconds, and updates the tap state")
    func lightRefresh() async throws {
        let state = try makeState(api: FakeFriendsAPI(list: list([friend("a", "Maya", boop: .waiting)])))
        await state.friendsPass(force: true, now: now)
        #expect(state.friends.friend(id: "a")?.boop == .waiting)

        let api = FakeFriendsAPI(list: list([friend("a", "Maya", boop: .canReply)]))
        state.friendsAPIOverride = api
        await state.friendsRefreshTaps(now: now.addingTimeInterval(19))
        #expect(api.allActions.isEmpty)
        await state.friendsRefreshTaps(now: now.addingTimeInterval(20))
        #expect(api.allActions == ["list"])
        #expect(state.friends.friend(id: "a")?.boop == .canReply)
        await state.friendsRefreshTaps(minimumAge: FriendsPassRules.foregroundRefreshSpacing,
                                       now: now.addingTimeInterval(79))
        #expect(api.allActions == ["list"])
    }

    @Test("a friend first seen by the light refresh is still announced")
    func lightRefreshAnnounces() async throws {
        let state = try makeState(api: FakeFriendsAPI())
        await state.friendsPass(force: true, now: now)
        state.friendsAPIOverride = FakeFriendsAPI(list: list([friend("b", "Ben")]))
        await state.friendsRefreshTaps(now: now.addingTimeInterval(30))
        #expect(state.friendsJoinedNotice?.id == "b")
        #expect(state.friendsJoinedToNotify.isEmpty)
    }

    @Test("demo data makes no light refresh request")
    func lightRefreshInDemo() async throws {
        let api = FakeFriendsAPI()
        let state = try makeState(api: api)
        state.forceFixtureDataForTesting(true)
        await state.friendsPass(force: true, now: now)
        await state.friendsRefreshTaps(now: now.addingTimeInterval(100))
        #expect(api.allActions.isEmpty)
    }

    @Test("the first friend after an earlier empty snapshot is announced, across a relaunch too")
    func firstFriend() async throws {
        let defaults = defaults()
        let dir = directory()
        let empty = try makeState(api: FakeFriendsAPI(), defaults: defaults, dir: dir)
        await empty.friendsPass(force: true, now: now)
        #expect(empty.friendsJoinedNotice == nil)

        let relaunched = try makeState(api: FakeFriendsAPI(list: list([friend("b", "Ben")])),
                                       defaults: defaults, dir: dir)
        await relaunched.friendsPass(force: true, now: now.addingTimeInterval(700))
        #expect(relaunched.friendsJoinedNotice?.text == "ben joined \u{00B7} in 1 of your classes")
    }

    @Test("settings is asked once, then only when something differs")
    func settingsOnce() async throws {
        let defaults = defaults()
        let first = FakeFriendsAPI()
        let state = try makeState(api: first, defaults: defaults)
        await state.friendsPass(force: true, now: now)
        #expect(first.count("settings") == 1)

        let second = FakeFriendsAPI()
        let relaunched = try makeState(api: second, defaults: defaults)
        await relaunched.friendsPass(force: true, now: now)
        #expect(second.count("settings") == 0)
        #expect(await relaunched.friendsSetVisible(true) == .ok)
        #expect(await relaunched.friendsSetHidden(code: "CIS 1210", hidden: false) == .ok)
        #expect(second.count("settings") == 0)
        #expect(await relaunched.friendsSetHidden(code: "CIS 1210", hidden: true) == .ok)
        #expect(second.count("settings") == 1)

        // The server's switch no longer matches what was acknowledged.
        let third = FakeFriendsAPI(status: FriendsStatus(verified: true, firstName: "S", lastName: "R",
                                                         hasPhone: true, visible: false))
        await (try makeState(api: third, defaults: defaults)).friendsPass(force: true, now: now)
        #expect(third.count("settings") == 1)

        relaunched.clearFriendsLocally()
        #expect(relaunched.friendsAckedSettings == nil)
    }

    @Test("dismissing the intro line is remembered until friends is cleared")
    func introDismissed() async throws {
        let defaults = defaults()
        let state = try makeState(api: FakeFriendsAPI(status: FriendsStatus(verified: false)), defaults: defaults)
        state.dismissFriendsIntro()
        state.friendsIntroDismissed = false
        await state.friendsPass(force: true, now: now)
        #expect(state.friendsIntroDismissed)
        state.clearFriendsLocally()
        #expect(!state.friendsIntroDismissed)
        #expect(!defaults.bool(forKey: FriendsIntro.dismissedKey))
    }
}

@MainActor
@Suite("Friends: the server's nudge", .serialized)
struct FriendsNudgeTests {
    private let now = Date(timeIntervalSince1970: 2_000_000_000)
    private let nudged = FriendsList(candidates: [], friends: [], boops: [], nudge: true)

    private func makeState(api: FakeFriendsAPI) throws -> AppState {
        let suite = "FriendsNudgeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(false)
        state.friendsAvailableOverrideForTesting = true
        state.friendsAPIOverride = api
        state.friendsContacts = FakeContacts(cards: [
            ContactCard(givenName: "Ben", familyName: "Z", phoneNumbers: ["+1 215 555 0100"]),
        ])
        state.friendsCanvasOverride = FakeFriendsCanvas()
        state.friendsDefaults = defaults
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("friends-nudge-\(UUID().uuidString)")
        state.friendsCache = FriendsCache(directory: dir)
        state.friendAvatarCache = FriendAvatarCache(directory: dir)
        return state
    }

    @Test("nudge decodes, and anything else reads as false")
    func decode() throws {
        func nudge(_ json: String) throws -> Bool {
            try JSONDecoder().decode(FriendsList.self, from: Data(json.utf8)).nudge
        }
        #expect(try nudge(#"{"nudge":true}"#))
        #expect(!(try nudge("{}")))
        #expect(!(try nudge(#"{"nudge":"yes"}"#)))
    }

    @Test("a nudged pass is due at most once per five minutes")
    func rule() {
        func due(_ nudge: Bool, _ ago: TimeInterval?) -> Bool {
            FriendsPassRules.nudgePassDue(nudge: nudge, last: ago.map { now.addingTimeInterval(-$0) }, now: now)
        }
        #expect(due(true, nil))
        #expect(!due(false, nil))
        #expect(!due(true, 299))
        #expect(due(true, 300))
    }

    @Test("a nudge on the pass's list makes it upload inside the spacing")
    func passUploads() async throws {
        let state = try makeState(api: FakeFriendsAPI())
        await state.friendsPass(force: true, now: now)
        let api = FakeFriendsAPI(list: nudged)
        state.friendsAPIOverride = api
        await state.friendsPass(now: now.addingTimeInterval(700))
        #expect(api.count("match") == 1)
    }

    @Test("a nudge on the light refresh runs one uploading pass; a nudge that outlives it is spent")
    func lightRefreshUploads() async throws {
        let state = try makeState(api: FakeFriendsAPI())
        await state.friendsPass(force: true, now: now)
        let api = FakeFriendsAPI(list: nudged)
        state.friendsAPIOverride = api
        await state.friendsRefreshTaps(now: now.addingTimeInterval(30))
        #expect(api.count("match") == 1)
        await state.friendsRefreshTaps(now: now.addingTimeInterval(60))
        #expect(api.count("match") == 1)
        // The fake keeps nudging after the upload, which is what a contact
        // who has this number while this phone lacks theirs looks like: the
        // upload could not answer it, so it must not cause another one.
        await state.friendsRefreshTaps(now: now.addingTimeInterval(330))
        #expect(api.count("match") == 1)
        // Once a list comes back without the nudge, the next nudge is news.
        let quiet = FakeFriendsAPI()
        state.friendsAPIOverride = quiet
        await state.friendsRefreshTaps(now: now.addingTimeInterval(700))
        let again = FakeFriendsAPI(list: nudged)
        state.friendsAPIOverride = again
        await state.friendsRefreshTaps(now: now.addingTimeInterval(1_100))
        #expect(again.count("match") == 1)
    }
}
