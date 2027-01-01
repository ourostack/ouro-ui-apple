import Foundation
import Security
import Synchronization
import Testing
@testable import OuroApp

/// What an app kept before its behaviour was shared code, read and written here beside plain `UserDefaults`, Keychain and file calls.
@Suite struct KeptBeforeTests {
    // MARK: Settings

    /// A suite of its own, gone when the test is over.
    private final class Settings {
        let name = "OuroAppTests-\(UUID().uuidString)"
        let plain: UserDefaults
        let place: TestPlace
        let storage: OuroAppStorage

        init() throws {
            plain = try #require(UserDefaults(suiteName: name))
            place = try TestPlace()
            var store = place.store
            store.keepSettingsInUserDefaults(suite: name)
            storage = OuroAppStorage(store)
        }

        deinit { plain.removePersistentDomain(forName: name) }

        func write(_ key: String, _ value: OuroAppValue) throws { try storage.writeSetting(key, value, OuroAppSavePermit()) }
    }

    @Test func everyKindOfSettingIsReadAndWrittenBackAsItWas() throws {
        let settings = try Settings()
        // Finer than a millisecond, as `Date()` is.
        let fine = Date(timeIntervalSinceReferenceDate: 820_434_671.123_456_7)
        let kept: [(String, Any, OuroAppValue)] = [
            ("text", "Sam", "Sam"),
            ("yes", true, true),
            ("no", false, false),
            ("one", 1, 1),
            ("number", 0.1, 0.1),
            ("whole", 3.0, 3),
            ("list", ["a", "b"], ["a", "b"]),
            ("none", [String](), []),
            ("counts", ["a": 7], ["a": 7]),
            ("json", Data("{\"id\":1}".utf8), ["$bytes": "eyJpZCI6MX0="]),
            ("date", fine, ["$date": 1_798_741_871_123]),
            ("dates", ["sam": fine], ["sam": ["$date": 1_798_741_871_123]]),
            ("mixed", [["at": fine, "raw": Data([0, 255])]], [["at": ["$date": 1_798_741_871_123], "raw": ["$bytes": "AP8="]]]),
        ]
        for (key, object, value) in kept {
            settings.plain.set(object, forKey: key)
            #expect(try settings.storage.setting(key) == value, "\(key)")
            try settings.write(key, value)
            let after = try #require(settings.plain.object(forKey: key) as? NSObject)
            #expect(after == object as? NSObject, "\(key)")
            #expect(CFGetTypeID(after) == CFGetTypeID(object as CFTypeRef), "\(key) became another kind")
        }
    }

    @Test func whatTheSharedCodeSavesIsWhatTheAppAlwaysRead() throws {
        let settings = try Settings()
        try settings.write("text", "Kim")
        try settings.write("on", true)
        try settings.write("count", 4)
        try settings.write("size", 1.5)
        try settings.write("list", ["a", "b"])
        try settings.write("json", ["$bytes": "AP8="])
        try settings.write("date", ["$date": 978_307_200_120])
        try settings.write("dates", ["kim": ["$date": 0]])
        #expect(settings.plain.string(forKey: "text") == "Kim")
        #expect(settings.plain.object(forKey: "on") as? Bool == true)
        #expect(settings.plain.integer(forKey: "count") == 4)
        #expect(settings.plain.double(forKey: "size") == 1.5)
        #expect(settings.plain.stringArray(forKey: "list") == ["a", "b"])
        #expect(settings.plain.data(forKey: "json") == Data([0, 255]))
        #expect(settings.plain.object(forKey: "date") as? Date == Date(timeIntervalSinceReferenceDate: 0.12))
        #expect(settings.plain.dictionary(forKey: "dates") as? [String: Date] == ["kim": Date(timeIntervalSince1970: 0)])
    }

    @Test func aDeletedSettingIsGoneForTheAppToo() throws {
        let settings = try Settings()
        settings.plain.set("Sam", forKey: "name")
        try settings.storage.deleteSetting("name", OuroAppSavePermit())
        #expect(settings.plain.object(forKey: "name") == nil)
        #expect(throws: OuroAppFailure.missing) { try settings.storage.setting("name") }
        #expect(throws: OuroAppFailure.missing) { try settings.storage.deleteSetting("name", OuroAppSavePermit()) }
        #expect(try settings.storage.read().revision == 1)
    }

    /// Without the app's own value, the one it registered would be read.
    @Test func aSettingWithADefaultUnderItIsNotDeleted() throws {
        let settings = try Settings(), name = "OuroAppTests-\(UUID().uuidString)"
        settings.plain.register(defaults: [name: 1])
        for value in [1, 2] as [OuroAppValue] {
            if value == 2 { try settings.write(name, value) }
            #expect(throws: OuroAppFailure.refused) { try settings.storage.deleteSetting(name, OuroAppSavePermit()) }
            #expect(try settings.storage.setting(name) == value)
        }
    }

    @Test func changingOnePartLeavesTheOthersExact() throws {
        let settings = try Settings()
        let fine = Date(timeIntervalSinceReferenceDate: 820_434_671.123_456_7)
        settings.plain.set(["sam": fine, "kim": fine], forKey: "dates")
        var dates = try #require(try settings.storage.setting("dates").object)
        dates["kim"] = ["$date": 978_307_201_000]
        try settings.write("dates", .object(dates))
        #expect(settings.plain.dictionary(forKey: "dates") as? [String: Date] == ["sam": fine, "kim": Date(timeIntervalSinceReferenceDate: 1)])
    }

    @Test func aDateThatIsMovedStaysExact() throws {
        let settings = try Settings()
        let fine = [820_434_671.123_456_7, 820_434_999.987_654_3, 5.000_4].map(Date.init(timeIntervalSinceReferenceDate:))
        settings.plain.set(fine, forKey: "list")
        settings.plain.set(["sam": fine[0]], forKey: "stopped")
        let list = try #require(try settings.storage.setting("list").array)
        try settings.write("list", .array([list[2], list[1]]))
        #expect(settings.plain.array(forKey: "list") as? [Date] == [fine[2], fine[1]])
        let stopped = try #require(try settings.storage.setting("stopped")["sam"])
        try settings.write("seen", ["sam": stopped, "kim": ["$date": 978_307_200_001]])
        #expect(settings.plain.dictionary(forKey: "seen") as? [String: Date] == ["sam": fine[0], "kim": Date(timeIntervalSinceReferenceDate: 0.001)])
    }

    @Test(arguments: [("Jos\u{e9}", "Jose\u{301}"), ("Jose\u{301}", "Jos\u{e9}")]) func textIsSavedLetterForLetter(old: String, new: String) throws {
        let settings = try Settings()
        func bytes(_ text: String?) -> [UInt8]? { text.map { Array($0.utf8) } }
        settings.plain.set(old, forKey: "text")
        settings.plain.set([old], forKey: "list")
        settings.plain.set(["name": old], forKey: "member")
        settings.plain.set([old: 1], forKey: "key")
        try settings.write("text", .string(new))
        try settings.write("list", [.string(new)])
        try settings.write("member", ["name": .string(new)])
        try settings.write("key", .object([new: 1]))
        #expect(bytes(settings.plain.string(forKey: "text")) == bytes(new))
        #expect(bytes(settings.plain.stringArray(forKey: "list")?.first) == bytes(new))
        #expect(bytes(settings.plain.dictionary(forKey: "member")?["name"] as? String) == bytes(new))
        #expect(bytes(settings.plain.dictionary(forKey: "key")?.keys.first) == bytes(new))
        #expect(bytes(try settings.storage.setting("text").string) == bytes(new))
        #expect(bytes(try settings.storage.setting("key").object?.keys.first) == bytes(new))
    }

    @Test func aRemovedSettingGoesBackToItsRegisteredDefault() throws {
        let settings = try Settings()
        settings.plain.register(defaults: ["OuroAppTests.sound": true])
        settings.plain.set(false, forKey: "OuroAppTests.sound")
        let same = try #require(UserDefaults(suiteName: settings.name))
        #expect(try settings.storage.setting("OuroAppTests.sound") == false)
        try settings.write("OuroAppTests.sound", nil)
        #expect(same.bool(forKey: "OuroAppTests.sound"))
        #expect(try settings.storage.setting("OuroAppTests.sound") == true)
    }

    @Test func nullRemovesASetting() throws {
        let settings = try Settings()
        settings.plain.set("Sam", forKey: "name")
        try settings.write("name", nil)
        #expect(settings.plain.object(forKey: "name") == nil)
        #expect(throws: OuroAppFailure.missing) { try settings.storage.setting("name") }
    }

    @Test(arguments: [
        ["a": nil], [nil], ["$date": "today"], ["$date": 1.5], ["$date": true], ["$bytes": "not base64!"], ["$bytes": 1], .bytes(Data([1])),
        .number(.infinity),
    ] as [OuroAppValue]) func aValueThatCantBeKeptChangesNothing(value: OuroAppValue) throws {
        let settings = try Settings()
        settings.plain.set("Sam", forKey: "name")
        #expect(throws: OuroAppFailure.refused) { try settings.write("name", value) }
        #expect(settings.plain.string(forKey: "name") == "Sam")
        #expect(try settings.storage.read().revision == 0)
    }

    @Test func aSettingThatWouldComeBackAsAnotherKindIsRefused() throws {
        let settings = try Settings()
        settings.plain.set(["$date": 1], forKey: "odd")
        settings.plain.set(Double.infinity, forKey: "endless")
        for key in ["odd", "endless"] { #expect(throws: OuroAppFailure.refused) { try settings.storage.setting(key) } }
    }

    /// To `UserDefaults`, yes equals 1 and no equals 0, and it skips a save that changes nothing.
    @Test(arguments: [
        (1, .bool(true)), (true, .integer(1)), (0, .bool(false)), (false, .integer(0)), ([1], [.bool(true)]), (["a": 1], ["a": .bool(true)]),
    ] as [(any Sendable, OuroAppValue)]) func yesSavedOverOneIsYes(old: any Sendable, new: OuroAppValue) throws {
        let settings = try Settings()
        settings.plain.set(old, forKey: "choice")
        try settings.write("choice", new)
        #expect(try settings.storage.setting("choice") == new)
    }

    @Test func aStoppedSaveLeavesTheSetting() throws {
        let settings = try Settings()
        settings.plain.set("Sam", forKey: "name")
        let permit = OuroAppSavePermit()
        permit.stop()
        for value in ["Kim", nil] as [OuroAppValue] {
            #expect(throws: OuroAppFailure.cancelled) { try settings.storage.writeSetting("name", value, permit) }
        }
        #expect(settings.plain.string(forKey: "name") == "Sam")
        try settings.write("name", "Kim")
        #expect(try settings.storage.read().revision == 1)
    }

    @Test(arguments: [nil, Bundle.main.bundleIdentifier]) func theAppsOwnSettingsAreTheStandardOnes(suite: String?) throws {
        let key = "OuroAppTests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let place = try TestPlace()
        #expect(throws: OuroAppFailure.missing) { try OuroAppStorage(place.store).setting(key) }
        UserDefaults.standard.set("Sam", forKey: key)
        #expect(throws: OuroAppFailure.missing, "a store that says nothing keeps settings in its own files") { try OuroAppStorage(place.store).setting(key) }
        var store = place.store
        store.keepSettingsInUserDefaults(suite: suite)
        #expect(try OuroAppStorage(store).setting(key) == "Sam")
        try OuroAppStorage(store).writeSetting(key, "Kim", OuroAppSavePermit())
        #expect(UserDefaults.standard.string(forKey: key) == "Kim")
    }

    // MARK: Keys

    @Test func aKeyGoesWhereItsNameSays() throws {
        let place = try TestPlace()
        let logs = TestKeys(), bowls = TestKeys()
        var store = place.store
        store.keepKeys(startingWith: "log/", in: logs)
        store.keepKeys(startingWith: "log/bowl/", in: bowls)
        let storage = OuroAppStorage(store)
        for (value, name) in ["api-token", "log/sam.1", "log/bowl/sam.1", "log/\u{301}", "my-log/a"].enumerated() {
            try storage.writeKey(name, Data([UInt8(value)]), OuroAppSavePermit())
            #expect(try storage.key(name) == Data([UInt8(value)]))
        }
        #expect(try place.store.keys.read("api-token") == Data([0]))
        #expect(try logs.read("sam.1") == Data([1]))
        #expect(try bowls.read("sam.1") == Data([2]))
        #expect(try logs.read("\u{301}") == Data([3]))
        #expect(try place.store.keys.read("my-log/a") == Data([4]))
        #expect(throws: OuroAppFailure.refused) { try storage.key("log/") }
        #expect(throws: OuroAppFailure.refused) { try storage.writeKey("log/", Data(), OuroAppSavePermit()) }
    }

    #if os(iOS)
    /// An item as an app writes it itself.
    private struct Item {
        let service: String
        let account: String
        var synced = false

        private var query: [CFString: Any] {
            [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account, kSecAttrSynchronizable: synced]
        }

        func add(_ data: Data, _ access: CFString) -> OSStatus {
            SecItemAdd(query.merging([kSecValueData: data, kSecAttrAccessible: access]) { $1 } as CFDictionary, nil)
        }

        var data: Data? { read()?[kSecValueData as String] as? Data }
        var access: String? { read()?[kSecAttrAccessible as String] as? String }

        private func read() -> [String: Any]? {
            var found: CFTypeRef?
            let status = SecItemCopyMatching(query.merging([kSecReturnData: true, kSecReturnAttributes: true]) { $1 } as CFDictionary, &found)
            return status == errSecSuccess ? found as? [String: Any] : nil
        }

        func delete() { SecItemDelete(query as CFDictionary) }
    }

    @Test func keysUnderTwoServicesAndInICloudKeychainAreReadAndWrittenBackAsTheyWere() throws {
        let id = UUID().uuidString
        let token = Item(service: "OuroAppTests-\(id)", account: "api-token")
        let device = Item(service: "OuroAppTests-\(id).device", account: "sam.1")
        let log = Item(service: "OuroAppTests-\(id).log-key", account: "sam.1", synced: true)
        let newLog = Item(service: log.service, account: "sam.bowl.2", synced: true)
        let newDevice = Item(service: device.service, account: "sam.2")
        let items = [token, device, log, newLog, newDevice]
        defer { items.forEach { $0.delete() } }
        #expect(token.add(Data([1]), kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly) == errSecSuccess)
        #expect(device.add(Data([2]), kSecAttrAccessibleWhenUnlockedThisDeviceOnly) == errSecSuccess)
        #expect(log.add(Data([3]), kSecAttrAccessibleAfterFirstUnlock) == errSecSuccess)

        let folder = FileManager.default.temporaryDirectory.appending(path: "OuroAppTests-\(id)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        var store = OuroAppStore(folder: folder, keychainService: token.service)
        store.keepKeys(startingWith: "device/", inService: device.service)
        store.keepKeys(startingWith: "log-key/", inService: log.service, synced: true)
        let storage = OuroAppStorage(store)
        func write(_ name: String, _ byte: UInt8) throws { try storage.writeKey(name, Data([byte]), OuroAppSavePermit()) }

        #expect(try storage.key("api-token") == Data([1]))
        #expect(try storage.key("device/sam.1") == Data([2]))
        #expect(try storage.key("log-key/sam.1") == Data([3]))
        #expect(throws: OuroAppFailure.missing) { try storage.key("log-key/kim.1") }

        try write("api-token", 11)
        try write("device/sam.1", 12)
        try write("log-key/sam.1", 13)
        try write("log-key/sam.bowl.2", 14)
        try write("device/sam.2", 15)
        #expect(items.map(\.data) == [11, 12, 13, 14, 15].map { Data([$0]) })
        #expect(items.map(\.access) == [
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, kSecAttrAccessibleAfterFirstUnlock,
            kSecAttrAccessibleAfterFirstUnlock, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ].map { $0 as String })
        // Nothing left the device that shouldn't, and nothing that should be synced has a copy that isn't.
        for item in items { #expect(Item(service: item.service, account: item.account, synced: !item.synced).data == nil) }
    }
    #endif

    // MARK: Files

    @Test func onlyFilesInAProtectedFolderAreProtected() throws {
        var store = try TestPlace().store
        #expect(!store.isProtected("pictures/a.jpg"))
        store.protectFiles(in: "/pictures/")
        store.protectFiles(in: "a/b")
        for path in ["pictures/a.jpg", "/pictures//small/a.jpg", "a/b/c"] { #expect(store.isProtected(path), "\(path)") }
        for path in ["pictures", "pictures2/a.jpg", "my/pictures/a.jpg", "a/c", "log.json"] { #expect(!store.isProtected(path), "\(path)") }
    }

    /// What the host asks the system for. Only a real iPhone also says that it has it.
    private final class Asked: Sendable {
        struct Request: Equatable {
            var protection: FileProtectionType
            /// How much was in the file by then.
            var size: Int?
        }

        private let requests = Mutex<[String: Request]>([:])

        func record<Result>(_ work: () throws -> Result) rethrows -> Result {
            try OuroAppFiles.$setProtection.withValue({ url, protection in
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                self.requests.withLock { $0[url.lastPathComponent] = Request(protection: protection, size: size) }
            }, operation: work)
        }

        /// By file name, and nothing is left for the next time.
        func take() -> [String: Request] {
            requests.withLock { requests in
                defer { requests = [:] }
                return requests
            }
        }
    }

    @Test func aProtectedFileIsShutBeforeAnythingIsInIt() throws {
        let place = try TestPlace()
        var store = place.store
        store.protectFiles(in: "pictures")
        let storage = OuroAppStorage(store)
        let asked = Asked()
        for text in ["first", "second"] {
            try asked.record { try storage.writeFile("pictures/a.jpg", Data(text.utf8), OuroAppSavePermit()) }
            #expect(asked.take().values.contains(.init(protection: .complete, size: 0)))
            #expect(try storage.fileData("pictures/a.jpg") == Data(text.utf8))
            try asked.record { try storage.writeFile("log.json", Data(text.utf8), OuroAppSavePermit()) }
            let open = asked.take().values
            #expect(open.contains(.init(protection: .completeUntilFirstUserAuthentication, size: text.utf8.count)))
            #expect(!open.contains { $0.protection == .complete })
            #expect(try storage.fileData("log.json") == Data(text.utf8))
        }
    }

    @Test(arguments: [(CocoaError.Code.fileWriteNoPermission, OuroAppFailure.locked), (.fileWriteUnknown, .refused)])
    func aFileThatCantBeShutIsNotSaved(code: CocoaError.Code, failure: OuroAppFailure) throws {
        let place = try TestPlace()
        var store = place.store
        store.protectFiles(in: "pictures")
        let storage = OuroAppStorage(store)
        try storage.writeFile("pictures/a.jpg", Data("first".utf8), OuroAppSavePermit())
        OuroAppFiles.$setProtection.withValue({ _, _ in throw CocoaError(code) }) {
            #expect(throws: failure) { try storage.writeFile("pictures/a.jpg", Data("second".utf8), OuroAppSavePermit()) }
        }
        #expect(try storage.fileData("pictures/a.jpg") == Data("first".utf8))
    }

    @Test func aFileThatGotThereAnotherWayIsShutWhenTheStoreOpens() throws {
        let place = try TestPlace()
        var store = place.store
        store.protectFiles(in: "pictures")
        for path in ["pictures/a.jpg", "pictures/small/b.jpg", "log.json"] {
            let url = store.files.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("photo".utf8).write(to: url)
        }
        let asked = Asked()
        _ = try asked.record { try OuroAppStorage(store).read() }
        #expect(asked.take().filter { $0.value.protection == .complete }.keys.sorted() == ["a.jpg", "b.jpg", "pictures", "small"])
        #expect(try OuroAppStorage(store).fileData("pictures/a.jpg") == Data("photo".utf8))
    }
}
