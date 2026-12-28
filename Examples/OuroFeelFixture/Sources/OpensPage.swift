import SwiftUI

/// A page opens on whole lines. The bug: the page is 10 points too tall for the room above its button, so its last line
/// opens sliced through its letters, as Poopalz's send page did on a shut iPhone Duo (ouro-ui-apple#562).
/// `-kind` picks what is cut in the build without the bug: nothing, a row (`row`), or a page with plenty more
/// below (`more`, and `lazy`, whose rows are made as they come on screen), or the bug's page on a sheet that isn't at its
/// full height, where a pull moves the sheet and not the page: it springs back (`sheet`) or grows (`grows`).
struct OpensPage: View {
    private static let kind = UserDefaults.standard.string(forKey: "kind") ?? ""

    var body: some View {
        if ["sheet", "grows"].contains(Self.kind) {
            Color.clear.sheet(isPresented: .constant(true)) {
                page.presentationDetents([Self.kind == "grows" ? .fraction(0.8) : .medium, .large])
            }
        } else {
            page
        }
    }

    private var page: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Who gets this?").font(.title).frame(height: 180, alignment: .top).accessibilityIdentifier("opens.title")
                    if Self.kind == "row" {
                        Button("Everyone you know") {}.frame(height: 20)
                    } else {
                        Text("This sends the note, not your name.").font(.system(size: 17)).frame(height: 20).accessibilityIdentifier("opens.last")
                    }
                    if Self.kind == "lazy" {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(0..<6) { Text("Another line, number \($0)").frame(height: 30) }
                        }
                    }
                    if Self.kind == "more" {
                        ForEach(0..<20) { Text("Another line, number \($0)").frame(height: 30) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
            }
            .frame(height: bug || !Self.kind.isEmpty ? 190 : 200)
            Button("Send it") {}.buttonStyle(.borderedProminent).padding(20).accessibilityIdentifier("opens.send")
            Spacer()
        }
    }
}
