import OuroHX
import SwiftUI

@main struct CornersApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 28) {
                OuroButton("Return to the whole recipe and its steps", variant: .plain) {}.disabled(true)
                OuroButton("Add everything to the list", variant: .plain) {}.disabled(true)
                OuroButton("Save", variant: .plain) {}.disabled(true)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ouroTheme(.cookbook)
            .environment(\.dynamicTypeSize, .accessibility5)
            .preferredColorScheme(.light)
        }
    }
}
