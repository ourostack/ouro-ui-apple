import SwiftUI

/// A wheel you turn, and a picture that shows which kind it's on. Fixed: one kind fades into the next. The bug (`-bug 1`): it
/// is another picture, colour, scenery and all, from one frame to the next, as Poopalz's was in build 76.
///
/// `isDrawn` draws it in one canvas on its own clock, as Poopalz does, so no view and no layer changes. `isUIKit` puts another image
/// in an image view. `isAtEnd` opens it on the last kind, where its wheel stops.
struct PicturePage: View {
    var isDrawn = false
    var isUIKit = false
    var isAtEnd = false
    @State private var kind = 0
    @State private var last = 0
    @State private var since = Date.distantPast
    @State private var words = ""

    var body: some View {
        VStack(spacing: 24) {
            TextField("Words", text: $words).textFieldStyle(.roundedBorder)
            Group {
                if isDrawn {
                    TimelineView(.animation) { time in
                        Canvas { context, size in
                            let u = bug ? 1 : min(1, max(0, time.date.timeIntervalSince(since) / 0.25)), t = time.date.timeIntervalSinceReferenceDate
                            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.colours[last]))
                            context.opacity = u
                            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.colours[kind]))
                            context.opacity = 1
                            // Whoever's in it never stands still, and is there all along.
                            let x = size.width / 2 - 40 + 8 * sin(t * 3)
                            context.fill(Path(ellipseIn: CGRect(x: x, y: 80, width: 80, height: 90)), with: .color(.brown))
                        }
                    }
                    .accessibilityElement().accessibilityLabel("Kind \(kind)").accessibilityAddTraits(.isImage)
                } else if isUIKit {
                    UIKitPicture(kind: kind)
                } else {
                    ZStack { Self.scene(kind).id(kind).transition(.opacity) }
                }
            }
            .frame(width: 240, height: 240)
            .clipShape(.rect(cornerRadius: 24))
            .accessibilityIdentifier("picture")
            if isAtEnd { Text("Kind \(kind)") } else { Stepper("Kind \(kind)", value: Binding { kind } set: { new in turn(to: (new + 3) % 3) }) }
            Button("Next") { turn(to: (kind + 1) % 3) }.buttonStyle(.borderedProminent)
            if isAtEnd { wheel.accessibilityValue("\(kind)") } else { wheel }
        }
        .padding()
        .onAppear { if isAtEnd { (kind, last) = (2, 2) } }
        .accessibilityElement(children: .contain)
    }

    private var wheel: some View {
        Circle().fill(.quaternary).frame(width: 60, height: 60)
            .accessibilityElement().accessibilityLabel("Wheel").accessibilityIdentifier("wheel")
            .accessibilityAdjustableAction { way in
                let step = way == .increment ? 1 : -1
                turn(to: isAtEnd ? min(2, max(0, kind + step)) : (kind + step + 3) % 3)
            }
    }

    private func turn(to new: Int) {
        (last, since) = (kind, .now)
        withAnimation(bug || isDrawn ? nil : .easeInOut(duration: 0.25)) { kind = new }
    }

    static let colours: [Color] = [.green, .blue, .orange]

    static func scene(_ kind: Int) -> some View {
        ZStack {
            colours[kind]
            Image(systemName: ["leaf.fill", "drop.fill", "flame.fill"][kind]).font(.system(size: 110)).foregroundStyle(.white)
        }
    }

    private struct UIKitPicture: UIViewRepresentable {
        var kind: Int
        func makeUIView(context: Context) -> UIImageView { UIImageView(image: image) }
        func updateUIView(_ view: UIImageView, context: Context) {
            let image = image
            if bug { view.image = image } else { UIView.transition(with: view, duration: 0.25, options: .transitionCrossDissolve) { view.image = image } }
        }
        private var image: UIImage { ImageRenderer(content: scene(kind).frame(width: 240, height: 240)).uiImage ?? UIImage() }
    }
}

/// Things that are right to change at once, or that move by themselves.
struct PictureFinePage: View {
    @State private var tab = 0
    @State private var words = ""
    @State private var picked = 0
    @State private var photo = false
    @State private var sheet = false
    @State private var page = 0
    @State private var dark = false
    @State private var far = false
    @State private var loud = 0.5

    var body: some View {
        TabView(selection: $tab) {
            VStack(spacing: 12) {
                HStack {
                    Button("Photo") { photo.toggle() }
                    Button("Sheet") { sheet = true }
                    Button("Dark") { dark.toggle() }
                    Button("Slide") { withAnimation(.snappy) { far.toggle() } }
                    Button("Count") { page += 1 }
                }
                TextField("Words", text: $words).textFieldStyle(.roundedBorder)
                Text(verbatim: "\(1000 + page * 1111)").font(.system(size: 64, weight: .black))
                HStack {
                    ForEach(0..<3) { n in
                        Button { picked = n } label: {
                            VStack { Image(systemName: "leaf.fill").font(.largeTitle); Text("Card \(n)") }
                                .frame(width: 104, height: 120).background(picked == n ? Color.green : Color(.systemGray5), in: .rect(cornerRadius: 12))
                        }
                        .accessibilityIdentifier("card.\(n)").accessibilityAddTraits(picked == n ? .isSelected : [])
                    }
                }
                Slider(value: $loud).accessibilityIdentifier("loud")
                // A blank until the photo is there.
                ZStack {
                    Color(.systemGray5)
                    if photo { PicturePage.scene(1) }
                }
                .frame(width: 160, height: 160).offset(x: far ? 90 : -90).accessibilityElement().accessibilityLabel("Photo")
                TabView {
                    ForEach(0..<3) { PicturePage.scene($0).frame(width: 300, height: 130) }
                }
                .tabViewStyle(.page).frame(height: 130)
            }
            .tabItem { Label("One", systemImage: "1.circle") }.tag(0)
            VStack { PicturePage.scene(2).frame(height: 300); Text("Another page"); Text("With other things"); Text("On it") }
                .tabItem { Label("Two", systemImage: "2.circle") }.tag(1)
        }
        .preferredColorScheme(dark ? .dark : .light)
        .sheet(isPresented: $sheet) { VStack { PicturePage.scene(0).frame(height: 250); Text("A sheet") } }
    }
}
