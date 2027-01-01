import AppKit
import Foundation
import Testing

@testable import ClipboardFeature

/// Pictures and their texts, and the previews of links.
extension ClipStoreTests {
    @Test func copiedAgainAPictureKeepsItsTextAndALinkItsPreview() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let picture = try await store.save(Harness.picture())
            try await store.setImageText("words", picture.id)
            #expect(try await store.save(Harness.picture()).imageText == "words")
            let link = try await harness.save("https://a.com")
            let preview = LinkPreview(state: .ready, title: "A", site: "a.com", tries: 1)
            try await store.setPreview(preview, image: nil, icon: nil, link.id)
            #expect(try await harness.save("https://a.com").preview == preview)
        }
    }

    @Test func aPictureHasTheSizeItIsShownIn() async throws {
        try await Harness.run { harness in
            let image = try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 30, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let data = try #require(image.representation(using: .png, properties: [:]))
            let form = ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: data)
            let copied = Copied(kind: .image, text: "", forms: [form], source: ClipSource())
            #expect(try await harness.store.save(copied).pixelSize == CGSize(width: 30, height: 20))
            #expect(try await harness.store.save(Harness.picture()).pixelSize == nil)
        }
    }

    @Test func anEditedLinkLosesThePreviewOfTheOldOne() async throws {
        try await Harness.run { harness in
            let clip = try await harness.save("https://a.com")
            let preview = LinkPreview(state: .ready, site: "a.com", tries: 1)
            try await harness.store.setPreview(preview, image: Data([1]), icon: nil, clip.id)
            #expect(try await harness.store.replaceText(clip.id, with: "https://a.com").preview != nil)
            #expect(try await harness.store.replaceText(clip.id, with: "https://b.com").preview == nil)
            #expect(try harness.files("Previews").isEmpty)
        }
    }

    @Test func aPreviewsFilesAreTheStoresOwn() async throws {
        try await Harness.run { harness in
            let store = harness.store
            let id = try await harness.save("https://a.com").id
            let given = LinkPreview(
                state: .ready, title: "A", site: "a.com", imageFile: "../../x", iconFile: "y", tries: 1)
            try await store.setPreview(given, image: Data([1]), icon: nil, id)
            var preview = try #require(try await store.clip(id)?.preview)
            let image = try #require(preview.imageFile)
            #expect(UUID(uuidString: image) != nil && preview.iconFile == nil)
            #expect(try Data(contentsOf: store.previewFile(image)) == Data([1]))
            // Given back as it is, it keeps its picture; with another picture the old one goes.
            preview.tries = 2
            try await store.setPreview(preview, image: nil, icon: Data([2]), id)
            #expect(try await store.clip(id)?.preview?.imageFile == image)
            try await store.setPreview(preview, image: Data([3]), icon: nil, id)
            #expect(try harness.files("Previews").count == 1)
            // Meanwhile deleted: nothing is left behind.
            try await store.delete([id])
            try await store.setPreview(preview, image: Data([3]), icon: nil, id)
            #expect(try harness.files("Previews").isEmpty)
            let outside = store.previewFile("../../x")
            #expect(outside.deletingLastPathComponent().lastPathComponent == "Previews")
        }
    }

    @Test func picturesWaitForTheirText() async throws {
        try await Harness.run { harness in
            let store = harness.store
            var ids: [Int64] = []
            for byte in UInt8(1)...3 { ids.append(try await store.save(Harness.picture(byte)).id) }
            try await harness.save("text")
            #expect(try await store.imagesWithoutText(limit: 2) == [ids[2], ids[1]])
            try await store.setImageText("", ids[2])
            try await store.setImageText("words", ids[1])
            #expect(try await store.imagesWithoutText(limit: 10) == [ids[0]])
            try await store.deleteImageTexts()
            #expect(try await store.imagesWithoutText(limit: 10).count == 3)
            #expect(try await store.count(.all, kind: nil, matching: "words") == 0)
        }
    }

    /// One that isn't to be read doesn't keep those behind it waiting.
    @Test @MainActor func onlyPicturesToReadAreListed() async throws {
        try await ImageTextHarness.run { harness in
            let first = try await harness.save(1, width: 32, height: 32)
            try await harness.save(2, width: 31, height: 400)
            try await harness.save(3, width: 400, height: 31)
            try await harness.save(4, isSecret: true)
            #expect(try await harness.store.store.imagesWithoutText(limit: 1) == [first])
        }
    }

    /// A file that is gone or closed to Gauge stays so. All else may pass.
    @Test func aPictureIsGivenWithoutItsOtherForms() async throws {
        try await Harness.run { harness in
            let store = harness.store
            var copied = Harness.picture()
            let data = try #require(copied.forms.first?.data)
            copied.forms.append(ClipForm(type: "other", data: Data(repeating: 9, count: 200_000)))
            let id = try await store.save(copied).id
            let files = try harness.files("Blobs").map { harness.directory.appending(path: "Blobs/\($0)") }
            let other = try #require(files.first { (try? Data(contentsOf: $0))?.first == 9 })
            let picture = try #require(files.first { $0 != other })
            try FileManager.default.removeItem(at: other)
            #expect(try await store.picture(id) == data)
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: picture.path)
            #expect(try await store.picture(id) == nil)
            try FileManager.default.removeItem(at: picture)
            #expect(try await store.picture(id) == nil)
            try harness.database().execute("ALTER TABLE forms RENAME TO away")
            await #expect(throws: ClipStoreError.database(code: 1)) { try await store.picture(id) }
        }
    }

    @Test func deletingPreviewsKeepsTheLinks() async throws {
        try await Harness.run { harness in
            let link = try await harness.save("https://a.com")
            let preview = LinkPreview(state: .ready, title: "Title", site: "a.com", tries: 1)
            try await harness.store.setPreview(preview, image: Data([1]), icon: Data([2]), link.id)
            try await harness.store.deletePreviews()
            #expect(try await harness.store.clip(link.id)?.preview == nil)
            #expect(try harness.files("Previews").isEmpty)
            #expect(try await harness.list(matching: "title").isEmpty)
        }
    }
}
