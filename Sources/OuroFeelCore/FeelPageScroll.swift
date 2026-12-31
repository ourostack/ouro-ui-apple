public import CoreGraphics
import Foundation

/// Where a page is, for ``OuroFeel`` to know when it has saved one to its end.
public enum FeelPageScroll {
    /// How far across to put a finger to scroll `page`: down its side, where a drag lands on nothing it could turn or slide.
    /// On a phone on its side that is clear of the strip beside the camera, where a drag moves nothing (ouro-ui-apple#562).
    public static func side(of page: CGRect, in window: CGRect) -> CGFloat {
        let side = page.minX + page.width * 0.03
        // Only a phone with a camera in its screen is over twice as wide as it is tall. The strip is 62 of an iPhone 17
        // Pro's 874 points, and just past it is still the page's own margin.
        guard window.width > window.height * 2 else { return side }
        return max(side, min(window.minX + window.width * 0.08, page.midX))
    }

    /// Where everything with a name is in `tree` (`app.debugDescription`), a line each, without what it says: a time that
    /// ticks is not a page that scrolls. The tab bar and what's in it are each "tab bar", for ``isSame(_:_:)`` to leave out.
    package static func things(_ tree: String) -> String {
        var bar: Int?, places: [Substring] = []
        for line in tree.split(separator: "\n") {
            if line.hasPrefix("Path to element") { break }
            let indent = line.prefix { $0 == " " }.count, node = line.dropFirst(indent)
            // A label can run over several lines; only an element's first line has its address.
            guard node.contains(", 0x") else { continue }
            if bar.map({ indent <= $0 }) ?? true { bar = node.hasPrefix("TabBar,") ? indent : nil }
            guard node.contains(", label: '"), let open = node.firstRange(of: "{{"), let close = node.firstRange(of: "}}") else { continue }
            places.append(bar == nil ? node[open.lowerBound..<close.lowerBound] : tabBar)
        }
        return places.joined(separator: "\n")
    }

    private static let tabBar: Substring = "tab bar"

    /// The last of `reads`, taken while nobody touches the page, a line per thing on it, with "moving" for each line that
    /// changed between them: a mascot that bobs for ever isn't a page that scrolls. It's the last read as it is when things
    /// came or went between the reads, since no line can be told from another, and when most lines moved, since that is a
    /// page still scrolling.
    public static func place(_ reads: [String]) -> String {
        guard let last = reads.last?.split(separator: "\n", omittingEmptySubsequences: false) else { return "" }
        let earlier = reads.dropLast().map { $0.split(separator: "\n", omittingEmptySubsequences: false) }
        guard earlier.allSatisfy({ $0.count == last.count }) else { return reads.last ?? "" }
        let still = last.indices.map { line in earlier.allSatisfy { $0[line] == last[line] } }
        guard still.count(where: { !$0 }) * 2 < last.count else { return reads.last ?? "" }
        return zip(last, still).map { $1 ? String($0) : "moving" }.joined(separator: "\n")
    }

    /// Whether two ``place(_:)``s are one place. A line that moved by itself in either matches: a mascot that hops now and
    /// then is caught moving in one and resting in the other. The tab bar doesn't count: iOS can shrink its tabs into one and
    /// bring them back on each drag, so a page at its end would never look like one place.
    public static func isSame(_ one: String, _ other: String) -> Bool {
        let one = one.split(separator: "\n", omittingEmptySubsequences: false).filter { $0 != tabBar }
        let other = other.split(separator: "\n", omittingEmptySubsequences: false).filter { $0 != tabBar }
        return one.count == other.count && zip(one, other).allSatisfy { (a: Substring, b: Substring) -> Bool in a == b || a == "moving" || b == "moving" }
    }
}
