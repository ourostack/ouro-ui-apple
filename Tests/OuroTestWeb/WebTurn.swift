import Synchronization

/// One test at a time may watch or block what this process asks the web for. A `URLProtocol` is registered for the whole process,
/// and the one registered last is asked first: a guard another test began took the request a watch was waiting for, and that
/// guard then counted it as its own test's (#1073). Hold the turn from before the class is registered until after it's gone.
///
/// Xcode 26 runs every test target in one process, so `.serialized`, which orders only its own suite, isn't enough.
package enum WebTurn {
    private struct Line {
        var taken = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private static let line = Mutex(Line())

    package static func hold<T>(isolation: isolated (any Actor)? = #isolation, _ body: () async throws -> T) async rethrows -> T {
        await withCheckedContinuation { (next: CheckedContinuation<Void, Never>) in
            let free = line.withLock { line in
                if line.taken { line.waiting.append(next) } else { line.taken = true; return true }
                return false
            }
            if free { next.resume() }
        }
        // The turn is handed on, never dropped, while somebody waits, so nobody can slip in between.
        defer {
            line.withLock { line -> CheckedContinuation<Void, Never>? in
                if line.waiting.isEmpty { line.taken = false; return nil }
                return line.waiting.removeFirst()
            }?.resume()
        }
        return try await body()
    }
}
