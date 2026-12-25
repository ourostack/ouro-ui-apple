import SwiftUI

/// A sheet sits even. The bug keeps what is in the sheet out of a strip down one side, as iOS does on a shut iPhone Duo, so
/// it shows on any iPhone (ouro-ui-apple#498).
struct SheetSidesPage: View {
    @State private var open = false

    var body: some View {
        Button("Edit") { open = true }.accessibilityIdentifier("sides.open")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .sheet(isPresented: $open) {
                VStack(spacing: 20) {
                    Text("Edit the recipe").font(.headline)
                    Button { open = false } label: { Text("Save").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("sides.save")
                }
                .padding(28)
                .safeAreaPadding(.trailing, bug ? 76 : 0)
                .presentationDetents([.medium])
            }
    }
}
