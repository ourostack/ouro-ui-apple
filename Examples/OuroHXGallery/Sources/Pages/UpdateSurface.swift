import OuroHX
import SwiftUI

final class UpdateSurfaceGalleryPage: GalleryComponentPage {
    override class var page: String { "update" }
    override class var title: String { "Update surface" }
    @MainActor override class var content: AnyView { AnyView(UpdateSurfacePage()) }
}

/// An update taken from a check to a relaunch, and a notice whose check fails as if the device were offline.
struct UpdateSurfacePage: View {
    @State private var state = OuroUpdateState.notChecked
    @State private var notice = OuroUpdateState.failed

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            OuroUpdateSurface(state, appName: "Cookbook", current: state == .installed ? "1.4" : "1.3", version: "1.4",
                              whatsNew: .init(version: "1.4", text: "Find recipes faster."),
                              onCheck: { state = .updateAvailable },
                              onDownload: { state = .readyToRelaunch },
                              onRelaunch: { state = .installed })
            OuroUpdateSurface(notice, appName: "Cookbook",
                              warning: notice == .failed ? "This device is offline." : nil,
                              presentation: .prominent,
                              onCheck: {
                                  notice = .checking
                                  Task {
                                      try? await Task.sleep(for: .seconds(2))
                                      notice = .failed
                                  }
                              })
        }
    }
}
