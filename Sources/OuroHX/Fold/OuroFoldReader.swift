public import SwiftUI

/// Reads the fold and the hinge and hands the content its posture. On an OS before 27.1, or a screen with no fold,
/// the posture is `.single`. From Gatefold's `FoldReader` and `HingeObserver`.
///
/// The keyboard coming or going leaves the posture as it is: its panes are where the fold is. The content is still given
/// the space above the keyboard, so a field in a tabletop's lower half, or at the foot of a book's page, is under it: move
/// it up while it is typed in. Give the reader the bottom of the screen: with a view of the app's own below it, iOS can't say what the
/// keyboard took, and the posture follows what is left.
///
/// ```swift
/// OuroFoldReader { posture, hinge in
///     switch posture {
///     case .tabletop(let split): StepAbove(split.first); ControlsBelow(split.second)
///     default: OnePage()
///     }
/// }
/// ```
public struct OuroFoldReader<Content: View>: View {
    private let rules: OuroFoldPosture.Rules
    private let content: (OuroFoldPosture, OuroHinge) -> Content
    @State private var hinge: OuroHinge = .none
    /// What the reader has with no keyboard up. Nil until measured.
    @State private var whole: OuroFoldSpace?
    /// Whether the app put the reader under the keyboard, from the last time one was up.
    @State private var underKeyboard = false
    /// The sheets open in a book, which this reader draws on the page that opened each.
    @State private var bookSheets = OuroBookSheetHost()

    public init(rules: OuroFoldPosture.Rules = .standard, @ViewBuilder content: @escaping (OuroFoldPosture, OuroHinge) -> Content) {
        self.rules = rules
        self.content = content
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = OuroFoldPosture.wholeSize(measured: whole?.size, visible: proxy.size, below: proxy.safeAreaInsets.bottom, under: underKeyboard)
            // The measured regions while a keyboard has some of the reader; its own otherwise, which are the newest.
            let measured = whole.flatMap { $0.size.width == proxy.size.width && $0.size.height > proxy.size.height ? $0.regions : nil }
            let regions = measured ?? OuroFoldPosture.wholeRegions(Self.divisions(in: proxy), visible: proxy.size, whole: size)
            let posture = OuroFoldPosture.resolve(size: size, hinge: hinge, regions: regions, rules: rules)
            ZStack(alignment: .topLeading) {
                OuroFoldLayout(posture: posture) { content(posture, hinge) }
                    // So the kit's components inside follow the posture too (an `.ouroSheet` rests below a tabletop's
                    // fold, and on one page of a book).
                    .environment(\.ouroFoldPosture, posture)
                    .environment(\.ouroBookSheetHost, bookSheets)
                // Always there in a book: the layer watches for sheets itself, and is empty with none open.
                if let split = posture.book {
                    OuroBookSheetLayer(split: split.clipped(to: proxy.size), host: bookSheets)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            .onChange(of: OuroFoldPosture.isUnderKeyboard(measured: whole?.size, visible: proxy.size, below: proxy.safeAreaInsets.bottom), initial: true) {
                if let under = $1 { underKeyboard = under }
            }
        }
        // Behind the reader and under the keyboard: the same space, whether or not a keyboard is up.
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: OuroFoldSpace(size: proxy.size, regions: Self.divisions(in: proxy)), initial: true) { whole = $1 }
            }
            .ignoresSafeArea(.keyboard)
            .accessibilityHidden(true)
        }
        .ouroHinge($hinge)
        .ouroKeepsState()
    }

    /// The `.division` regions, inactive ones included, in the proxy's coordinates.
    public static func divisions(in proxy: GeometryProxy) -> [OuroFoldRegion] { divisions(in: proxy, mirrored: true) }

    /// `mirrored` counts x from the right in a right-to-left app, as SwiftUI lays out; without it x always counts from
    /// the left, as a web page's does.
    static func divisions(in proxy: GeometryProxy, mirrored: Bool) -> [OuroFoldRegion] {
        // The hinge APIs come with the SDK, not the compiler: Xcode 27.0 and 27.1 have Swift 6.4 but a macOS 27.0 SDK
        // without them. So the check is SwiftUICore's version: the iOS 27.1 SDK's 8.0.85 is the first to declare them
        // (the 27.0 SDKs are 8.0.84). Older SDKs (CI's free macos-26 image, Xcode 27.0) build the rest without them.
        #if canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, macOS 27.1, *) {
            return proxy.reservedRegions(kind: .division, options: .includeInactive, layoutDirectionBehavior: mirrored ? .mirrors : .fixed)
                .map { OuroFoldRegion(frame: $0.frame, isActive: $0.isActive) }
        }
        #elseif OURO_REQUIRE_HINGE
        #error("This SDK should declare the hinge APIs, but its SwiftUICore is below 8.0.85. Fix: lower the fence's _version to this SDK's.")
        #endif
        return []
    }
}

private struct OuroFoldSpace: Equatable {
    var size: CGSize
    var regions: [OuroFoldRegion]
}

/// What the reader draws, telling what is kept (`OuroKeptPlaces`) when the posture gives the app another layout.
private struct OuroFoldLayout<Content: View>: View {
    let posture: OuroFoldPosture
    @ViewBuilder let content: () -> Content
    @Environment(\.ouroKeptStates) private var states

    private var name: String {
        switch posture {
        case .single: "single"
        case .closed: "closed"
        case .tabletop: "tabletop"
        case .book: "book"
        }
    }

    var body: some View { content().modifier(OuroNotesLayout(layout: name, places: states?.places)) }
}

/// Whether this is a phone with a hinge that `.ouroHinge` will hear. The system says so only some time after a view appears, so this goes
/// by the model. Add each new one that folds.
package enum OuroHingeReading {
    package static let isExpected: Bool = {
        #if os(iOS) && canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, *) { return folds(model) }
        #endif
        return false
    }()

    /// The iPhone Duo is iPhone19,4.
    package static func folds(_ model: String) -> Bool { ["iPhone19,4"].contains(model) }

    private static var model: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

private struct OuroHingeObserver: ViewModifier {
    @Binding var hinge: OuroHinge

    func body(content: Content) -> some View {
        #if canImport(SwiftUICore, _version: 8.0.85)
        if #available(iOS 27.1, macOS 27.1, *) {
            content.onHingeChange { _, new in
                guard let h = new.hinge else { hinge = .none; return }
                switch h.status {
                case .closed: hinge = .closed
                case .fullyOpen: hinge = .fullyOpen
                default: hinge = .partiallyOpen(angleDegrees: h.angle.degrees)
                }
            }
        } else {
            content
        }
        #elseif OURO_REQUIRE_HINGE
        #error("This SDK should declare the hinge APIs, but its SwiftUICore is below 8.0.85. Fix: lower the fence's _version to this SDK's.")
        #else
        content
        #endif
    }
}

extension EnvironmentValues {
    /// The posture of the nearest ``OuroFoldReader`` around this view; `.single` outside one. Components that change
    /// with the fold read it: an `.ouroSheet` in a tabletop rests on the lower half, below the fold.
    @Entry public var ouroFoldPosture: OuroFoldPosture = .single
}

extension View {
    /// Keeps `hinge` up to date with the device's hinge (iOS 27.1); `.none` elsewhere.
    public func ouroHinge(_ hinge: Binding<OuroHinge>) -> some View { modifier(OuroHingeObserver(hinge: hinge)) }
}
