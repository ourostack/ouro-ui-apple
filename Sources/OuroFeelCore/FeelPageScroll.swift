import Foundation

/// Where a page is, for ``OuroFeel`` to know when it has saved one to its end.
public enum FeelPageScroll {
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
}
