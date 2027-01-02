import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins which links are loaded, when, and what is saved of them.
@MainActor
@Suite(.timeLimit(.minutes(2))) struct PreviewLoaderTests {
    typealias Harness = PreviewHarness

    // MARK: What is loaded

    @Test func aLinkGetsItsPictureAndTitle() async throws {
        try await Harness.run { harness in
            harness.put("A page", at: "/a", picture: "/a.png")
            let preview = try await harness.load("/a").preview
            #expect(preview?.state == .ready && preview?.title == "A page" && preview?.site == harness.site.host)
            let picture = try #require(try harness.picture(preview))
            #expect(picture.width == 900 && picture.height == 450)
            // The icon is only for a card without a picture.
            #expect(preview?.iconFile == nil)
            #expect(harness.site.asked == ["/a", "/a.png"])
        }
    }

    @Test func offNothingIsFetched() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a")
            for (isEnabled, linkPreviews) in [(true, false), (false, true)] {
                harness.settings.isEnabled = isEnabled
                harness.settings.linkPreviews = linkPreviews
                let clip = try await harness.load("/a")
                await harness.loader.refresh(clip.id)
                await harness.loader.retryWaiting()
                #expect(clip.preview == nil)
            }
            #expect(harness.site.lookups.isEmpty)
        }
    }

    @Test func onlyLinksAreFetched() async throws {
        try await Harness.run { harness in
            let clip = try await harness.stored.save("see \(harness.site.url("/a"))")
            await harness.loader.load(clip, isSkipped: false)
            await harness.loader.refresh(clip.id)
            #expect(try await harness.preview(clip) == nil && harness.site.lookups.isEmpty)
        }
    }

    @Test func aHiddenOrSkippedItemIsNotFetched() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a")
            harness.settings.skippedApps = ["com.example.Keys"]
            let hidden = try await harness.copy("/a", isSecret: true)
            let skipped = try await harness.copy("/a?b")
            let listed = try await harness.copy("/a?c", from: "com.example.keys")
            await harness.loader.load(hidden, isSkipped: false)
            await harness.loader.load(skipped, isSkipped: true)
            await harness.loader.load(listed, isSkipped: false)
            for clip in [hidden, skipped, listed] {
                #expect(try await harness.preview(clip)?.state == .skipped)
                await harness.loader.refresh(clip.id)
            }
            await harness.loader.retryWaiting()
            #expect(harness.site.lookups.isEmpty)
        }
    }

    @Test func aRefusedLinkIsSkippedForGood() async throws {
        try await Harness.run { harness in
            harness.site["/a"] = .redirect("/login")
            for path in ["/a", "/login"] {
                let clip = try await harness.load(path)
                #expect(clip.preview?.state == .skipped && clip.preview?.title == nil)
                await harness.loader.refresh(clip.id)
            }
            #expect(harness.site.asked == ["/a"])
        }
    }

    /// It is asked again only when the user wants that.
    @Test(arguments: [401, 403, 429]) func aSiteThatRefusesIsAskedOnce(_ status: Int) async throws {
        try await Harness.run { harness in
            harness.site["/a"] = .redirect("/b")
            harness.site["/b"] = .status(status)
            let clip = try await harness.load("/a")
            #expect(clip.preview?.state == .unreachable && clip.preview?.title == nil)
            #expect(clip.preview?.site == harness.site.host)
            await harness.loader.retryWaiting()
            try await harness.load("/a")
            #expect(harness.site.asked == ["/a", "/b"])
            harness.put("B", at: "/b")
            await harness.loader.refresh(clip.id)
            #expect(try await harness.preview(clip)?.title == "B")
        }
    }

    /// Nor anything else of the page.
    @Test func afterARefusedPictureNothingIsAsked() async throws {
        try await Harness.run { harness in
            harness.site.place("inside." + harness.site.host, at: ["192.168.0.1"])
            harness.site["/a"] = .html(
                """
                <title>A</title><meta property=og:image content=https://inside.\(harness.site.host)/a.png>
                <meta property=og:image content=/b.png><link rel=icon href=/c.png>
                """)
            let image = try await harness.load("/a").preview
            #expect(image?.state == .noImage && image?.title == "A")
            harness.site["/b"] = .html(
                "<title>B</title><link rel=icon href=https://inside.\(harness.site.host)/a.png><link rel=icon href=/c>")
            #expect(try await harness.load("/b").preview?.state == .noImage)
            // An icon whose host nobody knows is no reason to try again.
            harness.site.place("gone." + harness.site.host, at: [])
            harness.site["/c"] = .html("<title>C</title><link rel=icon href=https://gone.\(harness.site.host)/a.png>")
            #expect(try await harness.load("/c").preview?.state == .noImage)
            #expect(harness.site.asked == ["/a", "/b", "/c", "/favicon.ico"])
        }
    }

    @Test func withoutAnyPictureTheIconIsThere() async throws {
        try await Harness.run { harness in
            harness.site["/a"] = .html("<title>A</title><link rel=icon href=/none.png><link rel=icon href=/i.png>")
            harness.site["/i.png"] = .picture(MadeUpPicture.data(256, 256, hasAlpha: true))
            let preview = try await harness.load("/a").preview
            #expect(preview?.state == .noImage && preview?.title == "A" && preview?.imageFile == nil)
            let icon = try #require(preview?.iconFile)
            let look = MadeUpPicture.look(at: try Data(contentsOf: harness.store.previewFile(icon)))
            #expect(look?.type == "public.png" && look?.width == 128)
            harness.site["/b"] = .status(403)
            #expect(try await harness.load("/b").preview?.state == .unreachable)
        }
    }

    @Test func aPictureThatCannotBeReadLeavesTheNext() async throws {
        try await Harness.run { harness in
            harness.site["/a"] = .html(
                "<title>A</title><meta property=og:image content=/x.png><meta property=og:image content=/y.png>")
            harness.site["/x.png"] = .picture(Data("no picture".utf8))
            harness.site["/y.png"] = .picture(MadeUpPicture.data(30, 20))
            let preview = try await harness.load("/a").preview
            #expect(try harness.picture(preview)?.width == 30)
        }
    }

    // MARK: Trying again

    @Test func offlineItTriesThreeTimesAtMost() async throws {
        try await Harness.run { harness in
            harness.site.place(harness.site.host, at: [])
            let clip = try await harness.load("/a")
            #expect(clip.preview?.state == .waiting && clip.preview?.tries == 1)
            // Copied again, it isn't asked again.
            try await harness.load("/a")
            await harness.loader.retryWaiting()
            #expect(try await harness.preview(clip)?.state == .waiting)
            await harness.loader.retryWaiting()
            let last = try await harness.preview(clip)
            #expect(last?.state == .unreachable && last?.tries == 3)
            await harness.loader.retryWaiting()
            #expect(harness.site.lookups.count == 3)
            // Asked by hand it begins anew.
            await harness.loader.refresh(clip.id)
            #expect(try await harness.preview(clip)?.tries == 1)
            harness.site.place(harness.site.host, at: ["8.8.8.8"])
            harness.put("A", at: "/a", picture: "/a.png")
            await harness.loader.retryWaiting()
            #expect(try await harness.preview(clip)?.state == .ready)
        }
    }

    @Test func aPictureWithoutANetworkIsTriedAgain() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            harness.site["/a.png"] = .failure(.notConnectedToInternet)
            let clip = try await harness.load("/a")
            #expect(clip.preview?.state == .waiting && clip.preview?.title == "A")
            // What is known by then stays, also when the page can't be had any more.
            for state in [LinkPreview.State.waiting, .noImage] {
                harness.site.place(harness.site.host, at: [])
                await harness.loader.retryWaiting()
                let preview = try await harness.preview(clip)
                #expect(preview?.state == state && preview?.title == "A")
            }
        }
    }

    @Test func aSiteThatRefusesLaterLeavesTheTitle() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            harness.site["/a.png"] = .failure(.notConnectedToInternet)
            let clip = try await harness.load("/a")
            harness.site["/a"] = .status(403)
            await harness.loader.retryWaiting()
            let preview = try await harness.preview(clip)
            #expect(preview?.state == .noImage && preview?.title == "A")
        }
    }

    @Test func otherFailuresWaitForRefresh() async throws {
        try await Harness.run { harness in
            harness.site["/a"] = .status(500)
            let clip = try await harness.load("/a")
            await harness.loader.retryWaiting()
            try await harness.load("/a")
            #expect(clip.preview?.state == .unreachable && harness.site.asked == ["/a"])
            harness.put("A", at: "/a", picture: "/a.png")
            await harness.loader.refresh(clip.id)
            #expect(try await harness.preview(clip)?.state == .ready)
        }
    }

    /// The time can be over before the page got to its picture, or to its title.
    @Test func aPageThatBreaksOffIsNoReasonToLoseAPreview() async throws {
        try await Harness.run { harness in
            let image = "<meta property=og:image content=\(harness.site.url("/a.png"))>"
            let pieces = ["<title>New</title>", image].map {
                StubSite.Answer(body: [Data($0.utf8)], failure: .timedOut)
            }
            // Without a preview it is better than nothing.
            harness.site["/b"] = pieces[0]
            let bare = try await harness.load("/b").preview
            #expect(bare?.state == .noImage && bare?.title == "New")
            harness.put("Old", at: "/a", picture: "/a.png")
            let clip = try await harness.load("/a")
            for piece in pieces {
                harness.site["/a"] = piece
                await harness.loader.refresh(clip.id)
                #expect(clip.preview?.state == .ready)
                #expect(try await harness.preview(clip) == clip.preview)
            }
        }
    }

    @Test func copiedAgainTheSavedPreviewIsUsed() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            let first = try await harness.load("/a").preview
            #expect(first?.state == .ready)
            #expect(try await harness.load("/a").preview == first)
            #expect(harness.site.asked == ["/a", "/a.png"])
        }
    }

    @Test func aRefreshThatFailsKeepsTheOldPreview() async throws {
        try await Harness.run { harness in
            harness.put("Old", at: "/a", picture: "/a.png")
            let clip = try await harness.load("/a")
            let none = "<title>New</title><meta property=og:image content=/none.png>"
            let answers: [StubSite.Answer] = [
                .status(500), .status(403), .failure(.notConnectedToInternet), .redirect("/login"), .html(none),
            ]
            for answer in answers {
                harness.site["/a"] = answer
                await harness.loader.refresh(clip.id)
                #expect(try await harness.preview(clip) == clip.preview, "\(answer.status)")
            }
            #expect(try harness.picture(clip.preview) != nil)
            harness.put("New", at: "/a", picture: "/b.png")
            await harness.loader.refresh(clip.id)
            let new = try await harness.preview(clip)
            #expect(new?.title == "New" && new?.imageFile != clip.preview?.imageFile)
            #expect(try harness.stored.files("Previews").count == 1)
            // A page that has no picture any more isn't a failure.
            harness.put("Bare", at: "/a")
            await harness.loader.refresh(clip.id)
            #expect(try await harness.preview(clip)?.state == .noImage)
        }
    }
}
