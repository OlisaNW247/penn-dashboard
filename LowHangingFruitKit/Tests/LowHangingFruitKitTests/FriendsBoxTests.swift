import Foundation
import Testing

/// The friends box (`FriendsBoxMode`) is a DEBUG test rig. A Release build
/// must not contain a way to point the app at another server, so every mention
/// of its launch arguments and types has to sit inside `#if DEBUG`.
@Suite("Friends box")
struct FriendsBoxTests {
    @Test("every LHFFriendsBox and FriendsBox reference is inside #if DEBUG")
    func debugOnly() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var found = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            // One entry per open `#if`: whether its current branch is DEBUG-only.
            var stack: [Bool] = []
            let text = try String(contentsOf: file, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("#if ") {
                    stack.append(trimmed == "#if DEBUG")
                } else if trimmed.hasPrefix("#else") || trimmed.hasPrefix("#elseif") {
                    if !stack.isEmpty { stack[stack.count - 1] = false }
                } else if trimmed.hasPrefix("#endif") {
                    _ = stack.popLast()
                } else if trimmed.contains("FriendsBox"), !trimmed.hasPrefix("//") {
                    found += 1
                    #expect(stack.contains(true), "\(file.lastPathComponent):\(number + 1)")
                }
            }
        }
        #expect(found > 0)
    }
}
