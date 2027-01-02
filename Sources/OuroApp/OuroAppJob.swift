import Foundation

/// Work an app's shared code asks the host to do. Each is answered once, with an ``OuroAppAnswer``. Core's `Job`.
public struct OuroAppJob: Sendable, Equatable {
    /// Never used twice while the brain lives.
    public var id: String
    public var work: Work
    /// It still runs to its end when the app closes. A save does without asking.
    public var finish: Bool

    public init(id: String, _ work: Work, finish: Bool = false) {
        self.id = id
        self.work = work
        self.finish = finish
    }

    public enum Work: Sendable, Equatable {
        case request(OuroAppRequest)
        /// A path inside the store's files, such as `lists/today.json`.
        case fileRead(path: String)
        /// Replaces the whole file, or leaves the old one.
        case fileWrite(path: String, Data)
        case fileDelete(path: String)
        /// The names of the files right inside a folder, such as `lists`, without the folder and in any order. Folders inside it aren't
        /// listed. An empty one means the files that are in no folder. A folder that was never there has no files.
        case fileList(folder: String)
        case settingRead(key: String)
        case settingWrite(key: String, OuroAppValue)
        /// Takes the setting away, so that reading it fails with `missing`. So does deleting one that isn't there.
        case settingDelete(key: String)
        /// A secret in the Keychain.
        case keyRead(key: String)
        case keyWrite(key: String, Data)
        /// Takes the secret's item out of the Keychain. It fails with `missing` when there is none.
        case keyDelete(key: String)
        case random(count: Int)
        /// One of the actions the app gave ``OuroAppJobs``.
        case action(name: String, OuroAppValue)
        /// Opens the system's share sheet with a text, an `https` link or both. `subject` is used only when it goes as an email.
        ///
        /// It answers `closed` when the person closed it, and otherwise `unknown`: the system doesn't say whether it was sent. One asked
        /// for while another share or text is open, or while the app isn't in front, is `refused`.
        case share(text: String? = nil, url: String? = nil, subject: String? = nil)
        /// Opens a text that's already written, for the person to send. A `to` with an `@` is an email address, any other is a phone
        /// number, and without one the person picks. Where the system has no texts it opens a link to another app instead. `subject` is
        /// used only when it goes as an email.
        ///
        /// It answers `sent`, `closed` or `unknown`. Don't show `unknown` as sent.
        case compose(text: String, to: String? = nil, subject: String? = nil)
        /// The app's own kind of job, named `App.` and then a word, which the app gave ``OuroAppJobs``.
        case app(kind: String, OuroAppValue)
    }
}

/// An HTTP request. The host sends it once.
public struct OuroAppRequest: Sendable, Equatable {
    public var url: String
    public var method: String
    public var headers: [String: String]
    public var body: Data?
    /// An id for a request that may be sent again, so the server drops the repeat. It goes in the `Idempotency-Key` header.
    public var idempotencyKey: String?
    /// Whether it may be sent again. One that may has an ``idempotencyKey``.
    var retryable: Bool

    /// A request to send once only.
    public init(_ method: String, _ url: String, headers: [String: String] = [:], body: Data? = nil) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        retryable = false
    }

    /// A request that may be sent again, which the server knows by its key.
    public init(_ method: String, _ url: String, headers: [String: String] = [:], body: Data? = nil, retryableAs idempotencyKey: String) {
        self.init(method, url, headers: headers, body: body)
        self.idempotencyKey = idempotencyKey
        retryable = true
    }
}

// MARK: What each kind may do

extension OuroAppJob.Work {
    var kind: String {
        switch self {
        case .request: "request"
        case .fileRead: "file-read"
        case .fileWrite: "file-write"
        case .fileDelete: "file-delete"
        case .fileList: "file-list"
        case .settingRead: "setting-read"
        case .settingWrite: "setting-write"
        case .settingDelete: "setting-delete"
        case .keyRead: "key-read"
        case .keyWrite: "key-write"
        case .keyDelete: "key-delete"
        case .random: "random"
        case .action: "action"
        case .share: "share"
        case .compose: "compose"
        case .app(let kind, _): kind
        }
    }

    /// The field of this kind's input that holds bytes.
    static func bytesField(of kind: String?) -> String? {
        switch kind {
        case "file-write", "key-write": "bytes"
        case "request": "body"
        default: nil
        }
    }

    /// The kinds core names, in its order.
    static let kinds = ["request", "file-read", "file-write", "file-delete", "file-list", "setting-read", "setting-write", "setting-delete",
                        "key-read", "key-write", "key-delete", "random", "action", "share", "compose"]

    /// Whether it changes the store. The host keeps the lock while one runs. Core's `STORE_JOBS`.
    var isSave: Bool {
        switch self {
        case .fileWrite, .fileDelete, .settingWrite, .settingDelete, .keyWrite, .keyDelete: true
        default: false
        }
    }

    /// Whether it puts a page of the system's over the app. One is open at a time, for as long as the person likes. Core's `FRONT_JOBS`.
    var opensPage: Bool {
        switch self {
        case .share, .compose: true
        default: false
        }
    }

    /// The failures core lists for this kind. Core's `JOB_ERRORS_BY_KIND`.
    var failures: Set<OuroAppFailure> {
        switch self {
        case .request: [.damaged, .offline, .refused, .timedOut, .cancelled, .unsupported]
        case .fileList: [.damaged, .locked, .refused, .timedOut, .cancelled, .unsupported]
        case .fileDelete, .settingDelete, .keyDelete: [.missing, .locked, .refused, .timedOut, .cancelled, .unsupported]
        case .fileRead, .fileWrite, .settingRead, .settingWrite, .keyRead, .keyWrite:
            [.missing, .damaged, .locked, .refused, .timedOut, .cancelled, .unsupported]
        case .random, .share, .compose: [.refused, .timedOut, .cancelled, .unsupported]
        case .action, .app: Set(OuroAppFailure.allCases)
        }
    }

    /// Why this can't be asked for, or nil when it can.
    var problem: String? {
        func text(_ value: String, _ name: String) -> String? { value.isBlank ? "\(name): expected a non-empty string" : nil }
        switch self {
        case .request(let request):
            if request.retryable, request.idempotencyKey == nil { return "idempotencyKey: required for a retryable request" }
            return text(request.url, "url") ?? text(request.method, "method") ?? request.idempotencyKey.flatMap { text($0, "idempotencyKey") }
                ?? request.headers.keys.lazy.compactMap { text($0, "headers key") }.first
        case .fileRead(let path), .fileWrite(let path, _), .fileDelete(let path): return text(path, "path")
        case .fileList: return nil
        case .settingRead(let key), .settingDelete(let key), .keyRead(let key), .keyWrite(let key, _), .keyDelete(let key): return text(key, "key")
        case .settingWrite(let key, let value): return text(key, "key") ?? value.problem
        case .random(let count): return count > 0 ? nil : "count: expected a positive whole number"
        case .action(let name, let input): return text(name, "name") ?? input.problem
        case .share(let words, let url, let subject):
            if words == nil, url == nil { return "expected a text or a url" }
            if let url, url.wholeMatch(of: #/https:\/\/[^\s\/?#]+\S*/#) == nil { return "url: expected an https link" }
            return words.flatMap { text($0, "text") } ?? subject.flatMap { text($0, "subject") }
        case .compose(let words, let to, let subject):
            return text(words, "text") ?? to.flatMap { text($0, "to") } ?? subject.flatMap { text($0, "subject") }
        case .app(let kind, let input):
            if Self.kinds.contains(kind) { return "kind: \(kind) has its own case" }
            return text(kind, "kind") ?? input.problem
        }
    }

    /// Why this kind of job can't have ended this way, or nil when it can.
    func problem(with answer: OuroAppAnswer) -> String? {
        switch answer {
        case .failed(let failure):
            return failures.contains(failure) ? nil : "\(failure.rawValue) isn't a failure for \(kind)"
        case .ok(let value):
            let fits: Bool
            switch self {
            case .request: fits = value.object.map(Self.isResponse) ?? false
            case .fileRead, .keyRead: fits = value.bytes != nil
            case .fileList: fits = value.array.map(Self.areNames) ?? false
            case .fileWrite, .fileDelete, .settingWrite, .settingDelete, .keyWrite, .keyDelete: fits = value == .null
            case .random(let count): fits = value.bytes?.count == count
            case .share, .compose: fits = ["sent", "closed", "unknown"].contains(value)
            case .settingRead, .action, .app: return value.problem
            }
            return fits ? nil : "\(kind) can't give that back"
        }
    }

    /// By bytes, because to Swift two spellings of an accented letter are one name.
    private static func areNames(_ list: [OuroAppValue]) -> Bool {
        let names = list.compactMap { $0.string.map { Array($0.utf8) } }
        return names.count == list.count && Set(names).count == names.count && names.allSatisfy { !$0.isEmpty && !$0.contains(UInt8(ascii: "/")) }
    }

    private static func isResponse(_ response: [String: OuroAppValue]) -> Bool {
        guard response.count == 3, response["body"]?.bytes != nil, let status = response["status"]?.integer, (100...599).contains(status),
              let headers = response["headers"]?.object else { return false }
        return headers.allSatisfy { !$0.key.isBlank && $0.value.string != nil }
    }
}
