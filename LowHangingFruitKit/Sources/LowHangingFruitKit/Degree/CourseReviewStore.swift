import Foundation

/// The reviews this phone has been given, kept for display and so the same
/// codes are not asked for again. Public Penn Course Review numbers only.
public struct CourseReviewCache: Codable, Sendable, Equatable {
    public var reviews: [CourseReview]
    public var savedAt: Date?

    public init(reviews: [CourseReview] = [], savedAt: Date? = nil) {
        self.reviews = reviews
        self.savedAt = savedAt
    }

    public static let empty = CourseReviewCache()
}

/// One JSON file in Application Support beside `degree-plan.json`
/// (`DegreePlanStore`, whose shape this copies). Penn can give the numbers
/// back at any time, so unlike the plan this could be left out of backups; it
/// is small and harmless, so it simply keeps the same file protection. Never
/// in iCloud sync, the App Group or the laptop sync.
public struct CourseReviewStore: Sendable {
    private static let fileName = "course-reviews.json"

    public let fileURL: URL

    public static func `default`() -> CourseReviewStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return CourseReviewStore(directory: base.appendingPathComponent("LowHangingFruit", isDirectory: true))
    }

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent(Self.fileName)
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// A missing file is `.empty`. A file that does not decode is moved aside
    /// to `course-reviews.json.corrupt-<unix>` and `.empty` is returned.
    public func load(now: Date = Date()) -> CourseReviewCache {
        guard let data = try? Data(contentsOf: fileURL) else { return .empty }
        if let cache = try? Self.makeDecoder().decode(CourseReviewCache.self, from: data) { return cache }
        let fileManager = FileManager.default
        let stamp = Int(now.timeIntervalSince1970)
        var destination = fileURL.appendingPathExtension("corrupt-\(stamp)")
        var attempt = 1
        while fileManager.fileExists(atPath: destination.path) {
            attempt += 1
            destination = fileURL.appendingPathExtension("corrupt-\(stamp)-\(attempt)")
        }
        try? fileManager.moveItem(at: fileURL, to: destination)
        return .empty
    }

    public func save(_ cache: CourseReviewCache) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.makeEncoder().encode(cache)
        try data.write(to: fileURL, options: .atomic)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path)
        #endif
    }

    /// Removes the file and any quarantined copies.
    public func clear() {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: fileURL)
        let directory = fileURL.deletingLastPathComponent()
        let prefix = Self.fileName + ".corrupt-"
        if let names = try? fileManager.contentsOfDirectory(atPath: directory.path) {
            for name in names where name.hasPrefix(prefix) {
                try? fileManager.removeItem(at: directory.appendingPathComponent(name))
            }
        }
    }
}
