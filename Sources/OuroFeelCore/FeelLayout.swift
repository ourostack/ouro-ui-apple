public import CoreGraphics

/// A control (or any element) as the accessibility tree reported it.
public struct FeelElement: Codable, Equatable, Sendable {
    /// The identifier, or the label when there is none.
    public var key: String
    public var type: String
    public var frame: CGRect
    /// The frame of the nearest scroll view around it, if any.
    public var scroll: CGRect?
    /// Whether that scroll view scrolls sideways (a carousel) rather than up and down.
    public var scrollsHorizontally: Bool
    /// When that scroll view scrolls sideways inside one that scrolls up and down (a "Reading Now" row on a shelf), the
    /// frame of the outer one: a cover past the window's side is the row's to excuse, and past its top or bottom the
    /// shelf's (#67).
    public var outerScroll: CGRect? = nil
    /// Whether a pull on its page brought it out from under the page's own bar (``FeelClear/underPageBars(_:chrome:window:)``).
    public var comesClear = false

    public init(key: String, type: String, frame: CGRect, scroll: CGRect? = nil, scrollsHorizontally: Bool = false) {
        self.key = key
        self.type = type
        self.frame = frame
        self.scroll = scroll
        self.scrollsHorizontally = scrollsHorizontally
    }
}

/// Every control lies inside the window.
///
/// XCUITest's `isHittable` and `tap()` accept points past the window's edge on the simulator, where no finger can
/// reach (Gatefold build 19's portrait Fine-Tune panel passed taps this way), so this compares frames and never asks
/// `isHittable`. A control scrolled out of view is fine when the scroll view around it is itself inside the window and
/// the control is off only along the axis it scrolls: a vertical list does not excuse a control off the side. A
/// scroll view marked as scrolling sideways counts as a carousel only while it is under 60% of the window's height, so
/// a list filling a landscape window (wide and short, like a carousel) never excuses a control off the side. Taller
/// than that, it still counts for a control at least half its height when it's shorter than the scroll view it's in: book
/// covers fill their row, which is most of a phone's height in landscape (#67), and a list's switch doesn't fill its list.
public enum FeelLayout {
    /// Half a point of slack for rounding at the window's edge.
    public static let tolerance: CGFloat = 0.5

    public static func check(_ controls: [FeelElement], window: CGRect, pose: String) -> FeelResult {
        let slack = window.insetBy(dx: -tolerance, dy: -tolerance)
        var findings: [FeelFinding] = []
        var counted = 0
        for control in controls where control.frame.width > 0 && control.frame.height > 0 {
            counted += 1
            if slack.contains(control.frame) { continue }
            if let scroll = control.scroll {
                let carousel = control.scrollsHorizontally
                    && (scroll.height < window.height * 0.6
                        || (scroll.height < (control.outerScroll?.height ?? 0) - tolerance && control.frame.height >= scroll.height / 2))
                if slack.contains(scroll) {
                    let across = carousel
                        ? control.frame.minY >= slack.minY && control.frame.maxY <= slack.maxY
                        : control.frame.minX >= slack.minX && control.frame.maxX <= slack.maxX
                    if across { continue }
                } else if carousel, let outer = control.outerScroll, slack.contains(outer),
                          scroll.minX >= slack.minX, scroll.maxX <= slack.maxX {
                    // A carousel the shelf around it has scrolled partly out of view (landscape, say): its sides are
                    // its own to scroll, and its top and bottom the shelf's.
                    continue
                }
            }
            findings.append(FeelFinding(what: "\(control.type) \"\(control.key)\" at \(describe(control.frame)) is outside the "
                + "\(describe(window)) window in \(pose)"))
        }
        let outside = findings.count
        if counted == 0 { findings.append(.couldNotCheck("no controls were seen in \(pose)")) }
        return FeelResult.judged(check: FeelGenre.insideWindow.rawValue, passing: "all \(counted) controls inside the window in \(pose)",
                                 failing: { "\($0) of \(counted) controls outside the window in \(pose)" },
                                 measures: ["controls": Double(counted), "outside": Double(outside)], findings: findings)
    }

    /// Several poses as one result: it passes only if every pose does.
    public static func combine(_ results: [FeelResult]) -> FeelResult {
        let outside = results.reduce(0) { $0 + ($1.measures["outside"] ?? 0) }
        let failed = results.filter { ($0.measures["outside"] ?? 0) > 0 }.count
        return FeelResult.judged(check: FeelGenre.insideWindow.rawValue, passing: "every control inside the window in \(results.count) poses",
                                 failing: { _ in "controls outside the window in \(failed) of \(results.count) poses" },
                                 measures: ["poses": Double(results.count), "outside": outside],
                                 findings: results.flatMap(\.findings), environment: results.first?.environment)
    }

    /// A note for a pose that turned the device to landscape while the window stayed portrait (an app that supports
    /// portrait only): its controls were checked in portrait. Nil when the window turned too, or the pose is not landscape.
    public static func stayedPortrait(window: CGRect, pose: String, deviceLandscape: Bool) -> FeelFinding? {
        guard deviceLandscape, window.height > window.width else { return nil }
        return .note("the app stayed portrait when the device turned to \(pose), so it likely supports portrait only; "
            + "its controls were checked in portrait there", inferred: true)
    }

    static func describe(_ r: CGRect) -> String {
        "(\(FeelResult.number(r.minX)), \(FeelResult.number(r.minY)), \(FeelResult.number(r.width))×\(FeelResult.number(r.height)))"
    }
}
