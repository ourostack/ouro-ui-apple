@testable import OuroHX
import SwiftUI
import Synchronization
import Testing

/// Core claim `name.well-formed` in Ouro HX's components (ouro-ui-core standard/hx/accessible-names.md, "Kits"): every
/// control checks each name a screen reader speaks for it, a picture's and an option's too, where it is built, and in
/// a debug build a name that breaks the rule fails an assertion that says whose name it is, what is wrong and how to fix
/// it. The names the components give their own controls pass, and a button that shows no words can't be built without
/// one (``OuroButton/init(name:tone:variant:size:shape:fullWidth:role:loading:loadingLabel:haptic:action:label:)``).
@MainActor @Suite struct ComponentNameTests {
    /// What the checks said while `build` ran, heard in place of their assertions (``OuroAccessibleName/heard``).
    func heard(_ build: () -> Void) -> [String] {
        let said = Said()
        OuroAccessibleName.$heard.withValue({ line in said.lines.withLock { $0.append(line) } }, operation: build)
        return said.lines.withLock { $0 }
    }

    final class Said: Sendable { let lines = Mutex<[String]>([]) }

    struct Dish: Identifiable { let id: Int }

    @Test func everyControlChecksItsNamesWhereItIsBuilt() {
        let said = heard {
            _ = OuroButton("×") {}
            _ = OuroButton("↗", systemImage: "square.and.arrow.up") {}
            _ = OuroButton(name: "", action: {}) { Image(systemName: "xmark") }
            _ = OuroBanner("Saved", dismissLabel: "×", onDismiss: {})
            _ = OuroDialog("", content: { EmptyView() }, actions: { EmptyView() })
            _ = OuroDialog("Rename", onClose: {}, closeLabel: "×", content: { EmptyView() }, actions: { EmptyView() })
            _ = OuroConfirmDialog("Delete Lunch plans?", confirmLabel: "🗑", onCancel: {}, onConfirm: {})
            _ = Text("Recipe").ouroSheet(isPresented: .constant(false), title: "Edit", closeLabel: "×") { EmptyView() }
            _ = OuroToastAction("↩") {}
            _ = Text("Recipe").ouroToaster(closeLabel: "×")
            _ = OuroSegment("·", value: 1)
            _ = OuroSegmentedControl("", selection: .constant(1), items: [OuroSegment("Fan", value: 1)])
            _ = OuroCheckbox("✓", isOn: .constant(true))
            _ = OuroField("Name\n(full)") { EmptyView() }
            _ = OuroSwitch("…", isOn: .constant(true))
            _ = OuroTextField("Order 3f2504e0-4f89-11d3-9a0c-0305e82c3301", text: .constant(""))
            _ = OuroOtpField("······", text: .constant(""))
            _ = OuroSelectOption("—", value: 1)
            _ = OuroSelect("", selection: .constant(1), options: [OuroSelectOption("Fan", value: 1)])
            _ = OuroTab("•", value: 1)
            _ = OuroTabs("", selection: .constant(1), tabs: [OuroTab("Fan", value: 1)]) { _ in EmptyView() }
            _ = OuroRingOption("👌", value: 1)
            _ = OuroRing("", selection: .constant(1), options: [OuroRingOption("Fan", mark: "🌀", value: 1)])
            _ = OuroSidebarItem("→", id: 1)
            _ = OuroSidebarSection("", items: [OuroSidebarItem("Inbox", id: 1)])
            _ = OuroSidebar("", selection: Binding<Int?>.constant(nil), sections: [])
            _ = OuroItem("…", onPress: {})
            _ = OuroPage("…") { EmptyView() }
            _ = OuroItemGroup("") { EmptyView() }
            _ = OuroConversation("🎉", id: 1)
            _ = OuroConversationSection(id: "pinned", title: "")
            _ = OuroConversationList("", items: [OuroConversation<Int>](), selection: .constant(nil))
            _ = OuroMessageList("", jumpLabel: "↓") { EmptyView() }
            _ = OuroReaction(key: "👍", emoji: "👍")
            _ = OuroReactionBar(reactions: [], label: "", moreLabel: "+", onReact: { _ in }, onMore: {})
            _ = OuroReactionRing("", reactions: [], center: { EmptyView() }, onPress: { _ in })
            _ = OuroReactionRing("React", closeLabel: "×", reactions: [], center: { EmptyView() }, onPress: { _ in })
            _ = OuroReactionRingItem(id: "reaction", label: "×", emoji: "🙌", mine: false, disabled: false)
            _ = OuroComposer("", text: .constant(""), onSend: { _ in })
            _ = OuroAvatar(name: "🦊")
            _ = OuroTableColumn<Dish>("#", sortable: true) { _ in "" }
            _ = OuroTable("", columns: [OuroTableColumn<Dish>("Dish") { _ in "" }], rows: [Dish]())
            _ = OuroSkeleton(label: "")
            _ = OuroSpinner(label: "…")
            _ = OuroProgress("", value: 1)
            _ = OuroSyncStatus(.error, labels: OuroSyncStatusLabels(retry: "↻"), onRetry: {})
            _ = OuroCard("⭐", onPress: {}, content: { EmptyView() }, action: { EmptyView() }, footer: { EmptyView() })
        }
        let whose = [
            #"OuroButton's title "×""#, #"OuroButton's title "↗""#, #"OuroButton's name """#, #"OuroBanner's dismissLabel "×""#,
            #"OuroDialog's title """#, #"OuroDialog's closeLabel "×""#, #"OuroConfirmDialog's confirmLabel "🗑""#,
            #"ouroSheet's closeLabel "×""#, #"OuroToastAction's label "↩""#, #"ouroToaster's closeLabel "×""#,
            #"OuroSegment's label "·""#, #"OuroSegmentedControl's label """#, #"OuroCheckbox's label "✓""#,
            #"OuroField's label "Name\n(full)""#, #"OuroSwitch's label "…""#,
            #"OuroTextField's label "Order 3f2504e0-4f89-11d3-9a0c-0305e82c3301""#, #"OuroOtpField's label "······""#, #"OuroSelectOption's label "—""#,
            #"OuroSelect's label """#, #"OuroTab's label "•""#, #"OuroTabs' label """#, #"OuroRingOption's label "👌""#, #"OuroRing's label """#, #"OuroSidebarItem's label "→""#,
            #"OuroSidebarSection's label """#, #"OuroSidebar's label """#, #"OuroItem's title "…""#, #"OuroPage's title "…""#, #"OuroItemGroup's label """#,
            #"OuroConversation's title "🎉""#, #"OuroConversationSection's title """#, #"OuroConversationList's label """#,
            #"OuroMessageList's label """#, #"OuroMessageList's jumpLabel "↓""#, #"OuroReaction's name "👍""#,
            #"OuroReactionBar's label """#, #"OuroReactionBar's moreLabel "+""#,
            #"OuroReactionRing's label """#, #"OuroReactionRing's closeLabel "×""#, #"OuroReactionRingItem's label "×""#,
            #"OuroComposer's label """#,
            #"OuroAvatar's spoken name "🦊""#, ##"OuroTableColumn's header "#""##, #"OuroTable's caption """#,
            #"OuroSkeleton's label """#, #"OuroSpinner's label "…""#, #"OuroProgress's label """#,
            #"OuroSyncStatus's retry label "↻""#, #"OuroCard's title "⭐""#,
        ]
        #expect(said.count == whose.count, "\(said)")
        for (line, who) in zip(said, whose) { #expect(line.hasPrefix(who + " "), "\(line)") }
    }

    @Test func aBadNameSaysWhoseItIsWhatIsWrongAndHowToFixIt() {
        #expect(heard { _ = OuroButton("×") {} } == [
            #"OuroButton's title "×" holds no letter or number, so a screen reader reads out symbols and a person using voice control has nothing to say. Fix: words, such as "Close" for ×."#,
        ])
        #expect(heard { _ = OuroItemGroup(" ") { EmptyView() } } == [
            #"OuroItemGroup's label " " is empty, so a screen reader says only what kind of thing it is. Fix: the words a person sees on it, or a few words saying what it does."#,
        ])
        #expect(heard { _ = OuroReactionRing("React", closeLabel: "×", reactions: [], center: { EmptyView() }, onPress: { _ in }) } == [
            #"OuroReactionRing's closeLabel "×" holds no letter or number, so a screen reader reads out symbols and a person using voice control has nothing to say. Fix: words, such as "Close" for ×."#,
        ])
    }

    /// A name a control only speaks when it shows the part it names is checked only then; a group or words may go
    /// unnamed, and a picture hidden from VoiceOver says nothing.
    @Test func aNameIsCheckedOnlyWhereAScreenReaderSpeaksIt() {
        #expect(heard {
            _ = OuroBanner("Saved", dismissLabel: "×")
            _ = OuroDialog("Rename", closeLabel: "×", content: { EmptyView() }, actions: { EmptyView() })
            _ = OuroItem("…")
            _ = OuroCard("⭐", content: { EmptyView() }, action: { EmptyView() }, footer: { EmptyView() })
            _ = OuroItemGroup { EmptyView() }
            _ = OuroSidebarSection(items: [OuroSidebarItem("Inbox", id: 1)])
            _ = OuroTableColumn<Dish>("#") { _ in "" }
            _ = OuroAvatar(name: "🦊", alt: "")
            _ = OuroReactionBar(reactions: [], moreLabel: "+")
            _ = OuroSyncStatus(.error, labels: OuroSyncStatusLabels(retry: "↻"))
        } == [])
    }

    @Test func theNamesTheComponentsGiveThemselvesAreWellFormed() {
        let own = [
            OuroDialogMetrics.closeLabel, OuroMessageMetrics.typingLabel, OuroMessageMetrics.jumpLabel,
            OuroReactionBarMetrics.defaultLabel, OuroReactionBarMetrics.defaultMoreLabel, OuroTextFieldMetrics.clearLabel,
            OuroTextFieldMetrics.showPasswordLabel, OuroComposerMetrics.sendLabel, OuroComposerMetrics.stopLabel,
            OuroComposerMetrics.hideKeyboardLabel,
            OuroLoadingMetrics.loadingLabel, OuroSidebarMetrics.collapseLabel, OuroSidebarMetrics.expandLabel,
            OuroSyncStatusLabels().retry,
        ]
        for name in own { #expect(OuroAccessibleName.problems(name).isEmpty, "\(name)") }
        // Every default a control is built with: a banner's and a toaster's Dismiss, a sheet's Close, and the rest.
        #expect(heard {
            _ = OuroBanner("Saved", onDismiss: {})
            _ = OuroDialog("Rename", onClose: {}, content: { EmptyView() }, actions: { EmptyView() })
            _ = OuroConfirmDialog("Delete Lunch plans?", confirmLabel: "Delete", onCancel: {}, onConfirm: {})
            _ = Text("Recipe").ouroSheet(isPresented: .constant(false), title: "Edit") { EmptyView() }
            _ = Text("Recipe").ouroToaster()
            _ = OuroMessageList("Conversation with Ouro") { EmptyView() }
            _ = OuroReactionBar(reactions: [OuroReaction(key: "like", emoji: "👍", count: 2)], onReact: { _ in }, onMore: {})
            _ = OuroSyncStatus(.error, onRetry: {})
            _ = OuroAvatar(name: nil)
            _ = OuroAvatar(name: "Ana Lind", presence: .busy)
            _ = OuroSkeleton()
            _ = OuroSpinner()
            _ = OuroProgress("Uploading photos", value: 3, max: 8)
        } == [])
    }

    /// An agent-composed control may be named by its `@label` in place of a label that shows only a symbol, as core's
    /// check of a composed tree allows, and the name then includes the words it shows.
    @Test func aControlNamedInPlaceOfItsLabelIncludesTheWordsItShows() {
        let said = heard {
            _ = OuroCheckbox("🔍", named: "Search", isOn: .constant(true))
            _ = OuroTextField("Servings", named: "Number of servings", text: .constant(""))
            _ = OuroSegmentedControl("Oven", named: "Oven mode", selection: .constant(1), items: [OuroSegment("Fan", value: 1)])
            _ = OuroCheckbox("Make it vegetarian", named: "Vegan", isOn: .constant(true))
        }
        #expect(said == [
            #"OuroCheckbox's name "Vegan" leaves out "Make it vegetarian", the words it shows, so voice control can't find it by what a person sees. Fix: include those words in their order, best at the start."#,
        ])
    }

    /// With no test listening, a bad name stops a debug build where the control is built, with the rule's message.
    @Test func aControlWithABadNameFailsADebugBuild() async {
        let button = await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) {
            await MainActor.run { _ = OuroButton(name: "×", action: {}) { Image(systemName: "xmark") } }
        }
        let buttonSaid = String(decoding: button?.standardErrorContent ?? [], as: UTF8.self)
        #expect(buttonSaid.contains(#"OuroButton's name "×" holds no letter or number"#))
        let checkbox = await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) {
            await MainActor.run { _ = OuroCheckbox("", isOn: .constant(false)) }
        }
        let checkboxSaid = String(decoding: checkbox?.standardErrorContent ?? [], as: UTF8.self)
        #expect(checkboxSaid.contains(#"OuroCheckbox's label "" is empty"#))
    }
}
