import OuroHX
public import SwiftUI

/// "Got an idea?", for where the app keeps its help or settings, with a line under it when there's news.
///
/// ```swift
/// IdeasRow(ideas) { path.append(.ideas) }   // the app opens an IdeasBoard
/// ```
///
/// Without an ``Ideas`` it shows nothing. It never opens anything by itself. A finished idea opens where it is in the
/// app, and `openBoard` runs for everything else.
public struct IdeasRow: View {
    private let ideas: Ideas?
    private let openBoard: @MainActor () -> Void

    public init(_ ideas: Ideas?, openBoard: @escaping @MainActor () -> Void) {
        self.ideas = ideas
        self.openBoard = openBoard
    }

    public var body: some View {
        if let ideas { IdeasRowBody(ideas: ideas, openBoard: openBoard) }
    }
}

private struct IdeasRowBody: View {
    let ideas: Ideas
    let openBoard: @MainActor () -> Void
    @Environment(\.ouroColors) private var colors
    @Environment(\.ouroTouchTarget) private var touchTarget

    var body: some View {
        let press = { _ = Task { if await ideas.open() { openBoard() } } }
        Button(action: press) {
            HStack(spacing: 12) {
                Image(systemName: "lightbulb").ideasQuiet().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Got an idea?").foregroundStyle(colors.foreground)
                    if let news = ideas.news {
                        Text(news).font(.subheadline).ideasQuiet().lineLimit(3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if ideas.hasUnseen {
                    Circle().fill(colors.primary).frame(width: 10, height: 10).accessibilityHidden(true)
                }
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).ideasQuiet().accessibilityHidden(true)
            }
            .frame(minHeight: touchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .ouroKeyStop(.control, press)
        .accessibilityValue(ideas.hasUnseen ? Text("New") : Text(verbatim: ""))
    }
}
