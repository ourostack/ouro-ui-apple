import SwiftUI

/// Poopalz's brown frame over a list whose rows go from white to black: the bug is a clock that changes colour with the
/// row passing behind the brown (Ari's recording, 2026-12-24). `-way` picks how the brown is painted.
struct ClockPage: View {
    private let brown = Color(red: 0.36, green: 0.22, blue: 0.13)
    private var way: String { UserDefaults.standard.string(forKey: "way") ?? "overlay" }

    var body: some View {
        switch way {
        case "bare": stack // no brown at the side
        case "dark": stack.overlay { sides }.preferredColorScheme(.dark)
        case "nobar": stack.overlay { sides } // no toolbarColorScheme
        case "soft": stack.overlay { sides }
        case "clip": stack // the list itself ends where the brown starts
        default: stack.overlay { sides }
        }
    }

    private var stack: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<60, id: \.self) { i in
                        Text("Row \(i)").frame(maxWidth: .infinity, minHeight: 90)
                            .foregroundStyle(i / 4 % 2 == 0 ? .black : .white)
                            .background(i / 4 % 2 == 0 ? Color.white : .black, ignoresSafeAreaEdges: way == "clip" ? [] : .horizontal)
                    }
                }
            }
            .accessibilityIdentifier("clock.list")
            .modifier(Edge(way: way))
            .background { if way == "clip" { brown.ignoresSafeArea() } }
            .navigationTitle("Feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brown, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(way == "nobar" ? nil : .dark, for: .navigationBar)
        }
    }

    private var sides: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets, height = proxy.size.height + safe.top + safe.bottom
            brown.frame(width: safe.leading, height: height).offset(x: -safe.leading, y: -safe.top)
            brown.frame(width: safe.trailing, height: height).offset(x: proxy.size.width, y: -safe.top)
        }
        .allowsHitTesting(false)
    }

    private struct Edge: ViewModifier {
        let way: String
        func body(content: Content) -> some View {
            if way == "soft", #available(iOS 26.0, *) {
                content.scrollEdgeEffectHidden(true, for: .all)
            } else if way == "clip" {
                content.clipped()
            } else {
                content
            }
        }
    }
}
