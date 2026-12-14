#if DEBUG
import Foundation
import LowHangingFruitKit

/// A DEBUG-only runner for the general assistant ("ask"), the twin of
/// `runDegreeAskScriptIfRequested`. Launch with `-LHFAskScript "<script>"`:
/// conversations separated by ";;", the turns of one by "|". Each turn goes
/// through `AssistantConversation.send`, exactly as `AssistantView` sends a
/// typed question, with the same `AskSnapshot` ingredients `ContentView.
/// rebuildAskPage()` builds (context document, knowledge, work items) and the
/// responder `AssistantView.init` would pick. The one difference is
/// `history: nil`, so nothing is written to `AssistantHistoryStore`.
/// Results land in Application Support/LowHangingFruit/ask-script-results.json.
extension AppState {
    func runAskScriptIfRequested() async {
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "-LHFAskScript"), flag + 1 < args.count else { return }
        let script = args[flag + 1]
        guard !script.isEmpty, !isUsingFixtureData else { return }
        try? await Task.sleep(for: .seconds(4))
        // Wait up to ~20 s for the dashboard's work list to load.
        var waited = 0
        while assistantWorkItems().isEmpty && waited < 20 {
            try? await Task.sleep(for: .seconds(1))
            waited += 1
        }
        let knowledge = assistantKnowledge
        let work = assistantWorkItems()
        let document = assistantContextDocument()
        let codes = allCourseCodes()
        let allowBackend = canvasInstallation.id == CanvasInstallation.penn.id
        // Same choice `AssistantView.init` makes.
        let responder: AssistantResponder
        if allowBackend, let client = BackendServices.client, !(knowledge.isEmpty && work.isEmpty) {
            responder = BackendAssistantResponder(client: client, fallback: OnDeviceAssistantResponder())
        } else if knowledge.isEmpty && work.isEmpty {
            responder = ScriptedAssistantResponder()
        } else {
            responder = OnDeviceAssistantResponder()
        }
        let header: [String: Any] = [
            "itemCount": work.count,
            "documentCount": knowledge.documents.count,
            "responder": String(describing: type(of: responder)),
        ]
        var conversations: [[[String: Any]]] = []
        Self.writeAskScriptResults(header, done: false, conversations)
        for conversationScript in script.components(separatedBy: ";;") {
            let chat = AssistantConversation(responder: responder, history: nil)
            var log: [[String: Any]] = []
            for raw in conversationScript.components(separatedBy: "|") {
                let question = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if question.isEmpty { continue }
                let started = Date()
                var first: Double?
                chat.send(question, context: AssistantContext(
                    courseCodes: codes, contextDocument: document, timeZone: .current,
                    knowledge: knowledge, work: work, userName: userName))
                while chat.isResponding {
                    try? await Task.sleep(for: .milliseconds(100))
                    if first == nil, let last = chat.messages.last, !last.text.isEmpty {
                        first = Date().timeIntervalSince(started)
                    }
                    if Date().timeIntervalSince(started) > 150 { chat.stop(); break }
                }
                let reply = chat.messages.last
                let text = reply?.text ?? ""
                let fellBack = text.contains(BackendAssistantResponder.fallbackNotice)
                let source = (responder is BackendAssistantResponder && !fellBack) ? "server" : "on-device"
                let r1 = { (v: Double) in (v * 10).rounded() / 10 }
                var entry: [String: Any] = [
                    "q": question, "a": text,
                    "words": text.split(whereSeparator: { $0.isWhitespace }).count,
                    "seconds": r1(Date().timeIntervalSince(started)),
                    "source": source,
                    "citations": (reply?.citations ?? []).map { c in
                        [c.course, c.source, c.detail].compactMap { $0 }.joined(separator: " · ")
                    },
                    "failed": text.isEmpty,
                ]
                if let first { entry["firstTokenSeconds"] = r1(first) }
                log.append(entry)
                Self.writeAskScriptResults(header, done: false, conversations + [log])
            }
            conversations.append(log)
        }
        Self.writeAskScriptResults(header, done: true, conversations)
    }

    private nonisolated static func writeAskScriptResults(_ header: [String: Any], done: Bool,
                                                          _ conversations: [[[String: Any]]]) {
        var object = header
        object["done"] = done
        object["conversations"] = conversations
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted])
        else { return }
        let directory = base.appendingPathComponent("LowHangingFruit", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("ask-script-results.json"), options: .atomic)
    }
}
#endif
