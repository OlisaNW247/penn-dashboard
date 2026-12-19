import Foundation

/// What the student asked Smooth to write onto their calendar: exams and
/// classes are two independent switches, kept as one value so the stored
/// state's raw values never changed (`off`, `exams` and `classesAndExams`
/// decode as before; `classes` is new). A choice that includes classes is
/// kept as chosen even while classes are unavailable (no term dates known);
/// `effective(classesAvailable:)` is what the sync acts on, so the choice
/// comes back by itself once they are.
public enum CalendarSyncChoice: String, Codable, Sendable, CaseIterable {
    case off, exams, classes, classesAndExams

    /// Exams only: the smallest thing worth turning on, and the least
    /// clutter on a calendar the student also uses for their life.
    public static let defaultWhenConnecting: CalendarSyncChoice = .exams

    public init(exams: Bool, classes: Bool) {
        switch (exams, classes) {
        case (false, false): self = .off
        case (true, false): self = .exams
        case (false, true): self = .classes
        case (true, true): self = .classesAndExams
        }
    }

    public static func options(classesAvailable: Bool) -> [CalendarSyncChoice] {
        classesAvailable ? [.off, .exams, .classes, .classesAndExams] : [.off, .exams]
    }

    public func effective(classesAvailable: Bool) -> CalendarSyncChoice {
        guard !classesAvailable else { return self }
        switch self {
        case .classesAndExams: return .exams
        case .classes: return .off
        default: return self
        }
    }

    public var label: String {
        switch self {
        case .off: "off"
        case .exams: "exams"
        case .classes: "classes"
        case .classesAndExams: "classes + exams"
        }
    }

    public var includesExams: Bool { self == .exams || self == .classesAndExams }
    public var includesClasses: Bool { self == .classes || self == .classesAndExams }
}

public enum CalendarProvider: String, Codable, Sendable {
    case apple, google
}
