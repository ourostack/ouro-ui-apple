import Foundation
import Synchronization

/// Where an app's shared code keeps what it saves.
///
/// Processes that share a store, such as an app and its push extension, give it the same places. Only one of them has it at a time.
public struct OuroAppStore: Sendable {
    /// The store's own folder: its lock, its inbox, and what the host remembers. In an app group, every process of the group shares it.
    let folder: URL
    /// Where a job's file paths begin.
    let files: URL
    /// The folder that holds a file for each setting.
    let settings: URL
    let keys: any OuroAppKeys

    /// - Parameters:
    ///   - folder: The store's own folder. In an app group, every process of the group shares it.
    ///   - files: Where files go. Left out, they are in `folder`.
    ///   - settings: Where settings go. Left out, they are in `folder`.
    ///   - keychainService: The service name of the app's Keychain items.
    ///   - keychainGroup: The access group that shares them with an extension.
    public init(folder: URL, files: URL? = nil, settings: URL? = nil, keychainService: String, keychainGroup: String? = nil) {
        self.init(folder: folder, files: files, settings: settings, keys: OuroAppKeychain(service: keychainService, group: keychainGroup))
    }

    init(folder: URL, files: URL? = nil, settings: URL? = nil, keys: any OuroAppKeys) {
        self.folder = folder
        self.files = files ?? folder.appending(path: "files", directoryHint: .isDirectory)
        self.settings = settings ?? folder.appending(path: "settings", directoryHint: .isDirectory)
        self.keys = keys
    }

    /// Leaves something for the app's shared code to do, from a process that doesn't run it, such as a push extension.
    ///
    /// It needs no lock. The shared code gets it as an ``OuroAppMessage/Content/errand(id:_:)``, at once if the app is running.
    @discardableResult
    public func leaveErrand(_ value: OuroAppValue) throws -> String {
        let id = OuroAppInbox.newID()
        try OuroAppInbox(self).put(OuroAppErrand(id: id, value: value))
        return id
    }

    var hostFolder: URL { folder.appending(path: "host", directoryHint: .isDirectory) }
}

// MARK: Saves

/// One save's permission to change the store. Stopping it waits out a change that has begun, and then there is never another.
final class OuroAppSavePermit: Sendable {
    private enum State { case open, stopped, used }
    private let state = Mutex(State.open)

    /// Makes the change, unless the save was stopped first.
    func use(_ change: () throws(OuroAppFailure) -> Void) throws(OuroAppFailure) {
        let result: Result<Void, OuroAppFailure> = state.withLock { state in
            guard state == .open else { return .failure(.cancelled) }
            do throws(OuroAppFailure) {
                try change()
                state = .used
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        try result.get()
    }

    /// False when the change was made already.
    @discardableResult
    func stop() -> Bool {
        state.withLock { state in
            if state == .open { state = .stopped }
            return state == .stopped
        }
    }
}

/// The store's files, settings and keys. Its host holds the lock while a save runs.
final class OuroAppStorage: Sendable {
    private let store: OuroAppStore
    private var partial: URL { store.hostFolder.appending(path: "partial", directoryHint: .isDirectory) }
    private var revisionFile: URL { store.hostFolder.appending(path: "revision") }
    private var startsFile: URL { store.hostFolder.appending(path: "starts") }
    /// The revision and what it counts change together.
    private let changing = Mutex(())

    init(_ store: OuroAppStore) { self.store = store }

    /// What the host reads each time it gets the lock.
    func read() throws(OuroAppFailure) -> OuroAppDecisions.Store {
        // Whatever is here is from a save that never happened.
        for left in (try? FileManager.default.contentsOfDirectory(at: partial, includingPropertiesForKeys: nil)) ?? [] { unlink(left.path) }
        // Any process may be writing here now, so only what one left long ago goes.
        let arriving = store.hostFolder.appending(path: "arriving", directoryHint: .isDirectory)
        for left in (try? FileManager.default.contentsOfDirectory(at: arriving, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let changed = try? left.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let changed, changed < Date(timeIntervalSinceNow: -3600) { unlink(left.path) }
        }
        return try OuroAppDecisions.Store(revision: number(in: revisionFile), unprovedStarts: number(in: startsFile), inbox: OuroAppInbox(store).all())
    }

    func setUnprovedStarts(_ count: Int) throws(OuroAppFailure) {
        try OuroAppFiles.replace(startsFile, with: Data(String(count).utf8), by: partial)
    }

    func fileData(_ path: String) throws(OuroAppFailure) -> Data { try OuroAppFiles.read(file(path)) }

    func writeFile(_ path: String, _ data: Data, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        try replace(file(path), data, permit)
    }

    func deleteFile(_ path: String, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        let url = try file(path)
        try change(permit) { () throws(OuroAppFailure) in
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw OuroAppFiles.failure() }
            guard info.st_mode & S_IFMT != S_IFDIR else { throw .refused }
            guard unlink(url.path) == 0 else { throw OuroAppFiles.failure() }
        }
    }

    func setting(_ key: String) throws(OuroAppFailure) -> OuroAppValue {
        let data = try OuroAppFiles.read(settingFile(key))
        guard let saved = try? OuroAppValue(json: data), saved["key"]?.string == key, let value = saved["value"] else { throw .damaged }
        return value
    }

    func writeSetting(_ key: String, _ value: OuroAppValue, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        let saved: OuroAppValue = ["key": .string(key), "value": value]
        guard let data = try? saved.json() else { throw .refused }
        try replace(settingFile(key), data, permit)
    }

    func key(_ name: String) throws(OuroAppFailure) -> Data { try store.keys.read(name) }

    func writeKey(_ name: String, _ data: Data, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        let keys = store.keys
        try change(permit) { () throws(OuroAppFailure) in try keys.write(name, data) }
    }

    /// A path stays inside the app's files. A leading slash means the same place.
    private func file(_ path: String) throws(OuroAppFailure) -> URL {
        // By bytes, as the file system reads it: to Swift, a slash with an accent after it is another character.
        let bytes = path.utf8
        let parts = bytes.split(separator: UInt8(ascii: "/")).map { String(decoding: $0, as: UTF8.self) }
        guard !parts.isEmpty, bytes.last != UInt8(ascii: "/"), !bytes.contains(0), !parts.contains(where: { $0 == ".." || $0 == "." }) else { throw .refused }
        return parts.reduce(store.files) { $0.appending(path: $1, directoryHint: .notDirectory) }
    }

    /// A key can be any text, so its file is named by a digest of it.
    private func settingFile(_ key: String) -> URL { store.settings.appending(path: OuroAppFiles.digest(key) + ".json", directoryHint: .notDirectory) }

    /// Everything slow comes first, so the change itself is one move.
    private func replace(_ url: URL, _ data: Data, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        let ready = try OuroAppFiles.prepare(data, in: partial)
        defer { unlink(ready.path) }
        try OuroAppFiles.makeFolder(url.deletingLastPathComponent())
        try change(permit) { () throws(OuroAppFailure) in try OuroAppFiles.move(ready, to: url) }
    }

    /// The revision goes first: if the app ends between the two, a brain starts again for nothing, but never misses a change.
    private func change(_ permit: OuroAppSavePermit, _ body: () throws(OuroAppFailure) -> Void) throws(OuroAppFailure) {
        try permit.use { () throws(OuroAppFailure) in
            let result: Result<Void, OuroAppFailure> = changing.withLock { _ in
                do throws(OuroAppFailure) {
                    let revision = try number(in: revisionFile)
                    try setRevision(revision + 1)
                    do throws(OuroAppFailure) {
                        try body()
                    } catch {
                        try setRevision(revision)
                        throw error
                    }
                    return .success(())
                } catch {
                    return .failure(error)
                }
            }
            try result.get()
        }
    }

    private func setRevision(_ revision: Int) throws(OuroAppFailure) {
        try OuroAppFiles.replace(revisionFile, with: Data(String(revision).utf8), by: partial)
    }

    private func number(in url: URL) throws(OuroAppFailure) -> Int {
        do throws(OuroAppFailure) {
            return try Int(String(decoding: OuroAppFiles.read(url), as: UTF8.self)) ?? 0
        } catch .missing {
            return 0
        }
    }
}

// MARK: The inbox

/// What is left to do, one file each. Putting one in needs no lock.
struct OuroAppInbox: Sendable {
    let folder: URL
    private let arriving: URL
    /// An errand that two brains stopped with waits for another build of the app.
    private let build: String

    init(_ store: OuroAppStore, build: String = OuroAppInbox.thisBuild) {
        folder = store.folder.appending(path: "inbox", directoryHint: .isDirectory)
        arriving = store.hostFolder.appending(path: "arriving", directoryHint: .isDirectory)
        self.build = build
    }

    private static let order = Atomic<Int>(0)

    /// An extension has its own bundle and the same build number, as App Store Connect asks.
    static var thisBuild: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] ?? "") (\(info["CFBundleVersion"] ?? ""))"
    }

    /// Ids sort in the order they were made.
    static func newID(now: Date = Date()) -> String {
        let turn = order.wrappingAdd(1, ordering: .relaxed).newValue % 1_000_000
        return String(format: "%015lld-%06lld-", Int64(now.timeIntervalSince1970 * 1000), Int64(turn)) + UUID().uuidString
    }

    func put(_ entry: OuroAppErrand) throws(OuroAppFailure) {
        let saved: OuroAppValue = ["id": .string(entry.id), "value": entry.value, "tries": .integer(Int64(entry.tries)), "build": .string(build)]
        guard let data = try? saved.json() else { throw .refused }
        try OuroAppFiles.makeFolder(folder)
        try OuroAppFiles.replace(file(entry.id), with: data, by: arriving)
    }

    func delete(_ entry: OuroAppErrand) throws(OuroAppFailure) {
        guard unlink(file(entry.id).path) == 0 || errno == ENOENT else { throw OuroAppFiles.failure() }
    }

    /// Every entry, the oldest first. One that can't be read stays where it is.
    func all() throws(OuroAppFailure) -> [OuroAppErrand] {
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: folder.path) } catch CocoaError.fileReadNoSuchFile { return [] } catch { throw .locked }
        return names.sorted().compactMap { name in
            guard name.hasSuffix(".json"), let data = try? OuroAppFiles.read(folder.appending(path: name)), let saved = try? OuroAppValue(json: data),
                  let id = saved["id"]?.string, let value = saved["value"], let tries = saved["tries"]?.integer else { return nil }
            return OuroAppErrand(id: id, value: value, tries: saved["build"]?.string == build ? Int(clamping: tries) : 0)
        }
    }

    private func file(_ id: String) -> URL { folder.appending(path: id + ".json", directoryHint: .notDirectory) }
}
