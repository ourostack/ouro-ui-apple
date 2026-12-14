import SwiftUI

extension View {
    /// Makes Command-period run `action` wherever focus is, or with none, while `isEnabled`. A close or cancel button
    /// takes it beside Escape (`.keyboardShortcut(.cancelAction)`): Apple's Human Interface Guidelines list both as
    /// standard keys, Esc to "Cancel the current action or process" and Command-Period to "Cancel an operation"
    /// (https://developer.apple.com/design/human-interface-guidelines/keyboards).
    ///
    /// The key belongs to a second button behind this view, `hidden()`: its shortcut still fires, and neither VoiceOver
    /// nor XCUITest finds it. Hidden with `accessibilityHidden(true)` instead, it stayed in XCUITest's tree, where a test
    /// that found a dialog's Close by its name found two (iOS 26.5 and 27.2 simulators);
    /// `testEscapeClosesTheSheetTheDialogsAndTheSelect` counts them. Escape's shortcut alone is not enough: on GitHub's
    /// macOS 26 runner (Xcode 26.6, an iOS 26.5 simulator), Command-period left a dialog open on iPhone and iPad
    /// (https://github.com/ourostack/ouro-ui-apple/actions/runs/49307608163), while a Command-K shortcut reached the
    /// gallery on the same runner (https://github.com/ourostack/ouro-ui-apple/actions/runs/49302337534).
    func ouroCommandPeriod(_ label: String, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        background {
            if isEnabled {
                Button(label, action: action)
                    .keyboardShortcut(".", modifiers: .command)
                    .hidden()
            }
        }
    }
}
