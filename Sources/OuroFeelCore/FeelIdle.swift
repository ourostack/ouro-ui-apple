public import CoreGraphics

/// One look at the screen while nothing touches it: where each control and piece of chrome is, by key, and whether
/// the status bar shows (nil when it could not be read).
public struct FeelIdleSample: Codable, Equatable, Sendable {
    public var at: Double
    public var elements: [String: CGRect]
    public var statusBar: Bool?

    public init(at: Double, elements: [String: CGRect], statusBar: Bool?) {
        self.at = at
        self.elements = elements
        self.statusBar = statusBar
    }
}

extension FeelIdleSample {
    /// Only what the app draws in its window: an element that does not show in `window` (a web view's content past
    /// the edge, a pager's next page) is dropped, so it can come and go unseen. With no window (`.zero`), all stay.
    public func shown(in window: CGRect) -> FeelIdleSample {
        guard window.width > 0, window.height > 0 else { return self }
        return FeelIdleSample(at: at, elements: elements.filter { FeelCover.visible($0.value, in: window) }, statusBar: statusBar)
    }
}

/// Still while idle, part of the flicker genre: with no input, nothing on screen changes. No control or piece of
/// chrome appears, goes or moves, and the status bar neither shows nor hides. From Gatefold's reader on the open
/// iPhone Duo (Ari, 2026-11-15), whose close button and status bar took turns several times a second with no touch, as
/// a layout loop: the status bar changes the safe area, which moves the chrome, which flips the status bar again.
/// Start sampling once the screen has landed; any change after that is a failure.
public enum FeelIdle {
    /// Movement of half a point or less is rounding, not a move.
    public static let tolerance: CGFloat = 0.5

    /// The name a control with no identifier and no label gets in a report: its kind, so it can be told apart.
    public static func unnamed(_ kind: String) -> String { "a \(kind) with no name" }

    /// One look, from what the walk found in tree order (each element's key and frame): only what shows in `window`,
    /// and each name once, two with one name (two "Close" buttons) told apart by order, "#2" on. What is past the edge
    /// is dropped before it is named, so a control arriving out of sight never renames one on screen.
    public static func sample(at: Double, found: [FeelElement], window: CGRect, statusBar: Bool?) -> FeelIdleSample {
        var elements: [String: CGRect] = [:]
        let windowKnown = window.width > 0 && window.height > 0
        for element in found where element.frame.width > 0 && element.frame.height > 0 {
            if windowKnown && !FeelCover.visible(element.frame, in: window) { continue }
            var key = element.key
            if elements[key] != nil {
                var n = 2
                while elements["\(key) #\(n)"] != nil { n += 1 }
                key = "\(key) #\(n)"
            }
            elements[key] = element.frame
        }
        return FeelIdleSample(at: at, elements: elements, statusBar: statusBar)
    }

    /// Where a move went, to a tenth of a point, since a move of just over half a point counts: a page that "moved
    /// 1 times" and nothing more left its reader to guess how far (anyhoo#419).
    static func move(from: CGRect, to: CGRect) -> String {
        func n(_ v: CGFloat) -> String { FeelResult.number((Double(v) * 10).rounded() / 10) }
        func at(_ f: CGRect) -> String { "x \(n(f.minX)), y \(n(f.minY)), \(n(f.width))×\(n(f.height)) pt" }
        return ", last from \(at(from)) to \(at(to))"
    }

    static func place(_ frame: CGRect) -> String {
        func n(_ v: CGFloat) -> String { FeelResult.number(Double(v.rounded())) }
        return "at x \(n(frame.minX)), y \(n(frame.minY)), \(n(frame.width))×\(n(frame.height)) pt"
    }

    /// The looks `check` needs to judge a screen.
    public static let leastLooks = 3
    @available(*, deprecated, message: "A watch ends by its number of looks, not by a multiple of its window.")
    public static let lookCapFactor = 3.0

    /// Looks at the screen with no input for `seconds`, at most every `every` seconds, and on until it has
    /// `leastLooks` looks, however slow each was: one look of 9.8 s once used up a 3 s watch and its time cap (#375).
    /// A window under a tenth of a second is no watch but a way to time one look, and takes just one. `now` reads the
    /// clock in seconds, `look` takes one look (given its time since the start) and `pause` waits.
    public static func watch(for seconds: Double, every: Double, now: () -> Double,
                             look: (Double) -> FeelIdleSample, pause: (Double) -> Void) -> [FeelIdleSample] {
        watch(for: seconds, every: every, now: now, first: nil, look: look, pause: pause)
    }

    /// The same watch, starting from a look already taken: `first` is that look and the clock time it was taken, as
    /// the wait for content takes it, so a watch whose content was already there costs no extra look.
    public static func watch(for seconds: Double, every: Double, now: () -> Double,
                             first: (sample: FeelIdleSample, at: Double)?,
                             look: (Double) -> FeelIdleSample, pause: (Double) -> Void) -> [FeelIdleSample] {
        var samples: [FeelIdleSample] = []
        let start = first?.at ?? now()
        if var sample = first?.sample {
            sample.at = 0
            samples.append(sample)
            let rest = every - (now() - start)
            if rest > 0 { pause(rest) }
        }
        while now() - start < seconds || (seconds >= 0.1 && samples.count < leastLooks) {
            let began = now()
            samples.append(look(began - start))
            let rest = every - (now() - began)
            if rest > 0 { pause(rest) }
        }
        return samples
    }

    /// What came or went once and stayed that way, with its frame: the changes a picture from between the first two
    /// looks and one from between the last two can judge, since the looks on each side of a picture agree about it.
    /// Accessibility can lose a control that is still drawn: a simulator's lost Poopalz's whole tab bar while its film
    /// shows the bar standing still (poopalz run 51311638050, 2026-12-23).
    public static func changedOnce(_ samples: [FeelIdleSample]) -> [String: CGRect] {
        changedOnce(samples, pictureFirst: false)
    }

    /// The same, where `pictureFirst` says one was taken before the first look too, so a change by the second look can
    /// be judged.
    public static func changedOnce(_ samples: [FeelIdleSample], pictureFirst: Bool) -> [String: CGRect] {
        guard samples.count > leastLooks else { return [:] }
        var once: [String: CGRect] = [:]
        for key in Set(samples.flatMap(\.elements.keys)) {
            let frames = samples.map { $0.elements[key] }
            let changes = (1..<frames.count).filter { (frames[$0] == nil) != (frames[$0 - 1] == nil) }
            guard changes.count == 1, changes[0] >= (pictureFirst ? 1 : 2), changes[0] <= frames.count - 2 else { continue }
            let there = frames.compactMap { $0 }
            if let place = there.first, there.allSatisfy({ $0 == place }) { once[key] = place }
        }
        return once
    }

    /// Whether two gray pictures of one place show the same thing: under one point in a hundred looks different.
    public static func looksSame(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard !a.isEmpty, a.count == b.count else { return false }
        return zip(a, b).count { abs(Int($0) - Int($1)) > 16 } * 100 < a.count
    }

    public static func check(_ samples: [FeelIdleSample], pose: String) -> FeelResult {
        check(samples, stillDrawn: [], pose: pose)
    }

    /// The same check, where `stillDrawn` names what came or went in accessibility while the picture of its place stayed
    /// the same. Nothing changed on screen, so it is noted, not failed.
    public static func check(_ samples: [FeelIdleSample], stillDrawn: Set<String>, pose: String) -> FeelResult {
        var findings: [FeelFinding] = []
        var appeared: [String: Int] = [:], moved: [String: Int] = [:], last: [String: CGRect] = [:]
        var lastMove: [String: (from: CGRect, to: CGRect)] = [:]
        var statusFlips = 0
        for (before, after) in zip(samples, samples.dropFirst()) {
            for key in Set(before.elements.keys).union(after.elements.keys) {
                switch (before.elements[key], after.elements[key]) {
                case let (a?, b?):
                    if abs(a.minX - b.minX) > tolerance || abs(a.minY - b.minY) > tolerance
                        || abs(a.width - b.width) > tolerance || abs(a.height - b.height) > tolerance {
                        moved[key, default: 0] += 1
                        lastMove[key] = (a, b)
                    }
                case (nil, let b?): appeared[key, default: 0] += 1; last[key] = b
                case (let a?, nil): appeared[key, default: 0] += 1; last[key] = a
                default: break
                }
            }
            if let a = before.statusBar, let b = after.statusBar, a != b { statusFlips += 1 }
        }
        for key in stillDrawn { appeared[key] = nil }
        /// Which way it went, for one change: gone at the end, or there at the end.
        func way(_ key: String) -> String {
            guard appeared[key] == 1 else { return "" }
            return samples.last?.elements[key] == nil ? " (it went)" : " (it came)"
        }
        let span = (samples.last?.at ?? 0) - (samples.first?.at ?? 0)
        let over = "over \(FeelResult.number((span * 10).rounded() / 10)) s with no input in \(pose)"
        for key in appeared.keys.sorted() {
            let at = last[key].map { ", " + place($0) } ?? ""
            findings.append(FeelFinding(what: "\"\(key)\" appeared or went \(appeared[key]!) times\(way(key)) \(over)\(at)"))
        }
        for key in stillDrawn.sorted() {
            let went = samples.last?.elements[key] == nil
            findings.append(.note("\"\(key)\" \(went ? "went" : "came") in accessibility only: its place on screen looked the same before and after in \(pose)"))
        }
        for key in moved.keys.sorted() {
            let how = lastMove[key].map { move(from: $0.from, to: $0.to) } ?? ""
            findings.append(FeelFinding(what: "\"\(key)\" moved \(moved[key]!) times \(over)\(how)"))
        }
        if statusFlips > 0 { findings.append(FeelFinding(what: "the status bar showed or hid \(statusFlips) times \(over)")) }
        let changes = appeared.values.reduce(0, +) + moved.values.reduce(0, +) + statusFlips
        if samples.count < leastLooks {
            findings.append(.couldNotCheck("only \(samples.count) looks at the screen in \(pose); it takes at least 3"))
        } else if samples.allSatisfy({ $0.elements.isEmpty }) {
            findings.append(.couldNotCheck("no controls or chrome were on screen in \(pose)"))
        }
        if !samples.contains(where: { $0.statusBar != nil }), samples.count >= 3 {
            findings.append(.note("the status bar could not be read in \(pose), so only the controls and chrome were watched"))
        }
        let keys = Set(samples.flatMap(\.elements.keys)).count
        return FeelResult.judged(check: FeelGenre.flicker.rawValue,
                                 passing: "still while idle: \(keys) controls held still in \(samples.count) looks \(over)",
                                 failing: { _ in "not still while idle: \(changes) changes \(over)" },
                                 measures: ["samples": Double(samples.count), "elements": Double(keys), "changes": Double(changes),
                                            "seconds": (span * 1000).rounded() / 1000],
                                 findings: findings)
    }
}
