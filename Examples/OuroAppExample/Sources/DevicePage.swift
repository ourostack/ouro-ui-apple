import OuroA2UI
import OuroApp
import SwiftUI
import UIKit

/// For the Duo's tests: a list of what the shared code was told about the hinge, in order.
actor DeviceBrain {
    private var told: [String] = []

    func reply(to message: OuroAppMessage) -> OuroAppReply {
        switch message.content {
        case .start(let start): told.append("start \(start.device.foldedShut)")
        case .device(.foldedShut(let shut)): told.append("change \(shut)")
        case .device(.push): told.append("push")
        default: return OuroAppReply()
        }
        return OuroAppReply(tree: ComposedNode(id: "told", component: "App.Told", props: ["words": .string(told.joined(separator: ", "))], children: []))
    }
}

struct AnyRules: OuroAppScreenRules {
    func problems(in tree: ComposedNode) -> [String] { [] }
    func problems(with event: OuroAppEvent, on tree: ComposedNode, drawn: ComposedNode) -> [String] { [] }
}

struct DevicePage: View {
    let host: OuroAppHost

    var body: some View {
        OuroApp(host) { screen in
            GeometryReader { space in
                VStack {
                    Text(screen.tree.props["words"]?.string ?? "").accessibilityIdentifier("told")
                    Text("\(Int(space.size.width))").accessibilityIdentifier("width")
                }
            }
        } fallback: { _ in Text("The app's own page") }
    }
}

/// Shows the page in a window narrower than any screen of a Duo.
struct InNarrowWindow: UIViewRepresentable {
    let host: OuroAppHost

    func makeUIView(context: Context) -> Opener { Opener(host: host) }
    func updateUIView(_ view: Opener, context: Context) {}

    final class Opener: UIView {
        private let host: OuroAppHost
        private var narrow: UIWindow?

        init(host: OuroAppHost) {
            self.host = host
            super.init(frame: .zero)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            guard narrow == nil, let scene = window?.windowScene else { return }
            let new = UIWindow(windowScene: scene)
            new.frame = CGRect(x: 40, y: 80, width: 320, height: 480)
            new.rootViewController = UIHostingController(rootView: DevicePage(host: host))
            new.isHidden = false
            narrow = new
        }
    }
}
