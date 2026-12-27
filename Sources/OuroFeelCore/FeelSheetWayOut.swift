/// A sheet shows a way out, under your intent is the unit: one you can see, not only a pull down you have to guess at.
///
/// From Poopalz's send sheet (2026-12-25): opened at full height, it showed no grabber and no button that closed it. The
/// models that read its picture noticed; no check did.
public enum FeelSheetWayOut {
    /// `buttons` are the sheet's buttons on screen, by identifier and label. English names only, as in ``FeelWayBack/saysBack(_:)``.
    public static func check(buttons: [(identifier: String, label: String)], grabber: Bool) -> FeelResult {
        let out = buttons.first { FeelWayBack.saysBack($0.identifier, $0.label) || FeelUnasked.putsAway($0.label) }
        let names = buttons.map { $0.label.isEmpty ? $0.identifier : $0.label }
        return FeelResult.judged(
            check: FeelCheck.sheetShowsAWayOut.name,
            passing: out.map { "the sheet shows \"\($0.label.isEmpty ? $0.identifier : $0.label)\"" } ?? "the sheet shows a grabber",
            failing: { _ in "the sheet shows no way out" },
            findings: out != nil || grabber ? [] : [FeelFinding(what: "no grabber and no Close, Cancel or Done button"
                + (names.isEmpty ? "" : "; its buttons are " + names.prefix(6).map { "\"\($0)\"" }.joined(separator: ", ")))])
    }
}
