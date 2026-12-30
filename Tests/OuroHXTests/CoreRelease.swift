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

    /// Which releases the files are at, when they aren't all at one. A file the record doesn't name counts as the same, so a
    /// test that waits on this runs.
    static func apart(_ paths: [String], in record: [String: Any]? = nil) -> String? {
        let record = record ?? vendored
        let at = paths.compactMap { path in of(path, in: record).map { (path: path, tag: $0) } }
        return Set(at.map(\.tag)).count < 2 ? nil : at.map { "\($0.path) is at core \($0.tag)" }.joined(separator: " and ")
    }

    /// Whether the files are at one release.
    static func same(_ paths: String..., in record: [String: Any]? = nil) -> Bool { apart(paths, in: record) == nil }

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
        #expect(!CoreRelease.same("new.cases.json", "Tokens.swift", "old.cases.json", in: record), "one file apart keeps all three waiting")
        #expect(CoreRelease.apart(["old.cases.json", "Tokens.swift"], in: record) == "old.cases.json is at core v1.0.0 and Tokens.swift is at core v2.0.0")
    }

    @Test func theFilesWhoseReleasesTestsCompareAreRecorded() {
        for path in [SameTreeTests.cases, SameTreeTests.tokens, "Tests/OuroHXTests/Specs/replay.cases.json"] + SameScreenTests.files {
            #expect(CoreRelease.of(path, in: CoreRelease.vendored) != nil, "\(path)")
        }
    }
}
