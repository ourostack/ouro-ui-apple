#if os(iOS)
import Foundation
import LocalAuthentication
import XCTest
@testable import OuroApp

/// How iOS says a file is protected. A simulator takes the request and then says the file has no protection, so these need a real iPhone.
///
/// They use XCTest and nothing from the other tests, so that they can also be built as UI tests, where Xcode has no Swift Testing. In
/// Google's Test Lab only tests in a runner of their own have run without an Apple certificate.
final class RealPhoneTests: XCTestCase {
    private var folder = URL.temporaryDirectory

    override func setUpWithError() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("It needs a real iPhone.")
        #else
        folder = .temporaryDirectory.appending(path: "RealPhoneTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let made = folder
        addTeardownBlock { try FileManager.default.removeItem(at: made) }
        #endif
    }

    private func store() -> OuroAppStore {
        var store = OuroAppStore(folder: folder, keychainService: "unused")
        store.protectFiles(in: "pictures")
        return store
    }

    private func protection(_ path: String, in store: OuroAppStore) throws -> FileProtectionType? {
        try FileManager.default.attributesOfItem(atPath: store.files.appending(path: path).path)[.protectionKey] as? FileProtectionType
    }

    func testAProtectedFileStaysProtectedWhenItIsWrittenOver() throws {
        let store = store()
        let storage = OuroAppStorage(store)
        for text in ["first", "second"] {
            for path in ["pictures/a.jpg", "pictures/small/b.jpg", "log.json"] {
                try storage.writeFile(path, Data(text.utf8), OuroAppSavePermit())
                XCTAssertEqual(try storage.fileData(path), Data(text.utf8))
            }
            XCTAssertEqual(try protection("pictures/a.jpg", in: store), .complete)
            XCTAssertEqual(try protection("pictures/small/b.jpg", in: store), .complete)
            XCTAssertEqual(try protection("log.json", in: store), .completeUntilFirstUserAuthentication)
        }
        // Without a passcode a phone never shuts its files, so this says whether a locked read could be tried on this one.
        print("PHONE has a passcode: \(LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil))")
    }

    func testAFileThatGotThereAnotherWayIsProtectedWhenTheStoreOpens() throws {
        let store = store()
        for path in ["pictures/a.jpg", "log.json"] {
            let url = store.files.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("photo".utf8).write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
        }
        XCTAssertEqual(try protection("pictures/a.jpg", in: store), .completeUntilFirstUserAuthentication)
        _ = try OuroAppStorage(store).read()
        XCTAssertEqual(try protection("pictures/a.jpg", in: store), .complete)
        XCTAssertEqual(try protection("log.json", in: store), .completeUntilFirstUserAuthentication)
    }
}
#endif
