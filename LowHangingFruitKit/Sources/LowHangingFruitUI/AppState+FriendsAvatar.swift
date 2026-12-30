import Foundation
import LowHangingFruitKit

// Profile pictures for friends (the wire is `avatar_set`, `avatar_delete` and
// `avatar` of the `friends` function, backend/PROTOCOL.md). A picture is
// prepared on the phone (`FriendAvatarImage`: centre square, 256 px, rebuilt
// from pixels, no metadata) and a person's picture is cached by version, so a
// row asks the server at most once per version.

extension AppState {
    /// The cache key of the student's own picture (their server id is never
    /// known to the phone).
    nonisolated static let ownAvatarID = "_me"

    /// The student chose a photo. Prepares it, uploads it, keeps the new
    /// version and the bytes. In preview and demo nothing is sent: the picture
    /// stays in memory for this launch.
    func friendsSetAvatar(_ data: Data) async -> FriendsResult {
        await friendsSetAvatar(data, crop: .centered)
    }

    /// The same, cut where the student placed the window in the crop sheet.
    func friendsSetAvatar(_ data: Data, crop: FriendAvatarCrop) async -> FriendsResult {
        guard let jpeg = FriendAvatarImage.prepared(data, crop: crop) else { return .failed(.badRequest) }
        if friendsUsesFixtures {
            friendsDemoAvatar = jpeg
            friendsSetup.avatar = (friendsSetup.avatar ?? 0) + 1
            return .ok
        }
        guard let api = friendsAPI else { return .failed(.offline) }
        // One upload at a time: a second tap while one is out is dropped.
        guard !friendsAvatarUploading else { return .ok }
        friendsAvatarUploading = true
        defer { friendsAvatarUploading = false }
        let generation = friendsGeneration
        do {
            let answer = try await api.avatarSet(jpeg: jpeg)
            guard generation == friendsGeneration else { return .ok }
            let version = answer ?? ((friendsSetup.avatar ?? 0) + 1)
            friendAvatarCache.store(jpeg, id: Self.ownAvatarID, version: version)
            friendsSetup.avatar = version
            return .ok
        } catch {
            return .failed(FriendsError.map(error, call: .other))
        }
    }

    func friendsRemoveAvatar() async -> FriendsResult {
        if friendsUsesFixtures {
            friendsDemoAvatar = nil
            friendsSetup.avatar = nil
            return .ok
        }
        guard let api = friendsAPI else { return .failed(.offline) }
        do {
            try await api.avatarDelete()
            friendAvatarCache.remove(id: Self.ownAvatarID)
            friendsSetup.avatar = nil
            return .ok
        } catch {
            return .failed(FriendsError.map(error, call: .other))
        }
    }

    /// The picture of `id` at `version`: the cache, else one request shared by
    /// every row asking for the same person. Nil when there is none (or it
    /// cannot be had): the caller keeps the initials.
    func friendAvatar(id: String, version: Int) async -> Data? {
        if friendsUsesFixtures { return id == Self.ownAvatarID ? friendsDemoAvatar : nil }
        if let hit = friendAvatarCache.data(id: id, version: version) { return hit }
        // The student's own picture is only ever stored by `friendsSetAvatar`.
        guard id != Self.ownAvatarID, let api = friendsAPI, friendsSetup.isActive else { return nil }
        let missKey = "\(id)-\(version)"
        guard !friendAvatarMisses.contains(missKey) else { return nil }
        if let running = friendAvatarFetches[id] { return await running.value }
        let cache = friendAvatarCache
        let task = Task<Data?, Never> {
            guard let answer = try? await api.avatarFetch(id: id), let text = answer.jpeg,
                  let data = Data(base64Encoded: text), !data.isEmpty, data.count <= 300_000 else { return nil }
            cache.store(data, id: id, version: answer.avatar ?? version)
            return data
        }
        friendAvatarFetches[id] = task
        let result = await task.value
        friendAvatarFetches[id] = nil
        if result == nil { friendAvatarMisses.insert(missKey) }
        return result
    }

    /// Everything about pictures this phone holds, gone.
    func clearFriendAvatars() {
        friendAvatarCache.clear()
        friendAvatarFetches.values.forEach { $0.cancel() }
        friendAvatarFetches = [:]
        friendAvatarMisses = []
        friendsDemoAvatar = nil
    }
}
