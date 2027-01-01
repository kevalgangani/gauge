import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that the tool has previews loaded: after a copy, as the panel opens, and when the user asks for it there.
@MainActor
@Suite(.timeLimit(.minutes(2))) struct ClipboardPreviewTests {
    /// A tool with a made-up Mac and site, whose panel never shows.
    @MainActor private struct Setup {
        let harness: RecorderHarness
        let site = StubSite()
        let tool: Clipboard

        init(_ harness: RecorderHarness) {
            self.harness = harness
            let store = harness.store.store
            harness.settings.linkPreviews = true
            let loader = PreviewLoader(
                store: store, settings: harness.settings, fetcher: site.fetcher,
                small: { await PictureHelper(program: nil).preview(of: $0, width: $1) })
            tool = Clipboard(
                settings: harness.settings, recorder: harness.recorder, store: store,
                links: LinkPreviews(store: store, settings: harness.settings, loader: loader),
                desktop: PanelDesktop(takeKeys: { _ in }), isLowPower: { false },
                temporaryFolder: harness.store.parent.appending(path: "Temporary"), readText: { _ in "words" })
            tool.apply()
        }

        func put(_ title: String, at path: String) {
            site[path] = .html("<title>\(title)</title><meta property=og:image content=\(path).png></head>")
            site[path + ".png"] = .picture(MadeUpPicture.data(90, 60))
        }

        func copy(_ path: String) async { await harness.copy(site.url(path).absoluteString) }

        func preview(_ path: String) async -> LinkPreview? {
            let store = harness.store.store
            let clips = try? await store.clips(.all, kind: nil, matching: "", offset: 0, limit: 100)
            return clips?.first { $0.excerpt == site.url(path).absoluteString }?.preview
        }

        func wait(for state: LinkPreview.State?, of path: String) async -> Bool {
            for _ in 0..<1_000 {
                if await preview(path)?.state == state { return true }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return false
        }
    }

    private func run(_ body: (Setup) async throws -> Void) async throws {
        try await RecorderHarness.run { harness async throws in
            let setup = Setup(harness)
            try await body(setup)
            setup.tool.panel?.close()
            await setup.tool.flush()
            setup.site.close()
        }
    }

    /// Both follow the same copies.
    @Test func aCopiedLinkIsLoadedAndAPictureIsRead() async throws {
        try await run { setup in
            setup.put("Harbors", at: "/a")
            await setup.copy("/a")
            #expect(await setup.wait(for: .ready, of: "/a"))
            setup.harness.mac.copy(.copied(try ImageTextHarness.picture(1)))
            await setup.harness.recorder.check()
            await setup.tool.imageText?.wake()
            #expect(try await setup.harness.store.store.count(.all, kind: nil, matching: "words") == 1)
        }
    }

    @Test func openingThePanelTriesAgain() async throws {
        try await run { setup in
            setup.site.place(setup.site.host, at: [])
            await setup.copy("/a")
            #expect(await setup.wait(for: .waiting, of: "/a"))
            #expect(await waitUntil { setup.site.lookups.count == 1 })
            setup.site.place(setup.site.host, at: ["8.8.8.8"])
            setup.put("Harbors", at: "/a")
            setup.tool.panel?.open()
            #expect(await setup.wait(for: .ready, of: "/a"))
        }
    }

    /// The card gets it where it is, and what the user selected stays so.
    @Test func aPreviewThatArrivesMovesNothing() async throws {
        try await run { setup in
            let model = try #require(setup.tool.panel?.model)
            await setup.copy("/a")
            for text in ["one", "two", "three"] { await setup.harness.copy(text) }
            #expect(await setup.wait(for: .unreachable, of: "/a"))
            setup.tool.panel?.open()
            #expect(await waitUntil { model.hasLoaded })
            let ids = model.clips.map(\.id)
            let link = try #require(model.clips.last)
            #expect(link.kind == .link && link.preview?.state == .unreachable)
            model.select(ids[1], extending: false, range: false)
            model.select(ids[2], extending: true, range: false)
            setup.put("Harbors", at: "/a")
            await model.perform(.refreshPreview, on: [link.id])
            #expect(await waitUntil { model.clips.last?.preview?.state == .ready })
            #expect(model.clips.last?.preview?.title == "Harbors")
            #expect(model.clips.map(\.id) == ids && model.selection == [ids[1], ids[2]])
        }
    }

    @Test func aTextEditedIntoALinkIsLoaded() async throws {
        try await run { setup in
            let model = try #require(setup.tool.panel?.model)
            setup.put("Harbors", at: "/b")
            await setup.harness.copy("no link")
            setup.tool.panel?.open()
            #expect(await waitUntil { model.hasLoaded })
            await model.saveText(setup.site.url("/b").absoluteString, of: try #require(model.clips.first).id)
            #expect(await setup.wait(for: .ready, of: "/b"))
        }
    }

    /// It may be from before the user agreed.
    @Test func aLinkSavedAsItWasIsNotLoaded() async throws {
        try await run { setup in
            let model = try #require(setup.tool.panel?.model)
            setup.harness.settings.linkPreviews = false
            await setup.copy("/a")
            setup.harness.settings.linkPreviews = true
            setup.tool.panel?.open()
            #expect(await waitUntil { model.hasLoaded })
            let id = try #require(model.clips.first).id
            await model.saveText(setup.site.url("/a").absoluteString, of: id)
            try await Task.sleep(for: .milliseconds(100))
            #expect(setup.site.lookups.isEmpty)
            await model.saveText(setup.site.url("/b").absoluteString, of: id)
            #expect(await waitUntil { setup.site.asked == ["/b"] })
        }
    }

    @Test func turnedOffTheToolKeepsThemAndAsksForNothing() async throws {
        try await run { setup in
            setup.put("Harbors", at: "/a")
            await setup.copy("/a")
            #expect(await setup.wait(for: .ready, of: "/a"))
            setup.site["/slow"] = .hanging
            await setup.copy("/slow")
            #expect(await waitUntil { setup.site.asked.contains("/slow") })
            setup.tool.isEnabled = false
            #expect(await setup.wait(for: .waiting, of: "/slow"))
            #expect(await setup.preview("/a")?.state == .ready)
            setup.tool.isEnabled = true
            setup.put("Slow", at: "/slow")
            setup.tool.panel?.open()
            #expect(await setup.wait(for: .ready, of: "/slow"))
        }
    }

    /// The links of a tool made without a loader are nobody's.
    @Test func withoutALoaderNothingIsAsked() async throws {
        try await RecorderHarness.run { harness async throws in
            harness.settings.linkPreviews = true
            let tool = Clipboard(
                settings: harness.settings, recorder: harness.recorder, desktop: PanelDesktop(takeKeys: { _ in }),
                readText: { _ in nil })
            await harness.copy("https://example.com/a")
            tool.panel?.open()
            try await Task.sleep(for: .milliseconds(50))
            let clips = try await harness.store.store.clips(.all, kind: nil, matching: "", offset: 0, limit: 1)
            #expect(clips.count == 1 && clips.first?.preview == nil)
            tool.panel?.close()
        }
    }
}
