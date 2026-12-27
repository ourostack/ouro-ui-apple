#if canImport(XCTest) && os(iOS)
public import OuroFeelCore
import XCTest

extension OuroFeel {
    /// A movement carries on when interrupted (motion and chrome never surprise). `start` sets `key` moving, and once it
    /// is on its way the app's recorder presses `control`, inside the app, where no idle wait or busy runner delays it.
    /// Pass the control that sends it back, or the same one again:
    ///
    /// ```swift
    /// feel.expect(feel.keepsMoving("drawer", whenPressing: "drawer.close") { app.buttons["drawer.open"].tap() })
    /// ```
    ///
    /// Launch the app with ``injectedRecorderEnvironment``. A take in which the movement couldn't be interrupted or judged
    /// is filmed again, up to five in all, so leave `key` where `start` can set it moving again. Pressing is VoiceOver's
    /// activation, so this doesn't cover a finger that catches something mid-flight.
    public func keepsMoving(_ key: String, whenPressing control: String, _ start: () -> Void) -> FeelResult {
        var request = FeelRecording.Request(keys: [key])
        request.interruptedBy = control
        var film: FeelFilm, result: FeelResult, takes = 0
        repeat {
            request.id += "+"
            film = recordedFilm(request, during: start)
            result = film.keepsMoving(key)
            takes += 1
            // No recorder in the app, so none next time either.
            if film.stalledAt == 0 { break }
        } while !result.passed && result.detections.isEmpty && takes < 5
        result.measures["takes"] = Double(takes)
        if !result.passed {
            let frames = XCTAttachment(data: film.json, uniformTypeIdentifier: "public.json")
            (frames.name, frames.lifetime) = ("ouro-feel-interruption-film.json", .keepAlways)
            XCTContext.runActivity(named: "Ouro Feel: \(key), interrupted") { $0.add(frames) }
        }
        return result
    }
}
#endif
