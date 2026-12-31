# 2026-12-29: Tab reaches every control on a Mac, whatever its keyboard setting

Status: accepted. Replaces what [2026-12-27](2026-12-27-mac-behaviour-replay.md) says of which keys press a button and which controls take focus. Part 1 of #305.

## Context

A Mac comes with keyboard navigation off (System Settings, Keyboard), and then Tab stops only at text fields and lists. Apple calls that the convention: "it is conventional for button-like views to only accept focus when the user has enabled keyboard navigation system-wide" ([`focusable(_:interactions:)`](https://developer.apple.com/documentation/swiftui/view/focusable(_:interactions:))). #305 asks for more: Tab and Shift+Tab reach every enabled Ouro control whatever the setting is, a click on a button leaves a text field its focus, the ring shows only after a key, and VoiceOver's focus follows the keyboard's.

## Decision

1. **Every pressable control in the kit has one stop, `ouroKeyStop`.** It is an unseen AppKit view just behind the control. It takes Tab and the pressing keys and no click, so a click never moves focus. The button itself is `.focusable(false)`, or it would be a second stop where keyboard navigation is on. `ouroChoiceStop` is the same stop for a segmented control and for tabs: one stop for the row, whose arrows, Home and End choose.
2. **Space and Return press a button, and Space alone turns a checkbox or a switch,** as core's specs say. It is one press however long the key is held.
3. **The kit draws the ring:** web's 2-point outline, 2 points out, or just inside a row of a list, which would clip it. It shows while a key was the last input (`OuroLastInput`), as web's `:focus-visible` does. AppKit's own ring can't be used, because the stop has no opacity: `ImageRenderer` draws a placeholder for an AppKit view.
4. **The stop names the control in front as the focused element,** so VoiceOver goes to the button, or to the chosen segment or tab, and never to the stop. A choice an arrow makes is announced the same way.
5. **A row with nothing chosen** shows the ring on its first choice that is available, and Space chooses it. A row whose choices are all unavailable is no stop. A tab that the keyboard chooses scrolls into sight.
6. **A select opens from its stop by a click the kit sends to its box.** SwiftUI's `Menu` has no way to open from code. That is how an assistive press already opened it before macOS 27.
7. **Tab goes in the order the page declares,** as on the web and as #305 asks. AppKit orders a window's stops by where they are: it took two columns row by row, and went from a list's last visible row to the button under the list before the rows scrolled out of sight ([run 52805342781](https://github.com/ourostack/ouro-ui-apple/actions/runs/52805342781)). So just before each Tab, `OuroTabOrder` links the window's stops, text fields among them, in the order SwiftUI holds their views. A window with no kit control keeps AppKit's order. Two things are drawn out of the order Tab should take, so they are moved: a dialog's unseen top stop goes before its content, so Shift+Tab from the first control goes round to Close, and "Jump to latest" goes before the messages, because Tab through their controls scrolls the list to its end, where the button goes away.

## What else was tried

Each ran in a real window on GitHub's macOS 15.8 runner, with the setting off and on ([run 52608595038](https://github.com/ourostack/ouro-ui-apple/actions/runs/52608595038)):

- `.focusable()` on the button: a click takes the text field's focus.
- `.focusable(interactions:)` switched by the last input: Tab after a click elsewhere starts from the wrong place, and each control is two stops with the setting on.
- An unseen SwiftUI stop behind the button: VoiceOver's focus is on nothing.
- That stop with the button as its accessibility child: right, but it takes focus as the window opens, and every control must say its words twice.
- Turning the setting on for the app's own process: nothing changes.

## Prior art

Checked 2026-12-29.

| Prior art | Verdict | What we take |
|---|---|---|
| Core's [component specs](https://github.com/ourostack/ouro-ui-core/tree/main/standard/hx/components) and web's components | adopt | Which keys press what, one stop for a row of choices, and the ring's width and distance |
| AppKit's [`canBecomeKeyView`](https://developer.apple.com/documentation/appkit/nsview/canbecomekeyview) | adopt | A view of ours can be a Tab stop without the setting |
| SwiftUI's [`focusable(_:interactions:)`](https://developer.apple.com/documentation/swiftui/view/focusable(_:interactions:)) | ignore | Above: a click takes the focus |
| CSS [`:focus-visible`](https://www.w3.org/TR/selectors-4/#the-focus-visible-pseudo) | adopt | A ring after a key, none after a click |
| ARIA's [radio group pattern](https://www.w3.org/WAI/ARIA/apg/patterns/radio/) | adopt | Tab goes to the chosen one; arrows move the choice and wrap |
| [`ImageRenderer`](https://developer.apple.com/documentation/swiftui/imagerenderer) | adopt | Its placeholder is why the stop has no opacity |

## Consequences

- An app's own `Button` with `.buttonStyle(.ouro())`, `.buttonStyle(.ouroPress)` or `OuroCheckboxPressStyle` is reached too. SwiftUI's `ButtonStyle` isn't given the button's action, so on a Mac the kit adds its own `buttonStyle(_:)` for these three, which wraps the look in a [`PrimitiveButtonStyle`](https://developer.apple.com/documentation/swiftui/primitivebuttonstyle) and calls its `trigger()`. Pressing the button as an assistive press does was tried first: where a button has an action of its own for assistive technology, macOS 26 ran that one, so the app heard the wrong kind of press. A style handed on as `some ButtonStyle` gets the look and no stop.
- `.focusable(false)` around a kit control doesn't take its stop away, and `.focusEffectDisabled()` doesn't hide its ring. `.disabled(true)` takes the stop away.
- A new pressable component draws its button with the kit's own `.styled(_:)`, puts `ouroKeyStop` right after it and joins the page in `Tests/OuroHXTests/ReplayKeyboardTests.swift`, whose Tab walk runs with the setting on and off.
- A gallery UI test reads the focus from `-focusReadout 1`, which asks the app what has the keyboard, as VoiceOver does. XCUITest's `hasKeyboardFocus` reads each element's own flag, and SwiftUI leaves that off for some buttons in front of a stop while the app names them as focused ([run 52657476193](https://github.com/ourostack/ouro-ui-apple/actions/runs/52657476193)).
- A link inside `OuroMarkdown` is a stop too, placed where SwiftUI says its words are (`Text.LayoutKey`), and Return opens it through the app's `openURL`. Space doesn't, as on the web. A link in an app's own `Text` has no kit stop ([#877](https://github.com/ourostack/ouro-ui-apple/issues/877)).
