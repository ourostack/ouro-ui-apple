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
    /// - A tap on the dimmed page, Escape or VoiceOver's escape gesture closes it, and VoiceOver goes back to what
    ///   opened it. Give the content its own Close or Done as well: on a book's page nothing drags it away.
    /// - Inside, close it with `@Environment(\.ouroFoldSheetClose)`, not `\.dismiss`: on a book's page the content is
    ///   not in a presentation of its own, so `dismiss` would act on whatever presented the view behind it.
    /// - Held as a tabletop it is a system sheet with the content's own detents; `.ouroSheet` is the one that rests
    ///   below a tabletop's fold.
    public func ouroFoldSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        surface: Color? = nil,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        modifier(OuroFoldSheetModifier(isPresented: isPresented, surface: surface, onDismiss: onDismiss, sheetContent: content))
    }

    /// ``ouroFoldSheet(isPresented:surface:onDismiss:content:)`` for a sheet about one thing: open while `item` holds
    /// it, and closing sets `item` to nil.
    public func ouroFoldSheet<Item: Identifiable, SheetContent: View>(
        item: Binding<Item?>,
        surface: Color? = nil,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> SheetContent
    ) -> some View {
        ouroFoldSheet(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
                      surface: surface, onDismiss: onDismiss) {
            if let value = item.wrappedValue { content(value).id(value.id) }
        }
    }
}

/// Closes the ``SwiftUICore/View/ouroFoldSheet(isPresented:surface:onDismiss:content:)`` a view is in, whether that is
/// a system sheet or a sheet on a book's page. Outside one it does nothing.
///
/// ```swift
/// @Environment(\.ouroFoldSheetClose) private var close
/// OuroButton("Done") { close() }
/// ```
public struct OuroFoldSheetClose: Sendable {
    let action: @MainActor @Sendable () -> Void

    @MainActor public func callAsFunction() { action() }
}

extension EnvironmentValues {
    /// Closes the fold sheet this view is in; see ``OuroFoldSheetClose``.
    @Entry public var ouroFoldSheetClose = OuroFoldSheetClose(action: {})
}

private struct OuroFoldSheetModifier<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let surface: Color?
    let onDismiss: (() -> Void)?
    let sheetContent: () -> SheetContent
    @Environment(\.ouroFoldPosture) private var posture
    @Environment(\.ouroBookSheetHost) private var bookSheets
    /// What is around the view the sheet is attached to, which a sheet on a book's page is given too, as a system
    /// sheet is.
    @Environment(\.self) private var environment
    @State private var focusReturn = OuroFocusReturn()
    @State private var bookSheet = OuroBookSheetItem()

    private var onBookPage: Bool { bookSheets != nil && posture.book != nil }

    /// Hands the fold reader the sheet as it is now; see `OuroSheetModifier.refreshBookSheet`.
    private func refreshBookSheet() {
        guard isPresented, onBookPage else { return }
        let item = bookSheet
        let environment = self.environment
        let presented = $isPresented
        let close: @MainActor @Sendable () -> Void = { presented.wrappedValue = false }
        item.close = close
        item.make = { page in
            AnyView(OuroFoldSheetCard(page: page, surface: surface, close: close, content: sheetContent)
                .environment(\.self, environment))
        }
        Task { @MainActor in item.tick &+= 1 }
    }

    private func placeBookSheet() {
        guard let bookSheets else { return }
        let was = bookSheets.holds(bookSheet)
        if isPresented, onBookPage { bookSheets.show(bookSheet) } else { bookSheets.hide(bookSheet) }
        if was, !isPresented { focusReturn.restore(); onDismiss?() }
    }

    func body(content: Content) -> some View {
        let _ = refreshBookSheet()
        let onBookPage = self.onBookPage
        let presented = $isPresented
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bookSheet.presenter = $0 }
            .onAppear { placeBookSheet() }
            .onDisappear { bookSheets?.hide(bookSheet) }
            .onChange(of: onBookPage) { placeBookSheet() }
            .onChange(of: isPresented) { _, now in
                if now, onBookPage { focusReturn.remember() }
                placeBookSheet()
            }
            // The system returns focus after its own sheet. (Leaving for a book's page, as the Duo is opened flat
            // with the sheet up, is not closing.)
            .sheet(isPresented: Binding(get: { isPresented && !onBookPage }, set: { if !$0, !onBookPage { isPresented = false } }),
                   onDismiss: { if !isPresented { onDismiss?() } }) {
                sheetContent()
                    .environment(\.ouroFoldSheetClose, OuroFoldSheetClose(action: { presented.wrappedValue = false }))
            }
    }
}

/// An app's own sheet content on a book's page: the page's height, the sheet's surface and corner, and Escape.
private struct OuroFoldSheetCard<Content: View>: View {
    let page: CGFloat
    let surface: Color?
    let close: @MainActor @Sendable () -> Void
    let content: () -> Content
    @Environment(\.ouroTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let palette = OuroSheetPalette(style: OuroHXStyle(theme: theme, scheme: scheme, contrast: contrast))
        let shape = RoundedRectangle(cornerRadius: OuroSheetMetrics.bookCornerRadius, style: .continuous)
        content()
            .environment(\.ouroFoldSheetClose, OuroFoldSheetClose(action: close))
            .frame(maxWidth: .infinity)
            // The page's room, as a sheet with detents takes: the content is the app's, so its height isn't known.
            .frame(height: OuroSheetMetrics.bookHeight([.large], fitted: 0, page: page))
            .background(surface ?? Color(palette.surface), in: shape)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
            // Escape, or Command-period, closes it, as it does a system sheet.
            .background {
                Button(action: close) { EmptyView() }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
    }
}
