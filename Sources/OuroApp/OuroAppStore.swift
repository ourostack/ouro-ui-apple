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
    /// Where settings are instead of in `settings`, once the app has said so.
    private(set) var defaults: OuroAppDefaults?
    /// Keys kept elsewhere, by what their names start with.
    private(set) var otherKeys: [String: any OuroAppKeys] = [:]
    /// Folders in `files` whose files are shut while the device is locked, each as the parts of its path.
    private(set) var protectedFolders: [[String]] = []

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

    /// Keeps settings in `UserDefaults`, under the names the shared code gives them, so an app finds what it kept there before.
    ///
    /// A date reads as `{"$date": milliseconds since 1970}`, and data as `{"$bytes": "base64"}`, wherever it is in the setting. Write
    /// them the same way. Writing `null` removes the setting. Settings already saved in files stay there, unread.
    /// - Parameter suite: The suite, such as an app group. Left out, it's the app's own, `UserDefaults.standard`.
    public mutating func keepSettingsInUserDefaults(suite: String? = nil) {
        defaults = OuroAppDefaults(suite: suite)
    }

    /// Keeps the keys whose names start with `prefix` under another Keychain service. The rest of the name is the item's account.
    ///
    /// When two prefixes fit a name, the longer one has it. An item that's already there keeps when it can be read. A new one can be
    /// read from the first unlock on.
    /// - Parameters:
    ///   - prefix: What the names start with, such as `log-key/`. It isn't part of the account.
    ///   - service: The items' service name.
    ///   - group: The access group that shares them with an extension.
    ///   - synced: Whether iCloud Keychain takes them to the person's other devices. It finds only items that are kept that way.
    public mutating func keepKeys(startingWith prefix: String, inService service: String, group: String? = nil, synced: Bool = false) {
        keepKeys(startingWith: prefix, in: OuroAppKeychain(service: service, group: group, synced: synced, keepsAccess: true))
    }

    mutating func keepKeys(startingWith prefix: String, in keys: any OuroAppKeys) {
        precondition(!prefix.isEmpty, "Keys in another service need names that start with something of their own.")
        otherKeys[prefix] = keys
    }

    /// Shuts the files saved in this folder, and in the folders inside it, whenever the device is locked.
    ///
    /// While it's locked, reading one fails with `locked`, and so does saving one. A file that got there another way is shut from the
    /// next time the host opens the store. On a Mac this does nothing.
    /// - Parameter folder: A path like a file's in a job, such as `pictures`.
    public mutating func protectFiles(in folder: String) {
        guard let parts = Self.parts(of: folder) else { preconditionFailure("\(folder): not a folder in the app's files.") }
        protectedFolders.append(parts)
    }

    /// The names in a path, or nil when it could lead out of the app's files.
    static func parts(of path: String) -> [String]? {
        // By bytes, as the file system reads it: to Swift, a slash with an accent after it is another character.
        let bytes = path.utf8
        let parts = bytes.split(separator: UInt8(ascii: "/")).map { String(decoding: $0, as: UTF8.self) }
        return parts.isEmpty || bytes.contains(0) || parts.contains { $0 == ".." || $0 == "." } ? nil : parts
    }

    func isProtected(_ path: String) -> Bool {
        guard let parts = Self.parts(of: path) else { return false }
        return protectedFolders.contains { $0.count < parts.count && parts.starts(with: $0) }
    }

    /// Where a key is, and its name there.
    func place(ofKey name: String) throws(OuroAppFailure) -> (keys: any OuroAppKeys, name: String) {
        // By bytes too: to Swift, a name whose next letter is an accent doesn't start with the prefix.
        let fitting = otherKeys.filter { name.utf8.starts(with: $0.key.utf8) }
        guard let (prefix, other) = fitting.max(by: { $0.key.utf8.count < $1.key.utf8.count }) else { return (keys, name) }
        guard name.utf8.count > prefix.utf8.count else { throw .refused }
        return (other, String(decoding: name.utf8.dropFirst(prefix.utf8.count), as: UTF8.self))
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
        for folder in store.protectedFolders { OuroAppFiles.protectAll(in: folder.reduce(store.files) { $0.appending(path: $1, directoryHint: .isDirectory) }) }
        return try OuroAppDecisions.Store(revision: number(in: revisionFile), unprovedStarts: number(in: startsFile), inbox: OuroAppInbox(store).all())
    }

    func setUnprovedStarts(_ count: Int) throws(OuroAppFailure) {
        try OuroAppFiles.replace(startsFile, with: Data(String(count).utf8), by: partial)
    }

    func fileData(_ path: String) throws(OuroAppFailure) -> Data { try OuroAppFiles.read(file(path)) }

    func writeFile(_ path: String, _ data: Data, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        try replace(file(path), data, permit, isProtected: store.isProtected(path))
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

    /// The files right in a folder. One that was never there has none.
    func fileNames(in folder: String) throws(OuroAppFailure) -> [String] {
        var url = store.files
        if !folder.utf8.allSatisfy({ $0 == UInt8(ascii: "/") }) {
            guard let parts = OuroAppStore.parts(of: folder) else { throw .refused }
            url = parts.reduce(url) { $0.appending(path: $1, directoryHint: .isDirectory) }
        }
        return try OuroAppFiles.names(in: url)
    }

    func setting(_ key: String) throws(OuroAppFailure) -> OuroAppValue {
        if let defaults = store.defaults { return try defaults.read(key) }
        let data = try OuroAppFiles.read(settingFile(key))
        guard let saved = try? OuroAppValue(json: data), saved["key"]?.string == key, let value = saved["value"] else { throw .damaged }
        return value
    }

    func writeSetting(_ key: String, _ value: OuroAppValue, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        if let defaults = store.defaults {
            let kept = try defaults.prepare(value, for: key)
            return try change(permit) { () throws(OuroAppFailure) in try defaults.write(kept, for: key) }
        }
        let saved: OuroAppValue = ["key": .string(key), "value": value]
        guard let data = try? saved.json() else { throw .refused }
        try replace(settingFile(key), data, permit)
    }

    func deleteSetting(_ key: String, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        let file = settingFile(key)
        try change(permit) { () throws(OuroAppFailure) in
            if let defaults = store.defaults { return try defaults.delete(key) }
            guard unlink(file.path) == 0 else { throw OuroAppFiles.failure() }
        }
    }

    func key(_ name: String) throws(OuroAppFailure) -> Data {
        let (keys, name) = try store.place(ofKey: name)
        return try keys.read(name)
    }

    func writeKey(_ name: String, _ data: Data, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        let (keys, name) = try store.place(ofKey: name)
        try change(permit) { () throws(OuroAppFailure) in try keys.write(name, data) }
    }

    func deleteKey(_ name: String, _ permit: OuroAppSavePermit) throws(OuroAppFailure) {
        let (keys, name) = try store.place(ofKey: name)
        try change(permit) { () throws(OuroAppFailure) in try keys.delete(name) }
    }

    /// A path stays inside the app's files. A leading slash means the same place.
    private func file(_ path: String) throws(OuroAppFailure) -> URL {
        guard path.utf8.last != UInt8(ascii: "/"), let parts = OuroAppStore.parts(of: path) else { throw .refused }
        return parts.reduce(store.files) { $0.appending(path: $1, directoryHint: .notDirectory) }
    }

    /// A key can be any text, so its file is named by a digest of it.
    private func settingFile(_ key: String) -> URL { store.settings.appending(path: OuroAppFiles.digest(key) + ".json", directoryHint: .notDirectory) }

    /// Everything slow comes first, so the change itself is one move.
    private func replace(_ url: URL, _ data: Data, _ permit: OuroAppSavePermit, isProtected: Bool = false) throws(OuroAppFailure) {
        let ready = try OuroAppFiles.prepare(data, in: partial, isProtected: isProtected)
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
