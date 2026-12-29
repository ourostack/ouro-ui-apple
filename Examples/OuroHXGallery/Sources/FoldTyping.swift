import OuroHX
import SwiftUI

/// `-foldTyping 1`: a box each posture places in a layout of its own, as an app with a layout per posture has, for
/// FoldPostureTests to type in as the keyboard comes and goes (#740). A flat fold splits the screen, so the open Duo
/// held tall is a tabletop. Under the box are the posture the reader gives and, as its value, each one it has given.
struct FoldTyping: View {
    static var isOn: Bool { UserDefaults.standard.bool(forKey: "foldTyping") }
    @State private var given: [String] = []

    private var rules: OuroFoldPosture.Rules {
        var rules = OuroFoldPosture.Rules()
        rules.flatFoldSplits = true
        return rules
    }

    var body: some View {
        OuroFoldReader(rules: rules) { posture, _ in
            ZStack(alignment: .topLeading) {
                // A case each, so each posture builds the box anew.
                switch posture {
                case .single: page(posture)
                case .closed: page(posture)
                case .tabletop: page(posture)
                case .book: page(posture)
                }
            }
            .onChange(of: String(describing: posture), initial: true) { given.append($1) }
        }
    }

    private func page(_ posture: OuroFoldPosture) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            FoldTypingBox()
            Text(String(describing: posture))
                .font(.caption2)
                .lineLimit(1)
                .accessibilityIdentifier("fold.typing.posture")
                .accessibilityValue(given.joined(separator: "|"))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct FoldTypingBox: View {
    @OuroKeptState private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        TextField("Your own words", text: $words)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 320, minHeight: 44)
            .autocorrectionDisabled()
            .focused($typing)
            .ouroKeepsFocus($typing)
            .accessibilityIdentifier("fold.typing.box")
    }
}
