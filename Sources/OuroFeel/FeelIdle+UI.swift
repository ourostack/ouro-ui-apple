#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
public import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    // MARK: Still while idle

    /// Still while idle (part of the flicker genre): in each pose, with no input for `seconds`, no enabled control and
    /// nothing named in `watch` (identifiers or labels of chrome that is no control: a running head, a page number)
    /// appears, goes or moves, and the status bar neither shows nor hides. Looks at the screen as often as accessibility
    /// snapshots allow (at most every `every` seconds). Call it once the screen has landed. A screen that flips its
    /// chrome several times a second, as Gatefold's reader did on the open iPhone Duo, fails on the first few looks.
    public func stillWhileIdle(for seconds: TimeInterval = 3, every: TimeInterval = 0.1, watch: [String] = [],
                               poses: [FeelPose] = [.current]) -> FeelResult {
        var results: [FeelResult] = []
        let deadline = readyDeadline()
        for pose in poses {
            pose.apply(self)
            // Wait on the check's own look: something it watches on screen, and the app's signal if given. The look
            // that finds it ready is the watch's first, so a screen already there costs no extra look.
            var first: (sample: FeelIdleSample, at: Double)?
            // Taken before that look: a change between it and the second look may be older than the next picture.
            var earliest: CGImage?
            if let never = awaitReady(check: FeelGenre.flicker.rawValue, what: nil, pose: pose.name, until: deadline, look: {
                earliest = seconds >= 0.1 ? picture() : nil
                let at = Date().timeIntervalSinceReferenceDate
                let sample = idleSample(at: 0, watch: Set(watch))
                first = (sample, at)
                return FeelReadyLook(content: sample.elements.count, signal: readySignal)
            }) {
                results.append(never)
                continue
            }
            // Between the first look and the second, so what those two agree on is what the picture shows. A window too
            // short to be a watch only times one look.
            let start = Date().timeIntervalSinceReferenceDate
            let before = seconds >= 0.1 ? picture() : nil
            var samples = FeelIdle.watch(for: seconds, every: every, now: { Date().timeIntervalSinceReferenceDate },
                                         first: first, look: { self.idleSample(at: $0, watch: Set(watch)) },
                                         pause: { self.pause($0) })
            let kept = stillDrawn(in: &samples, before: [earliest, before], start: first?.at ?? start, watch: Set(watch))
            results.append(FeelIdle.check(samples, stillDrawn: kept, pose: pose.name))
            // On a line of its own, which feel-phones.yml turns into a warning: VoiceOver reads the same tree, so a real
            // app that does this loses the control for the people who need it.
            if !kept.isEmpty { print("[ouro-feel] accessibility only: \(kept.sorted().joined(separator: ", ")) in \(pose.name)") }
        }
        #if os(iOS)
        if poses.contains(where: { $0.orientation != nil }) { FeelPose.portrait.apply(self) }
        #endif
        guard results.count > 1 else { return results.first ?? FeelIdle.check([], pose: "no pose") }
        let failed = results.filter { !$0.passed }.count
        let changes = results.reduce(0) { $0 + ($1.measures["changes"] ?? 0) }
        return FeelResult.judged(check: FeelGenre.flicker.rawValue,
                                 passing: "still while idle in \(results.count) poses",
                                 failing: { _ in "not still while idle in \(failed) of \(results.count) poses" },
                                 measures: ["poses": Double(results.count), "changes": changes],
                                 findings: results.flatMap(\.findings))
    }

    /// What accessibility lost or gained once, and the screen did not: takes a picture and one look more, and compares
    /// each such place with the pictures from `before` and after the first look. When that look is the first to differ,
    /// the picture may be older than the change, so it takes another of each, up to three times.
    private func stillDrawn(in samples: inout [FeelIdleSample], before: [CGImage?], start: Double, watch: Set<String>) -> Set<String> {
        let before = before.compactMap { $0 }
        func names(_ sample: FeelIdleSample) -> Set<String> { Set(sample.elements.keys) }
        guard before.count == 2, let last = samples.last, samples.contains(where: { names($0) != names(last) }),
              let window = readScreen().map(Self.mainWindow) else { return [] }
        var after: CGImage?
        for _ in 0..<3 {
            after = picture()
            samples.append(idleSample(at: Date().timeIntervalSinceReferenceDate - start, watch: watch))
            if names(samples[samples.count - 1]) == names(samples[samples.count - 2]) { break }
        }
        guard let after else { return [] }
        return Set(FeelIdle.changedOnce(samples, pictureFirst: true).filter { _, place in
            let now = Self.gray(in: place, of: after, window: window)
            return before.allSatisfy { FeelIdle.looksSame(Self.gray(in: place, of: $0, window: window), now) }
        }.keys)
    }

    func idleSample(at: Double, watch: Set<String>) -> FeelIdleSample {
        var found: [FeelElement] = []
        var window = CGRect.zero
        if let root = readScreen(blankCounts: true) {
            window = Self.mainWindow(root)
            func walk(_ node: any XCUIElementSnapshot) {
                // Read once, up front: `&&` and `||` take their right side as a closure, and a closure that captures
                // the snapshot fails a Release build ("sending 'node' risks causing data races").
                let type = node.elementType, identifier = node.identifier, label = node.label, enabled = node.isEnabled
                // A status bar, the system's or one in the app's own tree, is read on its own below (whether it
                // shows); what is in it is not the app's to keep still.
                if type == .statusBar { return }
                let named = watch.contains(identifier) || watch.contains(label)
                if named || (Self.controlTypes.contains(type) && enabled) {
                    var key = named && !watch.contains(identifier) ? label : Self.key(node)
                    if key.isEmpty { key = FeelIdle.unnamed(Self.name(type)) }
                    found.append(FeelElement(key: key, type: Self.name(type), frame: node.frame))
                }
                for child in node.children { walk(child) }
            }
            walk(root)
        }
        return FeelIdle.sample(at: at, found: found, window: window, statusBar: statusBarShows())
    }

    /// Whether the status bar shows now; nil where there is none to read.
    func statusBarShows() -> Bool? {
        #if os(iOS)
        for bar in [app.statusBars.firstMatch, XCUIApplication(bundleIdentifier: "com.apple.springboard").statusBars.firstMatch] {
            if bar.exists {
                let f = bar.frame
                return f.width > 0 && f.height > 0
            }
        }
        return false
        #else
        return nil
        #endif
    }
}
#endif
