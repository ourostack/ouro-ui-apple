import Foundation
import ImageIO
@testable import OuroA2UI
@testable import OuroHX
import OuroHXTesting
import SwiftUI
import Testing

/// Draws core's model-composed recipe card (`recipe-card-agent.json`) and its consequential button's confirmation
/// with Ouro HX. Every run checks both draw; with `OURO_A2UI_CAPTURE=<folder>` it also writes them there as PNGs, and
/// with `OURO_A2UI_IMAGE=<png>` the card shows that local file (such as web's synthetic picture, so the two captures
/// match) instead of the drawn one. Nothing touches the network.
@Suite @MainActor struct RenderTests {
    static let width: CGFloat = 390

    /// A synthetic picture for the card's Image: drawn shapes, no photograph and no network.
    static func syntheticOrzo() -> Image {
        let art = ZStack {
            LinearGradient(colors: [Color(red: 0.93, green: 0.78, blue: 0.45), Color(red: 0.78, green: 0.55, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ForEach(0..<40, id: \.self) { i in
                Capsule().fill(Color(red: 0.98, green: 0.9, blue: 0.68)).frame(width: 18, height: 6)
                    .rotationEffect(.degrees(Double(i * 37 % 180)))
                    .offset(x: CGFloat((i * 53) % 300) - 150, y: CGFloat((i * 29) % 200) - 100)
            }
            ForEach(0..<14, id: \.self) { i in
                Circle().fill(Color(red: 0.45, green: 0.7, blue: 0.3)).frame(width: 12, height: 12)
                    .offset(x: CGFloat((i * 71) % 280) - 140, y: CGFloat((i * 43) % 180) - 90)
            }
            Circle().fill(Color(red: 0.98, green: 0.86, blue: 0.2)).frame(width: 70, height: 70).overlay(Circle().stroke(Color(red: 0.35, green: 0.25, blue: 0.1), lineWidth: 6)).offset(x: 90, y: -40)
        }
        .frame(width: 400, height: 300)
        .clipped()
        let cg = OuroSnapshot.render(art, size: CGSize(width: 400, height: 300))!
        return Image(decorative: cg, scale: 1)
    }

    static func card() throws -> A2UINode {
        let root = ConformanceTests.root
        let c = try A2UIJSON.parse(Data(contentsOf: root.appending(path: "cases/recipe-card-agent.json")))
        let catalog = try A2UICatalog(json: A2UIJSON.parse(Data(contentsOf: root.appending(path: "recipe.catalog.json"))))
        guard case .success(let surfaces) = A2UI.resolve(c["messages"]!, catalog: catalog), let node = surfaces.first?.1 else {
            throw A2UIProblems(problems: [])
        }
        return node
    }

    func capture(_ view: some View, _ name: String, appearance: OuroSnapshot.Appearance = .light) throws {
        let image = try #require(OuroSnapshot.render(view, size: nil, appearance: appearance))
        #expect(image.width > 0 && image.height > 0)
        if let dir = ProcessInfo.processInfo.environment["OURO_A2UI_CAPTURE"] {
            try OuroSnapshot.png(image)!.write(to: URL(filePath: dir).appending(path: "\(name).png"))
        }
    }

    @Test func recipeCard() throws {
        let node = try Self.card()
        let orzo = ProcessInfo.processInfo.environment["OURO_A2UI_IMAGE"]
            .flatMap { CGImageSourceCreateWithURL(URL(filePath: $0) as CFURL, nil) }
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            .map { Image(decorative: $0, scale: 1) } ?? Self.syntheticOrzo()
        let view = A2UISurface(node, surfaceId: "recipe-card", onAction: { _ in }, onHandoff: { _, _ in })
            .environment(\.a2uiImageLoader, { _ in orzo })
            .padding(16)
            .frame(width: Self.width, alignment: .top)
            .background(Color(OuroInk.r(OuroHXStyle(theme: OuroTokens.pearl, scheme: .light).colors.background)))
            .ouroTheme(.pearl)
        try capture(view, "recipe-card-light")
    }

    @Test func longTextInARowWrapsWithinIt() throws {
        func size(_ words: String) throws -> CGSize {
            let renderer = ImageRenderer(content: A2UIFlow(spacing: 8) { Text(words).font(.system(size: 17)); Color.clear.frame(width: 40, height: 20) })
            renderer.proposedSize = ProposedViewSize(width: 200, height: nil)
            let image = try #require(renderer.cgImage)
            return CGSize(width: image.width, height: image.height)
        }
        let (short, long) = (try size("To Sam"), try size("To Bartholomew Higginbotham and Maximiliana Featherstone"))
        #expect(short.height < 30, "side by side where they fit")
        #expect(long.width <= 200 && long.height > 60, "on lines of its own, with what follows underneath")
    }

    @Test func consequentialConfirmation() throws {
        let node = try Self.card()
        let share = try #require(node.flattened.first { $0.text("press") == "confirm" })
        let confirm = try #require(share.props["confirm"])
        let style = OuroHXStyle(theme: OuroTokens.pearl, scheme: .light)
        // ImageRenderer leaves a ScrollView's content out, and the sheet's body scrolls, so this capture draws the
        // fields in the actions row, above the button; the app shows them in the body.
        let view = OuroSheetBody(title: confirm["title"]?.string ?? "", description: confirm["description"]?.string, hideTitle: false, detents: nil, closeLabel: "Close", close: {}) {
            EmptyView()
        } footer: {
            VStack(spacing: 20) {
                A2UIConfirmFields(fields: confirm["fields"]?.array ?? [])
                OuroButton(share.text("label"), fullWidth: true) {}
            }
        }
        .padding(16)
        .frame(width: Self.width, height: 300, alignment: .top)
        .background(Color(OuroSheetPalette(style: style).surface))
        .ouroTheme(.pearl)
        try capture(view, "recipe-card-confirm-share-light")
    }
}

extension RenderTests {
    /// core's `confirm-names.json`: the button whose id has a name (`named`), resolved with the app's own names when
    /// `label` is given.
    static func namedShare(label: (@Sendable (A2UILabelContext) -> String?)? = nil) throws -> A2UINode {
        let c = try ConformanceTests.load("cases/confirm-names.json")
        let catalog = try A2UICatalog(json: ConformanceTests.load(c["catalog"]!.string!))
        guard case .success(let surfaces) = A2UI.resolve(c["messages"]!, catalog: catalog, label: label), let node = surfaces.first?.1 else { throw A2UIProblems(problems: []) }
        return try #require(node.children.first { $0.id == "named" })
    }

    /// The confirm sheet of `share`, as `consequentialConfirmation` draws it, in light or dark.
    func confirmSheet(_ share: A2UINode, dark: Bool) throws {
        let confirm = try #require(share.props["confirm"])
        let style = OuroHXStyle(theme: OuroTokens.pearl, scheme: dark ? .dark : .light)
        let view = OuroSheetBody(title: confirm["title"]?.string ?? "", description: confirm["description"]?.string, hideTitle: false, detents: nil, closeLabel: "Close", close: {}) {
            EmptyView()
        } footer: {
            VStack(spacing: 20) {
                A2UIConfirmFields(fields: confirm["fields"]?.array ?? [])
                OuroButton(share.text("label"), fullWidth: true) {}
            }
        }
        .padding(16)
        .frame(width: Self.width, height: 300, alignment: .top)
        .background(Color(OuroSheetPalette(style: style).surface))
        .ouroTheme(.pearl)
        .environment(\.colorScheme, dark ? .dark : .light)
        try capture(view, "named-confirm-share-\(dark ? "dark" : "light")", appearance: dark ? .dark : .light)
    }

    @Test func namedConfirmationLight() throws { try confirmSheet(Self.namedShare(), dark: false) }
    @Test func namedConfirmationDark() throws { try confirmSheet(Self.namedShare(), dark: true) }

    @Test func aConfirmRowShowsTheNameWithTheIdBesideIt() throws {
        let fields = try #require(Self.namedShare().props["confirm"]?["fields"]?.array)
        #expect(fields.first?["value"]?.string == "Lemon orzo")
        #expect(fields.first?["raw"]?.string == "rcp_lemon_orzo")
        #expect(fields.count == 2)
        // The row a person reads: the name, then the id.
        #expect(A2UIConfirmFields.spoken(fields[0]) == "Recipe, Lemon orzo, rcp_lemon_orzo")
        #expect(A2UIConfirmFields.spoken(fields[1]) == "Send to, sam@example.com")
    }

    @Test func theAppsOwnNameWinsOverTheAgents() throws {
        let share = try Self.namedShare(label: { $0.field == "recipe" ? "Mine: \($0.value)" : nil })
        let first = try #require(share.props["confirm"]?["fields"]?.array?.first)
        #expect(first["value"]?.string == "Mine: rcp_lemon_orzo")
        #expect(first["raw"]?.string == "rcp_lemon_orzo")
    }

    /// The app's resolver names ids only: a row that is no id shows exactly what will be sent, whatever it answers.
    @Test func theAppsResolverIsAskedOnlyForIdFields() throws {
        let fields = try #require(Self.namedShare(label: { _ in "Mine" }).props["confirm"]?["fields"]?.array)
        #expect(fields.map(\.serialized) == [#"{"label":"Recipe","value":"Mine","raw":"rcp_lemon_orzo"}"#, #"{"label":"Send to","value":"sam@example.com"}"#])
    }

    /// A catalog `Badge` is Ouro HX's ``OuroBadge``, solid in its tone, so an agent's badge and an app's are one
    /// component, and its words are raised to read on the fill as every component's are.
    @Test(arguments: [("success", OuroTone.success), ("warning", .warning), ("danger", .destructive), ("info", .primary), ("neutral", .secondary), ("", .secondary)])
    func aCatalogBadgeIsOuroBadge(tone: String, expected: OuroTone) {
        let badge = A2UIMetrics.badge(text: "Vegan", tone: tone)
        #expect(badge.text == "Vegan")
        #expect(badge.tone == expected)
        #expect(badge.variant == .solid)
        #expect(badge.systemImage == nil)
    }
}

extension A2UINode {
    var flattened: [A2UINode] { [self] + children.flatMap(\.flattened) }
}
