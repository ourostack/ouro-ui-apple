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

    /// The other field is the same one in the sheet's other copy, or one of another sheet's or another row's.
    @Test(arguments: ["copy", "sheet", "row", "copy and a row"]) func focusGoesToTheOtherCopyOfItsSheetOnly(other: String) {
        let (places, row) = (OuroKeptPlaces(), NSObject())
        let mine = OuroSheetCopy(sheet: ObjectIdentifier(old), onPage: false)
        places.field("note", ObjectIdentifier(old), isShown: true, in: mine)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(old), at: now)
        let its = other == "row" ? mine : OuroSheetCopy(sheet: ObjectIdentifier(other == "sheet" ? new : old), onPage: true)
        places.field("note", ObjectIdentifier(new), isShown: true, in: its)
        if other == "copy and a row" { places.field("note", ObjectIdentifier(row), isShown: true, in: mine) }
        places.swap(at: now)
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now)
        places.field("note", ObjectIdentifier(old), isShown: false, at: now)
        #expect(places.focusToReturn("note", at: now) == (other == "copy" ? AnyHashable(true) : nil))
    }

    /// A sheet on a book's page keeps its field through a change of layout. Once the person puts its keyboard away or closes
    /// the sheet, nothing brings the keyboard back (#790).
    @Test(arguments: [false, true]) func aFieldThatStayedAndLostItsFocusIsLeftAlone(closed: Bool) {
        let (places, row) = (OuroKeptPlaces(), NSObject())
        func copy(_ sheet: NSObject) -> OuroSheetCopy { OuroSheetCopy(sheet: ObjectIdentifier(sheet), onPage: true) }
        places.field("note", ObjectIdentifier(old), isShown: true, in: copy(new), at: now)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(old), at: now)
        places.swap(at: now)
        places.field("note", ObjectIdentifier(old), isShown: true, in: copy(row), at: now + .milliseconds(100))
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now + .seconds(2))
        if closed { places.field("note", ObjectIdentifier(old), isShown: false, at: now + .seconds(2)) } else { places.swap(at: now + .seconds(3)) }
        places.field("note", ObjectIdentifier(old), isShown: false, at: now + .milliseconds(3100))
        places.field("note", ObjectIdentifier(new), isShown: true, at: now + .milliseconds(3100))
        #expect(places.focusToReturn("note", at: now + .milliseconds(3100)) == nil)
    }

    /// The Duo is shut while that field has the focus: the next copy gets it.
    @Test func aFieldThatStayedPassesItsFocusOn() {
        let (places, row) = (OuroKeptPlaces(), NSObject())
        func copy(_ sheet: NSObject) -> OuroSheetCopy { OuroSheetCopy(sheet: ObjectIdentifier(sheet), onPage: true) }
        places.field("note", ObjectIdentifier(old), isShown: true, in: copy(new), at: now)
        places.focusMoved("note", to: true, holder: ObjectIdentifier(old), at: now)
        for after in [0.0, 3] {
            places.swap(at: now + .seconds(after))
            if after == 0 { places.field("note", ObjectIdentifier(old), isShown: true, in: copy(row), at: now + .milliseconds(100)) }
        }
        places.focusMoved("note", to: nil, holder: ObjectIdentifier(old), at: now + .milliseconds(3200))
        places.field("note", ObjectIdentifier(old), isShown: false, at: now + .milliseconds(3200))
        places.field("note", ObjectIdentifier(new), isShown: true, at: now + .milliseconds(3300))
        #expect(places.focusToReturn("note", at: now + .milliseconds(3300)) == AnyHashable(true))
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
        var newFocused = false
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

    /// As when a Duo is opened: the sheet is on the page, with its field, before the layout changes, and the system's
    /// sheet has the caret until then (#790).
    struct Copies: View {
        let form: Form
        @FocusState private var old: Bool
        @FocusState private var new: Bool

        private func copy(onPage: Bool) -> OuroSheetCopy { OuroSheetCopy(sheet: ObjectIdentifier(form), onPage: onPage) }

        var body: some View {
            VStack {
                if !form.wide { TextField("Step", text: .constant("basil")).focused($old).ouroKeepsFocus($old, "step").environment(\.ouroSheetCopy, copy(onPage: false)) }
                if form.nested { TextField("Step", text: .constant("basil")).focused($new).ouroKeepsFocus($new, "step").environment(\.ouroSheetCopy, copy(onPage: true)) }
            }
            .onChange(of: form.wantsFocus) { _, wants in old = wants }
            .onChange(of: old) { _, now in form.focused = now }
            .onChange(of: new) { _, now in form.newFocused = now }
            .ouroKeepsState(layout: form.wide)
        }
    }

    @Test func aFieldThereBeforeTheLayoutChangesGetsTheFocus() async throws {
        let form = Form()
        let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 300), styleMask: [], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Copies(form: form))
        try await settle(window)
        form.wantsFocus = true
        try await settle(window, for: 0.4)
        try #require(form.focused, "the field did not take the focus")
        form.nested = true
        try await settle(window, for: 0.4)
        try #require(form.focused && !form.newFocused, "the new field took the focus before the layout changed")
        form.wide = true
        try await settle(window)
        #expect(form.newFocused, "nothing has the focus once the field that had it has gone")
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
