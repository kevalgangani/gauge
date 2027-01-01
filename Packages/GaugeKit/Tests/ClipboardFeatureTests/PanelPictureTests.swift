import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Draws the panel and its cards with made-up items, to look at beside the mockup. Does nothing unless GAUGE_RENDER_DIR
/// names a folder for the pictures.
@MainActor
@Suite(.enabled(if: ViewRenderer.writes)) struct PanelPictureTests {
    typealias Harness = PanelHarness

    /// A desktop, for the panel to lie on.
    private struct Desktop: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let colors =
                scheme == .dark
                ? [Color(red: 0.2, green: 0.28, blue: 0.35), Color(red: 0.08, green: 0.13, blue: 0.17)]
                : [Color(red: 0.73, green: 0.81, blue: 0.86), Color(red: 0.44, green: 0.58, blue: 0.66)]
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func write(_ view: some View, named name: String, size: CGSize) async throws {
        for isDark in [false, true] {
            let host = NSHostingView(
                // The blur of what is behind a window can't be drawn: this is the look without it.
                rootView: view.environment(\._accessibilityReduceTransparency, true)
                    .frame(width: size.width, height: size.height).background(Desktop()))
            let window = NSWindow(
                contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered,
                defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.setContentSize(size)
            try await WindowRenderer.write(window, named: name, isDark: isDark)
            window.close()
        }
    }

    private func write(
        panel model: PanelModel, named name: String, width: CGFloat = 1_412, height: CGFloat = 338
    ) async throws {
        try await write(PanelView(model: model), named: name, size: CGSize(width: width, height: height))
    }

    // MARK: The panel

    @Test func panel() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let model = harness.model
            try await write(panel: model, named: "panel")
            for index in [1, 2, 0] { model.select(model.clips[index].id, extending: index != 1, range: false) }
            try await write(panel: model, named: "panel-several")
            // With Increase Contrast.
            try await write(
                PanelView(model: model).environment(\._colorSchemeContrast, .increased),
                named: "panel-several-contrast", size: PanelViewTests.size)
            model.search = "rainfall"
            await model.settle()
            try await write(panel: model, named: "panel-search")
            harness.mac.access = .denied
            harness.settings.isEnabled = true
            harness.recorder.apply()
            model.search = ""
            await model.settle()
            try await write(panel: model, named: "panel-not-saving")
            try await write(panel: model, named: "panel-low", height: 272)
        }
    }

    @Test func linesAboutPreviews() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            harness.model.problem = .skippedLink
            try await write(panel: harness.model, named: "panel-skipped-link")
            harness.model.problem = .noPreview
            try await write(panel: harness.model, named: "panel-no-preview")
        }
    }

    /// Also where only the first line has room.
    @Test(arguments: [ClearingFailure.noRoom, .other])
    func linesAboutAClearing(_ failure: ClearingFailure) async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            harness.recorder.failedClearing = failure
            let name = "panel-not-cleared-" + (failure == .noRoom ? "no-room" : "busy")
            try await write(panel: harness.model, named: name)
            try await write(panel: harness.model, named: name + "-narrow", width: 600)
        }
    }

    /// Pictures whose size nobody could tell: a wide one, a tall one and a small one.
    @Test func picturesWithoutASize() async throws {
        try await Harness.run { harness async throws in
            for (width, height) in [(900, 300), (300, 900), (60, 40)] {
                harness.store.wait(1)
                let data = try PictureHelperTests.picture(width, height)
                let form = ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: data)
                let copied = Copied(kind: .image, text: "", forms: [form], source: ClipSource())
                _ = try await harness.store.store.save(copied)
            }
            await harness.open()
            try await write(panel: harness.model, named: "panel-no-sizes", width: 900)
        }
    }

    @Test func narrow() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill(collections: [
                ("Travel", .mint), ("Recipes", .orange), ("Reading list", .blue), ("Gifts", .pink), ("Work", .purple),
            ])
            await harness.open()
            try await write(panel: harness.model, named: "panel-narrow", width: 996)
        }
    }

    @Test func rightToLeft() async throws {
        try await Harness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let view = PanelView(model: harness.model).environment(\.layoutDirection, .rightToLeft)
            try await write(view, named: "panel-right-to-left", size: PanelViewTests.size)
        }
    }

    @Test func beforeASlowListIsThere() async throws {
        try await Harness.run { harness async throws in
            let busy = await harness.keepStoreBusy()
            harness.model.begin(from: Harness.app)
            try await write(
                PanelView(model: harness.model, patience: .zero), named: "panel-slow", size: PanelViewTests.size)
            harness.store.letGo()
            try await busy.value
        }
    }

    @Test func emptyPanels() async throws {
        try await Harness.run { harness async throws in
            await harness.open()
            let model = harness.model
            try await write(panel: model, named: "empty-history")
            model.filter = .pinned
            try await write(panel: model, named: "empty-pinned")
            model.search = "harbor"
            try await write(panel: model, named: "empty-no-matches")
            model.search = ""
            let collection = try await harness.store.store.addCollection("Travel", .mint)
            model.filter = .collection(collection.id)
            await model.settle()
            try await write(panel: model, named: "empty-collection")
            model.filter = .all
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.recorder.isPaused = true
            try await write(panel: model, named: "empty-paused")
            harness.mac.access = .denied
            harness.recorder.isPaused = false
            try await write(panel: model, named: "empty-access-denied")
        }
    }

    @Test func emptyWhenNothingCanBeSaved() async throws {
        try await Harness.run { harness async throws in
            let folder = harness.store.directory.appending(path: "Blobs")
            try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
            harness.settings.isEnabled = true
            harness.recorder.apply()
            harness.mac.copy(String(repeating: "lost ", count: 20_000))
            await harness.recorder.check()
            await harness.open()
            try await write(panel: harness.model, named: "empty-cannot-save")
            harness.model.problem = .loading
            try await write(panel: harness.model, named: "empty-cannot-load")
        }
    }

    // MARK: Cards

    private struct Sample: Identifiable {
        let id: String
        let clip: Clip
        var state = CardState()
    }

    private func write(_ samples: [Sample], named name: String, pictures: CardPictures) async throws {
        let sheet = HStack(alignment: .top, spacing: 20) {
            ForEach(samples) { sample in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: sample.id).font(.headline)
                    CardView(
                        clip: sample.clip, state: sample.state, matching: "", now: SampleClips.now)
                }
            }
        }
        .padding(20)
        // As the panel's: given directly, it would tint the letters.
        .background { Rectangle().fill(.regularMaterial) }
        .environment(\.cardPictures, pictures)
        .environment(\.isPanelOpen, true)
        let width = CGFloat(samples.count) * 246 + 20
        try await write(sheet, named: name, size: CGSize(width: width, height: 304))
    }

    @Test func links() async throws {
        try await StoreHarness.run { @MainActor harness in
            // For its files.
            let id = try await harness.save(SampleClips.coast).id
            try await harness.store.setPreview(
                LinkPreview(state: .ready, title: "", site: "", tries: 1), image: SampleClips.coastPicture,
                icon: SampleClips.iconPicture, id)
            let files = try #require(await harness.store.clip(id)?.preview)
            var ready = SampleClips.link(SampleClips.coast, .ready, title: "Destinations on the rise")
            ready.preview?.imageFile = files.imageFile
            var icon = SampleClips.link(
                "https://walks.example.org/channel", .noImage, title: "Ten walks along the channel")
            icon.preview?.iconFile = files.iconFile
            let letter = SampleClips.link(
                "https://bakery.example.net/a", .noImage, title: "Bread for beginners: how to start")
            let reset = "https://accounts.example.com/reset?token=4f7a91c2"
            let samples = [
                Sample(id: "Loading", clip: SampleClips.link(SampleClips.coast, .waiting)),
                Sample(id: "Preview ready", clip: ready), Sample(id: "No image", clip: icon),
                Sample(id: "No image, no icon", clip: letter),
                Sample(id: "Blocked or offline", clip: SampleClips.link(SampleClips.coast, .unreachable)),
                Sample(id: "Never opened", clip: SampleClips.link(reset, .skipped)),
                Sample(id: "Previews off", clip: SampleClips.link("https://www.example.org/swift/guide", nil)),
            ]
            try await write(
                samples, named: "cards-links", pictures: CardPictures(store: harness.store, icons: AppIcons()))
        }
    }

    @Test func kinds() async throws {
        try await StoreHarness.run { @MainActor harness in
            let form = ClipForm(type: "public.png", data: try #require(SampleClips.chartPicture))
            let image = try await harness.store.saveMeasured(
                Copied(kind: .image, text: "", forms: [form], source: SampleClips.preview))
            var picture = SampleClips.clip(.image, id: image.id, from: SampleClips.preview, minutes: 9)
            picture.pixelSize = image.pixelSize
            let files = SampleClips.clip(
                .files, "Floor plan.pdf\nGuest list.numbers\nInvoice 0142.pdf", from: SampleClips.finder, minutes: 70)
            let many = SampleClips.clip(
                .files, (1...14).map { "Holiday in the hills, picture \($0).heic" }.joined(separator: "\n"),
                from: SampleClips.finder, minutes: 80)
            var named = SampleClips.clip(.text, SampleClips.longText, from: SampleClips.notes, minutes: 1_500)
            named.name = "A walk along the river, with a long name"
            named.isPinned = true
            var other = SampleClips.clip(.color, "#FFE08A", minutes: 95)
            other.source = ClipSource(isOtherDevice: true)
            let samples = [
                Sample(id: "Text", clip: SampleClips.clip(.text, SampleClips.note, from: SampleClips.notes)),
                Sample(id: "Long text, named, pinned", clip: named), Sample(id: "Image", clip: picture),
                Sample(id: "Files", clip: files), Sample(id: "Many files", clip: many),
                Sample(id: "Missing files", clip: files, state: CardState(isMissing: true)),
                Sample(id: "Color", clip: SampleClips.clip(.color, "#1F8FA6", from: SampleClips.preview, minutes: 60)),
                Sample(id: "Light, other device", clip: other),
                Sample(id: "Hidden", clip: SampleClips.clip(.text, "x"), state: CardState(isHidden: true)),
            ]
            try await write(
                samples, named: "cards-kinds", pictures: CardPictures(store: harness.store, icons: AppIcons()))
        }
    }
}
