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
