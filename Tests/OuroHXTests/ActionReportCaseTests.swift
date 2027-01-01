import Foundation
import OuroAX
import OuroHX
import Synchronization
import Testing

/// Core's rule for action reports (ouro-ui-core standard/hx/action-reports.md): every case in its
/// `action-reports.cases.json` (vendored in `Specs/`, pinned in core-provenance.json), replayed on this kit's own
/// `OuroReports`, with one printed line per case. They join `ActionReportTests`, which runs one test at a time, because an
/// app has one place for reports.
extension ActionReportTests {
    @Test func everySharedCaseIsHere() {
        #expect(ReportCase.vendored?.version == "1.0.0")
        #expect(ReportCase.all.count == 56)
    }

    @Test(arguments: ReportCase.all)
    func reportsAsCoreSays(_ one: ReportCase) async throws {
        guard one.states.allSatisfy({ OuroAX.Outcome.State(rawValue: $0) != nil }) else {
            print("piece action-reports/\(one.id): missing")
            #expect(["state-cancelled", "state-declined", "state-a-newer-state"].contains(one.id))
            return
        }
        let problems = try await one.problems()
        print("piece action-reports/\(one.id): \(problems.isEmpty ? "pass" : "FAIL: " + problems.joined(separator: "; "))")
        #expect(problems == [])
    }

    /// Core's `nothing-plugged-in`, while watching what this process asks the web for and keeps in its settings.
    @Test func nothingPluggedInSendsAndStoresNothing() async throws {
        let one = try #require(ReportCase.all.first { $0.id == "nothing-plugged-in" })
        func kept() -> String { "\(UserDefaults.standard.dictionaryRepresentation())" }
        URLProtocol.registerClass(Asked.self)
        defer { URLProtocol.unregisterClass(Asked.self) }
        #expect(try await one.problems() == [])
        #expect(Asked.links.withLock { $0 } == [])
        #expect(!kept().contains("recipe-save"))
        // The watch does see a request.
        let url = try #require(URL(string: "https://reports.invalid/recipe-save"))
        _ = try? await URLSession.shared.data(from: url)
        #expect(Asked.links.withLock { $0 }.contains(url))
    }

    @Test func yourOwnWorkedDecidesForAnOuroActionToo() async {
        let heard = Mutex<[OuroActionReport.Outcome]>([])
        let unplug = OuroReports.onActionReport { report in heard.withLock { $0.append(report.outcome) } }
        defer { unplug() }
        let queued = OuroAX.Outcome(action: "save", state: .queued, summary: "")
        let done = OuroAX.Outcome(action: "save", state: .done, summary: "")
        _ = OuroReports.reportAction("save", worked: { $0.state == .queued }) { queued }
        // Xcode 26 can't tell what `$0` is when the work has two statements.
        _ = await OuroReports.reportAction("save", worked: { (ended: OuroAX.Outcome) in ended.state == .queued }) { await Task.yield(); return queued }
        _ = OuroReports.reportAction("save", worked: { _ in false }) { queued }
        _ = OuroReports.reportAction("save", worked: { _ in false }) { done }
        #expect(heard.withLock { $0 } == [.worked, .worked, .failed, .failed])
    }

    @Test func anOutcomeInsideAResultOrAnOptionalIsReadToo() {
        let heard = Mutex<[OuroActionReport.Outcome]>([])
        let unplug = OuroReports.onActionReport { report in heard.withLock { $0.append(report.outcome) } }
        defer { unplug() }
        for state in [OuroAX.Outcome.State.done, .uncertain, .queued] {
            let outcome = OuroAX.Outcome(action: "save", state: state, summary: "")
            _ = OuroReports.reportAction("save") { Result<OuroAX.Outcome, any Error>.success(outcome) }
            _ = OuroReports.reportAction("save") { Optional(outcome) }
        }
        #expect(heard.withLock { $0 } == [.worked, .worked, .failed, .failed])
    }
}

/// Refuses every request the shared session makes, and keeps its link.
private final class Asked: URLProtocol {
    static let links = Mutex<[URL]>([])
    override class func canInit(with request: URLRequest) -> Bool {
        if let url = request.url { links.withLock { $0.append(url) } }
        return true
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

struct ReportCase: Decodable, Sendable, CustomTestStringConvertible {
    struct File: Decodable { var version: String; var cases: [ReportCase] }
    struct Tried: Decodable { var experiment: String; var version: String }

    enum Ending: Decodable {
        case word(String), state(String)
        private enum CodingKeys: String, CodingKey { case state }
        init(from decoder: any Decoder) throws {
            if let word = try? decoder.singleValueContainer().decode(String.self) { self = .word(word); return }
            self = .state(try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .state))
        }
    }

    enum Step: Decodable {
        case plug(String, fails: Bool), unplug(String), wait(Double)
        case start(String, name: String, Tried?), finish(String, OuroActionReport.Outcome)
        case run(name: String, Tried?, takes: Double, Ending)

        private enum CodingKeys: String, CodingKey { case `do`, `as`, fails, ms, name, tried, outcome, takes, ends }
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func text(_ key: CodingKeys) throws -> String { try c.decode(String.self, forKey: key) }
            let tried = try c.decodeIfPresent(Tried.self, forKey: .tried)
            switch try text(.do) {
            case "plug": self = .plug(try text(.as), fails: try c.decodeIfPresent(Bool.self, forKey: .fails) ?? false)
            case "unplug": self = .unplug(try text(.as))
            case "wait": self = .wait(try c.decode(Double.self, forKey: .ms))
            case "start": self = .start(try text(.as), name: try text(.name), tried)
            case "finish": self = .finish(try text(.as), try c.decode(OuroActionReport.Outcome.self, forKey: .outcome))
            case "run":
                self = .run(
                    name: try text(.name), tried, takes: try c.decode(Double.self, forKey: .takes),
                    try c.decode(Ending.self, forKey: .ends))
            case let other: throw Unknown(what: "step \(other)")
            }
        }
    }

    /// A report's field as JSON holds it, so that one this kit adds is seen.
    enum Field: Decodable, Equatable, CustomStringConvertible {
        case number(Double), text(String)
        var description: String { switch self { case .number(let number): "\(number)"; case .text(let text): text } }
        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let number = try? c.decode(Double.self) { self = .number(number) } else { self = .text(try c.decode(String.self)) }
        }
    }

    struct Seen: Decodable { var heard: [String: [[String: Field]]]; var gaveBack: [String] }

    enum Check { case name(String, expect: String), state(String, expect: String?), replay([Step], expect: Seen) }

    struct Unknown: Error { var what: String }

    var id: String
    var check: Check
    var testDescription: String { id }

    static let vendored: File? = try? JSONDecoder().decode(
        File.self, from: Data(contentsOf: ComponentSpecTests.root.appending(path: "action-reports.cases.json")))
    static var all: [ReportCase] { vendored?.cases ?? [] }

    private enum CodingKeys: String, CodingKey { case id, `do`, with, expect }
    private struct With: Decodable { var name: String?; var state: String?; var steps: [Step]? }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        let with = try c.decode(With.self, forKey: .with)
        switch (try c.decode(String.self, forKey: .do), with.name, with.state, with.steps) {
        case ("name", let name?, _, _): check = .name(name, expect: try c.decode(String.self, forKey: .expect))
        case ("state", _, let state?, _): check = .state(state, expect: try c.decodeIfPresent(String.self, forKey: .expect))
        case ("replay", _, _, let steps?): check = .replay(steps, expect: try c.decode(Seen.self, forKey: .expect))
        default: throw Unknown(what: "case \(id)")
        }
    }

    /// The Ouro Action states it needs.
    var states: [String] {
        switch check {
        case .name: []
        case .state(let state, _): [state]
        case .replay(let steps, _): steps.compactMap { if case .run(_, _, _, .state(let state)) = $0 { state } else { nil } }
        }
    }

    /// Where this kit differs from the case, in the form that waits and the one that doesn't.
    func problems() async throws -> [String] {
        var problems: [String] = []
        for waits in [true, false] {
            let form = waits ? "async" : "sync"
            switch check {
            case .name(let name, let expect):
                // Swift refuses an action's name that isn't in the code, so a version carries it.
                let steps = [
                    Step.plug("a", fails: false), .start("save", name: "recipe-save", Tried(experiment: "words", version: name)),
                    .finish("save", .worked),
                ]
                let got = try await Replay(waits: waits).run(steps).seen.heard["a"]?.compactMap { $0["version"] }
                if got != [.text(expect)] { problems.append("\(form): \(got ?? []) where the case says \(expect)") }
            case .state(let state, let expect):
                let steps = [Step.plug("a", fails: false), .run(name: "recipe-save", nil, takes: 0, .state(state))]
                let got = try await Replay(waits: waits).run(steps).seen.heard["a"]?.compactMap { $0["outcome"] }
                if got != expect.map({ [.text($0)] }) ?? [] {
                    problems.append("\(form): \(got ?? []) where the case says \(expect ?? "no report")")
                }
            case .replay(let steps, let expect):
                var (seen, late) = try await Replay(waits: waits).run(steps)
                // A wider allowance would hide a wrong time, so a replay a busy Mac held up runs again.
                for _ in 0..<50 where late >= 10 { (seen, late) = try await Replay(waits: waits).run(steps) }
                if late >= 10 { problems.append("\(form): this Mac is too busy to time it") }
                problems += Self.differences(seen, expect, late: late.rounded(.up)).map { "\(form): \($0)" }
            }
        }
        return problems
    }

    /// Core's `actionReportsCaseDifferences`: a report may be `late` milliseconds over the case's `ms`, never under.
    static func differences(_ got: Seen, _ want: Seen, late: Double) -> [String] {
        var found: [String] = []
        if got.gaveBack != want.gaveBack { found.append("gaveBack: \(got.gaveBack) where the case says \(want.gaveBack)") }
        for name in Set(got.heard.keys).union(want.heard.keys).sorted() {
            guard let reports = got.heard[name], let wanted = want.heard[name], reports.count == wanted.count else {
                found.append("heard.\(name): \(got.heard[name] ?? []) where the case says \(want.heard[name] ?? [])")
                continue
            }
            for (index, (report, expected)) in zip(reports, wanted).enumerated() {
                for field in Set(report.keys).union(expected.keys).sorted() {
                    let same = if field == "ms", case .number(let a)? = report[field], case .number(let b)? = expected[field] {
                        a >= b && a <= b + late
                    } else {
                        report[field] == expected[field]
                    }
                    if !same {
                        found.append("heard.\(name)[\(index)].\(field): \(report[field]?.description ?? "nothing") where the case says \(expected[field]?.description ?? "nothing")")
                    }
                }
            }
        }
        return found
    }
}

/// One replay on the real `OuroReports`, starting with nothing plugged in.
private struct Replay {
    /// Whether it uses the form for work that waits.
    var waits: Bool

    private struct Broke: Error {}

    func run(_ steps: [ReportCase.Step]) async throws -> (seen: ReportCase.Seen, late: Double) {
        let heard = Mutex<[String: [OuroActionReport]]>([:])
        var unplugs: [String: @Sendable () -> Void] = [:]
        defer { for unplug in unplugs.values { unplug() } }
        var finishes: [String: @Sendable (OuroActionReport.Outcome) -> Void] = [:]
        var gaveBack: [String] = []
        var planned = 0.0
        let from = ContinuousClock.now
        for step in steps {
            switch step {
            case .plug(let name, let fails):
                if !fails { heard.withLock { $0[name] = $0[name] ?? [] } }
                unplugs[name] = OuroReports.onActionReport { report in
                    if fails { throw Broke() }
                    heard.withLock { $0[name]?.append(report) }
                }
            case .unplug(let name):
                unplugs.removeValue(forKey: name)?()
            case .wait(let ms):
                planned += ms
                pause(ms)
            case .start(let key, let name, let tried):
                finishes[key] = OuroReports.startActionReport(try written(name), saw: saw(tried))
            case .finish(let key, let outcome):
                guard let finish = finishes[key] else { throw ReportCase.Unknown(what: "start \(key)") }
                finish(outcome)
            case .run(let name, let tried, let takes, let ending):
                planned += takes
                gaveBack.append(try await wrap(try written(name), saw(tried), takes, ending))
            }
        }
        let late = (ContinuousClock.now - from) / .milliseconds(1) - planned
        let reports = try heard.withLock { try JSONEncoder().encode($0) }
        return (.init(heard: try JSONDecoder().decode([String: [[String: ReportCase.Field]]].self, from: reports), gaveBack: gaveBack), late)
    }

    private func wrap(_ name: StaticString, _ saw: OuroActionTry?, _ takes: Double, _ ending: ReportCase.Ending) async throws -> String {
        switch ending {
        case .word("returns"): return await returning(7, name, saw, takes)
        case .word("says-no"): return await returning(false, name, saw, takes)
        case .word("throws"): return await throwing(Broke(), name, saw, takes)
        case .word("times-out"): return await throwing(URLError(.timedOut), name, saw, takes)
        case .word("stopped"): return await throwing(CancellationError(), name, saw, takes)
        case .word(let other): throw ReportCase.Unknown(what: "ending \(other)")
        case .state(let word):
            guard let state = OuroAX.Outcome.State(rawValue: word) else { throw ReportCase.Unknown(what: "state \(word)") }
            return await returning(OuroAX.Outcome(action: "save", state: state, summary: ""), name, saw, takes)
        }
    }

    private func returning<Value: Equatable>(_ value: Value, _ name: StaticString, _ saw: OuroActionTry?, _ takes: Double) async -> String {
        let got = if waits {
            await OuroReports.reportAction(name, saw: saw) { await Task.yield(); pause(takes); return value }
        } else {
            OuroReports.reportAction(name, saw: saw) { pause(takes); return value }
        }
        return got == value ? "result" : "changed"
    }

    private func throwing<Failure: Error>(_ error: Failure, _ name: StaticString, _ saw: OuroActionTry?, _ takes: Double) async -> String {
        do {
            if waits {
                try await OuroReports.reportAction(name, saw: saw) { await Task.yield(); pause(takes); throw error }
            } else {
                try OuroReports.reportAction(name, saw: saw) { pause(takes); throw error }
            }
            return "result"
        } catch {
            return error is Failure ? "error" : "changed"
        }
    }

    private func saw(_ tried: ReportCase.Tried?) -> OuroActionTry? {
        tried.map { OuroActionTry(experiment: $0.experiment, version: $0.version) }
    }

    /// Swift takes an action's name only as written in the code.
    private func written(_ name: String) throws -> StaticString {
        switch name {
        case "recipe-save": "recipe-save"
        case "recipe-share": "recipe-share"
        default: throw ReportCase.Unknown(what: "action \(name)")
        }
    }

    /// Holds this thread, because giving it up in a busy test run can take far longer to come back than the case allows.
    private func pause(_ ms: Double) {
        if ms > 0 { Thread.sleep(forTimeInterval: ms / 1000) }
    }
}
