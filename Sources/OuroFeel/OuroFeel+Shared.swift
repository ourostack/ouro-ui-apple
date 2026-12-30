public import Foundation
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// Starts `app` from nothing and reads the launch marks it made (``FeelLaunch``), as one run of
    /// ``FeelScenario/launchCold``. The app is ended first if it was running, before the clock starts. On a simulator: a
    /// device's app can't reach the test's folder.
    ///
    /// Waits up to `timeout` seconds for ``FeelMark/firstRow`` and every mark in `marks`, then until a second passes with
    /// no new mark. Name the marks your launch makes later than that, such as ``FeelMark/authReturn``: one that never
    /// comes leaves the run unsettled, and the report names it.
    ///
    /// The app's process is new each time; the system may still hold its files from the launch before.
    public static func launchRun(_ app: XCUIApplication, waitingFor awaited: [FeelMark] = [], timeout: TimeInterval = 30) -> FeelRun {
        app.terminate()
        app.launchEnvironment.merge(recorderEnvironment) { _, new in new }
        let file = recordDirectory.appendingPathComponent(FeelLaunch.file)
        try? FileManager.default.removeItem(at: file)
        let launchedAt = Date().timeIntervalSince1970
        app.launch()
        let deadline = Date().addingTimeInterval(timeout)
        var marks = FeelLaunch.Marks(startedAt: launchedAt, marks: [:])
        var changedAt = Date()
        repeat {
            if let read = (try? Data(contentsOf: file)).flatMap({ try? JSONDecoder().decode(FeelLaunch.Marks.self, from: $0) }), read != marks {
                marks = read
                changedAt = Date()
            }
            if marks.missing(awaited).isEmpty, Date().timeIntervalSince(changedAt) >= 1 { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < deadline
        return marks.run(launchedAt: launchedAt, awaited: awaited)
    }

    /// Judges a shared scenario's runs and records them as ``record(_:name:film:)`` does a check: printed, attached, and
    /// added to `feel-report.json` in `OURO_FEEL_REPORT_DIR`, in the shape the web driver writes. It doesn't fail the
    /// test: assert the entry's `pass`.
    @discardableResult
    public func report(_ scenario: FeelScenario, component: String? = nil, variant: String? = nil, runs: [FeelRun],
                       limits: [String: Double]? = nil) -> FeelReportEntry {
        let os = environment.os
        let entry = FeelReportEntry(scenario, component: component, variant: variant,
                                    engineVersion: Bundle(identifier: "com.apple.SwiftUI")?.infoDictionary?["CFBundleVersion"] as? String ?? os,
                                    os: os, runs: runs, limits: limits ?? scenario.limits)
        print("[ouro-feel] " + entry.text.replacingOccurrences(of: "\n", with: "\n[ouro-feel] "))
        guard let alone = try? FeelReportEntry.file(adding: entry) else { return entry }
        XCTContext.runActivity(named: "Ouro Feel: \(entry.case)") { activity in
            let json = XCTAttachment(data: alone, uniformTypeIdentifier: "public.json")
            json.name = "feel-report-\(entry.case)\(variant.map { "-" + $0 } ?? "").json"
            json.lifetime = .keepAlways
            activity.add(json)
        }
        if let dir = ProcessInfo.processInfo.environment["OURO_FEEL_REPORT_DIR"], !dir.isEmpty {
            let folder = URL(fileURLWithPath: dir, isDirectory: true)
            let file = folder.appendingPathComponent("feel-report.json")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // A file that can't be read is replaced: a report holds what this run found.
            let both = (try? FeelReportEntry.file(adding: entry, to: try? Data(contentsOf: file))) ?? alone
            try? both.write(to: file, options: .atomic)
        }
        return entry
    }
}
