import Foundation
import GaugeTestSupport
import Testing
import os

@testable import ClipboardFeature

/// How many links are loaded at once, and what ends one that is under way.
extension PreviewLoaderTests {
    // MARK: Order

    @Test func twoAtATime() async throws {
        try await Harness.run { harness in
            harness.appleHangs = true
            var clips: [Clip] = []
            for number in 0..<5 {
                harness.refuse("/\(number)")
                clips.append(try await harness.copy("/\(number)"))
            }
            let loads = clips.map { clip in Task { await harness.loader.load(clip, isSkipped: false) } }
            #expect(await waitUntil { harness.applesAsked.count == 2 })
            try await Task.sleep(for: .milliseconds(50))
            #expect(Set(harness.applesAsked.map { $0.path() }) == ["/0", "/1"])
            // The others show that they wait.
            #expect(try await harness.preview(clips[4])?.state == .waiting)
            harness.appleHangs = false
            for load in loads { await load.value }
            #expect(harness.applesAsked.count == 5)
            for clip in clips { #expect(try await harness.preview(clip)?.state == .unreachable) }
        }
    }

    /// In the order they were copied, but the newest first while many wait.
    @Test(arguments: [(5, ["/1", "/2", "/3", "/4"]), (9, ["/1", "/8", "/7", "/6", "/2", "/3", "/4", "/5"])])
    func theyTakeTurns(_ count: Int, _ order: [String]) async throws {
        try await Harness.run { harness in
            harness.appleHangs = true
            var clips: [Clip] = []
            for number in 0..<count {
                harness.refuse("/\(number)")
                clips.append(try await harness.copy("/\(number)"))
            }
            // The first takes one of the two places all the time, so the others come one by one.
            harness.site["/0"] = .hanging
            let loads = clips.map { clip in Task { await harness.loader.load(clip, isSkipped: false) } }
            #expect(await waitUntil { harness.applesAsked.count == 1 })
            harness.appleHangs = false
            #expect(await waitUntil { harness.applesAsked.count == count - 1 })
            #expect(harness.applesAsked.map { $0.path() } == order)
            await harness.loader.stop()
            for load in loads { await load.value }
        }
    }

    /// Two that wait for the same link load it once.
    @Test func oneLinkIsLoadedOnce() async throws {
        try await Harness.run { harness in
            harness.appleHangs = true
            harness.refuse("/a")
            let clip = try await harness.copy("/a")
            let first = Task { await harness.loader.load(clip, isSkipped: false) }
            #expect(await waitUntil { harness.applesAsked.count == 1 })
            let others = [
                Task { await harness.loader.load(clip, isSkipped: false) },
                Task { await harness.loader.refresh(clip.id) }, Task { await harness.loader.retryWaiting() },
            ]
            try await Task.sleep(for: .milliseconds(50))
            harness.appleHangs = false
            for task in [first] + others { await task.value }
            #expect(harness.site.asked.filter { $0 == "/a" }.count == 1)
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

    @Test func applesHasFifteenSecondsToo() async throws {
        try await Harness.run { harness in
            harness.refuse("/a")
            harness.appleHangs = true
            harness.whenAppleIsAsked = { harness.isLate.withLock { $0 = true } }
            let preview = try await harness.load("/a").preview
            #expect(preview?.state == .unreachable && harness.applesAsked.count == 1)
        }
    }

    // MARK: Ending

    @Test func turnedOffPreviewsAreDeletedAndNothingArrivesLater() async throws {
        try await Harness.run { harness in
            harness.put("A", at: "/a", picture: "/a.png")
            let ready = try await harness.load("/a")
            #expect(ready.preview?.state == .ready)
            harness.refuse("/b")
            harness.appleHangs = true
            var clips: [Clip] = []
            for query in 0..<4 { clips.append(try await harness.copy("/b?\(query)")) }
            let loads = clips.map { clip in Task { await harness.loader.load(clip, isSkipped: false) } }
            #expect(await waitUntil { harness.applesAsked.count == 2 })
            harness.settings.linkPreviews = false
            await harness.loader.stop()
            try await harness.store.deletePreviews()
            for load in loads { await load.value }
            for clip in clips + [ready] { #expect(try await harness.preview(clip) == nil) }
            #expect(try harness.stored.files("Previews").isEmpty && harness.applesAsked.count == 2)
            // On again, it loads what is copied from then on.
            harness.settings.linkPreviews = true
            harness.appleHangs = false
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
            harness.applesTitle = "A"
            harness.refuse("/a")
            let clip = try await harness.copy("/a")
            harness.whenAppleIsAsked = { try? await harness.store.delete([clip.id]) }
            await harness.loader.load(clip, isSkipped: false)
            #expect(harness.applesAsked.count == 1)
            #expect(try await harness.store.clip(clip.id) == nil)
            #expect(try harness.stored.files("Previews").isEmpty)
        }
    }

    @Test func whatIsTurnedOffHiddenOrEditedMeanwhileIsNotSaved() async throws {
        try await Harness.run { harness in
            harness.applesTitle = "A"
            harness.refuse("/a")
            let store = harness.store
            let hidden = try await harness.copy("/a?1")
            harness.whenAppleIsAsked = { _ = try? await harness.copy("/a?1", isSecret: true) }
            await harness.loader.load(hidden, isSkipped: false)
            #expect(try await harness.preview(hidden)?.title == nil)

            let edited = try await harness.copy("/a?2")
            harness.whenAppleIsAsked = { _ = try? await store.replaceText(edited.id, with: "https://b.example.com") }
            await harness.loader.load(edited, isSkipped: false)
            #expect(try await harness.preview(edited) == nil)

            let off = try await harness.copy("/a?3")
            harness.whenAppleIsAsked = { harness.settings.isEnabled = false }
            await harness.loader.load(off, isSkipped: false)
            #expect(try await harness.preview(off)?.title == nil && harness.applesAsked.count == 3)
            #expect(try harness.stored.files("Previews").isEmpty)
        }
    }

    // MARK: Apple's

    @Test func applesTitleIsCleanedLikeAPages() {
        #expect(AppleFetcher.title(" A &amp; <b>\u{202E}\n B ") == "A &amp; <b> B")
        #expect(AppleFetcher.title(String(repeating: "a", count: 400))?.count == 300)
        #expect(AppleFetcher.title(" \n") == nil && AppleFetcher.title(nil) == nil)
    }

    @Test func applesAnswersOnce() async throws {
        let page = URL(filePath: "/a")
        var stops = 0
        let request = AppleRequest(
            start: { url, answer in
                answer(("first", url))
                answer(("second", nil))
            }, stop: { stops += 1 })
        let answer = await request.answer(to: page)
        #expect(answer?.title == "first" && answer?.last == page && stops == 0)
        #expect(await AppleRequest(start: { $1(nil) }, stop: {}).answer(to: page) == nil)
    }

    /// It ends at once, and what comes later is for nobody.
    @Test func applesEndsWhenItIsCancelled() async throws {
        var late: (@Sendable (AppleRequest.Answer?) -> Void)?
        var (stops, starts) = (0, 0)
        let request = AppleRequest(
            start: { _, answer in
                late = answer
                starts += 1
            }, stop: { stops += 1 })
        let task = Task { await request.answer(to: URL(filePath: "/a")) == nil }
        #expect(await waitUntil { starts == 1 })
        task.cancel()
        #expect(await task.value && stops == 1)
        late?(("late", nil))
        try await Task.sleep(for: .milliseconds(20))

        let ended = OSAllocatedUnfairLock(initialState: 0)
        for _ in 0..<2_000 {
            Task.detached {
                withUnsafeCurrentTask { $0?.cancel() }
                let request = await AppleRequest(start: { _, _ in }, stop: {})
                if await request.answer(to: URL(filePath: "/a")) == nil { ended.withLock { $0 += 1 } }
            }
        }
        #expect(await waitUntil(timeout: .seconds(60)) { ended.withLock { $0 } == 2_000 })
    }
}
