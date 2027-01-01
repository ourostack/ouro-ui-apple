import CoreGraphics
import OuroFeelCore
import Testing

@Suite("Where a saved page ends")
struct FeelPageScrollTests {
    /// A bar, a mascot at `mascot` and two rows that start at `row`.
    private func read(mascot: Double, row: Double) -> String {
        "{{184.3, 70.3}, {33.0, 27.3\n{{38.4, \(mascot)}, {84.0, 74.2\n{{20.0, \(row)}, {362.0, 108.0\n{{20.0, \(row + 120)}, {362.0, 108.0"
    }

    @Test("a finger goes down the side of a page, clear of the strip beside the camera on a phone on its side")
    func side() {
        func side(_ width: CGFloat, _ height: CGFloat, page: CGRect? = nil) -> CGFloat {
            let window = CGRect(x: 0, y: 0, width: width, height: height)
            return FeelPageScroll.side(of: page ?? window, in: window).rounded()
        }
        #expect(side(402, 874) == 12)
        #expect(side(874, 402) == 70, "past the strip, 62 points wide, and still in the margin")
        #expect(side(1210, 834) == 36, "an iPad has no strip")
        #expect(side(667, 375) == 20, "nor has an iPhone SE")
        #expect(side(678, 466) == 20, "nor a shut Duo")
        #expect(side(874, 402, page: CGRect(x: 437, y: 0, width: 437, height: 402)) == 450, "a page that starts past the strip")
        #expect(side(874, 402, page: CGRect(x: 0, y: 0, width: 120, height: 402)) == 60, "never off a narrow page")
    }

    @Test("a mascot that bobs on a page that has ended leaves it in one place")
    func bobbing() {
        #expect(FeelPageScroll.place([read(mascot: -296.7, row: 520), read(mascot: -299.1, row: 520)])
            == FeelPageScroll.place([read(mascot: -290, row: 520), read(mascot: -292.4, row: 520)]))
    }

    @Test("a page that scrolled a little is somewhere else, with a mascot bobbing or not")
    func scrolled() {
        #expect(FeelPageScroll.place([read(mascot: -296.7, row: 520), read(mascot: -299.1, row: 520)])
            != FeelPageScroll.place([read(mascot: -300.7, row: 516), read(mascot: -303.1, row: 516)]))
        #expect(FeelPageScroll.place([read(mascot: 9, row: 520), read(mascot: 9, row: 520)])
            != FeelPageScroll.place([read(mascot: 5, row: 516), read(mascot: 5, row: 516)]))
    }

    @Test("when something came or went between two reads, the last one stands")
    func cameAndWent() {
        let last = read(mascot: 9, row: 520)
        #expect(FeelPageScroll.place([last + "\n{{0.0, 700.0}, {10.0, 10.0", last]) == last)
        #expect(FeelPageScroll.place([]).isEmpty)
    }

    @Test("a page that is still scrolling by itself is not one place")
    func stillScrolling() {
        #expect(FeelPageScroll.place([read(mascot: 300, row: 520), read(mascot: 290, row: 510)])
            != FeelPageScroll.place([read(mascot: 100, row: 320), read(mascot: 90, row: 310)]))
    }

    @Test("a mascot that hops now and then matches itself at rest, and a page that scrolled still doesn't")
    func hopping() {
        let rest = FeelPageScroll.place([read(mascot: 9, row: 520), read(mascot: 9, row: 520)])
        let hop = FeelPageScroll.place([read(mascot: 9, row: 520), read(mascot: 2, row: 520)])
        #expect(FeelPageScroll.isSame(rest, hop))
        #expect(FeelPageScroll.isSame(hop, rest))
        #expect(!FeelPageScroll.isSame(hop, FeelPageScroll.place([read(mascot: 5, row: 516), read(mascot: 5, row: 516)])))
        #expect(!FeelPageScroll.isSame(rest, rest + "\n{{0.0, 700.0}, {10.0, 10.0"))
    }

    @Test("a list that puts a new row where another was, a few points off, has scrolled")
    func recycled() {
        #expect(!FeelPageScroll.isSame(read(mascot: 9, row: 520), read(mascot: 9, row: 513)))
    }

    /// A page as XCTest prints it, with one row at `row` and what's in its tab bar.
    private func tree(row: Double, bar: String) -> String {
        """
        Element subtree:
         →Application, 0x107748000, pid: 16577, label: 'Spoonjoy'
            Window (Main), 0x107748100, {{0.0, 0.0}, {402.0, 874.0}}
              Other, 0x107748200, {{0.0, 0.0}, {402.0, 874.0}}
                Button, 0x107748300, {{20.0, \(row)}, {362.0, 108.0}}, label: 'Lemon pasta
        with 0x peas'
                TabBar, 0x107748f00, {{0.0, 791.0}, {402.0, 83.0}}, label: 'Tab Bar'
        \(bar)
              Other, 0x10774b5c0, {{0.0, 62.0}, {402.0, 778.0}}, label: 'After the bar'
        Path to element:
         →Application, 0x102db6f80, pid: 16577, label: 'Spoonjoy'
        """
    }

    // Spoonjoy's kitchen at its end, on an iPhone 17 (2026-12-27): each drag turned one of these into the other.
    private let shrunk = """
                      Button, 0x107749040, {{28.0, 798.0}, {48.0, 48.0}}, label: 'Kitchen', value: Collapsed, Selected
                        Image, 0x107749400, {{35.3, 808.0}, {33.3, 28.0}}, identifier: 'house.fill', label: 'home'
                    Button, 0x10774abc0, {{326.0, 798.0}, {48.0, 48.0}}, label: 'Search'
        """
    private let whole = """
                      Button, 0x10903bc00, {{25.0, 795.0}, {80.4, 54.0}}, identifier: 'house', label: 'Kitchen', Selected
                        Image, 0x10903bd40, {{48.7, 801.0}, {33.3, 28.0}}, identifier: 'house.fill', label: 'home'
                      Button, 0x10903be80, {{85.4, 795.0}, {80.4, 54.0}}, identifier: 'book', label: 'Recipes'
                    Button, 0x109034dc0, {{319.0, 791.0}, {62.0, 62.0}}, identifier: 'magnifyingglass', label: 'Search'
        """

    @Test("a tab bar that shrinks and comes back leaves a page that has ended in one place")
    func shrinkingTabBar() {
        let one = FeelPageScroll.things(tree(row: 520, bar: shrunk)), other = FeelPageScroll.things(tree(row: 520, bar: whole))
        #expect(one == "{{20.0, 520.0}, {362.0, 108.0\ntab bar\ntab bar\ntab bar\ntab bar\n{{0.0, 62.0}, {402.0, 778.0")
        #expect(FeelPageScroll.isSame(one, other))
    }

    @Test("the tab bar still counts as things that kept still, so a page with little on it but a mascot has an end")
    func mascotAboveATabBar() {
        let reads = [520.0, 517, 514, 517].map { FeelPageScroll.things(tree(row: $0, bar: whole)) }
        let later = [508.0, 511, 514, 511].map { FeelPageScroll.things(tree(row: $0, bar: shrunk)) }
        #expect(FeelPageScroll.isSame(FeelPageScroll.place(reads), FeelPageScroll.place(later)))
    }

    @Test("a page that scrolled has moved, whatever its tab bar did")
    func scrolledUnderATabBar() {
        #expect(!FeelPageScroll.isSame(FeelPageScroll.things(tree(row: 520, bar: shrunk)), FeelPageScroll.things(tree(row: 516, bar: whole))))
        #expect(!FeelPageScroll.isSame(FeelPageScroll.things(tree(row: 520, bar: whole)), FeelPageScroll.things(tree(row: 516, bar: whole))))
    }
}
