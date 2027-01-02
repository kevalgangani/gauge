import Foundation
import GaugeTestSupport
import ImageIO
import Testing

@testable import ClipboardFeature

/// Pins where the size of a copied picture comes from, and that nothing is lost or late because of it.
@Suite(.serialized) @MainActor struct PictureSizeTests {
    private typealias Folder = PictureHelperTests.Folder

    private static func copied(_ data: Data) -> Copied {
        Copied(kind: .image, text: "", forms: [ClipForm(type: "public.tiff", data: data)], source: ClipSource())
    }

    private static func tiff(_ width: Int = 30) throws -> Data {
        try PictureHelperTests.picture(width, 20, type: "public.tiff")
    }

    /// A picture of 30 x 20 that says it lies on its side.
    private static func turned(_ type: String) throws -> Data {
        let plain = try #require(CGImageSourceCreateWithData(PictureHelperTests.picture(30, 20) as CFData, nil))
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, type as CFString, 1, nil))
        CGImageDestinationAddImageFromSource(
            target, plain, 0, [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(target))
        return data as Data
    }

    // MARK: Without the helper

    @Test func aPNGAndAJPEGNeedNoHelper() async throws {
        let helper = PictureHelper(program: nil)
        for type in ["public.png", "public.jpeg"] {
            let size = try await helper.size(of: PictureHelperTests.picture(30, 20, type: type))
            #expect(size == CGSize(width: 30, height: 20), "\(type)")
            #expect(try await helper.size(of: Self.turned(type)) == CGSize(width: 20, height: 30), "\(type)")
        }
        #expect(await helper.size(of: Data("no picture".utf8)) == nil)
        // One that breaks off has said it by then.
        #expect(
            try await helper.size(of: PictureHelperTests.picture(30, 20).dropLast(12)) == CGSize(width: 30, height: 20))
        #expect(try await helper.size(of: PictureHelperTests.picture(30, 20).prefix(28)) == nil)
    }

    // MARK: With it

    @Test func theHelperTellsTheSizeOfAnyOther() async throws {
        try await PictureHelperTests.inFolder(#"echo "$*" > arguments; cat > input; printf "30 20""#) { folder in
            let helper = PictureHelper(program: folder.program)
            let data = try Self.tiff()
            #expect(await helper.size(of: data) == CGSize(width: 30, height: 20))
            #expect(folder.text("arguments") == "--make-picture-small size\n")
            #expect(try Data(contentsOf: folder.url.appending(path: "input")) == data)
            #expect(try PictureQuestion.size.answer(to: Self.turned("public.tiff")) == Data("20 30".utf8))
        }
    }

    @Test(arguments: [
        "printf '30 20'; exit 71", "printf '30'", "printf '0 20'", "printf '30 20 10'", "printf '30 99999999999'",
        "head -c 2000 /dev/zero", "exec sleep 60",
    ]) func aBadAnswerIsNoSize(_ end: String) async throws {
        try await PictureHelperTests.inFolder("cat > /dev/null; \(end)") { folder in
            let helper = PictureHelper(program: folder.program, sizeTimeout: .milliseconds(1_000))
            let data = try Self.tiff()
            let start = ContinuousClock.now
            #expect(await helper.size(of: data) == nil)
            #expect(ContinuousClock.now - start < .seconds(5))
        }
    }

    /// Pictures that are made small can take nine seconds each.
    @Test func aSizeWaitsForNoPicture() async throws {
        let script = #"if [ "$2" = size ]; then cat > /dev/null; printf "30 20"; else exec sleep 60; fi"#
        try await PictureHelperTests.inFolder(script) { folder in
            let helper = PictureHelper(program: folder.program)
            let picture = Task {
                await helper.picture(.init(id: 1, file: nil), PictureHelperTests.wanted, date: .now) {
                    PictureHelperTests.webP
                }
            }
            #expect(await waitUntil { folder.starts == 1 })
            let data = try Self.tiff()
            #expect(await helper.size(of: data) == CGSize(width: 30, height: 20))
            picture.cancel()
            _ = await picture.value
        }
    }

    // MARK: Saving

    private func sizes(_ harness: RecorderHarness) async throws -> [CGSize?] {
        try await harness.store.store.clips(.all, kind: .image, matching: "", offset: 0, limit: 10).map(\.pixelSize)
    }

    @Test func aCopiedPictureIsSavedWithItsSize() async throws {
        try await PictureHelperTests.inFolder(#"cat > /dev/null; printf "30 20""#) { folder in
            try await RecorderHarness.run(helper: PictureHelper(program: folder.program)) { harness async throws in
                harness.mac.copy(.copied(Self.copied(try Self.tiff())))
                await harness.recorder.check()
                #expect(try await sizes(harness) == [CGSize(width: 30, height: 20)])
            }
        }
    }

    /// Whoever copies three things while the first one's size is found out has all three, in their order.
    @Test func copiesMeanwhileAreSavedInTheirOrder() async throws {
        let script = #"cat > /dev/null; while [ ! -e go ]; do sleep 0.02; done; printf "30 20""#
        try await PictureHelperTests.inFolder(script) { folder in
            let helper = PictureHelper(program: folder.program, sizeTimeout: .seconds(20))
            try await RecorderHarness.run(helper: helper) { harness async throws in
                var saved: [String] = []
                harness.recorder.onSave = { saved.append($0.kind == .image ? "picture" : $0.excerpt) }
                harness.mac.copy(.copied(Self.copied(try Self.tiff())))
                let first = Task { await harness.recorder.check() }
                #expect(await waitUntil { folder.starts == 1 && harness.recorder.saving == nil })
                var others: [Task<Void, Never>] = []
                for text in ["b", "c"] {
                    harness.mac.copy(text)
                    let reads = harness.mac.reads.count
                    others.append(Task { await harness.recorder.check() })
                    // Until it is in line. Before that the next copy takes its place, as what is on the clipboard.
                    #expect(await waitUntil { harness.mac.reads.count > reads && harness.recorder.saving == nil })
                }
                // The store is free, and none of them overtakes the first.
                #expect(try await harness.list().isEmpty)
                try folder.save(Data(), "go")
                await first.value
                for other in others { await other.value }
                #expect(saved == ["picture", "b", "c"])
                #expect(try await harness.list() == ["c", "b", ""])
                #expect(try await sizes(harness) == [CGSize(width: 30, height: 20)])
            }
        }
    }

    @Test func quittingWaitsForNoSize() async throws {
        try await PictureHelperTests.inFolder("exec sleep 60") { folder in
            let helper = PictureHelper(program: folder.program, sizeTimeout: .seconds(50))
            try await RecorderHarness.run(helper: helper) { harness async throws in
                harness.mac.copy(.copied(Self.copied(try Self.tiff())))
                let copy = Task { await harness.recorder.check() }
                #expect(await waitUntil { folder.starts == 1 })
                let start = ContinuousClock.now
                await harness.recorder.flush()
                #expect(ContinuousClock.now - start < .seconds(5))
                await copy.value
                #expect(try await sizes(harness) == [nil])
            }
        }
    }

    /// Nobody could tell it in time, and it may still be a good picture.
    @Test func textIsLookedForInOneWithoutASize() async throws {
        try await ImageTextHarness.run { harness in
            let id = try await harness.store.store.save(Self.copied(try Self.tiff(40))).id
            await harness.reader.wake()
            #expect(try await harness.text(id) == "words")
        }
    }
}
