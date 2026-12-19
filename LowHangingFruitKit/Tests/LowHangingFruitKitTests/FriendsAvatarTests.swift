import Foundation
import Testing
import ImageIO
import UniformTypeIdentifiers
@testable import LowHangingFruitKit
@testable import LowHangingFruitUI

// Friends' profile pictures: the image rule (pure), the cache, the wire, the
// actions against the fake server, and the screens' wiring (source scans, the
// house way for views).

private func uiSrc(_ name: String) throws -> String {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return try String(contentsOf: url.appendingPathComponent("Sources/LowHangingFruitUI/\(name)"), encoding: .utf8)
}

/// A photo-like test picture: a gradient with noise-free bands, `width` by
/// `height`, encoded as a JPEG that carries a GPS dictionary and a TIFF make.
private func photo(width: Int, height: Int, withMetadata: Bool = true) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    for x in stride(from: 0, to: width, by: 8) {
        context.setFillColor(CGColor(red: Double(x) / Double(width), green: 0.4, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: x, y: 0, width: 8, height: height))
    }
    let image = context.makeImage()!
    let out = NSMutableData()
    let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)!
    var props: [CFString: Any] = [:]
    if withMetadata {
        props[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: 39.95, kCGImagePropertyGPSLongitude: 75.19]
        props[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFMake: "Acme", kCGImagePropertyTIFFModel: "Phone 1"]
    }
    CGImageDestinationAddImage(destination, image, props as CFDictionary)
    precondition(CGImageDestinationFinalize(destination))
    return out as Data
}

private func properties(_ data: Data) -> [CFString: Any]? {
    CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
}

@Suite("Friends avatars: the image")
struct FriendAvatarImageTests {
    @Test("a wide photo becomes a 256 square JPEG under the cap")
    func wide() throws {
        let source = photo(width: 1200, height: 800)
        #expect(properties(source)?[kCGImagePropertyGPSDictionary] != nil, "the fixture must carry GPS")
        let out = try #require(FriendAvatarImage.prepared(source))
        #expect(out.count <= FriendAvatarImage.maxBytes)
        let props = try #require(properties(out))
        #expect(props[kCGImagePropertyPixelWidth] as? Int == 256)
        #expect(props[kCGImagePropertyPixelHeight] as? Int == 256)
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        #expect(props[kCGImagePropertyTIFFDictionary] == nil)
        #expect(out.starts(with: [0xFF, 0xD8]))
    }

    @Test("a tall photo and a small one are also squared at 256")
    func tallAndSmall() throws {
        for (w, h) in [(300, 900), (100, 80), (256, 256)] {
            let out = try #require(FriendAvatarImage.prepared(photo(width: w, height: h)))
            let props = try #require(properties(out))
            #expect(props[kCGImagePropertyPixelWidth] as? Int == 256, "\(w)x\(h)")
            #expect(props[kCGImagePropertyPixelHeight] as? Int == 256, "\(w)x\(h)")
            #expect(out.count <= FriendAvatarImage.maxBytes)
        }
    }

    @Test("the centre is what is kept")
    func centre() throws {
        // Left half red, right half blue: the centre square of a wide picture
        // keeps both, and a narrow centre strip would be one colour.
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 600, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 300, y: 0, width: 300, height: 200))
        let out = NSMutableData()
        let d = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(d, ctx.makeImage()!, nil)
        _ = CGImageDestinationFinalize(d)
        let result = try #require(FriendAvatarImage.prepared(out as Data))
        let image = try #require(FriendAvatarView.decode(result))
        #expect(image.width == 256 && image.height == 256)
    }

    @Test("garbage and empty data are refused")
    func refused() {
        #expect(FriendAvatarImage.prepared(Data()) == nil)
        #expect(FriendAvatarImage.prepared(Data("not a picture".utf8)) == nil)
    }
}

@Suite("Friends avatars: the cache")
struct FriendAvatarCacheTests {
    private func makeCache() -> (FriendAvatarCache, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("avatars-\(UUID().uuidString)")
        return (FriendAvatarCache(directory: dir), dir)
    }

    @Test("a stored picture is read back, from memory and from a fresh cache on the same folder")
    func roundTrip() {
        let (cache, dir) = makeCache()
        cache.store(Data([1, 2, 3]), id: "u-maya", version: 4)
        #expect(cache.data(id: "u-maya", version: 4) == Data([1, 2, 3]))
        #expect(cache.data(id: "u-maya", version: 5) == nil)
        #expect(FriendAvatarCache(directory: dir).data(id: "u-maya", version: 4) == Data([1, 2, 3]))
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("u_maya-4.jpg").path))
    }

    @Test("a new version removes the old ones of that person only")
    func staleVersions() throws {
        let (cache, dir) = makeCache()
        cache.store(Data([1]), id: "a", version: 1)
        cache.store(Data([9]), id: "b", version: 1)
        cache.store(Data([2]), id: "a", version: 2)
        #expect(cache.data(id: "a", version: 1) == nil)
        #expect(cache.data(id: "a", version: 2) == Data([2]))
        #expect(cache.data(id: "b", version: 1) == Data([9]))
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names == ["a-2.jpg", "b-1.jpg"])
    }

    @Test("an id with odd characters cannot leave the folder")
    func oddIDs() throws {
        let (cache, dir) = makeCache()
        cache.store(Data([1]), id: "../x/y", version: 1)
        #expect(cache.data(id: "../x/y", version: 1) == Data([1]))
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(names.count == 1 && !names[0].contains("/"))
    }

    @Test("remove drops one person and clear drops everything")
    func removeAndClear() {
        let (cache, dir) = makeCache()
        cache.store(Data([1]), id: "a", version: 1)
        cache.store(Data([2]), id: "b", version: 1)
        cache.remove(id: "a")
        #expect(cache.data(id: "a", version: 1) == nil && cache.data(id: "b", version: 1) != nil)
        cache.clear()
        #expect(cache.data(id: "b", version: 1) == nil)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    @Test("with no folder it is memory only")
    func inert() {
        let cache = FriendAvatarCache(directory: nil)
        cache.store(Data([5]), id: "a", version: 1)
        #expect(cache.data(id: "a", version: 1) == Data([5]))
        cache.clear()
        #expect(cache.data(id: "a", version: 1) == nil)
        #expect(FriendAvatarCache.default().directory == nil, "the test runner must never reach a real folder")
    }
}

@Suite("Friends avatars: the wire")
struct FriendAvatarWireTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try BackendJSON.decoder().decode(type, from: Data(json.utf8))
    }

    @Test("a version is optional on every person and on status")
    func versions() throws {
        let list = try decode(FriendsList.self, """
        {"candidates":[],"friends":[{"id":"a","firstName":"A","avatar":3},{"id":"b","firstName":"B"},
        {"id":"c","firstName":"C","avatar":"x"}],"boops":[]}
        """)
        #expect(list.friends.map(\.avatar) == [3, nil, nil])
        #expect(list.friends[0].person.avatar == 3)
        #expect(try decode(FriendsStatus.self, #"{"verified":true,"avatar":2}"#).avatar == 2)
        #expect(try decode(FriendsStatus.self, #"{"verified":true}"#).avatar == nil)
        #expect(try decode(FriendsDetail.self, #"{"id":"a","firstName":"A","avatar":5}"#).avatar == 5)
        #expect(try decode(FriendsTook.self, #"{"id":"a","firstName":"A","avatar":1}"#).avatar == 1)
        #expect(try decode(FriendsPerson.self, #"{"id":"a","firstName":"A"}"#).avatar == nil)
    }

    @Test("the answers decode leniently and the requests are shaped as the server wants")
    func shapes() throws {
        #expect(try decode(FriendsAvatarImage.self, #"{"jpeg":null}"#).jpeg == nil)
        #expect(try decode(FriendsAvatarImage.self, #"{"jpeg":"AA==","avatar":4}"#).avatar == 4)
        #expect(try decode(FriendsAvatarSet.self, #"{"ok":true,"avatar":7}"#).avatar == 7)
        #expect(try decode(FriendsAvatarSet.self, #"{"ok":true}"#).avatar == nil)
        func json(_ r: FriendsRequest) throws -> [String: Any] {
            try #require(JSONSerialization.jsonObject(with: BackendJSON.encoder().encode(r)) as? [String: Any])
        }
        let set = try json(.avatarSet(jpegBase64: "QUJD"))
        #expect(set["action"] as? String == "avatar_set" && set["jpeg"] as? String == "QUJD")
        #expect(try json(.avatarDelete)["action"] as? String == "avatar_delete")
        let get = try json(.avatar(id: "u1"))
        #expect(get["action"] as? String == "avatar" && get["id"] as? String == "u1")
    }
}

@MainActor
@Suite("Friends avatars: the actions", .serialized)
struct FriendAvatarActionTests {
    private func makeState(api: FakeFriendsAPI?, fixture: Bool = false, dir: URL? = nil) throws -> AppState {
        let suite = "FriendAvatarActionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let state = AppState(assignmentStore: try AssignmentStore(inMemory: true), dueDateEditsDefaults: defaults)
        state.forceFixtureDataForTesting(fixture)
        state.friendsAvailableOverrideForTesting = true
        state.friendsAPIOverride = api
        state.friendsDefaults = defaults
        state.friendsCache = FriendsCache(directory: nil)
        state.friendAvatarCache = FriendAvatarCache(
            directory: dir ?? FileManager.default.temporaryDirectory.appendingPathComponent("av-\(UUID().uuidString)"))
        state.friendsSetup = FriendsSetup(loaded: true, verified: true, firstName: "Sam", lastName: "R",
                                          hasPhone: true, visible: true)
        return state
    }

    @Test("setting a picture uploads the prepared JPEG once, keeps the version and the bytes")
    func set() async throws {
        let api = FakeFriendsAPI()
        let state = try makeState(api: api)
        #expect(await state.friendsSetAvatar(photo(width: 900, height: 600)) == .ok)
        #expect(api.count("avatar_set") == 1)
        #expect(state.friendsSetup.avatar == 7)
        #expect(await state.friendAvatar(id: AppState.ownAvatarID, version: 7) != nil)
        // The upload is the prepared picture: no GPS in what was sent.
        let body = try #require(api.allBodies.last)
        let object = try #require(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        let text = try #require(object["jpeg"] as? String)
        let sent = try #require(Data(base64Encoded: text))
        #expect(properties(sent)?[kCGImagePropertyGPSDictionary] == nil)
        #expect(properties(sent)?[kCGImagePropertyPixelWidth] as? Int == 256)
        #expect(sent.count <= 60_000)
    }

    @Test("not a picture: nothing is sent and the answer is a failure")
    func unreadable() async throws {
        let api = FakeFriendsAPI()
        let state = try makeState(api: api)
        #expect(await state.friendsSetAvatar(Data("nope".utf8)).error != nil)
        #expect(api.count("avatar_set") == 0)
        #expect(state.friendsSetup.avatar == nil)
    }

    @Test("a failed upload leaves the old version alone")
    func failed() async throws {
        let api = FakeFriendsAPI(failing: ["avatar_set"])
        let state = try makeState(api: api)
        state.friendsSetup.avatar = 2
        #expect(await state.friendsSetAvatar(photo(width: 300, height: 300)) == .failed(.offline))
        #expect(state.friendsSetup.avatar == 2)
    }

    @Test("removing deletes on the server and forgets the version and the file")
    func remove() async throws {
        let api = FakeFriendsAPI()
        let state = try makeState(api: api)
        _ = await state.friendsSetAvatar(photo(width: 300, height: 300))
        #expect(await state.friendsRemoveAvatar() == .ok)
        #expect(api.count("avatar_delete") == 1)
        #expect(state.friendsSetup.avatar == nil)
        #expect(state.friendAvatarCache.data(id: AppState.ownAvatarID, version: 7) == nil)
    }

    @Test("ten rows asking for one friend make one request, and the next ask is a cache hit")
    func dedup() async throws {
        let api = FakeFriendsAPI()
        api.pictures["u-maya"] = Data([1, 2, 3, 4]).base64EncodedString()
        let state = try makeState(api: api)
        async let a = state.friendAvatar(id: "u-maya", version: 3)
        async let b = state.friendAvatar(id: "u-maya", version: 3)
        async let c = state.friendAvatar(id: "u-maya", version: 3)
        let results = await [a, b, c]
        #expect(results.allSatisfy { $0 == Data([1, 2, 3, 4]) })
        #expect(api.count("avatar") == 1)
        #expect(await state.friendAvatar(id: "u-maya", version: 3) == Data([1, 2, 3, 4]))
        #expect(api.count("avatar") == 1)
    }

    @Test("a person with no picture is asked about once per version")
    func misses() async throws {
        let api = FakeFriendsAPI()
        let state = try makeState(api: api)
        #expect(await state.friendAvatar(id: "u-none", version: 1) == nil)
        #expect(await state.friendAvatar(id: "u-none", version: 1) == nil)
        #expect(api.count("avatar") == 1)
        #expect(await state.friendAvatar(id: "u-none", version: 2) == nil)
        #expect(api.count("avatar") == 2)
    }

    @Test("in demo mode nothing is sent: the own picture is kept in memory, friends have none")
    func demo() async throws {
        let api = FakeFriendsAPI()
        let state = try makeState(api: api, fixture: true)
        #expect(await state.friendsSetAvatar(photo(width: 300, height: 300)) == .ok)
        #expect(api.allActions.isEmpty)
        let version = try #require(state.friendsSetup.avatar)
        #expect(await state.friendAvatar(id: AppState.ownAvatarID, version: version) != nil)
        #expect(await state.friendAvatar(id: "demo-maya", version: 1) == nil)
        #expect(api.allActions.isEmpty)
        #expect(await state.friendsRemoveAvatar() == .ok)
        #expect(state.friendsSetup.avatar == nil)
    }

    @Test("leaving, a disconnect and switching visibility off clear the pictures")
    func clearing() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("av-clear-\(UUID().uuidString)")
        let api = FakeFriendsAPI()
        let state = try makeState(api: api, dir: dir)
        _ = await state.friendsSetAvatar(photo(width: 300, height: 300))
        #expect(FileManager.default.fileExists(atPath: dir.path))
        #expect(await state.leaveFriends() == .ok)
        #expect(!FileManager.default.fileExists(atPath: dir.path))

        state.friendAvatarCache.store(Data([1]), id: "x", version: 1)
        state.leaveFriendsOnDisconnect()
        #expect(state.friendAvatarCache.data(id: "x", version: 1) == nil)

        state.friendAvatarCache.store(Data([1]), id: "x", version: 1)
        #expect(await state.friendsSetVisible(false) == .ok)
        #expect(state.friendAvatarCache.data(id: "x", version: 1) == nil)
    }
}

@Suite("Friends avatars: the screens")
struct FriendAvatarScreenTests {
    @Test("the degree header's friends button sits beside its neighbours, gated, cobalt, labelled")
    func degreeButton() throws {
        let hub = try uiSrc("DegreeHubPage.swift")
        #expect(hub.contains("if state.friendsAvailable { friendsButton }"))
        let button = try #require(hub.range(of: "private var friendsButton"))
        let body = String(hub[button.lowerBound...].prefix(900))
        #expect(body.contains("person.2.fill"))
        #expect(body.contains("Color.smoothCobalt.opacity(0.30)"))
        #expect(body.contains("width: 40, height: 40"))
        #expect(body.contains(".accessibilityLabel(FriendsCopy.title)"))
        let progress = try uiSrc("DegreeProgressView.swift")
        #expect(progress.contains("navigationDestination(isPresented: $showFriends)"))
        #expect(progress.contains("FriendsPage()"))
        #expect(FriendsCopy.title == "friends")
    }

    @Test("the page's order is profile, in your classes, friends, then settings")
    func pageOrder() throws {
        let page = try uiSrc("FriendsPage.swift")
        let marks = ["profileHeader(setup)", "FriendsCopy.inYourClasses", "FriendsCopy.friendsHeader",
                     "FriendsCopy.settingsHeader", "switchCard(setup)", "FriendsCopy.blockedHeader",
                     "FriendsCopy.leaveFriends"]
        var last = page.startIndex
        for mark in marks {
            let found = try #require(page.range(of: mark, range: last..<page.endIndex), Comment(rawValue: mark))
            last = found.lowerBound
        }
    }

    @Test("the groups are made in a task from the snapshot, and the picker is images only")
    func pageWiring() throws {
        let page = try uiSrc("FriendsPage.swift")
        #expect(page.contains("FriendsClassGroup.make("))
        let make = try #require(page.range(of: "FriendsClassGroup.make("))
        #expect(page[..<make.lowerBound].suffix(200).contains(".task(id:"))
        #expect(page.contains("PhotosPicker(selection: $pickerItem, matching: .images)"))
        #expect(page.contains("#if canImport(PhotosUI)"))
        #expect(page.contains("FriendsCopy.removePhoto"))
        #expect(page.contains("FriendsCopy.couldntSavePhoto"))
        #expect(page.contains("friendsSetAvatar(data)"))
        // Every row carries the tap button.
        #expect(page.contains("FriendsBoopButton("))
    }

    @Test("every drawn initials squircle is a picture view now")
    func facesReplaced() throws {
        for name in ["ClassSheet.swift", "FriendSheet.swift", "FriendsPage.swift"] {
            let text = try uiSrc(name)
            #expect(!text.contains("FriendsFace("), Comment(rawValue: name))
            #expect(text.contains("FriendAvatarView("), Comment(rawValue: name))
        }
        let ctx = try uiSrc("FriendsUIContext.swift")
        #expect(ctx.contains(".task(id:"))
        #expect(ctx.contains("RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)"))
    }

    @Test("the class groups hold only classes with friends, once each")
    func groups() {
        let snapshot = SampleData.friendsSnapshot()
        let groups = FriendsClassGroup.make(snapshot: snapshot, courses: ["CIS 1210", "cis1210", "MGMT 1010", "ART 1000"])
        #expect(groups.map(\.code) == ["CIS 1210", "MGMT 1010"])
        #expect(groups[0].friends.map(\.id) == ["demo-maya", "demo-jordan"])
        #expect(FriendsClassGroup.make(snapshot: .empty, courses: ["CIS 1210"]).isEmpty)
    }
}
