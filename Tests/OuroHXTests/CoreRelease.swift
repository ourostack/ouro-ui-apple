import Foundation
import Testing

/// Which core release a vendored file is at (core-provenance.json). A case file can stay at the release the Swift here
/// passes while the rest moves on, so a test that compares that Swift with a file that moved waits until both agree.
enum CoreRelease {
    static func of(_ path: String, in record: [String: Any]) -> String? {
        let tree = record["tree"] as? [String: Any]
        if let pin = (tree?["files"] as? [String: [String: Any]])?[path] {
            return pin["coreTag"] as? String ?? tree?["coreTag"] as? String
        }
        return (record["files"] as? [String: String])?[path] == nil ? nil : record["coreTag"] as? String
    }

    /// Whether both files are at one release. A file the record doesn't name counts as the same, so the test runs.
    static func same(_ one: String, _ other: String, in record: [String: Any]? = nil) -> Bool {
        let record = record ?? vendored
        guard let a = of(one, in: record), let b = of(other, in: record) else { return true }
        return a == b
    }

    static var vendored: [String: Any] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let record = (try? Data(contentsOf: root.appending(path: "core-provenance.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        return record as? [String: Any] ?? [:]
    }
}

@Suite struct CoreReleaseTests {
    @Test func aFileWithItsOwnTagIsAtThatReleaseAndAnyOtherIsAtItsSections() {
        let record: [String: Any] = [
            "coreTag": "v2.0.0", "files": ["Tokens.swift": "a"],
            "tree": ["coreTag": "v2.0.0", "files": ["old.cases.json": ["coreTag": "v1.0.0"], "new.cases.json": ["from": "x"]]] as [String: Any],
        ]
        #expect(!CoreRelease.same("old.cases.json", "Tokens.swift", in: record))
        #expect(CoreRelease.same("new.cases.json", "Tokens.swift", in: record))
        #expect(CoreRelease.same("no-such-file", "Tokens.swift", in: record), "an unknown file never turns a test off")
    }

    @Test func theFilesTheThemeTestComparesAreRecorded() {
        for path in [SameTreeTests.cases, SameTreeTests.tokens] {
            #expect(CoreRelease.of(path, in: CoreRelease.vendored) != nil, "\(path)")
        }
    }
}
