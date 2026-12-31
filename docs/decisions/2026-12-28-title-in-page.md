# 2026-12-28: a page's own heading can be its title, and the bar takes it over on scroll

Status: accepted (#769).

## Context

The system's large title starts at the navigation bar's edge. Spoonjoy's Recipes and Cookbooks are columns centred in the window, so on an iPad on its side the title stood about 100 pt to the left of everything under it ([spoonjoy/spoonjoy-apple#858](https://github.com/spoonjoy/spoonjoy-apple/issues/858)). `OuroPageHeader` puts the title in the column, but the bar then says it twice, or, with the bar's title removed, never says it after a scroll.

## Decision

1. **`.ouroTitleInPage()` goes on the page.** The bar shows no title while the page's heading is in view, and the page's `navigationTitle` once the heading has scrolled under it. The page keeps `navigationTitle`, which also names the next page's back button.
2. **The heading is `OuroPageHeader` at level 1, or any view with `.ouroPageTitle()`,** which makes it VoiceOver's level 1 heading too.
3. **The page is measured, not its scroll view,** so a `ScrollView` and a `List` work alike. The bar gives its title up only while a heading says it is in view, because a `List` or a lazy stack doesn't build a heading that is off screen. The heading compares its place with the page's own frame, not the page's with the heading's, which SwiftUI answers with nil inside a `List`'s row. It also says when its row goes, because a `List` keeps a removed row hidden in the window.
4. **It takes a Bool,** so an app can use it only in the windows that need it and the page keeps its state as they change. When to use it is the app's choice.
5. **It does nothing on a Mac,** whose window has its own title.

## Prior art

Checked 2026-12-28.

| Prior art | Verdict | What we take |
|---|---|---|
| UIKit's [large titles](https://developer.apple.com/documentation/uikit/uinavigationbar/preferslargetitles) | borrow | The title large at rest and small in the bar after a scroll. The bar places the large one, so it can't follow a page's column |
| SwiftUI's [`toolbar(removing:)`](https://developer.apple.com/documentation/swiftui/view/toolbar(removing:)) | adopt | Takes the title out of the bar and leaves `navigationTitle` set |
| Spoonjoy's own version, on the branch for its #858 | adopt | The whole behaviour, moved here so every app gets it |

## Consequences

- A page that draws no heading keeps the bar's small title, so draw the heading while the page loads too, or the title moves when it arrives.
- `TitleInPageTests` checks it in the gallery (`-titleInPage 1`): where the title starts, what the bar shows before and after a scroll, the back button's name, the header trait, turning it off and on, a header in a sheet, and a `List`, whose heading may not be built when it is turned on.
