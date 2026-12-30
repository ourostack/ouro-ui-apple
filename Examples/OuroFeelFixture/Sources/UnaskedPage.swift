import notify
import SwiftUI
import UIKit
import UserNotifications

/// Nothing opens unasked. A page whose button opens a sheet. The bug: `-kind` opens by itself, as Poopalz's news did at the
/// first launch after an update (Ari, 2026-12-25: "i never ever ever ever want popups"). With
/// `-held 1` it waits until `bot.ouro.feel.fixture.opens` is posted, and the next one closes what UIKit opened. With
/// `-asks cover` the button opens a full-screen cover with words of its own.
struct UnaskedPage: View {
    private static let kind = UserDefaults.standard.string(forKey: "kind") ?? "sheet"
    @State private var open: String?

    private func shows(_ kind: String) -> Binding<Bool> {
        Binding { open == kind } set: { if !$0 { open = nil } }
    }

    var body: some View {
        ScrollView {
            Text("Kitchen").font(.title).accessibilityIdentifier("unasked.title")
            Button("What's new") { open = UserDefaults.standard.string(forKey: "asks") ?? "sheet" }.accessibilityIdentifier("unasked.ask")
                .popover(isPresented: shows("popover")) { news.presentationCompactAdaptation(.popover) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { if open == "card" { news.background(.regularMaterial, in: .rect(cornerRadius: 16)) } }
        .sheet(isPresented: shows("sheet")) { news.presentationDetents([.medium]) }
        .fullScreenCover(isPresented: shows("cover")) {
            if UserDefaults.standard.string(forKey: "asks") == "cover" { Text("Every recipe").accessibilityIdentifier("unasked.cover") } else { news }
        }
        .alert("What's new", isPresented: shows("alert")) { Button("Got it") {} }
        .confirmationDialog("What's new", isPresented: shows("dialog"), titleVisibility: .visible) { Button("Got it") {} }
        // A task of its own, so a cover over the page can't cancel it.
        .onAppear { Task {
            guard bug else { return }
            var opens: AsyncStream<Void>?
            if UserDefaults.standard.bool(forKey: "held") {
                let posts = AsyncStream<Void> { stream in
                    var token: Int32 = 0
                    notify_register_dispatch("bot.ouro.feel.fixture.opens", &token, .main) { _ in stream.yield() }
                }
                for await _ in posts { break }
                opens = posts
            } else {
                try? await Task.sleep(for: .seconds(1))
            }
            switch Self.kind {
            case "uikit", "loading":
                let sheet = UIHostingController(rootView: Self.kind == "loading" ? AnyView(ProgressView()) : AnyView(news))
                sheet.sheetPresentationController?.detents = [.custom { _ in 300 }]
                var front = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
                while let over = front?.presentedViewController { front = over }
                front?.present(sheet, animated: true)
                if let opens {
                    for await _ in opens { break }
                    sheet.dismiss(animated: true)
                }
            case "permission": _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
            default: open = Self.kind
            }
        } }
    }

    private var news: some View {
        VStack(spacing: 20) {
            Text("You might meet a pal's pal").accessibilityIdentifier("unasked.news")
            Button("Got it") { open = nil }
        }
        .padding()
    }
}
