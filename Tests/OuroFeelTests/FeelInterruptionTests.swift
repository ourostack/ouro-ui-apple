import CoreGraphics
import Foundation
@testable import OuroFeelCore
import Testing

/// Films in the shape the in-app recorder makes: one place a frame, 60 a second, interrupted at the tenth.
struct FeelInterruptionTests {
    private func film(_ xs: [Double], interruptedAt frame: Int? = 9, times: [Double]? = nil) -> FeelFilm {
        var film = FeelFilm(window: CGRect(x: 0, y: 0, width: 400, height: 800), frames: xs.enumerated().map { i, x in
            FeelFrame(t: times?[i] ?? Double(i) / 60, seen: [FeelSeen(key: "card", frame: CGRect(x: x, y: 200, width: 100, height: 60))])
        }, timedBy: FeelRecording.timedBy)
        film.interruptedAt = frame.map { film.frames[$0].t }
        return film
    }

    /// On its way at 7 pt a frame when it is interrupted.
    private let going = (0..<10).map { 20 + Double($0) * 7 }
    private func ease(from: Double, to: Double, frames: Int) -> [Double] {
        (1...frames).map { i in
            let p = Double(i) / Double(frames)
            return from + (to - from) * p * p * (3 - 2 * p)
        }
    }

    /// Read off iOS 27.3: a spring told to go back holds for three frames, then draws where it has got to.
    @Test func aSpringThatTurnsBackPasses() {
        let after = [152.8, 152.8, 163.8, 161.9, 158.2, 153.3, 147.5, 139.7, 132.9, 126, 119, 112, 106, 100, 95, 90]
        let result = film([101.0, 112.3, 123.1, 133.5, 143.4, 152.8] + after, interruptedAt: 5).keepsMoving("card")
        #expect(result.passed, "\(result.text)")
    }

    /// Read off iOS 27.3: UIKit told to start over from the end it had not reached.
    @Test func startingOverFromTheEndJumps() {
        let result = film([40.9, 45.5, 50.5, 56.0, 61.9, 68.3, 259.8, 259.3, 258.3, 256.9, 255.0, 252.8, 250.0, 246.8, 243.2], interruptedAt: 5)
            .keepsMoving("card")
        #expect(result.detections.count == 1, "\(result.text)")
        #expect(result.detections.first?.what.contains("jumped 191.500 pt") == true, "\(result.text)")
    }

    /// The first movement's completion puts it in place long after the interruption.
    @Test func aLateJumpIsCaught() {
        let back = ease(from: 83, to: 40, frames: 20)
        #expect(!film(going + back + [200, 200, 200]).keepsMoving("card").detections.isEmpty)
    }

    @Test func goingOnFurtherWithoutADipPasses() {
        let result = film(going + (1...20).map { 83 + Double($0) * 7 } + (1...6).map { 223 + Double($0) }).keepsMoving("card")
        #expect(result.passed, "\(result.text)")
    }

    @Test func stoppingAndStartingAgainLosesItsSpeed() {
        let result = film(going + ease(from: 83, to: 500, frames: 60)).keepsMoving("card")
        #expect(result.detections.first?.what.contains("lost its speed") == true, "\(result.text)")
        // The same after standing still for a fifth of a second.
        #expect(!film(going + Array(repeating: 83, count: 12) + (1...20).map { 83 + Double($0) * 7 }).keepsMoving("card").detections.isEmpty)
    }

    /// A slow machine draws fewer frames, or the same one for a while, and each holds as much of the movement as the time it took.
    @Test func aBusyMachineIsNotAJump() {
        let places = going + (1...30).map { 83 + Double($0) * 7 }
        let kept = places.indices.filter { $0 < 11 || $0 % 5 == 0 }
        let sparse = film(kept.map { places[$0] }, times: kept.map { Double($0) / 60 }).keepsMoving("card")
        #expect(sparse.passed, "\(sparse.text)")
        // Frozen on screen for longer than a movement can be judged across: not a pass, and not a jump either.
        let frozen = film(going + Array(repeating: 83, count: 14) + (15...30).map { 83 + Double($0) * 7 }).keepsMoving("card")
        #expect(!frozen.passed && frozen.detections.isEmpty, "\(frozen.text)")
    }

    @Test func whatWasNotSeenNeverPasses() {
        for unseen in [film(going, interruptedAt: nil), film([], interruptedAt: nil), film(Array(repeating: 20, count: 20)), film(going)] {
            let result = unseen.keepsMoving("card")
            #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
        }
    }
}
