import AppKit
import ApplicationServices

let binary = CommandLine.arguments[1], version = CommandLine.arguments[2], shots = CommandLine.arguments[3]
print("SEEN trusted for accessibility: \(AXIsProcessTrusted())")
let tab: CGKeyCode = 48, space: CGKeyCode = 49, ret: CGKeyCode = 36, esc: CGKeyCode = 53, down: CGKeyCode = 125, up: CGKeyCode = 126

func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func names(_ e: AXUIElement) -> [String] { ["AXTitle", "AXDescription", "AXPlaceholderValue", "AXValue", "AXIdentifier"].compactMap { attr(e, $0) as? String }.filter { !$0.isEmpty } }
func told(_ e: AXUIElement?) -> String { guard let e else { return "nothing" }; return "\(attr(e, "AXRole") as? String ?? "?")(\(names(e).prefix(2).joined(separator: "/")))" }

@MainActor final class Run {
    let process = Process(), file: String, name: String
    var app: AXUIElement!, read = 0
    var heard: [String] = []
    var observer: AXObserver?
    init(_ page: String, _ name: String) {
        self.name = name
        file = "/tmp/out-\(name.replacingOccurrences(of: " ", with: "-")).txt"
        FileManager.default.createFile(atPath: file, contents: nil)
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["-page", page, "-ApplePersistenceIgnoreState", "YES"]
        process.standardOutput = FileHandle(forWritingAtPath: file)
        try! process.run()
        app = AXUIElementCreateApplication(process.processIdentifier)
        for _ in 0..<100 { wait(0.2); if let w = attr(app, "AXWindows") as? [AXUIElement], !w.isEmpty { break } }
        NSRunningApplication(processIdentifier: process.processIdentifier)?.activate()
        AXUIElementSetAttributeValue(app, "AXFrontmost" as CFString, kCFBooleanTrue)
        AXObserverCreateWithInfoCallback(process.processIdentifier, { _, _, _, info, me in
            let run = Unmanaged<Run>.fromOpaque(me!).takeUnretainedValue()
            let words = ((info as NSDictionary)["AXAnnouncementKey"] as? String) ?? "\(info)"
            MainActor.assumeIsolated { run.heard.append(words) }
        }, &observer)
        if let observer {
            AXObserverAddNotification(observer, app, "AXAnnouncementRequested" as CFString, Unmanaged.passUnretained(self).toOpaque())
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        wait(1.5)
        _ = find("walk the tree")
        note("start: focus \(focus())")
    }
    func wait(_ s: Double) { let end = Date() + s; while Date() < end { CFRunLoopRunInMode(.defaultMode, 0.05, false); usleep(5000) } }
    func note(_ s: String) { print("SEEN \(version) [\(name)] \(s)"); fflush(stdout) }
    func focused() -> String { var v: AnyObject?; AXUIElementCopyAttributeValue(app, "AXFocusedUIElement" as CFString, &v); return told(v as! AXUIElement?) }
    /// SwiftUI names what has the keyboard only once something has read the window's tree.
    func focus() -> String { let f = focused(); if f != "AXGroup()" { return f }; _ = find("walk the tree"); wait(0.1); return focused() }
    func events() -> String {
        let all = (try? String(contentsOfFile: file, encoding: .utf8))?.split(separator: "\n").filter { $0.hasPrefix("EVENT") } ?? []
        defer { read = all.count }
        let new = all.dropFirst(read).map { $0.dropFirst(6) }
        return new.isEmpty ? "no event" : new.joined(separator: ", ")
    }
    func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], settle: Double = 0.45) {
        for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: d)!; e.flags = flags; e.post(tap: .cghidEventTap); usleep(20000) }
        wait(settle)
    }
    func type(_ s: String) {
        for c in s { for d in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: d)!; e.flags = []; var u = Array(String(c).utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u); e.post(tap: .cghidEventTap); usleep(15000) } }
        wait(0.4)
    }
    func find(_ label: String, role: String? = nil) -> AXUIElement? {
        var left: [AXUIElement] = (attr(app, "AXWindows") as? [AXUIElement]) ?? [], n = 0
        var hits: [AXUIElement] = []
        while !left.isEmpty, n < 4000 { let e = left.removeFirst(); n += 1
            if names(e).contains(label), role == nil || attr(e, "AXRole") as? String == role { hits.append(e) }
            left += (attr(e, "AXChildren") as? [AXUIElement]) ?? [] }
        return hits.first { acts($0).contains("AXPress") } ?? hits.first
    }
    func acts(_ e: AXUIElement) -> [String] { var a: CFArray?; AXUIElementCopyActionNames(e, &a); return a as? [String] ?? [] }
    func frame(_ e: AXUIElement) -> CGRect { var p = CGPoint.zero, s = CGSize.zero
        if let v = attr(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = attr(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }; return CGRect(origin: p, size: s) }
    func click(at p: CGPoint) { for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)!.post(tap: .cghidEventTap); usleep(40000) }; wait(0.6) }
    func click(_ label: String) { guard let e = find(label) else { note("couldn't find \(label)"); return }; let f = frame(e); click(at: CGPoint(x: f.midX, y: f.midY)) }
    @discardableResult func press(_ label: String) -> String { guard let e = find(label) else { return "couldn't find \(label)" }; let r = AXUIElementPerformAction(e, "AXPress" as CFString); wait(0.6); return "AXPress on \(told(e)) actions \(acts(e)) returned \(r.rawValue)" }
    /// Tabs until the focus names `label`.
    @discardableResult func tabTo(_ label: String, _ most: Int = 14) -> Bool { for _ in 0..<most { if focus().contains(label) { return true }; key(tab, settle: 0.25) }; let ok = focus().contains(label); if !ok { note("Tab never reached \(label); focus \(focus())") }; return ok }
    func ring(_ n: Int, back: Bool = false) -> String { (0..<n).map { _ in key(tab, back ? .maskShift : [], settle: 0.3); return focus() }.joined(separator: " > ") }
    func picture(_ s: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "\(shots)/\(name.replacingOccurrences(of: " ", with: "-"))-\(s).png"]; try? p.run(); p.waitUntilExit() }
    /// Compares what happened with what #821 and #822 ask for.
    func check(_ what: String, _ got: String, _ want: String) { print("CHECK \(version) [\(name)] \(got == want ? "ok" : "WRONG"): \(what): \"\(got)\"\(got == want ? "" : ", wanted \"\(want)\"")"); fflush(stdout) }
    func said() -> String { defer { heard = [] }; return heard.isEmpty ? "nothing" : heard.map { "\"\($0)\"" }.joined(separator: ", ") }
    func end() { note("still running at the end: \(process.isRunning)"); process.terminate(); process.waitUntilExit(); wait(0.3) }
}

let left: CGKeyCode = 123, k: CGKeyCode = 40
MainActor.assumeIsolated {
    for (page, name) in [("nested", "second dialog inside the first"), ("nestedroot", "second dialog on the root view")] {
        let r = Run(page, name)
        r.tabTo("Open outer"); r.key(space, settle: 1.3); r.check("open the first", r.events(), "outer open true")
        r.tabTo("Open inner"); r.key(space, settle: 1.3); r.check("open the second", r.events(), "inner open true"); r.picture("both")
        r.key(esc, settle: 1.3); r.check("one Escape", r.events(), "inner open false"); r.note("focus \(r.focus())"); r.picture("after")
        r.key(space, settle: 1.3); r.check("Space, so focus is on the button that opened it", r.events(), "inner open true")
        r.key(esc, settle: 1.3); r.check("Escape", r.events(), "inner open false")
        r.key(esc, settle: 1.3); r.check("second Escape", r.events(), "outer open false"); r.note("focus \(r.focus())"); r.end()
    }
    for (page, kind) in [("field", "one line"), ("notes", "many lines")] {
        for (place, want) in [("end", "Lemon orzoz"), ("middle", "Lemonz orzo"), ("word", "Lemon z")] {
            let r = Run(page, "\(kind), \(place)")
            r.click("Note"); r.type("Lemon orzo")
            if place == "middle" { for _ in 0..<5 { r.key(left, settle: 0.1) } }
            if place == "word" { r.key(left, [.maskAlternate, .maskShift]) }
            _ = r.events()
            r.key(k, .maskCommand, settle: 1.3); r.check("dialog opens", r.events(), "signin open true"); r.note("focus \(r.focus())")
            r.type("77"); r.check("typing goes to the dialog", r.events(), "code=7, code=77"); r.picture("open")
            r.key(esc, settle: 1.3); r.check("Escape", r.events(), "signin open false"); r.note("focus \(r.focus())")
            r.type("z"); r.check("then z", r.events(), "note=\(want)"); r.picture("after"); r.end()
        }
    }
    for (page, open, field, two) in [("insheet", "Open sheet", "Sheet field", "inner"), ("sheets", "Open one", "One field", "two")] {
        let r = Run(page, page == "insheet" ? "dialog in a sheet" : "sheet over a sheet")
        r.tabTo(open); r.key(space, settle: 1.6); _ = r.events()
        r.tabTo(field); r.type("figq"); r.wait(1.4); r.check("opens over the sheet", r.events(), "name=f, name=fi, name=fig, name=figq, \(two) open true"); r.picture("both")
        r.key(esc, settle: 1.4); r.check("one Escape", r.events(), "\(two) open false"); r.note("focus \(r.focus())"); r.picture("after")
        r.type("z"); r.check("then z", r.events(), "name=figqz")
        r.key(esc, settle: 1.4); r.check("second Escape", r.events(), page == "insheet" ? "sheet open false" : "one open false"); r.end()
    }
}
