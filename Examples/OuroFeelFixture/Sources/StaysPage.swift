import SwiftUI

/// A page stays until you close it. The sheet asks two things. The bug closes it 0.7 s after the first answer, as Poopalz's
/// "How was it?" did (Ari, 2026-12-26: "clicked my thing on the scale and whole thing got dismissed!").
struct StaysPage: View {
    @State private var open = false
    @State private var picked: String?

    var body: some View {
        Button("How was it?") { open = true }.accessibilityIdentifier("stays.open")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .sheet(isPresented: $open) {
                VStack(spacing: 20) {
                    ForEach(["Smooth", "Lumpy"], id: \.self) { answer in
                        Button(answer) {
                            picked = answer
                            guard bug else { return }
                            Task {
                                try? await Task.sleep(for: .seconds(0.7))
                                open = false
                            }
                        }
                        .accessibilityAddTraits(picked == answer ? .isSelected : [])
                        .accessibilityIdentifier("stays.\(answer)")
                    }
                    Text("What did you eat?")
                    Button("Done") { open = false }.accessibilityIdentifier("stays.done")
                }
                .padding(28)
                .presentationDetents([.medium])
            }
    }
}
