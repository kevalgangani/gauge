import AppKit
import SwiftUI

@testable import ClipboardFeature

/// Made-up items for the tests and pictures of the cards. Nobody and nothing in them is real.
@MainActor
enum SampleClips {
    /// The time the pictures are of.
    nonisolated static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let safari = ClipSource(bundleID: "com.apple.Safari", name: "Safari")
    static let notes = ClipSource(bundleID: "com.apple.Notes", name: "Notes")
    static let mail = ClipSource(bundleID: "com.apple.mail", name: "Mail")
    static let finder = ClipSource(bundleID: "com.apple.finder", name: "Finder")
    static let preview = ClipSource(bundleID: "com.apple.Preview", name: "Preview")
    static let textEdit = ClipSource(bundleID: "com.apple.TextEdit", name: "TextEdit")

    static let note =
        "Ask about the venue before Friday. The floor plan is ready, and the kitchen needs a final number by noon."
    static let code = """
        let history = clips
          .filter { $0.isPinned }
          .sorted(by: \\.date)

        return history.prefix(20)
        """
    static let longText = String(
        repeating: "The path follows the river to the old mill, crosses the bridge and climbs to the ridge. ", count: 23
    )
    static let coast = "https://www.example.com/places/destinations-on-the-rise"

    /// One item, `minutes` old.
    static func clip(
        _ kind: ClipKind, _ text: String = "", id: Int64 = 1, from source: ClipSource = safari, minutes: Double = 2
    ) -> Clip {
        Clip(
            id: id, kind: kind, excerpt: String(text.prefix(Clip.excerptLimit)), source: source,
            date: now.addingTimeInterval(-60 * minutes), isPinned: false, isSecret: false, hasStyles: false,
            byteCount: text.utf8.count, characterCount: text.count)
    }

    static func link(_ address: String, _ state: LinkPreview.State?, title: String? = nil) -> Clip {
        var clip = clip(.link, address)
        clip.preview = state.map { LinkPreview(state: $0, title: title, site: CardText.site(of: address), tries: 1) }
        return clip
    }

    // MARK: Pictures

    /// A picture of `view` in pixels, drawn in code.
    static func draw(_ view: some View, _ size: CGSize) -> Data? {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        return renderer.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    // Drawn once.
    static let coastPicture = draw(Coast(), CGSize(width: 900, height: 470))
    static let chartPicture = draw(Chart(), CGSize(width: 1280, height: 1130))
    static let iconPicture = draw(Icon(), CGSize(width: 128, height: 128))

    private struct Icon: View {
        var body: some View {
            Image(systemName: "figure.walk").font(.system(size: 80)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.teal)
        }
    }

    /// A bay with hills.
    private struct Coast: View {
        var body: some View {
            Canvas { context, size in
                let (width, height) = (size.width, size.height)
                context.fill(
                    Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.12, green: 0.55, blue: 0.66)))
                context.fill(
                    Path(CGRect(x: 0, y: 0, width: width, height: height * 0.24)),
                    with: .color(Color(red: 0.62, green: 0.83, blue: 0.9)))
                for (start, green) in [(0.72, 0.62), (0.5, 0.48), (0.3, 0.38)] {
                    var hill = Path()
                    hill.move(to: CGPoint(x: 0, y: height * (1.1 - start)))
                    hill.addQuadCurve(
                        to: CGPoint(x: width * start, y: height),
                        control: CGPoint(x: width * start * 0.95, y: height * (0.95 - start)))
                    hill.addLine(to: CGPoint(x: 0, y: height))
                    context.fill(hill, with: .color(Color(red: 0.3, green: green, blue: 0.24)))
                }
            }
        }
    }

    /// A chart as in a screenshot.
    private struct Chart: View {
        var body: some View {
            Canvas { context, size in
                let points = [0.75, 0.55, 0.66, 0.36, 0.52, 0.42].enumerated().map { index, height in
                    CGPoint(x: size.width * (0.16 + 0.136 * Double(index)), y: size.height * (height + 0.06))
                }
                var line = Path()
                line.addLines(points)
                var area = line
                area.addLine(to: CGPoint(x: size.width * 0.84, y: size.height * 0.84))
                area.addLine(to: CGPoint(x: size.width * 0.16, y: size.height * 0.84))
                let page = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.1, dy: size.height * 0.12)
                context.fill(Path(roundedRect: page, cornerRadius: 40), with: .color(.white))
                context.fill(area, with: .color(Color(red: 0.8, green: 0.88, blue: 1)))
                context.stroke(line, with: .color(Color(red: 0, green: 0.48, blue: 1)), lineWidth: 22)
                context.draw(
                    Text(verbatim: "Monthly rainfall").font(.system(size: 76, weight: .semibold))
                        .foregroundStyle(.black),
                    at: CGPoint(x: size.width * 0.16, y: size.height * 0.24), anchor: .leading)
            }
            .background(Color(red: 0.87, green: 0.9, blue: 0.94))
        }
    }
}

/// A panel's model with made-up items in it.
extension PanelHarness {
    /// Saves one item, `minutes` before the time of the pictures.
    @discardableResult
    func add(_ kind: ClipKind, _ text: String, from source: ClipSource, picture: Data? = nil) async throws -> Int64 {
        let form =
            picture.map { ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: $0) }
            ?? ClipForm(plainText: text)
        store.wait(1)
        let copied = Copied(kind: kind, text: text, forms: [form], source: source)
        return try await (picture == nil ? store.store.save(copied) : store.store.saveMeasured(copied)).id
    }

    /// Fills the history as in the mockup, the last one newest, with `collections` of their own. The chart is from
    /// `chartSource`; without another one from Gauge, which has no icon in tests.
    func fill(
        collections names: [(String, CollectionColor)] = [("Travel", .mint), ("Work", .purple)],
        chartFrom chartSource: ClipSource = ClipSource(bundleID: nil, name: "Gauge")
    ) async throws {
        let store = store.store
        var collections: [Int64] = []
        for (name, color) in names { collections.append(try await store.addCollection(name, color).id) }
        var secret = Clips.secret("sample-Token4f7A91c2")
        secret.source = SampleClips.safari
        _ = try await store.save(secret)
        self.store.wait(3_600 * 26)
        let address = try await add(.text, "14 Harbour Street, Flat 3\nExampleton EX1 5TY", from: SampleClips.mail)
        try await store.rename(address, to: "Home address")
        try await store.setPinned(true, [address])
        self.store.wait(3_600 * 20)
        _ = try await add(.link, "https://intranet.example.com/holidays", from: SampleClips.mail)
        self.store.wait(60 * 50)
        let files = try await add(
            .files, "Floor plan.pdf\nGuest list.numbers\nInvoice 0142.pdf", from: SampleClips.finder)
        if let work = collections.last { try await store.move([files], toCollection: work) }
        self.store.wait(60 * 12)
        try await add(.color, "#1F8FA6", from: SampleClips.preview)
        self.store.wait(60 * 26)
        try await add(.text, SampleClips.code, from: SampleClips.textEdit)
        self.store.wait(60 * 13)
        let walks = try await add(.link, "https://walks.example.org/channel", from: SampleClips.safari)
        try await store.setPinned(true, [walks])
        try await store.setPreview(
            LinkPreview(state: .noImage, title: "Ten walks along the channel", site: "walks.example.org", tries: 1),
            image: nil, icon: SampleClips.iconPicture, walks)
        self.store.wait(60 * 12)
        let chart = try await add(.image, "", from: chartSource, picture: SampleClips.chartPicture)
        try await store.setImageText("Monthly rainfall", chart)
        self.store.wait(60 * 7)
        try await add(.text, SampleClips.note, from: SampleClips.notes)
        self.store.wait(60 * 2)
        let coast = try await add(.link, SampleClips.coast, from: SampleClips.safari)
        try await store.setPreview(
            LinkPreview(state: .ready, title: "Destinations on the rise", site: "example.com", tries: 1),
            image: SampleClips.coastPicture, icon: nil, coast)
        if let travel = collections.first { try await store.move([coast], toCollection: travel) }
        self.store.wait(20)
    }
}
