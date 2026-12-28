@testable import OuroHX
import SwiftUI
import Testing

private let styles: [(String, OuroHXStyle)] = OuroThemeName.allCases.flatMap { name in
    [ColorScheme.light, .dark].flatMap { scheme in
        [ColorSchemeContrast.standard, .increased].map { contrast in
            ("\(name.rawValue) \(scheme == .dark ? "dark" : "light")\(contrast == .increased ? " increased" : "")",
             OuroHXStyle(theme: OuroTokens.theme(name), scheme: scheme, contrast: contrast))
        }
    }
}

private func ratio(_ a: Color.Resolved, _ b: Color.Resolved) -> Double { OuroColor.contrastRatio(a, b) }
private func text(_ style: OuroHXStyle) -> Double { style.contrast == .increased ? 7 : 5 }
private func graphic(_ style: OuroHXStyle) -> Double { 2.99 }

// MARK: OuroSidebar

@Suite struct OuroSidebarTests {
    @Test func aRowIsATouchTargetAndTheSidebarIsSixteenRem() {
        #expect(OuroSidebarMetrics.rowHeight(.touch) == 44)
        #expect(OuroSidebarMetrics.width == 256)
        #expect(OuroSidebarMetrics.railWidth < OuroSidebarMetrics.width)
    }

    @Test func aBadgeIsReadAfterTheLabel() {
        #expect(OuroSidebarMetrics.name("Inbox", badge: "12") == "Inbox, 12")
        #expect(OuroSidebarMetrics.name("Inbox", badge: " ") == "Inbox")
        #expect(OuroSidebarMetrics.name("Inbox", badge: nil) == "Inbox")
    }

    @Test func itCollapsesToARailExceptOnAPhone() {
        #expect(OuroSidebarMetrics.isRail(collapsed: true, compactWidth: false))
        #expect(!OuroSidebarMetrics.isRail(collapsed: true, compactWidth: true))
        #expect(!OuroSidebarMetrics.isRail(collapsed: false, compactWidth: false))
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroSidebarPalette(style: style)
            #expect(ratio(p.label, p.surface) >= text(style), "\(name) label")
            #expect(ratio(p.muted, p.surface) >= text(style), "\(name) muted")
            #expect(ratio(p.currentLabel, p.currentFill) >= text(style), "\(name) current page")
            #expect(ratio(p.badgeLabel, p.badgeFill) >= text(style), "\(name) badge")
            #expect(ratio(p.bar, p.currentFill) >= graphic(style), "\(name) bar")
        }
    }
}

// MARK: OuroConversationList

@Suite struct OuroConversationListTests {
    private let items = [
        OuroConversation("Ana", id: 1, section: "pinned"),
        OuroConversation("Ben", id: 2),
        OuroConversation("Cy", id: 3, section: "gone"),
        OuroConversation("Di", id: 4, section: "pinned"),
    ]

    @Test func rowsWithoutASectionComeFirstAndNoConversationIsLost() {
        let groups = OuroConversationListMetrics.groups(items, sections: [OuroConversationSection(id: "pinned", title: "Pinned")])
        #expect(groups.map { $0.section?.id } == [nil, "pinned"])
        #expect(groups[0].items.map(\.id) == [2, 3])
        #expect(groups[1].items.map(\.id) == [1, 4])
    }

    @Test func arrowsStopAtTheEndsAndHomeAndEndJump() {
        typealias M = OuroConversationListMetrics
        #expect(M.target(from: nil, count: 3, .next) == 0)
        #expect(M.target(from: 1, count: 3, .next) == 2)
        #expect(M.target(from: 2, count: 3, .next) == 2)
        #expect(M.target(from: 0, count: 3, .previous) == 0)
        #expect(M.target(from: nil, count: 3, .previous) == 2)
        #expect(M.target(from: 1, count: 3, .first) == 0)
        #expect(M.target(from: 1, count: 3, .last) == 2)
        #expect(M.target(from: 0, count: 0, .next) == nil)
    }

    @Test func aRowIsReadTitleUnreadTimeThenWords() {
        let name = OuroConversationListMetrics.name(title: "Ana Lind", unread: true, unreadCount: 3, time: "9:41 AM", preview: "Lunch?", draft: nil, draftLabel: "Draft:")
        #expect(name == "Ana Lind, 3 unread, 9:41 AM, Lunch?")
        let draft = OuroConversationListMetrics.name(title: "Ana", unread: false, unreadCount: nil, time: nil, preview: "Hi", draft: "On my way", draftLabel: "Draft:")
        #expect(draft == "Ana, Draft: On my way")
    }

    @Test func aCountMarksARowUnread() {
        #expect(OuroConversation("A", id: 1, unreadCount: 2).unread)
        #expect(!OuroConversation("A", id: 1, unreadCount: 0).unread)
    }

    @Test func aRowIsATouchTargetAndCompactDropsThePreview() {
        for density in OuroConversationDensity.allCases {
            #expect(OuroConversationListMetrics.rowHeight(density, input: .touch) >= 44)
        }
        #expect(OuroAvatarMetrics.side(OuroConversationListMetrics.avatarSize(.compact)) < OuroAvatarMetrics.side(OuroConversationListMetrics.avatarSize(.comfortable)))
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroConversationListPalette(style: style)
            for (surface, place) in [(p.surface, "page"), (p.currentFill, "open row")] {
                #expect(ratio(p.title, surface) >= text(style), "\(name) title on the \(place)")
                #expect(ratio(p.secondary, surface) >= text(style), "\(name) preview on the \(place)")
                #expect(ratio(p.draft, surface) >= text(style), "\(name) draft on the \(place)")
                #expect(ratio(p.dot, surface) >= graphic(style), "\(name) unread dot on the \(place)")
            }
            #expect(ratio(p.heading, p.surface) >= text(style), "\(name) heading")
            #expect(ratio(p.bar, p.currentFill) >= graphic(style), "\(name) bar")
        }
    }
}

// MARK: OuroMessage and OuroMessageList

@Suite struct OuroMessageTests {
    @Test func layoutLandsOnWholePixels() {
        for scale in [CGFloat(1), 2, 3] {
            let width = OuroMessageMetrics.limit(available: 337.3, scale: scale)
            #expect((width * scale).rounded() == width * scale, "width at \(scale)x")
            let height = OuroMessageMetrics.snapUp(41.13, scale: scale)
            #expect((height * scale).rounded() == height * scale && height >= 41.13, "height at \(scale)x")
        }
        #expect(OuroMessageMetrics.limit(available: 2000, scale: 2) == OuroMessageMetrics.maxWidth)
    }

    @Test func theUsersSitAtTheEndAndRepliesAtTheStartInBothDirections() {
        #expect(OuroMessageMetrics.sitsAtRight(.user, leftToRight: true))
        #expect(!OuroMessageMetrics.sitsAtRight(.assistant, leftToRight: true))
        #expect(!OuroMessageMetrics.sitsAtRight(.user, leftToRight: false))
        #expect(OuroMessageMetrics.sitsAtRight(.assistant, leftToRight: false))
        #expect(!OuroMessageMetrics.sitsAtRight(.system, leftToRight: true))
    }

    @MainActor @Test func theUsersBubbleIsDrawnAtTheEndInBothDirections() throws {
        for (direction, end) in [(LayoutDirection.leftToRight, 1), (.rightToLeft, 0)] {
            let renderer = ImageRenderer(content: message().frame(width: 300).environment(\.layoutDirection, direction))
            let image = try #require(renderer.cgImage)
            var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let context = try #require(CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            var ink = [0, 0]
            for i in stride(from: 3, to: pixels.count, by: 4) where pixels[i] > 0 { ink[(i / 4 % image.width) * 2 / image.width] += 1 }
            #expect(ink[end] > 0 && ink[1 - end] == 0, "\(direction): \(ink)")
        }
    }

    /// Its status is pulled up against the bubble, as far as the buttons' empty room beside "Not sent" reaches.
    @MainActor @Test func aStatusWithNoButtonStaysClearOfItsBubble() throws {
        func height(_ message: OuroMessage<Text, EmptyView>) throws -> Int { try #require(ImageRenderer(content: message.frame(width: 300)).cgImage).height }
        #expect(try height(message().unconfirmed(true)) >= height(message()) + 36)
    }

    @MainActor @Test func aPictureNeedsNoName() throws {
        let red = ImageRenderer(content: Color(red: 1, green: 0, blue: 0).frame(width: 8, height: 8))
        let picture = Image(decorative: try #require(red.cgImage), scale: 1)
        let drawn = try #require(ImageRenderer(content: OuroAvatar(name: nil, image: picture, alt: "", shape: .agent)).cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(drawn, in: CGRect(x: -drawn.width / 2, y: -drawn.height / 2, width: drawn.width, height: drawn.height))
        #expect(pixel[0] > 200 && pixel[1] < 80 && pixel[2] < 80, "\(pixel)")
    }

    /// #438: with no name, a symbol or initials draw as they would with one; only an avatar with nothing to draw is a placeholder.
    @MainActor @Test func aSymbolOrInitialsNeedNoName() throws {
        func pixels(name: String?, initials: String? = nil, systemImage: String? = nil) throws -> Data {
            let avatar = OuroAvatar(name: name, initials: initials, systemImage: systemImage, alt: "")
            return try #require(ImageRenderer(content: avatar).cgImage?.dataProvider?.data as Data?)
        }
        let placeholder = try pixels(name: nil)
        let symbol = try pixels(name: nil, systemImage: "person.fill")
        let initials = try pixels(name: nil, initials: "AL")
        #expect(symbol != placeholder)
        #expect(symbol == (try pixels(name: "", systemImage: "person.fill")))
        #expect(initials != placeholder)
        #expect(initials == (try pixels(name: "", initials: "AL")))
        for blank in ["", "  "] {
            #expect(try pixels(name: nil, initials: blank) == placeholder, "initials \"\(blank)\"")
            #expect(try pixels(name: "Ana Lind", initials: blank) == (try pixels(name: "Ana Lind")), "initials \"\(blank)\"")
        }
    }

    /// Numbers SwiftUI gave for lists scrolled to their end between a 68-point and a 48-point bar.
    @Test func aBarAboveTheListDoesNotHideItsEnd() {
        #expect(OuroMessageMetrics.isAtEnd(offset: 448, container: 384, content: 900, topInset: 68))
        #expect(OuroMessageMetrics.isAtEnd(offset: -68, container: 384, content: 380, topInset: 68))
        #expect(!OuroMessageMetrics.isAtEnd(offset: 300, container: 384, content: 900, topInset: 68))
    }

    @Test func theListFollowsOnlyWhileTheReaderIsAtTheEnd() {
        #expect(OuroMessageMetrics.isAtEnd(offset: 600, container: 400, content: 1000))
        #expect(OuroMessageMetrics.isAtEnd(offset: 590, container: 400, content: 1000))
        #expect(!OuroMessageMetrics.isAtEnd(offset: 300, container: 400, content: 1000))
    }

    @MainActor private func message() -> OuroMessage<Text, EmptyView> { OuroMessage(role: .user) { Text("On my way") } }

    @MainActor @Test func aFailedSendTakesThePlaceOfOneOnItsWayInEitherOrder() {
        #expect(message().delivery == .none)
        #expect(message().pending(true).delivery == .pending)
        #expect(message().pending(true).failed(true, onRetry: {}).delivery == .failed)
        #expect(message().failed(true, onRetry: {}).pending(true).delivery == .failed)
        #expect(message().pending(true).failed(false, onRetry: {}).delivery == .pending)
        #expect(message().pending(false).failed(false, onRetry: {}).delivery == .none)
        #expect(message().unconfirmed(true).pending(true).delivery == .unconfirmed)
        #expect(message().failed(true, onRetry: {}).unconfirmed(true).delivery == .failed)
        #expect(message().unconfirmed(false).pending(true).delivery == .pending)
    }

    @Test func theSenderHearsTheOutcomeOnce() {
        typealias D = OuroMessageDelivery
        let labels = OuroMessageLabels()
        #expect(D.none.announcement(from: .pending, labels: labels) == "Sent")
        #expect(D.failed.announcement(from: .pending, labels: labels) == "Not sent")
        #expect(D.failed.announcement(from: .none, labels: labels) == "Not sent")
        #expect(D.unconfirmed.announcement(from: .pending, labels: labels) == "May not have been sent")
        #expect(D.none.announcement(from: .unconfirmed, labels: labels) == "Sent", "it turned up")
        #expect(D.failed.announcement(from: .unconfirmed, labels: labels) == "Not sent", "it never arrived")
        #expect(D.failed.announcement(from: .failed, labels: labels) == nil)
        #expect(D.none.announcement(from: .failed, labels: labels) == nil, "deleted or cleared, not sent")
        #expect(D.pending.announcement(from: .failed, labels: labels) == nil, "the clock says it, once it shows")
    }

    @Test func theClockWaitsASecondFromTheSendNotFromTheDrawing() {
        let now = Date(timeIntervalSince1970: 1000)
        #expect(OuroMessageMetrics.pendingWait(since: nil, before: nil, now: now) == .seconds(1))
        #expect(OuroMessageMetrics.pendingWait(since: now.addingTimeInterval(-0.25), before: nil, now: now) == .milliseconds(750))
        #expect(OuroMessageMetrics.pendingWait(since: now.addingTimeInterval(-60), before: nil, now: now) == .zero, "drawn again by a list")
        #expect(OuroMessageMetrics.pendingWait(since: now.addingTimeInterval(-60), before: .pending, now: now) == .zero, "back on screen")
        #expect(OuroMessageMetrics.pendingWait(since: now.addingTimeInterval(-60), before: .failed, now: now) == .seconds(1), "a retry is heard, even with the first try's time")
        #expect(OuroMessageMetrics.pendingWait(since: now.addingTimeInterval(60), before: nil, now: now) == .seconds(1), "a clock that is ahead")
    }

    @Test func aBylineNamesWhoAndWhen() {
        #expect(OuroMessageMetrics.byline(name: "Grace", time: "9:41 AM") == "Grace, 9:41 AM")
        #expect(OuroMessageMetrics.byline(name: nil, time: "9:41 AM") == "9:41 AM")
        #expect(OuroMessageMetrics.byline(name: "", time: nil) == nil)
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroMessagePalette(style: style)
            #expect(ratio(p.userLabel, p.userFill) >= text(style), "\(name) the user's words")
            #expect(ratio(p.jumpLabel, p.jumpFill) >= text(style), "\(name) jump to latest")
            #expect(ratio(p.ring, p.surface) >= graphic(style), "\(name) focus ring")
            #expect(ratio(p.body, p.surface) >= text(style), "\(name) reply")
            #expect(ratio(p.meta, p.surface) >= text(style), "\(name) time")
            #expect(ratio(p.system, p.surface) >= text(style), "\(name) system note")
            #expect(ratio(p.dots, p.surface) >= graphic(style), "\(name) typing dots")
            #expect(ratio(p.failed, p.surface) >= text(style), "\(name) not sent")
            #expect(ratio(p.retry, p.surface) >= text(style), "\(name) retry")
        }
    }
}

// MARK: OuroComposer

@Suite struct OuroComposerTests {
    @Test func returnSendsAndShiftReturnStartsALine() {
        typealias M = OuroComposerMetrics
        #expect(M.returnAction(shift: false, command: false, sendOn: .enter) == .send)
        #expect(M.returnAction(shift: true, command: false, sendOn: .enter) == .newline)
        #expect(M.returnAction(shift: false, command: false, sendOn: .modEnter) == .newline)
        #expect(M.returnAction(shift: false, command: true, sendOn: .modEnter) == .send)
        #expect(M.returnAction(shift: true, command: true, sendOn: .modEnter) == .newline)
    }

    @Test func sendNeedsWordsAndNoReasonAndNoReplyInFlight() {
        typealias M = OuroComposerMetrics
        #expect(M.canSend(text: "Hi", disabledReason: nil, responding: false))
        #expect(!M.canSend(text: " \n ", disabledReason: nil, responding: false))
        #expect(!M.canSend(text: "Hi", disabledReason: "You're offline.", responding: false))
        #expect(!M.canSend(text: "Hi", disabledReason: nil, responding: true))
        #expect(M.outgoing("  Hi\n") == "Hi")
    }

    @Test func theButtonsAreTouchTargets() {
        #expect(OuroComposerMetrics.minHeight(.touch) >= 44)
        #expect(OuroComposerMetrics.buttonSide <= OuroComposerMetrics.minHeight(.touch))
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroComposerPalette(style: style)
            #expect(ratio(p.text, p.surface) >= text(style), "\(name) text")
            #expect(ratio(p.placeholder, p.surface) >= text(style), "\(name) placeholder")
            #expect(ratio(p.sendLabel, p.sendFill) >= text(style), "\(name) send arrow")
            #expect(ratio(p.stopLabel, p.stopFill) >= text(style), "\(name) stop square")
            #expect(ratio(p.frame, p.surface) >= graphic(style), "\(name) frame")
            #expect(ratio(p.ring, p.surface) >= graphic(style), "\(name) focus ring")
            #expect(ratio(p.sendFill, p.surface) >= graphic(style), "\(name) send button")
        }
    }
}

// MARK: OuroReactionBar

@Suite struct OuroReactionBarTests {
    private let like = OuroReaction(key: "like", emoji: "👍", name: "Like", count: 3)
    private let mine = OuroReaction(key: "heart", emoji: "❤️", name: "Heart", count: 1, mine: true)

    @Test func aReactionIsNamedWithItsCount() {
        #expect(OuroReactionBarMetrics.name(like, readOnly: false) == "Like, 3")
        #expect(OuroReactionBarMetrics.name(mine, readOnly: true) == "Heart, 1, including you")
        #expect(OuroReactionBarMetrics.name(mine, readOnly: false) == "Heart, 1")
        #expect(OuroReactionBarMetrics.name(OuroReaction(key: "x", emoji: "x"), readOnly: false) == "x")
    }

    @Test func aPressAnnouncesWhatTheAppWillDo() {
        #expect(OuroReactionBarMetrics.announcement(for: like) == "Added Like")
        #expect(OuroReactionBarMetrics.announcement(for: mine) == "Removed Heart")
    }

    @Test func aQuickReactionAlreadyCountedShowsOnlyOnce() {
        let quick = [OuroReaction(key: "like", emoji: "👍", name: "Like"), OuroReaction(key: "party", emoji: "🎉", name: "Party")]
        #expect(OuroReactionBarMetrics.shown([like], quick: quick).map(\.key) == ["like", "party"])
    }

    @Test func aReactionIsATouchTarget() {
        #expect(OuroReactionBarMetrics.targetHeight(.touch) == 44)
        #expect(OuroHapticMoment.selected.feedback == .selection)
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroReactionBarPalette(style: style)
            #expect(ratio(p.label, p.fill) >= text(style), "\(name) count")
            #expect(ratio(p.mineLabel, p.mineFill) >= text(style), "\(name) own count")
            #expect(ratio(p.mineEdge, p.mineFill) >= graphic(style), "\(name) own edge")
            #expect(ratio(p.mineEdge, p.surface) >= graphic(style), "\(name) own edge on the page")
        }
    }
}

// MARK: OuroTable

@Suite struct OuroTableTests {
    struct Order: Identifiable { let id: Int; let customer: String; let qty: String }

    private let orders = [
        Order(id: 1, customer: "ben", qty: "10"),
        Order(id: 2, customer: "Ana", qty: "2"),
        Order(id: 3, customer: "Cy", qty: "10"),
    ]
    private var qty: OuroTableColumn<Order> { OuroTableColumn("Qty", sortable: true) { $0.qty } }
    private var customer: OuroTableColumn<Order> { OuroTableColumn("Customer", sortable: true) { $0.customer } }

    @Test func aHeaderSortsAscendingThenReverses() {
        let first = OuroTableMetrics.next(after: nil, pressing: "Qty")
        #expect(first == OuroTableSort(key: "Qty", direction: .ascending))
        #expect(OuroTableMetrics.next(after: first, pressing: "Qty").direction == .descending)
        #expect(OuroTableMetrics.next(after: OuroTableSort(key: "Qty", direction: .descending), pressing: "Qty").direction == .ascending)
        #expect(OuroTableMetrics.next(after: OuroTableSort(key: "Qty", direction: .descending), pressing: "Customer") == OuroTableSort(key: "Customer"))
    }

    @Test func numbersSortAsNumbersAndCaseIsIgnored() {
        #expect(OuroTableMetrics.sorted(orders, by: qty, direction: .ascending).map(\.id) == [2, 1, 3])
        #expect(OuroTableMetrics.sorted(orders, by: qty, direction: .descending).map(\.id) == [1, 3, 2])
        #expect(OuroTableMetrics.sorted(orders, by: customer, direction: .ascending).map(\.id) == [2, 1, 3])
    }

    @Test func aSortValueOverridesTheWords() {
        let byId = OuroTableColumn<Order>("Customer", sortable: true, sortValue: { String($0.id) }) { $0.customer }
        #expect(OuroTableMetrics.sorted(orders, by: byId, direction: .descending).map(\.id) == [3, 2, 1])
    }

    @Test func rowsThatTieKeepTheirOrder() {
        #expect(OuroTableMetrics.sorted(orders, by: OuroTableColumn<Order>("Same", sortable: true) { _ in "x" }, direction: .descending).map(\.id) == [1, 2, 3])
    }

    @Test func voiceOverHearsTheSortAndEachCellWithItsColumn() {
        #expect(OuroTableMetrics.sortValue(.ascending) == "Sorted ascending")
        #expect(OuroTableMetrics.sortValue(nil) == "Not sorted")
        #expect(OuroTableMetrics.announcement(header: "Qty", direction: .descending) == "Sorted by Qty, descending")
        #expect(OuroTableMetrics.cellLabel(header: "Time", text: "20 min", isRowHeader: false) == "Time, 20 min")
        #expect(OuroTableMetrics.cellLabel(header: "Recipe", text: "Pasta", isRowHeader: true) == "Pasta")
    }

    @Test func aRowIsATouchTarget() {
        #expect(OuroTableMetrics.rowHeight(dense: false, input: .touch) >= 44)
        #expect(OuroTableMetrics.rowHeight(dense: true, input: .touch) < OuroTableMetrics.rowHeight(dense: false, input: .touch))
    }

    @Test func everyThemeAndModeReadsAtContrast() {
        for (name, style) in styles {
            let p = OuroTablePalette(style: style)
            for (surface, place) in [(p.surface, "page"), (p.stripe, "striped row")] {
                #expect(ratio(p.header, surface) >= text(style), "\(name) header on the \(place)")
                #expect(ratio(p.cell, surface) >= text(style), "\(name) cell on the \(place)")
                #expect(ratio(p.arrow, surface) >= graphic(style), "\(name) sort arrow on the \(place)")
                #expect(ratio(p.rule, surface) > 1, "\(name) rule on the \(place)")
            }
        }
    }
}

// MARK: Rendering

@Suite @MainActor struct OuroChatSurfaceRenderTests {
    struct Row: Identifiable { let id: Int; let name: String }

    private func renders(_ view: some View, scheme: ColorScheme, typeSize: DynamicTypeSize = .large) -> Bool {
        let framed = view
            .padding(16)
            .frame(width: 390, height: 600)
            .background(Color(OuroInk.r(OuroHXStyle(theme: OuroTokens.pearl, scheme: scheme, contrast: .standard).colors.background)))
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, typeSize)
            .ouroTheme(.pearl)
        return ImageRenderer(content: framed).cgImage != nil
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func everyComponentDrawsInEachScheme(scheme: ColorScheme) {
        for typeSize in [DynamicTypeSize.large, .accessibility5] {
            #expect(renders(OuroSidebar("Main", selection: .constant(1), sections: [OuroSidebarSection("Library", items: [OuroSidebarItem("Inbox", id: 1, systemImage: "tray", badge: "12", items: [OuroSidebarItem("Sent", id: 2)])])], collapsed: .constant(false)), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroSidebar("Main", selection: .constant(Optional<Int>.none), sections: [OuroSidebarSection(items: [OuroSidebarItem("Inbox", id: 1, systemImage: "tray")])], collapsed: .constant(true)), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroConversationList("Chats", items: [OuroConversation("Ana", id: 1, preview: "Lunch?", time: "9:41", unread: true, draft: nil, section: "p"), OuroConversation("Ben", id: 2, draft: "On my way")], sections: [OuroConversationSection(id: "p", title: "Pinned")], selection: .constant(1)), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroConversationList("Chats", items: [OuroConversation("Ana", id: 1)], selection: .constant(Optional<Int>.none), density: .compact), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroMessageList("Chat", announcement: nil) {
                OuroMessage(role: .system) { Text("Today") }
                OuroMessage(role: .user, name: "Ari", time: "9:41") { Text("Hello") }
                OuroMessage(role: .assistant, name: "Ouro", streaming: true) { Text("Hi") } footer: { OuroReactionBar(reactions: [OuroReaction(key: "a", emoji: "👍", name: "Like", count: 2, mine: true)], quick: [OuroReaction(key: "b", emoji: "🎉", name: "Party")], onReact: { _ in }, onMore: {}) }
                OuroMessage(role: .assistant, name: "Ouro", continued: true) { Text("More") }
            }, scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroComposer("Message", text: .constant("Hello"), sendDisabledReason: "You're offline.", onSend: { _ in }) { Image(systemName: "paperclip") } attachments: { Text("file.pdf") }, scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroComposer("Message", text: .constant(""), isResponding: true, onStop: {}, onSend: { _ in }), scheme: scheme, typeSize: typeSize))
            #expect(renders(OuroTable("Rows", columns: [OuroTableColumn("Name", sortable: true) { (row: Row) in row.name }, OuroTableColumn("Id", align: .end) { (row: Row) in "\(row.id)" }], rows: [Row(id: 1, name: "a"), Row(id: 2, name: "b")], defaultSort: OuroTableSort(key: "Name", direction: .descending), striped: true), scheme: scheme, typeSize: typeSize))
        }
    }

    #if os(macOS)
    /// However many lines are typed, the first and last keep the space from the frame that the sides have: three lines sat
    /// 4 points from it. One line keeps its height.
    @Test @MainActor func aComposersLinesKeepClearOfItsFrame() {
        func height(_ lines: Int) -> CGFloat {
            let words = Array(repeating: "words", count: lines).joined(separator: "\n")
            return NSHostingView(rootView: OuroComposer("Message", text: .constant(words)) { _ in }.frame(width: 300)).fittingSize.height
        }
        let line = height(5) - height(4)
        #expect(line > 10)
        #expect(height(3) - 3 * line >= 2 * OuroComposerMetrics.padding, "three lines have \(height(3) - 3 * line) points around them")
        #expect(height(1) == OuroComposerMetrics.minHeight(.current) + 2 * OuroComposerMetrics.verticalPadding)
    }
    #endif
}
