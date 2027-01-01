import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What Refresh Preview tells of its end.
extension PreviewLoaderTests {
    @Test func refreshTellsWhatCameOfIt() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            let clip = try await harness.copy("/a")
            #expect(await harness.loader.refresh(clip.id) == .loaded)
            let failures: [StubSite.Answer] = [.status(403), .status(500), .failure(.notConnectedToInternet)]
            for answer in failures {
                harness.site["/a"] = answer
                #expect(await harness.loader.refresh(clip.id) == .nothing, "\(answer.status)")
            }
            harness.site["/a"] = .redirect("/login")
            #expect(await harness.loader.refresh(clip.id) == .skipped)
            let hidden = try await harness.copy("/b", isSecret: true)
            let login = try await harness.load("/login")
            for clip in [hidden, login] { #expect(await harness.loader.refresh(clip.id) == .skipped) }
            // The title of an earlier try isn't new.
            harness.put("E", at: "/e", picture: "/e.png")
            harness.site["/e.png"] = .failure(.notConnectedToInternet)
            let waiting = try await harness.load("/e")
            harness.site["/e"] = .failure(.notConnectedToInternet)
            #expect(await harness.loader.refresh(waiting.id) == .nothing)
            // A title is something, and a page without anything isn't.
            harness.put("C", at: "/c")
            harness.site["/d"] = .html("<p>Nothing")
            let (bare, empty) = (try await harness.copy("/c"), try await harness.copy("/d"))
            #expect(await harness.loader.refresh(bare.id) == .loaded)
            #expect(await harness.loader.refresh(empty.id) == .nothing)
        }
    }

    /// Nobody needs to hear of what was ended or is gone.
    @Test func aRefreshThatIsOverTellsNothing() async throws {
        try await Harness.run { harness in
            harness.isHeld = true
            let clip = try await harness.copy("/a")
            let refresh = Task { await harness.loader.refresh(clip.id) }
            #expect(await waitUntil { harness.site.lookups.count == 1 })
            await harness.loader.stop()
            #expect(await refresh.value == nil)
            harness.isHeld = false
            try await harness.store.delete([clip.id])
            #expect(await harness.loader.refresh(clip.id) == nil)
            let late = try await harness.copy("/b")
            harness.whenLookedUp = { try? await harness.store.delete([late.id]) }
            #expect(await harness.loader.refresh(late.id) == nil)
            harness.settings.linkPreviews = false
            #expect(await harness.loader.refresh(clip.id) == nil)
        }
    }
}
