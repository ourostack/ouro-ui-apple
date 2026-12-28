import SwiftUI

/// `-foldPages plain`: a page on each side of an open iPhone Duo's fold, each with a list that scrolls out from under the
/// page's own bottom button, as Housesitter shows a house beside a Mac (#486). `stuck` puts words under a button that
/// never move, and `faint` a white clock on a white page, for FoldPostureTests to see Ouro Feel fail them.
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
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<40, id: \.self) { Text("\(name) row \($0)").frame(minHeight: 24) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .overlay(alignment: .bottom) {
            ZStack {
                if kind == "stuck" { Text("\(name) words that never move") }
                // Laid out inside the label, so the button's own frame is as wide as it looks.
                Button {} label: {
                    Text(button)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(.white)
                        .background(Color(red: 0.1, green: 0.4, blue: 0.3), in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
    }
}
