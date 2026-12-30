extension AXXray {
    /// Starts the line a probe prints instead of a result when App Intents never registered the app.
    /// `scripts/xray-probe.sh` looks for it.
    package static let unregisteredMarker = "OURO-AX-PROBE-UNREGISTERED"

    /// Asks every 5 seconds whether App Intents knows the app, the last time once `seconds` have passed. Returns false when it
    /// never did.
    package static func waitForRegistration(
        upTo seconds: Int,
        pause: (Int) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        isRegistered: () async -> Bool
    ) async -> Bool {
        var waited = 0
        while await !isRegistered() {
            guard waited < seconds else { return false }
            print("ouro-ax: App Intents doesn't know the app yet, after \(waited) s")
            await pause(5)
            waited += 5
        }
        return true
    }
}

extension AXXray.ProbePlan {
    /// The entity type to ask about first, to learn whether App Intents knows the app: one the plan reads, or else one a
    /// refusal is given, since a plan leaves out transient entities. Nil when there is nothing to ask the app: the probe skips
    /// a refusal that takes more than two entities.
    package func registrationEntity(refusalsAllowed: Bool) -> String? {
        if let first = entities.first { return first.typeName }
        return refusalsAllowed ? refusals.first { (1...2).contains($0.entityParameters.count) }?.entityParameters.values.min() : nil
    }

    /// The probe's steps, once App Intents knows the app. When it never does, prints the unregistered line and returns no
    /// steps, because every answer would be about the device and not the app (#823).
    package func stepsOnceRegistered(
        refusalsAllowed: Bool,
        upTo seconds: Int,
        pause: (Int) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
        isRegistered: (_ entity: String) async -> Bool,
        steps: () async -> [AXXray.ProbeResult.Step]
    ) async -> [AXXray.ProbeResult.Step] {
        if let entity = registrationEntity(refusalsAllowed: refusalsAllowed) {
            guard await AXXray.waitForRegistration(upTo: seconds, pause: pause, isRegistered: { await isRegistered(entity) }) else {
                print("\(AXXray.unregisteredMarker) App Intents on this device never registered \(bundleIdentifier) in \(seconds) s, so the probe asked the app nothing")
                return []
            }
        }
        return await steps()
    }
}
