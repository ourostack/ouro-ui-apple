import Foundation
import SwiftUI

/// What to draw on a colour of the app's own, each as `#rrggbb` in lower case. Core's `fillColors` (`src/screen.mts`); its
/// `standard/hx/fills.md` says what each one colours.
///
/// The contrast is in 64-bit floats and everything else in whole numbers, as in core: with 32-bit ones some shades go the other way.
package struct OuroFillColors: Sendable, Equatable {
    /// The colour itself; with more contrast, a shade of it when the words need one.
    package let fill: String
    /// Black or white, whichever reads better.
    package let words: String
    package let hover: String
    package let pressed: String

    /// Whether this is `#` and six hex digits.
    package static func isColor(_ text: String) -> Bool { channels(text) != nil }

    /// Nil when `fill` isn't `#rrggbb`. The words keep 4.5 to 1 on every shade, or 7 with `moreContrast`.
    package init?(_ fill: String, moreContrast: Bool = false) {
        guard let given = Self.channels(fill) else { return nil }
        let isWhite = 1.05 / (Self.light(given) + 0.05) >= (Self.light(given) + 0.05) / 0.05
        func contrast(_ rgb: [Int]) -> Double { isWhite ? 1.05 / (Self.light(rgb) + 0.05) : (Self.light(rgb) + 0.05) / 0.05 }
        // `percent` of the way to `end`, rounded half up.
        func toward(_ rgb: [Int], _ end: Int, _ percent: Int) -> [Int] { rgb.map { ($0 * (100 - percent) + end * percent + 50) / 100 } }
        let (wordsEnd, farEnd) = isWhite ? (255, 0) : (0, 255)
        let least = moreContrast ? 7.0 : 4.5
        var base = given, percent = 1
        while contrast(base) < least {
            base = toward(given, farEnd, percent)
            percent += 1
        }
        // Toward the words, which shows on black and white too, unless they would stop being readable.
        let end = contrast(toward(base, wordsEnd, 16)) >= least ? wordsEnd : farEnd
        self.fill = Self.hex(base)
        words = isWhite ? "#ffffff" : "#000000"
        hover = Self.hex(toward(base, end, 8))
        pressed = Self.hex(toward(base, end, 16))
    }

    /// The colour of one of these.
    static func color(_ hex: String) -> Color {
        let rgb = (channels(hex) ?? [0, 0, 0]).map { Double($0) / 255 }
        return Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    private static func channels(_ text: String) -> [Int]? {
        let all = Array(text.utf8)
        guard all.count == 7, all[0] == UInt8(ascii: "#") else { return nil }
        let digits = all.dropFirst().compactMap { Character(UnicodeScalar($0)).hexDigitValue }
        guard digits.count == 6 else { return nil }
        return [0, 2, 4].map { digits[$0] * 16 + digits[$0 + 1] }
    }

    private static func light(_ rgb: [Int]) -> Double {
        let v = rgb.map { c -> Double in
            let c = Double(c) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
    }

    private static func hex(_ rgb: [Int]) -> String { "#" + rgb.map { String(format: "%02x", $0) }.joined() }
}
