import CoreGraphics
import Foundation
import GaugeTestSupport
import ImageIO
import Testing
import os

@testable import ClipboardFeature

/// Pins what Gauge has made small by another process, what it believes of the answer, and when that process ends. The
/// process is a script: the real one is never started here.
@Suite(.serialized) struct PictureHelperTests {
    /// One pixel, in a format that Gauge doesn't open itself.
    static let webP = Data(base64Encoded: "UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA==") ?? Data()
    static let wanted = PictureSize(room: CGSize(width: 60, height: 60), fills: false)

    /// A folder with a script in it, and what it wrote there.
    struct Folder {
        let url: URL
        var program: URL { url.appending(path: "script") }

        func save(_ data: Data, _ name: String) throws { try data.write(to: url.appending(path: name)) }

        /// What the script wrote into the file `name`.
        func text(_ name: String) -> String {
            (try? String(contentsOf: url.appending(path: name), encoding: .utf8)) ?? ""
        }

        /// How often the script was started, if its first line is ``PictureHelperTests/count``.
        var starts: Int { text("starts").split(separator: "\n").count }
    }

    static let count = #"cd "$(dirname "$0")"; echo $$ >> starts"#

    static func inFolder(
        isolation: isolated (any Actor)? = #isolation, _ script: String, _ body: (Folder) async throws -> Void
    ) async throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "gauge-picture-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let folder = Folder(url: url)
        try folder.save(Data("#!/bin/sh\n\(count)\n\(script)\n".utf8), "script")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.program.path)
        try await body(folder)
    }

    static func picture(_ width: Int, _ height: Int, type: String = "public.png") throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, type as CFString, 1, nil))
        CGImageDestinationAddImage(target, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(target))
        return data as Data
    }

    /// Whether the process of the script's first start is gone.
    private static func isGone(_ folder: Folder) -> Bool {
        guard let first = folder.text("starts").split(separator: "\n").first, let pid = pid_t(first) else {
            return false
        }
        return kill(pid, 0) != 0 && errno == ESRCH
    }

    // MARK: What is asked and answered

    @Test func itGetsThePictureAndTheSize() async throws {
        try await Self.inFolder(#"echo "$*" > arguments; cat > input; cat answer"#) { folder in
            try folder.save(try Self.picture(60, 30), "answer")
            let helper = PictureHelper(program: folder.program)
            let picture = await helper.picture(.init(id: 1, file: nil), Self.wanted, date: .now) { Self.webP }
            #expect(picture?.width == 60 && picture?.height == 30)
            #expect(folder.text("arguments") == "--make-picture-small 60 60 fit\n")
            #expect(try Data(contentsOf: folder.url.appending(path: "input")) == Self.webP)
            let size = PictureSize(room: CGSize(width: 20, height: 10), fills: true)
            _ = await helper.picture(.init(id: 2, file: nil), size, date: .now) { Self.webP }
            #expect(folder.text("arguments") == "--make-picture-small 20 10 fill\n")
        }
    }

    /// An answer can be anything, as the process has opened a stranger's file.
    @Test func onlyWhatWasAskedForIsTaken() async throws {
        let most = PictureDecoder.mostBytes(Self.wanted)
        let answers = [
            try Self.picture(61, 10), try Self.picture(10, 61), try Self.picture(60, 30, type: "com.compuserve.gif"),
            Self.webP, Data("no picture".utf8), Data(), try Self.picture(60, 30) + Data(count: most),
        ]
        for (number, answer) in answers.enumerated() {
            try await Self.inFolder("cat > /dev/null; cat answer") { folder in
                try folder.save(answer, "answer")
                let helper = PictureHelper(program: folder.program)
                let name = PictureHelper.Name(id: 1, file: nil)
                #expect(await helper.picture(name, Self.wanted, date: .now) { Self.webP } == nil, "\(number)")
                #expect(await helper.hasFailed(name), "\(number)")
            }
        }
    }

    /// Whatever it printed by then.
    @Test(arguments: ["exit 71", "kill -9 $$", "sleep 60"])
    func oneThatFailsIsntTriedAgain(_ end: String) async throws {
        try await Self.inFolder("cat > /dev/null; cat answer; \(end)") { folder in
            try folder.save(try Self.picture(60, 30), "answer")
            let helper = PictureHelper(program: folder.program, timeout: .milliseconds(end == "sleep 60" ? 500 : 9_000))
            // As at two openings of the panel.
            for _ in 0..<2 {
                let thumbnails = Thumbnails(helper: helper) { _ in Self.webP }
                #expect(await thumbnails.picture(1, side: 30, scale: 2) == nil)
            }
            #expect(folder.starts == 1)
            let others = Thumbnails(helper: helper) { _ in Self.webP }
            _ = await others.picture(2, side: 30, scale: 2)
            #expect(folder.starts == 2)
        }
    }

    /// It can't be blamed on the picture.
    @Test func oneThatCouldntBeStartedIsTriedAgain() async {
        let helper = PictureHelper(program: URL(filePath: "/made-up/program"))
        let name = PictureHelper.Name(id: 1, file: nil)
        #expect(await helper.picture(name, Self.wanted, date: .now) { Self.webP } == nil)
        #expect(await !helper.hasFailed(name))
    }

    /// What ImageIO finds in the data decides, and not a name.
    @Test func onlyForeignFormatsGoToIt() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(40, 20), "answer")
            let helper = PictureHelper(program: folder.program)
            for type in ["public.png", "public.jpeg", "public.tiff", "com.compuserve.gif", "com.microsoft.bmp"] {
                let data = try Self.picture(50, 50, type: type)
                let thumbnails = Thumbnails(helper: helper) { _ in data }
                #expect(await thumbnails.picture(1, side: 25, scale: 2)?.width == 50)
            }
            _ = await Thumbnails(helper: helper) { _ in Data("no picture".utf8) }.picture(1, side: 25, scale: 2)
            #expect(folder.starts == 0)
            try folder.save(Self.webP, "preview.png")
            let thumbnails = Thumbnails(helper: helper) { _ in nil }
            let place = CGSize(width: 20, height: 10)
            let file = folder.url.appending(path: "preview.png")
            #expect(await thumbnails.picture(at: file, of: 1, covering: place, scale: 2)?.width == 40)
            #expect(folder.starts == 1)
            // It is kept as any other.
            _ = await thumbnails.picture(at: file, of: 1, covering: place, scale: 2)
            #expect(folder.starts == 1)
        }
    }

    /// A TIFF of one color, which is little data at any size.
    private static func tiff(_ width: Int, _ height: Int, bits: Int) throws -> Data {
        let isFloat = bits == 32
        let info = CGImageAlphaInfo.none.rawValue | (isFloat ? CGBitmapInfo.floatComponents.rawValue : 0)
        let order = isFloat ? CGBitmapInfo.byteOrder32Little.rawValue : 0
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: bits, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: info | order))
        let data = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(data, "public.tiff" as CFString, 1, nil))
        let packed = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]] as CFDictionary
        CGImageDestinationAddImage(target, try #require(context.makeImage()), packed)
        #expect(CGImageDestinationFinalize(target))
        return data as Data
    }

    /// ImageIO decodes some of them whole, with up to 16 bytes for each pixel.
    @Test func largeTIFFsGoToIt() async throws {
        try await Self.inFolder("cat > /dev/null; cat answer") { folder in
            try folder.save(try Self.picture(50, 25), "answer")
            let helper = PictureHelper(program: folder.program)
            let (small, large) = (try Self.tiff(3_000, 2_000, bits: 8), try Self.tiff(5_000, 4_000, bits: 32))
            _ = await Thumbnails(helper: helper) { _ in small }.picture(1, side: 25, scale: 2)
            #expect(folder.starts == 0)
            let picture = await Thumbnails(helper: helper) { _ in large }.picture(2, side: 25, scale: 2)
            #expect(picture?.height == 25)
            #expect(folder.starts == 1)
        }
    }

    // MARK: When it runs

    @Test func itEndsWithTheCardThatWantedIt() async throws {
        try await Self.inFolder("exec sleep 60") { folder in
            let helper = PictureHelper(program: folder.program)
            let name = PictureHelper.Name(id: 1, file: nil)
            let task = Task { await helper.picture(name, Self.wanted, date: .now) { Self.webP } }
            #expect(await waitUntil { folder.starts == 1 })
            task.cancel()
            #expect(await task.value == nil)
            #expect(await waitUntil { Self.isGone(folder) })
            // The picture may be a good one.
            #expect(await !helper.hasFailed(name))
        }
    }

    @Test func itEndsWhenAllIsForgotten() async throws {
        try await Self.inFolder("exec sleep 60") { folder in
            let thumbnails = Thumbnails(helper: PictureHelper(program: folder.program)) { _ in Self.webP }
            let cards = (1...3).map { id in Task { await thumbnails.picture(Int64(id), side: 30, scale: 2) } }
            #expect(await waitUntil { folder.starts == 1 })
            try await Task.sleep(for: .milliseconds(50))
            await thumbnails.forgetAll()
            for card in cards { #expect(await card.value == nil) }
            #expect(await waitUntil { Self.isGone(folder) })
            #expect(folder.starts == 1)
        }
    }

    /// The window drops its view then, and that the cards' tasks.
    @Test @MainActor func itEndsWhenThePanelCloses() async throws {
        try await Self.inFolder("exec sleep 60") { folder in
            let helper = PictureHelper(program: folder.program)
            try await WindowHarness.run(helper: helper) { window async throws in
                let form = ClipForm(type: "org.webmproject.webp", data: Self.webP)
                _ = try await window.harness.store.store.save(
                    Copied(kind: .image, text: "", forms: [form], source: ClipSource()))
                try await window.open(with: "text")
                #expect(await waitUntil { folder.starts == 1 })
                window.controller.close()
                #expect(await waitUntil { Self.isGone(folder) })
            }
        }
    }

    @Test func oneRunsAtATimeTheNewestFirst() async throws {
        let script = "[ -e busy ] && echo two >> problems; touch busy; cat > /dev/null; sleep 0.1; rm busy"
        let order = OSAllocatedUnfairLock(initialState: [Int64]())
        let others = AsyncStream<Void>.makeStream()
        try await Self.inFolder(script) { folder in
            let helper = PictureHelper(program: folder.program)
            @Sendable func make(_ id: Int64) async {
                let date = Date(timeIntervalSince1970: TimeInterval(id))
                _ = await helper.picture(.init(id: id, file: nil), Self.wanted, date: date) {
                    order.withLock { $0.append(id) }
                    // The first goes on when all the others wait.
                    if id == 1 { for await _ in others.stream { break } }
                    return Self.webP
                }
            }
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await make(1) }
                _ = await waitUntil { order.withLock { $0 } == [1] }
                for id in [Int64(3), 2, 5, 4] { group.addTask { await make(id) } }
                try? await Task.sleep(for: .milliseconds(200))
                others.continuation.yield()
            }
            #expect(order.withLock { $0 } == [1, 5, 4, 3, 2])
            #expect(folder.starts == 5)
            #expect(folder.text("problems").isEmpty)
        }
    }

    // MARK: In the process

    @Test func itsAnswerIsASmallPicture() throws {
        let data = try Self.picture(600, 300)
        let answer = try #require(PictureHelper.reply(to: data, Self.wanted))
        let picture = try #require(PictureDecoder.picture(inAnswer: answer, Self.wanted))
        #expect(picture.width == 60 && picture.height == 30)
        let place = PictureSize(room: CGSize(width: 60, height: 60), fills: true)
        let filling = try #require(PictureHelper.reply(to: data, place))
        #expect(PictureDecoder.picture(inAnswer: filling, place)?.width == 120)
        #expect(
            PictureHelper.reply(to: Self.webP, Self.wanted).flatMap { PictureDecoder.source($0) }?.type == "public.png")
        #expect(PictureHelper.reply(to: Data("no picture".utf8), Self.wanted) == nil)
    }

    /// Going on would start a second Gauge.
    @Test func wrongSizesEndTheProcess() async {
        await #expect(processExitsWith: .exitCode(64)) {
            PictureHelper.runIfAsked(["Gauge", "--make-picture-small", "0", "30", "fit"])
        }
        await #expect(processExitsWith: .exitCode(64)) { PictureHelper.runIfAsked(["Gauge", "--make-picture-small"]) }
        PictureHelper.runIfAsked(["Gauge", "--something-else", "0", "30", "fit"])
        PictureHelper.runIfAsked(["Gauge"])
    }

    @Test func itIsntStartedForOtherArguments() {
        #expect(
            PictureHelper.wanted(["60", "30", "fit"]) == PictureSize(room: CGSize(width: 60, height: 30), fills: false))
        for wrong in [
            ["60", "30", ""], ["0", "30", "fit"], ["60", "99999", "fit"], ["x", "30", "fit"], ["60", "30"],
        ] {
            #expect(PictureHelper.wanted(wrong[...]) == nil, "\(wrong)")
        }
    }
}
