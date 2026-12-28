#if canImport(XCTest) && (os(iOS) || os(macOS) || os(visionOS))
import CoreGraphics
public import OuroFeelCore
public import XCTest

extension OuroFeel {
    /// No loose letters in a bar (the content is the canvas): with words scrolled behind a floating bar, none of them show
    /// between its `pieces`. Name the bar's controls, by identifier or label, and call it with the bar up and still.
    /// The frames say where the gaps are, and the picture says what shows in them.
    public func noLooseLetters(between pieces: [String]) -> FeelResult {
        let (window, seen) = seen(Set(pieces))
        // One piece a name: a control can hold an element of the same name.
        var found: [String: FeelElement] = [:]
        for piece in seen where !piece.frame.isEmpty {
            // By the name asked for: one asked for by its label can have an identifier too.
            let name = pieces.contains(piece.key) ? piece.key : piece.label
            if found[name] == nil { found[name] = FeelElement(key: name, type: "piece", frame: piece.frame) }
        }
        let picture = picture()
        let bar = found.values.reduce(CGRect.null) { $0.union($1.frame) }.integral
        let drawn = picture.map { !FeelBar.blank(Self.gray(in: bar, of: $0, window: window)) } ?? false
        let gaps = FeelBar.gaps(Array(found.values)).map { gap in
            var gap = gap
            let area = gap.frame
            let gray = !drawn ? [] : picture.map { Self.gray(in: area, of: $0, window: window) } ?? []
            gap.edges = gray.isEmpty ? nil : FeelBar.edges(gray, width: Int(area.width))
            return gap
        }
        var result = FeelBar.check(gaps, found: found.count, named: pieces.count)
        result.environment = environment
        if !result.passed, let picture {
            XCTContext.runActivity(named: "The picture \(FeelCheck.noLooseLetters.name) judged") { activity in
                #if os(macOS)
                let judged = XCTAttachment(image: NSImage(cgImage: picture, size: .zero))
                #else
                let judged = XCTAttachment(image: UIImage(cgImage: picture))
                #endif
                judged.name = "judged"
                judged.lifetime = .keepAlways
                activity.add(judged)
            }
        }
        return result
    }
}
#endif
