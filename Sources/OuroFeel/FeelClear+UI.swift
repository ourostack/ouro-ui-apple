#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Content keeps clear of the chrome (the content is the canvas): in each pose, no words and no control sit under
    /// the status area, a rail of tabs or a control that floats over a scroll view, and no bar, row or card ends behind
    /// the clock's column or the rail.
    ///
    /// It finds the chrome itself, on any screen shape: the clock and battery wherever the device puts them (on the
    /// iPhone Duo's cover, a column at the top right), the system's bars, and every control outside a scroll view that
    /// sits over one. Content in a scroll view may pass under a bar that runs across the window or, with half of it clear,
    /// across that scroll view (one page of an open iPhone Duo), never under the rest.
    ///
    /// On a Mac the system's own part is the window's close, minimize and zoom buttons: nothing of the app's sits under
    /// them, in its toolbar or out of it, and what scrolls passes under them only behind a toolbar.
    ///
    /// Name in `ignoring`, by identifier or label, a control meant to float over what scrolls (a reader's glass
    /// buttons), and judge it with ``chromeFloats(_:over:content:toEnd:poses:)`` instead.
    ///
    /// With the keyboard up, the whole of an ``OuroTextField`` being typed in is above it: its box, and its error or
    /// description, not only the line of text. A field of your own is judged so once it draws an element the size of
    /// what it paints, identified `ouro.painted.field`, while it has the focus. Without one, a field that ends just above
    /// the keyboard in a page that scrolls is "could not check".
    ///
    /// Over a panel that is meant to cover the page, use ``clearOfChrome(on:ignoring:poses:)``.
    public func clearOfChrome(ignoring: [String] = [], poses: [FeelPose] = [.current]) -> FeelResult {
        clearOfChrome(onPanel: nil, ignoring: ignoring, poses: poses)
    }

    /// ``clearOfChrome(ignoring:poses:)`` for a panel that is meant to cover the page (a reader's text settings), named by
    /// identifier: what is on it is judged, against the clock, the bars and the controls that float over the panel's own
    /// scroll view, and the page behind it is not. A panel that isn't on screen is "could not check", which fails.
    public func clearOfChrome(on panel: String, ignoring: [String] = [], poses: [FeelPose] = [.current]) -> FeelResult {
        clearOfChrome(onPanel: panel, ignoring: ignoring, poses: poses)
    }

    private func clearOfChrome(onPanel panel: String?, ignoring: [String], poses: [FeelPose]) -> FeelResult {
        var results: [FeelResult] = []
        for pose in poses {
            pose.apply(self)
            results.append(clearOfChromeNow(on: panel, ignoring: Set(ignoring), pose: pose.name))
        }
        #if os(iOS)
        if poses.contains(where: { $0.orientation != nil }) { FeelPose.portrait.apply(self) }
        #endif
        var result = FeelClear.combine(results)
        result.environment = environment
        return result
    }

    func clearOfChromeNow(on panel: String?, ignoring: Set<String>, pose: String) -> FeelResult {
        guard let root = readScreen() else {
            return FeelClear.check(content: [], chrome: [], window: .zero, statusRead: false, pose: pose)
        }
        let window = Self.mainWindow(root)
        let read = Self.chromeAndContent(root, window: window, on: panel, ignoring: ignoring.union(Self.windowControls))
        var chrome = read.chrome, content = read.content
        var statusRead = true, note: FeelFinding?
        #if os(iOS)
        let floating = chrome.filter { $0.kind == .floating }.map(\.frame)
        if content.contains(where: { item in item.scroll != nil && floating.contains(where: item.frame.intersects) }), let colour = colours(window) {
            let row = content.filter { $0.scroll == nil && $0.type == "text" }.map(\.frame)
            let others = chrome.map(\.frame) + content.filter { $0.scroll == nil && $0.type != "text" }.map(\.frame)
            let lines = FeelClear.linesOnScreen(content, window: window)
            content = content.flatMap { item in
                guard item.scroll != nil else { return [item] }
                let shown = floating.reduce([item.frame]) { parts, control in
                    parts.flatMap { FeelClear.shown(of: $0, behind: control, lines: lines, row: row, others: others, window: window, colour: colour) }
                }
                return shown.map { frame in
                    var part = item
                    part.frame = frame
                    return part
                }
            }
        }
        let status = clockArea(window: window)
        switch status.area {
        case .at(let frame):
            chrome.append(FeelChrome(kind: .status, key: "status area", frame: frame))
            if frame.width < window.width / 2, let colour = colours(window) {
                content.removeAll { item in
                    let shown = item.scroll.map(item.frame.intersection) ?? item.frame
                    return FeelClear.nothingDrawn(of: shown, under: frame, parts: status.parts.map(\.frame), colour: colour)
                        && shown.intersects(frame)
                }
            }
        case .hidden: note = .note("no status area was on screen in \(pose)")
        case .outside: note = .note("the app was in a floating window clear of the status area in \(pose)")
        // A reader hides its clock, and SpringBoard still holds the bars of the other displays.
        case .unread where readLines(window: window).contains { $0.frame.midY < window.minY + window.height * 0.4 && FeelClear.holdsTime($0.text) }: statusRead = false
        case .unread: note = .note("no clock was on screen in \(pose)")
        }
        #elseif os(macOS)
        let corner = Self.windowCorner(root)
        if let controls = corner.controls {
            chrome.append(FeelChrome(kind: .status, key: FeelChrome.windowControls, frame: controls))
            chrome += corner.under
        } else {
            note = .note("no close, minimize or zoom button was on screen in \(pose)")
        }
        #endif
        #if os(iOS)
        var pulled = true, unpulled = 0
        if Self.keyboardTop(root) == nil {
            pulled = pullClear(&content, whole: read.content, chrome: chrome, on: panel, window: window, ignoring: ignoring)
        } else {
            // A pull would press the keys or put the keyboard away, so what a page's own bar hides is said and not judged.
            let under = Set(FeelClear.underPageBars(content, chrome: chrome, window: window).map(\.item))
            unpulled = under.count
            for index in under { content[index].comesClear = true }
        }
        #endif
        let sides = chrome.filter { $0.kind != .floating && $0.frame.width < window.width / 2 && $0.frame.height > 40 }
        let keyboardTop = Self.keyboardTop(root)
        var result = FeelClear.check(content: content, chrome: chrome, strips: strips(beside: sides, window: window).map { $0.above(keyboardTop: keyboardTop) },
                                     window: window, statusRead: statusRead, pose: pose)
        if let note { result.findings.append(note) }
        #if os(iOS)
        if let keys = Self.keyboardTop(root) {
            let bars = chrome.filter { $0.kind != .floating && $0.frame.midY < window.midY && $0.frame.width > window.width / 2 }.map(\.frame.maxY).max() ?? window.minY
            let fields = Self.painted(root, on: panel, ignoring: ignoring, below: bars)
            // The suggestions over the keys are part of the keyboard, and it is drawn from above the keys' own element.
            let top = ([keys, Self.named("SystemInputAssistantView", in: root)?.frame.minY].compactMap { $0 } + fields.compactMap(\.keyboardTop)).min() ?? keys
            if let floating = Self.floatingKeyboard(root, window: window) {
                var typed = fields.map(\.frame), lost = false
                if typed.isEmpty {
                    switch typedField(in: root, on: panel, ignoring: ignoring) {
                    case .none: break
                    case .unfound, .unread: lost = true
                    case .at(let line, _, _, _): typed = [line]
                    }
                }
                if lost {
                    result.findings.append(.couldNotCheck("the keyboard floated in \(pose) and the field you're typing in wasn't found, so it wasn't judged against it"))
                } else {
                    result.findings.append(FeelClear.underFloatingKeyboard(typed, keyboard: floating, pose: pose)
                        ?? .note("the keyboard floated in \(pose), so nothing but the field you're typing in was judged against it"))
                }
            } else if fields.isEmpty {
                switch typedField(in: root, on: panel, ignoring: ignoring) {
                case .none: break
                case .unfound: result.findings.append(.couldNotCheck("the keyboard was up in \(pose) and no field said it had it, so what you're typing in wasn't judged against it"))
                case .unread: result.findings.append(.couldNotCheck("the field you're typing in moved or went while it was read in \(pose), so it wasn't judged against the keyboard"))
                case .at(let line, let scrolls, let moves, let manyLines):
                    result.findings += [FeelClear.unsaidUnderKeyboard(line, scrolls: scrolls, moves: moves, manyLines: manyLines, keyboardTop: top, pose: pose)].compactMap { $0 }
                }
            } else {
                result.findings += FeelClear.underKeyboard(fields, keyboardTop: top, pose: pose)
            }
        }
        if unpulled > 0 { result.findings.append(.note("the keyboard was up in \(pose), so what a page's own bar hides (\(unpulled)) was not judged")) }
        if !pulled { result.findings.append(.couldNotCheck("a page was pulled to see what its bar hides and did not go back in \(pose), so what is checked after this may start elsewhere")) }
        #endif
        result.findings += read.layers.map { .note("\"\($0)\" covers a whole page in \(pose), so what is under it was not judged against it") }
        if let panel, !read.found { result.findings.append(.couldNotCheck("\"\(panel)\" was not on screen in \(pose)")) }
        // Judged again, so a finding added here decides the result.
        result = FeelResult.judged(check: result.check, passing: result.summary, failing: { _ in result.summary },
                                   measures: result.measures, findings: result.findings, environment: result.environment)
        return result
    }

    #if os(iOS)
    /// Marks what comes out from under a page's own bar when the page is pulled, then puts the page back; false when it
    /// didn't go back. Nothing is pulled unless a bar covers something, and only what the page really moved counts: one that
    /// fits, a pager, a shelf and a page already at its end leave it where it was.
    private func pullClear(_ content: inout [FeelElement], whole: [FeelElement], chrome: [FeelChrome], on panel: String?, window: CGRect,
                           ignoring: Set<String>) -> Bool {
        let under = FeelClear.underPageBars(content, chrome: chrome, window: window)
        var isBack = true, stuck: Set<Int> = [], pages: [(scroll: CGRect, up: Bool)] = []
        for hidden in under {
            guard let scroll = content[hidden.item].scroll, !pages.contains(where: { $0.scroll == scroll && $0.up == (hidden.move < 0) }) else { continue }
            pages.append((scroll, hidden.move < 0))
        }
        for (scroll, up) in pages {
            let hidden = under.filter { content[$0.item].scroll == scroll && ($0.move < 0) == up }
            guard let furthest = hidden.map({ abs($0.move) }).max() else { continue }
            let before = whole.filter { $0.scroll == scroll }
            var after = before, page = scroll, bars = chrome
            func look() {
                (after, bars) = ([], chrome)
                guard let root = readScreen() else { return }
                let read = Self.chromeAndContent(root, window: window, on: panel, ignoring: ignoring.union(Self.windowControls))
                // A sheet that isn't at its full height grows when its page is pulled, so its page has another frame.
                guard let now = FeelClear.page(of: before, in: read.content) else { return }
                // The status area comes from the system, not from this read.
                (page, after, bars) = (now, read.content.filter { $0.scroll == now }, read.chrome + chrome.filter { $0.kind == .status })
            }
            func drag(by distance: CGFloat, controls: [CGRect]) {
                let x = FeelPageScroll.side(of: page, in: window)
                guard let y = FeelClear.dragStart(in: page.intersection(window), x: x, by: distance, controls: controls, chrome: bars.map(\.frame)) else { return }
                point(x, y).press(forDuration: 0.05, thenDragTo: point(x, y + distance), withVelocity: .slow, thenHoldForDuration: 0.2)
            }
            func went() -> CGFloat? { FeelClear.moved(from: before, to: after, up: up) }
            // A simulator can lose a drag, and a sheet pulled too little springs back, so a second one up goes further. One down
            // never does: far enough down closes a sheet, or refreshes the page.
            let reach = max(furthest + 40, FeelClear.pressReach + 10)
            for reach in [reach, up ? max(reach, scroll.height * 0.6) : reach] {
                drag(by: min(reach, scroll.height * 0.6) * (up ? -1 : 1), controls: after.filter { $0.type != "text" }.map(\.frame))
                look()
                if went() != 0 { break }
            }
            let move = went() ?? 0
            for part in hidden {
                let shown = content[part.item]
                // What shows beside a button can be a part of the item, so the item it is part of is what is found again, and
                // only where the page's own movement puts it: what is pinned stays hidden.
                let item = before.first { $0.key == shown.key && $0.frame.insetBy(dx: -1, dy: -1).contains(shown.frame) }
                let scrolled = item.map { item in after.contains { $0.key == item.key && abs($0.frame.minY - item.frame.minY - move) <= 2 } } ?? false
                if !scrolled || !FeelClear.comesClear(part.area, movedBy: move, in: page, chrome: bars, window: window) { stuck.insert(part.item) }
            }
            for tries in 0...3 {
                // The sheet comes down first, and its page after it.
                let grew = page.minY - scroll.minY
                guard let away = abs(grew) > 1 ? grew : went() else { isBack = false; break }
                if abs(away) <= (tries == 0 ? 1 : 4) { break }
                if tries == 3 { isBack = false; break }
                // The page has just shown that it scrolls, which takes the finger off whatever it started on.
                drag(by: -away + (away < 0 ? 10 : -10), controls: [])
                look()
            }
        }
        // One bar's part coming out says nothing for what another still hides.
        for index in Set(under.map(\.item)).subtracting(stuck) { content[index].comesClear = true }
        return isBack
    }

    /// The screen as it is now: red, green and blue, 0 to 255, at any point of the window.
    private func colours(_ window: CGRect) -> ((CGPoint) -> [UInt8]?)? {
        guard let picture = picture() else { return nil }
        let pixels = Self.rgba(in: window, of: picture, window: window), scale = CGFloat(picture.width) / window.width
        return { point in
            let i = (Int((point.y - window.minY) * scale) * picture.width + Int((point.x - window.minX) * scale)) * 4
            return pixels.indices.contains(i) && pixels.indices.contains(i + 2) ? Array(pixels[i..<(i + 3)]) : nil
        }
    }
    #endif

    static let barTypes: Set<XCUIElement.ElementType> = [.navigationBar, .tabBar, .toolbar]

    /// Every piece of the app's chrome, and every word and control that is not chrome, from one snapshot.
    /// With `panel`, the bars around it and what is on it; `found` is false when it isn't there.
    static func chromeAndContent(_ root: any XCUIElementSnapshot, window: CGRect, on panel: String? = nil, ignoring: Set<String>)
        -> (chrome: [FeelChrome], content: [FeelElement], layers: [String], found: Bool) {
        var chrome: [FeelChrome] = [], content: [FeelElement] = [], scrolls: [CGRect] = [], layers: [String] = []
        func walk(_ node: any XCUIElementSnapshot, scroll: CGRect?, across: Bool) {
            let type = node.elementType, identifier = node.identifier, label = said(node), frame = node.frame
            if type == .keyboard || type == .statusBar || ignoring.contains(identifier) || ignoring.contains(label) { return }
            if barTypes.contains(type) {
                if let drawn = drawnFrame(node, window: window) { chrome.append(FeelChrome(kind: .bar, key: key(node), frame: drawn)) }
                return
            }
            let isScroll = scrollTypes.contains(type)
            if isScroll, scroll == nil { scrolls.append(frame) }
            // A cell is as wide as its list, with its words inset: its words are judged, not its frame.
            let isControl = controlTypes.contains(type) && type != .cell
            if isControl || (type == .staticText && !label.isEmpty) {
                let middle = CGPoint(x: frame.midX, y: frame.midY)
                // Drawn after a scroll view and over it, but not in it.
                if isControl, scroll == nil, let over = scrolls.first(where: { $0.contains(middle) }) {
                    // A control over the whole page is a layer (Housesitter's screen of a Mac), so it is neither.
                    if FeelClear.isLayer(frame, over: over, in: window) { layers.append(key(node)); return }
                    chrome.append(FeelChrome(kind: .floating, key: key(node), frame: frame))
                } else {
                    content.append(FeelElement(key: key(node), type: isControl ? name(type) : "text", frame: frame,
                                           scroll: scroll, scrollsHorizontally: across))
                }
                return
            }
            // Not `across || (isScroll && sideways(node))`: a closure that captures the snapshot fails a Release build
            // ("sending 'node' risks causing data races"), and `&&` and `||` take their right side as one.
            let goesAcross = isScroll ? sideways(node) : false
            for child in node.children {
                walk(child, scroll: scroll ?? (isScroll ? frame : nil), across: across || goesAcross)
            }
        }
        // The app's own window only: the keyboard's and other helper windows lie over the whole screen.
        let main = root.children.first { $0.elementType == .window && $0.frame == window } ?? root
        guard let panel else {
            walk(main, scroll: nil, across: false)
            return (chrome, content, layers, true)
        }
        guard let on = named(panel, in: main) else { return ([], [], [], false) }
        walk(main, scroll: nil, across: false)
        let bars = chrome.filter { $0.kind == .bar }
        (chrome, content, scrolls, layers) = ([], [], [], [])
        walk(on, scroll: nil, across: false)
        return (bars + chrome.filter { $0.kind != .bar }, content, layers, true)
    }

    static let fieldTypes: Set<XCUIElement.ElementType> = [.textField, .secureTextField, .textView, .searchField]

    /// What each focused field says it paints, on `panel` when there is one, less those a test ignores by the field's
    /// identifier or label. Each one's room starts at the foot of the bars, or at the top of the scroll view it is in.
    static func painted(_ root: any XCUIElementSnapshot, on panel: String?, ignoring: Set<String>, below bars: CGFloat) -> [FeelPaintedField] {
        var found: [FeelPaintedField] = [], ignored: [CGRect] = []
        func walk(_ node: any XCUIElementSnapshot, top: CGFloat) {
            // Read first, as in ``typedField(in:on:ignoring:)``.
            let identifier = node.identifier, words = Self.said(node)
            if ignoring.contains(identifier) || ignoring.contains(words) {
                if fieldTypes.contains(node.elementType) { ignored.append(node.frame) }
                return
            }
            if let field = FeelPaintedField(identifier: node.identifier, value: node.value as? String, frame: node.frame, roomTop: top) { found.append(field) }
            let top = scrollTypes.contains(node.elementType) ? max(top, node.frame.minY) : top
            for child in node.children { walk(child, top: top) }
        }
        guard let start = panel == nil ? root : panel.flatMap({ named($0, in: root) }) else { return [] }
        walk(start, top: bars)
        return found.filter { field in !ignored.contains { field.frame.contains(CGPoint(x: $0.midX, y: $0.midY)) } }
    }

    /// Where an iPad's keyboard floats, which covers what you put it over; nil for one along the foot of the window.
    static func floatingKeyboard(_ root: any XCUIElementSnapshot, window: CGRect) -> CGRect? {
        var floating: CGRect?, docked = false
        func walk(_ node: any XCUIElementSnapshot) {
            let frame = node.frame
            if node.elementType == .keyboard, frame.width > 0 {
                if frame.width > window.width * 0.7 { docked = true } else { floating = frame }
                return
            }
            node.children.forEach(walk)
        }
        walk(root)
        // Its suggestions can be drawn over its keys, in an element of their own.
        guard !docked, let keys = floating else { return nil }
        guard let bar = named("SystemInputAssistantView", in: root)?.frame, bar.width <= window.width * 0.7, bar.insetBy(dx: -8, dy: -8).intersects(keys) else { return keys }
        return keys.union(bar)
    }

    enum TypedField { case none, unread, unfound, at(CGRect, scrolls: Bool, moves: Bool, manyLines: Bool) }

    /// The field with the keyboard, less one a test ignores or that is on another panel than the one judged. What has the
    /// keyboard and isn't a field (an app's own drawing of one) is `unfound`.
    func typedField(in root: any XCUIElementSnapshot, on panel: String?, ignoring: Set<String>) -> TypedField {
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard focused.exists else { return .unfound }
        guard let field = try? focused.snapshot() else { return .unread }
        var found: [(name: String, frame: CGRect, scrolls: Bool, moves: Bool, counts: Bool)] = []
        let sought = field.identifier + "|" + field.label, kind = field.elementType
        func walk(_ node: any XCUIElementSnapshot, scrolls: Bool, web: Bool, counts: Bool) {
            // Read first: `&&` and `||` take their right side as a closure, and one that captures the snapshot fails a Release build.
            let type = node.elementType, identifier = node.identifier, said = Self.said(node)
            let ignored = ignoring.contains(identifier) || ignoring.contains(said)
            let counts = (counts || identifier == panel) && !ignored
            // A web page scrolls its own fields, and a search field's frame is the whole of its box.
            let web = web || type == .webView
            if type == kind { found.append((identifier + "|" + node.label, node.frame, scrolls && !web && type != .searchField, scrolls || web, counts)) }
            let inside = scrolls || (Self.scrollTypes.contains(type) && type != .textView)
            for child in node.children { walk(child, scrolls: inside, web: web, counts: counts) }
        }
        walk(root, scrolls: false, web: false, counts: panel == nil)
        // The page is read a moment before the field is, and either can be a fraction of a point out.
        func apart(_ a: CGRect, _ b: CGRect) -> CGFloat { max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.width - b.width), abs(a.height - b.height)) }
        let at = field.frame, named = found.filter { $0.name == sought && sought != "|" }
        guard let match = found.first(where: { apart($0.frame, at) <= 1 }) ?? (named.count == 1 ? named[0] : nil) else { return .unread }
        guard match.counts else { return .none }
        guard Self.fieldTypes.contains(kind) else { return .unfound }
        return .at(match.frame, scrolls: match.scrolls, moves: match.moves, manyLines: kind == .textView)
    }

    /// The first element with this identifier.
    static func named(_ identifier: String, in node: any XCUIElementSnapshot) -> (any XCUIElementSnapshot)? {
        if node.identifier == identifier { return node }
        for child in node.children {
            if let found = named(identifier, in: child) { return found }
        }
        return nil
    }

    /// Where a bar is drawn. The rail of tabs on the iPhone Duo's cover is a toolbar whose frame is the whole screen, and
    /// SwiftUI can leave an empty one over a pushed page (Spoonjoy's recipe, 2026-12-23) or over one page of an open Duo
    /// (Housesitter's chat, #486), so a bar too thick to be one is measured by the controls in it; nil when it holds none.
    static func drawnFrame(_ bar: any XCUIElementSnapshot, window: CGRect) -> CGRect? {
        let frame = bar.frame
        if FeelClear.isThin(frame, in: window) { return frame.isEmpty ? nil : frame }
        var drawn: CGRect?
        func walk(_ node: any XCUIElementSnapshot) {
            let type = node.elementType, at = node.frame
            if controlTypes.contains(type), !at.isEmpty { drawn = drawn?.union(at) ?? at }
            for child in node.children { walk(child) }
        }
        walk(bar)
        return drawn
    }

    #if os(macOS)
    static let windowControls: Set<String> = [XCUIIdentifierCloseWindow, XCUIIdentifierMinimizeWindow, XCUIIdentifierZoomWindow, XCUIIdentifierFullScreenWindow]

    /// The space the window's close, minimize and zoom buttons take, and what the app's toolbar holds that is under them.
    static func windowCorner(_ root: any XCUIElementSnapshot) -> (controls: CGRect?, under: [FeelChrome]) {
        var controls: CGRect?, held: [FeelChrome] = []
        func walk(_ node: any XCUIElementSnapshot, inBar: Bool) {
            let type = node.elementType, frame = node.frame
            if windowControls.contains(node.identifier) { controls = controls?.union(frame) ?? frame; return }
            if inBar, controlTypes.contains(type) || (type == .staticText && !said(node).isEmpty) {
                held.append(FeelChrome(kind: .floating, key: key(node), frame: frame))
                return
            }
            for child in node.children { walk(child, inBar: inBar || barTypes.contains(type)) }
        }
        walk(root.children.first { $0.elementType == .window && $0.frame == mainWindow(root) } ?? root, inBar: false)
        return (controls, held.filter { item in controls.map { $0.insetBy(dx: 1, dy: 1).intersects(item.frame) } ?? false })
    }
    #else
    static let windowControls: Set<String> = []
    #endif

    #if os(iOS)
    /// `outside`: it shows, and the app's floating window doesn't reach it.
    enum StatusArea { case at(CGRect), outside, hidden, unread }

    /// Where the app's window is on the screen, on an iPad that shows it in a floating window; nil when it fills the screen.
    /// A snapshot of the app doesn't say: its frames are the same wherever the window is. A live element's frame does.
    func floatingFrame() -> CGRect? {
        let screen = Self.front
        // No phone's front is 600 points across, and no phone floats a window.
        guard min(screen.width, screen.height) >= 600 else { return nil }
        let windows = app.windows.allElementsBoundByIndex.filter(\.exists).map(\.frame)
        guard let shown = windows.max(by: { $0.width * $0.height < $1.width * $1.height }), !shown.isEmpty else { return nil }
        let fills = abs(shown.minX) <= 1 && abs(shown.minY) <= 1
            && abs(min(shown.width, shown.height) - min(screen.width, screen.height)) <= 1
            && abs(max(shown.width, shown.height) - max(screen.width, screen.height)) <= 1
        return fills ? nil : shown
    }

    /// Where the clock and battery are drawn. SpringBoard holds a status bar for every display, and on the iPhone Duo's
    /// cover the one in use claims the whole screen, so it is matched by the window's width and measured by its parts. The open Duo's is given upright while the
    /// screen is held wide, so it is turned first, and so is an iPad's on its side or upside down.
    /// Over an iPad's floating window it is given in the window's own coordinates, and only as much of it as covers the window;
    /// with `onScreen`, where it is on the screen, for reading a picture of the whole screen.
    func clockArea(window: CGRect, onScreen: Bool = false) -> (area: StatusArea, parts: [(name: String, frame: CGRect)]) {
        var others = false
        let shown = onScreen ? nil : floatingFrame()
        for owner in [app, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            guard let root = try? owner.snapshot() else { continue }
            var bars: [any XCUIElementSnapshot] = []
            func find(_ node: any XCUIElementSnapshot) {
                if node.elementType == .statusBar { bars.append(node); return }
                for child in node.children { find(child) }
            }
            find(root)
            for bar in bars {
                var frame = bar.frame
                var each = Self.eachPart(bar, window: window)
                guard !each.isEmpty else { continue }
                if let shown {
                    guard let over = FeelClear.overFloatingWindow(frame, parts: each.map(\.frame), screen: Self.front, shown: shown, window: window)
                    else { others = true; continue }
                    guard FeelCover.visible(over.bar, in: window) else { return (.outside, []) }
                    return (.at(over.bar.intersection(window)), zip(each, over.parts).map { ($0.name, $1) }.filter { $0.1.intersects(window) })
                }
                if FeelClear.isOnItsSide(frame, in: window) {
                    each = zip(each, FeelClear.turned(each.map(\.frame), into: window)).map { ($0.name, $1) }
                    frame = window
                } else if let top = FeelClear.alongTheTop(frame, parts: each.map(\.frame), in: window) {
                    each = zip(each, top.parts).map { ($0.name, $1) }
                    frame = top.bar
                }
                guard abs(frame.minX - window.minX) <= 1, abs(frame.minY - window.minY) <= 1, abs(frame.width - window.width) <= 1
                else { others = true; continue }
                if frame.height < window.height * 0.2 { return (.at(frame), each) }
                let upright = FeelClear.rightWayUp(each.map(\.frame), in: frame)
                return (.at(upright.reduce(CGRect.null) { $0.union($1) }), zip(each, upright).map { ($0.name, $1) })
            }
        }
        // Turned on its side an iPhone hides its status bar, while SpringBoard keeps the upright one's frame.
        return (others && window.height >= window.width ? .unread : .hidden, [])
    }

    /// The parts of a status bar, its clock, battery and signal, each with its name, not the containers around them. The
    /// unnamed ones are the empty spaces around the rest, kept only when none has a name: on the iPhone Duo's
    /// cover they reach up beside a sheet's round corner.
    static func eachPart(_ bar: any XCUIElementSnapshot, window: CGRect) -> [(name: String, frame: CGRect)] {
        var found: [(name: String, frame: CGRect)] = []
        func walk(_ node: any XCUIElementSnapshot) {
            let type = node.elementType, frame = node.frame, children = node.children, isLeaf = children.isEmpty
            if type == .staticText || type == .image || isLeaf, !frame.isEmpty,
               frame.width * frame.height < window.width * window.height * 0.1 {
                found.append((said(node), frame))
            }
            for child in children { walk(child) }
        }
        for child in bar.children { walk(child) }
        let named = found.filter { !$0.name.isEmpty }
        return named.isEmpty ? found : named
    }
    #endif

    /// The colours down the screen between each piece and the screen's nearer side, from one picture.
    func strips(beside pieces: [FeelChrome], window: CGRect) -> [FeelStrip] {
        #if os(iOS)
        guard !pieces.isEmpty, window.width > 0, let picture = picture() else { return [] }
        let scale = CGFloat(picture.width) / window.width
        return pieces.compactMap { piece in
            let right = window.maxX - piece.frame.maxX, left = piece.frame.minX - window.minX
            // Too close to the side to see past it.
            guard max(min(right, left), 0) >= 4 else { return nil }
            let x = right <= left ? window.maxX - right / 2 : window.minX + left / 2
            // The screen's corners are round, and the picture is black there.
            let top = max(piece.frame.minY, window.minY + 30), bottom = min(piece.frame.maxY, window.maxY - 30)
            guard bottom - top > CGFloat(2 * 6) else { return nil }
            func read(_ x: CGFloat) -> [[UInt8]] {
                let column = Self.rgba(in: CGRect(x: x, y: window.minY, width: 1 / scale, height: window.height), of: picture, window: window)
                guard !column.isEmpty else { return [] }
                let wide = column.count / 4 / picture.height
                return stride(from: top, to: bottom, by: 1).map { y in
                    let i = min(max(Int((y - window.minY) * scale), 0), picture.height - 1) * wide * 4
                    return Array(column[i..<(i + 3)])
                }
            }
            let colours = read(x), nearer = min(right, left) / 4
            guard !colours.isEmpty else { return nil }
            var strip = FeelStrip(chrome: piece, top: top, colours: colours)
            if nearer >= 2 { strip.beside = read(right <= left ? x - nearer : x + nearer) }
            return strip
        }
        #else
        return []
        #endif
    }
}
#endif
