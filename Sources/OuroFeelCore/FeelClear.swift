public import CoreGraphics

/// A piece of chrome on screen: the system's status area, a bar, a rail of tabs, or a control floating over the page.
public struct FeelChrome: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// The clock, battery and signal, wherever the device puts them: along the top, or a column at the side. On a
        /// Mac, the window's close, minimize and zoom buttons.
        case status = "status area"
        /// The app's bars: navigation, tabs, toolbars.
        case bar
        /// A control outside every scroll view that sits over one.
        case floating = "floating control"
    }

    /// The key of a Mac window's close, minimize and zoom buttons.
    public static let windowControls = "window controls"
    /// The label of the handle at the top of a sheet. iOS draws it and places it, so where it sits is not the app's.
    static let sheetGrabber = "Sheet Grabber"

    public var kind: Kind
    public var key: String
    public var frame: CGRect

    public init(kind: Kind, key: String, frame: CGRect) {
        self.kind = kind
        self.key = key
        self.frame = frame
    }

    /// Whether it runs across the page (over ``FeelClear/across`` of its width): the window, or one page of an open iPhone
    /// Duo. Content scrolls away under such a bar and comes out the other side; beside a column, a rail or a button, a row
    /// stays covered at that spot wherever the page is scrolled, or needs moving to be read.
    func spans(_ page: CGRect) -> Bool { FeelClear.runs(frame, across: page) }
}

/// The colours down the screen beside a column or a rail, between it and the screen's edge: one sample a point, top down.
/// What is behind the glass shows there with nothing drawn over it.
public struct FeelStrip: Codable, Equatable, Sendable {
    public var chrome: FeelChrome
    public var top: CGFloat
    /// Red, green and blue, 0 to 255, for each point down.
    public var colours: [[UInt8]]

    /// The same heights read a few points nearer the piece; empty when there was no room to.
    public var beside: [[UInt8]] = []

    public init(chrome: FeelChrome, top: CGFloat, colours: [[UInt8]]) {
        self.chrome = chrome
        self.top = top
        self.colours = colours
    }

    /// How far above the frame it reports the iOS keyboard's glass can begin.
    public static let keyboardGlass: CGFloat = 70

    /// Only what is above the keyboard, when one is up. It draws over the tabs, and the gaps between its keys would read as
    /// rows of the page ending there.
    public func above(keyboardTop: CGFloat?) -> FeelStrip {
        guard let keyboardTop else { return self }
        let shown = max(Int(keyboardTop - Self.keyboardGlass - top), 0)
        var strip = self
        strip.colours = Array(colours.prefix(shown))
        strip.beside = Array(beside.prefix(shown))
        return strip
    }

    /// Where one flat colour stops and another starts, in points down the screen. Both sides must be flat for
    /// ``flat`` points, so a photo, a gradient or words never count: only a bar, a row or a card that ends there.
    /// With ``beside``, only an edge level across both columns counts: a sheet's own round corner slopes away.
    func edges() -> [CGFloat] {
        let level = beside.isEmpty ? nil : Self.edges(beside)
        return Self.edges(colours).filter { edge in level?.contains { abs($0 - edge) <= 2 } ?? true }.map { top + CGFloat($0) }
    }

    private static func edges(_ colours: [[UInt8]]) -> [Int] {
        var found: [Int] = []
        var i = flat
        while i + flat <= colours.count {
            let above = colours[(i - flat)..<(i - 1)], below = colours[(i + 1)..<(i + flat)]
            if even(above), even(below), let a = above.last, let b = below.first, apart(a, b) > step {
                found.append(i)
                i += flat
            } else {
                i += 1
            }
        }
        return found
    }

    /// How many points of one colour make a side flat, how far its samples may differ, and how far apart two flat
    /// colours must be to be an edge a person sees (each on the channel that differs most).
    static let flat = 6, evenness = 6, step = 20

    static func even(_ run: ArraySlice<[UInt8]>) -> Bool {
        guard let first = run.first else { return false }
        return run.allSatisfy { apart($0, first) <= evenness }
    }

    static func apart(_ a: [UInt8], _ b: [UInt8]) -> Int { zip(a, b).map { abs(Int($0) - Int($1)) }.max() ?? 0 }
}

/// Content keeps clear of the chrome, under the content is the canvas: no words and no control sit under the status
/// area, a rail of tabs or a floating control, on any screen shape.
///
/// Unlike ``FeelCover``, which judges the chrome a test names, this is given every piece of chrome the reader found, so
/// an app cannot pass by leaving one out.
///
/// From Poopalz on an iPhone Duo's cover screen, 2026-12-22: the clock ran over the edge of the title bar, the rows ran
/// under the rail of tabs, and the + sat on "Your pals (3)". A tour had photographed all three, and passed.
public enum FeelClear {
    /// Frames that overlap by a point or less (rounding, a shared edge) do not cover each other.
    public static let tolerance: CGFloat = 1
    /// Text this short is not words anyone can read. Apps put a value for their tests in text 1 pt tall at the top of the
    /// screen; 44 of those in one reader read as content under the clock (anyhoo run 51320886122).
    public static let unreadable: CGFloat = 3
    /// The share of the width from which chrome is a bar that content may scroll under: the width of the window or of the
    /// scroll view beneath, less the clock's column where the clock is at the side.
    public static let across: CGFloat = 0.8

    /// The field you're typing in is above the keyboard, all of it: its box, and its error or description. Where it is too
    /// tall for the room, what is judged is the line being typed with the most that fits under it. One the person has
    /// scrolled away from since they typed is left alone.
    public static func underKeyboard(_ fields: [FeelPaintedField], keyboardTop: CGFloat, pose: String) -> [FeelFinding] {
        fields.filter { !$0.scrolled }.compactMap { field in
            let room = keyboardTop - field.roomTop
            guard let kept = field.kept(in: room) else {
                guard field.frame.maxY > keyboardTop + tolerance else { return nil }
                return .couldNotCheck("the field you're typing in is taller than the room above the keyboard and doesn't say where its line is, in \(pose)")
            }
            let under = kept.upperBound - keyboardTop
            guard under > tolerance else { return nil }
            if kept.lowerBound >= keyboardTop { return FeelFinding(what: "the field you're typing in is wholly under the keyboard in \(pose)") }
            let fits = kept.lowerBound <= field.frame.minY && kept.upperBound >= field.frame.maxY
            return FeelFinding(what: "the field you're typing in is under the keyboard by \(Int(under.rounded())) pt, "
                + (fits ? "counting its box, error and description" : "counting what fits of it with the line you're typing") + ", in \(pose)")
        }
    }

    /// A field that a floating keyboard covers. Whoever put the keyboard there can move it, so it is neither a fault nor a pass.
    public static func underFloatingKeyboard(_ fields: [CGRect], keyboard: CGRect, pose: String) -> FeelFinding? {
        guard fields.contains(where: { $0.insetBy(dx: tolerance, dy: tolerance).intersects(keyboard) }) else { return nil }
        return .couldNotCheck("a floating keyboard covers the field you're typing in, in \(pose): move the keyboard off it")
    }

    /// How close to the keyboard a field in a page that scrolls can be before a box or words it doesn't speak of may be
    /// under the keys. iOS leaves the line it scrolls clear right above them.
    public static let unsaid: CGFloat = 120

    /// A field has the keyboard and doesn't say what it draws: an app's own, or Ouro HX's in an app that wasn't started
    /// with `launch()`. Its line under the keys is a fault in a page that doesn't scroll, and can't be
    /// judged in one that does, because it can't say that the person scrolled it there. One of several lines that starts
    /// above the keys and runs on under them can't be judged, because nothing says which line you're on. One just above them can't be
    /// judged in a page that scrolls, and belongs there in one that doesn't: a composer pinned over the keys, a search
    /// field in a bar.
    /// - Parameters:
    ///   - scrolls: whether it is in a page that scrolls, and may draw more than its frame.
    ///   - moves: whether a page that scrolls can have taken it under the keys; `scrolls` when nil. A search field's frame is
    ///     all it draws, wherever it is.
    ///   - manyLines: whether it holds several lines, which it scrolls itself, so the frame isn't the line you're typing.
    public static func unsaidUnderKeyboard(_ line: CGRect, scrolls: Bool = true, moves: Bool? = nil, manyLines: Bool = false, keyboardTop: CGFloat, pose: String) -> FeelFinding? {
        if line.maxY > keyboardTop + tolerance {
            if manyLines, line.minY < keyboardTop - tolerance {
                return .couldNotCheck("the text you're typing in runs on under the keyboard and doesn't say which line you're on, so it wasn't judged in \(pose): draw an element for it (the guide's \"content keeps clear of the chrome\"), or name it in ignoring:")
            }
            let under = "the field you're typing in is under the keyboard by \(Int((line.maxY - keyboardTop).rounded())) pt"
            // iOS scrolls the line clear itself, so on a page that scrolls the person may have moved it since.
            return moves ?? scrolls ? .couldNotCheck("\(under) and doesn't say whether you scrolled it there, in \(pose): type a letter before you look, or name it in ignoring:")
                : FeelFinding(what: "\(under) in \(pose)")
        }
        guard scrolls, line.maxY > keyboardTop - unsaid else { return nil }
        return .couldNotCheck("the field you're typing in is just above the keyboard and doesn't say what it draws, so its box, error and description weren't judged in \(pose): start the app with launch(), or draw an element for a field of your own (the guide's \"content keeps clear of the chrome\")")
    }

    /// - Parameters:
    ///   - content: the words and controls on screen that are not chrome, each with the scroll view around it.
    ///   - chrome: every piece of chrome found.
    ///   - strips: the colours beside each column or rail. A row's words can keep clear of the tabs while its colour runs
    ///     under them, and no frame says so.
    ///   - statusRead: false when the status area could not be read, which is never a pass.
    public static func check(content: [FeelElement], chrome: [FeelChrome], strips: [FeelStrip] = [], window: CGRect, statusRead: Bool = true,
                             pose: String) -> FeelResult {
        // What a scroll view shows of an item is only what lies inside it.
        let shown = content.compactMap { showing($0, window) }
        let pieces = chrome.filter { $0.key != FeelChrome.sheetGrabber && FeelCover.visible($0.frame, in: window) }
        let room = besideTheClock(pieces, window)
        var findings: [FeelFinding] = []
        for piece in pieces {
            for item in shown {
                guard let area = covered(item.frame, by: piece, window) else { continue }
                // A list may pass under a bar that runs across its page; nothing else may be under one.
                // On a Mac that bar is the toolbar, with the window's controls in its corner.
                if item.scroll != nil, spans(piece, with: pieces, room) || behindBar(area, pieces, room) { continue }
                if item.comesClear, isPageBar(piece, over: area, of: item, pieces, room) { continue }
                findings.append(FeelFinding(what: "\(item.type) \"\(item.key)\" is under the \(name(piece)) by "
                    + "\(size(area)) pt in \(pose)"))
            }
        }
        for status in pieces where status.kind == .status {
            for piece in pieces where piece.kind == .floating {
                guard let area = covered(piece.frame, by: status, window) else { continue }
                findings.append(FeelFinding(what: "the \(name(piece)) is under the \(name(status)) by "
                    + "\(size(area)) pt in \(pose)"))
            }
        }
        for strip in strips {
            let edges = strip.edges()
            if edges.isEmpty { continue }
            findings.append(FeelFinding(what: "a bar, a row or a card ends behind the \(name(strip.chrome)), at "
                + "\(edges.map { FeelResult.number($0.rounded()) }.joined(separator: ", ")) pt down, in \(pose)", inferred: true))
        }
        let covered = findings.count
        if shown.isEmpty { findings.append(.couldNotCheck("no words or controls were on screen in \(pose)")) }
        if !statusRead { findings.append(.couldNotCheck("the status area could not be read in \(pose)")) }
        return FeelResult.judged(check: FeelCheck.clearOfChrome.name,
                                 passing: "all \(shown.count) pieces of content keep clear of \(pieces.count) pieces of chrome in \(pose)",
                                 failing: { "\($0 == 1 ? "1 thing is" : "\($0) things are") under the chrome in \(pose)" },
                                 measures: ["content": Double(shown.count), "chrome": Double(pieces.count), "covered": Double(covered)],
                                 findings: findings)
    }

    /// Whether a bar's frame is thin enough to be one: a real bar is thin one way, across or down.
    public static func isThin(_ bar: CGRect, in window: CGRect) -> Bool {
        bar.width < window.width * 0.4 || bar.height < window.height * 0.4
    }

    /// Whether a control covers the whole page beneath it, so it is a layer over that page and no chrome floating on it. A
    /// scroll view that takes up less than 60% of the window's height is a strip in a page, which a button only hides, and a
    /// button over the whole window hides everything there is, whichever page it is looked at from.
    public static func isLayer(_ control: CGRect, over scroll: CGRect, in window: CGRect) -> Bool {
        scroll.height >= window.height * 0.6 && !runs(scroll, across: window) && !runs(control, across: window)
            && control.insetBy(dx: -tolerance, dy: -tolerance).contains(scroll)
    }

    /// The clock, battery and signal where they are drawn, which is in the upper half of the screen. SpringBoard can report
    /// them half a turn round: on an iPhone Duo open and taller than wide, at the bottom left while they are drawn at the
    /// top right (iOS 27.1, run 52054478938). Parts in the lower half of `bar`, the status bar's own frame, are turned back.
    public static func rightWayUp(_ parts: [CGRect], in bar: CGRect) -> [CGRect] {
        guard parts.reduce(CGRect.null, { $0.union($1) }).midY > bar.midY else { return parts }
        return parts.map { CGRect(x: bar.minX + bar.maxX - $0.maxX, y: bar.minY + bar.maxY - $0.maxY, width: $0.width, height: $0.height) }
    }

    /// Whether a status bar claims the whole of a screen held wide, but as if it were upright, as SpringBoard gives the open
    /// iPhone Duo's (669 x 951 pt while the window is 951 x 669, run 52210824863). Only a screen with room for two pages
    /// counts: a phone's, held wide, hides its clock.
    public static func isOnItsSide(_ bar: CGRect, in window: CGRect) -> Bool {
        window.width > window.height && window.height >= 600
            && abs(bar.width - window.height) <= tolerance && abs(bar.height - window.width) <= tolerance
    }

    /// The parts of a status bar that ``isOnItsSide(_:in:)``, a quarter turn to where they are drawn. ``rightWayUp(_:in:)``
    /// puts right a screen held the other way.
    public static func turned(_ parts: [CGRect], into window: CGRect) -> [CGRect] {
        parts.map { CGRect(x: window.maxX - $0.maxY, y: window.minY + $0.minX, width: $0.height, height: $0.width) }
    }

    /// An iPad's status bar and its parts, along the top of the window where they are drawn. SpringBoard gives them as if the
    /// iPad were upright: a strip down one side of a 1032 x 1376 pt screen while the window is 1376 x 1032, or along the foot
    /// with the iPad upside down (iOS 26.5, run 52444380807). Nil for any other bar, and for a phone's, which hides when turned.
    public static func alongTheTop(_ bar: CGRect, parts: [CGRect], in window: CGRect) -> (bar: CGRect, parts: [CGRect])? {
        guard min(window.width, window.height) >= 600 else { return nil }
        let turn: (CGRect) -> CGRect
        if window.width > window.height, abs(bar.height - window.width) <= tolerance, bar.width < window.height * 0.2 {
            if abs(bar.minX) <= tolerance {
                turn = { CGRect(x: window.maxX - $0.maxY, y: window.minY + $0.minX, width: $0.height, height: $0.width) }
            } else if abs(bar.maxX - window.height) <= tolerance {
                turn = { CGRect(x: window.minX + $0.minY, y: window.minY + window.height - $0.maxX, width: $0.height, height: $0.width) }
            } else {
                return nil
            }
        } else if window.height > window.width, abs(bar.width - window.width) <= tolerance, bar.height < window.height * 0.2,
                  abs(bar.maxY - window.height) <= tolerance {
            turn = { CGRect(x: window.maxX - $0.maxX, y: window.maxY - $0.maxY, width: $0.width, height: $0.height) }
        } else {
            return nil
        }
        return (turn(bar), parts.map(turn))
    }

    /// An iPad's status bar and its parts where an app in a floating window has them, in the coordinates of the app's own
    /// snapshot. The snapshot places the app as if its window filled the screen, at its full size, while SpringBoard gives the
    /// bar on the screen: compared as they are, a button 79 pt down the screen is under the clock (iOS 26.5, run 52871155000).
    /// `shown` is where the window is on the screen, and `window` the same window in the snapshot. The bar can lie outside
    /// `window`. Nil for a bar that doesn't run along the whole top of the screen, such as the empty one iPadOS keeps in each window.
    public static func overFloatingWindow(_ bar: CGRect, parts: [CGRect], screen: CGSize, shown: CGRect, window: CGRect)
        -> (bar: CGRect, parts: [CGRect])? {
        guard shown.width > 0, shown.height > 0 else { return nil }
        let long = max(screen.width, screen.height), short = min(screen.width, screen.height)
        for size in [CGSize(width: long, height: short), CGSize(width: short, height: long)] {
            let whole = CGRect(origin: .zero, size: size)
            let isOnTop = abs(bar.minX) <= tolerance && abs(bar.minY) <= tolerance && abs(bar.width - size.width) <= tolerance
                && bar.height < size.height * 0.2
            guard let top = isOnTop ? (bar, parts) : alongTheTop(bar, parts: parts, in: whole) else { continue }
            let across = window.width / shown.width, down = window.height / shown.height
            func inside(_ frame: CGRect) -> CGRect {
                CGRect(x: window.minX + (frame.minX - shown.minX) * across, y: window.minY + (frame.minY - shown.minY) * down,
                       width: frame.width * across, height: frame.height * down)
            }
            return (inside(top.0), top.1.map(inside))
        }
        return nil
    }

    /// Whether an item's frame only reaches under the clock's column, with nothing of the item drawn there: a list's row
    /// ends before the column, but its frame runs on to the screen's edge (Anyhoo on the iPhone Duo's cover, 2026-12-24).
    /// Everything around the clock's own parts must be one flat colour, ``room`` points to each side included, and the
    /// same colour as just above or below the item: a filled button is flat too. An item small enough to hide behind a
    /// part counts as drawn, and so does one whose middle is in the column: iOS fades what is drawn there, so a Close
    /// button can leave nothing to see (Poopalz's drawing sheet, run 51963283978).
    ///
    /// - Parameters:
    ///   - item: what shows of the item.
    ///   - parts: the clock, battery and signal, which are drawn over whatever is there.
    ///   - colour: red, green and blue, 0 to 255, at a point of the screen; nil outside the picture.
    public static func nothingDrawn(of item: CGRect, under status: CGRect, parts: [CGRect], colour: (CGPoint) -> [UInt8]?) -> Bool {
        let area = item.intersection(status.insetBy(dx: -room, dy: 0))
        guard !area.isNull else { return true }
        if (status.minX...status.maxX).contains(item.midX), item.midY <= status.maxY { return false }
        let drawnOver = parts.map { $0.insetBy(dx: -4, dy: -4) } + [batteryRing(parts, in: status)].compactMap(\.self)
        if drawnOver.contains(where: { $0.contains(item) }) { return false }
        var first: [UInt8]?
        for y in stride(from: area.minY + 0.5, to: area.maxY, by: 1) {
            for x in stride(from: area.minX + 0.5, to: area.maxX, by: 1) {
                let point = CGPoint(x: x, y: y)
                if drawnOver.contains(where: { $0.contains(point) }) { continue }
                guard let seen = colour(point) else { continue }
                if let first { if FeelStrip.apart(first, seen) > FeelStrip.evenness { return false } } else { first = seen }
            }
        }
        guard let first else { return false }
        let around = [area.minY - 3, area.maxY + 3].flatMap { y in
            stride(from: area.minX + 0.5, to: area.maxX, by: 4).map { CGPoint(x: $0, y: y) }
        }.filter { point in !drawnOver.contains { $0.contains(point) } }.compactMap(colour)
        return around.isEmpty || around.contains { FeelStrip.apart(first, $0) <= FeelStrip.evenness }
    }

    /// What shows of an item that scrolls behind a row pinned over its page, such as "Saved copy" and its Close: the part
    /// above the control, the part below it, or both. The row lies inside the scroll view's own frame, so only the picture
    /// says that the page is cut off below it (#507).
    ///
    /// The item is cut only when words that don't scroll stand beside the control, nothing else is drawn at its height from
    /// one side of the window to the other, and one of the page's own lines would have shown there if the row let the page
    /// through. A lone button over the page is no such row. A line's frame can be wider than its words, so a label that runs
    /// the width of the page with its only words under the control is still taken for a line that would have shown, and so is one that has scrolled out of
    /// a smaller scroll view inside the page's.
    ///
    /// The top and bottom of a line are often blank, so a line that only just reaches behind the control is looked for over
    /// the half of it nearest the control: a see-through row shows its letters there, and a solid one hides them.
    /// Where a solid row ends before that half does, or only a tall item is behind it, nothing proves the row, and the item
    /// still counts as covered.
    ///
    /// - Parameters:
    ///   - lines: the words that scroll (``linesOnScreen(_:window:)``).
    ///   - row: the words that don't scroll.
    ///   - others: everything else that is drawn over the page.
    ///   - colour: red, green and blue, 0 to 255, at a point of the screen; nil outside the picture.
    public static func shown(of item: CGRect, behind control: CGRect, lines: [CGRect], row: [CGRect], others: [CGRect], window: CGRect,
                             colour: (CGPoint) -> [UInt8]?) -> [CGRect] {
        guard covers(control, item) else { return [item] }
        let top = max(item.minY, control.minY), bottom = min(item.maxY, control.maxY)
        guard row.contains(where: { $0.minY < control.maxY && $0.maxY > control.minY }) else { return [item] }
        let fixed = ([control] + row + others).map { $0.insetBy(dx: -4, dy: -4) }
        guard lines.contains(where: { line in
            guard let heights = band(of: line, from: top, to: bottom) else { return false }
            let drawnOver = fixed.filter { $0.minY < heights.upperBound && $0.maxY > heights.lowerBound }
            return wouldShow(line, beside: drawnOver) && oneColour(heights, beside: drawnOver, window: window, colour: colour)
        }) else { return [item] }
        return [CGRect(x: item.minX, y: item.minY, width: item.width, height: top - item.minY),
                CGRect(x: item.minX, y: bottom, width: item.width, height: item.maxY - bottom)].filter { $0.height > 0 }
    }

    /// Whether the window is one colour from side to side over these heights, but for what is drawn over the page.
    static func oneColour(_ heights: ClosedRange<CGFloat>, beside drawnOver: [CGRect], window: CGRect, colour: (CGPoint) -> [UInt8]?) -> Bool {
        var first: [UInt8]?
        for y in stride(from: heights.lowerBound + 0.5, to: heights.upperBound, by: 1) {
            for x in stride(from: window.minX + 0.5, to: window.maxX, by: 1) {
                let point = CGPoint(x: x, y: y)
                if drawnOver.contains(where: { $0.contains(point) }) { continue }
                guard let seen = colour(point), FeelStrip.apart(first ?? seen, seen) <= FeelStrip.step else { return false }
                first = first ?? seen
            }
        }
        return true
    }

    /// The single lines of words that their scroll view and the window show at least half of. A shelf's next card is off
    /// the side of the screen, and says nothing about what shows here. A line keeps its full height where its foot or its
    /// top is cut off: the part that shows can be the blank part, and prove nothing.
    public static func linesOnScreen(_ content: [FeelElement], window: CGRect) -> [CGRect] {
        content.compactMap { item in
            guard item.type == "text", let scroll = item.scroll, item.frame.height > unreadable, item.frame.height <= oneLine else { return nil }
            let shown = item.frame.intersection(scroll).intersection(window)
            return shown.height >= item.frame.height / 2
                ? CGRect(x: shown.minX, y: item.frame.minY, width: shown.width, height: item.frame.height) : nil
        }
    }

    /// The heights to look over for one line of words that reaches between two others: those two, and as much more of the
    /// line as makes half of it. Nil for a line that isn't there, and for a taller item, which can be blank anywhere.
    static func band(of line: CGRect, from top: CGFloat, to bottom: CGFloat) -> ClosedRange<CGFloat>? {
        let from = max(line.minY, top), to = min(line.maxY, bottom), half = line.height / 2
        guard line.height <= oneLine, to - from > tolerance else { return nil }
        guard to - from < half else { return top...bottom }
        let start = min(max(line.minY, (from + to - half) / 2), line.maxY - half)
        return min(top, start)...max(bottom, start + half)
    }

    /// Whether one line of words has a piece as wide as it is tall clear of what is drawn over it.
    static func wouldShow(_ line: CGRect, beside drawnOver: [CGRect]) -> Bool {
        var from = line.minX, widest: CGFloat = 0
        for piece in drawnOver.sorted(by: { $0.minX < $1.minX }) {
            widest = max(widest, min(piece.minX, line.maxX) - from)
            from = max(from, piece.maxX)
        }
        return max(widest, line.maxX - from) >= line.height
    }

    /// The tallest one line of words is, in points: large enough for a title at the default text size.
    static let oneLine: CGFloat = 28

    /// The battery's ring and the signal dots below it, which iOS draws around the symbol under the clock where the clock
    /// is a column, or to its right where it is a row, and gives no name: 41 pt across on the iPhone Duo's cover (Anyhoo run
    /// 51725096113, iOS 27.2) and on its inner screen held tall (run 52054478938, iOS 27.1).
    static func batteryRing(_ parts: [CGRect], in status: CGRect) -> CGRect? {
        let down = parts.sorted { status.height > status.width ? $0.minY < $1.minY : $0.minX < $1.minX }
        guard down.count > 1 else { return nil }
        return CGRect(x: down[1].midX, y: down[1].midY, width: 0, height: 0).insetBy(dx: -22, dy: -22)
    }

    /// How far to each side of the clock's column words that run under it would show.
    static let room: CGFloat = 8

    /// Whether a line read from the picture holds a clock, alone or at either end of words it ran into: "1:43",
    /// "9:41 AM Chapter". A time inside a sentence is not one.
    public static func holdsTime(_ line: String) -> Bool {
        line.firstMatch(of: /^\s*\d{1,2}[:.]\d{2}(\s|$)|\s\d{1,2}[:.]\d{2}(\s?[AaPp]\.?[Mm]\.?)?\s*$/) != nil
    }

    /// Several poses as one result: it passes only if every pose does.
    public static func combine(_ results: [FeelResult]) -> FeelResult {
        guard results.count > 1 else { return results.first ?? check(content: [], chrome: [], window: .zero, pose: "no pose") }
        let failed = results.filter { !$0.passed }.count
        return FeelResult.judged(check: FeelCheck.clearOfChrome.name,
                                 passing: "content keeps clear of the chrome in \(results.count) poses",
                                 failing: { _ in "content under the chrome in \(failed) of \(results.count) poses" },
                                 measures: ["poses": Double(results.count)],
                                 findings: results.flatMap(\.findings), environment: results.first?.environment)
    }

    /// The widest gap between two floating controls that read as one bar: the space the system leaves between its
    /// search field and the Close beside it, with room to spare.
    static let gap: CGFloat = 24

    /// The part of the window an app has for its page. On the iPhone Duo's cover the clock is a column at the side, and a bar
    /// that fills the rest is as wide as a bar can be: Housesitter's is 334 of 466 pt (run 51753967283, iOS 27.2).
    static func besideTheClock(_ pieces: [FeelChrome], _ window: CGRect) -> CGRect {
        guard let clock = pieces.first(where: { $0.kind == .status && $0.key != FeelChrome.windowControls })?.frame,
              clock.height > clock.width, clock.width < window.width / 4 else { return window }
        return clock.midX > window.midX
            ? CGRect(x: window.minX, y: window.minY, width: clock.minX - window.minX, height: window.height)
            : CGRect(x: clock.maxX, y: window.minY, width: window.maxX - clock.maxX, height: window.height)
    }

    /// What a scroll view shows of an item; nil when none of it is on screen, or nobody could read it.
    static func showing(_ item: FeelElement, _ window: CGRect) -> FeelElement? {
        if item.type == "text", item.frame.height <= unreadable { return nil }
        if item.key == FeelChrome.sheetGrabber { return nil }
        var item = item
        if let scroll = item.scroll { item.frame = item.frame.intersection(scroll) }
        return !item.frame.isNull && FeelCover.visible(item.frame, in: window) ? item : nil
    }

    /// What a bar that runs across its own page, and not across the window (one page of an open iPhone Duo), hides of an item.
    public struct Hidden: Equatable, Sendable {
        /// The item's place in the content.
        public let item: Int
        public let area: CGRect
        /// How far the page must go to bring it out: up is negative.
        public let move: CGFloat
    }

    /// Everything a page's own bars hide. No frame says how far a page goes, or whether it has room at its end, so the page is
    /// pulled to see.
    public static func underPageBars(_ content: [FeelElement], chrome: [FeelChrome], window: CGRect) -> [Hidden] {
        let pieces = chrome.filter { $0.key != FeelChrome.sheetGrabber && FeelCover.visible($0.frame, in: window) }
        let room = besideTheClock(pieces, window)
        return content.enumerated().flatMap { index, item -> [Hidden] in
            guard let item = showing(item, window), let scroll = item.scroll else { return [] }
            return pieces.compactMap { piece in
                guard let area = covered(item.frame, by: piece, window), !spans(piece, with: pieces, room), !behindBar(area, pieces, room),
                      isPageBar(piece, over: area, of: item, pieces, room) else { return nil }
                return Hidden(item: index, area: area, move: wayOut(of: area, from: piece, pieces, up: piece.frame.midY > scroll.midY))
            }
        }
    }

    /// How far `area` must go to come out from under the piece and every other piece stacked on it: out from under one button
    /// can be in under the next.
    static func wayOut(of area: CGRect, from piece: FeelChrome, _ pieces: [FeelChrome], up: Bool) -> CGFloat {
        let room = max(gap, area.height)
        var edge = up ? piece.frame.minY : piece.frame.maxY
        while let next = pieces.first(where: {
            covers($0.frame, CGRect(x: area.minX, y: up ? edge - room : edge, width: area.width, height: room))
                && (up ? $0.frame.minY < edge : $0.frame.maxY > edge)
        }) { edge = up ? next.frame.minY : next.frame.maxY }
        return edge - (up ? area.maxY : area.minY)
    }

    /// Whether what a bar hid is out in the open once it has moved by `move`, against the scroll view and the chrome as they
    /// are by then: a sheet can grow when it is pulled.
    public static func isClear(_ area: CGRect, movedBy move: CGFloat, in scroll: CGRect, chrome: [FeelChrome], window: CGRect) -> Bool {
        let now = area.offsetBy(dx: 0, dy: move)
        return abs(move) > tolerance && scroll.insetBy(dx: -tolerance, dy: -tolerance).contains(now) && FeelCover.visible(now, in: window)
            && !chrome.contains { covered(now, by: $0, window) != nil }
    }

    /// Whether what a bar hid was out in the open anywhere on the way as its page went by `move`: a page can rest at any of
    /// those places, and a pull that goes on past one can end with the row under the next button.
    public static func comesClear(_ area: CGRect, movedBy move: CGFloat, in scroll: CGRect, chrome: [FeelChrome], window: CGRect) -> Bool {
        (stride(from: 0, to: move, by: move < 0 ? -1 : 1) + [move]).contains { isClear(area, movedBy: $0, in: scroll, chrome: chrome, window: window) }
    }

    /// How far a page has gone since `before`, after a pull up or down: what most of the items there is one of, before and
    /// after, agree on. A header that stays put doesn't count, and neither does one that went the other way: that is one row
    /// that left and another like it that came. Zero when nothing went; nil when no item can be found again.
    public static func moved(from before: [FeelElement], to after: [FeelElement], up: Bool) -> CGFloat? {
        let was = alone(before), now = alone(after)
        let moves = was.compactMap { key, frame in now[key].map { $0.minY - frame.minY } }
        guard !moves.isEmpty else { return nil }
        var agreed: [Int: [CGFloat]] = [:]
        for move in moves where abs(move) > 1 && (up ? move < overshoot : move > -overshoot) { agreed[Int(move.rounded()), default: []].append(move) }
        return agreed.max { ($0.value.count, -abs($0.key)) < ($1.value.count, -abs($1.key)) }?.value.first ?? 0
    }

    /// How far past where it was a page can land when it is put back.
    static let overshoot: CGFloat = 20

    /// The scroll view in `after` that holds the page `before` was read from: the one still in its place, or, once a sheet has
    /// grown, the one that shares the most items with it. An item counts only where there is one of it, before and after: a
    /// list of fifteen rows that each say "Online" is not the page whose one row says it.
    public static func page(of before: [FeelElement], in after: [FeelElement]) -> CGRect? {
        let was = Set(alone(before).keys), old = before.first?.scroll
        var pages: [CGRect: [FeelElement]] = [:]
        for item in after { if let scroll = item.scroll { pages[scroll, default: []].append(item) } }
        let shared = pages.mapValues { was.intersection(alone($0).keys).count }.filter { $0.value > 0 }
        if let old, shared[old] != nil { return old }
        return shared.max { ($0.value, $0.key.height) < ($1.value, $1.key.height) }?.key
    }

    private static func alone(_ items: [FeelElement]) -> [String: CGRect] {
        Dictionary(grouping: items, by: \.key).compactMapValues { $0.count == 1 ? $0[0].frame : nil }
    }

    /// Where to start a drag of `distance` down the side of a page: off the chrome and off every control when it can, as near
    /// the middle as it can. On a page that doesn't scroll a control takes a finger lifted on it, or a little outside it, as a
    /// press, so from a control the drag has to end ``pressReach`` away from it. Nil when there is no such place.
    public static func dragStart(in scroll: CGRect, x: CGFloat, by distance: CGFloat, controls: [CGRect], chrome: [CGRect]) -> CGFloat? {
        let page = scroll.insetBy(dx: 0, dy: 24)
        guard page.height > 0 else { return nil }
        func from(_ y: CGFloat) -> [CGRect] { controls.filter { $0.contains(CGPoint(x: x, y: y)) } }
        return stride(from: page.minY, through: page.maxY, by: 8).filter { y in
            page.contains(CGPoint(x: x, y: y + distance)) && !chrome.contains { $0.contains(CGPoint(x: x, y: y)) }
                && from(y).allSatisfy { y + distance <= $0.minY - pressReach || y + distance >= $0.maxY + pressReach }
        }.min {
            (from($0).isEmpty ? 0 : 1, abs($0 + distance / 2 - page.midY)) < (from($1).isEmpty ? 0 : 1, abs($1 + distance / 2 - page.midY))
        }
    }

    /// How far outside a control a finger can be lifted and still press it.
    public static let pressReach: CGFloat = 80

    static func isPageBar(_ piece: FeelChrome, over area: CGRect, of item: FeelElement, _ pieces: [FeelChrome], _ room: CGRect) -> Bool {
        guard let page = page(of: item, pieces, room) else { return false }
        return behindBar(area, pieces, page) || spans(piece, with: pieces, page)
    }

    /// What shows of the item's scroll view, as a page with bars of its own. Nil where bars leave less than half its height
    /// clear in one piece, too little for what they hide to come out.
    static func page(of item: FeelElement, _ pieces: [FeelChrome], _ room: CGRect) -> CGRect? {
        guard let scroll = item.scroll else { return nil }
        let page = room.intersection(scroll)
        guard !page.isEmpty else { return nil }
        let bars = pieces.filter { $0.frame.intersects(page) && spans($0, with: pieces, page) }.map(\.frame)
        var clear: CGFloat = 0, from = page.minY
        for bar in bars.sorted(by: { $0.minY < $1.minY }) {
            clear = max(clear, bar.minY - from)
            from = max(from, bar.maxY)
        }
        return max(clear, page.maxY - from) >= page.height / 2 ? page : nil
    }

    /// Whether what shows of a frame over the page is nearly as wide as the page.
    static func runs(_ frame: CGRect, across page: CGRect) -> Bool {
        page.width > 0 && min(frame.maxX, page.maxX) - max(frame.minX, page.minX) >= page.width * across
    }

    /// Whether the piece runs across the page, alone or as one of a row of floating controls that together do, such as
    /// a search field with its Close beside it. A lone button, or two at opposite edges, is no bar. A clock and battery in a
    /// row at the top are, however narrow: what scrolls passes under them and comes out, as under an iPhone's.
    static func spans(_ piece: FeelChrome, with pieces: [FeelChrome], _ page: CGRect) -> Bool {
        if piece.spans(page) { return true }
        if piece.kind == .status, piece.key != FeelChrome.windowControls, piece.frame.width > piece.frame.height { return true }
        guard piece.kind == .floating else { return false }
        var row = piece.frame
        var others = pieces.filter { $0.kind == .floating && abs($0.frame.midY - piece.frame.midY) <= piece.frame.height / 4 }
        while let next = others.firstIndex(where: { $0.frame.minX <= row.maxX + gap && $0.frame.maxX >= row.minX - gap }) {
            row = row.union(others.remove(at: next).frame)
        }
        return runs(row, across: page)
    }

    /// What of `frame` the piece hides; nil when nothing is. Where the clock is a column at the side, so is the space above
    /// it, where iOS 27.2 reports the camera, but only for something whose middle is there: a wide row may just reach in.
    static func covered(_ frame: CGRect, by piece: FeelChrome, _ window: CGRect) -> CGRect? {
        if covers(piece.frame, frame) { return piece.frame.intersection(frame) }
        guard piece.kind == .status, piece.frame.height > piece.frame.width, piece.frame.width < window.width / 4 else { return nil }
        let above = CGRect(x: piece.frame.minX, y: window.minY, width: piece.frame.width, height: piece.frame.minY - window.minY)
        return above.contains(CGPoint(x: frame.midX, y: frame.midY)) ? above.intersection(frame) : nil
    }

    static func covers(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = a.intersection(b)
        return !overlap.isNull && overlap.width > tolerance && overlap.height > tolerance
    }

    /// Whether a bar that runs across the page lies over all of `area`.
    static func behindBar(_ area: CGRect, _ pieces: [FeelChrome], _ page: CGRect) -> Bool {
        pieces.contains { $0.kind == .bar && $0.spans(page) && $0.frame.insetBy(dx: -tolerance, dy: -tolerance).contains(area) }
    }

    static func name(_ piece: FeelChrome) -> String {
        if piece.key == FeelChrome.windowControls { return piece.key }
        return piece.key.isEmpty || piece.kind == .status ? piece.kind.rawValue : "\(piece.kind.rawValue) \"\(piece.key)\""
    }

    static func size(_ rect: CGRect) -> String {
        "\(FeelResult.number(rect.width.rounded()))×\(FeelResult.number(rect.height.rounded()))"
    }
}

/// What a field being typed in draws, as the element that says so tells it (``FeelPaintedField/init(identifier:value:frame:roomTop:)``).
public struct FeelPaintedField: Sendable, Equatable {
    /// The identifier of that element, or the word its value starts with.
    public static let name = "ouro.painted.field"
    /// The room a component leaves around the field, which a field has to fit in too before all of it is asked for.
    static let slack: CGFloat = 24

    /// All it draws, on the screen: label, description, box and error.
    public var frame: CGRect
    /// The top and foot of the line with the caret, and of the box around it; nil when it doesn't say.
    public var line: ClosedRange<CGFloat>?
    public var box: ClosedRange<CGFloat>?
    /// Where iOS told the app the keyboard starts; nil when it doesn't say.
    public var keyboardTop: CGFloat?
    /// Whether the person has scrolled the page since they last typed.
    public var scrolled: Bool
    /// Where the room above the keyboard starts: under the bars, in the scroll view.
    public var roomTop: CGFloat

    public init(frame: CGRect, line: ClosedRange<CGFloat>? = nil, box: ClosedRange<CGFloat>? = nil, keyboardTop: CGFloat? = nil,
                scrolled: Bool = false, roomTop: CGFloat = 0) {
        self.frame = frame
        self.line = line
        self.box = box
        self.keyboardTop = keyboardTop
        self.scrolled = scrolled
        self.roomTop = roomTop
    }

    /// An element identified ``name`` says it by its frame. One whose value starts with that name says it in words:
    /// `x y width height`, then, if it can, where the keyboard starts (`-` when it doesn't know), the line's top and
    /// height with the box's, where the room the field can be shown in starts, and `scrolled`. Nil for any other element.
    public init?(identifier: String, value: String?, frame: CGRect, roomTop: CGFloat = 0) {
        var words = (value ?? "").split(separator: " ")
        guard words.first == Substring(Self.name) else {
            guard identifier == Self.name else { return nil }
            self.init(frame: frame, roomTop: roomTop)
            return
        }
        words.removeFirst()
        let scrolled = words.last == "scrolled"
        if scrolled { words.removeLast() }
        guard [4, 5, 9, 10].contains(words.count) else { return nil }
        let n = words.enumerated().map { $0 == 4 && $1 == "-" ? Double.nan : Double($1) }
        guard !n.contains(nil) else { return nil }
        let at = n.compactMap { $0.map { CGFloat($0) } }
        func heights(_ i: Int) -> ClosedRange<CGFloat> { at[i]...(at[i] + max(0, at[i + 1])) }
        self.init(frame: CGRect(x: at[0], y: at[1], width: at[2], height: at[3]), line: at.count >= 9 ? heights(5) : nil,
                  box: at.count >= 9 ? heights(7) : nil, keyboardTop: at.count > 4 && !at[4].isNaN ? at[4] : nil,
                  scrolled: scrolled, roomTop: at.count == 10 ? at[9] : roomTop)
    }

    /// What has to be in view in this much room: all of it where it fits, else the most that does with the line being
    /// typed, what is under the line first. Nil when it doesn't fit and doesn't say where the line is.
    public func kept(in room: CGFloat) -> ClosedRange<CGFloat>? {
        let all = frame.minY...frame.maxY
        if frame.height + Self.slack <= room { return all }
        guard let line, let box else { return nil }
        let choices = [box.lowerBound...max(box.upperBound, all.upperBound), line.lowerBound...max(line.upperBound, all.upperBound),
                       box, line.lowerBound...max(line.upperBound, box.upperBound)]
        return choices.first { $0.upperBound - $0.lowerBound + Self.slack <= room } ?? line
    }
}
