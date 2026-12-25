public import CoreGraphics

/// One look at a list: the part of it a person can see (under the bar, above the message box and the keyboard) and the
/// frame of every piece of text and control it holds.
public struct FeelListLook: Equatable, Sendable {
    public var t: Double
    public var shown: CGRect
    public var rows: [CGRect]

    public init(t: Double, shown: CGRect, rows: [CGRect]) {
        self.t = t
        self.shown = shown
        self.rows = rows
    }
}

/// A list stays filled, under the content is the canvas: it never shows a blank where its words should be, and never
/// rests past its last row. From Ari's recording of a chat that opened blank and scrolled past its end (2026-12-24).
public enum FeelList {
    /// How long a blank may last before it counts, in seconds.
    static let grace = 0.5

    /// What is wrong in one look: nothing drawn, or room under the last row while there is more above. A short list with
    /// room to spare is not a fault.
    static func fault(_ look: FeelListLook) -> String? {
        let shown = look.shown, rows = look.rows.filter { !$0.isEmpty }
        guard shown.height > 0 else { return nil }
        let inView = rows.filter { $0.maxY > shown.minY + 1 && $0.minY < shown.maxY - 1 }
        guard let last = inView.map(\.maxY).max(), let first = rows.map(\.minY).min() else { return "it was blank" }
        let room = shown.maxY - last
        guard first < shown.minY - 1, room > max(60, shown.height / 4) else { return nil }
        return "it rested past its end, with \(FeelResult.number(room)) of \(FeelResult.number(shown.height)) pt empty under its last row"
    }

    /// Where a message box starts: the top of its text field, or of the row of controls or text stacked right above it
    /// inside the box (an attachment, what the message is about).
    public static func top(ofBox field: CGRect, beside: [CGRect]) -> CGFloat {
        var top = field.minY
        for row in beside.sorted(by: { $0.maxY > $1.maxY }) where row.minY < top && row.maxY > top - 24 && row.midX > field.minX - 24 && row.midX < field.maxX {
            top = row.minY
        }
        return top
    }

    public static func check(_ looks: [FeelListLook], list: String) -> FeelResult {
        var findings: [FeelFinding] = [], since: Double?, reported = false
        for look in looks {
            guard let fault = fault(look) else { (since, reported) = (nil, false); continue }
            let start = since ?? look.t
            since = start
            if !reported, look.t - start >= grace || look == looks.last {
                findings.append(FeelFinding(what: "\"\(list)\": \(fault), from \(FeelResult.number(start)) s"))
                reported = true
            }
        }
        if !looks.contains(where: { $0.shown.height > 0 }) { findings = [.couldNotCheck("\"\(list)\" was not on screen")] }
        return FeelResult.judged(check: FeelCheck.listStaysFilled.name, passing: "\"\(list)\" stayed filled in \(looks.count) looks",
                                 failing: { _ in "\"\(list)\" showed a blank where its words should be" },
                                 measures: ["looks": Double(looks.count)], findings: findings)
    }

    /// A vertical scroll view under a bar runs to both sides of the window. One that stops short takes the bar's blur
    /// with it: what passes under smears and stops. `beside` is anything else drawn level with it, which gives a column
    /// its reason to be narrow.
    public static func reaches(_ list: CGRect, beside: [CGRect], window: CGRect, name: String) -> FeelResult {
        var findings: [FeelFinding] = []
        for (side, gap) in [("left", CGRect(x: window.minX, y: list.minY, width: list.minX - window.minX, height: list.height)),
                            ("right", CGRect(x: list.maxX, y: list.minY, width: window.maxX - list.maxX, height: list.height))]
        where gap.width > 1 && !beside.contains(where: { $0.intersects(gap.insetBy(dx: 0.5, dy: 0)) }) {
            findings.append(FeelFinding(what: "\"\(name)\" stops \(FeelResult.number(gap.width)) pt short of the \(side) side, and the bar's blur stops with it"))
        }
        if list.isEmpty { findings = [.couldNotCheck("\"\(name)\" was not on screen")] }
        return FeelResult.judged(check: FeelCheck.listReachesTheSides.name, passing: "\"\(name)\" runs to both sides of the window",
                                 failing: { _ in "\"\(name)\" stops short of the window's side" }, findings: findings)
    }

    /// The keyboard has a way down. `ways` is each way tried, in order, and whether the keyboard went.
    public static func keyboard(_ ways: [(name: String, worked: Bool)]) -> FeelResult {
        let worked = ways.first { $0.worked }?.name
        let tried = ways.map(\.name).joined(separator: ", ")
        let findings: [FeelFinding] = ways.isEmpty ? [.couldNotCheck("no software keyboard was up")]
            : worked == nil ? [FeelFinding(what: "the keyboard stayed up after \(tried)")] : []
        return FeelResult.judged(check: FeelCheck.keyboardHasAWayDown.name, passing: "the keyboard went after \(worked ?? "")",
                                 failing: { _ in "nothing puts the keyboard away" }, findings: findings)
    }
}
