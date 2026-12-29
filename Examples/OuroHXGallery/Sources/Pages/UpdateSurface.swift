import OuroHX
import SwiftUI

final class UpdateSurfaceGalleryPage: GalleryComponentPage {
    override class var page: String { "update" }
    override class var title: String { "Update surface" }
    @MainActor override class var content: AnyView { AnyView(UpdateSurfacePage()) }
}

struct UpdateSurfacePage: View {
    @State private var state = OuroUpdateState.notChecked

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            OuroUpdateSurface(state, appName: "Cookbook", current: "1.3", version: "1.4",
                              whatsNew: .init(version: "1.4", text: "Find recipes faster."),
                              onCheck: { state = .updateAvailable },
                              onDownload: { state = .readyToRelaunch },
                              onRelaunch: { state = .installed })
            OuroUpdateSurface(.updateAvailable, appName: "Cookbook", version: "1.4",
                              presentation: .prominent, onDownload: {})
        }
    }
}
