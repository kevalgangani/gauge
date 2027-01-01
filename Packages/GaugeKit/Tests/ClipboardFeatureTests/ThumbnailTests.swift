import AppKit
import GaugeTestSupport
import ImageIO
import Testing
import UniformTypeIdentifiers
import os

@testable import ClipboardFeature

/// Pins that pictures are made small, kept for a while, and not made for nothing.
@Suite(.serialized) struct ThumbnailTests {
    /// A PNG of one color, in gray so that a large one is quick to make.
    private static func png(_ width: Int, _ height: Int, isInterlaced: Bool = false) throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination, try #require(context.makeImage()),
            [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGInterlaceType: isInterlaced ? 1 : 0]] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// Gives `data` for every item and counts how often.
    private final class Reader: Sendable {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let data: Data
        init(_ data: Data) { self.data = data }
        var thumbnails: Thumbnails {
            Thumbnails { [self] _ in
                count.withLock { $0 += 1 }
                return data
            }
        }
    }

    @Test func aPictureIsDecodedSmall() async throws {
        let picture = try #require(
            await Reader(Self.png(8_000, 6_000)).thumbnails.picture(1, side: 226, scale: 2))
        #expect(picture.width == 452 && picture.height == 339)
    }

    /// An interlaced one is decoded whole, so a small file could take all memory.
    @Test func aPictureThatWouldTakeTooMuchMemoryIsntDecoded() async throws {
        let large = try Self.png(6_000, 6_000, isInterlaced: true)
        #expect(await Reader(large).thumbnails.picture(1, side: 226, scale: 2) == nil)
        try await Clips.withFiles(["large.png"]) { files in
            let file = try #require(files.first)
            try large.write(to: file)
            let size = CGSize(width: 226, height: 112)
            #expect(await Thumbnails { _ in nil }.picture(at: file, of: 1, covering: size, scale: 2) == nil)
        }
        let small = try Self.png(600, 400, isInterlaced: true)
        #expect(await Reader(small).thumbnails.picture(1, side: 226, scale: 2)?.width == 452)
    }

    @Test(arguments: [
        (UTType.jpeg, false, 12_000.0, 9_000.0, true), (.png, false, 18_048, 3_384, true),
        (.png, false, 16_000, 16_000, false), (.png, true, 6_016, 3_384, true), (.png, true, 16_000, 16_000, false),
        (.gif, false, 12_000, 9_000, false), (.webP, false, 12_000, 9_000, false), (.heic, false, 12_000, 9_000, true),
        (.png, false, 1e300, 1e300, false),
    ]) func largePhotosAndScreenshotsAreDecoded(
        _ type: UTType, _ isInterlaced: Bool, _ width: Double, _ height: Double, _ isDecoded: Bool
    ) {
        let size = CGSize(width: width, height: height)
        #expect(Thumbnails.canDecode(type.identifier, size, isInterlaced: isInterlaced) == isDecoded)
    }

    @Test func picturesAreMadeOneAtATime() async throws {
        let data = try Self.png(4, 4)
        let state = OSAllocatedUnfairLock(initialState: (now: 0, most: 0, all: 0))
        let thumbnails = Thumbnails { _ in
            state.withLock { $0 = ($0.now + 1, max($0.most, $0.now + 1), $0.all + 1) }
            try? await Task.sleep(for: .milliseconds(20))
            state.withLock { $0.now -= 1 }
            return data
        }
        await withTaskGroup(of: Bool.self) { group in
            // Each of four is wanted by two cards.
            for id in 0..<8 {
                group.addTask { await thumbnails.picture(Int64(id / 2), side: 10, scale: 1) != nil }
            }
            for await isThere in group { #expect(isThere) }
        }
        #expect(state.withLock { $0.most } == 1)
        #expect(state.withLock { $0.all } == 4)
    }

    @Test func whatIsForgottenWhileItIsReadIsntKept() async throws {
        let data = try Self.png(4, 4)
        let (started, go) = (AsyncStream<Void>.makeStream(), AsyncStream<Void>.makeStream())
        let thumbnails = Thumbnails { _ in
            started.continuation.yield()
            for await _ in go.stream { break }
            return data
        }
        let task = Task { await thumbnails.picture(1, side: 10, scale: 1) }
        for await _ in started.stream { break }
        await thumbnails.forgetAll()
        go.continuation.yield()
        _ = await task.value
        #expect(await thumbnails.count == 0)
    }

    /// A deleted picture is nowhere any more, and a closed panel keeps none.
    @Test @MainActor func deletedPicturesAndThoseOfAClosedPanelAreForgotten() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            let pictures = CardPictures(store: model.store, icons: AppIcons())
            let hosted = HostedView(PanelView(model: model, pictures: pictures).frame(height: 338), width: 1_412)
            @MainActor func count(becomes count: Int) async throws {
                let end = ContinuousClock.now + .seconds(5)
                while await pictures.thumbnails.count != count, .now < end {
                    _ = hosted.window
                    try await Task.sleep(for: .milliseconds(20))
                }
                #expect(await pictures.thumbnails.count == count)
            }
            // The coast, the walker and the chart.
            try await count(becomes: 3)
            await model.perform(.delete, on: model.clips.filter { $0.kind == .image }.map(\.id))
            try await count(becomes: 2)
            await model.perform(.delete, on: [try #require(model.clips.first).id])
            try await count(becomes: 1)
            // What only isn't listed stays.
            model.search = "venue"
            await model.settle()
            _ = try await hosted.elements()
            #expect(await pictures.thumbnails.count == 1)
            model.didClose()
            try await count(becomes: 0)
        }
    }

    @Test func aSmallPictureIsntBlownUp() async throws {
        let picture = try #require(await Reader(Self.png(20, 10)).thumbnails.picture(1, side: 226, scale: 2))
        #expect(picture.width == 20 && picture.height == 10)
    }

    @Test func aPictureIsKeptUntilSixtyOthersCame() async throws {
        let reader = Reader(try Self.png(4, 4))
        let thumbnails = reader.thumbnails
        for id in 0..<60 { _ = await thumbnails.picture(Int64(id), side: 10, scale: 1) }
        // Used again, so the second is now the oldest.
        _ = await thumbnails.picture(0, side: 10, scale: 1)
        #expect(reader.count.withLock { $0 } == 60)
        _ = await thumbnails.picture(60, side: 10, scale: 1)
        _ = await thumbnails.picture(0, side: 10, scale: 1)
        #expect(reader.count.withLock { $0 } == 61)
        _ = await thumbnails.picture(1, side: 10, scale: 1)
        #expect(reader.count.withLock { $0 } == 62)
        #expect(await thumbnails.count == 60)
    }

    @Test func aCardThatLeftGetsNothingRead() async throws {
        let reader = Reader(try Self.png(4, 4))
        let thumbnails = reader.thumbnails
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await thumbnails.picture(1, side: 10, scale: 1)
        }
        #expect(await task.value == nil)
        #expect(reader.count.withLock { $0 } == 0)
    }

    @Test func whatIsNoPictureGivesNone() async {
        #expect(await Reader(Data("no picture".utf8)).thumbnails.picture(1, side: 10, scale: 1) == nil)
        #expect(await Thumbnails { _ in nil }.picture(1, side: 10, scale: 1) == nil)
    }

    @Test func aPreviewsPictureCoversItsPlace() async throws {
        try await Clips.withFiles(["wide.png"]) { files in
            let file = try #require(files.first)
            try Self.png(900, 300).write(to: file)
            let thumbnails = Thumbnails { _ in nil }
            let picture = try #require(
                await thumbnails.picture(at: file, of: 1, covering: CGSize(width: 226, height: 112), scale: 2))
            #expect(picture.height >= 224 && picture.width < 900)
        }
    }

    @Test func aStoredPictureIsRead() async throws {
        try await StoreHarness.run { harness in
            let data = try Self.png(40, 20)
            let copied = Copied(
                kind: .image, text: "", forms: [ClipForm(type: "public.png", data: data)], source: ClipSource())
            let id = try await harness.store.save(copied).id
            let picture = await Thumbnails(store: harness.store).picture(id, side: 10, scale: 1)
            #expect(picture?.width == 10)
        }
    }

    /// The picture of an image card, and a site's icon: nothing is drawn in their place while they load.
    @Test @MainActor func cardsInSightLoadTheirPictures() async throws {
        try await StoreHarness.run { @MainActor harness in
            let id = try await harness.save(SampleClips.coast).id
            try await harness.store.setPreview(
                LinkPreview(state: .noImage, title: "Ten walks", site: "", tries: 1), image: nil,
                icon: SampleClips.iconPicture, id)
            let link = try #require(await harness.store.clip(id))
            let form = ClipForm(type: "public.png", data: try #require(SampleClips.chartPicture))
            let image = try await harness.store.save(
                Copied(kind: .image, text: "", forms: [form], source: SampleClips.preview))
            for clip in [link, image] {
                let pictures = CardPictures(store: harness.store, icons: AppIcons())
                let card = CardView(clip: clip, state: CardState(), matching: "", now: SampleClips.now)
                let hosted = HostedView(card.environment(\.cardPictures, pictures), width: 226)
                _ = try await hosted.elements()
                let end = ContinuousClock.now + .seconds(5)
                while await pictures.thumbnails.count == 0, .now < end { try await Task.sleep(for: .milliseconds(20)) }
                #expect(await pictures.thumbnails.count == 1, "\(clip.kind)")
            }
        }
    }
}
