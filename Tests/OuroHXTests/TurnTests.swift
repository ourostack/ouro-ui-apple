@testable import OuroHX
import Foundation
import Testing

@Suite struct TurnTests {
    struct Vectors: Decodable {
        let tolerance: Double
        let cases: [Vector]
    }

    struct Vector: Decodable, CustomTestStringConvertible {
        struct Input: Decodable {
            var index: Int?
            var count: Int?
            var angle: Double?
            var rotation: Double?
            var x: Double?
            var y: Double?
            var finger: [[Double]]?
            var lifts: Double?
            var reduced: Bool?
        }

        let why: String
        let `do`: String
        let with: Input
        let expect: [String: Double]
        var testDescription: String { why }
    }

    static let vectors: Vectors = {
        let url = Bundle.module.url(forResource: "Specs", withExtension: nil)!.appending(path: "turn.cases.json")
        return try! JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }()

    @Test(arguments: vectors.cases)
    func matchesCore(_ vector: Vector) throws {
        let input = vector.with
        let got: [String: Double]
        switch vector.do {
        case "place":
            let p = OuroTurn.place(index: try #require(input.index), count: try #require(input.count))
            got = ["angle": p.angle, "x": p.x, "y": p.y]
        case "angleOf":
            got = ["angle": OuroTurn.angleOf(x: try #require(input.x), y: try #require(input.y))]
        case "onTop":
            got = ["index": Double(OuroTurn.onTop(rotation: try #require(input.rotation), count: try #require(input.count)))]
        case "under":
            got = ["index": Double(OuroTurn.under(angle: try #require(input.angle), rotation: try #require(input.rotation), count: try #require(input.count)))]
        case "stopFor":
            got = ["rotation": OuroTurn.stopFor(index: try #require(input.index), rotation: try #require(input.rotation), count: try #require(input.count))]
        case "drag":
            let finger = try #require(input.finger)
            let first = try #require(finger.first)
            #expect(first.count == 2)
            guard first.count == 2 else { return }
            var turning = OuroTurn.grab(rotation: try #require(input.rotation), angle: first[1], at: first[0])
            for point in finger.dropFirst() {
                #expect(point.count == 2)
                guard point.count == 2 else { return }
                turning = OuroTurn.follow(turning, angle: point[1], at: point[0])
            }
            let count = try #require(input.count)
            let released = OuroTurn.release(turning, at: try #require(input.lifts), count: count, reduced: input.reduced ?? false)
            got = ["rotation": turning.rotation, "speed": turning.speed, "coastFor": released.coastFor,
                   "stopsAt": released.stopsAt, "rest": released.rest,
                   "index": Double(OuroTurn.onTop(rotation: released.rest, count: count))]
        default:
            Issue.record("Unknown Turn operation: \(vector.do)")
            return
        }
        #expect(Set(got.keys) == Set(vector.expect.keys))
        for (key, expected) in vector.expect {
            let actual = try #require(got[key])
            #expect(abs(actual - expected) <= Self.vectors.tolerance, "\(key): \(actual), expected \(expected)")
        }
    }

    @Test func speedIsIndependentOfReportFrequency() {
        var speeds: [Double] = []
        for frequency in [60, 120, 240] {
            var turning = OuroTurn.grab(rotation: 0, angle: 0, at: 0)
            for step in 1...frequency {
                let time = Double(step) / Double(frequency)
                turning = OuroTurn.follow(turning, angle: 90 * time, at: time)
            }
            speeds.append(turning.speed)
            #expect(abs(turning.rotation - 90) < 0.000_001)
        }
        #expect((speeds.max()! - speeds.min()!) < 0.000_001)
    }

    @Test func coastClampsSpeed() {
        let fast = OuroTurn.Turning(rotation: 10, speed: 10_000, angle: 0, at: 0)
        let clamped = OuroTurn.Turning(rotation: 10, speed: OuroTurn.fastest, angle: 0, at: 0)
        #expect(OuroTurn.coast(fast, time: 1) == OuroTurn.coast(clamped, time: 1))
    }
}
