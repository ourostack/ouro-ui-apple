import CoreGraphics
import Foundation
@testable import OuroA2UI
@testable import OuroHX
@testable import OuroHXTesting
import SwiftUI
import Testing

@Suite(.serialized) @MainActor struct ZProbeTemp {
    @Test func pixels() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let out = env["PROBE_OUT"], let seconds = Int(env["PROBE_SECONDS"] ?? "") else { return }
        let end = ContinuousClock.now + .seconds(seconds)
        let node = PublicComponentTests.node("TextField", ["label": .string("Servings"), "value": .string("/servings"), "hint": .string("How many people you're cooking for."), "type": .string("number"), "multiline": .bool(false)])
        func tree() throws -> DrawnPicture { try DrawnPicture(inWindow: ComposedSurface(node, data: PublicComponentTests.answers, onPress: { _ in }, onHandoff: { _, _ in })) }
        func direct() throws -> DrawnPicture { try DrawnPicture(inWindow: OuroTextField("Servings", text: .constant("4"), description: "How many people you're cooking for.")) }
        var kinds: [(picture: DrawnPicture, bytes: [UInt8], tree: Int, direct: Int)] = []
        var k = 0, lines: [String] = []
        while ContinuousClock.now < end {
            for isTree in [true, false] {
                let p = try isTree ? tree() : direct()
                let bytes = OuroSnapshot.rgba(p.image)!
                let at = kinds.firstIndex { $0.bytes == bytes } ?? kinds.firstIndex { OuroSnapshot.difference($0.picture.image, p.image) == 0 }
                if let at {
                    if isTree { kinds[at].tree += 1 } else { kinds[at].direct += 1 }
                } else {
                    kinds.append((p, bytes, isTree ? 1 : 0, isTree ? 0 : 1))
                    if kinds.count < 15 { DrawnPicture.save(kinds[0].picture, p, "\(out)/kind\(kinds.count - 1)") }
                    let again = try (0..<4).map { _ in let q = try isTree ? tree() : direct(); return OuroSnapshot.difference(q.image, p.image) }
                    lines.append("PROBE new kind \(kinds.count - 1) at draw \(k) \(Date()) \(isTree ? "tree" : "direct") \(DrawnPicture.where_(kinds[0].picture.image, p.image)); again at once, from it: \(again)")
                }
                k += 1
            }
            try await Task.sleep(for: .milliseconds(k % 20 == 0 ? 50 : 2))
        }
        for (i, kind) in kinds.enumerated() { lines.append("PROBE kind \(i): tree \(kind.tree) direct \(kind.direct)") }
        print(lines.joined(separator: "\n"))
    }
}
