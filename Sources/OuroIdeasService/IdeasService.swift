import CryptoKit
public import Foundation
public import OuroIdeas
import Synchronization

extension IdeasStore {
    /// A store over Ouro's own small service, which keeps a board for each of our apps:
    ///
    /// ```swift
    /// let ideas = Ideas(words: words, store: .service(board: "poopalz"))
    /// ```
    ///
    /// Nothing is sent until the app loads the board, and nobody needs an account: the first time the service has
    /// something to remember for them, the phone makes itself a random id.
    ///
    /// - Parameters:
    ///   - board: The app's name on the service.
    ///   - version: The app's version, so an idea never reads as in the app before this copy has it.
    ///   - phoneID: Where the phone's id is kept. An app with accounts can keep it with the account instead, so
    ///     somebody's ideas follow them to a new phone. The service keeps one notification address for each id, so
    ///     then ``IdeasPhone/address`` has to be the account's too, as OuroIdeas's Notifications article says. Make a new
    ///     `Ideas` for each account, whose `phoneID` never reads another's, or one person's news can go to the other.
    public static func service(
        board: String,
        version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        phoneID: IdeasPhoneID? = nil,
        at address: URL = URL(string: "https://ideas.ouro.bot")!
    ) -> IdeasStore {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 30
        let session = URLSession(configuration: configuration)
        return service(IdeasService(board: board, version: version, phoneID: phoneID ?? .file(for: board),
                                    given: .file(at: IdeasPhoneID.folder.appending(path: "\(board).news"), isBackedUp: false), address: address) {
            try await session.data(for: $0)
        })
    }

    static func service(_ service: IdeasService) -> IdeasStore {
        var store = IdeasStore(
            load: { try await service.call("GET", id: .ifThere) },
            send: { draft in
                try await service.call("POST", "ideas", body: IdeasService.Send(id: draft.id, words: draft.words, photo: draft.photo))
            },
            yes: { try await service.call("POST", "ideas", $0, "yes") },
            changeWords: { try await service.call("PUT", "ideas", $0, "words", body: ["words": $1]) },
            takeDown: { try await service.takeBack("ideas", $0) },
            takeAllBack: { try await service.takeBack("ideas") },
            want: { try await service.call("PUT", "ideas", $0, "want", body: ["wanted": $1]) },
            report: { let _: IdeasService.Done = try await service.call("POST", "ideas", $0, "report") },
            saw: { let _: IdeasService.Done = try await service.call("POST", "seen", body: ["ideas": $0]) },
            picture: { try await service.picture($0) },
            find: { try await service.call("POST", "find", id: .ifThere, body: ["find": $0]) }
        )
        store.news = { try await service.news($0) }
        store.gaveAddress = { service.gaveAddress }
        return store
    }
}

/// Where a phone's random id is kept. It's the only thing that says which ideas are whose, so treat it like a password:
/// never log it or send it anywhere but the service.
public struct IdeasPhoneID: Sendable {
    /// The id, or nil when there's none yet. Throw when it can't be read just now, so a new one doesn't replace it.
    public var read: @Sendable () throws -> String?
    public var keep: @Sendable (_ id: String) throws -> Void

    public init(read: @escaping @Sendable () throws -> String?, keep: @escaping @Sendable (_ id: String) throws -> Void) {
        self.read = read
        self.keep = keep
    }

    /// A small file with the app's own data. It's in the phone's backup, and an iPhone or iPad
    /// deletes it with the app. A Mac doesn't.
    public static func file(for board: String) -> IdeasPhoneID {
        file(at: folder.appending(path: "\(board).id"))
    }

    static var folder: URL { URL.applicationSupportDirectory.appending(path: "OuroIdeas") }

    static func file(at file: URL, isBackedUp: Bool = true) -> IdeasPhoneID {
        IdeasPhoneID {
            do {
                return try String(contentsOf: file, encoding: .utf8)
            } catch CocoaError.fileReadNoSuchFile {
                return nil
            }
        } keep: { id in
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(id.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            guard !isBackedUp else { return }
            // Each time, because an atomic write makes a new file.
            var file = file, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try file.setResourceValues(values)
        }
    }
}

/// The service's calls, as `docs/idea-board.md` in ourostack/ouro-work-substrate describes them.
final class IdeasService: Sendable {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    struct Send: Encodable {
        var id: String
        var words: String
        /// JSON writes it in base64, as the service reads it.
        var photo: Data?
    }

    struct News: Encodable {
        var to: String?

        /// Nowhere is a null, which the service tells apart from nothing said.
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(to, forKey: .to)
        }

        private enum CodingKeys: CodingKey { case to }
    }

    /// An answer with nothing in it to show.
    struct Done: Decodable {}

    enum Phone { case made, ifThere }

    private struct Refused: Decodable { var code: String }

    private let board: URL
    private let version: String?
    private let phoneID: IdeasPhoneID
    /// The ids this copy gave a notification address for, one on each line, because an app can have several accounts.
    /// Each is a hash, because the id may be kept somewhere safer.
    private let given: IdeasPhoneID
    /// This phone's own disk. The hash holds it too, so what a new phone copies from an old one means nothing there.
    private let disk: String
    private let making = Mutex(())
    private let fetch: Fetch

    init(board: String, version: String?, phoneID: IdeasPhoneID, given: IdeasPhoneID, disk: String = IdeasService.thisDisk,
         address: URL, fetch: @escaping Fetch) {
        self.board = address.appending(path: "v1/boards").appending(path: board)
        self.version = version
        self.phoneID = phoneID
        self.given = given
        self.disk = disk
        self.fetch = fetch
    }

    func call<Answer: Decodable>(_ method: String, _ path: String..., id: Phone = .made) async throws -> Answer {
        try await call(method, path, id: id, body: nil)
    }

    func call<Answer: Decodable>(_ method: String, _ path: String..., id: Phone = .made, body: some Encodable) async throws -> Answer {
        try await call(method, path, id: id, body: try JSONEncoder().encode(body))
    }

    /// Deletes what the phone sent. One with no id never sent anything.
    func takeBack(_ path: String...) async throws {
        guard let id = try phoneID.read() else { return }
        let _: Done = try await call("DELETE", path, id: .ifThere, body: nil)
        // With everything gone, the service has forgotten the address too.
        if path.count == 1 { try? remember(id, gave: false) }
    }

    /// Says where the phone's notifications go. One with no id has nothing to be told about.
    func news(_ address: String?) async throws {
        if let address {
            assert(address.wholeMatch(of: /[A-Za-z0-9_-]{32,200}/) != nil, "The service takes 32 to 200 letters, digits, - or _.")
        }
        guard let id = try phoneID.read() else { return }
        let gave = gaveAddress
        // Before it's sent, because it can arrive with no answer back.
        if address != nil { try remember(id, gave: true) }
        do {
            let _: Done = try await call("PUT", "news", id: .ifThere, body: News(to: address))
        } catch let refusal as IdeasRefusal {
            if address != nil, !gave { try? remember(id, gave: false) }
            throw refusal
        }
        if address == nil { try remember(id, gave: false) }
    }

    var gaveAddress: Bool {
        guard let id = try? phoneID.read(), let hashes = try? remembered() else { return false }
        return hashes.contains(hash(id))
    }

    private func remembered() throws -> [String] { try given.read()?.split(separator: "\n").map(String.init) ?? [] }

    private func remember(_ id: String, gave: Bool) throws {
        let hash = hash(id)
        let others = try remembered().filter { $0 != hash }
        try given.keep((others + (gave ? [hash] : [])).joined(separator: "\n"))
    }

    private func hash(_ id: String) -> String {
        SHA256.hash(data: Data("\(id) \(disk)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static var thisDisk: String {
        (try? URL.homeDirectory.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString ?? ""
    }

    /// A picture's name is its whole address, which nobody can guess, so it's fetched without the phone's id. One
    /// anywhere else isn't the service's.
    func picture(_ name: String) async throws -> Data {
        guard let url = URL(string: name), url.scheme == board.scheme, url.host() == board.host(), url.port == board.port else {
            throw URLError(.badURL)
        }
        let (data, response) = try await fetch(URLRequest(url: url))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private func call<Answer: Decodable>(_ method: String, _ path: [String], id: Phone, body: Data?) async throws -> Answer {
        var url = path.reduce(board) { $0.appending(path: $1) }
        if let version { url.append(queryItems: [URLQueryItem(name: "version", value: version)]) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        if let id = try id == .made ? madeID() : phoneID.read() {
            request.setValue("Bearer \(id)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await fetch(request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw URLError(.badServerResponse) }
        if (200..<300).contains(status) { return try JSONDecoder().decode(Answer.self, from: data) }
        // Only the service itself says no. A hotel's sign-in page or a server that's down isn't an answer.
        guard (400..<500).contains(status), let refused = try? JSONDecoder().decode(Refused.self, from: data) else {
            throw URLError(.badServerResponse)
        }
        throw IdeasRefusal(Self.says(refused.code))
    }

    /// The phone's id, made the first time it's needed. Two calls at once get the same one.
    private func madeID() throws -> String {
        try making.withLock { _ in
            if let id = try phoneID.read() { return id }
            let id = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
            try phoneID.keep(id)
            return id
        }
    }

    /// What the person reads for each of the service's refusals.
    static func says(_ code: String) -> String {
        switch code {
        case "answered": "There's an answer already, so send that as a new idea."
        case "not_asked": "This changed since you last looked."
        case "not_found": "That idea isn't here any more."
        case "taken_back": "You took that idea back. Write it again to send it."
        case "stopped": "You can't send ideas any more, because of something you sent."
        case "bad_words": "That's too long to send. Make it shorter and send it again."
        case "bad_photo", "too_big": "That photo can't be sent. Try another one."
        default: "That can't be sent. Update the app and try again."
        }
    }
}
