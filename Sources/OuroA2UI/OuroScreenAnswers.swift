import Synchronization

/// Who waits until the app has answered what a person did, such as a page's refresh spinner.
///
/// A wait keeps this alive, so its owner calls ``settleAll()`` when nobody will answer any more.
@MainActor package final class OuroScreenAnswers {
    private let waiting = Mutex<[String: [CheckedContinuation<Void, Never>]]>([:])

    package nonisolated init() {}

    /// Sends an event for the part with this id, and returns once it has been answered, refused or dropped.
    package func answer(to id: String, _ send: @MainActor () -> Void) async {
        await withCheckedContinuation { done in
            waiting.withLock { $0[id, default: []].append(done) }
            send()
        }
    }

    package func settle(_ id: String) { Self.end(waiting.withLock { $0.removeValue(forKey: id) } ?? []) }

    package nonisolated func settleAll() {
        Self.end(waiting.withLock { all in
            defer { all = [:] }
            return Array(all.values.joined())
        })
    }

    private nonisolated static func end(_ waiting: [CheckedContinuation<Void, Never>]) { waiting.forEach { $0.resume() } }
}
