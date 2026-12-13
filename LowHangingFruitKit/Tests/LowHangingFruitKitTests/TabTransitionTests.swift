import Foundation
import SwiftUI
import Testing
@testable import LowHangingFruitUI

/// The second pass at the page change (2026-12-08). Marco, on the phone: "the
/// switch from one tab to the other is not that clean ... it's because of how
/// different each page is", then, having used it: "isn't actually that bad
/// ... It's hard to have one way." So the slide stays the only style a
/// Release build has, and the others (a fade through first among them) stay
/// in DEBUG builds so he can compare them on the phone (`TabTransitionLab`). Animation curves cannot be
/// sampled from the package runner, so the rules are tested as values and the
/// wiring is pinned by what the source says, as `TabBarTests` does.
@Suite("Tab transition styles")
struct TabTransitionTests {
    private func uiSource(_ name: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LowHangingFruitUI/\(name)")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static let pairs: [(page: SmoothTab, selected: SmoothTab)] =
        SmoothTab.allCases.flatMap { page in
            SmoothTab.allCases.filter { $0 != page }.map { (page: page, selected: $0) }
        }

    /// Where a page mounted on demand can come from: a known tab, or none.
    private static let previousTabs: [SmoothTab?] = [nil, .home, .ask, .degree]

    // MARK: The styles

    @Test("five styles, and the slide, first in the cycle, is the one a Release build ships")
    func styles() {
        #expect(TabTransitionStyle.allCases == [.slide, .fadeThrough, .shortSlide, .crossFade, .instant])
        #expect(TabTransitionStyle.recommended == .slide)
        #expect(TabTransitionStyle.allCases.first == TabTransitionStyle.recommended)
        let names = TabTransitionStyle.allCases.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0 == $0.lowercased() })
        #expect(TabTransitionStyle.fadeThrough.name == "fade through")
        #expect(TabTransitionStyle.slide.name == "slide")
    }

    @Test("the switcher visits every style once and comes back round")
    func cycle() {
        var seen: [TabTransitionStyle] = []
        var style = TabTransitionStyle.recommended
        for _ in TabTransitionStyle.allCases {
            seen.append(style)
            style = style.next
        }
        #expect(seen == TabTransitionStyle.allCases)
        #expect(style == .recommended)
        #expect(TabTransitionStyle.instant.next == .slide)
    }

    @Test("a style is found by its raw value or its name, whatever the case, spaces or dashes")
    func named() {
        for style in TabTransitionStyle.allCases {
            #expect(TabTransitionStyle.named(style.rawValue) == style)
            #expect(TabTransitionStyle.named(style.name) == style)
            #expect(TabTransitionStyle.named(style.rawValue.uppercased()) == style)
        }
        #expect(TabTransitionStyle.named("fade-through") == .fadeThrough)
        #expect(TabTransitionStyle.named("FADE THROUGH") == .fadeThrough)
        #expect(TabTransitionStyle.named("cross fade") == .crossFade)
        #expect(TabTransitionStyle.named("short-slide") == .shortSlide)
        #expect(TabTransitionStyle.named("slide") == .slide)
        #expect(TabTransitionStyle.named("zoom") == nil)
        #expect(TabTransitionStyle.named("") == nil)
        #expect(TabTransitionStyle.named("(") == nil)
        #expect(TabTransitionStyle.named("123") == nil)
    }

    @Test("a DEBUG build starts in the launch argument's style, then the last one chosen, then the recommendation")
    func resolve() {
        let flag = TabTransitionStyle.launchArgument
        #expect(flag == "-LHFTabTransition")
        #expect(TabTransitionStyle.resolve(arguments: ["app", flag, "shortSlide"], stored: "instant") == .shortSlide)
        #expect(TabTransitionStyle.resolve(arguments: ["app", flag, "fadeThrough"], stored: nil) == .fadeThrough)
        // A value that names nothing, or no value at all, is ignored.
        #expect(TabTransitionStyle.resolve(arguments: ["app", flag, "nonsense"], stored: "instant") == .instant)
        #expect(TabTransitionStyle.resolve(arguments: ["app", flag], stored: "crossFade") == .crossFade)
        #expect(TabTransitionStyle.resolve(arguments: ["app", "-LHFShowAssistant"], stored: "crossFade") == .crossFade)
        #expect(TabTransitionStyle.resolve(arguments: ["app"], stored: nil) == .slide)
        #expect(TabTransitionStyle.resolve(arguments: ["app"], stored: "garbage") == .slide)
    }

    // MARK: Fade through, the DEBUG alternative

    @Test("fade through: a hidden page waits just below its place, never to the side, at full size")
    func fadeThroughPoses() {
        #expect(SmoothTabMotion.rise == 10)
        let waiting = TabPagePose(opacity: 0, scale: 1, x: 0, y: SmoothTabMotion.rise)
        for pair in Self.pairs {
            #expect(SmoothTabMotion.hiddenPose(of: pair.page, toward: pair.selected, style: .fadeThrough,
                                               reduceMotion: false) == waiting)
        }
        // A page mounted on demand rises from the same place, whichever tab it left...
        for previous in Self.previousTabs {
            #expect(SmoothTabMotion.entryPose(of: .degree, from: previous, style: .fadeThrough,
                                              reduceMotion: false) == waiting)
        }
        // ...and leaves where it stands.
        #expect(SmoothTabMotion.exitPose(of: .degree, style: .fadeThrough, reduceMotion: false) == .faded)
        #expect(TabPagePose.faded == TabPagePose(opacity: 0, scale: 1, x: 0, y: 0))
        #expect(TabPagePose.shown == TabPagePose(opacity: 1, scale: 1, x: 0, y: 0))
    }

    @Test("fade through: the leaving page is gone in a tenth of a second and holds still while it fades")
    func fadeThroughDeparture() {
        #expect(SmoothTabMotion.fadeOutDuration == 0.1)
        #expect(SmoothTabMotion.fadeOut == .easeOut(duration: 0.1))
        #expect(SmoothTabMotion.fade(arriving: false, style: .fadeThrough, reduceMotion: false) == SmoothTabMotion.fadeOut)
        #expect(SmoothTabMotion.transition(arriving: false, style: .fadeThrough, reduceMotion: false) == SmoothTabMotion.fadeOut)
        // It moves to its waiting place only once it can no longer be seen.
        #expect(SmoothTabMotion.motion(arriving: false, style: .fadeThrough, reduceMotion: false) == SmoothTabMotion.park)
        #expect(SmoothTabMotion.park == Animation.linear(duration: 0.01).delay(SmoothTabMotion.fadeOutDuration))
    }

    @Test("fade through: the page you open waits a beat, then fades in and rises on one curve with no overshoot")
    func fadeThroughArrival() {
        #expect(SmoothTabMotion.settle == .spring(response: 0.3, dampingFraction: 1))
        #expect(SmoothTabMotion.handOff == 0.04)
        #expect(SmoothTabMotion.handOff < SmoothTabMotion.fadeOutDuration)
        let arrive = SmoothTabMotion.settle.delay(SmoothTabMotion.handOff)
        for reduceMotion in [false, true] {
            #expect(SmoothTabMotion.fade(arriving: true, style: .fadeThrough, reduceMotion: reduceMotion) == arrive)
            #expect(SmoothTabMotion.transition(arriving: true, style: .fadeThrough, reduceMotion: reduceMotion) == arrive)
        }
        #expect(SmoothTabMotion.motion(arriving: true, style: .fadeThrough, reduceMotion: false) == arrive)
        // The pill answers the tap at once, on the same spring.
        #expect(SmoothTabMotion.bar(style: .fadeThrough, reduceMotion: false) == SmoothTabMotion.settle)
    }

    // MARK: The other styles

    @Test("short slide: both pages travel the way the pill does, 12pt, at full size, on the fade-through's clock")
    func shortSlide() {
        let d = SmoothTabMotion.shortSlide
        #expect(d == 12)
        // Home to wizard: home waits to the left, wizard waited to the right.
        #expect(SmoothTabMotion.hiddenPose(of: .home, toward: .ask, style: .shortSlide, reduceMotion: false)
                == TabPagePose(opacity: 0, scale: 1, x: -d, y: 0))
        #expect(SmoothTabMotion.hiddenPose(of: .ask, toward: .home, style: .shortSlide, reduceMotion: false)
                == TabPagePose(opacity: 0, scale: 1, x: d, y: 0))
        #expect(SmoothTabMotion.entryPose(of: .ask, from: .home, style: .shortSlide, reduceMotion: false)
                == TabPagePose(opacity: 0, scale: 1, x: d, y: 0))
        #expect(SmoothTabMotion.entryPose(of: .ask, from: .degree, style: .shortSlide, reduceMotion: false)
                == TabPagePose(opacity: 0, scale: 1, x: -d, y: 0))
        // The degree page comes in from, and leaves to, the right.
        #expect(SmoothTabMotion.entryPose(of: .degree, from: .home, style: .shortSlide, reduceMotion: false)
                == TabPagePose(opacity: 0, scale: 1, x: d, y: 0))
        #expect(SmoothTabMotion.exitPose(of: .degree, style: .shortSlide, reduceMotion: false)
                == TabPagePose(opacity: 0, scale: 1, x: d, y: 0))
        let arrive = SmoothTabMotion.settle.delay(SmoothTabMotion.handOff)
        #expect(SmoothTabMotion.fade(arriving: true, style: .shortSlide, reduceMotion: false) == arrive)
        #expect(SmoothTabMotion.motion(arriving: true, style: .shortSlide, reduceMotion: false) == arrive)
        #expect(SmoothTabMotion.fade(arriving: false, style: .shortSlide, reduceMotion: false) == SmoothTabMotion.fadeOut)
        #expect(SmoothTabMotion.motion(arriving: false, style: .shortSlide, reduceMotion: false) == SmoothTabMotion.fadeOut)
        #expect(SmoothTabMotion.bar(style: .shortSlide, reduceMotion: false) == SmoothTabMotion.settle)
    }

    @Test("cross-fade fades both pages in place at once; instant moves and animates nothing")
    func crossFadeAndInstant() {
        for pair in Self.pairs {
            for style in [TabTransitionStyle.crossFade, .instant] {
                #expect(SmoothTabMotion.hiddenPose(of: pair.page, toward: pair.selected, style: style,
                                                   reduceMotion: false) == .faded)
            }
        }
        for style in [TabTransitionStyle.crossFade, .instant] {
            #expect(SmoothTabMotion.entryPose(of: .degree, from: .home, style: style, reduceMotion: false) == .faded)
            #expect(SmoothTabMotion.exitPose(of: .degree, style: style, reduceMotion: false) == .faded)
        }
        for arriving in [false, true] {
            #expect(SmoothTabMotion.fade(arriving: arriving, style: .crossFade, reduceMotion: false) == SmoothTabMotion.reducedFade)
            #expect(SmoothTabMotion.transition(arriving: arriving, style: .crossFade, reduceMotion: false) == SmoothTabMotion.reducedFade)
            for reduceMotion in [false, true] {
                #expect(SmoothTabMotion.fade(arriving: arriving, style: .instant, reduceMotion: reduceMotion) == nil)
                #expect(SmoothTabMotion.motion(arriving: arriving, style: .instant, reduceMotion: reduceMotion) == nil)
                #expect(SmoothTabMotion.transition(arriving: arriving, style: .instant, reduceMotion: reduceMotion) == nil)
            }
        }
        #expect(SmoothTabMotion.bar(style: .crossFade, reduceMotion: false) == SmoothTabMotion.reducedFade)
        #expect(SmoothTabMotion.bar(style: .instant, reduceMotion: false) == nil)
        #expect(SmoothTabMotion.bar(style: .instant, reduceMotion: true) == nil)
    }

    @Test("Reduce Motion: no style moves or scales a page, and the pill slides on a plain 0.2s ease")
    func reduceMotion() {
        for style in TabTransitionStyle.allCases {
            for pair in Self.pairs {
                #expect(SmoothTabMotion.hiddenPose(of: pair.page, toward: pair.selected, style: style,
                                                   reduceMotion: true) == .faded, "\(style)")
            }
            for previous in Self.previousTabs {
                #expect(SmoothTabMotion.entryPose(of: .degree, from: previous, style: style, reduceMotion: true) == .faded)
                #expect(SmoothTabMotion.entryPose(of: .ask, from: previous, style: style, reduceMotion: true) == .faded)
            }
            #expect(SmoothTabMotion.exitPose(of: .degree, style: style, reduceMotion: true) == .faded)
            if style != .instant {
                #expect(SmoothTabMotion.bar(style: style, reduceMotion: true) == SmoothTabMotion.reducedFade)
            }
        }
        // The first try cross-fades both ways under Reduce Motion, as it always did.
        #expect(SmoothTabMotion.fade(arriving: true, style: .slide, reduceMotion: true) == SmoothTabMotion.reducedFade)
        #expect(SmoothTabMotion.fade(arriving: false, style: .slide, reduceMotion: true) == SmoothTabMotion.reducedFade)
    }

    // MARK: The wiring

    @Test("a page's fade and its movement are animated separately, each scoped to the pose alone")
    func splitAnimation() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        #expect(bar.contains(
            ".animation(SmoothTabMotion.fade(arriving: shown, style: style, reduceMotion: reduceMotion)) { view in\n"
            + "                view.opacity(pose.opacity)"))
        #expect(bar.contains(
            ".animation(SmoothTabMotion.motion(arriving: shown, style: style, reduceMotion: reduceMotion)) { view in\n"
            + "                view.scaleEffect(pose.scale).offset(x: pose.x, y: pose.y)"))
        // A page mounted on demand comes in from its entry pose and leaves to its exit pose.
        #expect(bar.contains(".transition(.asymmetric("))
        #expect(bar.contains("active: TabPagePoseEffect(pose: SmoothTabMotion.entryPose(\n"
                             + "                                of: page, from: arrivingFrom, style: style, reduceMotion: reduceMotion))"))
        #expect(bar.contains("active: TabPagePoseEffect(pose: SmoothTabMotion.exitPose(\n"
                             + "                                of: page, style: style, reduceMotion: reduceMotion))"))
    }

    /// Raising the page you open was tried and left out (Marco, 2026-12-08:
    /// the slide "isn't actually that bad"): it only changes the switches to
    /// home, and home paints no paper, so on top it veils nothing and the
    /// pages overlap more. The stacking order stays home, ask, more.
    @Test("the pages keep their fixed stacking order: nothing raises the page you open")
    func layering() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        #expect(!bar.contains(".zIndex("))
        let source = try uiSource("ContentView.swift")
        let pages = try #require(source.range(of: "private var tabPages: some View"))
        let body = String(source[pages.lowerBound...].prefix(900))
        #expect(!body.contains(".zIndex("))
        let home = try #require(body.range(of: "dashboardPage"))
        let ask = try #require(body.range(of: "TabPageSlot(.ask"))
        let degree = try #require(body.range(of: "TabPageSlot(.degree"))
        #expect(home.lowerBound < ask.lowerBound && ask.lowerBound < degree.lowerBound)
    }

    @Test("the ask page is built in the tap, before the tab changes, and never built twice for one tap")
    func prepareBeforeSelect() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        let select = try #require(bar.range(of: "private func select(_ tab: SmoothTab)"))
        let selectBody = String(bar[select.lowerBound...].prefix(800))
        let will = try #require(selectBody.range(of: "willSelect(tab)"))
        let set = try #require(selectBody.range(of: "selection = tab"))
        #expect(will.lowerBound < set.lowerBound)

        let source = try uiSource("ContentView.swift")
        #expect(source.contains("SmoothTabBar(selection: $tab, tabs: availableTabs, willSelect: prepareForTab)"))
        let prepare = try #require(source.range(of: "private func prepareForTab(_ next: SmoothTab)"))
        let prepareBody = String(source[prepare.lowerBound...].prefix(900))
        #expect(prepareBody.contains("guard next == .ask else { return }"))
        #expect(prepareBody.contains("if askSnapshot == nil { askArrivesFrom = tab }"))
        #expect(prepareBody.contains("if askSnapshot == nil || askIsFresh { rebuildAskPage() }"))
        // The tab-change handler only builds a page that was never built:
        // after a tap the bar has already done it, so a second build (and the
        // stutter it causes) cannot happen.
        let change = try #require(source.range(of: ".onChange(of: tab) { oldTab, newTab in"))
        let changeBody = String(source[change.lowerBound...].prefix(600))
        #expect(changeBody.contains("guard newTab == .ask, askSnapshot == nil else { return }"))
        #expect(!changeBody.contains("askIsFresh"))
    }

    /// Strips everything a Release build does not compile: the active branch
    /// of every `#if DEBUG`, with its nested blocks, and comment lines.
    private func releaseLines(of source: String) -> String {
        var stack: [(debug: Bool, inElse: Bool)] = []
        var kept: [String] = []
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if") {
                stack.append((debug: trimmed == "#if DEBUG", inElse: false))
                continue
            }
            if trimmed.hasPrefix("#else") {
                if !stack.isEmpty { stack[stack.count - 1].inElse = true }
                continue
            }
            if trimmed.hasPrefix("#endif") {
                _ = stack.popLast()
                continue
            }
            if trimmed.hasPrefix("//") { continue }
            if stack.contains(where: { $0.debug && !$0.inElse }) { continue }
            kept.append(line)
        }
        return kept.joined(separator: "\n")
    }

    @Test("DEBUG builds can switch styles by a launch argument or a hold on the bar; Release has only the slide")
    func debugSwitcherIsDebugOnly() throws {
        let bar = try uiSource("SmoothTabBar.swift")
        #expect(bar.contains("final class TabTransitionLab: ObservableObject"))
        #expect(bar.contains("static let storageKey = \"debugTabTransitionStyleV1\""))
        #expect(bar.contains("TabTransitionStyle.resolve(arguments: ProcessInfo.processInfo.arguments,"))
        #expect(bar.contains(".simultaneousGesture(LongPressGesture(minimumDuration: Self.labHold).onEnded { _ in lab.cycle() })"))
        #expect(bar.contains(".overlay(alignment: .top) { labToast }"))
        #expect(SmoothTabBar.labHold == 0.7)
        // None of it reaches a Release build.
        let release = releaseLines(of: bar)
        #expect(!release.contains("TabTransitionLab"))
        #expect(!release.contains("LongPressGesture"))
        #expect(!release.contains("labToast"))
        #expect(!release.contains("lab."))
        #expect(release.contains("return TabTransitionStyle.recommended"))
        // The helper's own check: a DEBUG-only line is dropped, the #else kept.
        let sample = "a\n#if DEBUG\nb\n#if os(iOS)\nc\n#endif\n#else\nd\n#endif\ne"
        #expect(releaseLines(of: sample) == "a\nd\ne")
    }
}
