import Foundation
import LowHangingFruitKit

#if DEBUG
/// "Two phones in a box" (`scripts/friends-box.sh`): a DEBUG simulator runs the
/// real friends code against `backend/scripts/serve-friends.ts` on this Mac.
///
///     -LHFDemoData -LHFFriendsBox http://127.0.0.1:8787/functions/v1
///     -LHFFriendsBoxUser alice
///     [-LHFFriendsBoxName "Alice Nguyen"] [-LHFFriendsBoxPast "CIS 1210-001 2025C,ECON 0100-002 2025C"]
///
/// Classes and work are the demo data; friends is not. While the box argument
/// is present the app's whole backend is the box (so nothing can reach the
/// real project), and a malformed one means no backend at all.
struct FriendsBoxMode: Sendable {
    /// The server's root; `BackendClient` appends `functions/v1/<name>`.
    let root: URL
    let user: String
    let name: CanvasSelfName.Name?
    let past: [CanvasConcludedCourses.Site]

    static let flag = "-LHFFriendsBox"

    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains(flag) }

    static let current: FriendsBoxMode? = parse(ProcessInfo.processInfo.arguments)

    static func parse(_ arguments: [String]) -> FriendsBoxMode? {
        func value(_ key: String) -> String? {
            guard let index = arguments.firstIndex(of: key), index + 1 < arguments.endIndex else { return nil }
            let candidate = arguments[index + 1]
            return candidate.hasPrefix("-") ? nil : candidate
        }
        guard arguments.contains("-LHFDemoData"),
              let raw = value(flag), let url = URL(string: raw),
              let host = url.host, host == "127.0.0.1" || host == "localhost",
              let user = value("-LHFFriendsBoxUser"),
              user.range(of: "^[a-z0-9]{1,20}$", options: .regularExpression) != nil
        else { return nil }
        var root = url
        if root.path.hasSuffix("/functions/v1") || root.path.hasSuffix("/functions/v1/") {
            root = root.deletingLastPathComponent().deletingLastPathComponent()
        }
        let parts = (value("-LHFFriendsBoxName") ?? "").split(separator: " ", maxSplits: 1).map(String.init)
        return FriendsBoxMode(
            root: root,
            user: user,
            name: parts.count == 2 ? CanvasSelfName.Name(first: parts[0], last: parts[1]) : nil,
            past: (value("-LHFFriendsBoxPast") ?? "").split(separator: ",").compactMap { site(String($0)) })
    }

    /// "CIS 1210-001 2025C" as the concluded Canvas course it stands for.
    private static func site(_ raw: String) -> CanvasConcludedCourses.Site? {
        var words = raw.split(separator: " ").map(String.init)
        guard let last = words.popLast(), last.count == 5, let year = Int(last.prefix(4)), !words.isEmpty,
              let season = ["A": "10", "B": "20", "C": "30"][String(last.suffix(1))]
        else { return nil }
        return CanvasConcludedCourses.Site(descriptor: words.joined(separator: " "), termCode: "\(year)\(season)")
    }

    var configuration: BackendConfiguration { BackendConfiguration(url: root, anonKey: "local-box") }
    var token: String { "local-\(user)" }
}

/// Canvas as the launch arguments describe it; never a Canvas request.
struct FriendsBoxCanvas: FriendsCanvasReading {
    let box: FriendsBoxMode

    func selfName() async -> CanvasSelfName.Name? { box.name }
    func concludedCourses() async -> [CanvasConcludedCourses.Site]? { box.past }
}
#endif
