import SwiftUI

/// A page under a tab bar, for a phone on its side, where a drag beside the camera moves nothing (#562). Its first line says
/// when its last has been on screen.
struct SidePage: View {
    @State private var read = false
    var body: some View {
        TabView {
            Tab("Lines", systemImage: "book") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(1..<31) { row in
                            Text("Line \(row)\(row == 1 && read ? ", read to the end" : "")").frame(height: 40)
                                .onScrollVisibilityChange { if $0, row == 30 { read = true } }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                }
            }
            Tab("Cart", systemImage: "cart") { Text("Cart") }
        }
    }
}
