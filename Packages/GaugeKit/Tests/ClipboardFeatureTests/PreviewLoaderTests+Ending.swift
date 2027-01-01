import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// How many links are loaded at once, and what ends one that is under way.
extension PreviewLoaderTests {
    // MARK: Order

    @Test func twoAtATime() async throws {
        try await Harness.run { harness in
            harness.isHeld = true
            var clips: [Clip] = []
            for number in 0..<5 { clips.append(try await harness.copy("/\(number)")) }
            let loads = clips.map { clip in Task { await harness.loader.load(clip, isSkipped: false) } }
            #expect(await waitUntil { harness.site.lookups.count == 2 })
            try await Task.sleep(for: .milliseconds(50))
            #expect(harness.site.lookups.count == 2)
            // The others show that they wait.
            #expect(try await harness.preview(clips[4])?.state == .waiting)
            harness.isHeld = false
            for load in loads { await load.value }
            #expect(Set(harness.site.asked.prefix(2)) == ["/0", "/1"] && harness.site.asked.count == 5)
            for clip in clips { #expect(try await harness.preview(clip)?.state == .unreachable) }
        }
    }

    /// In the order they were copied, but the newest first while many wait.
    @Test(arguments: [(5, ["/1", "/2", "/3", "/4"]), (9, ["/1", "/8", "/7", "/6", "/2", "/3", "/4", "/5"])])
    func theyTakeTurns(_ count: Int, _ order: [String]) async throws {
        try await Harness.run { harness in
            harness.isHeld = true
            var clips: [Clip] = []
            for number in 0..<count { clips.append(try await harness.copy("/\(number)")) }
            // The first takes one of the two places all the time, so the others come one by one.
            harness.site["/0"] = .hanging
            let loads = clips.map { clip in Task { await harness.loader.load(clip, isSkipped: false) } }
            #expect(await waitUntil { harness.site.lookups.count == 2 })
            harness.isHeld = false
            #expect(await waitUntil { harness.site.asked.count == count })
            #expect(harness.site.asked.filter { $0 != "/0" } == order)
            await harness.loader.stop()
            for load in loads { await load.value }
        }
    }

    /// Two that wait for the same link load it once.
    @Test func oneLinkIsLoadedOnce() async throws {
        try await Harness.run { harness in
            harness.isHeld = true
            let clip = try await harness.copy("/a")
            let first = Task { await harness.loader.load(clip, isSkipped: false) }
            #expect(await waitUntil { harness.site.lookups.count == 1 })
            let others = [
                Task { await harness.loader.load(clip, isSkipped: false) },
                Task { _ = await harness.loader.refresh(clip.id) }, Task { await harness.loader.retryWaiting() },
            ]
            try await Task.sleep(for: .milliseconds(50))
            harness.isHeld = false
            for task in [first] + others { await task.value }
            #expect(harness.site.asked.filter { $0 == "/a" }.count == 1)
        }
    }

    /// A card has only the start of a long link, and two can begin the same.
    @Test func aLongLinkEditedNearItsEndIsLoaded() async throws {
        try await Harness.run { harness in
            let start = "/a?" + String(repeating: "x", count: Clip.excerptLimit)
            harness.put("New", at: "/a")
            harness.isHeld = true
            let old = try await harness.copy(start + "1")
            let first = Task { await harness.loader.load(old, isSkipped: false) }
            #expect(await waitUntil { harness.site.lookups.count == 1 })
            let new = try await harness.store.replaceText(old.id, with: harness.site.url(start + "2").absoluteString)
            #expect(new.excerpt == old.excerpt && new.preview == nil)
            let second = Task { await harness.loader.load(new, isSkipped: false) }
            #expect(await waitUntil { harness.site.lookups.count == 2 })
            // The same once more joins it, also when it is asked for in another way.
            let others = [
                Task { _ = await harness.loader.refresh(new.id) }, Task { await harness.loader.retryWaiting() },
                Task { await harness.loader.load(new, isSkipped: false) },
            ]
            try await Task.sleep(for: .milliseconds(50))
            #expect(harness.site.lookups.count == 2)
            harness.isHeld = false
            for task in [first, second] + others { await task.value }
            #expect(try await harness.preview(new)?.title == "New")
        }
    }

    // MARK: Time

    @Test func afterFifteenSecondsItUsesWhatItHas() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            harness.site["/a.png"] = .hanging
            harness.site["/b"] = .hanging
            let clip = try await harness.copy("/a")
            let load = Task { await harness.loader.load(clip, isSkipped: false) }
            #expect(await waitUntil { harness.site.asked.contains("/a.png") })
            harness.isLate.withLock { $0 = true }
            await load.value
            #expect(try await harness.preview(clip)?.state == .noImage)
            #expect(try await harness.preview(clip)?.title == "A")
            #expect(try await harness.load("/b").preview?.state == .unreachable)
            #expect(harness.waits.withLock { Set($0) } == [.seconds(15)])
        }
    }

    // MARK: Ending

    @Test func turnedOffPreviewsAreDeletedAndNothingArrivesLater() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            let ready = try await harness.load("/a")
            #expect(ready.preview?.state == .ready)
            harness.site["/b"] = .hanging
            var clips: [Clip] = []
            for query in 0..<4 { clips.append(try await harness.copy("/b?\(query)")) }
            let loads = clips.map { clip in Task { await harness.loader.load(clip, isSkipped: false) } }
            #expect(await waitUntil { harness.site.asked.count == 4 })
            harness.settings.linkPreviews = false
            await harness.loader.stop()
            try await harness.store.deletePreviews()
            for load in loads { await load.value }
            for clip in clips + [ready] { #expect(try await harness.preview(clip) == nil) }
            #expect(try harness.stored.files("Previews").isEmpty && harness.site.asked.count == 4)
            // On again, it loads what is copied from then on.
            harness.settings.linkPreviews = true
            #expect(try await harness.load("/a").preview?.state == .ready)
        }
    }

    /// As when Gauge quits: what was under way is tried again the next time.
    @Test func whatWasStoppedWaits() async throws {
        try await Harness.run { harness in
            harness.site["/a"] = .hanging
            let clip = try await harness.copy("/a")
            let load = Task { await harness.loader.load(clip, isSkipped: false) }
            #expect(await waitUntil { harness.site.asked == ["/a"] })
            await harness.loader.stop()
            await load.value
            #expect(try await harness.preview(clip)?.state == .waiting)
            #expect(try await harness.preview(clip)?.tries == 0)
            harness.put("A", at: "/a", picture: "/a.png")
            await harness.loader.retryWaiting()
            #expect(try await harness.preview(clip)?.state == .ready)
        }
    }

    @Test func aDeletedItemGetsNoPreview() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            let clip = try await harness.copy("/a")
            harness.whenLookedUp = { try? await harness.store.delete([clip.id]) }
            await harness.loader.load(clip, isSkipped: false)
            #expect(harness.site.asked.first == "/a")
            #expect(try await harness.store.clip(clip.id) == nil)
            #expect(try harness.stored.files("Previews").isEmpty)
        }
    }

    @Test func whatIsTurnedOffHiddenOrEditedMeanwhileIsNotSaved() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            let store = harness.store
            let hidden = try await harness.copy("/a?1")
            harness.whenLookedUp = { _ = try? await harness.copy("/a?1", isSecret: true) }
            await harness.loader.load(hidden, isSkipped: false)
            #expect(try await harness.preview(hidden)?.title == nil)

            let edited = try await harness.copy("/a?2")
            harness.whenLookedUp = { _ = try? await store.replaceText(edited.id, with: "https://b.example.com") }
            await harness.loader.load(edited, isSkipped: false)
            #expect(try await harness.preview(edited) == nil)

            let off = try await harness.copy("/a?3")
            harness.whenLookedUp = { harness.settings.isEnabled = false }
            await harness.loader.load(off, isSkipped: false)
            #expect(try await harness.preview(off)?.title == nil)
            #expect(harness.site.asked.filter { $0 == "/a" }.count >= 2)
            #expect(try harness.stored.files("Previews").isEmpty)
        }
    }
}
