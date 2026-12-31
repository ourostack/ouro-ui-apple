#if canImport(XCTest) && os(iOS)
public import Foundation
public import OuroFeelCore
import XCTest

extension OuroFeel {
    /// One picture moves on to the next (motion never surprises): turns everything on this screen that can be turned, a wheel, a
    /// slider, a picker or pages side by side, one step on and one back, and fails when a picture on it became another in one
    /// frame. Call it on a screen that has one of those (the system's slider is left out):
    ///
    /// ```swift
    /// feel.expect(feel.picturesMoveOn())
    /// ```
    ///
    /// With nothing to turn it passes, and says so: it has judged nothing. ``picturesMoveOn(for:takes:during:)`` watches a tap instead.
    /// Launch the app with ``injectedRecorderEnvironment``. ``FeelPictures/picturesMoveOn()`` says what passes.
    public func picturesMoveOn() -> FeelResult {
        judgePictures(turns: true, for: 0, takes: 3) {}
    }

    /// The same, while `action` changes what a picture shows: a tap on another kind, a swipe to the next photo. For
    /// `seconds` after it, since a picture can change once something else has come to rest. Call it for a step that stays on
    /// the page: one that opens another page is let through. Check that the step did what it should too, since anything else that
    /// changes on screen can count as the change. When the Mac was too busy to tell, it runs `action` again, up to `takes` times in all: give more than one where it can
    /// be done over, such as a tap on Next.
    public func picturesMoveOn(for seconds: TimeInterval = 1.5, takes: Int = 1, during action: () -> Void) -> FeelResult {
        judgePictures(turns: false, for: seconds, takes: takes, action)
    }

    private func judgePictures(turns: Bool, for seconds: TimeInterval, takes most: Int, _ action: () -> Void) -> FeelResult {
        var result: FeelResult, film: FeelPictures?, takes = 0
        repeat {
            film = recordedPictures(turns: turns) {
                action()
                if seconds > 0 { pause(seconds) }
            }
            takes += 1
            guard let film else {
                result = FeelPictures(width: 0, height: 0, screen: .zero).picturesMoveOn()
                break
            }
            if turns, film.turned.isEmpty, film.notTurned == 0, film.ended == nil, !film.pictures.isEmpty {
                return FeelResult.judged(check: FeelCheck.picturesMoveOn.name, passing: "nothing on this screen can be turned", failing: { _ in "" }, findings: [])
            }
            result = film.picturesMoveOn()
        } while result.measures["too slow to tell", default: 0] > 0 && result.detections.isEmpty && takes < most
        result.measures["takes"] = Double(takes)
        // The pictures it was judged from, for whoever wants to know why.
        if let film, keepsEveryFilm || !result.passed || !result.findings.isEmpty { keep(film) }
        return result
    }

    /// The film, and for each cut the picture before it beside the one after.
    private func keep(_ film: FeelPictures) {
        XCTContext.runActivity(named: "Ouro Feel: \(FeelCheck.picturesMoveOn.name), the pictures") { activity in
            func add(_ data: Data?, _ name: String, _ type: String) {
                guard let data else { return }
                let kept = XCTAttachment(data: data, uniformTypeIdentifier: type)
                (kept.name, kept.lifetime) = (name, .keepAlways)
                activity.add(kept)
            }
            add(film.packed, "ouro-feel-pictures.lzfse", "public.data")
            for (n, cut) in film.cuts().prefix(4).enumerated() { add(film.sideBySide(cut), "ouro-feel-hard-cut-\(n + 1).png", "public.png") }
        }
    }

    private func recordedPictures(turns: Bool, during action: () -> Void) -> FeelPictures? {
        var request = FeelRecording.Request(keys: [])
        (request.pictures, request.turns) = (true, turns)
        let film = Self.recordDirectory.appendingPathComponent(FeelRecording.picturesFile(request.id))
        guard record(request, into: film, timeout: 40, during: action), let data = try? Data(contentsOf: film) else { return nil }
        return FeelPictures(packed: data)
    }
}
#endif
