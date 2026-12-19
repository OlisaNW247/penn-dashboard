import Foundation
import LowHangingFruitKit

/// What friends reads from the student's own Canvas session: their name and
/// their concluded courses. Behind a seam so the pass and the profile save are
/// tested against a fake and never against the network.
protocol FriendsCanvasReading: Sendable {
    /// The name Canvas shows for the student, or nil when it cannot be read
    /// (no session, a sign-out, an odd body).
    func selfName() async -> CanvasSelfName.Name?
    /// Concluded courses, or nil on any failure.
    func concludedCourses() async -> [CanvasConcludedCourses.Site]?
}

/// The live reader. Follows `AppState.refreshCanvasOwnSections` exactly: the
/// cookies come from `AutoSyncCoordinator.canvasCookies(forHost:)` (live WebKit
/// jar merged with the saved one), and no cookies means no request.
struct LiveFriendsCanvasReader: FriendsCanvasReading {
    let baseURL: URL
    let host: String

    func selfName() async -> CanvasSelfName.Name? {
        let cookies = await AutoSyncCoordinator.canvasCookies(forHost: host)
        guard !cookies.isEmpty else { return nil }
        return await CanvasSelfName.fetch(baseURL: baseURL, cookies: cookies)
    }

    func concludedCourses() async -> [CanvasConcludedCourses.Site]? {
        let cookies = await AutoSyncCoordinator.canvasCookies(forHost: host)
        guard !cookies.isEmpty else { return nil }
        return await CanvasConcludedCourses.fetch(baseURL: baseURL, cookies: cookies)
    }
}
