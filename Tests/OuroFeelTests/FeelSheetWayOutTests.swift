import Testing
@testable import OuroFeelCore

@Suite struct FeelSheetWayOutTests {
    /// Poopalz's send sheet at 7553f224: a list of pals and a button that sends.
    @Test func aSheetWithNoWayOutFails() {
        let result = FeelSheetWayOut.check(buttons: [("picker.all", "Everyone"), ("picker.send", "Send it")], grabber: false)
        #expect(result.detections.map(\.what)
                == ["no grabber and no Close, Cancel or Done button; its buttons are \"Everyone\", \"Send it\""], "\(result.text)")
    }

    @Test(arguments: [("picker.close", ""), ("", "Close"), ("", "Cancel"), ("", "Done"), ("", "Not now")])
    func aButtonThatClosesItPasses(identifier: String, label: String) {
        #expect(FeelSheetWayOut.check(buttons: [("picker.send", "Send it"), (identifier, label)], grabber: false).passed)
    }

    @Test func aGrabberPasses() { #expect(FeelSheetWayOut.check(buttons: [("picker.send", "Send it")], grabber: true).passed) }

    @Test func aWordThatOnlyContainsOneFails() {
        #expect(!FeelSheetWayOut.check(buttons: [("", "Feedback"), ("", "Undone")], grabber: false).passed)
    }
}
