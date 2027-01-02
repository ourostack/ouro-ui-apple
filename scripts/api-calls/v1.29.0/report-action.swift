// Calls written for v1.29.0, which scripts/api-break.sh compiles against this checkout. #1057 took `worked`'s default away and added
// both functions without it, so these breaks Swift's tool reports are none for a caller:
// Still works in OuroHX: func OuroReports.reportAction(_:saw:worked:_:) has removed default argument from parameter 2
// Still works in OuroHX: func OuroReports.reportAction(_:saw:worked:isolation:_:) has removed default argument from parameter 2
import Foundation
import OuroHX

struct Saved: Sendable { var saved: Bool }
struct Oops: Error {}
func save(_ s: Bool) async throws -> Saved { await Task.yield(); return Saved(saved: s) }
func said(_ s: Saved) -> Bool { s.saved }
func plainRun() throws -> Bool { false }
func waits() async throws -> Bool { false }

actor Shelf {
    var n = 0
    func put() async throws -> Int { try await OuroReports.reportAction("actor-put") { try await Task.sleep(for: .zero); n += 1; return n } }
    func putPlain() -> Int { OuroReports.reportAction("actor-plain") { n += 1; return n } }
    func putWorked() async throws -> Int { try await OuroReports.reportAction("actor-worked", worked: { $0 > 99 }) { try await Task.sleep(for: .zero); n += 1; return n } }
}
@MainActor final class Model {
    var n = 0
    func put() async throws { try await OuroReports.reportAction("main-put") { let s = try await save(true); n += s.saved ? 1 : 0 } }
    func inherit() async throws { try await OuroReports.reportAction("main-isolation", isolation: MainActor.shared) { _ = try await save(true) } }
}
@MainActor func generic<T: Sendable>(_ make: () async throws -> T) async rethrows -> T { try await OuroReports.reportAction("generic") { try await make() } }

@MainActor func calls() async throws {
    let tried = OuroActionTry(experiment: "e", version: "v")
    // without worked
    _ = OuroReports.reportAction("plain") { 1 }
    OuroReports.reportAction("plain-void") { }
    _ = OuroReports.reportAction("plain-saw", saw: tried) { false }
    _ = OuroReports.reportAction("plain-saw-nil", saw: nil) { true }
    _ = try OuroReports.reportAction("plain-ref", plainRun)
    _ = try? OuroReports.reportAction("plain-throws") { throw Oops() }
    let _: Result<Int, Oops> = OuroReports.reportAction("plain-result") { .failure(Oops()) }
    _ = try await OuroReports.reportAction("wait") { try await save(false) }
    _ = try await OuroReports.reportAction("wait-saw", saw: tried) { try await waits() }
    _ = try await OuroReports.reportAction("wait-ref", waits)
    _ = try await OuroReports.reportAction("wait-isolation", isolation: MainActor.shared) { try await waits() }
    _ = try await OuroReports.reportAction("wait-saw-isolation", saw: tried, isolation: MainActor.shared) { try await waits() }
    _ = try await generic { try await save(true) }
    // with worked
    _ = OuroReports.reportAction("plain-worked", worked: { $0 == 1 }) { 2 }
    _ = OuroReports.reportAction("plain-saw-worked", saw: tried, worked: { $0 }) { true }
    _ = OuroReports.reportAction("plain-worked-ref", worked: said) { Saved(saved: false) }
    _ = OuroReports.reportAction("plain-worked-keypath", worked: \.saved) { Saved(saved: false) }
    _ = try await OuroReports.reportAction("wait-worked", worked: { $0.saved }) { try await save(false) }
    _ = try await OuroReports.reportAction("wait-worked-isolation", saw: tried, worked: said, isolation: MainActor.shared) { try await save(true) }
    _ = OuroReports.reportAction("plain-worked-trailing") { (s: Saved) in s.saved } _: { Saved(saved: false) }
    // the function itself, by its full name
    let named: (StaticString, OuroActionTry?, (Bool) -> Bool, () throws -> Bool) throws -> Bool = OuroReports.reportAction(_:saw:worked:_:)
    _ = try named("by-name", nil, { $0 }, plainRun)
    let bare: (StaticString, OuroActionTry?, (Bool) -> Bool, () throws -> Bool) throws -> Bool = OuroReports.reportAction
    _ = try bare("by-bare-name", nil, { $0 }, plainRun)
    let m = Model(); try await m.put(); try await m.inherit()
    let s = Shelf(); _ = try await s.put(); _ = await s.putPlain(); _ = try await s.putWorked()
}
