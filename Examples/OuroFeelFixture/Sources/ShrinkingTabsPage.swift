import SwiftUI

/// A tab bar whose tabs shrink into one as a page scrolls down, over a page that fits the screen and one that doesn't. The
/// long page's first row says when its last has been on screen.
struct ShrinkingTabsPage: View {
    @State private var read = false
    var body: some View {
        if #available(iOS 26.0, *) {
            tabs.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            tabs
        }
    }

    private var tabs: some View {
        TabView {
            Tab("Short", systemImage: "house") { List(1..<4) { Text("Short \($0)") } }
            Tab("Long", systemImage: "book") {
                List(1..<31) { row in
                    Text("Long \(row)\(row == 1 && read ? ", read to the end" : "")")
                        .onScrollVisibilityChange { if $0, row == 30 { read = true } }
                }
            }
            Tab("Cart", systemImage: "cart") { Text("Cart") }
        }
    }
}
