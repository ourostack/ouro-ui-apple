import Foundation
@testable import OuroHX
import SwiftUI
import Testing

/// Where a person was on a page is handed to the layout that takes over, and to nothing else (`OuroKeptPlaces`).
@Suite struct KeptPlaceTests {
    private let now = ContinuousClock.now
    private let place = OuroScrollPlace(mark: 3, toNext: 0.5, overall: 0.4)

    // MARK: The scroll place

    @Test func aPlaceIsBetweenTheSameMarksInEveryLayout() {
        let tall = OuroScrollPlace.Page(top: 0, end: 1000, marks: [1: 400, 2: 600, 3: 800])
        let wide = OuroScrollPlace.Page(top: 0, end: 500, marks: [1: 40, 2: 100, 3: 300])
        for (line, there) in [(0, 0), (200, 20), (400, 40), (500, 70), (600, 100), (650, 150), (1000, 500)] as [(CGFloat, CGFloat)] {
            #expect(abs(OuroScrollPlace(at: line, on: tall).y(on: wide) - there) < 0.01, "from \(line)")
        }
    }

    @Test func withoutMarksItIsHowFarDownThePageItIs() {
        let place = OuroScrollPlace(at: 250, on: .init(top: 0, end: 1000))
        #expect(place.y(on: .init(top: -100, end: 300)) == 0)
    }

    @Test func aMarkNotBuiltYetIsFoundByHowFarDownThePageItIs() {
        #expect(place.y(on: .init(top: 0, end: 500, marks: [1: 10])) == 200)
    }

    @Test func aLineIsAsFarThroughItsTextInEveryLayout() {
        let page = OuroScrollPlace.Page(top: 0, end: 1500, marks: ["flour": 1100], texts: ["step": 100...1100])
        let pane = OuroScrollPlace.Page(top: 0, end: 500, texts: ["step": 50...450])
        #expect(OuroScrollPlace(at: 600, on: page).y(on: pane) == 250)
        #expect(OuroScrollPlace(at: 600, on: page).y(on: .init(top: 0, end: 900, marks: ["flour": 200])) == 0, "a pane without the text was not reached")
        #expect(OuroScrollPlace(at: 1200, on: page).line == nil, "past the text it is between marks")
        #expect(OuroScrollPlace(at: 100, on: page).line == nil, "at the text's top, none of it is read")
        // Beside a row, it is on that row in a pane of rows, and at the line where the text is.
        let beside = OuroScrollPlace(at: 600, on: .init(top: 0, end: 1500, marks: ["flour": 300, "salt": 600], texts: ["step": 100...1100]))
        #expect(beside.y(on: .init(top: 0, end: 900, marks: ["flour": 200, "salt": 400])) == 400)
        #expect(beside.y(on: page) == 600)
    }

    @Test func aTextNotReachedOrReadToItsEndSaysSo() {
        let page = OuroScrollPlace.Page(top: 0, end: 1500, texts: ["step": 100...1100])
        #expect([50, 100, 600, 1100, 1300].map { page.line(of: "step", at: $0)?.read } == [0, 0, 0.5, 1, 1])
        #expect(page.line(of: "other", at: 600) == nil)
        var place = OuroScrollPlace(at: 600, on: page)
        place.line?.read = 0
        #expect(place.y(on: page) == 0, "what is above the text shows again")
        place.line?.read = 1
        #expect(place.y(on: page) == 1100)
    }

    // MARK: Who takes over

    @Test func aViewTakesOverWhenTheLayoutIsSwapped() {
        let places = OuroKeptPlaces()
        let old = places.take("recipe", at: now)
        #expect(!old.replaces)
        places.swap(at: now)
        let new = places.take("recipe", at: now)
        #expect(new.replaces, "the old layout is still there")
        #expect([old, new].map(\.isCurrent) == [false, true], "a layout on its way out has no say")
        new.drop(at: now)
        #expect(places.take("recipe", at: now).replaces, "it went in the swap")
    }

    /// Back, and the same page again at once. SwiftUI can drop a page's state as late as that, or later.
    @Test(arguments: [false, true]) func aPageOpenedAgainStartsAfresh(dropped: Bool) {
        let places = OuroKeptPlaces()
        places.swap(at: now - .seconds(60))
        let old = places.take("recipe", at: now)
        old.shows(false, at: now)
        if dropped { old.drop(at: now) }
        let new = places.take("recipe", at: now)
        #expect(!new.replaces)
        #expect(new.visit != old.visit, "a page still open underneath keeps what is its own")
    }

    @Test func aSlowDeviceStillHandsAPageOver() {
        var time = OuroResponsiveTime(at: now)
        _ = time.follow(from: now)
        let places = OuroKeptPlaces()
        let old = places.take("page", at: now)
        places.swap(at: now)
        // The main thread is busy with the layout for 6 seconds, and for 8 more before the page is built again.
        let first = places.take("page", at: time.now(at: now + .seconds(6)))
        time.tick(at: now + .seconds(6))
        old.drop(at: time.now(at: now + .seconds(6)))
        first.drop(at: time.now(at: now + .seconds(6)))
        let second = places.take("page", at: time.now(at: now + .seconds(14)))
        #expect(first.replaces && second.replaces)
        // Two seconds in which the app answers are enough to leave the page and open it again.
        for tick in 1...20 { time.tick(at: now + .seconds(14) + .milliseconds(100 * tick)) }
        second.drop(at: time.now(at: now + .seconds(16)))
        #expect(!places.take("page", at: time.now(at: now + .seconds(16))).replaces)
    }

    @Test func timeRunsAsUsualOnceALayoutHasSettled() {
        var time = OuroResponsiveTime(at: now)
        #expect(time.now(at: now + .seconds(60)) == now + .seconds(60))
        _ = time.follow(from: now)
        for tick in 1...150 { time.tick(at: now + .milliseconds(100 * tick)) }
        #expect(time.until == nil)
        #expect(time.now(at: now + .seconds(60)) == now + .seconds(60))
    }

    @Test func timeInTheBackgroundCounts() {
        var time = OuroResponsiveTime(at: now)
        _ = time.follow(from: now)
        time.tick(at: now + .seconds(3600))
        #expect(time.until == nil)
    }

    /// SwiftUI can build a page twice in a swap, show the first and drop the second.
    @Test func aPageBuiltTwiceIsStillThereAtTheNextSwap() {
        let places = OuroKeptPlaces()
        let old = places.take("recipe", at: now)
        places.swap(at: now)
        let page = places.take("recipe", at: now)
        var left = false
        page.whenLeft = { left = true }
        page.shows(true, at: now)
        let twin = places.take("recipe", at: now)
        old.drop(at: now)
        twin.drop(at: now + .seconds(2))
        #expect(page.isShown && !left, "the one on screen has its say again")
        places.swap(at: now + .seconds(10))
        let next = places.take("recipe", at: now + .seconds(10))
        #expect(next.replaces && next.visit == old.visit)
        page.drop(at: now + .seconds(10))
        next.drop(at: now + .seconds(20))
        #expect(!places.take("recipe", at: now + .seconds(21)).replaces, "left in the end")
    }

    /// The same, with the second dropped before the first appears.
    @Test func aPageThatAppearsAfterItsTwinWentIsStillThere() {
        let places = OuroKeptPlaces()
        let old = places.take("recipe", at: now)
        places.swap(at: now)
        let page = places.take("recipe", at: now)
        places.take("recipe", at: now).drop(at: now)
        page.shows(true, at: now)
        old.drop(at: now)
        #expect(page.isShown)
        places.swap(at: now + .seconds(10))
        #expect(places.take("recipe", at: now + .seconds(10)).replaces)
    }

    /// SwiftUI can drop the layout before as late as after the page was left: that doesn't bring the page back.
    @Test(arguments: [false, true]) func aLayoutDroppedLateDoesNotBringBackAPageThatWasLeft(swapsAgain: Bool) {
        let places = OuroKeptPlaces()
        let old = places.take("recipe", at: now)
        old.shows(true, at: now)
        places.swap(at: now + .seconds(10))
        let page = places.take("recipe", at: now + .seconds(10))
        var left = 0
        page.whenLeft = { left += 1 }
        page.shows(true, at: now + .seconds(10))
        old.shows(false, at: now + .seconds(10))
        page.shows(false, at: now + .seconds(12))
        page.drop(at: now + .seconds(12))
        #expect(left == 1)
        if swapsAgain { places.swap(at: now + .seconds(13)) }
        old.drop(at: now + .seconds(13))
        #expect(!places.take("recipe", at: now + .seconds(14)).replaces)
    }

    @Test func aPageLeftBeforeTheSwapIsLeft() {
        let places = OuroKeptPlaces()
        places.take("recipe", at: now).drop(at: now)
        places.swap(at: now + .milliseconds(500))
        #expect(!places.take("recipe", at: now + .seconds(1)).replaces)
    }

    /// Opening the Duo and going straight back is still leaving the page.
    @Test func aPageLeftJustAfterASwapIsLeft() {
        let places = OuroKeptPlaces()
        let old = places.take("recipe", at: now)
        places.swap(at: now)
        let page = places.take("recipe", at: now)
        #expect(page.replaces && !old.isCurrent)
        page.shows(false, at: now + .seconds(1))
        page.drop(at: now + .seconds(1))
        #expect(!places.take("recipe", at: now + .seconds(3)).replaces)
    }

    /// Opening a Duo changes the size class and the posture, one after the other, and a sheet rises again last.
    @Test func aViewDroppedBetweenTwoSwapsIsReplacedLate() {
        let places = OuroKeptPlaces()
        let old = places.take("sheet", at: now)
        places.swap(at: now)
        old.drop(at: now + .milliseconds(100))
        places.swap(at: now + .milliseconds(200))
        #expect(places.take("sheet", at: now + .seconds(4)).replaces)
    }

    /// The list under a recipe has been off screen since the recipe was opened. It is built again with the recipe, or
    /// only when the person goes back to it.
    @Test(arguments: [0, 300]) func aPageUnderTheOneOnScreenIsKept(secondsUntilBack: Int) {
        let places = OuroKeptPlaces()
        let list = places.take("list", at: now)
        list.shows(false, at: now)
        let swap = now + .seconds(60)
        places.swap(at: swap)
        if secondsUntilBack > 0 { list.drop(at: swap) }
        #expect(places.take("list", at: swap + .seconds(secondsUntilBack)).replaces)
    }

    /// Shut and opened again on the recipe: the list is built again twice, and never seen.
    /// The list is built twice under the recipe, and one of the two is dropped late.
    @Test func aPageUnderneathIsKeptWhenACopyOfItGoesLate() {
        let places = OuroKeptPlaces()
        let old = places.take("list", at: now)
        old.shows(true, at: now)
        old.shows(false, at: now + .seconds(5))
        places.swap(at: now + .seconds(60))
        let first = places.take("list", at: now + .seconds(60))
        let second = places.take("list", at: now + .seconds(60))
        old.drop(at: now + .seconds(60))
        second.drop(at: now + .seconds(60))
        first.drop(at: now + .seconds(62))
        #expect(places.take("list", at: now + .seconds(300)).replaces)
    }

    @Test func aPageUnderneathIsKeptThroughTwoSwaps() {
        let places = OuroKeptPlaces()
        var list = places.take("list", at: now)
        list.shows(false, at: now)
        for seconds in [60, 120] {
            let swap = now + .seconds(seconds)
            places.swap(at: swap)
            let next = places.take("list", at: swap)
            #expect(next.replaces)
            list = next
        }
        places.swap(at: now + .seconds(180))
        list.drop(at: now + .seconds(180))
        #expect(places.take("list", at: now + .seconds(400)).replaces)
    }

    /// A pane that only the open Duo shows, shut for five minutes, in a page that is open all the while. Without a page
    /// nothing tells when it was left, so it isn't kept.
    @Test(arguments: [true, false]) func aPaneTheNextLayoutDoesNotShowIsKeptWithItsPage(inAPage: Bool) {
        let places = OuroKeptPlaces()
        let pane = places.take("recipe#1/ingredients", inAPage: inAPage, at: now)
        pane.shows(true, at: now)
        places.swap(at: now + .seconds(60))
        pane.drop(at: now + .seconds(60))
        places.swap(at: now + .seconds(360))
        #expect(places.take("recipe#1/ingredients", inAPage: inAPage, at: now + .seconds(360)).replaces == inAPage)
        places.forget(scope: "recipe#1/")
        #expect(!places.take("recipe#1/ingredients", inAPage: inAPage, at: now + .seconds(420)).replaces)
    }

    /// SwiftUI can drop the pane's state long after the pane went.
    @Test func aPaneDroppedLateIsKept() {
        let places = OuroKeptPlaces()
        let pane = places.take("recipe#1/ingredients", inAPage: true, at: now)
        pane.shows(true, at: now)
        places.swap(at: now + .seconds(60))
        pane.shows(false, at: now + .seconds(60))
        pane.drop(at: now + .seconds(90))
        places.swap(at: now + .seconds(360))
        #expect(places.take("recipe#1/ingredients", inAPage: true, at: now + .seconds(360)).replaces)
    }

    @Test func aPaneBuiltTwiceAsItReturnsIsKeptInBoth() {
        let places = OuroKeptPlaces()
        let pane = places.take("recipe#1/ingredients", inAPage: true, at: now)
        pane.shows(true, at: now)
        places.swap(at: now + .seconds(60))
        pane.drop(at: now + .seconds(60))
        places.swap(at: now + .seconds(360))
        let first = places.take("recipe#1/ingredients", inAPage: true, at: now + .seconds(360))
        let second = places.take("recipe#1/ingredients", inAPage: true, at: now + .seconds(360))
        #expect(first.replaces && second.replaces)
        first.shows(true, at: now + .seconds(360))
        second.drop(at: now + .seconds(361))
        #expect(first.isShown)
    }

    /// Three seconds after a change of layout, in the view that stayed or in the one that took its place.
    @Test(arguments: [false, true]) func aPaneClosedSoonAfterASwapStartsAfresh(rebuilt: Bool) {
        let places = OuroKeptPlaces()
        var pane = places.take("recipe#1/ingredients", inAPage: true, at: now)
        pane.shows(true, at: now)
        places.swap(at: now + .seconds(60))
        if rebuilt {
            pane = places.take("recipe#1/ingredients", inAPage: true, at: now + .seconds(60))
            pane.shows(true, at: now + .seconds(60))
        }
        pane.shows(false, at: now + .seconds(63))
        pane.drop(at: now + .seconds(63))
        #expect(!places.take("recipe#1/ingredients", inAPage: true, at: now + .seconds(363)).replaces)
    }

    /// The person closes a pane, with no change of layout.
    @Test func aPaneClosedInItsPageStartsAfresh() {
        let places = OuroKeptPlaces()
        let pane = places.take("recipe#1/ingredients", inAPage: true, at: now)
        pane.shows(true, at: now)
        pane.drop(at: now + .seconds(60))
        #expect(!places.take("recipe#1/ingredients", inAPage: true, at: now + .seconds(61)).replaces)
    }

    @Test func whatAPageKeptIsForgottenOnceItIsLeftButNotInASwap() {
        for swaps in [false, true] {
            let places = OuroKeptPlaces()
            var left = false
            let page = places.take("recipe", at: now)
            page.whenLeft = { left = true }
            if swaps { places.swap(at: now) }
            page.drop(at: now)
            #expect(left != swaps)
        }
    }

    // MARK: The focused field

    private let old = NSObject(), new = NSObject()

    /// "note" on screen with the focus.
    private func typing() -> OuroKeptPlaces {
        let places = OuroKeptPlaces()
        places.field("note", ObjectIdentifier(old), isShown: true)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(old), at: now)
        return places
    }

    @Test func focusGoesToTheFieldThatTakesOverOnce() {
        let places = typing()
        places.swap(at: now)
        #expect(places.mayReturn("note", at: now))
        #expect(places.focusToReturn("note", at: now) == nil, "the field that has it is still there")
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now)
        places.field("note", ObjectIdentifier(new), isShown: true)
        #expect(places.focusToReturn("note", at: now) == nil, "a keyboard put away is not a field that has gone")
        places.field("note", ObjectIdentifier(old), isShown: false)
        #expect(places.focusToReturn("note", at: now) == AnyHashable(true))
        #expect(places.focusToReturn("title", at: now) == nil)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(new), at: now)
        #expect(!places.mayReturn("note", at: now + .seconds(1)), "it has been given back")
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now)
        #expect(places.focus?.lost == nil, "the field that went has no say once the new one has focus")
    }

    /// Opening a Duo: shut, one page, a book. The field between has the keyboard for a moment, or never.
    @Test(arguments: [false, true]) func focusGoesOnThroughALayoutBetween(taken: Bool) {
        let (places, last) = (typing(), NSObject())
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false)
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now)
        places.field("note", ObjectIdentifier(new), isShown: true)
        if taken { places.focusMoved("note", to: true, holder: ObjectIdentifier(new), at: now + .seconds(3)) }
        places.swap(at: now + .milliseconds(3500))
        places.field("note", ObjectIdentifier(new), isShown: false)
        places.field("note", ObjectIdentifier(last), isShown: true)
        #expect(places.focusToReturn("note", at: now + .seconds(7)) == AnyHashable(true))
    }

    /// Opening a Duo built three copies of a page at once. The one that got the focus was on its way out for two seconds
    /// more, and took it along.
    @Test func focusGoesOnFromACopyThatLeaves() {
        let (places, leaving, staying) = (typing(), NSObject(), NSObject())
        places.swap(at: now)
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now)
        places.field("note", ObjectIdentifier(old), isShown: false, at: now)
        places.field("note", ObjectIdentifier(leaving), isShown: true, at: now)
        places.field("note", ObjectIdentifier(staying), isShown: true, at: now)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(leaving), at: now + .seconds(2))
        #expect(places.mayReturn("note", at: now + .seconds(4)), "the other copy still waits")
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(leaving), at: now + .seconds(4))
        places.field("note", ObjectIdentifier(leaving), isShown: false, at: now + .milliseconds(4300))
        #expect(places.focusToReturn("note", at: now + .milliseconds(4300)) == AnyHashable(true))
        places.focusMoved("note", to: true, holder: ObjectIdentifier(staying), at: now + .milliseconds(4300))
        #expect(!places.mayReturn("note", at: now + .milliseconds(5300)), "the last copy has it for good")
    }

    /// The field that got the focus back stays, and the person puts its keyboard away while another copy is still leaving.
    @Test(arguments: [false, true]) func aKeyboardPutAwayWhileACopyLeavesStaysAway(swapsAgain: Bool) {
        let (places, leaving, last) = (typing(), NSObject(), NSObject())
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false, at: now)
        for field in [new, leaving] { places.field("note", ObjectIdentifier(field), isShown: true, at: now) }
        places.focusMoved("note", to: true, holder: ObjectIdentifier(new), at: now + .seconds(1))
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(new), at: now + .milliseconds(2500))
        if swapsAgain {
            places.swap(at: now + .milliseconds(3500))
            places.field("note", ObjectIdentifier(new), isShown: false, at: now + .milliseconds(3500))
            places.field("note", ObjectIdentifier(last), isShown: true, at: now + .milliseconds(3500))
        }
        places.field("note", ObjectIdentifier(leaving), isShown: false, at: now + .milliseconds(3500))
        #expect(places.focusToReturn("note", at: now + .milliseconds(3500)) == nil)
    }

    @Test func aTapLongAfterASwapDoesNotStartItAgain() {
        let places = typing()
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false, at: now)
        places.field("note", ObjectIdentifier(new), isShown: true, at: now)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(new), at: now)
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(new), at: now + .seconds(20))
        places.focusMoved("note", to: true, holder: ObjectIdentifier(new), at: now + .seconds(60))
        #expect(!places.mayReturn("note", at: now + .seconds(60)))
    }

    /// The keyboard makes part of a page build its field anew, which is no swap.
    @Test func aFieldTheKeyboardBuildsAnewIsLeftAlone() {
        let places = typing()
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false, at: now)
        var (fields, times) = ([NSObject()], 0)
        for turn in 1...20 {
            let at = now + .milliseconds(500 * turn)
            places.field("note", ObjectIdentifier(fields[turn - 1]), isShown: true, at: at)
            guard let value = places.focusToReturn("note", at: at) else { break }
            places.focusMoved("note", to: value, holder: ObjectIdentifier(fields[turn - 1]), at: at)
            places.focusMoved("note", to: nil, holder: ObjectIdentifier(fields[turn - 1]), at: at + .milliseconds(400))
            places.field("note", ObjectIdentifier(fields[turn - 1]), isShown: false, at: at + .milliseconds(400))
            fields.append(NSObject())
            times += 1
        }
        #expect(times == OuroKeptPlaces.mostGivenBack)
    }

    /// The keyboard makes the layout change back and forth around one field, which loses and gets the focus each time.
    @Test func oneFieldIsNotGivenTheFocusForever() {
        let places = typing()
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false, at: now)
        places.field("note", ObjectIdentifier(new), isShown: true, at: now)
        var times = 0
        for turn in 1...20 {
            let at = now + .milliseconds(600 * turn)
            guard let value = places.focusToReturn("note", at: at) else { break }
            places.focusMoved("note", to: value, holder: ObjectIdentifier(new), at: at)
            places.focusMoved("note", to: nil, holder: ObjectIdentifier(new), at: at + .milliseconds(400))
            places.swap(at: at + .milliseconds(500))
            times += 1
        }
        #expect(times <= OuroKeptPlaces.mostGivenBack)
    }

    @Test func focusStaysWithTheCopyThatStays() {
        let (places, leaving) = (typing(), NSObject())
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false, at: now)
        places.field("note", ObjectIdentifier(new), isShown: true, at: now)
        places.field("note", ObjectIdentifier(leaving), isShown: true, at: now)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(new), at: now)
        places.field("note", ObjectIdentifier(leaving), isShown: false, at: now + .seconds(1))
        #expect(places.mayReturn("note", at: now + .milliseconds(1900)))
        #expect(!places.mayReturn("note", at: now + .seconds(2)), "a keyboard put away from then on stays away")
    }

    @Test func theNextFieldIsNotTakenBack() {
        let places = typing()
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false)
        places.field("note", ObjectIdentifier(new), isShown: true)
        places.focusMoved("note", to: "title", holder: ObjectIdentifier(new), at: now)
        places.focusMoved("note", to: "yield", holder: ObjectIdentifier(new), at: now)
        #expect(places.focusToReturn("note", at: now) == AnyHashable("yield"))
    }

    /// The keyboard that comes back swaps the layout again, which takes it away.
    @Test func aLayoutTheKeyboardChangesIsLeftAlone() {
        let places = typing()
        var (field, times) = (old, 0)
        for turn in 1...20 {
            let at = now + .milliseconds(500 * turn)
            places.swap(at: at)
            places.focusMoved("note", to: nil, holder: ObjectIdentifier(field), at: at)
            places.field("note", ObjectIdentifier(field), isShown: false)
            let next = NSObject()
            places.field("note", ObjectIdentifier(next), isShown: true)
            guard let value = places.focusToReturn("note", at: at) else { break }
            places.focusMoved("note", to: value, holder: ObjectIdentifier(next), at: at)
            (field, times) = (next, times + 1)
        }
        #expect(times == OuroKeptPlaces.mostGivenBack)
    }

    /// Another row, or the next page, with a field of the same label; or the same sheet opened again at once.
    @Test func withNoSwapNoFieldTakesTheFocus() {
        let places = typing()
        #expect(!places.mayReturn("note", at: now))
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now)
        places.field("note", ObjectIdentifier(old), isShown: false)
        #expect(!places.mayReturn("note", at: now))
    }

    @Test func aKeyboardPutAwayBeforeTheSwapStaysAway() {
        let places = typing()
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now)
        places.swap(at: now + .seconds(1))
        #expect(!places.mayReturn("note", at: now + .seconds(1)))
    }

    @Test func twoFieldsOfOneNameAreNotGuessedBetween() {
        let places = typing()
        places.field("note", ObjectIdentifier(new), isShown: true)
        places.swap(at: now)
        #expect(!places.mayReturn("note", at: now))
    }

    @Test func norBetweenTwoThatOnlyTheNewLayoutHas() {
        let (places, other) = (typing(), NSObject())
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: false)
        for field in [new, other] { places.field("note", ObjectIdentifier(field), isShown: true) }
        #expect(places.focusToReturn("note", at: now) == nil)
    }

    @Test func aFieldThatNeverComesIsGivenUpOn() {
        let places = typing()
        places.swap(at: now)
        #expect(!places.mayReturn("note", at: now + .seconds(6)))
    }
}

#if os(macOS)
import AppKit

/// A real scroll view keeps its place when its layout is swapped or its window's width changes (`ouroKeepsScroll`).
@MainActor @Suite struct KeptScrollTests {
    @Observable final class Shell { var wide = false; var shown = true; var copy = 0 }
    final class Rows { var tops: [Int: CGRect] = [:] }

    struct Page: View {
        let rows: Rows
        let keeps: Bool
        var body: some View {
            let scroll = ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(0..<40) { row in
                        // Rows wrap by different amounts, so neither the offset nor its share of the page holds.
                        Text(String(repeating: "words that wrap ", count: row < 12 ? 24 : 4))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .ouroScrollMark(row)
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rows.tops[row] = $0 }
                    }
                }
            }
            if keeps { scroll.ouroKeepsScroll("page") } else { scroll }
        }
    }

    struct Shells: View {
        let shell: Shell
        let page: Page
        var body: some View {
            Group {
                if !shell.shown { Text("Elsewhere") } else if shell.wide { HStack { Text("Sidebar"); page } } else { VStack { page } }
            }
            .id(shell.copy)
            .ouroKeepsState(layout: shell.wide)
        }
    }

    private func settle(_ window: NSWindow, for tries: Int = 60) async throws {
        for _ in 0..<tries {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func scroller(in view: NSView?) -> NSScrollView? {
        (view as? NSScrollView) ?? view?.subviews.lazy.compactMap { self.scroller(in: $0) }.first
    }

    /// The row at the top of the scroll view, and how much of it is above.
    private func reading(_ rows: Rows, _ window: NSWindow) throws -> Double {
        let view = try #require(scroller(in: window.contentView))
        let height = try #require(window.contentView).bounds.height
        let top = height - view.convert(view.bounds, to: nil).maxY
        let row = try #require(rows.tops.filter { $0.value.minY <= top + 1 }.max { $0.value.minY < $1.value.minY })
        return Double(row.key) + Double(min(1, max(0, (top - row.value.minY) / row.value.height)))
    }

    /// Holds on to no view: a pane that was dropped goes at once.
    private func scroll(_ window: NSWindow, to y: CGFloat) throws {
        try autoreleasepool {
            let view = try #require(scroller(in: window.contentView))
            view.contentView.scroll(to: CGPoint(x: 0, y: y))
            view.reflectScrolledClipView(view.contentView)
        }
    }

    private func open(keeps: Bool) async throws -> (NSWindow, Shell, Rows) {
        let (shell, rows) = (Shell(), Rows())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Shells(shell: shell, page: Page(rows: rows, keeps: keeps)))
        try await settle(window)
        try scroll(window, to: 900)
        try await settle(window)
        return (window, shell, rows)
    }

    @Test func aSwappedLayoutAndANewWidthKeepThePlace() async throws {
        let (window, shell, rows) = try await open(keeps: true)
        let start = try reading(rows, window)
        #expect(start > 2, "the page did not scroll")
        for wide in [true, false] {
            rows.tops = [:]
            window.setContentSize(CGSize(width: wide ? 700 : 300, height: 400))
            shell.wide = wide
            try await settle(window)
            #expect(abs(try reading(rows, window) - start) < 0.15, "wide: \(wide)")
        }
        // The same layout, its window made wider and narrower.
        for width in [500, 300] {
            window.setContentSize(CGSize(width: width, height: 400))
            try await settle(window)
            #expect(abs(try reading(rows, window) - start) < 0.15, "\(width) points wide")
        }
    }

    /// Holds up the main thread.
    private func stall(for seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    /// SwiftUI can build a page again after a swap. On a slow device that copy came seconds after the one before.
    @Test func aCopyBuiltAfterAStallKeepsThePlace() async throws {
        let (window, shell, rows) = try await open(keeps: true)
        let start = try reading(rows, window)
        shell.wide = true
        try await settle(window, for: 5)
        stall(for: 2)
        rows.tops = [:]
        shell.copy += 1
        try await settle(window)
        #expect(abs(try reading(rows, window) - start) < 0.15)
    }

    @Test func aPageLeftAndOpenedAgainIsAtItsTop() async throws {
        let (window, shell, rows) = try await open(keeps: true)
        shell.shown = false
        try await settle(window, for: 10)
        rows.tops = [:]
        shell.shown = true
        try await settle(window)
        #expect(try reading(rows, window) < 0.1)
    }

    /// A page beside a pane when its window is wide.
    struct PaneShells: View {
        let shell: Shell
        let pane: Page
        var body: some View {
            GeometryReader { proxy in
                let wide = proxy.size.width > 500
                Group {
                    if !shell.shown {
                        Text("Elsewhere")
                    } else {
                        Group {
                            if wide { HStack { pane; Text("Method") } } else { Text("Method") }
                        }
                        .ouroKeepsState(layout: wide)
                        .ouroKeptPage("recipe")
                    }
                }
            }
            .ouroKeepsState()
        }
    }

    /// The window is dragged narrower, so the pane goes, and stays narrow for longer than a layout takes to come.
    @Test(arguments: [false, true]) func aPaneOnlyOneLayoutShowsKeepsItsPlaceUntilItsPageIsLeft(leaves: Bool) async throws {
        let (shell, rows) = (Shell(), Rows())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 700, height: 400), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: PaneShells(shell: shell, pane: Page(rows: rows, keeps: true)))
        try await settle(window)
        try scroll(window, to: 900)
        try await settle(window)
        let start = try reading(rows, window)
        #expect(start > 2, "the pane did not scroll")
        for width in stride(from: 650, through: 300, by: -50) {
            window.setContentSize(CGSize(width: width, height: 400))
            try await settle(window, for: 3)
        }
        try await settle(window, for: 300)
        if leaves {
            shell.shown = false
            try await settle(window, for: 10)
            shell.shown = true
            try await settle(window, for: 10)
        }
        rows.tops = [:]
        window.setContentSize(CGSize(width: 700, height: 400))
        try await settle(window)
        let back = try reading(rows, window)
        #expect(leaves ? back < 0.1 : abs(back - start) < 0.15, "at \(back), was at \(start)")
    }

    // MARK: One page that becomes two panes

    final class Frames { var words = CGRect.zero; var rows = CGRect.zero }

    /// A step's words above its rows on a narrow page; each in a pane of its own on a wide one.
    struct StepShells: View {
        let shell: Shell
        let frames: Frames
        /// So short that its pane shows all of it.
        var isShort = false

        private var words: some View {
            Text(String(repeating: "words that wrap ", count: isShort ? 70 : 400))
                .ouroKeepsLine("step")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.words = $0 }
        }

        private var rows: some View {
            VStack(spacing: 0) {
                Color.clear.frame(height: 80)
                ForEach(0..<30) { Color.clear.frame(height: 40).ouroScrollMark($0) }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.rows = $0 }
        }

        var body: some View {
            Group {
                if shell.wide {
                    HStack {
                        ScrollView { rows }.ouroKeepsScroll("page")
                        ScrollView { VStack { Text("Step 1"); words } }.ouroKeepsScroll("words")
                    }
                } else {
                    ScrollView { VStack { Color.clear.frame(height: 30); words; rows } }.ouroKeepsScroll("page")
                }
            }
            .ouroKeepsState(layout: shell.wide)
            .ouroKeptPage("recipe")
        }
    }

    private func scrollers(in view: NSView?) -> [NSScrollView] {
        if let view = view as? NSScrollView { return [view] }
        return view?.subviews.flatMap { scrollers(in: $0) } ?? []
    }

    /// How much of the words is above the top of the window, 0 to 1.
    private func read(_ frames: Frames) -> CGFloat { max(0, -frames.words.minY / frames.words.height) }

    /// Scrolls the pane by its place from the left; the narrow page is the only one.
    private func scroll(_ window: NSWindow, pane: Int, to y: CGFloat) throws {
        try autoreleasepool {
            let panes = scrollers(in: window.contentView).sorted { $0.convert($0.bounds, to: nil).minX < $1.convert($1.bounds, to: nil).minX }
            let view = try #require(panes.indices.contains(pane) ? panes[pane] : nil)
            view.contentView.scroll(to: CGPoint(x: 0, y: y))
            view.reflectScrolledClipView(view.contentView)
        }
    }

    private func swap(_ window: NSWindow, _ shell: Shell, wide: Bool) async throws {
        window.setContentSize(CGSize(width: wide ? 900 : 300, height: 400))
        shell.wide = wide
        try await settle(window, for: 90)
    }

    private func openStep(isShort: Bool = false, scrolledTo y: CGFloat) async throws -> (NSWindow, Shell, Frames) {
        let (shell, frames) = (Shell(), Frames())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: StepShells(shell: shell, frames: frames, isShort: isShort))
        try await settle(window)
        try scroll(window, pane: 0, to: y)
        try await settle(window)
        return (window, shell, frames)
    }

    @Test func aLineIsKeptWhenAPageBecomesTwoPanesAndBack() async throws {
        let (window, shell, frames) = try await openStep(scrolledTo: 700)
        let start = read(frames)
        #expect(start > 0.2, "the page did not scroll")
        for wide in [true, false, true] {
            try await swap(window, shell, wide: wide)
            #expect(abs(read(frames) - start) < 0.03, "wide: \(wide), at \(read(frames)), was at \(start)")
            if wide { #expect(abs(frames.rows.minY) < 1, "the rows were not reached") }
        }
        // Read on in the pane, and the one page follows.
        try scroll(window, pane: 1, to: frames.words.height * 0.6)
        try await settle(window)
        let on = read(frames)
        #expect(on > start + 0.1)
        try await swap(window, shell, wide: false)
        #expect(abs(read(frames) - on) < 0.03, "at \(read(frames)), was at \(on)")
    }

    @Test func aLineIsKeptThroughAPaneThatShowsTheWholeText() async throws {
        let (window, shell, frames) = try await openStep(isShort: true, scrolledTo: 200)
        let start = read(frames)
        #expect(start > 0.1, "the page did not scroll")
        try await swap(window, shell, wide: true)
        #expect(read(frames) == 0 && frames.words.height < 370, "the pane shows it all")
        try await swap(window, shell, wide: false)
        #expect(abs(read(frames) - start) < 0.03, "at \(read(frames)), was at \(start)")
    }

    @Test func theRowsAndTheLineAreBothKept() async throws {
        let (window, shell, frames) = try await openStep(scrolledTo: 700)
        try await swap(window, shell, wide: true)
        // The twelfth row, in the pane beside the words: the one page is where the person last scrolled.
        let row = CGFloat(80 + 40 * 12)
        try scroll(window, pane: 0, to: row)
        try await settle(window)
        try await swap(window, shell, wide: false)
        #expect(abs(frames.rows.minY + row) < 2, "the rows are at \(frames.rows.minY)")
        // Read on after the rows, and the one page is at the line. The rows' pane still has its row.
        try await swap(window, shell, wide: true)
        #expect(abs(frames.rows.minY + row) < 2, "the rows are at \(frames.rows.minY)")
        try scroll(window, pane: 1, to: frames.words.height * 0.5)
        try await settle(window)
        let line = read(frames)
        try await swap(window, shell, wide: false)
        #expect(abs(read(frames) - line) < 0.03, "at \(read(frames)), was at \(line)")
        try await swap(window, shell, wide: true)
        #expect(abs(read(frames) - line) < 0.03, "at \(read(frames)), was at \(line)")
        #expect(abs(frames.rows.minY + row) < 2, "the rows are at \(frames.rows.minY)")
    }

    /// On the one page the rows are below the words, so getting to them scrolls all the words away.
    @Test(arguments: [true, false]) func lookingAtTheRowsKeepsTheLine(readBefore: Bool) async throws {
        let (window, shell, frames) = try await openStep(scrolledTo: 0)
        var line: CGFloat = 0
        if readBefore {
            try await swap(window, shell, wide: true)
            try scroll(window, pane: 1, to: frames.words.height * 0.5)
            try await settle(window)
            line = read(frames)
            #expect(line > 0.2, "the pane did not scroll")
            try await swap(window, shell, wide: false)
            #expect(abs(read(frames) - line) < 0.03, "at \(read(frames)), was at \(line)")
        }
        // Down to the twelfth row in one go: a stop on the way would count as reading there on a machine that stalls.
        try scroll(window, pane: 0, to: 30 + frames.words.height + 80 + 40 * 12)
        try await settle(window)
        let before = frames.rows.minY
        #expect(frames.words.maxY < 0 && before < -400, "the page is not at the rows")
        for wide in [true, false, true] {
            try await swap(window, shell, wide: wide)
            #expect(abs(frames.rows.minY - before) < 2, "wide: \(wide), the rows are at \(frames.rows.minY), were at \(before)")
            if wide { #expect(abs(read(frames) - line) < 0.03, "at \(read(frames)), was at \(line)") }
        }
    }

    /// Stopping to read moves the line; the scroll on to the rows doesn't.
    @Test func aLineReadOnTheWayToTheRowsIsKept() async throws {
        let (keeper, places) = (OuroScrollKeeper(), OuroKeptPlaces())
        func lay(_ y: CGFloat) async throws {
            keeper.pageMoved(top: -y, end: 2000 - y, insets: EdgeInsets(), width: 300, isAtEnd: false)
            keeper.markMoved("row", to: 1100 - y, width: 300)
            keeper.textMoved("line/step", to: -y...(1000 - y), width: 300)
            try await Task.sleep(for: .milliseconds(50))
        }
        keeper.hold("page", inAPage: false, in: places)
        keeper.shows(true)
        // How long each stop counts for is set here, whatever the machine's own stalls.
        keeper.reading = .seconds(600)
        for y in [0, 300, 600] as [CGFloat] { try await lay(y) }
        keeper.reading = .zero
        try await lay(800)
        keeper.reading = .seconds(600)
        for y in [950, 1050, 1200] as [CGFloat] { try await lay(y) }
        #expect(places.scrolls["line/step"]?.line?.read == 0.6)
        #expect(places.scrolls["page"]?.mark == AnyHashable("row"))
        // Back in the text, it is where the page is.
        try await lay(400)
        #expect(places.scrolls["line/step"]?.line?.read == 0.4)
    }

    /// The pane beside the words was left at its top, so only the line says the page is scrolled.
    @Test func aLineTakenOverIsKeptWhenTheWidthChangesAgain() async throws {
        let (window, shell, frames) = try await openStep(scrolledTo: 0)
        try await swap(window, shell, wide: true)
        try scroll(window, pane: 1, to: frames.words.height * 0.5)
        try await settle(window)
        let line = read(frames)
        #expect(line > 0.2, "the pane did not scroll")
        try await swap(window, shell, wide: false)
        #expect(abs(read(frames) - line) < 0.03, "at \(read(frames)), was at \(line)")
        for width in [450, 300] as [CGFloat] {
            window.setContentSize(CGSize(width: width, height: 400))
            try await settle(window, for: 90)
            #expect(abs(read(frames) - line) < 0.03, "\(width) wide, at \(read(frames)), was at \(line)")
        }
    }

    @Test(arguments: [true, false]) func aPullThatSpringsBackIsNotScrolling(springsBack: Bool) async throws {
        let (keeper, places) = (OuroScrollKeeper(), OuroKeptPlaces())
        keeper.hold("page", inAPage: false, in: places)
        keeper.shows(true)
        for (top, pulled) in [(0, 0), (-20, springsBack ? 20 : 0), (0, 0)] as [(CGFloat, CGFloat)] {
            keeper.pageMoved(top: top, end: top + 300, insets: EdgeInsets(), width: 300, isAtEnd: true, pulled: pulled)
            try await Task.sleep(for: .milliseconds(50))
        }
        let place = try #require(places.scrolls["page"])
        #expect((place.scrolled == nil) == springsBack)
    }

    /// The view goes on to show the next step, which starts at its top a moment after its text has come.
    @Test func theNextStepIsNotGivenALineFromTheLast() async throws {
        let (keeper, places) = (OuroScrollKeeper(), OuroKeptPlaces())
        func lay(_ text: String, top: CGFloat, length: CGFloat) async throws {
            keeper.pageMoved(top: top, end: top + length, insets: EdgeInsets(), width: 300, isAtEnd: false)
            keeper.textMoved(text, to: top...(top + length), width: 300)
            try await Task.sleep(for: .milliseconds(50))
        }
        keeper.hold("one", inAPage: false, in: places)
        keeper.shows(true)
        try await lay("line/one", top: 0, length: 1000)
        try await lay("line/one", top: -500, length: 1000)
        // A new width: back at the line, and settled there for its second.
        keeper.pageMoved(top: -500, end: 500, insets: EdgeInsets(), width: 200, isAtEnd: false)
        try await Task.sleep(for: .milliseconds(1200))
        keeper.textGone("line/one")
        keeper.hold("two", inAPage: false, in: places)
        try await lay("line/two", top: -500, length: 1000)
        try await lay("line/two", top: 0, length: 1400)
        let place = try #require(places.scrolls["two"])
        #expect(place.line == nil && place.overall == 0, "at \(place)")
    }

    /// The next step's page was on screen beside this one, read to its middle, when the layout changed.
    @Test func goingOnToAStepReadBeforeStartsAtItsTop() async throws {
        let places = OuroKeptPlaces()
        let preview = OuroScrollKeeper()
        func lay(_ keeper: OuroScrollKeeper, _ text: String, top: CGFloat) async throws {
            keeper.pageMoved(top: top, end: top + 1000, insets: EdgeInsets(), width: 300, isAtEnd: false)
            keeper.textMoved(text, to: top...(top + 1000), width: 300)
            try await Task.sleep(for: .milliseconds(50))
        }
        preview.hold("step two", inAPage: false, in: places)
        preview.shows(true)
        try await lay(preview, "line/two", top: 0)
        try await lay(preview, "line/two", top: -500)
        #expect(places.scrolls["line/two"]?.line?.read == 0.5)
        places.swap()
        let pane = OuroScrollKeeper()
        var moved: [CGFloat] = []
        pane.scroll = { moved.append($0) }
        pane.hold("words one", inAPage: false, in: places)
        pane.shows(true)
        try await lay(pane, "line/one", top: 0)
        pane.textGone("line/one")
        pane.hold("words two", inAPage: false, in: places)
        try await lay(pane, "line/two", top: 0)
        // The pane of its rows has the name that page had.
        let rows = OuroScrollKeeper()
        rows.scroll = { moved.append($0) }
        rows.hold("step one", inAPage: false, in: places)
        rows.shows(true)
        rows.pageMoved(top: 0, end: 1000, insets: EdgeInsets(), width: 300, isAtEnd: false)
        try await Task.sleep(for: .milliseconds(50))
        rows.hold("step two", inAPage: false, in: places)
        rows.pageMoved(top: 0, end: 1200, insets: EdgeInsets(), width: 300, isAtEnd: false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(moved.isEmpty, "scrolled to \(moved)")
        #expect(places.scrolls["line/two"]?.line?.read ?? 0 == 0, "the next layout would open it partway")
    }

    @Test(arguments: [true, false]) func scrollingBackToTheTopIsKept(whenWide: Bool) async throws {
        let (window, shell, frames) = try await openStep(scrolledTo: 700)
        try await swap(window, shell, wide: true)
        if !whenWide {
            try scroll(window, pane: 1, to: frames.words.height * 0.6)
            try await settle(window)
            try await swap(window, shell, wide: false)
        }
        #expect(read(frames) > 0.2, "nothing to go back from")
        try scroll(window, pane: whenWide ? 1 : 0, to: 0)
        try await settle(window)
        try await swap(window, shell, wide: !whenWide)
        #expect(read(frames) == 0, "at \(read(frames))")
    }

    /// The words and the rows side by side in one scroll view when wide, one above the other when narrow.
    struct Columns: View {
        let frames: Frames
        var under = Under()

        @Observable final class Under { var height: CGFloat = 0 }

        var body: some View {
            GeometryReader { size in
                let layout = size.size.width > 600 ? AnyLayout(HStackLayout(alignment: .top)) : AnyLayout(VStackLayout())
                ScrollView {
                    layout {
                        Text(String(repeating: "words that wrap ", count: 600))
                            .ouroKeepsLine("step")
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.words = $0 }
                        VStack(spacing: 0) {
                            ForEach(0..<6) { Color.clear.frame(height: 40).ouroScrollMark($0) }
                            Color.clear.frame(height: 400 + under.height)
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.rows = $0 }
                    }
                }
                .ouroKeepsScroll("page")
            }
        }
    }

    @Test func aLineIsKeptWhenItsRowsComeBesideItAndGoUnderIt() async throws {
        let frames = Frames()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Columns(frames: frames))
        try await settle(window)
        try scroll(window, pane: 0, to: frames.words.height * 0.4)
        try await settle(window)
        let start = read(frames)
        #expect(start > 0.2, "the page did not scroll")
        for width in [900, 300, 900, 300] as [CGFloat] {
            window.setContentSize(CGSize(width: width, height: 400))
            try await settle(window, for: 90)
            #expect(abs(read(frames) - start) < 0.03, "\(width) wide, at \(read(frames)), was at \(start)")
        }
    }

    @Test func aRowBesideTheWordsDoesNotBecomeALineInThem() async throws {
        let (frames, under) = (Frames(), Columns.Under())
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 400), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Columns(frames: frames, under: under))
        try await settle(window)
        // The fourth row, under the words.
        try scroll(window, pane: 0, to: frames.rows.minY + 160)
        try await settle(window)
        #expect(abs(frames.rows.minY + 160) < 2, "the rows are at \(frames.rows.minY)")
        window.setContentSize(CGSize(width: 900, height: 400))
        try await settle(window, for: 90)
        #expect(frames.words.minY < 0 && frames.words.maxY > 0, "the row is not beside the words")
        // The page is laid out again, as when a row is checked off.
        under.height = 30
        try await settle(window)
        window.setContentSize(CGSize(width: 300, height: 400))
        try await settle(window, for: 90)
        #expect(abs(frames.rows.minY + 160) < 2, "the rows are at \(frames.rows.minY)")
    }

    @Test func withoutItThePlaceIsLost() async throws {
        let (window, shell, rows) = try await open(keeps: false)
        rows.tops = [:]
        shell.wide = true
        try await settle(window)
        #expect(try reading(rows, window) < 0.1, "if SwiftUI keeps the place by itself, ouroKeepsScroll has no reason to exist")
    }
}

/// The field being typed in stays in view on a shorter screen, unless the person had left it or scrolled away from it.
@MainActor @Suite(.serialized) struct KeptFieldTests {
    @Observable final class Form {
        var wide = false
        var nested = false
        /// The field is a header that stays at the top as the page scrolls.
        var pinned = false
        /// The bars are margins of the scroll view's own.
        var margins = false
        /// How tall what is above the field is.
        var above: CGFloat = 300
        var field: CGRect = .zero
        var header: CGRect = .zero
        var focused = false
        var wantsFocus = false
    }

    struct Page: View {
        let form: Form
        @FocusState private var focused: Bool

        private var field: some View {
            TextField("Step", text: .constant("Tear the basil")).focused($focused).frame(height: 40).ouroKeepsFocus($focused, "step")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { form.field = $0 }
        }

        private var above: some View {
            Color.clear.frame(height: form.above).onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { form.header = $0 }
        }

        var body: some View {
            ScrollView {
                if form.pinned {
                    LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
                        Section { VStack(spacing: 0) { above; Color.clear.frame(height: 1600) } } header: { field }
                    }
                } else {
                    VStack(spacing: 0) {
                        above
                        if form.nested { ScrollView { field }.frame(height: 40) } else { field }
                        Color.clear.frame(height: 1600)
                    }
                }
            }
            .contentMargins(.top, form.margins ? 60 : 0)
            .contentMargins(.bottom, form.margins ? 50 : 0)
            .ouroKeepsScroll("page")
            .safeAreaInset(edge: .top, spacing: 0) { Color.gray.frame(height: form.margins ? 0 : 60) }
            .safeAreaInset(edge: .bottom, spacing: 0) { Color.gray.frame(height: form.margins ? 0 : 50) }
            .onChange(of: form.wantsFocus) { _, wants in focused = wants }
            .onChange(of: focused) { _, now in form.focused = now }
        }
    }

    struct Shells: View {
        let form: Form
        var body: some View {
            Group { if form.wide { HStack { Page(form: form) } } else { VStack { Page(form: form) } } }.ouroKeepsState(layout: form.wide)
        }
    }

    /// Without a title bar, a window's fields can't have the focus unless it says so.
    private final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }

    private func settle(_ window: NSWindow, for seconds: Double = 1.2) async throws {
        for _ in 0..<Int(seconds * 50) {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func scroller(in view: NSView?) -> NSScrollView? {
        (view as? NSScrollView) ?? view?.subviews.lazy.compactMap { self.scroller(in: $0) }.first
    }

    /// Where the page is scrolled to, and the field, once a window 700 points tall is 300: 190 of them show, from 60 to 250.
    private func shorter(scrolledTo y: CGFloat, leaves: Double? = nil, nested: Bool = false, pinned: Bool = false, margins: Bool = false, wideHeader: CGFloat = 300, swaps: Bool = true, backAfter: Double? = nil) async throws -> (page: CGFloat, field: CGRect) {
        let form = Form()
        form.nested = nested
        form.pinned = pinned
        form.margins = margins
        let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 700), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Shells(form: form))
        try await settle(window)
        form.wantsFocus = true
        try await settle(window, for: 0.4)
        try #require(form.focused, "the field did not take the focus")
        if y > 0 {
            let view = try #require(scroller(in: window.contentView))
            view.contentView.scroll(to: CGPoint(x: 0, y: y - 60))
            view.reflectScrolledClipView(view.contentView)
        }
        try await settle(window, for: 0.4)
        if let leaves {
            form.wantsFocus = false
            while form.focused { try await settle(window, for: 0.02) }
            // By the clock: on a slow Mac, 0.2 s of short waits took longer than the 0.5 s a field still counts for.
            let left = ContinuousClock.now
            while left.duration(to: .now) < .seconds(leaves) { try await settle(window, for: 0.02) }
        }
        window.setContentSize(CGSize(width: swaps ? 600 : 400, height: 300))
        form.above = wideHeader
        if swaps { form.wide = true }
        if let backAfter {
            try await settle(window, for: backAfter)
            window.setContentSize(CGSize(width: 300, height: 700))
            form.above = 300
            form.wide = false
        }
        try await settle(window, for: 2.5)
        return (60 - form.header.minY, form.field)
    }

    @Test func theFieldComesIntoViewOnAShorterScreen() async throws {
        for (y, swaps) in [(0.0, true), (100, true), (0, false)] {
            let now = try await shorter(scrolledTo: y, swaps: swaps)
            #expect(abs(now.field.maxY - 250) < 2, "from \(y), swaps: \(swaps): just above the bottom bar, not at \(now.field)")
        }
    }

    /// As for something that floats over the page.
    @Test func aMarginOfThePageCoversItToo() async throws {
        #expect(abs(try await shorter(scrolledTo: 100, margins: true).field.maxY - 250) < 2)
        #expect(abs(try await shorter(scrolledTo: 200, margins: true).page - 200) < 2, "the field shows already")
    }

    /// In a wider layout the text above takes fewer lines, and the same way down the page is past the field.
    @Test func theFieldComesOutFromUnderTheTopBar() async throws {
        for margins in [false, true] {
            let now = try await shorter(scrolledTo: 280, margins: margins, wideHeader: 100)
            #expect(abs(now.field.minY - 60) < 2, "margins: \(margins): just under the top bar, not at \(now.field)")
        }
    }

    /// As when a window is dragged wider and straight back.
    @Test func showingTheFieldForAMomentDoesNotLoseThePlace() async throws {
        for swaps in [true, false] {
            let page = try await shorter(scrolledTo: 280, wideHeader: 100, swaps: swaps, backAfter: 0.4).page
            #expect(abs(page - 280) < 2, "swaps: \(swaps): not at \(page)")
        }
    }

    /// It is always at the top, wherever the page is.
    @Test func aFieldThatStaysAtTheTopLeavesThePlaceAlone() async throws {
        // The field is 40 points tall, above what `page` is measured from.
        let now = try await shorter(scrolledTo: 900, pinned: true)
        #expect(abs(now.page - 860) < 2, "not at \(now.page), with the field at \(now.field)")
    }

    /// As the keyboard falls when the phone starts to fold.
    @Test func aFieldLeftJustBeforeStillCounts() async throws {
        #expect(abs(try await shorter(scrolledTo: 100, leaves: 0.2).field.maxY - 250) < 2)
    }

    @Test func otherwiseThePlaceIsKept() async throws {
        #expect(abs(try await shorter(scrolledTo: 200).page - 200) < 2, "the field shows already")
        #expect(abs(try await shorter(scrolledTo: 600).page - 600) < 2, "the person had scrolled away from it")
        #expect(abs(try await shorter(scrolledTo: 100, leaves: 1.2).page - 100) < 2, "the person had left the field")
    }

    /// Its place in the inner one says nothing of the page, which once ran to its end.
    @Test func aFieldInAScrollViewOfItsOwnComesIntoViewToo() async throws {
        let now = try await shorter(scrolledTo: 100, nested: true)
        #expect(abs(now.page - 150) < 2, "not at \(now.page)")
    }
}
#endif
