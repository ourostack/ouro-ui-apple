public import CoreGraphics
import OuroHX

/// What `ouroAccessibilityAudit` excuses beyond the known issues a test names, and nothing else:
///
/// - "Text clipped" on an element wholly inside an `.ouroSheet` drawn at 96% (see
///   `OuroSheetMetrics.isDrawnScaled(closeButtonHeight:)`), which Xcode's audit reads as clipped because of the scale.
/// - "Contrast failed" on page content that an Ouro toast, or its shadow (`OuroToastMetrics.shadowReach`), partly
///   covers: the audit measures the page's words with the toast over them. `toasts` are each toast's own frame (and
///   the region's); words wholly inside any of them are a toast's own, and still fail, unless `toastContents` names
///   the toasts' own elements: then only those are, and page content a toast covers wholly is excused too.
/// - "Contrast failed" on an element mostly off the screen (under the home indicator, barely scrolled into view),
///   whose words the audit cannot see to measure. One more than half on screen still fails.
///
/// An issue of another kind, or one with no element, still fails.
public enum OuroAuditExcuse {
    /// `toastContents`, the frames of the toasts' own elements, when known, lets page content a toast covers wholly
    /// (its title, at the largest sizes) be told from the toast's own words; without them, anything wholly inside a
    /// toast counts as the toast's.
    public static func excuses(_ issue: String, element: CGRect?, scaledSheets: [CGRect], toasts: [CGRect] = [],
                               toastContents: [CGRect]? = nil, screen: CGRect? = nil) -> Bool {
        guard let element, !element.isEmpty else { return false }
        if issue.contains("Text clipped") {
            return scaledSheets.contains { $0.insetBy(dx: -1, dy: -1).contains(element) }
        }
        if issue.contains("Contrast failed") {
            let reach = OuroToastMetrics.shadowReach
            // The region and its shadow, which falls to the sides and below it.
            let underToast = toasts.contains { (region: CGRect) -> Bool in
                let footprint = CGRect(x: region.minX - reach, y: region.minY, width: region.width + 2 * reach, height: region.height + reach)
                return footprint.intersects(element)
            } && !isToastsOwn(element, toasts: toasts, contents: toastContents)
            let offScreen = screen.map { screen in
                let shown = screen.intersection(element)
                return shown.isNull || shown.width * shown.height < element.width * element.height / 2
            } ?? false
            return underToast || offScreen
        }
        return false
    }

    /// Whether an issue only defers to a second pass of the audit rather than failing in the first: "Potentially
    /// inaccessible text" that names no element. The audit reads the screen's words from its pixels and its elements
    /// from the app; on a slow runner the element read can come back empty, and then every word on the screen reads as
    /// text with no element (CI, iOS 26.5, the buttons page at the largest text size, #191). Text that really is
    /// missing from the accessibility tree comes back in the second pass, and fails there.
    ///
    /// So does "Dynamic Type font sizes are partially unsupported": the audit changes the text size and
    /// looks at the words again, and an unchanged buttons page failed it once, title included, on a commit that touched only
    /// the README (CI, iOS 26.5, run 51600877310). Words that really stop growing fail both passes.
    public static func rereads(_ issue: String, element: CGRect?) -> Bool {
        issue.contains("Potentially inaccessible text") && (element?.isEmpty ?? true)
            || issue.contains("Dynamic Type font sizes are partially unsupported")
    }

    private static func isToastsOwn(_ element: CGRect, toasts: [CGRect], contents: [CGRect]?) -> Bool {
        guard let contents else { return toasts.contains { $0.insetBy(dx: -1, dy: -1).contains(element) } }
        return contents.contains { abs($0.minX - element.minX) < 1 && abs($0.minY - element.minY) < 1
            && abs($0.width - element.width) < 1 && abs($0.height - element.height) < 1 }
    }
}
