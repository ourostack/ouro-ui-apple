import OuroFeelCore
import Testing

@Suite("Where a saved page ends")
struct FeelPageScrollTests {
    /// A bar, a mascot at `mascot` and two rows that start at `row`.
    private func read(mascot: Double, row: Double) -> String {
        "{{184.3, 70.3}, {33.0, 27.3\n{{38.4, \(mascot)}, {84.0, 74.2\n{{20.0, \(row)}, {362.0, 108.0\n{{20.0, \(row + 120)}, {362.0, 108.0"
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
}
