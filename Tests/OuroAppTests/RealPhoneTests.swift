#if os(iOS)
import Foundation
import LocalAuthentication
import Testing
@testable import OuroApp

private let isRealPhone: Bool = {
    #if targetEnvironment(simulator)
    false
    #else
    true
    #endif
}()

/// How iOS says a file is protected. A simulator takes the request and then says the file has no protection, so these need a real iPhone.
@Suite(.enabled(if: isRealPhone)) struct RealPhoneTests {
    private func protection(_ path: String, in store: OuroAppStore) throws -> FileProtectionType? {
        try FileManager.default.attributesOfItem(atPath: store.files.appending(path: path).path)[.protectionKey] as? FileProtectionType
    }

    @Test func aProtectedFileStaysProtectedWhenItIsWrittenOver() throws {
        let place = try TestPlace()
        var store = place.store
        store.protectFiles(in: "pictures")
        let storage = OuroAppStorage(store)
        for text in ["first", "second"] {
            for path in ["pictures/a.jpg", "pictures/small/b.jpg", "log.json"] {
                try storage.writeFile(path, Data(text.utf8), OuroAppSavePermit())
                #expect(try storage.fileData(path) == Data(text.utf8))
            }
            #expect(try protection("pictures/a.jpg", in: store) == .complete)
            #expect(try protection("pictures/small/b.jpg", in: store) == .complete)
            #expect(try protection("log.json", in: store) == .completeUntilFirstUserAuthentication)
        }
        // Without a passcode a phone never shuts its files, so this says whether a locked read could be tried on this one.
        print("PHONE has a passcode: \(LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil))")
    }

    @Test func aFileThatGotThereAnotherWayIsProtectedWhenTheStoreOpens() throws {
        let place = try TestPlace()
        var store = place.store
        store.protectFiles(in: "pictures")
        for path in ["pictures/a.jpg", "log.json"] {
            let url = store.files.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("photo".utf8).write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
        }
        #expect(try protection("pictures/a.jpg", in: store) == .completeUntilFirstUserAuthentication)
        _ = try OuroAppStorage(store).read()
        #expect(try protection("pictures/a.jpg", in: store) == .complete)
        #expect(try protection("log.json", in: store) == .completeUntilFirstUserAuthentication)
    }
}
#endif
