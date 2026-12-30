import CoreGraphics
import Foundation

/// When `OuroPhone` taps, apart from XCUITest so it can be tested without a simulator.
package enum OuroPhoneTaps {
    /// How long between two looks at where something is.
    package static let look: TimeInterval = 0.5

    /// Waits until two looks in a row find something at the same place and it can be tapped. `place` is nil while it isn't
    /// there. `canTap` is asked only once it is still: XCUITest fails a test that asks about something on its way in (#194).
    package static func holdsStill(within timeout: TimeInterval, place: () -> CGRect?, canTap: () -> Bool,
                                   clock: () -> Date = Date.init, pause: (TimeInterval) -> Void) -> Bool {
        let end = clock().addingTimeInterval(timeout)
        var last: CGRect?
        while true {
            let now = place()
            if let now, now == last, canTap() { return true }
            last = now
            if clock() >= end { return false }
            pause(look)
        }
    }

    /// The same, for something that can be tapped whenever it is still. Kept beside the one above, which came after v1.26.0.
    package static func holdsStill(within timeout: TimeInterval, place: () -> CGRect?, clock: () -> Date = Date.init,
                                   pause: (TimeInterval) -> Void) -> Bool {
        holdsStill(within: timeout, place: place, canTap: { true }, clock: clock, pause: pause)
    }

    package enum Outcome: Equatable { case worked, neverStill, neverWorked }

    /// Taps, each time once it holds still, until `worked`. A tap that worked late, after `worked` gave up on it, counts:
    /// the thing may be gone by then, so that is asked again before it is called missing.
    package static func tap(within timeout: TimeInterval, still: (TimeInterval) -> Bool, tap: () -> Void, worked: () -> Bool,
                            clock: () -> Date = Date.init) -> Outcome {
        let end = clock().addingTimeInterval(timeout)
        var tapped = false
        repeat {
            guard still(max(0, end.timeIntervalSince(clock()))) else { return tapped && worked() ? .worked : tapped ? .neverWorked : .neverStill }
            tap()
            tapped = true
            if worked() { return .worked }
        } while clock() < end
        return .neverWorked
    }
}
