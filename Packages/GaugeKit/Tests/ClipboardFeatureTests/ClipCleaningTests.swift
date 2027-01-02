import Foundation
import Testing

@testable import ClipboardFeature

/// Pins what is deleted by itself, and what never is.
@Suite struct ClipCleaningTests {
    typealias Harness = StoreHarness

    private let day: TimeInterval = 86_400

    @Test func oldItemsGo() async throws {
        try await Harness.run { harness in
            try await harness.save("old")
            let used = try await harness.save("used")
            harness.wait(day / 2)
            try await harness.save("new")
            harness.wait(day / 2 + 10)
            try await harness.store.touch([used.id])
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try await harness.list() == ["used", "new", "old"])
            try await harness.store.clean(keepsFor: day, limit: .max)
            #expect(try await harness.list() == ["used", "new"])
            #expect(try await harness.list(matching: "old").isEmpty)
        }
    }

    @Test func overTheLimitTheOldestGo() async throws {
        try await Harness.run { harness in
            for byte in UInt8(1)...4 { _ = try await harness.store.save(Harness.picture(byte)) }
            try await harness.store.clean(keepsFor: nil, limit: 400_000)
            #expect(try await harness.list().count == 4)
            try await harness.store.clean(keepsFor: nil, limit: 250_000)
            #expect(try await harness.list().count == 2)
            #expect(try harness.files("Blobs").count == 2)
            #expect(try await harness.store.content(4) == Harness.picture(4))
        }
    }

    /// The limit is for the room on the disk, and a picture of a page takes more of it than its address.
    @Test func previewsCountToo() async throws {
        try await Harness.run { harness in
            let old = try await harness.save("https://a.com")
            let new = try await harness.save("https://b.com")
            let preview = LinkPreview(state: .ready, site: "", tries: 1)
            for id in [old.id, new.id] {
                try await harness.store.setPreview(preview, image: Data(count: 1_000), icon: Data(count: 10), id)
            }
            try await harness.store.clean(keepsFor: nil, limit: 1_100)
            #expect(try await harness.list() == ["https://b.com"])
        }
    }

    /// A text takes several times its size in the search, whatever it is made of.
    @Test func theIndexCountsToo() async throws {
        try await Harness.run { harness in
            var random = SystemRandomNumberGenerator()
            for _ in 0..<4 {
                let letters = (0..<100_000).map { _ in "abcdefghijklmnopqrstuvwxyz    ".randomElement(using: &random) }
                try await harness.save(String(letters.compactMap(\.self)))
            }
            try await harness.store.clean(keepsFor: nil, limit: 1_300_000)
            #expect(try await harness.list().count == 2)
            harness.wait(3_600)
            try await harness.store.clean(keepsFor: nil, limit: .max)
            let size = try FileManager.default.attributesOfItem(atPath: harness.file.path)[.size] as? Int ?? .max
            #expect(size < 1_300_000)
        }
    }

    /// The link is put there while the store is open.
    @Test(arguments: ["Blobs", "Previews"]) func aLinkMadeLaterIsntFollowedEither(_ folder: String) async throws {
        try await Harness.run { harness in
            let outside = harness.parent.appending(path: "outside", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
            try Data([1]).write(to: outside.appending(path: "file"))
            let url = harness.directory.appending(path: folder)
            func link() throws {
                try FileManager.default.removeItem(atPath: url.path)
                try FileManager.default.createSymbolicLink(at: url, withDestinationURL: outside)
            }
            try link()
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path) == ["file"])
            try link()
            let clip = try await harness.store.save(Harness.picture())
            let preview = LinkPreview(state: .ready, site: "", tries: 1)
            try await harness.store.setPreview(preview, image: Data([1]), icon: nil, clip.id)
            #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path) == ["file"])
            #expect(try await harness.store.content(clip.id) == Harness.picture())
            // What is somewhere else isn't the item's, even under the same name.
            guard folder == "Blobs" else { return }
            let name = try harness.files(folder)[0]
            try Data(repeating: 1, count: 100_000).write(to: outside.appending(path: name))
            try link()
            #expect(try await harness.store.content(clip.id) == nil)
        }
    }

    @Test func pinnedAndCollectedItemsStayAndDontCount() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let pinned = try await store.save(Harness.picture(1))
            let collected = try await store.save(Harness.picture(2))
            let plain = try await store.save(Harness.picture(3))
            let work = try await store.addCollection("Work", .blue)
            try await store.setPinned(true, [pinned.id])
            try await store.move([collected.id], toCollection: work.id)
            try await store.touch([pinned.id, collected.id])
            try await store.clean(keepsFor: nil, limit: 100_000)
            #expect(try await store.count(.all, kind: nil, matching: "") == 3)
            harness.wait(10 * day)
            try await store.clean(keepsFor: day, limit: 0)
            #expect(try await store.clip(plain.id) == nil)
            #expect(try await store.count(.all, kind: nil, matching: "") == 2)
        }
    }

    @Test func leftoverFilesGo() async throws {
        try await Harness.run { harness in
            let clip = try await harness.store.save(Harness.picture())
            let manager = FileManager.default
            let outside = harness.parent.appending(path: "outside")
            let beside = harness.directory.appending(path: "beside")
            for file in [outside, beside] { try Data([1]).write(to: file) }
            for folder in ["Blobs", "Previews"] {
                let folder = harness.directory.appending(path: folder)
                try Data([1]).write(to: folder.appending(path: UUID().uuidString))
                try manager.createSymbolicLink(at: folder.appending(path: "link"), withDestinationURL: outside)
            }
            try await harness.store.clean(keepsFor: nil, limit: .max)
            #expect(try harness.files("Blobs").count == 1 && harness.files("Previews").isEmpty)
            #expect(try await harness.store.content(clip.id) == Harness.picture())
            #expect(manager.fileExists(atPath: outside.path) && manager.fileExists(atPath: beside.path))
        }
    }

    /// Whoever puts a link in place of a folder mustn't have Gauge empty another one.
    @Test(arguments: ["Blobs", "Previews"])
    func aLinkInPlaceOfAFolderIsntFollowed(_ folder: String) async throws {
        try await Harness.run { harness in
            let outside = harness.parent.appending(path: "outside", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
            try Data([1]).write(to: outside.appending(path: "file"))
            try FileManager.default.createSymbolicLink(
                at: harness.directory.appending(path: folder), withDestinationURL: outside)
        } _: { harness in
            _ = try await harness.store.save(Harness.picture())
            try await harness.store.clean(keepsFor: nil, limit: 0)
            let outside = harness.parent.appending(path: "outside")
            #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path) == ["file"])
        }
    }

    @Test func clearKeepsPinnedAndCollected() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let pinned = try await harness.save("pinned")
            let collected = try await harness.save("collected")
            try await harness.save("plain")
            _ = try await store.save(Harness.picture())
            let work = try await store.addCollection("Work", .blue)
            try await store.setPinned(true, [pinned.id])
            try await store.move([collected.id], toCollection: work.id)
            try await store.clear()
            #expect(try await harness.list() == ["collected", "pinned"])
            #expect(try await harness.list(matching: "plain").isEmpty)
            #expect(try harness.files("Blobs").isEmpty)
            #expect(try await store.collections() == [work])
        }
    }

    @Test func aTimeInTheFutureIsNoReasonToDelete() async throws {
        try await Harness.run { harness in
            harness.wait(1_000 * day)
            try await harness.save("future")
            harness.wait(-1_000 * day)
            try await harness.save("now")
            try await harness.store.clean(keepsFor: day, limit: .max)
            #expect(try await harness.list() == ["now", "future"])
        }
    }
}
