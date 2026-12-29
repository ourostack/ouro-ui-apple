#if os(macOS)
import SwiftUI

/// `-titledWindow plain`: a Mac window with a title and a toolbar, whose title Ouro Feel must not take for the app's words.
/// `-titledWindow covered` also puts the app's own words, the same as the title's, under the toolbar, which it must catch.
struct TitledWindow: View {
    static var kind: String? { UserDefaults.standard.string(forKey: "titledWindow") }

    var body: some View {
        ZStack(alignment: .top) {
            Text("What is cooking").accessibilityIdentifier("titled.body").frame(maxWidth: .infinity, maxHeight: .infinity)
            if Self.kind == "covered" {
                Text("Kitchen").accessibilityIdentifier("titled.covered").padding(.top, 20).ignoresSafeArea()
            }
        }
        .frame(width: 700, height: 400)
        .navigationTitle("Kitchen")
        .toolbar { Button("Add", systemImage: "plus") {} }
    }
}
#endif
