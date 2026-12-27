import SwiftUI
import UIKit

/// A list in a sheet, over a page that hides the clock, as Anyhoo's Contents is over its reader. Closing the sheet takes
/// the clock away, so a check that drags the sheet shut reads nothing where the clock was.
struct ClockSheetPage: View {
    @State private var open = true

    var body: some View {
        Text("A page").frame(maxWidth: .infinity, maxHeight: .infinity)
            .statusBarHidden(!open)
            .sheet(isPresented: $open) {
                List(0..<60, id: \.self) { Text("Chapter \($0)") }
            }
    }
}

/// Poopalz's brown frame over a list whose rows go from white to black (Ari's recording, 2026-12-24). The bug is iOS's
/// scroll edge effect left on at the top: on an iPhone Duo it recolours the clock for the row passing behind the brown,
/// so the clock goes black on brown. An ordinary iPhone has no brown side, so there the bug is a white strip over it.
///
/// With `-restless 1`, an animation never ends, so XCUITest's waits before and after a drag run out (#568), and the bug
/// is a white strip that shows only while a finger is on the list.
struct ClockPage: View {
    @State private var dragging = false
    private let restless = UserDefaults.standard.bool(forKey: "restless")
    private let brown = Color(red: 0.36, green: 0.22, blue: 0.13)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(0..<60, id: \.self) { i in
                        let light = i / 4 % 2 == 0
                        Text("Row \(i)").frame(maxWidth: .infinity, minHeight: 90)
                            .foregroundStyle(light ? .black : .white)
                            .background(light ? Color.white : .black, ignoresSafeAreaEdges: .horizontal)
                    }
                }
            }
            .accessibilityIdentifier("clock.list")
            .modifier(TopEdge())
            .onScrollPhaseChange { _, phase in dragging = phase == .interacting }
            .overlay { if restless { Restless().frame(width: 20, height: 20).allowsHitTesting(false) } }
            .navigationTitle("Feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(brown, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .overlay {
            GeometryReader { proxy in
                let safe = proxy.safeAreaInsets, height = proxy.size.height + safe.top + safe.bottom
                brown.frame(width: safe.leading, height: height).offset(x: -safe.leading, y: -safe.top)
                brown.frame(width: safe.trailing, height: height).offset(x: proxy.size.width, y: -safe.top)
                if bug, restless ? dragging : safe.leading + safe.trailing == 0 { Color.white.frame(height: safe.top).offset(y: -safe.top) }
            }
            .allowsHitTesting(false)
        }
    }

    private struct Restless: UIViewRepresentable {
        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.backgroundColor = .red
            DispatchQueue.main.async {
                UIView.animate(withDuration: 1, delay: 0, options: [.repeat, .autoreverse]) { view.alpha = 0.2 }
            }
            return view
        }

        func updateUIView(_ view: UIView, context: Context) {}
    }

    private struct TopEdge: ViewModifier {
        func body(content: Content) -> some View {
            if !bug || UserDefaults.standard.bool(forKey: "restless"), #available(iOS 26.0, *) { content.scrollEdgeEffectHidden(true, for: .top) } else { content }
        }
    }
}
