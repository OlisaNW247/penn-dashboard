import SwiftUI
import LowHangingFruitKit

/// The words under a course in a semester: "fits" lines, the engine's own
/// lines, the approval tag, and whether a semester's load is drawn as a
/// warning. Pure, so the semester sheet (`DegreeSemesterSheet`) and the add
/// sheet share one wording and tests can ask it without a view.
///
/// Until 2026-12-09 this file also held the sideways semester table and its
/// full-page form (`DegreeSemesterPage`), with drag and drop between columns.
/// Nothing had drawn either since the road replaced the tabs on 2026-11-27;
/// the degree redesign of 2026-12-09 deleted them and kept these helpers under
/// the same name, so the sheet's callers and their tests did not move. Every
/// edit the table offered has a tap path in the semester sheet (a menu to move
/// or remove a course, "+ course").
enum DegreeSemesterTable {
    /// The muted line under a planned course for one requirement it counts
    /// toward (a requirement that still has room, per the contribution model).
    nonisolated static func fitLine(_ fit: DegreePlanFit) -> String {
        let requirement = DegreeAdvisor.displayLabel(fit.requirement).lowercased()
        let label = DegreeAdvisor.displayLabel(fit.degreeLabel)
        if label.isEmpty { return "fits · \(requirement)" }
        return "fits · \(label) · \(requirement)"
    }

    /// At most two "fits" lines for a course: one per requirement it is laid
    /// against, a planning-engine course's second rule included.
    nonisolated static func fitLines(_ gains: [DegreeGain]) -> [String] {
        var out: [String] = []
        for gain in gains {
            for requirement in [gain.requirement] + gain.extraRequirements {
                out.append(fitLine(DegreePlanFit(degreeLabel: gain.degreeLabel, requirement: requirement)))
            }
        }
        return Array(out.prefix(2))
    }

    /// Whether a column's cu figure is drawn as a warning, and its spoken value.
    nonisolated static func loadIsOver(_ column: TimelineColumn) -> Bool {
        column.kind == .future
            && DegreeTimeline.isOverLimit(termCode: column.termCode, credits: DegreeTimeline.credits(column))
    }

    /// The first two requirements the engine says a course counts toward.
    nonisolated static func engineLines(_ course: PlannedCourse) -> [String] {
        Array((course.countsToward ?? []).filter { !$0.isEmpty }
            .map { DegreeAdvisor.displayLabel($0) }.prefix(2))
    }

    /// The small tag for a course Penn does not simply accept.
    nonisolated static func approvalTag(_ approval: String?) -> String? {
        switch approval {
        case "petition": return "ask advisor"
        case "check": return "check"
        default: return nil
        }
    }
}
