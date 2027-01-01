import CryptoKit
import Foundation
import Testing
@testable import OuroFeelCore

/// Core's shared spec, vendored in `Spec/` and pinned in `core-provenance.json`.
@Suite struct SharedScenarioTests {
    nonisolated(unsafe) static let spec = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appendingPathComponent("Spec/feel.spec.json"))) as! [String: Any]

    @Test func everyScenarioAndMarkIsTheSpecs() throws {
        let scenarios = try #require(Self.spec["scenarios"] as? [[String: Any]])
        #expect(Set(FeelScenario.all.map(\.rawValue)) == Set(scenarios.compactMap { $0["id"] as? String }))
        for scenario in scenarios {
            let id = try #require(scenario["id"] as? String), measures = try #require(scenario["measures"] as? [String])
            #expect(FeelScenario(rawValue: id).measures == measures.filter { $0 != "layoutReads" }, "\(id)")
        }
        let launch = try #require(Self.spec["launch"] as? [String: Any])
        #expect(FeelMark.shared.map(\.rawValue) == (launch["stages"] as? [[String: Any]])?.compactMap { $0["name"] as? String })
        let namespaces = try #require(launch["namespaces"] as? [String: Any])
        let native = try #require(namespaces["native"] as? [[String: Any]]).compactMap { $0["name"] as? String }
        #expect(Set(native) == Set([FeelMark.appLaunched, .windowShown, .notifyPermission].map(\.rawValue)))
    }

    @Test func theSeedGivesTheSpecsNumbers() throws {
        let vector = try #require((Self.spec["seed"] as? [String: Any])?["vector"] as? [String: Any])
        var random = FeelRandom(seed: UInt32(try #require(vector["seed"] as? Int)))
        for expected in try #require(vector["first"] as? [Double]) { #expect(random.next() == expected) }
    }

    /// The hashes are of what ourostack/ouro-ui's `feel/data/seed.ts` made, each message as id|role|name|time|text.
    @Test(arguments: [(0, "c88d3472a04ed9e286f6fcbbbe31e9d39047d2ab85ecc385eec0f3d8204e7d8c"),
                      (200, "374c9657337c382f5f9d5117431d713eae74c656bbe232a5bec7e96ce2b88be5")])
    func aConversationIsTheWebsToTheLetter(first: Int, hash: String) {
        let lines = FeelMessage.conversation(seed: 1, count: 200, first: first)
            .map { "\($0.id)|\($0.isFromUser ? "user" : "assistant")|\($0.name)|\($0.time)|\($0.text)" }
        #expect(SHA256.hash(data: Data(lines.joined(separator: "\n").utf8)).map { String(format: "%02x", $0) }.joined() == hash,
                "first \(lines[0]), last \(lines[199])")
    }

    // MARK: The reader's place

    /// A list 600 pt high with 100 pt rows; `offsets` is how far each frame's rows sit from where they began.
    private func film(_ offsets: [Double], older: Int = 0, stalledAt: Double? = nil) -> FeelFilm {
        let box = CGRect(x: 0, y: 100, width: 400, height: 600)
        return FeelFilm(window: CGRect(x: 0, y: 0, width: 400, height: 800), frames: offsets.enumerated().map { i, offset in
            let rows = (i < 10 ? 0 : -older)..<20
            return FeelFrame(t: Double(i) / 60, seen: [FeelSeen(key: "list", label: "", frame: box)] + rows.map {
                FeelSeen(key: "r\($0)", label: "", frame: CGRect(x: 0, y: 100 + Double($0) * 100 + offset, width: 400, height: 100))
            })
        }, stalledAt: stalledAt)
    }
    private let rows = Set((-50..<20).map { "r\($0)" })

    @Test func aKeptPlaceMeasuresNothing() {
        let run = film(Array(repeating: -200, count: 60), older: 50).readersPlace(in: "list", rows: rows)
        #expect(run.settled)
        #expect(run.measures == ["jumps": 0, "shifts": 0, "anchorShiftPx": 0, "anchorMovePx": 0, "blankFrames": 0, "rowsMounted": 50])
    }

    @Test func aJumpAndBackCountsTwiceAndAShiftIsNoJump() {
        let back = film(Array(repeating: -200, count: 10) + [-60] + Array(repeating: -200, count: 40)).readersPlace(in: "list", rows: rows)
        #expect(back.measures["jumps"] == 2)
        #expect(back.measures["anchorShiftPx"] == 280)
        #expect(back.measures["anchorMovePx"] == 140)
        let shift = film(Array(repeating: -200, count: 10) + Array(repeating: -190, count: 40)).readersPlace(in: "list", rows: rows)
        #expect(shift.measures["jumps"] == 0)
        #expect(shift.measures["shifts"] == 1)
        #expect(shift.measures["anchorMovePx"] == 10)
    }

    /// A lazy list that jumps drops the reader's row from the film, so the jump itself is never seen.
    @Test func aReadersRowThatLeavesTheFilmIsNotAKeptPlace() {
        let kept = film(Array(repeating: -200, count: 60))
        let frames = kept.frames.enumerated().map { i, frame in
            i < 10 ? frame : FeelFrame(t: frame.t, seen: [frame.seen[0]] + (0..<6).map {
                FeelSeen(key: "r\($0 - 50)", label: "", frame: CGRect(x: 0, y: 100 + Double($0) * 100, width: 400, height: 100))
            })
        }
        let run = FeelFilm(window: kept.window, frames: frames).readersPlace(in: "list", rows: rows)
        #expect(Set(run.unmeasured.keys) == ["jumps", "shifts", "anchorShiftPx", "anchorMovePx"])
        #expect(run.measures["rowsMounted"] == 6)
    }

    /// The rows go wholly off the list for five frames, then come back.
    @Test func aListWithNoRowInViewIsBlank() {
        let run = film(Array(repeating: 0, count: 10) + Array(repeating: 2000, count: 5) + Array(repeating: 0, count: 30)).readersPlace(in: "list", rows: rows)
        #expect(run.measures["blankFrames"] == 5)
    }

    /// The list is there with no row at all in the film for five frames, as one that takes its rows away has.
    @Test(arguments: [0, 20, 40]) func aListThatLostItsRowsIsBlank(from start: Int) {
        let whole = film(Array(repeating: 0, count: 45))
        func run(_ change: (FeelFrame) -> FeelFrame) -> FeelRun {
            FeelFilm(window: whole.window, frames: whole.frames.enumerated().map { (start..<start + 5).contains($0) ? change($1) : $1 })
                .readersPlace(in: "list", rows: rows)
        }
        #expect(run { FeelFrame(t: $0.t, seen: [$0.seen[0]]) }.measures["blankFrames"] == 5)
        let gone = run { FeelFrame(t: $0.t, seen: []) }
        #expect(gone.measures["blankFrames"] == nil && gone.unmeasured["blankFrames"] != nil, "a list that was not on screen is not one with its rows in view")
    }

    @Test func aFilmThatStallsMovesToTheEndOrHoldsNothingIsNotSettled() {
        #expect(!film(Array(repeating: 0, count: 60), stalledAt: 1).readersPlace(in: "list", rows: rows).settled)
        #expect(!film((0..<60).map(Double.init)).readersPlace(in: "list", rows: rows).settled)
        let empty = film([]).readersPlace(in: "list", rows: rows)
        #expect(!empty.settled)
        #expect(empty.measures.isEmpty)
        #expect(Set(empty.unmeasured.keys).isSuperset(of: FeelScenario.historyPrepend.limits.keys))
    }

    // MARK: The report

    private func entry(_ runs: [FeelRun], limits: [String: Double]) -> FeelReportEntry {
        FeelReportEntry(.historyPrepend, component: "message-list", engineVersion: "7", os: "iOS 27", runs: runs, limits: limits)
    }

    @Test func aCountIsJudgedOnEveryRunAndATimeOnItsMedian() {
        let runs = [(1.0, 10.0), (0, 30), (0, 12)].map { FeelRun(settled: true, measures: ["jumps": $0.0, "openMs": $0.1]) }
        let judged = entry(runs, limits: ["jumps": 0, "openMs": 12])
        #expect(judged.measures["jumps"]?.pass == false)
        #expect(judged.measures["openMs"]?.pass == true)
        #expect(judged.measures["openMs"]?.median == 12)
        #expect(judged.measures["openMs"]?.spread == [10, 30])
        #expect(!judged.pass)
        #expect(entry(Array(runs.prefix(2)), limits: ["openMs": 100]).measures["openMs"]?.pass == false, "two runs are too few to judge a time")
    }

    @Test func whatWasNotMeasuredFailsItsLimit() {
        let good = FeelRun(settled: true, measures: ["jumps": 0])
        #expect(entry([good], limits: ["jumps": 0]).pass)
        #expect(!entry([good, FeelRun(settled: true, unmeasured: ["jumps": "no row"])], limits: ["jumps": 0]).pass)
        #expect(!entry([good], limits: ["jumps": 0, "shifts": 0]).pass)
        #expect(!entry([], limits: [:]).pass)
        #expect(!entry([good, FeelRun(settled: false, measures: ["jumps": 0])], limits: ["jumps": 0]).pass)
    }

    /// The example in core's `standard/feel/feel.md`, with a run between that settled and a mark asked for twice.
    @Test func everyRunThatDidNotSettleSaysWhy() throws {
        let runs = [FeelRun(settled: false, marks: ["firstFrame": 0], missingMarks: ["firstRow", "app.synced", "firstRow"]),
                    FeelRun(settled: true), FeelRun(settled: false)]
        let judged = entry(runs, limits: [:])
        #expect(!judged.settled && !judged.pass)
        let written = try #require(JSONSerialization.jsonObject(with: FeelReportEntry.file(adding: judged)) as? [[String: Any]])
        let failures = try #require(written[0]["settleFailures"] as? NSArray)
        #expect(failures == [["run": 1, "reason": "missingMarks", "missingMarks": ["app.synced", "firstRow"]],
                             ["run": 3, "reason": "timeout", "missingMarks": [String]()]] as NSArray)
        #expect(!entry([FeelRun(settled: true, missingMarks: ["firstRow"])], limits: [:]).settled, "a run missing a mark can't settle")
    }

    /// A file written before the field was in the spec keeps its entries, which still don't claim their runs settled.
    @Test func anOlderFileIsReadWithoutTheReasons() throws {
        let settled = FeelReportEntry(.launchCold, engineVersion: "7", os: "iOS 27", runs: [FeelRun(settled: true)])
        var old = try #require(JSONSerialization.jsonObject(with: FeelReportEntry.file(adding: settled)) as? [[String: Any]])
        #expect((old[0].removeValue(forKey: "settleFailures") as? [Any])?.isEmpty == true, "the array is written even when empty")
        let both = try FeelReportEntry.file(adding: entry([FeelRun(settled: true)], limits: [:]), to: JSONSerialization.data(withJSONObject: old))
        let written = try #require(JSONSerialization.jsonObject(with: both) as? [[String: Any]])
        #expect(written.map { $0.keys.contains("settleFailures") } == [false, true])
    }

    /// What the spec has a scenario measure and Apple can't is in the entry with why, and fails nothing by itself.
    @Test(arguments: [FeelScenario.historyPrepend, .launchCold]) func everyMeasureTheSpecNamesHasAValueOrAReason(_ scenario: FeelScenario) {
        let run = scenario == .historyPrepend
            ? film(Array(repeating: -200, count: 60)).readersPlace(in: "list", rows: rows)
            : FeelLaunch.Marks(startedAt: 100, marks: ["firstFrame": 1, "firstLayout": 2, "firstRow": 3]).run(launchedAt: 99)
        let entry = FeelReportEntry(scenario, engineVersion: "7", os: "iOS 27", runs: [run, run, run], limits: scenario.limits)
        for name in scenario.measures {
            let measure = entry.measures[name]
            #expect(measure?.runs.count == 3 || measure?.unmeasured == FeelScenario.notOnApple[name] ?? "", "\(name): \(entry.text)")
        }
        #expect(entry.pass, "\(entry.text)")
    }

    @Test func theFileHoldsTheSpecsFieldsAndOneEntryPerScenario() throws {
        let report = try #require(Self.spec["report"] as? [String: Any])
        let fields = Set(try #require(report["entry"] as? [String])), measureFields = Set(try #require(report["measure"] as? [String]))
        let run = FeelRun(settled: true, measures: ["jumps": 0], marks: ["firstRow": 5])
        let full = FeelReportEntry(.historyPrepend, component: "message-list", variant: "bug", engineVersion: "7", os: "iOS 27", runs: [run], limits: ["jumps": 0])
        let first = try FeelReportEntry.file(adding: full)
        let written = try #require(JSONSerialization.jsonObject(with: first) as? [[String: Any]])
        #expect(Set(written[0].keys) == fields)
        #expect(Set(try #require((written[0]["measures"] as? [String: [String: Any]])?["jumps"]).keys) == measureFields)
        let twice = try FeelReportEntry.file(adding: entry([run], limits: [:]), to: FeelReportEntry.file(adding: full, to: first))
        #expect(try JSONDecoder().decode([FeelReportEntry].self, from: twice).map(\.variant) == ["bug", nil])
    }

    @Test func aLaunchIsTimedFromTheProcessAndTheAsk() {
        let marks = FeelLaunch.Marks(startedAt: 100, marks: ["processStart": 0, "firstFrame": 200, "firstRow": 450.5, "app.ready": 500])
        let run = marks.run(launchedAt: 99.9)
        #expect(run.settled)
        #expect(run.measures == ["launchToFirstFrameMs": 200, "launchToFirstRowMs": 450.5, "launchToRowMs": 550.5])
        #expect(Set(run.unmeasured.keys) == ["launchToFirstLayoutMs"])
        #expect(run.marks["app.ready"] == 500)
        let waited = marks.run(launchedAt: 99.9, awaited: [.authReturn, FeelMark(rawValue: "app.ready"), FeelMark(rawValue: "app.synced")])
        #expect(!waited.settled)
        #expect(waited.missingMarks == ["authReturn", "app.synced"])
        #expect(waited.unmeasured["launchToAuthReturnMs"] != nil)
        #expect(FeelReportEntry(.launchCold, engineVersion: "7", os: "iOS 27", runs: [waited]).text.contains("never marked: app.synced, authReturn"))
        // The first row 0.3 s before the time ran out: something else may have been about to be marked.
        var watch = FeelLaunch.Watch(launchedAt: 99.9)
        // `#expect` can't call a mutating method itself.
        var over = watch.sees(nil, at: 100)
        #expect(!over)
        over = watch.sees(marks, at: 101)
        #expect(!over)
        #expect(!watch.run(at: 101.3).settled)
        let later = FeelLaunch.Marks(startedAt: 100, marks: marks.marks.merging(["app.synced": 1400]) { $1 })
        over = watch.sees(later, at: 101.5)
        #expect(!over)
        over = watch.sees(later, at: 102.2)
        #expect(!over, "a new mark starts the quiet second again")
        over = watch.sees(later, at: 102.5)
        #expect(over)
        #expect(watch.run(at: 102.5).settled && watch.run(at: 102.5).marks["app.synced"] == 1400)
        let started = FeelLaunch.processStart()
        #expect(started != nil && started! <= Date().timeIntervalSince1970)
    }
}
