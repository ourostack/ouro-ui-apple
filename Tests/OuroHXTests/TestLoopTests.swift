#if os(macOS)
import Foundation
import Testing

/// AppKit stops the run loop around it when an app starts or a click ends. That must not end the test run (#865): without
/// `OuroTestLoop` the process ends here, and `scripts/swift-test.sh` fails.
@Suite struct TestLoopTests {
    @Test func stoppingTheMainLoopLeavesTheTestsRunning() async throws {
        for _ in 0..<5 {
            await MainActor.run { CFRunLoopStop(CFRunLoopGetMain()) }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}
#endif
