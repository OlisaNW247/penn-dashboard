#if DEBUG
import Foundation
import LowHangingFruitKit

/// A DEBUG-only way to run real degree-chat conversations on a phone and read
/// the answers back, written on 2026-12-13 after the chat told the owner he
/// had "2 cu planned" next semester over 4.5 cu of registered classes: nobody
/// could see what the chat said without tapping through it by hand.
///
/// Launch with `-LHFDegreeAsk "<script>"`: conversations separated by ";;",
/// the turns of one conversation by "|". Each question goes through
/// `askDegreeAdvisor(editing:)`, the no-commit path the proposal page uses, so
/// nothing is ever written to the student's plan and no what-if is fetched.
/// The transcript lands in Application Support/LowHangingFruit/
/// degree-ask-results.json; `devicectl device copy from` reads it.
extension AppState {
    func runDegreeAskScriptIfRequested() async {
        // Read from the arguments, never the defaults: a launch argument is
        // not a preference, and the app's preferences live in the App Group.
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "-LHFDegreeAsk"), flag + 1 < args.count else { return }
        let script = args[flag + 1]
        guard !script.isEmpty else { return }
        guard !isUsingFixtureData else { return }
        try? await Task.sleep(for: .seconds(4))
        loadDegreePlanIfNeeded()
        var conversations: [[[String: Any]]] = []
        Self.writeDegreeAskResults(["done": false, "conversations": conversations])
        for conversation in script.components(separatedBy: ";;") {
            var turns: [DegreeAdvisorTurn] = []
            var working = degreePlan
            var log: [[String: Any]] = []
            for raw in conversation.components(separatedBy: "|") {
                let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if question.isEmpty { continue }
                let started = Date()
                let reply = await askDegreeAdvisor(question: question, turns: turns,
                                                   audits: degreeAudits, editing: working)
                if let edited = reply.editedPlan { working = edited }
                var entry: [String: Any] = [
                    "q": question, "a": reply.answer, "failed": reply.failed,
                    "seconds": (Date().timeIntervalSince(started) * 10).rounded() / 10,
                    "words": reply.answer.split(whereSeparator: { $0.isWhitespace }).count,
                    "changes": reply.changes.map {
                        "\($0.op.rawValue) \($0.code) \($0.termLabel)" + ($0.toTermLabel.map { " -> \($0)" } ?? "")
                    },
                ]
                if let plan = reply.plan {
                    entry["engine"] = String(describing: DegreeAdvisorView.planLines(plan))
                }
                if let edited = reply.editedPlan {
                    entry["plan"] = edited.terms.map { term in
                        "\(term.termCode): " + term.courses.map(\.code).joined(separator: ", ")
                    }
                }
                log.append(entry)
                turns.append(DegreeAdvisorTurn(role: "user", content: question))
                turns.append(DegreeAdvisorTurn(role: "assistant", content: reply.answer))
                conversations.append([])
                conversations[conversations.count - 1] = log
                Self.writeDegreeAskResults(["done": false, "conversations": conversations])
                conversations.removeLast()
            }
            conversations.append(log)
        }
        Self.writeDegreeAskResults(["done": true, "conversations": conversations])
    }

    private nonisolated static func writeDegreeAskResults(_ object: [String: Any]) {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted])
        else { return }
        let directory = base.appendingPathComponent("LowHangingFruit", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("degree-ask-results.json"), options: .atomic)
    }
}
#endif
