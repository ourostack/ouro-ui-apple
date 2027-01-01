import OuroHX
import SwiftUI
import UIKit

/// TEMPORARY (#1039): in what order a view hears that it appeared, and what its hinge is.
struct HingeProbe: View {
    @State private var model = ProbeModel()
    var body: some View {
        Text(model.lines.joined(separator: " | "))
            .accessibilityIdentifier("probe")
            .onChange(of: 1, initial: true) { model.log("onChange-initial") }
            .ouroHinge(Binding(get: { .none }, set: { model.log("hinge \($0)") }))
            .onAppear {
                model.log("onAppear")
                DispatchQueue.main.async { MainActor.assumeIsolated { model.log("main+1")
                    DispatchQueue.main.async { MainActor.assumeIsolated { model.log("main+2") } } } }
                #if canImport(SwiftUICore, _version: 8.0.85)
                if #available(iOS 27.1, *) {
                    guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first else { return model.log("no window at onAppear") }
                    model.log("uikit add")
                    window.addInteraction(UIHingeInteraction { _, update in model.log("uikit \(update.hinge.map { String($0.status.rawValue) } ?? "nil")") })
                    model.log("uikit added")
                }
                #endif
            }
            .onOpenURL { _ in model.log("url") }
    }
}

@MainActor @Observable final class ProbeModel {
    var lines: [String] = []
    private let began = ContinuousClock.now
    func log(_ what: String) {
        let c = (ContinuousClock.now - began).components
        let line = "\(what) @\(Double(c.seconds) * 1000 + Double(c.attoseconds / 1_000_000_000_000) / 1000)ms"
        print("PROBE \(line)")
        lines.append(line)
    }
}
