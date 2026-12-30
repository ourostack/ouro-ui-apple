#if canImport(UIKit) && !os(watchOS)
public import OuroFeelCore
import QuartzCore
public import SwiftUI

extension View {
    /// Marks a stage of the app's launch once this view has been drawn: two display frames after it appears, as the
    /// shared spec times a first row. Put `.feelMark(.firstRow)` on the first row a person can read, and
    /// `.feelMark(.firstLayout)` on what the app shows before its rows. Only the first time counts.
    public func feelMark(_ mark: FeelMark) -> some View {
        onAppear { PaintedMark.wait(mark) }
    }
}

/// Counts display frames, then marks. Its display link keeps it alive until then.
@MainActor
private final class PaintedMark: NSObject {
    private let mark: FeelMark
    private var frames = 0

    private init(_ mark: FeelMark) { self.mark = mark }

    static func wait(_ mark: FeelMark) {
        CADisplayLink(target: PaintedMark(mark), selector: #selector(tick(_:))).add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        frames += 1
        // The callback comes before its frame is drawn, so the third one follows two drawn frames.
        guard frames == 3 else { return }
        link.invalidate()
        FeelLaunch.mark(mark)
    }
}
#endif
