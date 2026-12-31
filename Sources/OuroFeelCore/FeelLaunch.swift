public import Foundation
import os

/// A point in an app's launch, by the shared spec's name. ``processStart`` to ``authReturn`` are the same on every
/// platform and become measures (`launchToFirstRowMs`); any other, such as an app's own `spoonjoy.recipesReady`, is
/// only reported among the marks.
public struct FeelMark: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// The process started, by the kernel's record: every other mark is timed from here. Set by Ouro Feel, not the app.
    public static let processStart = FeelMark(rawValue: "processStart")
    /// The first painted frame that is not blank.
    public static let firstFrame = FeelMark(rawValue: "firstFrame")
    /// The app's own frame and skeleton are painted.
    public static let firstLayout = FeelMark(rawValue: "firstLayout")
    /// The first row a person can read is painted.
    public static let firstRow = FeelMark(rawValue: "firstRow")
    /// Back from the identity provider, only when the launch went there.
    public static let authReturn = FeelMark(rawValue: "authReturn")
    public static let appLaunched = FeelMark(rawValue: "native.appLaunched")
    public static let windowShown = FeelMark(rawValue: "native.windowShown")
    public static let notifyPermission = FeelMark(rawValue: "native.notifyPermission")

    static let shared: [FeelMark] = [.processStart, .firstFrame, .firstLayout, .firstRow, .authReturn]

    /// `launchToFirstRowMs` for ``firstRow``; nil for a mark that is not a measure.
    var measure: String? {
        guard self != .processStart, Self.shared.contains(self) else { return nil }
        return "launchTo" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() + "Ms"
    }
}

/// An app's launch marks. The app says when it reaches each one:
///
/// ```swift
/// RecipeRow(recipe).feelMark(.firstRow)  // in OuroFeelRecorder: marked once the row has been drawn
/// ```
///
/// Each mark is an `OSSignposter` event named `stage`, in the app's subsystem and the category `feel`, for Instruments.
/// When a UI test launched the app with `OuroFeel.recorderEnvironment`, it is also written for the test to read. Marks
/// hold names and times only. The first time a mark is reached is the one kept.
public enum FeelLaunch {
    /// What the app writes for the test.
    public struct Marks: Codable, Equatable, Sendable {
        /// When the kernel started the process, in seconds since 1970.
        public var startedAt: Double
        /// Each mark, in milliseconds from then.
        public var marks: [String: Double]

        public init(startedAt: Double, marks: [String: Double]) {
            self.startedAt = startedAt
            self.marks = marks
        }

        /// The launch as one run of a scenario. `launchedAt` is when the test asked for the app, and `awaited` the marks
        /// it waited for besides ``FeelMark/firstRow``. The run is settled when every one of them came.
        public func run(launchedAt: Double? = nil, awaited: [FeelMark] = []) -> FeelRun {
            let missing = missing(awaited)
            var run = FeelRun(settled: missing.isEmpty, marks: marks, missingMarks: missing.map(\.rawValue))
            for mark in FeelMark.shared {
                if let name = mark.measure, let ms = marks[mark.rawValue] { run.measures[name] = ms }
            }
            if let launchedAt, let row = marks[FeelMark.firstRow.rawValue] {
                run.measures["launchToRowMs"] = round1((startedAt - launchedAt) * 1000 + row)
            }
            for mark in [FeelMark.firstFrame, .firstLayout, .firstRow] + awaited.filter({ $0.measure != nil }) where marks[mark.rawValue] == nil {
                run.unmeasured[mark.measure ?? mark.rawValue] = "the app never marked \(mark.rawValue)"
            }
            if run.measures["launchToRowMs"] == nil { run.unmeasured["launchToRowMs"] = launchedAt == nil ? "when the app was asked for is unknown" : "the app never marked firstRow" }
            return run
        }

        /// Those of ``FeelMark/firstRow`` and `awaited` that the app hasn't made.
        public func missing(_ awaited: [FeelMark]) -> [FeelMark] {
            ([.firstRow] + awaited.filter { $0 != .firstRow }).filter { marks[$0.rawValue] == nil }
        }
    }

    /// A test's watch over a launch: until every mark it waits for has come and a second has passed with no new one.
    public struct Watch: Sendable {
        public private(set) var marks: Marks
        private let launchedAt: Double
        private let awaited: [FeelMark]
        private var changedAt: Double

        public init(launchedAt: Double, awaited: [FeelMark] = []) {
            self.launchedAt = launchedAt
            self.awaited = awaited
            marks = Marks(startedAt: launchedAt, marks: [:])
            changedAt = launchedAt
        }

        /// What the app has marked by `now`, nil when it has written nothing. Returns whether the watch is over.
        public mutating func sees(_ read: Marks?, at now: Double) -> Bool {
            if let read, read != marks {
                marks = read
                changedAt = now
            }
            return isOver(at: now)
        }

        private func isOver(at now: Double) -> Bool { marks.missing(awaited).isEmpty && now - changedAt >= 1 }

        /// The launch as a run, with the watch ended at `now`. Ended before it was over, the run isn't settled: another
        /// mark may have been about to come.
        public func run(at now: Double) -> FeelRun {
            var run = marks.run(launchedAt: launchedAt, awaited: awaited)
            if !isOver(at: now) { run.settled = false }
            return run
        }
    }

    /// The file the marks are written to, in the recorder's folder.
    public static let file = "launch-marks.json"

    static let signposter = OSSignposter(subsystem: Bundle.main.bundleIdentifier ?? "bot.ouro.feel", category: "feel")
    private static let reached = OSAllocatedUnfairLock(initialState: [String: Double]())
    private static let startedAt = processStart()

    /// Marks this moment.
    public static func mark(_ mark: FeelMark) {
        guard let startedAt else { return }
        let ms = round1((Date().timeIntervalSince1970 - startedAt) * 1000)
        reached.withLock { marks in
            guard marks[mark.rawValue] == nil else { return }
            signposter.emitEvent("stage", "\(mark.rawValue, privacy: .public)")
            marks[FeelMark.processStart.rawValue] = 0
            marks[mark.rawValue] = ms
            guard let folder = ProcessInfo.processInfo.environment[FeelRecording.directoryVariable], !folder.isEmpty else { return }
            try? JSONEncoder().encode(Marks(startedAt: startedAt, marks: marks))
                .write(to: URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent(file), options: .atomic)
        }
    }

    /// When the kernel started this process (`kp_proc.p_starttime`), in seconds since 1970.
    static func processStart() -> Double? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return start.tv_sec > 0 ? Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000 : nil
    }
}

func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
