import SwiftUI
import UIKit

/// A bar with more buttons than a shut iPhone Duo has room for, so iOS moves the last ones into its More menu.
struct MoreMenuPage: View {
    @State private var opened = "none"

    var body: some View {
        TabView {
            Tab("Kitchen", systemImage: "house") {
                NavigationStack {
                    List { Text("opened: \(opened)").accessibilityIdentifier("more.opened") }
                        .navigationTitle("Kitchen")
                        .toolbar {
                            if UserDefaults.standard.bool(forKey: "plain") {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Menu("Options", systemImage: "ellipsis") {
                                        Button("Chefs", systemImage: "person.2") { opened = "Chefs" }
                                    }
                                    .accessibilityIdentifier("more.plain")
                                }
                            } else {
                                ToolbarItemGroup(placement: .topBarTrailing) {
                                    Button("Add a recipe", systemImage: "plus") { opened = "Add" }.accessibilityIdentifier("more.add")
                                    Button("Import queue", systemImage: "tray.and.arrow.down") { opened = "Imports" }.accessibilityIdentifier("more.imports")
                                    Button("Chefs", systemImage: "person.2") { opened = "Chefs" }.accessibilityIdentifier("more.chefs")
                                    Button("Extra 1", systemImage: "1.circle") { opened = "Extra 1" }
                                    Button("Extra 2", systemImage: "2.circle") { opened = "Extra 2" }
                                    Button("Extra 3", systemImage: "3.circle") { opened = "Extra 3" }
                                    Button("Extra 4", systemImage: "4.circle") { opened = "Extra 4" }
                                    Button("Extra 5", systemImage: "5.circle") { opened = "Extra 5" }
                                }
                                if #available(iOS 26, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("Settings", systemImage: "person.crop.circle") { opened = "Settings" }
                                        .accessibilityLabel("Account and settings").accessibilityIdentifier("more.account")
                                }
                            }
                        }
                }
            }
            Tab("Recipes", systemImage: "book") { Text("Recipes") }
            Tab("Cookbooks", systemImage: "books.vertical") { Text("Cookbooks") }
            Tab("Shopping", systemImage: "cart") { Text("Shopping") }
            Tab("Search", systemImage: "magnifyingglass", role: .search) { Text("Search") }
        }
        .task {
            guard let path = ProcessInfo.processInfo.environment["PROBE_ANIMATIONS"] else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                try? Self.animations().write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
    }

    /// Every animation on every layer of every window, for the probe.
    private static func animations() -> String {
        var lines: [String] = ["at \(CACurrentMediaTime())"]
        func walk(_ layer: CALayer, _ path: String) {
            let here = path + "/" + (layer.delegate.map { String(describing: type(of: $0)) } ?? String(describing: type(of: layer)))
            for key in layer.animationKeys() ?? [] {
                guard let a = layer.animation(forKey: key) else { continue }
                lines.append("\(type(of: a)) key=\(key) path=\((a as? CAPropertyAnimation)?.keyPath ?? "-") duration=\(a.duration) repeat=\(a.repeatCount) repeatFor=\(a.repeatDuration) begin=\(a.beginTime) removed=\(a.isRemovedOnCompletion) on …\(here.suffix(260))")
            }
            layer.sublayers?.forEach { walk($0, here) }
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { walk(window.layer, "") }
        }
        return lines.joined(separator: "\n")
    }
}
