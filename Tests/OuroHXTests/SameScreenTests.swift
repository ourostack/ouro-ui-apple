import Foundation
@testable import OuroHXTesting
import Testing

/// Ouro HX's same-screen rule (ouro-ui-core's `standard/hx/same-screen.md`): `OuroSameScreen`, the Swift port of core's
/// comparison (`src/same-screen.mts`), passes every case in core's `same-screen.cases.json`, vendored in `Specs/` and
/// pinned by hash in `core-provenance.json`, and says what differs, and what is wrong with a journey or a reading, in
/// core's words. Ported from core's `test/same-screen.test.mts` at 65555f6. The gallery's
/// `testTheListJourneyReadsAsWebDoes` runs the list journey and reads it.
@Suite struct SameScreenTests {
    static let files = ["Tests/OuroHXTests/Specs/same-screen.cases.json", "Sources/OuroHXTesting/Resources/Journeys/list.journey.json", "Sources/OuroHXTesting/Resources/Journeys/list.web.json"]
    /// The cases say what the Swift does, and the journey's files are what it reads: a core release can change the two together.
    static var together: Bool { CoreRelease.apart(files) == nil }

    typealias JSON = OuroSameScreen.JSON
    typealias Node = OuroSameScreen.Node
    typealias Box = OuroSameScreen.Box
    typealias Steps = OuroSameScreen.Steps
    typealias Difference = OuroSameScreen.Difference

    static let url = Bundle.module.url(forResource: "Specs", withExtension: nil)!.appending(path: "same-screen.cases.json")

    /// One of core's cases: two readings, what allows their differences, and what the comparison gives.
    struct Case {
        var why: String
        var web: Steps
        var native: Steps
        var allow: OuroSameScreen.Allowances?
        var today: String?
        var differences: [Difference]
        var unused: [OuroSameScreen.AllowanceRef]?

        init(_ json: JSON) throws {
            why = json["why"]?.string ?? ""
            web = try Steps(json: json["web"] ?? [:])
            native = try Steps(json: json["native"] ?? [:])
            allow = try json["allow"].map(OuroSameScreen.Allowances.init(json:))
            today = json["today"]?.string
            differences = try (json["differences"]?.array ?? []).map(Difference.init(json:))
            unused = try json["unused"]?.array.map { try $0.map(OuroSameScreen.AllowanceRef.init(json:)) }
        }
    }

    static func vector() throws -> JSON { try JSON.parse(Data(contentsOf: url)) }
    static func cases() throws -> [Case] { try (vector()["cases"]?.array ?? []).map(Case.init) }
    static func list() throws -> JSON { try OuroSameScreen.journeyFile(named: "list") }

    static func at(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Box { Box(x: x, y: y, width: width, height: height) }
    static func changed(_ node: Node, _ change: (inout Node) -> Void) -> Node {
        var node = node
        change(&node)
        return node
    }

    static let heading = Node(role: "heading", name: "Recipes", box: at(16, 16, 132, 34))
    static let newRecipe = Node(role: "button", name: "New recipe", focus: 1, box: at(262, 14, 112, 40))
    static let ribs = Node(role: "button", name: "Braised short ribs", focus: 2, box: at(16, 98, 358, 64))
    static let orzo = Node(role: "button", name: "Lemon orzo", focus: 3, box: at(16, 162, 358, 64))
    static let week = Node(role: "group", name: "This week", box: at(16, 74, 358, 216))

    static func reading(_ platform: String, _ steps: Steps) throws -> OuroSameScreen.Reading {
        OuroSameScreen.Reading(journey: "list", version: try list()["version"]?.string ?? "", platform: platform, screen: .init(width: 390, height: 600), steps: steps)
    }

    /// A journey with these steps and allowances, for checking a case's readings and allowances.
    static func journeyOf(_ steps: [String], apple: JSON = ["conventions": [], "gaps": []]) throws -> JSON {
        let list = try list()
        return [
            "name": "list", "version": list["version"] ?? .null, "summary": "A person opens a list of recipes.", "screen": list["screen"] ?? .null,
            "steps": .array(steps.enumerated().map { i, id in i > 0 ? ["id": .string(id), "key": "Tab", "person": "The focus ring moves."] : ["id": .string(id), "person": "The list."] }),
            "platforms": ["apple": apple],
        ]
    }

    /// A reading of the list journey shaped like a kit's: every step, with the new row and the focus ring where the
    /// journey's steps put them. These tests write it by hand; web and Apple write theirs by running the journey.
    static func listReading(_ platform: String) throws -> JSON {
        func screen(_ added: Bool, _ focused: String? = nil) -> JSON {
            let rows = ["Braised short ribs", "Lemon orzo", "Miso soup"] + (added ? ["Untitled recipe"] : [])
            func button(_ name: String, focus: Int, box: Box) -> JSON {
                changed(Node(role: "button", name: name, focus: focus, box: box)) { if name == focused { $0.states = ["focused"] } }.json
            }
            return .array([heading.json, button("New recipe", focus: 1, box: at(262, 14, 112, 40)), Node(role: "group", name: "This week", box: at(16, 74, 358, 24 + 64 * Double(rows.count))).json]
                + rows.enumerated().map { i, name in button(name, focus: i + 2, box: at(16, 98 + 64 * Double(i), 358, 64)) })
        }
        let steps: JSON = [
            "open": screen(false), "tab-to-new-recipe": screen(false, "New recipe"), "add-a-recipe": screen(true, "New recipe"),
            "tab-to-first-recipe": screen(true, "Braised short ribs"), "tab-to-second-recipe": screen(true, "Lemon orzo"), "back-to-first-recipe": screen(true, "Braised short ribs"),
        ]
        return ["journey": "list", "version": try list()["version"] ?? .null, "platform": .string(platform), "screen": ["width": 390, "height": 600], "steps": steps]
    }

    @Test func everyCaseGivesItsDifferencesAndItsUnusedAllowances() throws {
        let cases = try Self.cases()
        #expect(cases.count >= 30)
        for c in cases {
            let verdict = OuroSameScreen.compareScreens(c.web, c.native, allow: c.allow ?? .none, today: c.today ?? OuroSameScreen.utcToday())
            #expect(verdict == OuroSameScreen.Verdict(differences: c.differences, unused: c.unused ?? []), Comment(rawValue: c.why))
        }
    }

    @Test func theCasesAreAVectorAKitCanPort() throws {
        let vector = try Self.vector()
        #expect(vector["version"]?.string?.wholeMatch(of: /\d+\.\d+\.\d+/) != nil)
        #expect(vector.keys == ["version", "tolerance", "cases"])
        #expect(vector["tolerance"]?.number == OuroSameScreen.boxTolerance)
        for raw in vector["cases"]?.array ?? [] {
            let why = raw["why"]?.string ?? ""
            #expect(raw.keys.filter { !["why", "web", "native", "allow", "today", "differences", "unused"].contains($0) } == [], Comment(rawValue: why))
            #expect(why.trimmingCharacters(in: .whitespaces).hasSuffix("."), "\(why): say why in a sentence")
            #expect((raw["today"] != nil) == (raw["allow"] != nil), "\(why): a case with allowances says what day it is, and only such a case")
            #expect((raw["unused"] != nil) == (raw["allow"] != nil), "\(why): a case with allowances lists the unused ones, and only such a case")
            var steps: [String] = []
            for id in (raw["web"]?.keys ?? []) + (raw["native"]?.keys ?? []) where !steps.contains(id) { steps.append(id) }
            #expect(OuroSameScreen.journeyProblems(try Self.journeyOf(steps, apple: raw["allow"] ?? ["conventions": [], "gaps": []])) == [], Comment(rawValue: why))
            for (platform, nodes) in [("web", raw["web"] ?? [:]), ("apple", raw["native"] ?? [:])] {
                let journey = try OuroSameScreen.Journey(json: try Self.journeyOf(nodes.keys))
                let reading: JSON = ["journey": "list", "version": .string(journey.version), "platform": .string(platform), "screen": ["width": 390, "height": 600], "steps": nodes]
                #expect(OuroSameScreen.readingProblems(journey, reading) == [], Comment(rawValue: why))
            }
        }
        let cases = try Self.cases()
        let all = cases.flatMap(\.differences)
        for field in OuroSameScreen.Field.allCases { #expect(all.contains { $0.field == field }, "no case shows \(field.rawValue)") }
        #expect(cases.contains { $0.differences.isEmpty }, "a case where nothing differs")
        #expect(all.contains { if case .convention = $0.allowedBy { true } else { false } }, "a difference a convention allows")
        #expect(all.contains { if case .gap = $0.allowedBy { true } else { false } }, "a difference a gap allows")
        #expect(all.contains { $0.endedGap != nil }, "a difference whose gap has ended")
        #expect(cases.contains { $0.unused?.contains { if case .convention = $0 { true } else { false } } == true }, "an unused convention")
        #expect(cases.contains { $0.unused?.contains { if case .gap = $0 { true } else { false } } == true }, "an unused gap")
        for edge in OuroSameScreen.Edge.allCases { #expect(all.contains { $0.edges?.contains(edge) == true }, "no case moves the \(edge.rawValue) edge") }
    }

    @Test func nodesPairByMeaningFirstWhereverTheyAreThenByPlace() {
        func pairs(_ web: [Node], _ native: [Node]) -> [[Int]] { OuroSameScreen.pairNodes(web, native).map { [$0.web, $0.native] } }
        let save = Node(role: "button", name: "Save", box: Self.at(0, 0, 100, 40))
        #expect(pairs([save], [Self.changed(save) { $0.box = Self.at(300, 500, 100, 40) }]) == [[0, 0]])
        // Touching isn't sharing a place.
        #expect(pairs([save], [Self.changed(save) { $0.name = "Keep"; $0.box = Self.at(100, 0, 100, 40) }]) == [])
        // Of two equal places, the first.
        #expect(pairs([save], [Self.changed(save) { $0.name = "Keep" }, Self.changed(save) { $0.name = "Store" }]) == [[0, 0]])
        #expect(pairs([save], [Self.changed(save) { $0.name = "Keep" }, Self.changed(save) { $0.role = "text" }]) == [[0, 1]])
        let saveAs = Self.changed(save) { $0.name = "Save as" }
        #expect(pairs([save, saveAs], [saveAs, save]) == [[0, 1], [1, 0]], "a node paired by meaning isn't paired again by place")
    }

    @Test func aBoxDiffersOnlyWhereAnEdgeIsMoreThanTheTolerancePlusAHundredthFromWebs() {
        #expect(OuroSameScreen.boxTolerance == 2)
        #expect(OuroSameScreen.Edge.allCases.map(\.rawValue) == ["left", "top", "right", "bottom"])
        let box = Self.at(10, 10, 100, 40)
        #expect(OuroSameScreen.farEdges(box, Self.at(12, 8, 100, 40)) == [])
        #expect(OuroSameScreen.farEdges(box, Self.at(12.005, 10, 100, 40)) == [])
        #expect(OuroSameScreen.farEdges(box, Self.at(12.02, 10, 100, 40)) == [.left, .right])
        #expect(OuroSameScreen.farEdges(box, Self.at(10, 10, 100, 43)) == [.bottom])
        #expect(OuroSameScreen.farEdges(box, Self.at(4, 4, 112, 52)) == [.left, .top, .right, .bottom])
    }

    @Test func eachDifferenceReadsAsASentenceNamingTheNodeAsWebReadsIt() throws {
        func say(_ web: Steps, _ native: Steps) throws -> [String] {
            let w = try Self.reading("web", web), n = try Self.reading("apple", native)
            return OuroSameScreen.screenDifferences(web, native).map { OuroSameScreen.describeDifference($0, web: w, native: n) }
        }
        let heading = Self.heading, newRecipe = Self.newRecipe, ribs = Self.ribs, orzo = Self.orzo, week = Self.week
        #expect(try say(["open": [heading], "tab-to-new-recipe": [heading]], ["open": [heading]]) == ["Apple has no reading of step \"tab-to-new-recipe\", which web read."])
        #expect(try say(["open": [heading]], ["open": [heading], "tab-to-new-recipe": [heading]]) == ["Apple read a step \"tab-to-new-recipe\", which web didn't."])
        #expect(try say(["open": [heading, newRecipe]], ["open": [heading]]) == ["In step \"open\", Apple has no button \"New recipe\", which web has, 112 × 40 at (262, 14)."])
        #expect(try say(["open": [heading]], ["open": [heading, Node(role: "image", name: "Recipes", box: Self.at(0, 0, 390, 60.5))]]) == ["In step \"open\", Apple has an image \"Recipes\", 390 × 60.5 at (0, 0), which web doesn't have."])
        #expect(try say(["open": [ribs]], ["open": [Self.changed(ribs) { $0.role = "listitem" }]]) == ["In step \"open\", the button \"Braised short ribs\" is a listitem on Apple."])
        #expect(try say(["open": [newRecipe]], ["open": [Self.changed(newRecipe) { $0.name = "Add recipe" }]]) == ["In step \"open\", the button \"New recipe\" is named \"Add recipe\" on Apple."])
        #expect(try say(["open": [Self.changed(newRecipe) { $0.states = ["focused", "busy"] }]], ["open": [newRecipe]]) == ["In step \"open\", the button \"New recipe\" reports [busy, focused] on web and [] on Apple."])
        let search = Node(role: "textbox", name: "Search recipes", value: "orzo", focus: 1, box: Self.at(16, 60, 358, 40))
        #expect(try say(["open": [search]], ["open": [Self.changed(search) { $0.value = "Orzo" }]]) == ["In step \"open\", the textbox \"Search recipes\" holds \"orzo\" on web and \"Orzo\" on Apple."])
        #expect(try say(["open": [search]], ["open": [Self.changed(search) { $0.value = "" }]]) == ["In step \"open\", the textbox \"Search recipes\" holds \"orzo\" on web and nothing on Apple."])
        #expect(try say(["open": [heading]], ["open": [Self.changed(heading) { $0.box = Self.at(16, 16, 141.333, 34) }]]) == ["In step \"open\", the heading \"Recipes\" is 132 × 34 at (16, 16) on web and 141.33 × 34 at (16, 16) on Apple, so its right edge is more than 2 points from web's."])
        #expect(try say(["open": [heading]], ["open": [Self.changed(heading) { $0.box = Self.at(10, 26, 132, 34) }]]) == ["In step \"open\", the heading \"Recipes\" is 132 × 34 at (16, 16) on web and 132 × 34 at (10, 26) on Apple, so its left, top, right and bottom edges are more than 2 points from web's."])
        let count = Node(role: "text", name: "3 recipes", box: Self.at(16, 52, 80, 18))
        #expect(try say(["open": [heading, count, week]], ["open": [count, heading, week]]) == [
            "In step \"open\", the heading \"Recipes\" comes first on web and after the text \"3 recipes\" on Apple.",
            "In step \"open\", the text \"3 recipes\" comes after the heading \"Recipes\" on web and first on Apple.",
            "In step \"open\", the group \"This week\" comes after the text \"3 recipes\" on web and after the heading \"Recipes\" on Apple.",
        ])
        #expect(try say(["open": [newRecipe, ribs]], ["open": [Self.changed(newRecipe) { $0.focus = nil }, Self.changed(ribs) { $0.focus = 1 }]]) == ["In step \"open\", the button \"New recipe\" is number 1 in web's focus order, and can't take focus on Apple."])
        #expect(try say(["open": [week, newRecipe]], ["open": [Self.changed(week) { $0.focus = 1 }, Self.changed(newRecipe) { $0.focus = 2 }]]) == ["In step \"open\", the group \"This week\" can't take focus on web, and is number 1 in Apple's focus order."])
        #expect(try say(["open": [newRecipe, ribs, orzo]], ["open": [newRecipe, Self.changed(ribs) { $0.focus = 3 }, Self.changed(orzo) { $0.focus = 2 }]]) == [
            "In step \"open\", the button \"Braised short ribs\" comes after the button \"New recipe\" in web's focus order and after the button \"Lemon orzo\" in Apple's.",
            "In step \"open\", the button \"Lemon orzo\" comes after the button \"Braised short ribs\" in web's focus order and after the button \"New recipe\" in Apple's.",
        ])
    }

    @Test func sameScreenProblemsSaysEachDifferenceNothingAllowsWithItsFixAndNamesAGapThatHasEnded() throws {
        let web = try Self.reading("web", ["open": [Self.heading, Self.newRecipe]])
        let apple = try Self.reading("apple", ["open": [Self.changed(Self.heading) { $0.box = Self.at(16, 16, 141, 34) }, Self.changed(Self.newRecipe) { $0.name = "Add recipe" }]])
        let fix = "Fix: make Apple read as web does, or write the difference down in the journey's platforms.apple, as a convention with why or a gap with its issue and last day."
        #expect(OuroSameScreen.sameScreenProblems(web: web, native: web) == [])
        #expect(OuroSameScreen.sameScreenProblems(web: web, native: apple) == [
            "In step \"open\", the heading \"Recipes\" is 132 × 34 at (16, 16) on web and 141 × 34 at (16, 16) on Apple, so its right edge is more than 2 points from web's. \(fix)",
            "In step \"open\", the button \"New recipe\" is named \"Add recipe\" on Apple. \(fix)",
        ])
        let allow = OuroSameScreen.Allowances(
            conventions: [.init(node: .init(role: "heading"), field: .box, edges: [.right], why: "The native kit sets headings in another font, so a heading's line ends in a different place.")],
            gaps: [.init(node: .init(name: "New recipe"), field: .name, why: "This test's Apple reading still says Add recipe.", until: "2027-01-31", issue: "https://example.com/issues/1")]
        )
        #expect(OuroSameScreen.sameScreenProblems(web: web, native: apple, allow: allow, today: "2027-01-31") == [])
        #expect(OuroSameScreen.sameScreenProblems(web: web, native: apple, allow: allow, today: "2027-02-01") == ["In step \"open\", the button \"New recipe\" is named \"Add recipe\" on Apple. The gap that allowed it ended on 2027-01-31 (https://example.com/issues/1). \(fix)"])
        #expect(OuroSameScreen.sameScreenProblems(web: web, native: try Self.reading("windows", ["open": [Self.heading]])) == ["In step \"open\", Windows has no button \"New recipe\", which web has, 112 × 40 at (262, 14). Fix: make Windows read as web does, or write the difference down in the journey's platforms.windows, as a convention with why or a gap with its issue and last day."])
        #expect(OuroSameScreen.sameScreenProblems(web: web, native: try Self.reading("android", [:])) == ["Android has no reading of step \"open\", which web read. Fix: read the screen after every step of the journey, on both."])
    }

    @Test(.enabled(if: SameScreenTests.together, "core's same-screen cases and its list journey wait at different core releases")) func journeyProblemsAcceptsTheListJourneyAndSaysWhatIsWrongWithAMalformedOneAndHowToFixIt() throws {
        let list = try Self.list()
        #expect(OuroSameScreen.journeyProblems(list) == [])
        #expect(list["name"]?.string == "list")
        func broken(_ change: (inout JSON) -> Void) -> [String] {
            var j = list
            change(&j)
            return OuroSameScreen.journeyProblems(j)
        }
        let keys = OuroSameScreen.keys.joined(separator: ", "), roles = OuroSameScreen.roles.joined(separator: ", ")
        #expect(OuroSameScreen.journeyProblems([]) == ["The journey isn't a JSON object. Fix: write { name, version, summary, screen, steps, platforms }."])
        #expect(broken { $0["name"] = "List" } == ["The journey's name is \"List\". Fix: lowercase words joined by hyphens, such as \"list\"."])
        #expect(broken { $0["version"] = "1" } == ["The journey's version is \"1\". Fix: semver, such as \"1.0.0\"."])
        #expect(broken { $0["screen"]?["content"] = [] } == ["The journey's screen holds nothing. Fix: list its components in screen.content, top to bottom."])
        #expect(broken { $0["screen"]?["content"]?[0]?["slots"]?["actions"]?[0]?["colour"] = "red" } == ["screen.content[0].slots.actions[0] has \"colour\", which a component doesn't. Fix: remove it."])
        #expect(broken { $0["steps"]?[0]?["key"] = "Tab" } == ["steps[0] opens the screen, so it presses nothing. Fix: move the key or the press to a step of its own."])
        #expect(broken { $0["steps"]?[1]?["key"] = nil } == ["steps[1] does nothing. Fix: give it one key or one press."])
        #expect(broken { $0["steps"]?[1]?["press"] = ["role": "button", "name": "New recipe"] } == ["steps[1] presses a key and a node. Fix: give it one key or one press."])
        #expect(broken { $0["steps"]?[1]?["key"] = "Return" } == ["steps[1]'s key is \"Return\". Fix: one of \(keys)."])
        // Without the allowances, which can name the step that lost its id.
        #expect(broken { $0["steps"]?[2]?["id"] = "open"; $0["platforms"]?["apple"] = ["conventions": [], "gaps": []] } == ["steps[2]'s id \"open\" is used twice. Fix: give each step its own id."])
        #expect(broken { $0["steps"]?[2]?["person"] = "" } == ["steps[2] doesn't say what a person sees. Fix: say it in a sentence."])
        #expect(broken { $0["platforms"]?["web"] = ["conventions": [], "gaps": []] } == ["platforms.web isn't a native platform. Fix: one of apple, windows, android; web is what each is compared with."])
        #expect(broken { $0["platforms"]?["apple"]?["conventions"] = [["field": "box", "why": "Fonts.", "until": "2027-01-31"]] } == ["platforms.apple.conventions[0] is a convention with until. Fix: a convention is meant and has no end; make it a gap if it's owed a fix."])
        #expect(broken { $0["platforms"]?["apple"]?["conventions"] = [["field": "step", "why": "Fonts."]] } == ["platforms.apple.conventions[0]'s field is \"step\". Fix: one of node, role, name, states, value, focus, order, box."])
        #expect(broken { $0["platforms"]?["apple"]?["conventions"] = [["field": "name", "edges": ["right"], "why": "Fonts."]] } == ["platforms.apple.conventions[0]'s edges are [\"right\"]. Fix: only a box allowance lists edges, each of left, top, right, bottom once."])
        #expect(broken { $0["platforms"]?["apple"]?["conventions"] = [["step": "close", "node": ["role": "row"], "field": "box", "why": "fonts"]] } == [
            "platforms.apple.conventions[0]'s step \"close\" isn't one of the journey's. Fix: name a step's id, or leave step out for every step.",
            "platforms.apple.conventions[0]'s node role \"row\" isn't a role. Fix: one of \(roles).",
            "platforms.apple.conventions[0] doesn't say why. Fix: say why in a sentence.",
        ])
        #expect(broken { $0["platforms"]?["apple"]?["gaps"] = [["field": "box", "why": "Apple's fonts are off.", "until": "2027-02-30", "issue": "ouro-ui-apple#1"]] } == [
            "platforms.apple.gaps[0] has no last day. Fix: give until as yyyy-mm-dd, the last day it allows the difference.",
            "platforms.apple.gaps[0] names no issue. Fix: link the issue that tracks its fix, as an https URL.",
        ])
    }

    @Test(.enabled(if: SameScreenTests.together, "core's same-screen cases and its list journey wait at different core releases")) func readingProblemsSaysWhatIsWrongWithAKitsReadingAndHowToFixIt() throws {
        let list = try OuroSameScreen.Journey(json: try Self.list())
        let good = try Self.listReading("apple")
        #expect(OuroSameScreen.readingProblems(list, good) == [])
        #expect(OuroSameScreen.readingProblems(list, try Self.listReading("web")) == [])
        func broken(_ change: (inout JSON) -> Void) -> [String] {
            var r = good
            change(&r)
            return OuroSameScreen.readingProblems(list, r)
        }
        let roles = OuroSameScreen.roles.joined(separator: ", "), states = OuroSameScreen.states.joined(separator: ", ")
        #expect(OuroSameScreen.readingProblems(list, "apple") == ["The reading isn't a JSON object. Fix: write { journey, version, platform, screen, steps }."])
        #expect(broken { $0["journey"] = "settings" } == ["The reading is of the journey \"settings\", not \"list\". Fix: compare readings of one journey."])
        #expect(broken { $0["version"] = "0.9.0" } == ["The reading ran version \"0.9.0\" of the journey, which is now \(list.version). Fix: run the journey again and write its reading."])
        #expect(broken { $0["platform"] = "ios" } == ["The reading's platform is \"ios\". Fix: one of web, apple, windows, android."])
        #expect(broken { $0["screen"] = ["width": 393, "height": 600] } == ["The reading's screen is 393 × 600, and the journey's is 390 × 600. Fix: lay the screen out at the journey's size."])
        #expect(broken { $0["screen"] = ["width": 391.5, "height": 600] } == [])
        #expect(broken { $0["steps"]?["add-a-recipe"] = nil } == ["The reading's steps are open, tab-to-new-recipe, tab-to-first-recipe, tab-to-second-recipe, back-to-first-recipe, and the journey's are open, tab-to-new-recipe, add-a-recipe, tab-to-first-recipe, tab-to-second-recipe, back-to-first-recipe. Fix: read the screen after every step, in the journey's order, keyed by the step's id."])
        #expect(broken { $0["steps"]?["open"]?[0]?["children"] = [] } == ["Step \"open\", node 0 has children. Fix: a reading is flat; list each node after the one before it in reading order."])
        #expect(broken { $0["steps"]?["open"]?[0]?["role"] = "header" } == ["Step \"open\", node 0's role is \"header\". Fix: map the platform's role to one of \(roles)."])
        #expect(broken { $0["steps"]?["open"]?[1]?["states"] = ["pressed"] } == ["Step \"open\", node 1's states are [\"pressed\"]. Fix: list each that holds once, from \(states)."])
        #expect(broken { $0["steps"]?["open"]?[1]?["box"] = ["x": 262, "y": 14, "width": -1, "height": 40] } == ["Step \"open\", node 1's box isn't { x, y, width, height }. Fix: give its frame in points from the screen's top-left corner, with no negative size."])
        #expect(broken { $0["steps"]?["open"]?[1]?["focus"] = 0 } == [
            "Step \"open\", node 1's focus is 0. Fix: its place in the focus order, from 1, or no focus when Tab can't reach it.",
            "Step \"open\"'s focus order is [0, 2, 3, 4]. Fix: number the stops Tab reaches 1, 2, 3 and on, each once.",
        ])
        #expect(broken { $0["steps"]?["open"]?[3]?["focus"] = 3 } == ["Step \"open\"'s focus order is [1, 3, 3, 4]. Fix: number the stops Tab reaches 1, 2, 3 and on, each once."])
        #expect(broken { $0["steps"]?["open"]?[0]?["states"] = ["focused"] } == [])
        #expect(broken { $0["steps"]?["tab-to-new-recipe"]?[0]?["states"] = ["focused"] } == ["Step \"tab-to-new-recipe\" has more than one focused node. Fix: mark only the node that has keyboard focus."])
    }

    /// Not in core's tests: the JSON a reading is written as, which keeps its keys in order as JavaScript does and
    /// writes what `JSON.stringify` writes, so core's command reads Apple's reading as it reads web's.
    @Test(.enabled(if: SameScreenTests.together, "core's same-screen cases and its list journey wait at different core releases")) func aReadingIsWrittenAsJavaScriptWritesItAndReadsBackTheSame() throws {
        let read = try JSON.parse(#"{"b": 1, "a": [true, null, "x\"y"], "b": 2.5, "c": {"é🍳": -0.25e1}}"#)
        #expect(read.keys == ["b", "a", "c"], "a duplicate key keeps its first place")
        #expect(read["b"] == 2.5, "and its last value")
        #expect(read.text() == #"{"b":2.5,"a":[true,null,"x\"y"],"c":{"é🍳":-2.5}}"#)
        #expect(JSON.array([16, 244.66666666666666, 0.1]).text() == "[16,244.66666666666666,0.1]")
        #expect(JSON.object([]).text(indent: 2) == "{}")
        #expect((["a": [1, 2], "b": [:]] as JSON).text(indent: 2) == "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {}\n}")
        for bad in ["", "{", "[1,]", "{\"a\" 1}", "01", "1 2", "\"\u{01}\""] {
            #expect(throws: OuroSameScreen.Unreadable.self, "\(bad.debugDescription) isn't JSON") { try JSON.parse(bad) }
        }
        let reading = try OuroSameScreen.Reading(json: try Self.listReading("apple"))
        #expect(reading.steps.ids == ["open", "tab-to-new-recipe", "add-a-recipe", "tab-to-first-recipe", "tab-to-second-recipe", "back-to-first-recipe"])
        #expect(try OuroSameScreen.Reading(json: try JSON.parse(reading.json.text(indent: 2))) == reading)
        #expect(reading.json == (try Self.listReading("apple")))
    }
}
