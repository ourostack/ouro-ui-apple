import Foundation
@testable import OuroA2UI
@testable import OuroHX
import OuroHXTesting
import SwiftUI
import Synchronization
import Testing

/// Ouro HX's accessible-name rule (core's `name.well-formed`) on composed UI, beyond core's three conformance cases
/// (`invalid-names.json`, `invalid-bound-names.json`, `invalid-update-unnamed-field.json`): a catalog's labels, the words
/// an `@label` must include for each kind of node, and a bound name in a template. Each expectation is what core's own
/// `loadCatalog`, `validateTree` and `validateMessages` (ouro-ui-core db2eadf) give for the same input. The surface then
/// draws each control with the name the tree gives it, so Ouro HX's own check of a control's name (`OuroAccessibleName`)
/// agrees with the tree's.
@Suite struct ComposedNameTests {
    static var recipe: A2UIJSON { get throws { try ConformanceTests.load("recipe.catalog.json") } }
    static var hx: A2UIJSON { get throws { try ConformanceTests.load("catalog.json") } }
    static let actions = "/metadata/extensions/bot_ouroboros_hx/actions"

    static func loading(_ catalog: A2UIJSON) -> String {
        do { _ = try A2UICatalog(json: catalog); return "loads" } catch { return "\(error)" }
    }

    @Test func aCatalogRefusesAnActionOrFieldLabelThatIsNoName() throws {
        let id = "catalog https://ui.ouroboros.bot/a2ui/v1/apps/recipe/catalog.json"
        let symbol = A2UI.set(try Self.recipe, "\(Self.actions)/share_recipe/label", .string("↗"))
        #expect(Self.loading(symbol) == #"\#(id): share_recipe's label holds no letter or number, so a screen reader reads out symbols and a person using voice control has nothing to say. Fix: words, such as "Close" for ×."#)
        let unnamed = A2UI.set(try Self.recipe, "\(Self.actions)/share_recipe/input/with/label", .string(""))
        let empty = "\(id): share_recipe's input with's label is empty, so a screen reader says only what kind of thing it is. Fix: the words a person sees on it, or a few words saying what it does."
        #expect(Self.loading(unnamed) == empty)
        #expect(Self.loading(A2UI.set(unnamed, "/components/Marquee", .object([:]))) == empty, "the labels are checked before the components, as core checks them")
        let missing = A2UI.set(try Self.recipe, "\(Self.actions)/get_recipe/label", .null)
        #expect(Self.loading(missing) == "\(id): get_recipe's label is empty, so a screen reader says only what kind of thing it is. Fix: the words a person sees on it, or a few words saying what it does.")
        #expect(Self.loading(try Self.recipe) == "loads")
    }

    @Test func anAtLabelIncludesTheWordsItsNodeShowsAndAPictureOrChoiceIsNamed() throws {
        let tree = try A2UIJSON.parse(#"""
            {"id":"root","component":"Card","props":{},"children":[
              {"id":"title","component":"Heading","props":{"text":"Lemon orzo","level":1,"@label":"Recipe"},"children":[]},
              {"id":"total","component":"Text","props":{"text":"Total: 4 servings","tone":"default","@label":"Total"},"children":[]},
              {"id":"star","component":"Badge","props":{"text":"★","tone":"neutral"},"children":[]},
              {"id":"photo","component":"Image","props":{"url":"https://example.com/a.jpg","description":""},"children":[]},
              {"id":"oven","component":"Select","props":{"label":"Oven","value":"/oven","options":["Fan","Grill\nTop","Bake (conventional)"]},"children":[]},
              {"id":"note","component":"Alert","props":{"title":"Heads up","text":"The oven is hot.","tone":"info","@label":"Oven"},"children":[]}
            ]}
            """#)
        let problems = ComposedTree.validate(tree, catalog: try A2UICatalog(json: Self.hx))
        #expect(A2UIJSON.array(problems.map(\.json)).serialized == #"""
            [{"path":"/children/0/props/@label","message":"@label leaves out \"Lemon orzo\", the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start."},{"path":"/children/1/props/@label","message":"@label leaves out \"Total: 4 servings\", the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start."},{"path":"/children/3/props/description","message":"description is empty, so a screen reader says only what kind of thing it is. Fix: the words a person sees on it, or a few words saying what it does."},{"path":"/children/4/props/options/1","message":"option 2 breaks the line or holds a tab or another control character. Fix: one line of plain words."},{"path":"/children/5/props/@label","message":"@label leaves out \"Heads up\", the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start."}]
            """#)
    }

    @Test func aNameBoundInATemplatePointsAtTheTemplateInTheStream() throws {
        let hx = try Self.hx
        let stream = try A2UIJSON.parse(#"""
            [{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"https://ui.ouroboros.bot/a2ui/v1/catalog.json","dataModel":{"items":[{"name":"Eggs"},{"name":"·"}]},"components":[
              {"id":"root","component":"Card","children":["list","save"]},
              {"id":"list","component":"Stack","children":{"path":"/items","componentId":"pick"}},
              {"id":"pick","component":"Checkbox","label":{"@path":"name"},"value":{"@path":"done"}},
              {"id":"save","component":"Text","text":"Saved","@accessibility":{"label":"Saved at 9fceb02"}}
            ]}}]
            """#)
        let problems = A2UI.validate(stream, catalog: try A2UICatalog(json: hx))
        #expect(A2UIJSON.array(problems.map(\.json)).serialized == #"""
            [{"code":"VALIDATION_FAILED","surfaceId":"s","path":"/0/createSurface/components/2/label","message":"label holds no letter or number, so a screen reader reads out symbols and a person using voice control has nothing to say. Fix: words, such as \"Close\" for ×."},{"code":"VALIDATION_FAILED","surfaceId":"s","path":"/0/createSurface/components/3/@accessibility/label","message":"@label holds a hex id, \"9fceb02\", which no person can read or say (standard/hx/machine-ids.md). Fix: the thing's name, a title or plain words; keep the id in code."}]
            """#)
    }

    /// What Ouro HX's checks said while a surface drew, heard in place of their assertions.
    @MainActor static func heard(drawing node: ComposedNode) -> [String] {
        let said = Mutex<[String]>([])
        OuroAccessibleName.$heard.withValue({ line in said.withLock { $0.append(line) } }) {
            _ = OuroSnapshot.render(ComposedSurface(node, onPress: { _ in }, onHandoff: { _, _ in }), size: CGSize(width: 390, height: 600))
        }
        return said.withLock { $0 }
    }

    /// A control an `@label` names, whose own label shows only a symbol, passes the tree's check and draws without a
    /// fault from the control's; a tree no catalog checked that names a checkbox without the words it shows draws one.
    @MainActor @Test func aControlDrawsWithTheNameItsTreeGivesIt() throws {
        let named = try A2UIJSON.parse(#"""
            {"id":"root","component":"Card","props":{},"children":[
              {"id":"find","component":"TextField","props":{"label":"🔍","value":"/q","@label":"Search recipes"},"children":[]},
              {"id":"veg","component":"Checkbox","props":{"label":"🌱","value":"/veg","@label":"Vegetarian"},"children":[]},
              {"id":"oven","component":"Select","props":{"label":"♨","value":"/oven","options":["Fan","Grill"],"@label":"Oven"},"children":[]}
            ]}
            """#)
        let tree = try ComposedTree(tree: named, catalog: A2UICatalog(json: Self.hx))
        #expect(Self.heard(drawing: tree.root) == [])
        let unchecked = try A2UINode(json: A2UIJSON.parse(#"""
            {"id":"veg","component":"Checkbox","props":{"label":"Make it vegetarian","value":"/veg","@label":"Vegan"},"children":[]}
            """#))
        #expect(Self.heard(drawing: unchecked) == [
            #"OuroCheckbox's name "Vegan" leaves out "Make it vegetarian", the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start."#,
        ])
    }
}
