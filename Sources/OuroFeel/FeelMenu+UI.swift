#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import XCTest

extension OuroFeel {
    // MARK: Menus

    /// Taps `element` without XCTest's wait for the app's animations to finish, which on iOS 27 an open menu never lets
    /// end: XCTest waited out its 60 seconds after the tap that opened a plain SwiftUI `Menu`, and again before the tap that
    /// picked from it (#640). Use it for both: the button that opens a menu, iOS's own More menu among them, and the item you
    /// pick.
    ///
    /// ```swift
    /// feel.tap(app.buttons["BottomOverflowBarButtonItem"].firstMatch)   // the More menu of an iPhone Duo folded shut
    /// feel.tap(app.buttons["Chefs"].firstMatch)
    /// ```
    ///
    /// Before it taps, it waits up to ``timeout`` for the element to be there and then to stop moving. It doesn't wait
    /// for what the tap started, so wait for what you expect next, as after any tap.
    public func tap(_ element: XCUIElement) {
        _ = element.waitForExistence(timeout: timeout)
        tapOnceStill({ (try? element.snapshot()).map { [$0.frame] } }) { element.tap() }
    }

    /// How long an overlay has to go away after a tap made without the wait for animations: its exit is part of it.
    var leaving: TimeInterval { timeout * 2 }

    /// Runs `tap`, without the wait for animations, once `frames` hold still.
    func tapOnceStill(_ frames: () -> [CGRect]?, _ tap: () -> Void) {
        onceStill(frames)
        withoutAnimationWait(tap)
    }

    /// Returns once two reads in a row give the same `frames`, or after two seconds.
    func onceStill(_ frames: () -> [CGRect]?) {
        var last = frames()
        wait(2) {
            let now = frames()
            defer { last = now }
            return now == last
        }
    }

    /// XCTest still waits for the app's main thread to be free. The switch isn't in XCTest's headers, so where a later
    /// Xcode drops it, the tap only goes back to being slow.
    func withoutAnimationWait(_ act: () -> Void) {
        if true { return act() }
        let key = "idleAnimationWaitEnabled"
        guard app.responds(to: NSSelectorFromString("setIdleAnimationWaitEnabled:")),
              app.responds(to: NSSelectorFromString("isIdleAnimationWaitEnabled")) else { return act() }
        let was = app.value(forKey: key)
        app.setValue(false, forKey: key)
        defer { app.setValue(was, forKey: key) }
        act()
    }
}
#endif
