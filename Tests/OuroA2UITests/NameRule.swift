import Foundation
import Testing

/// The cases whose expected problems come from core's accessible-name rule, which hand-written Swift follows. While the rule's own
/// cases are at another core release than these, they wait: which names count may differ between the two.
enum NameRule {
    static let rule = "Tests/OuroHXTests/Specs/accessible-names.cases.json"
    static let cases = ["confirm-names.json", "invalid-bound-names.json", "invalid-names.json"]
    static let updates = ["invalid-update-unnamed-field.json"]
    static let files = cases.map { "Tests/OuroA2UITests/Conformance/cases/\($0)" } + updates.map { "Tests/OuroA2UITests/Conformance/updates/\($0)" }
    static let waits: Comment = "the accessible-name cases wait at another core release than the cases about names"

    /// Each file's release (core-provenance.json); one the record doesn't name has none.
    static func releases(_ paths: [String]) -> [String] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let record = (try? Data(contentsOf: root.appending(path: "core-provenance.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let tree = record?["tree"] as? [String: Any], files = tree?["files"] as? [String: [String: Any]] ?? [:]
        return paths.compactMap { path in files[path].flatMap { $0["coreTag"] as? String ?? tree?["coreTag"] as? String } }
    }

    static var isHere: Bool { Set(releases([rule] + files)).count < 2 }
}

@Suite struct NameRuleTests {
    /// A renamed or dropped case can't stop waiting unseen.
    @Test func everyCaseAboutNamesIsRecordedAndHere() {
        #expect(NameRule.releases([NameRule.rule] + NameRule.files).count == 5)
        #expect(NameRule.cases.allSatisfy { ConformanceTests.cases.contains($0) })
        #expect(NameRule.updates.allSatisfy { ComposedUpdateTests.updates.contains($0) })
    }
}
