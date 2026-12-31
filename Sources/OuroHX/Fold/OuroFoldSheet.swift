public import SwiftUI

extension View {
    /// Presents a sheet of your own design that follows the fold: a system sheet everywhere, except inside an
    /// ``OuroFoldReader`` that reads a book, where it rests on the page that opened it and never across the fold.
    /// Use it in place of `.sheet(isPresented:)` for a sheet that has its own header and actions; `.ouroSheet` gives
    /// Ouro HX's.
    ///
    /// ```swift
    /// .ouroFoldSheet(isPresented: $picking) {
    ///     PalPicker()
    ///         .presentationDetents([.medium, .large])   // still read when it is a system sheet
    /// }
    /// ```
    ///
    /// - On a book's page the fold reader draws it, since a system sheet is centred on the whole screen: it takes the
    ///   page's height less 8 points above and below (``OuroSheetMetrics/bookHeight(_:fitted:page:)``), on `surface`
    ///   (the theme's sheet surface when nil) with a continuous corner, and only that page is dimmed. Presentation
    ///   modifiers inside (`presentationDetents`, `presentationBackground`) have no effect there.
    /// - On a book's page nothing drags it away, so it has a Close button of its own there: a 44-point target at the
    ///   top, named `closeLabel`, which VoiceOver reads last. Pass nil for `closeLabel` only when the content has
    ///   its own Close, Cancel or Done. A tap on the dimmed page, Escape or VoiceOver's escape gesture closes it too,
    ///   and VoiceOver goes back to what opened it.
    /// - Folding or opening the Duo with the sheet up moves it between a system sheet and the book's page, and the
    ///   content is built again. Hold what the person enters in ``OuroKeptState``, not `@State`; and if your layout
    ///   changes at the fold, hold `isPresented` in it too, or the sheet closes with the layout that opened it.
    /// - Inside, close it with `@Environment(\.ouroFoldSheetClose)`, not `\.dismiss`: on a book's page the content is
    ///   not in a presentation of its own, so `dismiss` would act on whatever presented the view behind it.
    /// - Held as a tabletop it is a system sheet with the content's own detents; `.ouroSheet` is the one that rests
    ///   below a tabletop's fold.
    /// - On a Mac, which has no detents, a list, a scroll view or other content that grows (a `Spacer` makes it grow)
    ///   opens at 460 by 520 points or more. A fixed `frame(width:height:)`, a smaller `frame(maxWidth:maxHeight:)` and a
    ///   larger `frame(minWidth:minHeight:)` are honoured.
    public func ouroFoldSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        surface: Color? = nil,
        closeLabel: String? = "Close",
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        if let closeLabel { OuroAccessibleName.check(closeLabel, as: "ouroFoldSheet's closeLabel") }
        return modifier(OuroFoldSheetModifier(isPresented: isPresented, surface: surface, closeLabel: closeLabel, onDismiss: onDismiss, sheetContent: content))
    }

    /// ``ouroFoldSheet(isPresented:surface:closeLabel:onDismiss:content:)`` for a sheet about one thing: open while `item` holds
    /// it, and closing sets `item` to nil.
    public func ouroFoldSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        surface: Color? = nil,
        closeLabel: String? = "Close",
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        ouroFoldSheet(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
                      surface: surface, closeLabel: closeLabel, onDismiss: onDismiss) {
            if let value = item.wrappedValue { content(value).id(value.id) }
        }
    }
}

/// Closes the ``SwiftUICore/View/ouroFoldSheet(isPresented:surface:closeLabel:onDismiss:content:)`` a view is in, whether that is
/// a system sheet or a sheet on a book's page. Outside one it does nothing.
///
/// ```swift
/// @Environment(\.ouroFoldSheetClose) private var close
/// OuroButton("Done") { close() }
/// ```
public struct OuroFoldSheetClose: Sendable {
    /// The sheet itself, not a closure: a new closure each time the sheet is built can read as a change (#598).
    let sheet: OuroBookSheetItem?

    @MainActor public func callAsFunction() { sheet?.close() }
}

extension EnvironmentValues {
    /// Closes the fold sheet this view is in; see ``OuroFoldSheetClose``.
    @Entry public var ouroFoldSheetClose = OuroFoldSheetClose(sheet: nil)
}

private struct OuroFoldSheetModifier<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let surface: Color?
    let closeLabel: String?
    let onDismiss: (() -> Void)?
    let sheetContent: () -> SheetContent
    @Environment(\.ouroFoldPosture) private var posture
    @Environment(\.ouroBookSheetHost) private var bookSheets
    @Environment(\.ouroKeptStates) private var kept
    @Environment(\.ouroKeptScope) private var outerScope
    @State private var focusReturn = OuroFocusReturn()
    @State private var bookSheet = OuroBookSheetItem()

    private var scope: String { OuroKeptStates.scope(in: outerScope, of: SheetContent.self) }
    private var onBookPage: Bool { bookSheets != nil && posture.book != nil }

    /// Hands the fold reader the sheet as it is now; see `OuroSheetModifier.refreshBookSheet`.
    private func refreshBookSheet() {
        guard isPresented, onBookPage else { return }
        let item = bookSheet
        let scope = self.scope
        item.make = { page in
            AnyView(OuroFoldSheetCard(page: page, surface: surface, closeLabel: closeLabel, sheet: item, content: sheetContent)
                .environment(\.ouroKeptScope, scope)
                .environment(\.ouroSheetCopy, OuroSheetCopy(of: item, onPage: true))
                .environment(\.self, item.around.withLockUnchecked { $0 }))
        }
        Task { @MainActor in item.tick &+= 1 }
    }

    private func placeBookSheet() {
        if isPresented { OuroBookSheetFault.report(modifier: ".ouroFoldSheet", posture: posture, insideReader: bookSheets != nil) }
        let was = bookSheets?.holds(bookSheet) ?? false
        if isPresented, onBookPage { bookSheets?.show(bookSheet); bookSheet.movesToPage() } else { bookSheets?.hide(bookSheet) }
        if isPresented, !onBookPage { bookSheet.movesOffPage() }
        if !isPresented, was || bookSheet.closedUnshown { focusReturn.restore(); reportDismissal() }
    }

    private func reportDismissal() { if bookSheet.takeDismissal() { onDismiss?() } }

    func body(content: Content) -> some View {
        let presented = $isPresented
        let bookSheet = self.bookSheet
        let _ = bookSheet.close = { [weak bookSheet] in presented.wrappedValue = false; bookSheet?.closesNext() }
        let _ = refreshBookSheet()
        let onBookPage = self.onBookPage
        let _ = bookSheet.onPage = onBookPage
        let _ = bookSheet.isPresented = { [presented = $isPresented] in presented.wrappedValue }
        // Read here, so the view is drawn again once the last layout's sheet has gone.
        let waits = bookSheet.waits || bookSheet.waitsUnplaced(behind: kept?.held(scope))
        content
            .ouroKeepsSurroundings(for: bookSheet)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bookSheet.presenter = $0 }
            .onAppear {
                bookSheet.arrives(in: kept?.places)
                if isPresented { bookSheet.opens(after: kept?.hold(scope, bookSheet)) }
                placeBookSheet()
            }
            .onDisappear {
                if bookSheet.ownerWent(open: isPresented) { onDismiss?() }
                if isPresented, let back = bookSheet.handsBack() {
                    _ = kept?.hold(scope, back)
                    if back.onPage { bookSheets?.show(back) }
                }
                bookSheets?.hide(bookSheet)
            }
            .onChange(of: onBookPage) { placeBookSheet() }
            .onChange(of: isPresented) { _, now in
                if now, onBookPage { focusReturn.remember() }
                kept?.forget(scope: scope)
                if now { bookSheet.opens(after: kept?.hold(scope, bookSheet)) } else { bookSheet.closes() }
                placeBookSheet()
            }
            // The system returns focus after its own sheet. (Leaving for a book's page, as the Duo is opened flat
            // with the sheet up, is not closing.)
            .sheet(isPresented: Binding(get: { isPresented && !onBookPage && !waits }, set: { if !$0, !bookSheet.onPage, !bookSheet.gone { isPresented = false; bookSheet.closesNext() } }),
                   onDismiss: { if !isPresented { reportDismissal() } }) {
                sheetContent()
                    .environment(\.ouroFoldSheetClose, OuroFoldSheetClose(sheet: bookSheet))
                    .environment(\.ouroKeptScope, scope)
                    .environment(\.ouroSheetCopy, OuroSheetCopy(of: bookSheet, onPage: false))
                    .ouroMacSheetRoom()
                    .ouroSystemSheet(bookSheet)
            }
    }
}

/// An app's own sheet content on a book's page: the page's height, the sheet's surface and corner, a Close button
/// and Escape.
private struct OuroFoldSheetCard<Content: View>: View {
    let page: CGFloat
    let surface: Color?
    let closeLabel: String?
    let sheet: OuroBookSheetItem
    let content: () -> Content
    @State private var opened = OuroOpenSurface()
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private func close() { sheet.close() }

    var body: some View {
        let palette = OuroSheetPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: OuroSheetMetrics.bookCornerRadius, style: .continuous)
        let _ = opened.close = close
        VStack(spacing: 0) {
            if let closeLabel {
                // In a row of its own, so it never covers the app's content. The disc and target are `.ouroSheet`'s.
                HStack {
                    Spacer(minLength: 0)
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: OuroSheetMetrics.closeGlyph, weight: .semibold))
                            .foregroundStyle(Color(palette.closeMark))
                            .frame(width: OuroSheetMetrics.closeDisc, height: OuroSheetMetrics.closeDisc)
                            .background(Color(palette.closeFill), in: Circle())
                            .frame(width: OuroSheetMetrics.closeTarget, height: OuroSheetMetrics.closeTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.ouroPress)
                    .accessibilityLabel(closeLabel)
                    .accessibilityIdentifier(OuroSheetMetrics.closeIdentifier)
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
            }
            content()
                .environment(\.ouroFoldSheetClose, OuroFoldSheetClose(sheet: sheet))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Read before Close, which is drawn above it, as in `.ouroSheet`. As one group: a scroll view in the
                // content takes no order of its own, so it would be read after Close.
                .accessibilityElement(children: .contain)
                .accessibilitySortPriority(1)
        }
            .accessibilityElement(children: .contain)
            // The page's room, as a sheet with detents takes: the content is the app's, so its height isn't known.
            .frame(height: OuroSheetMetrics.bookHeight([.large], fitted: 0, page: page))
            .background(surface ?? Color(palette.surface), in: shape)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
            .ouroWindow(of: opened)
            .onAppear { opened.open() }
            // Escape, or Command-period, closes it, as it does a system sheet.
            .background {
                Button(action: opened.escape) { EmptyView() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
    }
}
