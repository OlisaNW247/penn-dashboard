import SwiftUI
import LowHangingFruitKit

/// One line of the degree chat.
struct DegreeAdvisorMessage: Identifiable, Equatable {
    let id: UUID
    let isUser: Bool
    let text: String
    var changes: [DegreeAdvisorChange]
    var planBefore: DegreePlan?
    var undone: Bool
    var failed: Bool
    var notice: String? = nil
    /// The engine's schedule card, built once when the reply arrives.
    var planLines: DegreeAdvisorPlanLines? = nil
    var email: String? = nil
    /// A failed reply the student can fix by asking again.
    var canRetry: Bool = false
    /// Written by the phone itself (the goal question and its answer): shown,
    /// kept, and never sent to the server as a turn of the conversation.
    var isLocal: Bool = false
    /// The goal question's four chips (term codes); empty once one is chosen.
    var goalChips: [String] = []
    /// The declared degree beside the what-if, when this reply read a what-if
    /// audit (two lines on the answer).
    var whatIf: DegreeConversation.WhatIfComparison? = nil
    /// The card is folded: the student pressed "keep" on its edits.
    var kept: Bool = false
    /// The rows of a card restored from the phone's kept conversation, where
    /// the edits themselves (and so "undo") are no longer known.
    var restoredLines: [String] = []
    /// A plan made against a program the student has not declared, held in
    /// memory only (2026-12-11). Never restored from the kept conversation.
    var proposal: DegreeProposal? = nil
    var proposalStatus: DegreeProposalStatus = .open
    /// A friends answer's name chips ("who took cis 2400?"). Written on the
    /// phone from the friends snapshot; the message is local, so neither it
    /// nor the names are ever sent to the advisor as a turn.
    var friendNames: [String] = []
}

/// The display lines of an engine plan's card. Pure, so a test can read them
/// and the view never builds a list in its body.
struct DegreeAdvisorPlanLines: Equatable {
    struct Scenario: Equatable {
        let text: String
        let isChosen: Bool
        let meetsTarget: Bool
    }
    let scenarios: [Scenario]
    /// "21.5 cu left · 28 without double counting"
    let totals: String
    let unfilled: [String]
    let petitions: [String]

    static let maxUnfilled = 4
    static let maxPetitions = 3
}

/// The helpers of the degree chat that outlived its sheet. The conversation is
/// The degree tab's chat (`DegreeHubPage`, `DegreeConversationView`), where the machinery
/// of the old "plan with ai" sheet moved: the send, the what-if round trip
/// (`activeAudits`), undo and the plan card. What stays here is the pure text
/// the page and the planner's run still use: the plan card's lines and the
/// pasteboard copy.
///
/// The design rule the sheet recorded still holds, and the page keeps it: edits
/// the model proposes are applied at once, with an undo on the latest one,
/// because the plan is the student's own sketch and one tap restores it. The
/// wrong fix would be a confirmation step on every edit, which undoes the ask
/// that it add courses for you.
enum DegreeAdvisorView {
    nonisolated static func starters(hasSeveralDegrees: Bool, nextTermLabel: String?) -> [String] {
        let label = nextTermLabel ?? "next semester"
        if hasSeveralDegrees {
            return ["what should i take in \(label) for both degrees?",
                    "fill \(label) with classes that count",
                    "what's left in each degree?"]
        }
        return ["what should i take in \(label)?",
                "fill \(label) with classes that count",
                "what's left to finish?"]
    }

    /// One decimal at most, none when whole: "5", "5.5".
    nonisolated static func creditsText(_ value: Double) -> String {
        guard value.isFinite, abs(value) < 1e9 else { return "0" }
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        return String(format: "%.1f", rounded)
    }

    /// One scenario row. "best" plans at the top load with 4 cu summers and the
    /// approvals, so it must not read like "approved" (the same load and
    /// summers, no extras): `6.5 cu · 4 cu summers · approvals → spring 2028`.
    nonisolated static func scenarioText(_ scenario: DegreeEngineScenario) -> String {
        var text: String
        if scenario.id == "best" {
            text = "\(creditsText(scenario.maxLoad)) cu · 4 cu summers · approvals"
        } else {
            text = "\(creditsText(scenario.maxLoad)) cu · " + (scenario.summer ? "summer" : "no summer")
        }
        if let finish = scenario.finishTerm, !finish.isEmpty {
            text += " → \(DegreePlanMath.termLabel(finish))"
        }
        return text
    }

    /// The card under an answer that carries an engine plan.
    nonisolated static func planLines(_ plan: DegreeEnginePlan) -> DegreeAdvisorPlanLines {
        let scenarios = plan.scenarios.map { scenario -> DegreeAdvisorPlanLines.Scenario in
            return DegreeAdvisorPlanLines.Scenario(
                text: scenarioText(scenario), isChosen: scenario.id == plan.chosen,
                meetsTarget: scenario.meetsTarget)
        }
        let totals = "\(creditsText(plan.remainingCredits)) cu left · "
            + "\(creditsText(plan.remainingCreditsWithoutOverlap)) without double counting"

        var unfilled: [String] = plan.unfilled.prefix(DegreeAdvisorPlanLines.maxUnfilled).map { item in
            item.reason.isEmpty ? "not planned: \(item.label)" : "not planned: \(item.label) · \(item.reason)"
        }
        if plan.unfilled.count > DegreeAdvisorPlanLines.maxUnfilled {
            unfilled.append("+\(plan.unfilled.count - DegreeAdvisorPlanLines.maxUnfilled) more")
        }

        var petitions: [String] = plan.petitions.prefix(DegreeAdvisorPlanLines.maxPetitions).map { item in
            item.slots.isEmpty
                ? "ask your advisor: \(item.code)"
                : "ask your advisor: \(item.code) for \(item.slots.joined(separator: " + "))"
        }
        if plan.petitions.count > DegreeAdvisorPlanLines.maxPetitions {
            petitions.append("+\(plan.petitions.count - DegreeAdvisorPlanLines.maxPetitions) more")
        }
        return DegreeAdvisorPlanLines(scenarios: scenarios, totals: totals, unfilled: unfilled, petitions: petitions)
    }

    static func copyToPasteboard(_ text: String) {
#if os(iOS)
        UIPasteboard.general.string = text
#elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
#endif
    }
}
