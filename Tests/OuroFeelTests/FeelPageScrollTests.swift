import OuroFeelCore
import Testing

@Suite("Where a saved page ends")
struct FeelPageScrollTests {
    private let end = ["{{184.3, 70.3}, {33.0, 27.3", "{{38.4, -296.7}, {84.0, 74.2", "{{20.0, 520.0}, {362.0, 108.0", "{{79.3, 640.0}, {125.7, 44.0"]
    private func same(_ after: [String]) -> Bool { FeelPageScroll.isSamePlace(end.joined(separator: "\n"), after.joined(separator: "\n")) }

    @Test("a mascot bobbing on a page that has ended is not a scroll")
    func bobbing() {
        var after = end
        after[1] = "{{36.5, -290.0}, {85.6, 72.4"
        #expect(same(end))
        #expect(same(after))
    }

    @Test("a page that scrolled, even a little, is somewhere else")
    func scrolled() {
        #expect(!same([end[0], "{{38.4, -300.7}, {84.0, 74.2", "{{20.0, 516.0}, {362.0, 108.0", "{{79.3, 636.0}, {125.7, 44.0"]))
        // One long text under a fixed bar: only one thing moves, but far.
        #expect(!FeelPageScroll.isSamePlace("{{0.0, 0.0}, {402.0, 60.0\n{{9.0, 70.0}, {40.0, 20.0\n{{0.0, 90.0}, {402.0, 3000.0",
                                            "{{0.0, 0.0}, {402.0, 60.0\n{{9.0, 70.0}, {40.0, 20.0\n{{0.0, -300.0}, {402.0, 3000.0"))
        #expect(!same(end + ["{{0.0, 700.0}, {10.0, 10.0"]))
    }
}
