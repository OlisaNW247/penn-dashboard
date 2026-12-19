import Foundation

/// What the student asked Smooth to write onto their calendar. A stored
/// `classesAndExams` is kept as chosen even while classes are unavailable
/// (no registrar meetings known yet); `effective(classesAvailable:)` is what
/// the sync acts on, so the choice comes back by itself once they are.
public enum CalendarSyncChoice: String, Codable, Sendable, CaseIterable {
    case off, exams, classesAndExams

    /// Exams only: the smallest thing worth turning on, and the least
    /// clutter on a calendar the student also uses for their life.
    public static let defaultWhenConnecting: CalendarSyncChoice = .exams

    public static func options(classesAvailable: Bool) -> [CalendarSyncChoice] {
        classesAvailable ? [.off, .exams, .classesAndExams] : [.off, .exams]
    }

    public func effective(classesAvailable: Bool) -> CalendarSyncChoice {
        (self == .classesAndExams && !classesAvailable) ? .exams : self
    }

    public var label: String {
        switch self {
        case .off: "off"
        case .exams: "exams"
        case .classesAndExams: "classes + exams"
        }
    }

    public var includesExams: Bool { self != .off }
    public var includesClasses: Bool { self == .classesAndExams }
}

public enum CalendarProvider: String, Codable, Sendable {
    case apple, google
}
