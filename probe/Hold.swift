import Foundation

/// From launch, fills the utility queue SwiftUI's layout worker runs on with blocks that only wait, for 40 seconds, as
/// the disk held that worker up in Poopalz's frozen run. The app opens Settings itself, because XCUITest waits for a held
/// app to go idle before it taps. Prints a line a second.
enum Hold {
    nonisolated(unsafe) static var bodies = 0
    nonisolated(unsafe) static var asked = false
    nonisolated(unsafe) static var asks = 0, me = 0, shown = 0
    /// Prints the page's raw bytes for its first 40 builds.
    static func bytes<V>(_ page: V) {
        shown += 1
        guard shown <= 40 else { return }
        print("BYTES", withUnsafeBytes(of: page) { raw in
            stride(from: 0, to: raw.count, by: 8).map { at in raw[at..<min(at + 8, raw.count)].reversed().map { String(format: "%02x", $0) }.joined() }.joined(separator: " ")
        })
    }
    static func start() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let begun = Date(), free = DispatchTime.now() + 40
        for _ in 0..<600 { DispatchQueue.global(qos: .utility).async { _ = DispatchSemaphore(value: 0).wait(timeout: free) } }
        let thread = Thread {
            nonisolated(unsafe) var seen = Date()
            var tick = 0
            while true {
                DispatchQueue.main.async { seen = Date() }
                Thread.sleep(forTimeInterval: 0.1)
                tick += 1
                if tick % 10 == 0 {
                    print("TICK \(String(format: "%.0f", Date().timeIntervalSince(begun))) asked \(asked) bodies \(bodies) asks \(asks) me \(me) main-late \(String(format: "%.1f", Date().timeIntervalSince(seen)))")
                }
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }
    /// Runs `open` once, 8 seconds after Me first shows.
    @MainActor static func open(_ open: @escaping @MainActor () -> Void) {
        guard !asked else { return }
        asked = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { print("OPENING"); open() }
    }
}
