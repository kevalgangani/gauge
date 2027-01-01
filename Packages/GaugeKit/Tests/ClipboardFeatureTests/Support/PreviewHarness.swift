import Foundation
import GaugeTestSupport
import Testing
import os

@testable import ClipboardFeature

/// A loader with a store and a site of its own. What Apple would answer is made up.
@MainActor
final class PreviewHarness {
    let stored: StoreHarness
    let site: StubSite
    let settings = ClipboardSettings(defaults: TestDefaults().defaults)
    private(set) var loader: PreviewLoader!

    /// What Apple's was asked for, and what it answers.
    private(set) var applesAsked: [URL] = []
    var applesTitle: String?
    /// Where Apple's was in the end, if that isn't where it was sent.
    var applesLast: URL?
    /// Whether Apple's answers only when it is cancelled.
    var appleHangs = false
    /// Runs when Apple's is asked.
    var whenAppleIsAsked: () async -> Void = {}

    /// The times that were waited for.
    let waits = OSAllocatedUnfairLock<[Duration]>(initialState: [])
    /// Whether any time that is waited for is over at once.
    let isLate = OSAllocatedUnfairLock(initialState: false)

    var store: ClipStore { stored.store }

    static func run(_ body: (PreviewHarness) async throws -> Void) async throws {
        try await StoreHarness.run { stored in
            let harness = PreviewHarness(stored)
            defer { harness.site.close() }
            try await body(harness)
            await harness.loader.stop()
        }
    }

    private init(_ stored: StoreHarness) {
        self.stored = stored
        site = StubSite()
        settings.isEnabled = true
        settings.linkPreviews = true
        loader = PreviewLoader(
            store: stored.store, settings: settings, fetcher: site.fetcher,
            apple: { [weak self] in await self?.askApple($0) },
            sleep: { [waits, isLate] duration in
                waits.withLock { $0.append(duration) }
                while !isLate.withLock({ $0 }), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
            })
    }

    private func askApple(_ url: URL) async -> (title: String?, last: URL?)? {
        applesAsked.append(url)
        await whenAppleIsAsked()
        while appleHangs, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        return appleHangs ? nil : applesTitle.map { ($0, applesLast ?? url) }
    }

    /// Saves a link to `path` as if it was copied.
    func copy(_ path: String, isSecret: Bool = false, from app: String? = nil) async throws -> Clip {
        stored.wait(1)
        var copied = StoreHarness.copied(site.url(path).absoluteString)
        copied.isSecret = isSecret
        copied.source = ClipSource(bundleID: app)
        return try await store.save(copied)
    }

    /// Copies a link and waits for its preview.
    @discardableResult
    func load(_ path: String) async throws -> Clip {
        let clip = try await copy(path)
        await loader.load(clip, isSkipped: false)
        return try #require(try await store.clip(clip.id))
    }

    func preview(_ clip: Clip) async throws -> LinkPreview? { try await store.clip(clip.id)?.preview }

    /// The saved picture of `preview`, as its type and size.
    func picture(_ preview: LinkPreview?) throws -> MadeUpPicture.Look? {
        try preview?.imageFile.flatMap { MadeUpPicture.look(at: try Data(contentsOf: store.previewFile($0))) }
    }

    /// Lets nobody but Apple's in at each of `paths`.
    func refuse(_ paths: String...) { for path in paths { site[path] = .status(403) } }

    /// Puts a page with a title, and a picture if there is to be one, at `path`.
    func put(_ title: String, at path: String, picture: String? = nil) {
        let tag = picture.map { "<meta property=og:image content='\($0)'>" } ?? ""
        site[path] = .html("<title>\(title)</title>\(tag)</head>")
        if let picture, site[picture] == nil { site[picture] = .picture(MadeUpPicture.data(1_200, 600)) }
    }
}
