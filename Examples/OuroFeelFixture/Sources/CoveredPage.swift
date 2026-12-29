import OuroHX
import SwiftUI

/// A field low on a page that scrolls, typed in with the keyboard up. The bug is a field of the app's own, with a box
/// drawn well past its line of text: iOS scrolls only the line clear of the keyboard. It says what it paints, as
/// `clearOfChrome` asks of such a field. The fixed build is Ouro HX's field, which scrolls its whole box clear (#765).
struct CoveredPage: View {
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Add a dish").font(.headline).accessibilityIdentifier("covered.heading")
                Color.clear.frame(height: 520)
                if bug {
                    TextField("Dish", text: $words)
                        .focused($typing)
                        .accessibilityIdentifier("covered.field")
                        .padding(.top, 12)
                        .padding(.bottom, 60)
                        .padding(.horizontal, 12)
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary))
                        .background {
                            if typing {
                                Color.clear.accessibilityElement().accessibilityIdentifier("ouro.painted.field")
                            }
                        }
                } else {
                    OuroTextField("Dish", text: $words, description: "What you call it at home.")
                }
                Color.clear.frame(height: 360)
            }
            .padding(24)
        }
    }
}
