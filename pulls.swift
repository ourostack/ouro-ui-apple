
extension FeelTests {
    func testPullsThenTheWork() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else { throw XCTSkip("Duo only") }
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        start("13")
        for _ in 0..<3 where app.frame.width > app.frame.height { try hinge.rotateRight() }
        try hinge.set(.open)
        let left: [(CGFloat, CGFloat, CGFloat)] = [(13.5, 384, 292), (13.5, 288, 380)]
        let inner: [(CGFloat, CGFloat, CGFloat)] = [(40, 384, 292), (40, 288, 380)]
        let right: [(CGFloat, CGFloat, CGFloat)] = [(513.2, 416, 254), (513.2, 256, 418)]
        let farRight: [(CGFloat, CGFloat, CGFloat)] = [(560, 416, 254), (560, 256, 418)]
        let ways: [(String, [(CGFloat, CGFloat, CGFloat)])] = [
            ("none", []), ("left edge", left), ("left inner", inner), ("right", right), ("far right", farRight),
            ("left edge, up only", [left[0]]), ("right, up only", [right[0]]), ("both", left + right), ("none again", []),
        ]
        for (name, pulls) in ways {
            start("13")
            sleep(2)
            for (x, from, to) in pulls {
                let origin = app.coordinate(withNormalizedOffset: .zero)
                origin.withOffset(CGVector(dx: x, dy: from)).press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: to)),
                                                                   withVelocity: .slow, thenHoldForDuration: 0.2)
                sleep(1)
            }
            let note = see("Housesitter is working on")
            var swipes = 0
            for _ in 0..<4 where !note.isHittable { app.swipeUp(); swipes += 1 }
            let work = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Setting up the kitchen iMac")).firstMatch
            var taps = 0, opened = false
            while taps < 3 && !opened {
                let at = note.exists ? note.frame : .null
                note.tap(); taps += 1
                opened = work.waitForExistence(timeout: 10)
                print("PULL486 \(name): swipes \(swipes), tap \(taps) on \(at), opened \(opened)")
            }
            try hinge.shot("pulls \(name)")
        }
    }
}
