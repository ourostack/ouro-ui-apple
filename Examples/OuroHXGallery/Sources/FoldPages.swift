import SwiftUI

/// `-foldPages plain`: a page on each side of an open iPhone Duo's fold, each with a list that scrolls out from under the
/// page's own bottom button, as Housesitter shows a house beside a Mac (#486). `stuck` puts words under a button that
/// never move, `short` a page that goes only 10 pt, so its last row stays under the button, and `faint` a white clock on a white page, for
/// FoldPostureTests to see Ouro Feel fail them. `layers` has an empty toolbar over half of one page and a button as big as
/// the other, which Housesitter had while nothing was wrong.
struct FoldPages: View {
    static var kind: String? { UserDefaults.standard.string(forKey: "foldPages") }
    private let kind = Self.kind

    var body: some View {
        HStack(spacing: 24) {
            page("House", button: "Ask about the house")
            page("Mac", button: "Restart the Mac")
        }
        .foregroundStyle(.black)
        .background(Color.white.ignoresSafeArea())
        .preferredColorScheme(kind == "faint" ? .dark : .light)
    }

    private func page(_ name: String, button: String) -> some View {
        ScrollView {
            Group {
                if kind == "short" {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(name) row 0")
                        Spacer()
                        Text("\(name) row 1").frame(minHeight: 24)
                    }
                    // With the padding below, 10 pt taller than the page.
                    .containerRelativeFrame(.vertical) { height, _ in height + 10 - 2 * 16 }
                } else {
                    // Rows come and go as it scrolls, and many say the same, as a list of Macs or people does.
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(0..<40, id: \.self) { row in
                            HStack { Text("\(name) row \(row)"); Text(row % 20 == 0 ? "Offline" : "Online") }.frame(minHeight: 24)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            // Room for the last row above the button, which `short` leaves out.
            .padding(.bottom, kind == "short" ? 0 : 68)
        }
        .overlay(alignment: .bottom) {
            ZStack {
                if kind == "stuck" { Text("\(name) words that never move") }
                // Laid out inside the label, so the button's own frame is as wide as it looks.
                Button {} label: {
                    Text(button)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(.white)
                        .background(Color(red: 0.1, green: 0.4, blue: 0.3), in: .capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .overlay(alignment: .top) {
            #if canImport(UIKit)
            if kind == "layers", name == "House" { EmptyToolbar().frame(height: 380).allowsHitTesting(false) }
            #endif
            if kind == "layers", name == "Mac" {
                Button {} label: { Color.clear.contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("The whole page").ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }
}

#if canImport(UIKit)
private struct EmptyToolbar: UIViewRepresentable {
    func makeUIView(context: Context) -> UIToolbar {
        let bar = UIToolbar()
        bar.setBackgroundImage(UIImage(), forToolbarPosition: .any, barMetrics: .default)
        return bar
    }
    func updateUIView(_ bar: UIToolbar, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIToolbar, context: Context) -> CGSize? { proposal.replacingUnspecifiedDimensions() }
}
#endif
