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

    /// Read off Drift: the trackpad, told to go back while the keyboard came up, stood 100 points away from where it was
    /// and from where it was going, in a frame slow enough to hide it in the speed.
    @Test func aJumpAwayFromBothMovementsIsCaughtOnABusyMachine() {
        let result = film([634.7, 607.8, 582.3, 558.0, 535.1, 634.8, 567.4, 551.3, 540.7, 532.9, 528.3, 527.3], interruptedAt: 4,
                          times: [0.700, 0.717, 0.733, 0.750, 0.767, 0.830, 0.850, 0.867, 0.883, 0.900, 0.917, 0.933]).keepsMoving("card")
        #expect(result.detections.first?.what.contains("jumped") == true, "\(result.text)")
    }

    /// Read off CI's iOS 26.5: a drawer on its way back, drawn for one frame exactly where it had turned.
    @Test func anOldFrameShownOnceMoreIsNotAJump() {
        let out = [174.07, 185.06, 193.11, 202.27, 212.03, 219.22, 219.22, 224.4, 239.93, 239.93, 239.93]
        let result = film(out + [233.96, 223.59, 239.93, 213.44, 199.39, 181.6, 166.72, 155.07, 141.06, 125.31, 113.17]).keepsMoving("card")
        #expect(result.passed, "\(result.text)")
        // Staying there, or carrying on from somewhere else, is a jump.
        #expect(!film(out + [233.96, 223.59, 239.93, 239.93, 213.44, 199.39, 181.6]).keepsMoving("card").detections.isEmpty)
        #expect(!film(out + [233.96, 223.59, 239.93, 140, 125, 113, 104]).keepsMoving("card").detections.isEmpty)
        // So is flickering back there all the way, or being held there.
        let flicker = [233.96, 223.59, 213.44, 199.39, 181.6, 166.72, 155.07].flatMap { [$0, 239.93] }
        #expect(!film(out + flicker + [141.06, 125.31]).keepsMoving("card").detections.isEmpty)
        let held = out + [233.96, 223.59, 239.93, 213.44, 199.39, 181.6]
        #expect(!film(held, times: held.indices.map { Double($0) / 60 + ($0 > 13 ? 0.2 : 0) }).keepsMoving("card").detections.isEmpty)
        // So is one frame back at the start, as Drift's trackpad did, on a machine quick enough to have just left it.
        #expect(!film([634.7, 607.8, 582.3, 558.0, 535.1, 634.7, 567.4, 551.3, 540.7, 532.9, 528.3, 527.3], interruptedAt: 4)
            .keepsMoving("card").detections.isEmpty)
    }

    /// Read off CI's iOS 26.5: a drawer all but shut, read for one frame at a place it had passed. The same run's screen
    /// recording shows it shutting without that frame.
    @Test func aPlaceItPassedReadOnceAsItSettlesIsNotAJump() {
        let out = [10, 10, 10, 10, 14.35, 24.19, 37.6, 53.12, 66.75, 75.8, 78.97, 79.46, 78.23, 74.92, 71.19, 67.85, 62.55, 58.07, 53.68,
                   50.29, 45.49, 41.79, 39.03, 35.84, 32.39, 29.81, 27.94, 25.81, 23.56, 21.92, 20.73, 18.01, 17.01, 16.29, 15.34, 14.65,
                   14.17, 13.63, 13.07, 12.67, 12.39, 12.07, 11.75, 11.52, 11.36, 11.14, 10.99, 10.86, 10.77, 10.65, 10.56, 10.48, 10.43,
                   10.36, 10.31, 10.28, 10.24]
        func judged(_ end: [Double]) -> FeelResult { film(out + end, interruptedAt: 6).keepsMoving("card") }
        for old in [19.16, 20.39] {
            let result = judged([old, 10.2, 10.18, 10, 10, 10])
            #expect(result.passed, "\(result.text)")
        }
        // Staying there, doing it twice, or going where it had never been is a jump.
        #expect(!judged([19.16, 19.16, 10.2, 10.18, 10, 10]).detections.isEmpty)
        #expect(!judged([19.16, 10.2, 19.16, 10.18, 10, 10]).detections.isEmpty)
        #expect(!judged([90, 10.2, 10.18, 10, 10, 10]).detections.isEmpty)
        #expect(!judged([0, 10.2, 10.18, 10, 10, 10]).detections.isEmpty)
        // So is one far enough back to see.
        #expect(!judged([60, 10.2, 10.18, 10, 10, 10]).detections.isEmpty)
        // So is one it makes on its way, before it is all but there.
        #expect(!film(Array(out.prefix(36)) + [30] + out[36...], interruptedAt: 6).keepsMoving("card").detections.isEmpty)
    }

    /// Read off CI's iOS 26.5: 21 pt back for one frame, all but shut. It is the place the drawer skipped on its way.
    @Test func aPlaceItSkippedReadLateIsNotAJump() {
        let out = [21.89, 34.71, 34.71, 66.36, 83.25, 103.3, 116.21, 116.21, 128.65, 128.65, 134.39, 131.83, 126.59, 119.86, 110.69, 104.28,
                   96.23, 88.34, 79.31, 73.64, 66.98, 59.68, 55.23, 50.12, 45.5, 40.57, 37.63, 34.3, 28.24, 26.41, 24.36, 22.55, 20.66, 19.56,
                   18.34, 17.06, 16.32, 15.5, 14.78, 14.04, 13.61, 13.14, 12.72, 12.3, 12.05, 11.78, 11.54, 11.3, 11.16, 11, 10.84, 10.73,
                   10.65, 10.56, 10.47, 10.42, 10.36, 10.31, 10.26, 10.24]
        let end = [10.2, 10.18, 10, 10, 10]
        func judged(_ old: [Double], times: [Double]? = nil) -> FeelResult { film(out + old + end, interruptedAt: 5, times: times).keepsMoving("card") }
        #expect(judged([31.35]).passed, "\(judged([31.35]).text)")
        // A place it was drawn at on its way is a jump, on either side of the skipped one or held for a frame. So is one between
        // two it drew at its usual pace, and the skipped one if it stays there.
        for old in [28.24, 34.3, 37.63, 42, 116.21, 120] { #expect(!judged([old]).detections.isEmpty, "\(old)") }
        #expect(!judged([31.35, 31.35]).detections.isEmpty)
        // So is one it missed only because the machine was slow.
        let count = out.count + 1 + end.count
        let slow = (0..<count).map { (frame: Int) -> Double in Double(frame > 27 ? frame + 1 : frame) / 60 }
        #expect(!judged([31.35], times: slow).detections.isEmpty)
    }

    /// Read off CI's iOS 26.5: the place it skipped, where the next was drawn for two frames; and the same with the one before
    /// it drawn for two.
    @Test(arguments: [[21.11, 17.25, 17.25], [21.11, 21.11, 17.25]]) func aPlaceItSkippedBesideOneItHeldIsNotAJump(_ held: [Double]) {
        let before = [15.95, 26.64, 40.57, 56.39, 70.13, 78.11, 81.86, 82.58, 81.16, 78.29, 73.65, 70.14, 65.52, 60.83, 55.32, 51.8,
                      47.61, 43.7, 40.08, 36.77, 33.76, 31.03, 28.58, 26.38, 24.41, 22.34]
        let after = [16.5, 15.68, 14.95, 14.31, 13.76, 13.27, 12.84, 12.47, 12.15, 11.86, 11.57, 11.4, 11.22, 11.06, 10.89, 10.79,
                     10.69, 10.6, 10.5, 10.45, 10.39, 10.33, 10.29, 10.25, 10.22, 19.73, 10.18, 10, 10, 10]
        let result = film(before + held + after, interruptedAt: 2).keepsMoving("card")
        #expect(result.passed, "\(result.text)")
    }

    /// Read off CI's iOS 26.5: the place it skipped after one it held, where the step before had skipped a place as well.
    @Test func aPlaceItSkippedAfterOneItHeldIsNotAJump() {
        let before = [21.89, 37.6, 49.9, 66.36, 66.36, 82.27, 82.27, 91.77, 91.72, 89.1, 85.36, 80.77, 76.74, 70.43, 65.17, 60.04,
                      56.11, 50.55, 46.28, 43.1, 38.75, 35.48, 32.54, 30.4, 27.52, 25.41]
        let after = [19.09, 17.94, 17.13, 16.05, 15.27, 14.72, 14, 13.48, 13.02, 12.7, 12.28, 11.98, 11.72, 11.54, 11.29, 11.12,
                     10.97, 10.87, 10.73, 10.63, 10.55, 10.47, 10.41, 10.36, 10.32, 10.27, 10.23]
        func judged(_ held: [Double], _ old: Double) -> FeelResult {
            film(before + held + after + [old, 10.2, 10.18, 10, 10, 10], interruptedAt: 2).keepsMoving("card")
        }
        let result = judged([22.18, 22.18], 20.39)
        #expect(result.passed, "\(result.text)")
        // Had it drawn that place for one frame, or for three, it skipped nothing there.
        #expect(!judged([22.18], 20.39).detections.isEmpty)
        #expect(!judged([22.18, 22.18, 22.18], 20.39).detections.isEmpty)
        // The place it held is a jump, and so is one it passed at its usual pace.
        #expect(!judged([22.18, 22.18], 22.18).detections.isEmpty)
        #expect(!judged([22.18, 22.18], 26).detections.isEmpty)
        // The step before skipped a place too, whether or not it had held the one it left.
        #expect(judged([22.18, 22.18], 23.8).passed)
        #expect(judged([25.41, 22.18, 22.18], 23.8).passed)
        // Where it turned it is held as well, and the step away is short beside the next: it skipped nothing.
        let turning = [10, 14, 18, 22, 25.5, 28, 29.5, 30, 30, 28, 25, 22, 19.5, 17.5, 16, 14.8, 13.8, 13, 12.4, 11.9, 11.5, 11.2, 10.9,
                       10.7, 10.5, 10.4, 10.3, 29, 10.2, 10.1, 10, 10, 10]
        #expect(!film(turning, interruptedAt: 3).keepsMoving("card").detections.isEmpty)
    }

    /// Read off CI's iOS 26.5, whose screen recording shows the drawer shutting without the odd frame: 17 pt back, to a place it
    /// skipped.
    @Test func aPlaceItSkippedFurtherBackIsNotAJump() {
        let out = [21.89, 21.89, 49.9, 66.36, 83.25, 103.3, 103.3, 116.39, 116.39, 123.95, 122.09, 117.71, 111.82, 103.59, 97.78,
                   90.41, 83.16, 74.82, 69.56, 63.38, 57.67, 52.43, 47.66, 43.34, 38.73, 35.97, 32.86, 30.08, 25.44, 23.52, 21.82,
                   20.05, 19.01, 17.86, 16.84, 15.96, 15.19, 14.51, 13.81, 13.41, 12.96, 12.57, 12.17, 11.93, 11.68, 11.45, 11.22,
                   11.09, 10.94, 10.82, 10.69, 10.61, 10.53, 10.45, 10.4, 10.34, 10.3, 10.25, 10.22]
        func judged(_ old: Double) -> FeelResult { film(out + [old, 10.19, 10, 10, 10], interruptedAt: 4).keepsMoving("card") }
        #expect(judged(27.16).passed, "\(judged(27.16).text)")
        // The place it left, and one it passed at its usual pace, are jumps.
        for old in [30.08, 31] { #expect(!judged(old).detections.isEmpty, "\(old)") }
    }

    /// It skipped these on its way out, and drew or passed them at its usual pace on its way back.
    @Test(arguments: [32.5, 30, 27.5, 31]) func aPlaceItSkippedOnlyOnItsWayOutIsAJump(_ old: Double) {
        let xs = [4, 8, 13, 18, 26, 26, 36, 38, 37, 35, 32.5, 30, 27.5, 25.2, 23, 21, 19.3, 17.8, 16.5, 15.4, 14.4, 13.6, 12.9, 12.3,
                  11.8, 11.4, 11.1, 10.8, 10.6, 10.4, 10.3, 10.2, old, 10.2, 10.18, 10, 10, 10]
        #expect(!film(xs, interruptedAt: 3).keepsMoving("card").detections.isEmpty)
    }

    /// Near where it was interrupted, but not where it turned: well on its way back, still on its way out, or long after.
    @Test(arguments: [
        [104, 102, 93, 76, 93, 60, 45, 31, 18, 6], [104, 102, 93, 55, 93, 20, -15, -50, -80],
        [104, 107, 90, 104, 75, 60, 45, 31, 18, 6], [104, 107, 92, 72, 104, 52, 32, 12, -8], [106, 111, 95, 106, 79, 63, 47, 31, 15],
        [93, 80, 62, 42, 93, 22, 2, -18],
    ])
    func aJumpBackThatIsNotToWhereItTurnedIsCaught(_ after: [Double]) {
        #expect(!film([40, 55, 70, 85, 100] + after, interruptedAt: 4).keepsMoving("card").detections.isEmpty)
    }

    /// Where it turned, a point on from where it was interrupted, shown once more two frames later.
    @Test func whereItDriftedToShownTwoFramesLaterIsNotAJump() {
        let xs = [210.49, 219.22, 219.22, 224.4, 239.93, 239.93, 239.93, 240.98, 233.96, 223.59, 240.98, 213.44, 199.39, 184.59, 166.72, 155.07]
        let result = film(xs, interruptedAt: 5).keepsMoving("card")
        #expect(result.passed, "\(result.text)")
    }

    /// Something that goes on the same way never turned, so a frame back where it was is a jump.
    @Test func goingBackAFrameWithoutTurningIsAJump() {
        for old in [76.0, 90] {
            #expect(!film(going + [90, 97, 104, old, 111, 118, 125, 132]).keepsMoving("card").detections.isEmpty, "\(old)")
        }
    }

    /// Read off three runs of CI's iOS 26.5: a drawer that had drifted on after it was interrupted, drawn once more where it
    /// turned. The first and last runs' screen recordings show it shutting without that frame.
    @Test(arguments: [
        [217.85, 217.85, 224.4, 235.37, 243.96, 243.96, 243.96, 243.8, 226.26, 243.8, 213.06, 198.51, 183.39, 168.28, 153.57, 139.54],
        [210.49, 219.22, 219.22, 224.4, 239.93, 239.93, 239.93, 240.98, 223.59, 240.98, 213.44, 199.39, 184.59, 166.72, 155.07, 141.06],
        [262.68, 262.68, 263.9, 265.9, 267.4, 267.4, 267.4, 265.04, 241.49, 265.04, 229.5, 213.4, 196.8, 177.07, 164.33, 149.12],
    ])
    func whereItTurnedShownOnceMoreIsNotAJump(_ xs: [Double]) {
        let result = film(xs, interruptedAt: 5).keepsMoving("card")
        #expect(result.passed, "\(result.text)")
        // Going back there a second time is a jump.
        #expect(!film(Array(xs[...10]) + [xs[9]] + xs[11...], interruptedAt: 5).keepsMoving("card").detections.isEmpty)
    }

    /// The first movement's completion puts it in place once the second has arrived.
    @Test func aLateJumpIsCaught() {
        let back = ease(from: 83, to: 40, frames: 20)
        #expect(!film(going + back + [200, 200, 200]).keepsMoving("card").detections.isEmpty)
    }

    /// Its speed one way explains nothing about a jump the other way, however short.
    @Test func aJumpBackIsNotExcusedByTheSpeedOnTheWayOut() {
        let out = [0] + ease(from: 0, to: 80, frames: 24).prefix(8)
        #expect(!film(out + [0, 0, 0], interruptedAt: 8).keepsMoving("card").detections.isEmpty)
        // The end it was going to, shown for one frame, then the way back.
        let back = ease(from: 83, to: 20, frames: 20)
        #expect(!film(going + [383] + back).keepsMoving("card").detections.isEmpty)
    }

    /// A lively spring sent a little further is still settling, back and forth, long after it got there.
    @Test func settlingAfterItArrivesIsNotLosingItsSpeed() {
        let setOff = (0..<10).map { 20 + Double($0) * 0.25 }
        let settling = (1...40).map { (i: Int) -> Double in
            let t = Double(i)
            let swing: Double = exp(t * -0.25) * cos(t * 0.35)
            return 100 - 77.75 * swing
        }
        let result = film(setOff + settling).keepsMoving("card")
        #expect(result.passed, "\(result.text)")
    }

    /// The app draws nothing for a while after the press, then goes on from where it was.
    @Test func aFreezeIsNotLosingItsSpeed() {
        let places: [Double] = going + (1...30).map { (i: Int) -> Double in 83 + Double(i) * 7 }
        for frozen in [0.08, 0.12, 0.2, 0.4] {
            let times = places.indices.map { (i: Int) -> Double in
                if i < 10 { return Double(i) / 60 }
                return Double(i - 1) / 60 + frozen
            }
            let result = film(places, times: times).keepsMoving("card")
            #expect(result.detections.isEmpty, "\(result.text)")
        }
    }

    /// Read off CI's iPhone SE: the app drew nothing for 62 ms after the press, then hardly further on, and a frame later it was
    /// well on its way.
    @Test func aShortWaitTheNextFrameMakesUpForIsNotLosingItsSpeed() {
        let before = [0.3667, 0.4000, 0.4167, 0.4333]
        let places = [151.07, 139.46, 119.64, 110.66, 104.23, 84.18, 80.82, 79.45, 78.75, 78.58, 78.74, 79.20]
        let times = before + [0.4957, 0.5167, 0.5333, 0.5500, 0.5667, 0.5833, 0.6000, 0.6167]
        func judged(_ places: [Double], _ times: [Double]) -> FeelResult { film(places, interruptedAt: 3, times: times).keepsMoving("card") }
        let result = judged(places, times)
        #expect(result.passed, "\(result.text)")
        // Standing still for as long with every frame drawn is losing its speed.
        let stood = judged(Array(places[..<4]) + [110.66, 110.66] + places[4...], before + [0.4500, 0.4667] + times[4...])
        #expect(stood.detections.first?.what.contains("lost its speed") == true, "\(stood.text)")

        /// Going 420 pt/s when it is interrupted, then `first` pt after `wait` s, `second` pt a frame later, and on at 420 pt/s.
        func after(_ wait: Double, _ first: Double, _ second: Double, every frame: Double = 0.02) -> FeelResult {
            let on = (0..<8).map(Double.init)
            let places = [20, 28.4, 36.8, 45.2, 45.2 + first] + on.map { 45.2 + first + second + $0 * 420 * frame }
            return judged(places, [0.0, 0.02, 0.04, 0.06, 0.06 + wait] + on.map { 0.06 + wait + frame * ($0 + 1) })
        }
        // A slower machine that makes it up as well.
        #expect(after(0.0624, 6.4, 33.92, every: 0.0336).passed)
        // Not a pass, and not a fault either: going on from where it was, only getting its speed back, making up too little, and a wait too long to tell.
        for unclear in [after(0.0624, 1, 8.4), after(0.0624, 6.4, 14.112, every: 0.0336), after(0.0624, 1, 13), after(0.09, 1, 24), after(0.2, 1, 35), after(0.12, 1, 38)] {
            #expect(!unclear.passed && unclear.detections.isEmpty, "\(unclear.text)")
        }
        // It was already slow before the wait.
        let slow = judged([20, 28.4, 36.8, 45.2, 45.5, 45.8, 46.2, 47.2] + (0..<8).map { 72.2 + Double($0) * 8.4 },
                          [0, 0.02, 0.04, 0.06, 0.075, 0.09, 0.1, 0.16] + (0..<8).map { 0.18 + Double($0) * 0.02 })
        #expect(!slow.passed, "\(slow.text)")
    }

    @Test func aFilmThatStoppedIsNotAPass() {
        var stopped = film(going + ease(from: 83, to: 40, frames: 20))
        stopped.stalledAt = 20
        let result = stopped.keepsMoving("card")
        #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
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
        let places: [Double] = going + (1...30).map { (i: Int) -> Double in 83 + Double(i) * 7 }
        let kept = places.indices.filter { $0 < 11 || $0 % 5 == 0 }
        let sparse = film(kept.map { places[$0] }, times: kept.map { Double($0) / 60 }).keepsMoving("card")
        #expect(sparse.passed, "\(sparse.text)")
        // Nothing drawn for longer than a movement can be judged across: not a pass, and not a jump either.
        let late = places.indices.filter { $0 < 10 || $0 > 23 }
        let frozen = film(late.map { places[$0] }, times: late.map { Double($0) / 60 }).keepsMoving("card")
        #expect(!frozen.passed && frozen.detections.isEmpty, "\(frozen.text)")
    }

    /// Going 7 pt a frame, interrupted after four steps, then these: how long each took, and how far it went.
    private func after(_ steps: [(took: Double, by: Double)]) -> FeelResult {
        var places = [0.0], times = [0.0]
        for step in Array(repeating: (took: 1.0 / 60, by: 7.0), count: 4) + steps {
            places.append(places[places.count - 1] + step.by)
            times.append(times[times.count - 1] + step.took)
        }
        return film(places, interruptedAt: 4, times: times).keepsMoving("card")
    }

    /// It stands still for 0.15 s with every frame drawn. A late frame before or after it doesn't hide that (#892).
    @Test func aStopWithItsFramesDrawnIsCaughtWhereverAFrameIsLate() {
        let frame = 1.0 / 60
        let stop = Array(repeating: (took: frame, by: 0.0), count: 9), on = Array(repeating: (took: frame, by: 7.0), count: 10)
        let late = [(took: 0.06, by: 25.0)], frozen = [(took: 0.2, by: 84.0)]
        for steps in [stop + on, stop + on[..<4] + late + on, late + stop + on, stop + on[..<4] + frozen + on] {
            let result = after(steps)
            #expect(result.detections.contains { $0.what.contains("lost its speed") }, "\(result.text)")
        }
    }

    /// It stands still with every frame drawn, then is somewhere else a frame later (#892).
    @Test(arguments: [5, 6, 9, 13]) func aStopWithItsFramesDrawnDoesNotExcuseAJump(frames: Int) {
        let frame = 1.0 / 60, on = Array(repeating: (took: frame, by: 7.0), count: 10)
        let jumped = after(Array(repeating: (took: frame, by: 0.0), count: frames) + [(took: frame, by: 60)] + on)
        #expect(jumped.detections.first?.what.contains("jumped 60") == true, "\(jumped.text)")
        // As far as it would have gone meanwhile, it still stopped.
        let caughtUp = after(Array(repeating: (took: frame, by: 0.0), count: frames) + [(took: frame, by: 28)] + on)
        #expect(!caughtUp.detections.isEmpty, "\(caughtUp.text)")
        // The same place and the same time with nothing drawn is no fault.
        let frozen = after([(took: Double(frames + 1) * frame, by: 60)] + on)
        #expect(frozen.detections.isEmpty, "\(frozen.text)")
        // Nor is turning back while a late frame after the stop drew nothing, but it can't pass either.
        let turned = after(Array(repeating: (took: frame, by: 0.0), count: frames) + [(took: 0.06, by: -20)])
        #expect(!turned.passed && turned.detections.isEmpty, "\(turned.text)")
    }

    /// Read off Drift with the Mac at a load of 780: the app draws nothing for a while, once more where it was, then where
    /// the movement has got to by then.
    @Test func catchingUpAfterAFreezeIsNotAJump() {
        let short = film([519.4, 511.6, 502.0, 475.3, 430.4, 445.0, 450.7, 459.4, 470.0, 481.4, 492.8, 503.5, 512.9, 520.4, 525.5, 527.3], interruptedAt: 2,
                         times: [0.567, 0.583, 0.600, 0.650, 0.667, 0.683, 0.700, 0.717, 0.733, 0.750, 0.767, 0.783, 0.800, 0.817, 0.833, 0.850])
            .keepsMoving("card")
        #expect(short.passed, "\(short.text)")
        let long = film([526.0, 444.0, 427.8, 418.2, 411.7, 527.3], interruptedAt: 3, times: [1.476, 1.500, 1.517, 1.533, 1.932, 1.950]).keepsMoving("card")
        #expect(!long.passed && long.detections.isEmpty, "\(long.text)")
    }

    /// Read off Poopalz on CI: a loo going up on one spring, on a machine that drew late, then on time, in turn. What a late
    /// frame drew was some time old, so the movement seemed to slow down, and the next frame seemed too far.
    @Test func catchingUpAfterALateFrameIsNotAJump() {
        let places = [1694, 1662.9, 1482.2, 1196.3, 891.2, 861.8, 796.6, 782.8, 754.1, 742.5, 735.8, 727.8, 724.6, 723.3, 720.5, 719.8, 719]
        let times = [1.867, 1.915, 1.982, 2.100, 2.117, 2.183, 2.200, 2.260, 2.300, 2.336, 2.400, 2.442, 2.467, 2.572, 2.633, 2.650, 2.833]
        let late = film(places, interruptedAt: 2, times: times).keepsMoving("card")
        #expect(!late.passed && late.detections.isEmpty, "\(late.text)")
        // Further than even its speed before the late frame explains is a jump.
        let jumped = places.enumerated().map { $0.offset < 6 ? $0.element : $0.element - 596.6 }
        #expect(film(jumped, interruptedAt: 2, times: times).keepsMoving("card").detections.count == 1)
    }

    @Test func whatWasNotSeenNeverPasses() {
        let rested = going + Array(repeating: 83, count: 20)
        for unseen in [film(rested + ease(from: 83, to: 20, frames: 20), interruptedAt: rested.count - 1), film(going, interruptedAt: nil), film([], interruptedAt: nil), film(Array(repeating: 20, count: 20)), film(going)] {
            let result = unseen.keepsMoving("card")
            #expect(!result.passed && result.detections.isEmpty, "\(result.text)")
        }
    }

    /// When the recorder presses, at 60 frames a second and at a busy simulator's 25 and 8: movements half a second long.
    @Test(arguments: [60.0, 25, 8], [30.0, 60, 850]) func aMovementIsInterruptedOnItsWay(rate: Double, points: Double) throws {
        let places = (0...Int(rate)).map { i in
            let t = Double(i) / rate, p = min(1, max(0, (t - 0.2) / 0.5))
            return (t: t, frame: CGRect(x: 0, y: points * p * (2 - p), width: 100, height: 60))
        }
        let pressed = try #require(places.indices.first { FeelFilm.isUnderWay(Array(places[...$0])) }.map { places[$0] })
        #expect(pressed.t < 0.6 && pressed.frame.minY < points, "pressed at \(pressed)")
    }

    /// A panel that opens about its middle: taller, wider, or both.
    @Test(arguments: [60.0, 8], [(0.0, 200.0), (200, 0), (200, 200)]) func openingAboutItsMiddleIsAMovement(rate: Double, by: (Double, Double)) {
        let places = (0...Int(rate / 2)).map { i in
            let t = Double(i) / rate
            return (t: t, frame: CGRect(x: 200, y: 200, width: 100, height: 40).insetBy(dx: -by.0 * t, dy: -by.1 * t))
        }
        #expect(places.indices.contains { FeelFilm.isUnderWay(Array(places[...$0])) })
    }

    /// A button that gives under a finger, one that shrinks, a layer put somewhere else at once, and one only just setting off.
    @Test(arguments: [60.0, 8]) func whatIsNotOnItsWayIsNotInterrupted(rate: Double) {
        func at(_ y: Double, width: Double = 350) -> CGRect { CGRect(x: (350 - width) / 2, y: y, width: width, height: 60) }
        let give = (0...30).map { at(min(7, Double($0) * 0.9)) }
        let shrink = (0...30).map { at(0, width: 350 * (1 - min(0.03, Double($0) * 0.01))) }
        let put = (0...30).map { at($0 < 20 ? 0 : 60) }
        for places in [give, shrink, put] {
            let film = places.enumerated().map { (t: Double($0.offset) / rate, frame: $0.element) }
            #expect(!film.indices.contains { FeelFilm.isUnderWay(Array(film[...$0])) })
        }
        #expect(!FeelFilm.isUnderWay([0, 10, 20].enumerated().map { (t: Double($0.offset) / 60, frame: at($0.element)) }))
    }

    /// Two drawer films read off CI's simulators as they settle, up to the frame that read a place the movement had skipped.
    private static let settling: [(way: [Double], late: Double)] = [
        ([32.86, 30.08, 25.44, 23.52, 21.82, 20.05, 19.01, 17.86, 16.84, 15.96, 15.19, 14.51, 13.81, 13.41, 12.96, 12.57, 12.17, 11.93, 11.68,
          11.45, 11.22, 11.09, 10.94, 10.82, 10.69, 10.61, 10.53, 10.45, 10.4, 10.34, 10.3, 10.25, 10.22], 27.16),
        ([22.24, 20.36, 19.0, 18.04, 15.9, 15.26, 14.57, 13.96, 13.34, 12.98, 12.58, 12.17, 11.88, 11.67, 11.45, 11.22, 11.09, 10.94,
          10.81, 10.68, 10.61, 10.53, 10.45, 10.38, 10.34, 10.29, 10.25, 10.22], 16.99),
    ]
    private static let atRest = [10.19] + Array(repeating: 10.0, count: 20)

    @Test(arguments: 0..<2) func aPlaceReadLateAtRestIsNoJumpFlickerOrMotion(_ n: Int) {
        let (way, late) = Self.settling[n]
        let read = film(way + [late] + Self.atRest, interruptedAt: nil)
        #expect(read.jumps(of: "card").passed, "\(read.jumps(of: "card").text)")
        #expect(read.flickers(of: ["card"]).passed, "\(read.flickers(of: ["card"]).text)")
        #expect(read.settleTime(of: "card") == film(way + [way.last!] + Self.atRest, interruptedAt: nil).settleTime(of: "card"))
    }

    /// In order: a place it drew, one it passed at its usual pace, one it skipped but stayed at, one it skipped but went to twice,
    /// one it skipped more than a second ago.
    @Test(arguments: [[15.9], [14.2], [16.99, 16.99], [16.99, 10.2, 16.99], Array(repeating: 10.19, count: 70) + [16.99]] as [[Double]])
    func aRealMoveAtRestIsAJumpAndAFlicker(_ moved: [Double]) {
        let real = film(Self.settling[1].way + moved + Self.atRest, interruptedAt: nil)
        #expect(!real.jumps(of: "card").detections.isEmpty, "\(real.jumps(of: "card").text)")
        #expect(!real.flickers(of: ["card"]).detections.isEmpty, "\(real.flickers(of: ["card"]).text)")
    }

    @Test(arguments: [([50, 48, 46, 44], 20), ([20, 19, 18, 17, 16.5], 14)] as [([Double], Double)])
    func aPlaceAHardCutWentPastIsStillAJump(_ way: [Double], _ back: Double) {
        let settled = (0..<20).map { 10.6 - 0.02 * Double($0) }
        let real = film(way + settled + [back] + Self.atRest, interruptedAt: nil)
        #expect(!real.jumps(of: "card").detections.isEmpty, "\(real.jumps(of: "card").text)")
        #expect(!real.flickers(of: ["card"]).detections.isEmpty, "\(real.flickers(of: ["card"]).text)")
    }

    @Test func aFilmThatEndsJustAfterALateFrameCouldNotBeChecked() {
        let short = film(Self.settling[1].way + [16.99, 10.2], interruptedAt: nil)
        #expect(!short.flickers(of: ["card"]).passed && short.flickers(of: ["card"]).detections.isEmpty, "\(short.flickers(of: ["card"]).text)")
        #expect(!short.settles("card", within: 2).passed && short.settles("card", within: 2).detections.isEmpty, "\(short.settles("card", within: 2).text)")
    }
}
