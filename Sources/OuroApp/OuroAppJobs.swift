import Foundation

/// What the host can do for an app's shared code beyond files, settings, keys, requests and random bytes.
///
/// ```swift
/// var jobs = OuroAppJobs()
/// jobs.action("share-list") { input in try await share(input) }
/// jobs.kind("App.Haptic") { _ in .null }
/// ```
///
/// Work that can't be done throws an ``OuroAppFailure``. Anything else it throws is answered `refused` and reported.
public struct OuroAppJobs: Sendable {
    public typealias Work = @Sendable (OuroAppValue) async throws -> OuroAppValue

    struct Own: Sendable {
        var limit: Duration
        var work: Work
    }

    private(set) var actions: [String: Own] = [:]
    private(set) var kinds: [String: Own] = [:]
    let session: URLSession

    /// - Parameter session: What sends the requests.
    public init(session: URLSession = .shared) { self.session = session }

    /// Adds an action, for ``OuroAppJob/Work/action(name:_:)``.
    /// - Parameter limit: After this long its task is cancelled, and it's answered `timed-out`.
    public mutating func action(_ name: String, limit: Duration = .seconds(30), _ work: @escaping Work) {
        precondition(!name.isBlank, "An action needs a name.")
        actions[name] = Own(limit: limit, work: work)
    }

    /// Adds a kind of job of the app's own, for ``OuroAppJob/Work/app(kind:_:)``.
    /// - Parameters:
    ///   - kind: `App.` and then a word.
    ///   - limit: After this long its task is cancelled, and it's answered `timed-out`.
    public mutating func kind(_ kind: String, limit: Duration = .seconds(30), _ work: @escaping Work) {
        precondition(kind.hasPrefix("App.") && kind.count > 4, "\(kind): an app's own kind of job starts with App.")
        kinds[kind] = Own(limit: limit, work: work)
    }

    var capabilities: [String] { OuroAppJob.Work.kinds + kinds.keys.sorted() }

    static let requestLimit = Duration.seconds(30)

    /// Nil for a page of the system's, which a person may leave open.
    func limit(for work: OuroAppJob.Work) -> Duration? {
        switch work {
        case .request: Self.requestLimit
        case .fileRead, .fileWrite, .fileDelete, .fileList: .seconds(10)
        case .settingRead, .settingWrite, .settingDelete, .keyRead, .keyWrite, .keyDelete: .seconds(5)
        case .random: .seconds(1)
        case .share, .compose: nil
        case .action(let name, _): actions[name]?.limit ?? .seconds(1)
        case .app(let kind, _): kinds[kind]?.limit ?? .seconds(1)
        }
    }
}

/// A job under way.
final class OuroAppRunningJob: Sendable {
    fileprivate let permit = OuroAppSavePermit()
    private let task: Task<Void, Never>?

    fileprivate init(task: ((OuroAppSavePermit) -> Task<Void, Never>)?) { self.task = task?(permit) }

    /// Stops it. A save that is stopped here never changes the store. False when it had changed it already.
    @discardableResult
    func stop() -> Bool {
        task?.cancel()
        return permit.stop()
    }
}

/// Does the jobs. It keeps no list of them: whoever starts one holds it.
final class OuroAppJobRunner: Sendable {
    /// The most random bytes one job gives.
    static let maxRandom = 65_536

    let jobs: OuroAppJobs
    private let storage: OuroAppStorage
    private let pages: OuroAppPages
    private let report: @Sendable (String) -> Void
    /// Saves land in the order they were asked for, and a read sees the saves before it.
    private let disk = DispatchQueue(label: "OuroApp.store", qos: .userInitiated)

    init(jobs: OuroAppJobs, storage: OuroAppStorage, pages: OuroAppPages = OuroAppPages(), report: @escaping @Sendable (String) -> Void) {
        self.jobs = jobs
        self.pages = pages
        self.storage = storage
        self.report = report
    }

    func start(_ work: OuroAppJob.Work, done: @escaping @Sendable (OuroAppAnswer) -> Void) -> OuroAppRunningJob {
        switch work {
        case .request(let request):
            let session = jobs.session
            return running(done) { try await Self.send(request, session, OuroAppJobs.requestLimit) }
        case .share, .compose: return running(done) { [pages] in try await pages.run(work) }
        case .action(let name, let input):
            guard let own = jobs.actions[name] else { return onDisk(done) { _ throws(OuroAppFailure) in throw .missing } }
            return running(done) { try await own.work(input) }
        case .app(let kind, let input):
            guard let own = jobs.kinds[kind] else { return onDisk(done) { _ throws(OuroAppFailure) in throw .unsupported } }
            return running(done) { try await own.work(input) }
        case .fileRead(let path): return onDisk(done) { [storage] _ throws(OuroAppFailure) in .bytes(try storage.fileData(path)) }
        case .fileWrite(let path, let data):
            return onDisk(done) { [storage] permit throws(OuroAppFailure) in
                try storage.writeFile(path, data, permit)
                return .null
            }
        case .fileDelete(let path):
            return onDisk(done) { [storage] permit throws(OuroAppFailure) in
                try storage.deleteFile(path, permit)
                return .null
            }
        case .fileList(let folder):
            return onDisk(done) { [storage] _ throws(OuroAppFailure) in .array(try storage.fileNames(in: folder).map(OuroAppValue.string)) }
        case .settingRead(let key): return onDisk(done) { [storage] _ throws(OuroAppFailure) in try storage.setting(key) }
        case .settingWrite(let key, let value):
            return onDisk(done) { [storage] permit throws(OuroAppFailure) in
                try storage.writeSetting(key, value, permit)
                return .null
            }
        case .settingDelete(let key):
            return onDisk(done) { [storage] permit throws(OuroAppFailure) in
                try storage.deleteSetting(key, permit)
                return .null
            }
        case .keyRead(let key): return onDisk(done) { [storage] _ throws(OuroAppFailure) in .bytes(try storage.key(key)) }
        case .keyWrite(let key, let data):
            return onDisk(done) { [storage] permit throws(OuroAppFailure) in
                try storage.writeKey(key, data, permit)
                return .null
            }
        case .keyDelete(let key):
            return onDisk(done) { [storage] permit throws(OuroAppFailure) in
                try storage.deleteKey(key, permit)
                return .null
            }
        case .random(let count):
            return onDisk(done) { _ throws(OuroAppFailure) in
                guard count <= Self.maxRandom else { throw .refused }
                return .bytes(Self.randomBytes(count))
            }
        }
    }

    static func randomBytes(_ count: Int) -> Data {
        var random = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &random) })
    }

    private func onDisk(_ done: @escaping @Sendable (OuroAppAnswer) -> Void,
                        _ work: @escaping @Sendable (OuroAppSavePermit) throws(OuroAppFailure) -> OuroAppValue) -> OuroAppRunningJob {
        let job = OuroAppRunningJob(task: nil)
        let permit = job.permit
        disk.async {
            do throws(OuroAppFailure) { done(.ok(try work(permit))) } catch { done(.failed(error)) }
        }
        return job
    }

    private func running(_ done: @escaping @Sendable (OuroAppAnswer) -> Void,
                         _ work: @escaping @Sendable () async throws -> OuroAppValue) -> OuroAppRunningJob {
        OuroAppRunningJob { [report] _ in
            Task.detached {
                do {
                    done(.ok(try await work()))
                } catch let failure as OuroAppFailure {
                    done(.failed(failure))
                } catch is CancellationError {
                    done(.failed(.cancelled))
                } catch {
                    report("a job threw \(error)")
                    done(.failed(.refused))
                }
            }
        }
    }

    // MARK: Requests

    private static func send(_ asked: OuroAppRequest, _ session: URLSession, _ limit: Duration) async throws -> OuroAppValue {
        guard let url = URL(string: asked.url), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil else { throw OuroAppFailure.refused }
        var request = URLRequest(url: url, timeoutInterval: TimeInterval(limit.components.seconds))
        request.httpMethod = asked.method
        request.httpBody = asked.body
        for (name, value) in asked.headers { request.setValue(value, forHTTPHeaderField: name) }
        if let key = asked.idempotencyKey { request.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
        let body: Data, response: URLResponse
        do { (body, response) = try await session.data(for: request) } catch let error as URLError { throw failure(error) }
        guard let response = response as? HTTPURLResponse, (100...599).contains(response.statusCode) else { throw OuroAppFailure.damaged }
        // Lowercase, as a browser gives them, so shared code looks for one name everywhere.
        var headers: [String: OuroAppValue] = [:]
        for case let (name as String, value as String) in response.allHeaderFields { headers[name.lowercased()] = .string(value) }
        return ["status": .integer(Int64(response.statusCode)), "headers": .object(headers), "body": .bytes(body)]
    }

    static func failure(_ error: URLError) -> OuroAppFailure {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
             .internationalRoamingOff, .callIsActive: .offline
        case .timedOut: .timedOut
        case .cancelled: .cancelled
        case .badServerResponse, .cannotParseResponse, .cannotDecodeRawData, .cannotDecodeContentData, .zeroByteResource: .damaged
        default: .refused
        }
    }
}
