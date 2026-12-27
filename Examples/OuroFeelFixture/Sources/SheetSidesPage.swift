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
                    // A wide photo cropped to a square, as in Spoonjoy's list of recipes: iOS reports its frame uncropped, off
                    // the row's left side.
                    Button { open = false } label: {
                        HStack {
                            Image(systemName: "photo").resizable().aspectRatio(2, contentMode: .fill).frame(width: 56, height: 56).clipped()
                            Text("Lemon pasta")
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(28)
                .safeAreaPadding(.trailing, bug ? 76 : 0)
                .presentationDetents([.medium])
            }
    }
}
