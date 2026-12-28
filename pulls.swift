extension FeelTests {
    func testPullsThenTheWork() throws {
        guard ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"] != nil else { throw XCTSkip("Duo only") }
        let hinge = try OuroDuoHinge()
        try hinge.set(.closed)
        start("13")
        for _ in 0..<3 where app.frame.width > app.frame.height { try hinge.rotateRight() }
        try hinge.set(.open)
        let left: [(CGFloat, CGFloat, CGFloat)] = [(13.5, 384, 292), (13.5, 288, 380)]
        let right: [(CGFloat, CGFloat, CGFloat)] = [(513.2, 416, 254), (513.2, 256, 418)]
        // An open Duo gets a touch aimed at the app's window, and may not get one aimed at the app.
        func drag(_ x: CGFloat, _ from: CGFloat, _ to: CGFloat) {
            let origin = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: x, dy: from)).press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: to)),
                                                               withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        enum Before { case nothing, look, words, pulls([(CGFloat, CGFloat, CGFloat)]) }
        enum Swipes { case app, window, none }
        let ways: [(name: String, before: Before, swipes: Swipes)] = [
            ("nothing, app swipes", .nothing, .app), ("look, app swipes", .look, .app), ("look, window swipes", .look, .window),
            ("nothing, no swipes", .nothing, .none), ("look, no swipes", .look, .none), ("nothing, window swipes", .nothing, .window),
            ("both pulls, app swipes", .pulls(left + right), .app), ("left pulls, app swipes", .pulls(left), .app),
            ("right pulls, app swipes", .pulls(right), .app), ("words only, app swipes", .words, .app),
            ("look, window swipes again", .look, .window),
        ]
        for (index, way) in ways.enumerated() {
            start("13")
            sleep(2)
            let note = see("Housesitter is working on")
            func say(_ when: String) {
                print("PULL486 \(way.name): \(when), button at \(note.exists ? note.frame : .null), hittable \(note.exists && note.isHittable)")
            }
            say("opened")
            switch way.before {
            case .nothing: break
            case .look: _ = OuroFeel(app).look()
            case .words: _ = OuroFeel(app).wordsAreWhole()
            case .pulls(let drags):
                for (x, from, to) in drags { drag(x, from, to); say("dragged \(x) from \(from) to \(to)") }
            }
            say("before the swipes")
            for turn in 1...4 where !note.isHittable {
                switch way.swipes {
                case .app: app.swipeUp()
                case .window: drag(note.frame.midX, 560, 260)
                case .none: continue
                }
                say("swipe \(turn)")
            }
            try hinge.shot("p3-\(index) before the tap")
            let work = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Setting up the kitchen iMac")).firstMatch
            for tap in 1...2 {
                note.tap()
                say("tap \(tap) landed")
                let opened = work.waitForExistence(timeout: 6)
                print("PULL486 \(way.name): tap \(tap) opened \(opened)")
                if opened { break }
                try hinge.shot("p3-\(index) after tap \(tap)")
            }
        }
    }
}
