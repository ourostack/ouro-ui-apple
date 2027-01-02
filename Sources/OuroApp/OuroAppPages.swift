import Foundation
import OuroA2UI

/// A page of the system's over the app.
@MainActor protocol OuroAppPage: AnyObject {
    /// What the system has said came of it: `sent`, `closed`, `unknown`, or why it failed. Nil when it has said nothing.
    var said: Result<String, OuroAppFailure>? { get }
    var isOpen: Bool { get }
    /// It has gone, and nobody ever saw it.
    var neverCame: Bool { get }
    /// It may take a while. A page that is still coming closes once it is there. Asking again does no harm.
    func close()
}

extension OuroAppPage {
    var neverCame: Bool { false }
}

/// What a share or a text needs from the system. Tests put their own in its place.
@MainActor protocol OuroAppPageSystem: Sendable {
    /// Nil when nothing can open over the app right now, as while another page is closing.
    func share(text: String?, url: URL?, subject: String?) -> (any OuroAppPage)?
    func canText(_ text: String) -> Bool
    /// Nil as for a share.
    func compose(_ text: String, to: String?) -> (any OuroAppPage)?
    /// False when no app opens it.
    func open(_ link: URL) async -> Bool
}

/// Opens the system's share sheet and its text page, one at a time, and waits until each has gone.
@MainActor final class OuroAppPages {
    /// Tests make these short.
    struct Pace: Sendable {
        var look = Duration.milliseconds(100)
        /// How long the system gets for its last word after its page has gone.
        var lastWord = Duration.seconds(1)
        /// How long to wait for a page before this one to close.
        var turn = Duration.seconds(3)
    }

    private let system: any OuroAppPageSystem
    private let pace: Pace
    private var open: (any OuroAppPage)?

    nonisolated init(system: any OuroAppPageSystem, pace: Pace = Pace()) {
        self.system = system
        self.pace = pace
    }

    nonisolated convenience init() { self.init(system: OuroAppSystem(parts: OuroScreenPlaces())) }

    static func items(_ text: String?, _ url: URL?) -> [Any] { (text.map { [$0] } ?? []) + (url.map { [$0] } ?? []) }

    func run(_ work: OuroAppJob.Work) async throws -> OuroAppValue {
        switch work {
        case .share(let text, let link, let subject):
            let url = link.flatMap(Self.url)
            guard link == nil || url != nil else { throw OuroAppFailure.refused }
            return try await answer { system.share(text: text, url: url, subject: subject) }
        case .compose(let text, let to, let subject):
            if system.canText(text) { return try await answer { system.compose(text, to: to) } }
            try Task.checkCancellation()
            guard let link = Self.link(text, to: to, subject: subject), await system.open(link) else { throw OuroAppFailure.unsupported }
            return "unknown"
        default: throw OuroAppFailure.unsupported
        }
    }

    /// Opens a page again when what it was to open over went before it came.
    private func answer(_ page: () -> (any OuroAppPage)?) async throws -> OuroAppValue {
        let end = ContinuousClock.now + pace.turn
        while true {
            let shown = try await show(page)
            try await wait(for: shown)
            if !shown.neverCame || ContinuousClock.now >= end { return .string(try shown.said?.get() ?? "unknown") }
        }
    }

    /// Opens a page once the one before it has gone. A cancelled one may still be closing, and so may a menu the person pressed this in.
    private func show(_ page: () -> (any OuroAppPage)?) async throws -> any OuroAppPage {
        let end = ContinuousClock.now + pace.turn
        while true {
            try Task.checkCancellation()
            if open?.isOpen != true, let new = page() {
                open = new
                return new
            }
            guard ContinuousClock.now < end else { throw OuroAppFailure.refused }
            try await Task.sleep(for: pace.look)
        }
    }

    /// The page decides when the job ends, not the system's word: the share sheet can speak and stay, and a page can go without a word.
    private func wait(for page: any OuroAppPage) async throws {
        do {
            while page.isOpen { try await Task.sleep(for: pace.look) }
            let end = ContinuousClock.now + pace.lastWord
            while page.said == nil, ContinuousClock.now < end { try await Task.sleep(for: pace.look) }
        } catch {
            page.close()
            Task {
                let end = ContinuousClock.now + pace.turn
                while page.isOpen, ContinuousClock.now < end {
                    try? await Task.sleep(for: pace.look)
                    page.close()
                }
            }
            throw error
        }
        // Another job may have opened one since.
        if open === page { open = nil }
    }

    /// The link as it was given, with only what can't stand in one encoded. `URL(string:)` alone would encode the `%` of an escape again
    /// when the same part of the link also has such a letter.
    static func url(_ link: String) -> URL? {
        guard let start = link.dropFirst("https://".count).firstIndex(where: { "/?#".contains($0) }) else { return URL(string: link) }
        let bytes = Array(link[start...].utf8), kept = Set((letters + "!$&'()*+,;=:@/?").utf8), hex = Set("0123456789abcdefABCDEF".utf8)
        var rest = "", hasFragment = false
        for (place, byte) in bytes.enumerated() {
            let isEscape = byte == UInt8(ascii: "%") && place + 2 < bytes.count && hex.contains(bytes[place + 1]) && hex.contains(bytes[place + 2])
            let opensFragment = byte == UInt8(ascii: "#") && !hasFragment
            if opensFragment { hasFragment = true }
            rest += kept.contains(byte) || isEscape || opensFragment ? String(UnicodeScalar(byte)) : String(format: "%%%02X", byte)
        }
        return URL(string: link[..<start] + rest)
    }

    /// An `sms:` link, or a `mailto:` one for an email address. Everything in it is encoded, so no words can add a field or a second address.
    static func link(_ text: String, to: String?, subject: String?) -> URL? {
        func encoded(_ words: String, keeping kept: String = "") -> String {
            words.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: letters + kept)) ?? ""
        }
        guard let to, to.contains("@") else {
            // A number is written with spaces, brackets and dashes for people only.
            let number = (to ?? "").filter { !$0.isWhitespace && !"()-.".contains($0) }
            return URL(string: "sms:\(encoded(number, keeping: "+"))?body=\(encoded(text))")
        }
        let about = subject.map { "subject=\(encoded($0))&" } ?? ""
        return URL(string: "mailto:\(encoded(to, keeping: "@"))?\(about)body=\(encoded(text))")
    }

    private static let letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"
}
