#if os(macOS)
import AppKit
@testable import OuroHX
import SwiftUI
import Testing

/// What a page holds is still there after its layout is swapped (`OuroKeptState`).
@MainActor @Suite struct KeptStateTests {
    @Observable final class Shell { var wide = false }
    final class Seen { var values: [Int] = [] }

    /// Counts its own appearances in kept state and in plain `@State`.
    struct Page: View {
        let kept: Seen
        let plain: Seen
        @OuroKeptState private var count = 0
        @State private var lost = 0

        var body: some View {
            Text("\(count)").onAppear {
                count += 1
                lost += 1
                kept.values.append(count)
                plain.values.append(lost)
            }
        }
    }

    struct Shells: View {
        let shell: Shell
        let page: Page
        var body: some View { if shell.wide { HStack { page } } else { VStack { page } } }
    }

    private func swap(_ root: (Shells) -> some View) async throws -> (kept: [Int], plain: [Int]) {
        let (shell, kept, plain) = (Shell(), Seen(), Seen())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: AnyView(root(Shells(shell: shell, page: Page(kept: kept, plain: plain)))))
        for wide in [false, true, false] {
            let before = kept.values.count
            shell.wide = wide
            for _ in 0..<100 where kept.values.count == before {
                window.contentView?.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        return (kept.values, plain.values)
    }

    @Test func aSwappedLayoutKeepsItsState() async throws {
        let seen = try await swap { $0.ouroKeepsState() }
        #expect(seen.kept == [1, 2, 3])
        #expect(seen.plain == [1, 1, 1], "if @State survives a swap, OuroKeptState has no reason to exist")
    }

    @Test func aFoldReaderKeepsItToo() async throws {
        #expect(try await swap { shells in OuroFoldReader { _, _ in shells } }.kept == [1, 2, 3])
    }

    @Test func withNothingAroundItIsPlainState() async throws {
        #expect(try await swap { $0 }.kept == [1, 1, 1])
    }

    @Test func aClosedSheetForgetsItsOwnAndNothingElse() {
        let states = OuroKeptStates()
        let sheet = OuroKeptStates.scope(in: "", file: "App/Page.swift", line: 12)
        let inner = OuroKeptStates.scope(in: sheet, file: "App/Sheet.swift", line: 3)
        let next = OuroKeptStates.scope(in: "", file: "App/Page.swift", line: 123)
        for scope in ["", sheet, inner, next] { states.box(scope + "typed", initial: "").value = "maya" }
        states.forget(scope: sheet)
        #expect(["", sheet, inner, next].map { states.box($0 + "typed", initial: "").value } == ["maya", "", "", "maya"])
    }
}
#endif
