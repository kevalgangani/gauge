import AppKit
import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Stands in for the process that reads a picture, and says what it was given.
@MainActor
final class MadeUpReading {
    /// A picture it was given, as it was while it was read.
    struct Given: Equatable {
        let file: URL
        let data: Data?
        let mode: Int?
        let folderMode: Int?
    }

    private(set) var given: [Given] = []
    private(set) var running = 0
    private(set) var mostAtOnce = 0
    private(set) var stopped = 0
    private(set) var startsFailed = 0
    /// Whether a reading goes on until this is false or it is stopped.
    var isSlow = false
    /// Whether a reading that is stopped gives its text all the same.
    var ignoresStops = false
    /// Whether the process can't be started.
    var cannotStart = false
    /// The pictures at which the process dies.
    var deadly: [Data] = []
    /// What is found in the next pictures, one after the other; the last one stays. Nil is for a process that died.
    var texts: [String?] = ["words"]
    /// Happens while a picture is read.
    var whileReading: () async -> Void = {}

    func read(_ file: URL) async throws -> String? {
        if cannotStart {
            startsFailed += 1
            throw CocoaError(.fileNoSuchFile)
        }
        running += 1
        defer { running -= 1 }
        mostAtOnce = max(mostAtOnce, running)
        func mode(_ url: URL) -> Int? {
            (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int
        }
        given.append(
            Given(
                file: file, data: try? Data(contentsOf: file), mode: mode(file),
                folderMode: mode(file.deletingLastPathComponent())))
        if let data = given.last?.data, deadly.contains(data) { return nil }
        let text = texts.count > 1 ? texts.removeFirst() : texts.first ?? nil
        await whileReading()
        while isSlow, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(1)) }
        await Task.yield()
        guard Task.isCancelled else { return text }
        stopped += 1
        return ignoresStops ? text : nil
    }
}

/// A reader of the texts in pictures with a made-up process, and a store in a temporary folder.
@MainActor
struct ImageTextHarness {
    /// Whether the Mac saves power.
    final class Power { var isLow = false }

    let store: StoreHarness
    let settings = ClipboardSettings(defaults: TestDefaults().defaults)
    let reading = MadeUpReading()
    let power = Power()
    let center = NotificationCenter()
    let reader: ImageTextReader

    var folder: URL { store.parent.appending(path: "Temporary", directoryHint: .isDirectory) }

    /// Runs `body` with a reader of a tool that is on.
    static func run(_ body: @MainActor (ImageTextHarness) async throws -> Void) async throws {
        try await StoreHarness.run { @MainActor store in
            let harness = ImageTextHarness(store)
            harness.settings.isEnabled = true
            do { try await body(harness) } catch {
                await harness.reader.flush()
                throw error
            }
            await harness.reader.flush()
        }
    }

    private init(_ store: StoreHarness) {
        self.store = store
        reader = ImageTextReader(
            store: store.store, settings: settings, read: { [reading] in try await reading.read($0) },
            isLowPower: { [power] in power.isLow },
            folder: store.parent.appending(path: "Temporary", directoryHint: .isDirectory), center: center)
    }

    /// Saves a picture of this size and brightness a second after the last one.
    @discardableResult
    func save(_ gray: UInt8 = 1, width: Int = 32, height: Int = 32, isSecret: Bool = false) async throws -> Int64 {
        store.wait(1)
        var copied = try Self.picture(gray, width: width, height: height)
        copied.isSecret = isSecret
        return try await store.store.save(copied, size: CGSize(width: width, height: height)).id
    }

    static func picture(_ gray: UInt8 = 1, width: Int = 32, height: Int = 32) throws -> Copied {
        try picture(of: [UInt8](repeating: gray, count: width * height), width: width, height: height)
    }

    /// A picture of these pixels, from black to white.
    static func picture(of pixels: [UInt8], width: Int, height: Int) throws -> Copied {
        let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
        let picture = try #require(
            CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(), provider: provider, decode: nil,
                shouldInterpolate: false, intent: .defaultIntent))
        let image = NSBitmapImageRep(cgImage: picture)
        let data = try #require(image.representation(using: .png, properties: [:]))
        let form = ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: data)
        return Copied(kind: .image, text: "", forms: [form], source: ClipSource())
    }

    func text(_ id: Int64) async throws -> String? { try await store.store.clip(id)?.imageText }

    /// The texts of all items, the newest first.
    func texts() async throws -> [String?] {
        try await store.store.clips(.all, kind: nil, matching: "", offset: 0, limit: 100).map(\.imageText)
    }

    func setLowPower(_ isLow: Bool) {
        power.isLow = isLow
        center.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
    }

    /// The pictures that are still in the temporary folder.
    func leftFiles() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }
}
