import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins that the previews follow the settings: what is loaded, what is stopped, what is deleted, and in which order.
@MainActor
@Suite(.timeLimit(.minutes(2))) struct LinkPreviewsTests {
    private typealias Harness = PreviewHarness

    /// Runs `body` with previews that already know the settings, which are both on.
    private func run(_ body: (PreviewHarness, LinkPreviews) async throws -> Void) async throws {
        try await Harness.run { harness in
            let previews = previews(harness)
            previews.apply()
            try await body(harness, previews)
            await previews.flush()
        }
    }

    private func previews(_ harness: PreviewHarness) -> LinkPreviews {
        LinkPreviews(store: harness.store, settings: harness.settings, loader: harness.loader)
    }

    private func states(_ harness: PreviewHarness, _ clips: [Clip]) async throws -> [LinkPreview.State?] {
        var states: [LinkPreview.State?] = []
        for clip in clips { states.append(try await harness.preview(clip)?.state) }
        return states
    }

    /// Waits until the previews of `clips` are all `state`.
    private func wait(_ harness: PreviewHarness, for clips: [Clip], _ state: LinkPreview.State?) async -> Bool {
        for _ in 0..<1_000 {
            if (try? await states(harness, clips))?.allSatisfy({ $0 == state }) == true { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }

    private func put(_ harness: PreviewHarness, _ paths: String...) {
        for path in paths { harness.put(path, at: path, picture: path + ".png") }
    }

    @Test func aCopiedLinkIsLoaded() async throws {
        try await run { harness, previews in
            put(harness, "/a")
            let clip = try await harness.copy("/a")
            previews.load(clip)
            #expect(await wait(harness, for: [clip], .ready))
            harness.settings.linkPreviews = false
            let other = try await harness.copy("/b")
            previews.load(other)
            #expect(await wait(harness, for: [clip, other], nil))
            #expect(harness.site.asked == ["/a", "/a.png"])
        }
    }

    /// It is enough to change the setting. What is loaded then ends, and comes to nothing.
    @Test func turnedOffTheyAreDeletedAndNothingArrivesLater() async throws {
        try await run { harness, previews in
            put(harness, "/a")
            harness.site["/b"] = .hanging
            let clips = [try await harness.copy("/a"), try await harness.copy("/b"), try await harness.copy("/c")]
            for clip in clips { previews.load(clip) }
            #expect(await wait(harness, for: [clips[0]], .ready))
            #expect(await waitUntil { harness.site.asked.contains("/b") })
            harness.settings.linkPreviews = false
            #expect(await wait(harness, for: clips, nil))
            await previews.refresh(clips[0].id)
            previews.retryWaiting()
            try await Task.sleep(for: .milliseconds(100))
            #expect(try await states(harness, clips) == [nil, nil, nil])
            #expect(try harness.stored.files("Previews").isEmpty)
            #expect(harness.site.asked.filter { $0 == "/a" }.count == 1)
        }
    }

    /// What was copied before is gone for good, and what is copied from then on is loaded once, however soon.
    @Test func turnedOnAgainQuicklyOnlyNewLinksAreLoaded() async throws {
        try await run { harness, previews in
            put(harness, "/old", "/new", "/newer")
            harness.site["/slow"] = .hanging
            let (old, slow) = (try await harness.copy("/old"), try await harness.copy("/slow"))
            let (new, newer) = (try await harness.copy("/new"), try await harness.copy("/newer"))
            previews.load(slow)
            #expect(await waitUntil { harness.site.asked == ["/slow"] })
            // All of it before anything of it has ended.
            previews.load(old)
            for _ in 0..<3 {
                harness.settings.linkPreviews = false
                previews.apply()
                harness.settings.linkPreviews = true
                previews.apply()
            }
            previews.load(new)
            previews.retryWaiting()
            #expect(await wait(harness, for: [new], .ready))
            previews.load(newer)
            #expect(await wait(harness, for: [newer], .ready))
            try await Task.sleep(for: .milliseconds(100))
            #expect(try await states(harness, [old, slow, new, newer]) == [nil, nil, .ready, .ready])
            #expect(harness.site.asked == ["/slow", "/new", "/new.png", "/newer", "/newer.png"])
        }
    }

    @Test func turningTheToolOffKeepsThem() async throws {
        try await run { harness, previews in
            put(harness, "/a", "/late", "/off")
            harness.site["/slow"] = .hanging
            let (ready, slow) = (try await harness.copy("/a"), try await harness.copy("/slow"))
            previews.load(ready)
            #expect(await wait(harness, for: [ready], .ready))
            previews.load(slow)
            #expect(await waitUntil { harness.site.asked.contains("/slow") })
            // Saved at the last moment, and its saving ended only afterwards.
            let (late, off) = (try await harness.copy("/late"), try await harness.copy("/off"))
            previews.load(late)
            harness.settings.isEnabled = false
            previews.apply()
            previews.load(off)
            #expect(await wait(harness, for: [slow, late, off], .waiting))
            #expect(try await states(harness, [ready]) == [.ready])
            #expect(!harness.site.asked.contains("/late") && !harness.site.asked.contains("/off"))
            // On again, they are loaded as the panel opens, each once.
            put(harness, "/slow")
            harness.settings.isEnabled = true
            previews.apply()
            previews.retryWaiting()
            previews.retryWaiting()
            #expect(await wait(harness, for: [ready, slow, late, off], .ready))
            for path in ["/a", "/late", "/off"] { #expect(harness.site.asked.filter { $0 == path }.count == 1) }
        }
    }

    /// As when Gauge quit before they were deleted. While the tool is off, its files aren't touched.
    @Test func whatIsLeftFromBeforeIsDeletedAtTheStart() async throws {
        try await Harness.run { harness in
            put(harness, "/a")
            let clip = try await harness.load("/a")
            harness.settings.linkPreviews = false
            harness.settings.isEnabled = false
            let previews = previews(harness)
            previews.apply()
            try await Task.sleep(for: .milliseconds(50))
            #expect(try await states(harness, [clip]) == [.ready])
            harness.settings.isEnabled = true
            #expect(await wait(harness, for: [clip], nil))
            await previews.flush()
        }
    }

    /// Until the old ones are gone, none is added.
    @Test func aDeletionThatFailedIsTriedAgain() async throws {
        try await run { harness, previews in
            put(harness, "/a", "/b")
            let (old, new) = (try await harness.copy("/a"), try await harness.copy("/b"))
            previews.load(old)
            #expect(await wait(harness, for: [old], .ready))
            let other = try harness.stored.database()
            try other.execute("BEGIN IMMEDIATE")
            harness.settings.linkPreviews = false
            // It gives up after two seconds of waiting for the file.
            await previews.refresh(new.id)
            #expect(try await states(harness, [old, new]) == [.ready, nil])
            try other.execute("ROLLBACK")
            harness.settings.linkPreviews = true
            previews.load(new)
            #expect(await wait(harness, for: [new], .ready))
            #expect(try await states(harness, [old]) == [nil])
        }
    }

    /// Also when they were turned on again and Gauge quit meanwhile. What is loaded from then on stays.
    @Test func aDeletionThatFailedIsDoneAfterARestart() async throws {
        try await Harness.run { harness in
            put(harness, "/a", "/b")
            let (old, new) = (try await harness.copy("/a"), try await harness.copy("/b"))
            let first = previews(harness)
            first.apply()
            first.load(old)
            #expect(await wait(harness, for: [old], .ready))
            let other = try harness.stored.database()
            try other.execute("BEGIN IMMEDIATE")
            harness.settings.linkPreviews = false
            await first.refresh(new.id)
            harness.settings.linkPreviews = true
            await first.flush()
            try other.execute("ROLLBACK")
            #expect(try await states(harness, [old]) == [.ready])

            let second = previews(harness)
            second.apply()
            second.load(new)
            #expect(await wait(harness, for: [new], .ready))
            #expect(try await states(harness, [old]) == [nil])
            await second.flush()
            let third = previews(harness)
            third.apply()
            await third.refresh(old.id)
            #expect(try await states(harness, [old, new]) == [.ready, .ready])
            await third.flush()
        }
    }

    /// Its files aren't touched until it is on.
    @Test func turnedOffWhileTheToolIsOffTheyGoLater() async throws {
        try await run { harness, previews in
            put(harness, "/a")
            let clip = try await harness.copy("/a")
            previews.load(clip)
            #expect(await wait(harness, for: [clip], .ready))
            harness.settings.isEnabled = false
            for isOn in [false, true] {
                harness.settings.linkPreviews = isOn
                previews.apply()
            }
            try await Task.sleep(for: .milliseconds(50))
            #expect(try await states(harness, [clip]) == [.ready])
            harness.settings.isEnabled = true
            #expect(await wait(harness, for: [clip], nil))
        }
    }

    @Test func refreshLoadsOnceMore() async throws {
        try await run { harness, previews in
            put(harness, "/a")
            let clip = try await harness.copy("/a")
            await previews.refresh(clip.id)
            #expect(try await states(harness, [clip]) == [.ready])
            await previews.refresh(clip.id)
            #expect(harness.site.asked.filter { $0 == "/a" }.count == 2)
        }
    }

    /// For when Gauge quits. The next time it goes on.
    @Test func flushEndsAll() async throws {
        try await run { harness, previews in
            harness.site["/a"] = .hanging
            let (clip, late) = (try await harness.copy("/a"), try await harness.copy("/b"))
            previews.load(clip)
            #expect(await waitUntil { harness.site.asked == ["/a"] })
            await previews.flush()
            #expect(try await states(harness, [clip]) == [.waiting])
            previews.load(late)
            previews.retryWaiting()
            await previews.refresh(clip.id)
            try await Task.sleep(for: .milliseconds(50))
            #expect(harness.site.asked == ["/a"])
        }
    }
}
