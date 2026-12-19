import Foundation

/// Friends' profile pictures kept on the phone, so a row never asks the
/// server twice for a picture it already holds. A file per (person, version)
/// under Application Support, with a memory copy in front. A new version of a
/// person's picture removes the old ones on write, so the folder never grows
/// past one file per person; `clear()` empties it (leaving friends, a Canvas
/// disconnect, switching visibility off).
///
/// With no directory (`default()` under the test runner, or a failed lookup)
/// it is memory only: a unit test cannot reach a real phone's pictures.
public final class FriendAvatarCache: @unchecked Sendable {
    private let lock = NSLock()
    private var memory: [String: Data] = [:]
    public let directory: URL?

    public init(directory: URL?) {
        self.directory = directory
    }

    public static func `default`() -> FriendAvatarCache {
        guard !SharedDefaults.isTestRunner else { return FriendAvatarCache(directory: nil) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return FriendAvatarCache(directory: base.appendingPathComponent("Smooth/FriendAvatars", isDirectory: true))
    }

    /// A file-name-safe form of an id, so an odd character can never climb out
    /// of the folder or collide with the "-<version>" suffix.
    static func safe(_ id: String) -> String {
        String(id.unicodeScalars.map { scalar in
            (scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "_")) ? Character(scalar) : "_"
        })
    }

    private func key(_ id: String, _ version: Int) -> String { "\(Self.safe(id))-\(version)" }

    private func file(_ id: String, _ version: Int) -> URL? {
        directory?.appendingPathComponent("\(key(id, version)).jpg")
    }

    public func data(id: String, version: Int) -> Data? {
        let k = key(id, version)
        lock.lock()
        if let hit = memory[k] { lock.unlock(); return hit }
        lock.unlock()
        guard let url = file(id, version), let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        lock.lock(); memory[k] = data; lock.unlock()
        return data
    }

    /// Keeps `data` as the picture of `id` at `version` and drops every other
    /// version of that person.
    public func store(_ data: Data, id: String, version: Int) {
        let prefix = "\(Self.safe(id))-"
        lock.lock()
        for stale in memory.keys where stale.hasPrefix(prefix) && Self.isVersion(String(stale.dropFirst(prefix.count))) {
            memory[stale] = nil
        }
        memory[key(id, version)] = data
        lock.unlock()
        guard let directory, let url = file(id, version) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        removeFiles(forSafeID: Self.safe(id), keeping: version)
        try? data.write(to: url, options: .atomic)
        #if os(iOS)
        try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                               ofItemAtPath: url.path)
        #endif
    }

    /// Every version of one person (the student removed their own picture).
    public func remove(id: String) {
        let prefix = "\(Self.safe(id))-"
        lock.lock()
        for stale in memory.keys where stale.hasPrefix(prefix) && Self.isVersion(String(stale.dropFirst(prefix.count))) {
            memory[stale] = nil
        }
        lock.unlock()
        removeFiles(forSafeID: Self.safe(id), keeping: nil)
    }

    public func clear() {
        lock.lock(); memory.removeAll(); lock.unlock()
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory)
    }

    private static func isVersion(_ text: String) -> Bool { !text.isEmpty && text.allSatisfy(\.isNumber) }

    private func removeFiles(forSafeID safeID: String, keeping version: Int?) {
        guard let directory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        let prefix = "\(safeID)-"
        for name in names where name.hasPrefix(prefix) && name.hasSuffix(".jpg") {
            let middle = String(name.dropFirst(prefix.count).dropLast(4))
            guard Self.isVersion(middle), Int(middle) != version else { continue }
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}

/// The friends in each of the student's current classes, worked out once from
/// the snapshot (never in a view's `body`): a class with nobody in it is left
/// out, and so is a code the snapshot's friends do not share.
public struct FriendsClassGroup: Hashable, Sendable, Identifiable {
    public let code: String
    public let friends: [FriendsFriend]
    public var id: String { code }

    public static func make(snapshot: FriendsSnapshot, courses: [String]) -> [FriendsClassGroup] {
        var seen = Set<String>()
        return courses.compactMap { code in
            guard let key = FriendsCourseCode.normalize(code), seen.insert(key).inserted else { return nil }
            let people = snapshot.friends(in: code)
            return people.isEmpty ? nil : FriendsClassGroup(code: code, friends: people)
        }
    }
}
