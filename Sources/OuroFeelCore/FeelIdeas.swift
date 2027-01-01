public import CoreGraphics

/// There's a way to send an idea, under your intent is the unit: a control where people look for help or settings, one press
/// from where the app opens.
///
/// From Spoonjoy, whose only way was an email link in About, inside Settings, and Anyhoo, which had none (ouro-ui-apple#661).
public enum FeelIdeas {
    /// How the search went.
    public enum Look: Equatable, Sendable {
        /// The control is on the page the presses led to.
        case found
        /// That page has no such control.
        case missing
        /// A button to press on the way wasn't there.
        case noButton(String)
        /// That button was there, and covered or switched off.
        case cannotPress(String)
        /// The page goes on further than was looked at.
        case notAllSeen
        case unreadable
    }

    /// - Parameters:
    ///   - through: the buttons pressed on the way, from where the app opened.
    ///   - called: the words on the control.
    public static func check(_ look: Look, through: [String], called: String) -> FeelResult {
        let way = through.isEmpty ? "on the first screen" : "through " + through.map { "\"\($0)\"" }.joined(separator: ", then ")
        var findings: [FeelFinding] = []
        switch look {
        case .found:
            if through.count > 1 { findings.append(FeelFinding(what: "\"\(called)\" is \(way), \(through.count) presses from where the app opens")) }
        case .missing: findings.append(FeelFinding(what: "nothing called \"\(called)\" was found \(way)"))
        case .noButton(let name): findings.append(.couldNotCheck("there was no button \"\(name)\" to press"))
        case .cannotPress(let name): findings.append(.couldNotCheck("the button \"\(name)\" was there but couldn't be pressed"))
        case .notAllSeen: findings.append(.couldNotCheck("nothing called \"\(called)\" was seen \(way), but the page goes on further than was looked at"))
        case .unreadable: findings.append(.couldNotCheck("nothing could be read on screen \(way)"))
        }
        return FeelResult.judged(check: FeelCheck.hasAWayToSendAnIdea.name,
                                 passing: "\"\(called)\" is \(way)",
                                 failing: { _ in look == .found ? "the way to send an idea is buried" : "no way to send an idea was found" },
                                 measures: ["presses": Double(through.count)], findings: findings)
    }

    /// Where down the side of a page to start a drag that moves it: near three quarters of the way down, off everything in
    /// `taken`. Nil when all of the page would take the drag for itself.
    public static func dragStart(in page: CGRect, taken: [CGRect]) -> CGFloat? {
        let x = page.minX + page.width * 0.03
        return stride(from: page.minY + page.height * 0.3, through: page.minY + page.height * 0.9, by: 4)
            .filter { y in !taken.contains { $0.insetBy(dx: 0, dy: -4).contains(CGPoint(x: x, y: y)) } }
            .min { abs($0 - page.minY - page.height * 0.75) < abs($1 - page.minY - page.height * 0.75) }
    }

    /// Whether two scroll views are one page: a pager and the list that fills it are.
    public static func isSame(_ one: CGRect, _ other: CGRect) -> Bool { overlap(one, other) >= 0.8 }

    /// Whether a box that scrolls may have more in it than it shows, going by the frames of everything `inside` it, and of the
    /// `items` there: what has nothing in it. A list builds a row only as it comes near, so rows that end near the foot may go
    /// on. A low box with one line in it, or a row of pictures with names under them, is all there is.
    public static func holdsMore(_ box: CGRect, showing inside: [CGRect], items: [CGRect]) -> Bool {
        let inside = inside.filter { !$0.isEmpty }, items = items.filter { !$0.isEmpty }
        if inside.contains(where: { $0.minY < box.minY - 1 || $0.maxY > box.maxY + 1 }) { return true }
        // From one row to the next: a row can be mostly space, with only its words to be read.
        let tops = items.map(\.minY).sorted(), step = zip(tops, tops.dropFirst()).map { $1 - $0 }.max() ?? 0
        guard let foot = inside.filter({ $0.height < box.height - 1 }).map(\.maxY).max(), foot >= box.maxY - max(40, step) else { return false }
        guard let top = items.min(by: { $0.minY < $1.minY }) else { return true }
        let line = items.filter { $0.minY < top.maxY - 1 }, below = items.filter { $0.minY >= top.maxY - 1 }
        let sideBySide = line.contains { $0.minX >= top.maxX - 1 || $0.maxX <= top.minX + 1 }
        if below.isEmpty { return !sideBySide && box.height >= 100 }
        // In a list the next row starts at the same edge and is as tall. A name under its picture isn't.
        return !sideBySide || line.contains { one in below.contains { abs($0.minX - one.minX) <= 2 && abs($0.height - one.height) <= 2 } }
    }

    /// Whether one of the `boxes` on a page is gone from it, `now` that the page went `up` that far. A box like it may have
    /// come in since, so each has to be where the page took it. Nil when nobody can tell how far the page went.
    public static func lost(_ boxes: [CGRect], among now: [CGRect], up: CGFloat?) -> Bool {
        guard let up else { return !boxes.isEmpty }
        return boxes.contains { box in
            !now.contains { abs($0.minX - box.minX) <= 12 && abs($0.minY - (box.minY - up)) <= 12 }
        }
    }

    /// The page that was at `area`, in a later look. A sheet that grew is still the same page.
    public static func page(_ area: CGRect, among areas: [CGRect]) -> CGRect? {
        areas.filter { overlap($0, area) >= 0.3 }.max { overlap($0, area) < overlap($1, area) }
    }

    /// How much of both together is in both.
    private static func overlap(_ one: CGRect, _ other: CGRect) -> CGFloat {
        let both = one.intersection(other)
        guard !both.isNull, both.width > 0, both.height > 0 else { return 0 }
        let shared = both.width * both.height
        return shared / (one.width * one.height + other.width * other.height - shared)
    }
}
