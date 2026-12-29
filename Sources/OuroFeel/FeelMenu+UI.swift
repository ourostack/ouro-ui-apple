#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import XCTest

extension OuroFeel {
    // MARK: Menus

    /// Taps `element` without XCTest's wait for the app's animations to finish, which on iOS 27 a menu can keep
    /// from ending: on a screen with tabs, XCTest waited out its 60 seconds after the tap that opened a menu in the
    /// navigation bar, and again after the tap that picked from it (#640). Use it for both: the button that opens a menu, iOS's own More menu among them,
    /// and the item you pick.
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

    /// How long an overlay has to go away after a tap made without the wait for animations: a second more, for its exit.
    var leaving: TimeInterval { timeout + 1 }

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

    /// Runs `act`, a tap or a key press, without XCTest's wait of up to 60 seconds before it and after it for the app's
    /// animations to end. On iOS 27 that wait can run out though nothing moves: at a menu (#640), and after a fold that
    /// leaves a screen with tabs (#793). XCTest still waits for the app's main thread to be free. The switch isn't in
    /// XCTest's headers, so where a later Xcode drops it, the tap only goes back to being slow.
    func withoutAnimationWait(_ act: () -> Void) {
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
