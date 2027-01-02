import Accelerate
public import CoreGraphics
public import Foundation
import ImageIO

/// What the app drew, picture by picture, while something on it was changed: small colour pictures the recorder inside the
/// app took, one for every frame it could, and what was on screen before and after.
public struct FeelPictures: Codable, Equatable, Sendable {
    public struct Picture: Codable, Equatable, Sendable {
        /// Seconds since the film started.
        public var t: Double
        /// Red, green and blue, a byte each, row by row from the top.
        public var pixels: Data

        public init(t: Double, pixels: Data) {
            self.t = t
            self.pixels = pixels
        }
    }

    /// A thing on screen by name, whether it's chosen, and whether it's in the tab bar.
    public struct Thing: Codable, Equatable, Sendable {
        public var seen: FeelSeen
        public var isChosen: Bool, isTab: Bool

        public init(_ seen: FeelSeen, isChosen: Bool = false, isTab: Bool = false) {
            self.seen = seen
            self.isChosen = isChosen
            self.isTab = isTab
        }
    }

    /// Everything on screen by name, at one time in the film: before anything was changed, just before each turn, and at the end.
    public struct Moment: Codable, Equatable, Sendable {
        public var t: Double
        public var things: [Thing]

        public init(t: Double, things: [Thing]) {
            self.t = t
            self.things = things
        }
    }

    /// Each picture's size in pixels, and the screen's in points.
    public var width: Int, height: Int
    public var screen: CGSize
    public var pictures: [Picture]
    public var moments: [Moment] = []
    /// Reduce Motion is on, so nothing has to move.
    public var isStill = false
    /// The app turned its animations off, as some tests do.
    public var isWithoutAnimations = false
    /// What the recorder turned by itself, by name.
    public var turned: [String] = []
    /// How many more could be turned, but weren't: there was no time, or they had gone.
    public var notTurned = 0
    /// Why the film ended before the test was done, or nil.
    public var ended: String?

    public init(width: Int, height: Int, screen: CGSize, pictures: [Picture] = []) {
        self.width = width
        self.height = height
        self.screen = screen
        self.pictures = pictures
    }

    /// The film in one small file, to hand from the app to the test and to keep beside a report.
    public var packed: Data? {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return (try? encoder.encode(self)).flatMap { try? ($0 as NSData).compressed(using: .lzfse) as Data }
    }

    public init?(packed: Data) {
        guard let data = try? (packed as NSData).decompressed(using: .lzfse) as Data,
              let film = try? PropertyListDecoder().decode(FeelPictures.self, from: data) else { return nil }
        self = film
    }
}

// MARK: A picture moves to the next

/// One picture gives way to another by moving or fading, under motion and chrome never surprise.
///
/// From Poopalz build 76 (2026-12-29): turn its wheel and the picture in the middle was another one, colour, scenery and all,
/// in a single frame. No element moved, so nothing that follows elements could see it.
extension FeelPictures {
    /// A picture that was replaced in one frame: the last picture with the old one, the first with the new, and where.
    public struct Cut: Equatable, Sendable {
        public var from: Int, to: Int
        /// In points.
        public var frame: CGRect
        public var name: String
        /// The whole page was somewhere else when what's on it was read, so it could have jumped there and the picture with it.
        var isOnMovedPage = false
        /// The old picture was already turning into the new one, or the new one went on the same way, so this is a step of a movement.
        var isStep = false
    }

    /// The largest step between two pictures that still tells a cut from a quick movement, in seconds; and the largest just before and
    /// just after it, where a wait only matters when a whole movement fits in it. GitHub's Macs take a picture every 0.05 to 0.07 s.
    static let quick = 0.075, wait = 0.12
    /// How long the old picture held before, and the new one after, in seconds.
    static let held = 0.1
    /// How close in time two steps of one movement are, in seconds. A busy Mac films one drawing of a fade two or three times before the
    /// app gets to the next, and then it looks held (poopalz#822: 0.17 s from one to the next).
    static let stepped = 0.3

    /// Judges the film. It fails when a solid part of the screen, 80 by 80 points or more and at rest, showed another picture
    /// from one frame to the next and kept it. What isn't one, because it should change at once or isn't in place:
    ///
    /// - words, which cover little of the room they take;
    /// - nearly one even colour before or after: a photo that arrives where a blank was, a swatch, a page that empties;
    /// - another tab, or another page: fewer than half of the places on it hold something still;
    /// - most of the screen: other colours for all of it;
    /// - something chosen, or no longer: a card that lights up as you pick it;
    /// - what goes back to how it was within 0.6 s: a press, or a flicker, which has its own check;
    /// - what goes on changing: half of the new picture or more is still so 0.6 s later;
    /// - an edge on its way across: the frames beside it uncover the parts beside it.
    ///
    /// With Reduce Motion on everything passes. When the app drew nothing for over 0.075 s across a change, or 0.12 s just before or after, a
    /// quick movement could have been missed: that is never called a cut, only noted. So is a change that was under way already, or went
    /// on, within 0.3 s: a busy Mac films one drawing of a fade more than once. So is a change on a page that sits elsewhere than when
    /// what's on it was read, as when the film began while the keyboard was still leaving.
    public func picturesMoveOn() -> FeelResult {
        let check = FeelCheck.picturesMoveOn.name
        func judged(_ findings: [FeelFinding], _ passing: String, unsure: Int = 0) -> FeelResult {
            let gaps = zip(pictures, pictures.dropFirst()).map { $1.t - $0.t }.sorted()
            return .judged(check: check, passing: passing, failing: { "\($0) \($0 == 1 ? "picture" : "pictures") hard cut to another" },
                           measures: ["pictures": Double(pictures.count), "typical gap": round3(gaps.isEmpty ? 0 : gaps[gaps.count / 2]),
                                      "widest gap": round3(gaps.last ?? 0), "too slow to tell": Double(unsure)],
                           findings: findings, environment: FeelEnvironment.current(clock: FeelRecording.timedBy))
        }
        if isStill { return judged([], "Reduce Motion is on, so a picture may change at once") }
        if isWithoutAnimations { return judged([.couldNotCheck("the app has its animations turned off (UIView.setAnimationsEnabled(false)), so everything changes at once")], "") }
        guard pictures.count > 2, pictures.allSatisfy({ $0.pixels.count == width * height * 3 }) else {
            return judged([.couldNotCheck("the app recorded no pictures: link OuroFeelRecorderInjectable into the UI tests and launch with OuroFeel.injectedRecorderEnvironment")], "")
        }
        let turnedAll = notTurned > 0 ? [FeelFinding.note("\(notTurned) more could be turned, but the film was over or they had gone by then")] : []
        guard changes() else {
            if isBlank { return judged([Self.blank], "") }
            if let ended { return judged([.couldNotCheck("the film stopped before the test was done: \(ended)")], "") }
            // A slider's knob is less than that, and it isn't a picture either.
            if turned.isEmpty, notTurned == 0 { return judged([.couldNotCheck("nothing as big as a picture changed on screen")], "") }
            let when = turned.isEmpty ? "" : " when \(turned.map { "\"\($0)\"" }.joined(separator: ", ")) was turned"
            return judged(turnedAll, "nothing as big as a picture changed\(when)")
        }
        let cuts = cuts(), sure = cuts.filter(isSure)
        let unsure = cuts.count - sure.count
        var findings = turnedAll
        // The same picture, however often it cut.
        var told: Set<String> = []
        for cut in sure where told.insert(cut.name).inserted {
            findings.append(FeelFinding(what: "\(cut.name) hard cut to another picture at \(FeelResult.number(round3(pictures[cut.to].t))) s: "
                + "\(Int(cut.frame.width)) by \(Int(cut.frame.height)) pt changed in one frame (\(FeelResult.number(round3(gap(cut)))) s), with nothing drawn between"))
        }
        if unsure > 0, sure.isEmpty {
            findings.append(.note("could not tell for \(unsure) \(unsure == 1 ? "change" : "changes"): the app drew too few pictures "
                + "just before, across or just after it, it was changing already or went on, or the whole page moved in the film, so it could have moved"))
        }
        if isBlank, sure.isEmpty { findings.append(Self.blank) }
        if let ended, sure.isEmpty { findings.append(.couldNotCheck("the film stopped before the test was done: \(ended)")) }
        return judged(findings, unsure > 0 ? "no picture was seen to hard cut, but the film can't tell for sure" : "every picture that changed moved or faded into the next", unsure: unsure)
    }

    /// Whether the app came out in one colour at the end, all of it, though there were things on it: something lay over it, and whatever
    /// changed under that wasn't seen.
    private var isBlank: Bool {
        guard moments.last?.things.isEmpty == false, let last = pictures.last?.pixels else { return false }
        return last.elementsEqual(Data(repeatElement(last.prefix(3), count: width * height).joined()))
    }
    private static let blank = FeelFinding.couldNotCheck("the app came out in one colour from edge to edge, so what is on it was not seen")

    /// What was on screen by name before a picture, and after it.
    private func around(_ i: Int) -> (before: [Thing], after: [Thing]) {
        let t = pictures[i].t
        return (moments.last { $0.t < t }?.things ?? moments.first?.things ?? [], moments.first { $0.t >= t }?.things ?? moments.last?.things ?? [])
    }

    private enum Page { case same, moved, another }

    /// Whether it's another page: another tab was picked, or fewer than half of the places on it still hold something: the same name nearby, or
    /// another one in just that place, as when a photo and its date give way to the next. The tabs stay whatever is under them.
    /// Half or more of the names all as far from where they were is the same page moved, as when the keyboard goes.
    private func page(at i: Int) -> Page {
        let (before, after) = around(i)
        let tab = { (things: [Thing]) in things.filter { $0.isTab && $0.isChosen }.map(\.seen.key) }
        if tab(before) != tab(after) { return .another }
        let page = before.filter { !$0.isTab }, later = after.filter { !$0.isTab }
        let there = page.count { one in later.contains { FeelFilm.distance($0.seen.frame, one.seen.frame) <= ($0.seen.key == one.seen.key ? 8 : 2) } }
        guard page.count > 1, there * 2 < page.count else { return .same }
        let named = Dictionary(grouping: later, by: \.seen.key)
        let steps = page.map { one in
            (named[one.seen.key] ?? []).map { CGVector(dx: $0.seen.frame.midX - one.seen.frame.midX, dy: $0.seen.frame.midY - one.seen.frame.midY) }
        }
        let isMoved = steps.joined().contains { step in
            steps.count { $0.contains { abs($0.dx - step.dx) <= 8 && abs($0.dy - step.dy) <= 8 } } * 2 >= page.count
        }
        return isMoved ? .moved : .another
    }

    /// Whether there were pictures enough around a cut to call it one: of the old picture at rest, since the film can start halfway through a
    /// fade; across it, into the last old one, and out of the first new one. After a
    /// wait the old picture can be filmed once more though the change is under way, and one that took long to take shows a later time than its own.
    func isSure(_ cut: Cut) -> Bool {
        !cut.isOnMovedPage && !cut.isStep && gap(cut) <= Self.quick && cut.from > 0 && pictures[cut.from].t - pictures[0].t >= Self.held
            && pictures[cut.from].t - pictures[cut.from - 1].t <= Self.wait
            && (cut.to + 1 == pictures.count || pictures[cut.to + 1].t - pictures[cut.to].t <= Self.wait)
    }

    func gap(_ cut: Cut) -> Double { pictures[cut.to].t - pictures[cut.from].t }

    /// Whether anything as big as a button is ever other than it was at the start.
    private func changes() -> Bool {
        let first = Self.floats(pictures[0])
        return pictures.dropFirst().contains { $0.pixels != pictures[0].pixels && Double(vDSP.sum(Self.changed(first, Self.floats($0), by: 24))) * area >= 1600 }
    }

    /// Points each pixel covers, across and down.
    private var cell: CGSize { CGSize(width: screen.width / Double(width), height: screen.height / Double(height)) }
    private var area: Double { cell.width * cell.height }

    /// 1 for each pixel that differs by more than `limit` in any of its three colours, else 0. By Accelerate, as this runs in
    /// tests built without optimizing, over a hundred million colours.
    private static func changed(_ a: [Float], _ b: [Float], by limit: Float) -> [Float] {
        let apart = vDSP.absolute(vDSP.subtract(a, b))
        var most = [Float](repeating: 0, count: a.count / 3)
        apart.withUnsafeBufferPointer { apart in
            for c in 0..<3 { vDSP_vmax(most, 1, apart.baseAddress! + c, 3, &most, 1, vDSP_Length(most.count)) }
        }
        // One half or minus one half by which side of the limit it's on, then up by a half.
        return vDSP.add(0.5, vDSP.limit(most, limit: limit + 0.5, withOutputConstant: 0.5))
    }

    private static func floats(_ picture: Picture) -> [Float] { vDSP.integerToFloatingPoint([UInt8](picture.pixels), floatingPointType: Float.self) }

    /// The picture before a cut beside the one after, as PNG.
    package func sideBySide(_ cut: Cut) -> Data? {
        let gap = 4, wide = width * 2 + gap
        var pixels = [UInt8](repeating: 128, count: wide * height * 3)
        for (n, index) in [cut.from, cut.to].enumerated() {
            let raw = [UInt8](pictures[index].pixels)
            for y in 0..<height { for x in 0..<(width * 3) { pixels[(y * wide + n * (width + gap)) * 3 + x] = raw[y * width * 3 + x] } }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: wide, height: height, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: wide * 3, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let data = NSMutableData()
        guard let png = CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(png, image, nil)
        return CGImageDestinationFinalize(png) ? data as Data : nil
    }

    /// Every cut, sure or not.
    public func cuts() -> [Cut] {
        guard pictures.count > 2 else { return [] }
        let raw = pictures.map { [UInt8]($0.pixels) }
        // Only those near the one being looked at, as a long film would take hundreds of megabytes.
        var near: [Int: [Float]] = [:]
        func all(_ i: Int) -> [Float] {
            if let known = near[i] { return known }
            let new = Self.floats(pictures[i])
            near[i] = new
            return new
        }
        // For each picture, the pixels that were one thing until it and another from it on.
        var masks: [Int: [Float]] = [:]
        for i in 1..<(pictures.count - 1) where pictures[i].pixels != pictures[i - 1].pixels {
            near = near.filter { $0.key > i - 12 }
            var mask = Self.changed(all(i - 1), all(i), by: 24)
            guard Double(vDSP.sum(mask)) * area >= 1600 else { continue }
            func keep(_ j: Int, as k: Int) {
                guard pictures[j].pixels != pictures[k].pixels else { return }
                mask = vDSP.multiply(mask, vDSP.add(1, vDSP.negative(Self.changed(all(j), all(k), by: 12))))
            }
            // The next picture either side may come later than the rest, but not from before or after a wait, when the page could have been
            // elsewhere: that would hide the change, and `isSure` never calls one beside a wait a cut.
            for j in stride(from: i - 2, through: 0, by: -1) where pictures[i - 1].t - pictures[j].t <= (j == i - 2 ? Self.wait : Self.held) { keep(j, as: i - 1) }
            for j in (i + 1)..<pictures.count where pictures[j].t - pictures[i].t <= (j == i + 1 ? Self.wait : Self.held) { keep(j, as: i) }
            if Double(vDSP.sum(mask)) * area >= 1600 { masks[i] = mask }
        }
        let parts = masks.mapValues(solid)
        return parts.keys.sorted().flatMap { i -> [Cut] in
            // All that changed at once here, so a photo across the middle of a page doesn't make two of it.
            let whole = parts[i]!.reduce(0) { $0 + $1.box(cell).width * $1.box(cell).height }
            guard whole < 0.6 * screen.width * screen.height, case let page = page(at: i), page != .another else { return [] }
            return parts[i]!.compactMap { part in
                guard Double(part.pixels.count) * area >= 0.5 * 6400, case let box = part.box(cell), box.width >= 80, box.height >= 80,
                      isPicture(raw[i - 1], in: part), isPicture(raw[i], in: part),
                      isKept(part, from: i, raw), !isEdge(part, at: i, parts) else { return nil }
                let name = name(box, at: i)
                return name.isChosen ? nil : Cut(from: i - 1, to: i, frame: box, name: name.name, isOnMovedPage: page == .moved, isStep: isStep(part, at: i, raw))
            }
        }
    }

    /// A solid part of the screen.
    private struct Part {
        var pixels: [Int]
        var minX: Int, minY: Int, maxX: Int, maxY: Int

        func box(_ cell: CGSize) -> CGRect {
            CGRect(x: Double(minX) * cell.width, y: Double(minY) * cell.height, width: Double(maxX - minX + 1) * cell.width, height: Double(maxY - minY + 1) * cell.height)
        }
    }

    /// The parts of a mask that hold together once everything thin is taken off, as the strokes of letters are.
    private func solid(_ mask: [Float]) -> [Part] {
        // What has all eight around it.
        var thick = mask
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let by = dy * width + dx, from = max(0, -by), count = mask.count - abs(by)
                guard count > 0 else { return [] }
                thick.withUnsafeMutableBufferPointer { thick in
                    mask.withUnsafeBufferPointer { mask in
                        vDSP_vmin(thick.baseAddress! + from, 1, mask.baseAddress! + from + by, 1, thick.baseAddress! + from, 1, vDSP_Length(count))
                    }
                }
            }
        }
        // The screen's own edge has nothing around it on one side.
        var core = thick.enumerated().map { p, value in value > 0 && p % width > 0 && p % width < width - 1 && p >= width && p < thick.count - width }
        var parts: [Part] = []
        for start in core.indices where core[start] {
            var part = Part(pixels: [], minX: .max, minY: .max, maxX: 0, maxY: 0), queue = [start]
            core[start] = false
            while let p = queue.popLast() {
                let (x, y) = (p % width, p / width)
                part.pixels.append(p)
                // Out by the pixel that was taken off.
                (part.minX, part.minY, part.maxX, part.maxY) = (min(part.minX, x - 1), min(part.minY, y - 1), max(part.maxX, x + 1), max(part.maxY, y + 1))
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] where (0..<width).contains(x + dx) && (0..<height).contains(y + dy) {
                    let next = (y + dy) * width + x + dx
                    if core[next] { core[next] = false; queue.append(next) }
                }
            }
            parts.append(part)
        }
        return parts
    }

    /// Whether there's more there than nearly one colour: a tenth of it or more is well away from the rest. It reads each row from the
    /// part's first pixel to its last, so whoever stands in the middle and didn't change counts, and what's round has no corners.
    private func isPicture(_ pixels: [UInt8], in part: Part) -> Bool {
        var rows: [Int: (first: Int, last: Int)] = [:]
        for p in part.pixels {
            let (x, y) = (p % width, p / width), row = rows[y] ?? (x, x)
            rows[y] = (min(row.first, x), max(row.last, x))
        }
        let places = rows.flatMap { y, row in (row.first...row.last).map { (y * width + $0) * 3 } }
        let kinds = Dictionary(grouping: places) { p in (0..<3).reduce(0) { $0 * 8 + Int(pixels[p + $1]) / 32 } }
        guard let most = kinds.values.max(by: { $0.count < $1.count }) else { return false }
        let colour = (0..<3).map { c in most.reduce(0) { $0 + Int(pixels[$1 + c]) } / most.count }
        return places.count { p in (0..<3).contains { abs(Int(pixels[p + $0]) - colour[$0]) > 48 } } * 10 >= places.count
    }

    /// Whether the new picture stayed: most of it isn't back as it was within 0.6 s, nor is this it going back, and half of it or more is
    /// still so then. A picture you press to change dims first, and fades from there.
    private func isKept(_ part: Part, from i: Int, _ raw: [[UInt8]]) -> Bool {
        func same(_ a: Int, _ b: Int) -> Double {
            Double(part.pixels.count { p in (0..<3).allSatisfy { abs(Int(raw[a][p * 3 + $0]) - Int(raw[b][p * 3 + $0])) <= 12 } }) / Double(part.pixels.count)
        }
        let later = (i + 1..<pictures.count).prefix { pictures[$0].t - pictures[i].t <= 0.6 }, earlier = (0..<i).reversed().prefix { pictures[i].t - pictures[$0].t <= 0.6 }
        return !later.contains { same($0, i - 1) >= 0.8 } && !earlier.contains { same($0, i) >= 0.8 } && later.last.map { same($0, i) >= 0.5 } != false
    }

    /// Whether it's a step of a fade the film shows more of: shortly before, the part went some of the way from the old picture to the new one,
    /// or it went further the same way shortly after.
    private func isStep(_ part: Part, at i: Int, _ raw: [[UInt8]]) -> Bool {
        func step(_ p: Int, into j: Int) -> SIMD3<Float> {
            let now = raw[j], last = raw[j - 1], at = p * 3
            return SIMD3(Float(now[at]), Float(now[at + 1]), Float(now[at + 2])) - SIMD3(Float(last[at]), Float(last[at + 1]), Float(last[at + 2]))
        }
        func size(_ step: SIMD3<Float>) -> Float { (step * step).sum() }
        // A picture that fades in over the old one moves every colour in proportion to how far it has to go, so its steps point the same way:
        // 1 is exactly the same, and both films of Poopalz's wheel are over 0.99. A cut to a third picture points elsewhere, and so does a
        // press that dims the old one, unless the new one is much like the old one in the dark. When the old one fades out as well (#1079),
        // what's behind them shows halfway, and its steps point apart.
        func goesOn(into j: Int) -> Bool {
            // Without the fifth that changed most: somebody moving about in the picture outweighs the first step of a slow fade.
            let steps = part.pixels.map { (way: step($0, into: i), other: step($0, into: j)) }.sorted { size($0.other) < size($1.other) }.prefix(part.pixels.count * 4 / 5)
            let product = steps.reduce(0) { $0 + ($1.way * $1.other).sum() }
            let sizes = steps.reduce(0) { $0 + size($1.way) } * steps.reduce(0) { $0 + size($1.other) }
            return product > 0 && product >= 0.95 * sizes.squareRoot()
        }
        return (1..<i).reversed().prefix { pictures[i].t - pictures[$0].t <= Self.stepped }.contains(where: goesOn)
            || (i + 1..<pictures.count).prefix { pictures[$0].t - pictures[i].t <= Self.stepped }.contains(where: goesOn)
    }

    /// Whether it's a step of something on its way across: this frame and two more close by each changed for good a part that touches the
    /// one before. Two alone are a change in two halves, such as the ground first and whoever stands on it next.
    private func isEdge(_ part: Part, at i: Int, _ parts: [Int: [Part]]) -> Bool {
        func beside(_ part: Part, at i: Int, but skipped: Int) -> [(at: Int, part: Part)] {
            parts.filter { $0.key != i && $0.key != skipped && abs(pictures[$0.key].t - pictures[i].t) <= 0.16 }.flatMap { j, others in
                others.filter { $0.pixels.count * 4 >= part.pixels.count && touches($0, part) }.map { (j, $0) }
            }
        }
        let next = beside(part, at: i, but: i)
        return Set(next.map(\.at)).count >= 2 || next.contains { !beside($0.part, at: $0.at, but: i).isEmpty }
    }

    /// Whether two parts lie edge to edge. Each has lost a pixel all round, so that's three from one to the other. By their pixels, not their
    /// boxes: a ring that turns round a picture doesn't touch it.
    private func touches(_ a: Part, _ b: Part) -> Bool {
        guard a.minX <= b.maxX + 3, a.maxX >= b.minX - 3, a.minY <= b.maxY + 3, a.maxY >= b.minY - 3 else { return false }
        var near = [Bool](repeating: false, count: width * height)
        for p in a.pixels { near[p] = true }
        return b.pixels.contains { p in
            let (x, y) = (p % width, p / width)
            return (max(0, y - 3)...min(height - 1, y + 3)).contains { y in (max(0, x - 3)...min(width - 1, x + 3)).contains { near[y * width + $0] } }
        }
    }

    /// What it's called: the smallest thing before that holds its middle, unless that is many times its size.
    private func name(_ box: CGRect, at i: Int) -> (name: String, isChosen: Bool) {
        let (before, after) = around(i)
        let holding = before.filter { $0.seen.frame.contains(CGPoint(x: box.midX, y: box.midY)) && $0.seen.frame.width * $0.seen.frame.height <= 4 * box.width * box.height }
            .sorted { $0.seen.frame.width * $0.seen.frame.height < $1.seen.frame.width * $1.seen.frame.height }
        // Picked, or not any more.
        let isChosen = holding.contains { one in after.contains { $0.seen.key == one.seen.key && $0.isChosen != one.isChosen && FeelFilm.distance($0.seen.frame, one.seen.frame) <= 8 } }
        guard let one = holding.last(where: { $0.seen.frame.insetBy(dx: -8, dy: -8).contains(box) || $0.seen.frame.width >= box.width * 0.6 }) ?? holding.first else {
            return ("what is at \(Int(box.midX)), \(Int(box.midY))", isChosen)
        }
        return ("\"\(one.seen.key)\"", isChosen)
    }
}
