import Foundation
@testable import OuroA2UI
import OuroHX
import Testing

/// `OuroScreenPictures`, with files that answer when the test says so.
@Suite @MainActor struct ScreenPicturesTests {
    /// Each read waits for the test to answer it.
    @MainActor private final class Files {
        var reads: [(path: String, answer: CheckedContinuation<Data?, Never>)] = []

        func answer(_ data: Data?) async throws {
            while reads.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
            reads.removeFirst().answer.resume(returning: data)
        }

        func read(_ path: String) async -> Data? { await withCheckedContinuation { reads.append((path, $0)) } }
    }

    private let files = Files()

    private func pictures(room: Int = 1 << 20) -> OuroScreenPictures { OuroScreenPictures(room: room) { [files] path in await files.read(path) } }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(100)) }

    /// A lossless WebP of 16 by 8 red pixels.
    private let red = Data(base64Encoded: "UklGRhwAAABXRUJQVlA4TA8AAAAvD8ABAAcQ/Y/+ByKi/wEA")!

    @Test(.timeLimit(.minutes(1))) func aFileWrittenWhileItIsReadIsReadAgain() async throws {
        let pictures = pictures(), place = pictures.place("a.webp")
        pictures.appeared(place)
        pictures.fileWritten("a.webp")
        try await files.answer(nil)
        try await files.answer(red)
        while place.image == nil { try await Task.sleep(for: .milliseconds(5)) }
        // It has its picture, so a later one isn't read.
        pictures.fileWritten("a.webp")
        try await settle()
        #expect(files.reads.isEmpty && place.image != nil)
    }

    @Test(.timeLimit(.minutes(1))) func aFileDeletedWhileItIsReadDoesNotShow() async throws {
        let pictures = pictures(), place = pictures.place("/a.webp")
        pictures.appeared(place)
        pictures.fileDeleted("a.webp")
        try await files.answer(red)
        try await settle()
        #expect(place.image == nil && files.reads.isEmpty)
        pictures.fileWritten("a.webp")
        try await files.answer(red)
        while place.image == nil { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test(.timeLimit(.minutes(1))) func picturesOffTheScreenStayWhileThereIsRoom() async throws {
        func show(_ path: String, in pictures: OuroScreenPictures) async throws -> Int {
            let place = pictures.place(path)
            pictures.appeared(place)
            try await files.answer(red)
            while place.image == nil { try await Task.sleep(for: .milliseconds(5)) }
            return place.image?.byteCount ?? 0
        }
        let size = try await show("a.webp", in: pictures())
        let pictures = pictures(room: size * 2)
        for path in ["a.webp", "b.webp"] { _ = try await show(path, in: pictures) }
        // The first is drawn again, so the second is the one to go.
        pictures.appeared(pictures.place("a.webp"))
        _ = try await show("c.webp", in: pictures)
        #expect(["a.webp", "b.webp", "c.webp"].map { pictures.place($0).image != nil } == [true, false, true])
    }
}
