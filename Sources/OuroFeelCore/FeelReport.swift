public import Foundation

/// One run of a scenario: what was counted and timed, never what was on the page.
public struct FeelRun: Equatable, Sendable {
    /// Whether the scenario came to rest before its time ran out.
    public var settled: Bool
    /// By the shared spec's names. One ending in `Ms` is a time, in `Px` a distance; any other is a count.
    public var measures: [String: Double]
    /// Launch marks, in milliseconds from the process's start.
    public var marks: [String: Double]
    /// What could not be measured, and why. Never read as 0: a limit on one fails.
    public var unmeasured: [String: String]
    /// Launch marks the test waited for and the app never made.
    public var missingMarks: [String]

    public init(settled: Bool, measures: [String: Double] = [:], marks: [String: Double] = [:], unmeasured: [String: String] = [:],
                missingMarks: [String] = []) {
        self.settled = settled
        self.measures = measures
        self.marks = marks
        self.unmeasured = unmeasured
        self.missingMarks = missingMarks
    }
}

/// One entry of `feel-report.json`: a scenario's runs, judged, in the shape every platform's driver writes
/// (ourostack/ouro-ui-core, `standard/feel/feel.md`), so a web and an Apple result can be read side by side.
public struct FeelReportEntry: Codable, Equatable, Sendable {
    public struct Measure: Codable, Equatable, Sendable {
        public var unit: String
        /// Every run that measured it, in run order.
        public var runs: [Double]
        public var median: Double?
        /// The smallest and the largest run.
        public var spread: [Double]?
        public var limit: Double?
        /// Nil without a limit.
        public var pass: Bool?
        public var unmeasured: String?
    }

    /// Why one run did not settle.
    public struct SettleFailure: Codable, Equatable, Sendable {
        public enum Reason: String, Codable, Sendable {
            /// A mark the run waited for never came.
            case missingMarks
            /// Every mark came, and the run still hadn't come to rest when its time ran out.
            case timeout
        }

        /// The run's place among the entry's runs, from 1.
        public var run: Int
        public var reason: Reason
        /// Each mark that never came, once, in Unicode code point order.
        public var missingMarks: [String]

        public init(run: Int, reason: Reason, missingMarks: [String] = []) {
            self.run = run
            self.reason = reason
            self.missingMarks = missingMarks
        }
    }

    public var `case`: String
    public var variant: String?
    public var component: String?
    public var engine: String
    public var engineVersion: String
    public var os: String
    /// Where a launch's zero came from: `kernel`, the process start the system records.
    public var t0: String?
    public var settled: Bool
    /// One for each run that did not settle, in run order. Nil only in an entry read from a file older than the field,
    /// which says nothing about why.
    public var settleFailures: [SettleFailure]?
    public var measures: [String: Measure]
    /// Each run's marks, in run order.
    public var marks: [[String: Double]]?
    public var pass: Bool
    /// The names of the pictures beside the report.
    public var shots: [String]

    /// Judges `runs` as the spec does: a count or a distance on every run, a time on the median, of at least 3 runs.
    /// A limit on what a run could not measure fails. Every measure the spec gives the scenario is in the entry, with a
    /// value or with why it has none.
    public init(_ scenario: FeelScenario, component: String? = nil, variant: String? = nil, engine: String = "swiftui", engineVersion: String,
                os: String, runs: [FeelRun], limits: [String: Double] = [:], shots: [String] = []) {
        self.case = scenario.rawValue
        self.component = component
        self.variant = variant
        self.engine = engine
        self.engineVersion = engineVersion
        self.os = os
        self.shots = shots
        pass = false
        let failures = runs.enumerated().compactMap { i, run -> SettleFailure? in
            let missing = Self.byCodePoint(run.missingMarks)
            if run.settled, missing.isEmpty { return nil }
            return SettleFailure(run: i + 1, reason: missing.isEmpty ? .timeout : .missingMarks, missingMarks: missing)
        }
        settleFailures = failures
        settled = !runs.isEmpty && failures.isEmpty
        marks = runs.contains { !$0.marks.isEmpty } ? runs.map(\.marks) : nil
        t0 = marks == nil ? nil : "kernel"
        measures = [:]
        for name in Set(runs.flatMap { Array($0.measures.keys) + Array($0.unmeasured.keys) }).union(limits.keys).union(scenario.measures) {
            let values = runs.compactMap { $0.measures[name] }
            let isTime = name.hasSuffix("Ms")
            var measure = Measure(unit: isTime ? "ms" : name.hasSuffix("Px") ? "px" : "count", runs: values)
            if let low = values.min(), let high = values.max() {
                measure.median = Self.median(values)
                measure.spread = [low, high]
            }
            if values.count < runs.count || runs.isEmpty {
                measure.unmeasured = runs.lazy.compactMap { $0.unmeasured[name] }.first
                    ?? FeelScenario.notOnApple[name] ?? "\(runs.count - values.count) of \(runs.count) runs did not measure it"
            } else if isTime, limits[name] != nil, runs.count < 3 {
                measure.unmeasured = "a time is judged on at least 3 runs, and there were \(runs.count)"
            }
            if let limit = limits[name] {
                measure.limit = limit
                measure.pass = measure.unmeasured == nil && (isTime ? measure.median! <= limit : values.allSatisfy { $0 <= limit })
            }
            measures[name] = measure
        }
        let failed = measures.values.contains { $0.pass == false }
        pass = settled && !failed
    }

    /// Each name once, in the spec's order. A `String`'s own `<` treats some different names as equal.
    private static func byCodePoint(_ names: [String]) -> [String] {
        Set(names).sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// The verdict in a line, then each measure.
    public var text: String {
        let count = measures.values.map(\.runs.count).max() ?? 0
        let failed = measures.filter { $0.value.pass == false }.keys.sorted()
        var verdict = pass ? "pass: " : "fail: "
        verdict += self.case
        if let variant { verdict += " (\(variant))" }
        verdict += " in \(engine) \(engineVersion), \(os), \(count) \(count == 1 ? "run" : "runs")"
        if !settled { verdict += "; it never came to rest" }
        let missingMarks = Self.byCodePoint((settleFailures ?? []).flatMap(\.missingMarks))
        if !missingMarks.isEmpty { verdict += "; never marked: " + missingMarks.joined(separator: ", ") }
        if !failed.isEmpty { verdict += "; failed: " + failed.joined(separator: ", ") }
        var lines = [verdict]
        for (name, measure) in measures.sorted(by: { $0.key < $1.key }) {
            var line = "  \(name) " + measure.runs.map(FeelResult.number).joined(separator: ", ")
            if let why = measure.unmeasured { line += " not measured (\(why))" }
            if let limit = measure.limit { line += ", limit \(FeelResult.number(limit))" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// `feel-report.json`, holding `entry` and what `existing` had, but for an earlier entry on the same scenario,
    /// variant and engine.
    public static func file(adding entry: FeelReportEntry, to existing: Data? = nil) throws -> Data {
        var entries = try existing.map { try JSONDecoder().decode([FeelReportEntry].self, from: $0) } ?? []
        entries.removeAll { $0.case == entry.case && $0.variant == entry.variant && $0.engine == entry.engine }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(entries + [entry])
    }
}
