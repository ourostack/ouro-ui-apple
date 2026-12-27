import Foundation

/// Whether a drag moved a page, for ``OuroFeel`` to know when it has saved a page to its end.
public enum FeelPageScroll {
    /// True when `before` and `after`, a line per named thing as "{{x, y}, {width, height", show the page in one place.
    ///
    /// A mascot that bobs isn't a page that scrolls: fewer than half the things may drift, each by up to 24 points. A
    /// scroll moves most of what's on a page, or moves something further.
    public static func isSamePlace(_ before: String, _ after: String) -> Bool {
        if before == after { return true }
        let old = before.split(separator: "\n"), new = after.split(separator: "\n")
        guard old.count == new.count else { return false }
        var moved = 0
        for (was, now) in zip(old, new) where was != now {
            let from = numbers(was), to = numbers(now)
            guard from.count == 4, to.count == 4, zip(from, to).allSatisfy({ abs($0 - $1) <= 24 }) else { return false }
            moved += 1
        }
        return moved * 2 < old.count
    }

    private static func numbers(_ line: Substring) -> [Double] {
        line.split(whereSeparator: { "{}, ".contains($0) }).compactMap { Double($0) }
    }
}
