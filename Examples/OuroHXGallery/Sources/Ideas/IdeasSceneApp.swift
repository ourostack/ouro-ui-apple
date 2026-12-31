import OuroHX
import OuroIdeas
import SwiftUI
import UniformTypeIdentifiers

/// A pretend recipe app with an idea board in it, put in as any app would: the row, the page it opens, and the finished
/// thing. ``IdeasScene`` picks what's on the board.
struct IdeasSceneApp: View {
    let scene: IdeasScene
    @State private var ideas: Ideas?
    @State private var path: [String] = []
    @State private var tab = "Cook"

    /// The scene `-ideas <side>` asks for.
    static func named(_ defaults: UserDefaults) -> IdeasScene? {
        guard let side = IdeasScene.Side(rawValue: defaults.string(forKey: "ideas") ?? "") else { return nil }
        return IdeasScene(side: side, crowd: IdeasScene.Crowd(rawValue: defaults.string(forKey: "crowd") ?? "") ?? .three,
                          signal: IdeasScene.Signal(rawValue: defaults.string(forKey: "signal") ?? "") ?? .on,
                          isInTabs: defaults.bool(forKey: "tabs"), isLong: defaults.bool(forKey: "long"), wait: .seconds(defaults.double(forKey: "wait")))
    }

    var body: some View {
        Group {
            if scene.isInTabs {
                TabView(selection: $tab) {
                    Tab("Cook", systemImage: "frying.pan", value: "Cook") { IdeasSceneCook(ideas: ideas) }
                    Tab("You", systemImage: "person", value: "You") {
                        stack { ScrollView { IdeasRow(ideas) { path = ["ideas"] }.padding(20) }.navigationTitle("You") }
                    }
                }
            } else {
                stack { IdeasSceneHome(scene: scene, ideas: ideas) { path = ["ideas"] } }
            }
        }
        .task {
            guard ideas == nil else { return }
            let made = Ideas(
                words: IdeasWords(app: "Weeknights", questions: ["what do you keep having to look up?", "what bugs you every single time?", "what's missing when your hands are full?"], readBy: ["Cloudflare"]),
                store: IdeasSceneService(scene).store
            ) { _ in
                path = []
                tab = "Cook"
            }
            ideas = made
            await made.refresh()
        }
    }

    private func stack(_ home: () -> some View) -> some View {
        NavigationStack(path: $path) {
            home().navigationDestination(for: String.self) { _ in if let ideas { IdeasBoard(ideas) } }
        }
    }
}

/// The finished thing on a page that doesn't scroll. On its side the page is another layout, as when a phone unfolds,
/// with little room under the thing.
private struct IdeasSceneCook: View {
    let ideas: Ideas?
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.ouroColors) private var colors

    var body: some View {
        Group {
            if height == .compact {
                VStack(spacing: 8) {
                    timer
                    IdeasSpotCaption("recipe.timer", ideas).frame(maxHeight: 60)
                }
            } else {
                VStack(spacing: 24) {
                    IdeasSceneRecipe()
                    IdeasSpot("recipe.timer", ideas) { timer }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(colors.foreground)
        .background(colors.background)
    }

    private var timer: some View {
        IdeasSceneTimer().accessibilityLabel("Kitchen timer, 2 minutes").frame(maxWidth: 150, maxHeight: 150)
    }
}

private struct IdeasSceneHome: View {
    let scene: IdeasScene
    let ideas: Ideas?
    let openBoard: @MainActor () -> Void
    @Environment(\.ouroColors) private var colors

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                IdeasSceneRecipe()
                if scene.hasTimer {
                    IdeasSpot("recipe.timer", ideas) { IdeasSceneTimer().accessibilityLabel("Kitchen timer, 2 minutes").frame(width: 150, height: 150) }
                        .frame(maxWidth: .infinity)
                }
                OuroSeparator()
                IdeasRow(ideas, openBoard: openBoard)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .foregroundStyle(colors.foreground)
        .background(colors.background)
        .navigationTitle("Garlic noodles")
    }
}

private struct IdeasSceneRecipe: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Boil the noodles.")
            Text("Fry the garlic for two minutes.")
            Text("Toss it all together.")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The finished thing, or the pencil drawing of it in the same shape, so one turns into the other.
struct IdeasSceneTimer: View {
    var inPencil = false

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let box = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side).insetBy(dx: side * 0.05, dy: side * 0.05)
            let face = box.insetBy(dx: side * 0.13, dy: side * 0.13)
            let center = CGPoint(x: box.midX, y: box.midY)
            let ink = GraphicsContext.Shading.color(.sRGB, red: 0.23, green: 0.23, blue: 0.25)
            func spoke(_ part: Double, from inner: Double, to outer: Double) -> Path {
                let turn = Angle.degrees(part * 360 - 90).radians
                return Path { path in
                    path.move(to: CGPoint(x: center.x + cos(turn) * inner * side, y: center.y + sin(turn) * inner * side))
                    path.addLine(to: CGPoint(x: center.x + cos(turn) * outer * side, y: center.y + sin(turn) * outer * side))
                }
            }
            if inPencil {
                // Twice round and a little off, as a hand draws a circle.
                for wobble in [0.0, 0.012] {
                    context.stroke(Path(ellipseIn: box.offsetBy(dx: wobble * side, dy: -wobble * side)), with: ink, lineWidth: side * 0.012)
                    context.stroke(Path(ellipseIn: face.offsetBy(dx: -wobble * side, dy: wobble * side)), with: ink, lineWidth: side * 0.012)
                }
            } else {
                context.fill(Path(ellipseIn: box), with: .color(.sRGB, red: 0.8, green: 0.2, blue: 0.16))
                context.fill(Path(ellipseIn: face), with: .color(.sRGB, red: 1, green: 0.99, blue: 0.96))
            }
            for tick in 0..<12 { context.stroke(spoke(Double(tick) / 12, from: 0.26, to: 0.3), with: ink, lineWidth: side * 0.012) }
            context.stroke(spoke(2.0 / 12, from: 0, to: 0.22), with: ink, style: StrokeStyle(lineWidth: side * 0.025, lineCap: .round))
        }
        .accessibilityElement()
    }
}

/// The two pictures a drawing is: the pencil alone, and the app's own page with the pencil on it.
@MainActor enum IdeasSceneDrawing {
    struct NoPicture: Error {}

    static func png(_ name: String) throws -> Data {
        switch name {
        case "timer.alone": try png(IdeasSceneTimer(inPencil: true).frame(width: 300, height: 300))
        case "timer.wide": try png(IdeasSceneTimer(inPencil: true).frame(width: 80, height: 80).frame(width: 600, height: 80))
        case "timer.screen": try png(screen)
        default: throw NoPicture()
        }
    }

    private static var screen: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Garlic noodles").font(.system(size: 28, weight: .bold))
            IdeasSceneRecipe().font(.system(size: 17))
            IdeasSceneTimer(inPencil: true).frame(width: 150, height: 150).frame(maxWidth: .infinity)
        }
        .foregroundStyle(.black)
        .padding(24)
        .frame(width: 320, alignment: .leading)
        .background(.white)
    }

    private static func png(_ view: some View) throws -> Data {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let data = NSMutableData()
        guard let image = renderer.cgImage,
              let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { throw NoPicture() }
        CGImageDestinationAddImage(file, image, nil)
        guard CGImageDestinationFinalize(file) else { throw NoPicture() }
        return data as Data
    }
}
