import AppKit
import SwiftUI
import Testing

@testable import SwitcherFeature

/// Draws the panel with made-up windows. Set GAUGE_SWITCHER_RENDER_DIR to also write the images
/// there and look at them.
@MainActor
struct PanelRenderTests {
    enum Scene: String, CaseIterable {
        case previews, minimal, filtered, noMatch, large, many, icons, narrow, windowless, simple, stripFiltered
    }

    @Test(arguments: Scene.allCases, [ColorScheme.light, .dark])
    func renders(scene: Scene, scheme: ColorScheme) async throws {
        let model = await MadeUpPanel.model(for: scene)
        let size = model.plan.size
        let view = SwitcherPanelView(model: model) { _ in }
            .padding(24)
            .background(Color(nsColor: scheme == .dark ? .darkGray : .lightGray))
        let canvas = CGSize(width: size.width + 48, height: size.height + 48)
        let image = try #require(Self.render(view, size: canvas, isDark: scheme == .dark))
        #expect(CGFloat(image.pixelsWide) >= canvas.width)
        try Self.write(image, "switcher-\(scene.rawValue)-\(scheme == .dark ? "dark" : "light")")
        // The whole panel has its own background; what is drawn on it is in the parts.
        let sight = model.plan.cardArea
        let cards = model.plan.cards.map { $0.frame.intersection(sight) }.filter { !$0.isEmpty }
        let parts = cards + model.plan.icons.map(\.frame) + (cards.isEmpty ? model.plan.pieces : [])
        #expect(!parts.isEmpty)
        for part in parts {
            #expect(Self.isDrawnOn(image, part.offsetBy(dx: 24, dy: 24), of: canvas), "\(part)")
        }
    }

    @Test func aBlankPictureIsNoticed() throws {
        let size = CGSize(width: 60, height: 40)
        let blank = try #require(Self.render(Color.white, size: size, isDark: false))
        #expect(!Self.isDrawnOn(blank, CGRect(origin: .zero, size: size), of: size))
        let words = Text(verbatim: "Text").foregroundStyle(.black).padding(20).background(.white)
        let text = try #require(Self.render(words, size: size, isDark: false))
        #expect(Self.isDrawnOn(text, CGRect(origin: .zero, size: size), of: size))
    }

    /// Whether there is something in `area` of `image`, whose size in points is `size`: whether the
    /// pixels there differ clearly. A background that is only a little uneven doesn't count.
    static func isDrawnOn(_ image: NSBitmapImageRep, _ area: CGRect, of size: CGSize) -> Bool {
        let scale = CGFloat(image.pixelsWide) / size.width
        let columns = Int(area.minX * scale)..<min(Int(area.maxX * scale), image.pixelsWide)
        let rows = Int(area.minY * scale)..<min(Int(area.maxY * scale), image.pixelsHigh)
        let clear = (1 << image.bitsPerSample) / 5
        var pixel = [Int](repeating: 0, count: max(image.samplesPerPixel, 4))
        var darkest = Int.max
        var lightest = Int.min
        for row in rows {
            for column in columns {
                image.getPixel(&pixel, atX: column, y: row)
                darkest = min(darkest, pixel[0] + pixel[1] + pixel[2])
                lightest = max(lightest, pixel[0] + pixel[1] + pixel[2])
            }
            if darkest <= lightest, lightest - darkest > 3 * clear { return true }
        }
        return false
    }

    static func write(_ image: NSBitmapImageRep, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["GAUGE_SWITCHER_RENDER_DIR"] else { return }
        let data = try #require(image.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }

    static func render(_ view: some View, size: CGSize, isDark: Bool) -> NSBitmapImageRep? {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        host.layoutSubtreeIfNeeded()
        guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
        host.cacheDisplay(in: host.bounds, to: image)
        return image
    }
}

/// Windows that don't exist, of apps that have the icons of some that run here.
@MainActor
private enum MadeUpPanel {
    static func model(for scene: PanelRenderTests.Scene) async -> PanelModel {
        var look = PanelLook(isMinimal: scene == .minimal)
        look.metrics = PanelMetrics(size: scene == .large ? .large : .normal)
        if [.icons, .narrow, .windowless, .stripFiltered].contains(scene) { look.layout = .icons }
        if scene == .simple { look.layout = .simple }
        let session = session(for: scene)
        let images = session.entries.compactMap { entry -> (CGWindowID, CGImage)? in
            // One without a picture, as at the first opening.
            guard let id = entry.window?.id, id != 7 else { return nil }
            return MadeUpPictures.picture(entry).map { (id, $0) }
        }
        let pictures = WindowPictures(taker: MadeUpPictures(images: Dictionary(uniqueKeysWithValues: images)))
        pictures.take(images.map(\.0), longestSide: 1000)
        await pictures.work?.value
        let hints = PanelHints.hints(for: ShortcutTable([.windows: ShortcutSlot.windows.standard]))
        let model = PanelModel(
            session: session, look: look, pictures: pictures, hints: hints, isSolid: true)
        model.hovered = .window(3)
        return model
    }

    private static func session(for scene: PanelRenderTests.Scene) -> SwitcherSession {
        let marks: [PanelRenderTests.Scene: EntryID] = [
            .icons: .window(6), .many: .window(6), .narrow: .window(5), .windowless: .app(pid(5)),
        ]
        let typed: [PanelRenderTests.Scene: String] = [
            .filtered: "o r", .stripFiltered: "o r", .noMatch: "nothing like it",
        ]
        let more = (100..<140).map { window($0, app: Int($0) % 5, "Window \($0)", CGSize(width: 900, height: 600)) }
        var session = SwitcherSession(
            slot: .apps, entries: entries + (scene == .many ? more : []), mark: marks[scene] ?? .window(2))
        session.type(typed[scene] ?? "")
        if scene == .previews { session.beginClosing([.window(4)]) }
        return session
    }

    private static let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
    private static func pid(_ app: Int) -> pid_t {
        // One process can't stand for two apps, so without enough of them the icon is a general one.
        running.indices.contains(app) ? running[app].processIdentifier : pid_t(90_000 + app)
    }

    private static let names = ["Editor", "Browser", "Mail", "Terminal", "Photos", "Music", "A Rather Long App Name"]

    private static func app(_ app: Int, isHidden: Bool = false) -> RunningApp {
        RunningApp(pid: pid(app), bundleID: "app\(app)", name: names[app], isHidden: isHidden)
    }

    static func window(
        _ id: CGWindowID, app: Int, _ title: String, _ size: CGSize, isHidden: Bool = false,
        change: (inout ListedWindow) -> Void = { _ in }
    ) -> SwitcherEntry {
        var window = ListedWindow(
            id: id, app: self.app(app, isHidden: isHidden), process: pid(app), title: title,
            frame: CGRect(origin: .zero, size: size))
        change(&window)
        return SwitcherEntry(window: window)
    }

    private static var entries: [SwitcherEntry] {
        [
            window(1, app: 0, "Notes for the summer.txt", CGSize(width: 1200, height: 800)),
            window(
                2, app: 1, "A page with a title that is far too long to be shown in full",
                CGSize(width: 1500, height: 900)),
            window(3, app: 2, "Inbox — Mail", CGSize(width: 1100, height: 700)) { $0.isMinimized = true },
            window(4, app: 0, "Report.txt", CGSize(width: 700, height: 900)) { $0.isElsewhere = true },
            window(5, app: 3, "zsh", CGSize(width: 400, height: 900)),
            window(6, app: 0, "Letter to the editor.txt", CGSize(width: 1900, height: 700)) { $0.isFullscreen = true },
            window(7, app: 4, "Holiday", CGSize(width: 1000, height: 700), isHidden: true),
            SwitcherEntry(app: app(5), hasNoWindow: true),
            SwitcherEntry(app: app(6), hasNoWindow: true),
        ]
    }
}

/// Pictures of windows that don't exist: a title bar and some lines of text.
private struct MadeUpPictures: PictureTaking {
    let images: [CGWindowID: CGImage]

    func isAllowed() async -> Bool { true }
    func picture(of window: CGWindowID, longestSide: Int) async -> TakenPicture {
        TakenPicture(image: images[window], time: .zero)
    }

    static func picture(_ entry: SwitcherEntry) -> CGImage? {
        guard let frame = entry.window?.frame, let id = entry.window?.id,
            let context = CGContext(
                data: nil, width: Int(frame.width / 2), height: Int(frame.height / 2), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let width = frame.width / 2
        let height = frame.height / 2
        let hue = CGFloat(id * 47 % 100) / 100
        context.setFillColor(NSColor(hue: hue, saturation: 0.12, brightness: 0.97, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(NSColor(hue: hue, saturation: 0.35, brightness: 0.8, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: height - 24, width: width, height: 24))
        context.setFillColor(NSColor(hue: hue, saturation: 0.3, brightness: 0.55, alpha: 1).cgColor)
        for line in 0..<Int((height - 40) / 18) {
            let length = (width - 28) * [0.9, 0.7, 0.8][line % 3]
            context.fill(CGRect(x: 14, y: height - 48 - CGFloat(line) * 18, width: length, height: 6))
        }
        return context.makeImage()
    }
}
