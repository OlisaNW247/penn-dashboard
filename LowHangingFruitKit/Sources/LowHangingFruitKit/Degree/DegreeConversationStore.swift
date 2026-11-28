import Foundation

/// The degree conversation as kept on the phone for the current term: one JSON
/// file in Application Support beside `degree-plan.json`.
///
/// What is kept is words only: each line's role, its text, and the lines of the
/// card that came with it (the changes summary and the plan's rows), never an
/// audit. A new term starts it fresh (`termKey` is `StairMomentPlan.termKey`),
/// and disconnecting Canvas deletes it with the rest of the degree data. The
/// protection class and the no-iCloud rule are the plan file's; unlike the plan
/// it is not worth restoring from a backup to a new phone, but it is not
/// excluded either, since the student's own words are theirs.
public struct DegreeConversationRecord: Codable, Sendable, Equatable {
    public struct Line: Codable, Sendable, Equatable {
        /// "user", "assistant", or "smooth" for a line the phone wrote itself
        /// (the goal question and its answer), which is never sent to the server.
        public let role: String
        public let text: String
        /// The card under the line, as plain rows.
        public let lines: [String]

        public init(role: String, text: String, lines: [String] = []) {
            self.role = role
            self.text = text
            self.lines = lines
        }
    }

    public let termKey: String
    public let messages: [Line]

    public init(termKey: String, messages: [Line]) {
        self.termKey = termKey
        self.messages = messages
    }
}

public struct DegreeConversationStore: Sendable {
    private static let fileName = "degree-conversation.json"
    /// A long chat is cut from the front, so the file stays small.
    public static let maxLines = 80
    public static let maxTextLength = 4_000

    public let fileURL: URL

    public static func `default`() -> DegreeConversationStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return DegreeConversationStore(directory: base.appendingPathComponent("LowHangingFruit", isDirectory: true))
    }

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent(Self.fileName)
    }

    /// The kept lines when they belong to `termKey`; empty for a missing file,
    /// another term, or a file that does not decode (a corrupt file is removed:
    /// it holds nothing that cannot be asked again).
    public func load(termKey: String) -> [DegreeConversationRecord.Line] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        guard let record = try? JSONDecoder().decode(DegreeConversationRecord.self, from: data) else {
            try? FileManager.default.removeItem(at: fileURL)
            return []
        }
        return record.termKey == termKey ? record.messages : []
    }

    public func save(termKey: String, messages: [DegreeConversationRecord.Line]) throws {
        let trimmed = messages.suffix(Self.maxLines).map { line in
            DegreeConversationRecord.Line(
                role: line.role, text: String(line.text.prefix(Self.maxTextLength)),
                lines: line.lines.map { String($0.prefix(Self.maxTextLength)) })
        }
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(DegreeConversationRecord(termKey: termKey, messages: Array(trimmed)))
        try data.write(to: fileURL, options: .atomic)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path)
        #endif
    }

    /// Called through `clearDegreeData` when Canvas is disconnected.
    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
