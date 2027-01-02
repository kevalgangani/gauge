import AppKit
import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that no copied picture takes much memory in Gauge, whatever is in its file. Each is measured in a process of
/// its own.
@Suite(.serialized) struct PictureMemoryTests {
    /// The most megabytes that a picture may take. The files have at most 10 MB, and are copied a few times.
    static let most = 90

    /// Ends the process with 0 when `body` took little, and with 1 when it didn't.
    private static func measure(_ kind: PackedPicture, _ body: (Data) async throws -> Void) async throws -> Never {
        guard let data = kind.data else { exit(2) }
        // What takes some at the first time, such as loading ImageIO.
        PackedPicture.ask(try PictureHelperTests.picture(50, 50))
        let before = PackedPicture.peak
        try await body(data)
        exit(PackedPicture.peak - before < most ? 0 : 1)
    }

    /// Otherwise the tests below would show nothing.
    @Test(arguments: PackedPicture.allCases) func askingImageIOTakesMuch(_ kind: PackedPicture) async {
        await #expect(processExitsWith: .exitCode(1)) { [kind] in
            try await Self.measure(kind) { PackedPicture.ask($0) }
        }
    }

    @Test(arguments: PackedPicture.allCases) func aCardTakesLittle(_ kind: PackedPicture) async {
        await #expect(processExitsWith: .exitCode(0)) { [kind] in
            try await Self.measure(kind) { data in
                let thumbnails = Thumbnails(helper: PictureHelper(program: nil)) { _ in data }
                _ = await thumbnails.picture(1, side: 226, scale: 2)
            }
        }
    }

    /// As a picture of a link's page.
    @Test(arguments: PackedPicture.allCases) func aPreviewTakesLittle(_ kind: PackedPicture) async {
        await #expect(processExitsWith: .exitCode(0)) { [kind] in
            try await Self.measure(kind) { data in
                _ = await PictureHelper(program: nil).preview(of: data, width: 900)
            }
        }
    }

    /// Quick Look has the helper make it large, and a drag gives the copy itself to another app.
    @MainActor private static func lookAndDrag(_ data: Data) async throws {
        try await PanelHarness.run { harness async throws in
            let form = ClipForm(type: "public.png", data: data)
            _ = try await harness.store.store.save(
                Copied(kind: .image, text: "", forms: [form], source: ClipSource()))
            await harness.open()
            guard let clip = harness.model.clips.first else { exit(3) }
            let pictures = Thumbnails(
                store: harness.store.store, helper: PictureHelper(program: nil), most: 2, areLarge: true)
            let look = QuickLook(model: harness.model, pictures: pictures)
            look.show(clip)
            guard await waitUntil({ look.content != .loading }) else { exit(4) }
            let items = await harness.model.draggedItems([clip.id])
            guard items.count == 1, items.first?.data(forType: .png) == data else { exit(5) }
        }
    }

    @Test(arguments: PackedPicture.allCases) func quickLookAndADragTakeLittle(_ kind: PackedPicture) async {
        await #expect(processExitsWith: .exitCode(0)) { [kind] in
            try await Self.measure(kind) { try await Self.lookAndDrag($0) }
        }
    }

    @Test(arguments: PackedPicture.allCases) func savingTakesLittle(_ kind: PackedPicture) async {
        await #expect(processExitsWith: .exitCode(0)) { [kind] in
            try await Self.measure(kind) { data in
                try await RecorderHarness.run { harness async throws in
                    let form = ClipForm(type: "public.png", data: data)
                    harness.mac.copy(.copied(Copied(kind: .image, text: "", forms: [form], source: ClipSource())))
                    await harness.recorder.check()
                    guard try await harness.store.store.count(.all, kind: .image, matching: "") == 1 else { exit(3) }
                }
            }
        }
    }
}
