import Synchronization

/// Who waits until the app has answered what a person did, such as a page's refresh spinner.
@MainActor package final class OuroScreenAnswers {
    private let waiting = Mutex<[String: [CheckedContinuation<Void, Never>]]>([:])

    package nonisolated init() {}

    /// Nobody answers after this, and a wait that never ends would keep what waits.
    deinit { Self.end(waiting.withLock { Array($0.values.joined()) }) }

    /// Sends an event for the part with this id, and returns once it has been answered, refused or dropped.
    func answer(to id: String, _ send: @MainActor () -> Void) async {
        await withCheckedContinuation { done in
            waiting.withLock { $0[id, default: []].append(done) }
            send()
        }
    }

    package func settle(_ id: String) { Self.end(waiting.withLock { $0.removeValue(forKey: id) } ?? []) }

    package func settleAll() {
        Self.end(waiting.withLock { all in
            defer { all = [:] }
            return Array(all.values.joined())
        })
    }

    private nonisolated static func end(_ waiting: [CheckedContinuation<Void, Never>]) { waiting.forEach { $0.resume() } }
}
