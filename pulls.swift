extension FeelTests {
    func testPullsThenTheWork() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else { throw XCTSkip("Duo only") }
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        start("13")
        for _ in 0..<3 where app.frame.width > app.frame.height { try hinge.rotateRight() }
        try hinge.set(.open)
        let both: [(CGFloat, CGFloat, CGFloat)] = [(13.5, 384, 292), (13.5, 288, 380), (513.2, 416, 254), (513.2, 256, 418)]
        // What runs before the page is scrolled to its end, and how long the tap waits after the last swipe.
        let ways: [(name: String, look: Bool, pulls: Bool, wait: UInt32)] = [
            ("nothing", false, false, 0), ("look", true, false, 0), ("look, then wait", true, false, 2), ("pulls", false, true, 0),
            ("look again", true, false, 0), ("look, then wait again", true, false, 2), ("nothing again", false, false, 0), ("look a third time", true, false, 0),
        ]
        for way in ways {
            start("13")
            sleep(2)
            if way.look { OuroFeel(app).look().forEach { print("LOOK486 \($0.summary)") } }
            if way.pulls {
                for (x, from, to) in both {
                    let origin = app.coordinate(withNormalizedOffset: .zero)
                    origin.withOffset(CGVector(dx: x, dy: from)).press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: to)),
                                                                       withVelocity: .slow, thenHoldForDuration: 0.2)
                }
            }
            let note = see("Housesitter is working on")
            for _ in 0..<4 where !note.isHittable { app.swipeUp() }
            let swiped = Date()
            if way.wait > 0 { sleep(way.wait) }
            let work = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Setting up the kitchen iMac")).firstMatch
            var taps = 0, opened = false
            while taps < 3 && !opened {
                let after = Date().timeIntervalSince(swiped)
                note.tap(); taps += 1
                opened = work.waitForExistence(timeout: 10)
                print("PULL486 \(way.name): tap \(taps), \(after) s after the last swipe, opened \(opened), now at \(note.exists ? note.frame : .null)")
            }
            try hinge.shot("after \(way.name)")
        }
    }
}
