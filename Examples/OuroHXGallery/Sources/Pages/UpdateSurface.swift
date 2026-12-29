import OuroHX
import SwiftUI

final class UpdateSurfaceGalleryPage: GalleryComponentPage {
    override class var page: String { "update" }
    override class var title: String { "Update surface" }
    @MainActor override class var content: AnyView { AnyView(UpdateSurfacePage()) }
}

/// An update taken from a check to a relaunch, one that is current with everything an app can offer, one part way
/// through, and a notice whose check fails as if the device were offline.
struct UpdateSurfacePage: View {
    @State private var state = OuroUpdateState.notChecked
    @State private var notice = OuroUpdateState.failed

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            OuroUpdateSurface(state, appName: "Cookbook", current: state == .installed ? "1.4" : "1.3", version: "1.4",
                              progress: 0.6, whatsNew: .init(version: "1.4", text: "Find recipes faster."),
                              onCheck: { state = .checking; then { state = .updateAvailable } },
                              onDownload: { state = .installing; then { state = .readyToRelaunch } },
                              onRelaunch: { state = .installed })
            OuroUpdateSurface(notice, appName: "Cookbook",
                              warning: notice == .failed ? "This device is offline." : nil,
                              presentation: .prominent,
                              onCheck: { notice = .checking; then { notice = .failed } })
            OuroUpdateSurface(.current, appName: "Cookbook for iPad", current: "2.1", channel: "Beta", checkedAt: "Checked 9:41 AM",
                              back: "2.0", onGoBack: {}, onOpenRelease: {})
            OuroUpdateSurface(.installing, appName: "Cookbook", version: "2.2", progress: 0.4, detail: "About 40 MB.", presentation: .prominent)
        }
    }

    private func then(_ change: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(2))
            change()
        }
    }
}
