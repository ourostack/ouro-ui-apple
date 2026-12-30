import SwiftUI

/// The screen an app opens on, its one job, and what is left on that screen once the job is done (#736). What covers it
/// keeps the first screen in the tree, as Poopalz's does, so finding its buttons there isn't being back.
struct MainJobPage: View {
    @State private var sent = false
    @State private var covered = false

    var body: some View {
        ZStack {
            ScrollView {
                Text("The start").accessibilityIdentifier("job.top")
                Color.clear.frame(height: 200)
                Button("Send") { (sent, covered) = (true, true) }.accessibilityIdentifier("job.send")
                Button("Choose who") {}.accessibilityIdentifier("job.who")
                if sent { Text("How was it?").accessibilityIdentifier("job.after") }
                Color.clear.frame(height: 900)
            }
            if covered {
                VStack(spacing: 24) {
                    Text("Sent").accessibilityIdentifier("job.sent")
                    Button("Lovely") { withAnimation { covered = false } }.accessibilityIdentifier("job.done")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
            }
        }
    }
}
