import CryptoKit
import Foundation
import Security

/// Whole files: read, or replaced in one move.
enum OuroAppFiles {
    /// Read `errno` with this before anything else can change it.
    static func failure() -> OuroAppFailure {
        switch errno {
        case ENOENT, ENOTDIR: .missing
        // iOS answers this for a protected file before the first unlock.
        case EPERM: .locked
        case EIO: .damaged
        default: .refused
        }
    }

    static func read(_ url: URL) throws(OuroAppFailure) -> Data {
        let file = open(url.path, O_RDONLY | O_CLOEXEC)
        guard file >= 0 else { throw failure() }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0 else { throw failure() }
        guard info.st_mode & S_IFMT == S_IFREG else { throw .refused }
        var data = Data()
        var part = [UInt8](repeating: 0, count: 1 << 16)
        while true {
            let count = Darwin.read(file, &part, part.count)
            if count == 0 { return data }
            if count > 0 { data.append(contentsOf: part[..<count]) } else if errno != EINTR { throw failure() }
        }
    }

    /// The files right in a folder, by name: all of them, or the failure. A folder that isn't there has none.
    static func names(in folder: URL) throws(OuroAppFailure) -> [String] {
        guard let open = opendir(folder.path) else {
            let failure = failure()
            if failure == .missing { return [] }
            throw failure
        }
        defer { closedir(open) }
        var names: [String] = []
        while true {
            // Nil is also how it says that it couldn't read on.
            errno = 0
            guard let entry = readdir(open) else {
                if errno == 0 { return names }
                let failure = failure()
                throw failure == .missing ? .refused : failure
            }
            let name = withUnsafeBytes(of: &entry.pointee.d_name) { String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self) }
            // Followed, as reading the file does.
            var info = stat()
            guard fstatat(dirfd(open), name, &info, 0) == 0 else {
                let failure = failure()
                if failure == .missing { continue }
                throw failure
            }
            if info.st_mode & S_IFMT == S_IFREG { names.append(name) }
        }
    }

    static func makeFolder(_ url: URL) throws(OuroAppFailure) {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: protection)
        } catch {
            throw .refused
        }
    }

    /// A finished file with this in it, not yet where it belongs. A protected one is shut whenever the device is locked.
    static func prepare(_ data: Data, in folder: URL, isProtected: Bool = false) throws(OuroAppFailure) -> URL {
        try makeFolder(folder)
        let url = folder.appending(path: UUID().uuidString, directoryHint: .notDirectory)
        let file = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw failure() }
        var problem = isProtected ? protect(url) : nil
        data.withUnsafeBytes { bytes in
            var rest = bytes[...]
            while !rest.isEmpty, problem == nil {
                let count = Darwin.write(file, UnsafeRawBufferPointer(rebasing: rest).baseAddress, rest.count)
                if count >= 0 { rest = rest.dropFirst(count) } else if errno != EINTR { problem = failure() }
            }
        }
        if problem == nil, fsync(file) != 0 { problem = failure() }
        close(file)
        if let problem {
            unlink(url.path)
            throw problem
        }
        if !isProtected { try? setProtection?(url, .completeUntilFirstUserAuthentication) }
        return url
    }

    #if os(macOS)
    @TaskLocal static var setProtection: (@Sendable (URL, FileProtectionType) throws -> Void)?
    #else
    /// The tests put their own here: a simulator takes the request, and then says the file has no protection.
    @TaskLocal static var setProtection: (@Sendable (URL, FileProtectionType) throws -> Void)? = { url, protection in
        try FileManager.default.setAttributes([.protectionKey: protection], ofItemAtPath: url.path)
    }
    #endif

    /// It comes before the bytes, so they are never on disk without it, and a save that can't have it fails.
    private static func protect(_ url: URL) -> OuroAppFailure? {
        do {
            try setProtection?(url, .complete)
            return nil
        } catch CocoaError.fileWriteNoPermission {
            return .locked
        } catch {
            return .refused
        }
    }

    /// Protects what is in this folder already, however it got there. One that can't be changed now is tried again next time.
    static func protectAll(in folder: URL) {
        guard setProtection != nil, let found = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileProtectionKey]) else { return }
        // The folder too: what is made in it takes its protection.
        _ = protect(folder)
        for case let url as URL in found where (try? url.resourceValues(forKeys: [.fileProtectionKey]))?.fileProtection != .complete { _ = protect(url) }
    }

    static func move(_ url: URL, to place: URL) throws(OuroAppFailure) {
        guard rename(url.path, place.path) == 0 else { throw failure() == .missing ? .refused : failure() }
    }

    static func replace(_ url: URL, with data: Data, by folder: URL) throws(OuroAppFailure) {
        let ready = try prepare(data, in: folder)
        do throws(OuroAppFailure) {
            try move(ready, to: url)
        } catch {
            unlink(ready.path)
            throw error
        }
    }

    static func digest(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// A push can wake the app while the phone is locked, so its files open from the first unlock on.
    private static var protection: [FileAttributeKey: Any] {
        #if os(macOS)
        [:]
        #else
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        #endif
    }
}

/// The store's lock: one process has it at a time, and the system lets go of it when that process ends.
final class OuroAppLock {
    enum Outcome { case got, taken, failed(OuroAppFailure) }

    private let url: URL
    private var file: Int32 = -1

    init(_ store: OuroAppStore) { url = store.hostFolder.appending(path: "lock", directoryHint: .notDirectory) }

    deinit { release() }

    var isHeld: Bool { file >= 0 }

    /// Tries once, without waiting.
    func take() -> Outcome {
        guard file < 0 else { return .got }
        do throws(OuroAppFailure) { try OuroAppFiles.makeFolder(url.deletingLastPathComponent()) } catch { return .failed(error) }
        let opened = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard opened >= 0 else { return .failed(OuroAppFiles.failure()) }
        while flock(opened, LOCK_EX | LOCK_NB) != 0 {
            if errno == EINTR { continue }
            let outcome = errno == EWOULDBLOCK ? Outcome.taken : .failed(OuroAppFiles.failure())
            close(opened)
            return outcome
        }
        file = opened
        return .got
    }

    func release() {
        guard file >= 0 else { return }
        flock(file, LOCK_UN)
        close(file)
        file = -1
    }
}

/// Secrets, by name.
protocol OuroAppKeys: Sendable {
    func read(_ name: String) throws(OuroAppFailure) -> Data
    func write(_ name: String, _ data: Data) throws(OuroAppFailure)
    func delete(_ name: String) throws(OuroAppFailure)
}

/// Keychain items that can be read from the first unlock on. They stay on this device unless they are `synced`.
struct OuroAppKeychain: OuroAppKeys {
    let service: String
    let group: String?
    var synced = false
    /// Whether writing over an item leaves when it can be read as it was.
    var keepsAccess = false

    private func query(_ name: String) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name,
                                      kSecUseDataProtectionKeychain: true]
        if synced { query[kSecAttrSynchronizable] = true }
        if let group { query[kSecAttrAccessGroup] = group }
        return query
    }

    func read(_ name: String) throws(OuroAppFailure) -> Data {
        var query = query(name)
        query[kSecReturnData] = true
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        guard status == errSecSuccess else { throw Self.failure(status) }
        guard let data = found as? Data else { throw .damaged }
        return data
    }

    func write(_ name: String, _ data: Data) throws(OuroAppFailure) {
        // An item that only this device may have can't be synced.
        let access: [CFString: Any] = [kSecAttrAccessible: synced ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let new: [CFString: Any] = [kSecValueData: data]
        let whole = new.merging(access) { $1 }
        var status = SecItemUpdate(query(name) as CFDictionary, (keepsAccess ? new : whole) as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query(name).merging(whole) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Self.failure(status) }
    }

    func delete(_ name: String) throws(OuroAppFailure) {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess else { throw Self.failure(status) }
    }

    private static func failure(_ status: OSStatus) -> OuroAppFailure {
        switch status {
        case errSecItemNotFound: .missing
        case errSecInteractionNotAllowed: .locked
        case errSecDecode: .damaged
        default: .refused
        }
    }
}
