// The X-ray's behaviour stage. It runs a probe plan against a live app with AppIntentsTesting, out of process and by
// bundle identifier, and returns what it saw. It runs inside a test bundle (Templates/XrayProbe), because that is
// where AppIntentsTesting runs, and with an Xcode whose AppIntentsTesting matches the OS (see the decision record).
public import OuroAXTesting

#if canImport(AppIntentsTesting)
import AppIntents
import AppIntentsTesting
import Foundation
import UniformTypeIdentifiers

@available(iOS 27.0, macOS 27.0, *)
public enum XrayProbe {
    /// The environment variable that carries the plan, base64 JSON. A test plan sets `TEST_RUNNER_OURO_AX_PLAN`, which
    /// xcodebuild passes to the test process without the prefix.
    public static let planVariable = "OURO_AX_PLAN"
    /// Set to 1 to allow refusal runs; only on a device made for the run.
    public static let disposableVariable = "OURO_AX_DISPOSABLE"
    /// How long the Spotlight read waits for the index to catch up before it reports none, in seconds.
    static let spotlightPatience = 60
    /// How long the probe waits for App Intents to know an app that was just installed, in seconds.
    static let registrationPatience = 180

    /// The plan from the environment, or nil when there is none.
    public static func planFromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) throws -> AXXray.ProbePlan? {
        guard let text = environment[planVariable], let data = Data(base64Encoded: text) else { return nil }
        return try JSONDecoder().decode(AXXray.ProbePlan.self, from: data)
    }

    static func describe(_ error: any Error) -> String {
        let localized = (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription
        return localized.isEmpty ? String(describing: error) : localized
    }

    /// Whether App Intents knows the app. The system registers an app some time after its install, and until then
    /// every query throws "<bundle id> is not present" (`unknownApplication`), which says nothing about the app.
    static func isRegistered(_ query: () async throws -> Void) async -> Bool {
        do {
            try await query()
            return true
        } catch {
            return !(describe(error).contains("is not present") || "\(error)".contains("unknownApplication"))
        }
    }

    /// Runs the plan. Every entity probe is a read. Refusal runs happen only when `refusalsAllowed`, and give each
    /// intent entity references made up so nothing can match them.
    ///
    /// When App Intents never registers the app, it asks the app nothing, prints a line that starts with
    /// `OURO-AX-PROBE-UNREGISTERED` and returns a result with no steps: every answer would be about the device (#823).
    public static func run(_ plan: AXXray.ProbePlan, ranOn: String, refusalsAllowed: Bool) async -> AXXray.ProbeResult {
        let defs = IntentDefinitions(bundleIdentifier: plan.bundleIdentifier)
        var steps: [AXXray.ProbeResult.Step] = []
        if let first = plan.entities.first {
            let registered = await AXXray.waitForRegistration(upTo: registrationPatience) {
                await isRegistered { _ = try await defs.entities[first.typeName].suggestedEntities() }
            }
            guard registered else {
                print("\(AXXray.unregisteredMarker) App Intents on this device never registered \(plan.bundleIdentifier) in \(registrationPatience) s, so the probe asked the app nothing")
                return .init(bundleIdentifier: plan.bundleIdentifier, ranOn: ranOn, refusalsAllowed: refusalsAllowed, steps: [])
            }
        }
        for e in plan.entities {
            let def = defs.entities[e.typeName]
            var seen: [AnyAppEntity] = []
            do {
                let suggested = try await def.suggestedEntities()
                seen += suggested
                steps.append(.init(subject: e.typeName, probe: "suggested", count: suggested.count))
            } catch { steps.append(.init(subject: e.typeName, probe: "suggested", error: describe(error))) }
            if e.enumerable {
                do {
                    let all = try await def.allEntities()
                    seen += all
                    steps.append(.init(subject: e.typeName, probe: "all", count: all.count))
                } catch { steps.append(.init(subject: e.typeName, probe: "all", error: describe(error))) }
            }
            var ids: [String] = []
            for x in seen where !ids.contains(x.identifier.instanceIdentifier) && ids.count < 10 { ids.append(x.identifier.instanceIdentifier) }
            if ids.isEmpty {
                steps.append(.init(subject: e.typeName, probe: "identifiers", count: 0, asked: 0))
            } else {
                do {
                    let found = try await def.entities(identifiers: ids)
                    let got = Set(found.map(\.identifier.instanceIdentifier)).intersection(ids).count
                    steps.append(.init(subject: e.typeName, probe: "identifiers", count: got, asked: ids.count))
                } catch { steps.append(.init(subject: e.typeName, probe: "identifiers", asked: ids.count, error: describe(error))) }
            }
            if e.indexed {
                // Spotlight indexes in the background, so on a fresh device it can hold nothing for a while after the
                // app donated its entities. Read again for up to `spotlightPatience` seconds before calling it empty.
                do {
                    var count = try await def.spotlightQuery(nil).count
                    var waited = 0
                    while count == 0 && waited < spotlightPatience {
                        try await Task.sleep(for: .seconds(5))
                        waited += 5
                        count = try await def.spotlightQuery(nil).count
                    }
                    steps.append(.init(subject: e.typeName, probe: "spotlight", count: count))
                } catch { steps.append(.init(subject: e.typeName, probe: "spotlight", error: describe(error))) }
            }
            do { steps.append(.init(subject: e.typeName, probe: "view-annotations", count: try await def.viewAnnotations().count)) }
            catch { steps.append(.init(subject: e.typeName, probe: "view-annotations", error: describe(error))) }
            if e.transferable, let first = seen.first {
                do {
                    let file = try await first.exported(as: e.exportType.flatMap { UTType($0) })
                    // Reading back runs the app's importing code, which may create a record, so only on a disposable device.
                    guard refusalsAllowed else {
                        steps.append(.init(subject: e.typeName, probe: "export", note: "exported \(first.identifier.instanceIdentifier) as \(file.type?.identifier ?? "a file"); reading it back runs the app's import, so it waits for a disposable device"))
                        continue
                    }
                    guard e.importable else {
                        steps.append(.init(subject: e.typeName, probe: "export", note: "exported \(first.identifier.instanceIdentifier) as \(file.type?.identifier ?? "a file"); it imports nothing, so there is nothing to read back"))
                        continue
                    }
                    let back = try await def.resolved(from: file)
                    steps.append(back.identifier == first.identifier
                        ? .init(subject: e.typeName, probe: "export-resolve", note: "exported \(first.identifier.instanceIdentifier) as \(file.type?.identifier ?? "a file") and read it back")
                        : .init(subject: e.typeName, probe: "export-resolve", error: "exported \(first.identifier.instanceIdentifier), but it read back as \(back.identifier.instanceIdentifier)"))
                } catch { steps.append(.init(subject: e.typeName, probe: "export-resolve", error: "export or read-back threw: \(describe(error))")) }
            }
        }
        if refusalsAllowed {
            for r in plan.refusals {
                let refs = r.entityParameters.sorted { $0.key < $1.key }.map { ($0.key, defs.entities[$0.value].makeReference(identifier: plan.missingIdentifier) as (any IntentValueExpressing)?) }
                let make = defs.intents[r.intent].makeIntent
                let intent: AnyAppIntent
                switch refs.count {
                case 1: intent = make.dynamicallyCall(withKeywordArguments: [refs[0].0: refs[0].1])
                case 2: intent = make.dynamicallyCall(withKeywordArguments: [refs[0].0: refs[0].1, refs[1].0: refs[1].1])
                default:
                    steps.append(.init(subject: r.intent, probe: "refusal-skipped", note: "takes \(refs.count) entities; the probe gives at most two"))
                    continue
                }
                do {
                    _ = try await intent.run()
                    steps.append(.init(subject: r.intent, probe: "refusal", note: "ran"))
                } catch {
                    steps.append(.init(subject: r.intent, probe: "refusal", error: describe(error), note: String(describing: error)))
                }
            }
        }
        return .init(bundleIdentifier: plan.bundleIdentifier, ranOn: ranOn, refusalsAllowed: refusalsAllowed, steps: steps)
    }
}
#endif
