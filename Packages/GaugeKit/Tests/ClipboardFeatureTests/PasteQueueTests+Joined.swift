import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins how the queue gets along with the pictures whose size takes a process, with Clear History, and with the small
/// pictures of the cards.
extension PasteQueueTests {
    private static let waits = #"cat > /dev/null; while [ ! -e go ]; do sleep 0.02; done; printf "30 20""#

    /// A picture of a type that Gauge doesn't open itself.
    private static func foreign() throws -> Copied {
        let data = try PictureHelperTests.picture(30, 20, type: "public.tiff")
        let form = ClipForm(type: "public.tiff", data: data)
        return Copied(kind: .image, text: "picture", forms: [form], source: ClipSource())
    }

    /// With a helper that finds out no size until `letGo` is called.
    private func withSlowSizes(
        _ body: @MainActor (Harness, PictureHelperTests.Folder, _ letGo: () throws -> Void) async throws -> Void
    ) async throws {
        try await PictureHelperTests.inFolder(Self.waits) { folder in
            let helper = PictureHelper(program: folder.program, sizeTimeout: .seconds(30))
            try await Harness.run(helper: helper) { harness in
                try await body(harness, folder) { try folder.save(Data(), "go") }
            }
        }
    }

    private func listed(_ harness: Harness) async -> [String] {
        ((try? await harness.store.store.clips(.all, kind: nil, matching: "", offset: 0, limit: 10)) ?? [])
            .map { $0.kind == .image ? "picture" : $0.excerpt }
    }

    // MARK: A picture that waits for its size

    /// Both the copies that the timer reads and those that are taken right before a write keep their order.
    @Test(arguments: [true, false]) func aPictureThatWaitsHoldsNoPasteUp(isTaken: Bool) async throws {
        try await withSlowSizes { harness, folder, letGo in
            await harness.line(up: "a", "b")
            harness.store.wait(1)
            harness.mac.copy(.copied(try Self.foreign()))
            let check = isTaken ? nil : Task { await harness.panel.recorder.check() }
            if !isTaken { #expect(await waitUntil { folder.starts == 1 }) }
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"] && harness.presses == 1)
            harness.mac.copy("late")
            await harness.queue.pasteNext()
            #expect(harness.written == ["a", "b"] && harness.presses == 2)
            #expect(await waitUntil { folder.starts == 1 })
            // Neither is saved yet, as the later one would come before the picture.
            #expect(await listed(harness) == ["b", "a"] && harness.queue.entries.isEmpty)
            try letGo()
            await check?.value
            #expect(await waitUntil { harness.queue.entries.count == 2 })
            #expect(harness.queue.entries.map(\.clip.kind) == [.image, .text] && harness.texts.last == "late")
            #expect(await listed(harness).prefix(2) == ["late", "picture"])
            // Each once, also when the timer looks again.
            await harness.panel.recorder.check()
            #expect(await listed(harness).count == 4 && harness.queue.entries.count == 2)
        }
    }

    // MARK: Clear History

    private static let forbidDeleting =
        "CREATE TRIGGER stop BEFORE DELETE ON clips BEGIN SELECT RAISE(ABORT, ''); END"

    /// What was copied before it goes with the rest, also when Gauge took it right before a write. When it fails, all
    /// stays.
    @Test(arguments: [true, false]) func whatWasTakenIsClearedToo(works: Bool) async throws {
        try await withSlowSizes { harness, folder, letGo in
            await harness.line(up: "a", "b")
            harness.mac.copy(.copied(try Self.foreign()))
            await harness.queue.pasteNext()
            harness.mac.copy("late")
            await harness.queue.pasteNext()
            #expect(await waitUntil { folder.starts == 1 })
            if !works { try harness.store.database().execute(Self.forbidDeleting) }
            try? await harness.panel.recorder.clearHistory()
            #expect(harness.notices == (works ? [] : [.notCleared(.other)]))
            harness.mac.copy("after")
            let check = Task { await harness.panel.recorder.check() }
            #expect(await waitUntil { harness.mac.reads.count == 5 })
            try letGo()
            await check.value
            let expected = works ? ["after"] : ["after", "late", "picture"]
            #expect(await waitUntil { harness.queue.entries.count == expected.count })
            #expect(Set(await listed(harness)) == Set(works ? expected : expected + ["a", "b"]))
        }
    }

    /// What is gone isn't pasted, and leaves the queue. What is pinned is pasted.
    @Test(arguments: [true, false]) func aClearingWhileThePasteWaits(isPinned: Bool) async throws {
        try await Harness.run { harness in
            await harness.line(up: "a", "b")
            if isPinned { try await harness.store.store.setPinned(true, [try harness.entry(1).clip.id]) }
            let mac = harness.mac
            mac.keysAreDown = true
            mac.whileWaiting = { _ in
                guard mac.keysAreDown else { return }
                mac.keysAreDown = false
                try? await harness.panel.recorder.clearHistory()
            }
            await harness.queue.pasteAll()
            #expect(harness.written == (isPinned ? ["b"] : []) && harness.presses == (isPinned ? 1 : 0))
            #expect(await waitUntil { harness.queue.entries.isEmpty })
        }
    }

    /// The rewrite after a clearing makes way for a paste, and is done a while later.
    @Test func theRestOfAClearingIsDoneAfterAPaste() async throws {
        try await Harness.run { harness in
            await harness.line(up: "a", "b")
            try await harness.store.store.setPinned(true, [try harness.entry(0).clip.id])
            let isRewriting = await harness.store.holdRewrite(after: 1)
            try await harness.panel.recorder.clearHistory()
            #expect(await waitUntil { isRewriting() })
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"])
            #expect(
                await waitUntil {
                    (try? harness.store.database().scalarInteger(ClipSchema.owesRewrite)) == .some(nil)
                })
        }
    }

    // MARK: The pictures in the rows

    /// Gauge itself doesn't open it.
    @Test func aQueuedPictureOfAnotherTypeIsMadeSmallByTheHelper() async throws {
        try await PictureHelperTests.inFolder(#"echo "$*" >> arguments; cat > /dev/null; cat answer"#) { folder in
            // No larger than what is wanted on a screen with one pixel to the point, or it is refused.
            try folder.save(try PictureHelperTests.picture(18, 12), "answer")
            try await Harness.run(helper: PictureHelper(program: folder.program)) { harness in
                try await harness.add(Self.foreign())
                let pictures = try #require(harness.tool.queueBox).pictures
                let view = HostedView(
                    QueueBox(queue: harness.queue, pictures: pictures), width: QueuePanel.width)
                _ = try await view.elements()
                #expect(await waitUntil { folder.text("arguments").hasPrefix("--make-picture-small") })
                let end = ContinuousClock.now + .seconds(60)
                while await pictures.thumbnails.count == 0, .now < end { try await Task.sleep(for: .milliseconds(5)) }
                #expect(await pictures.thumbnails.count == 1 && folder.starts == 1)
            }
        }
    }

    enum Leaving: CaseIterable {
        case cleared, removed, closed, turnedOff
    }

    /// No picture stays in memory once its item has left the box.
    @Test(arguments: Leaving.allCases) func itsPictureGoesWithIt(end: Leaving) async throws {
        try await Harness.run { harness in
            harness.queue.isOpen = true
            let form = ClipForm(type: "public.png", data: try PictureHelperTests.picture(30, 20))
            try await harness.add(Copied(kind: .image, text: "", forms: [form], source: ClipSource()))
            #expect(await waitUntil { harness.desktop.shown == 1 })
            let (entry, thumbnails) = (try harness.entry(0), try #require(harness.tool.queueBox).pictures.thumbnails)
            _ = await thumbnails.picture(entry.clip.id, side: 27, scale: 2)
            #expect(await thumbnails.count > 0)
            switch end {
            case .cleared: try await harness.panel.recorder.clearHistory()
            case .removed: harness.queue.remove(entry.id)
            case .closed: harness.queue.isOpen = false
            case .turnedOff: harness.tool.isEnabled = false
            }
            let limit = ContinuousClock.now + .seconds(10)
            while await thumbnails.count > 0, .now < limit { try await Task.sleep(for: .milliseconds(5)) }
            #expect(await thumbnails.count == 0)
        }
    }

    // MARK: The panel's button

    @Test func theButtonInThePanelOpensAndClosesIt() async throws {
        try await Harness.run { harness in
            let isOpen = try #require(harness.tool.panel).isQueueOpen
            #expect(!isOpen.wrappedValue)
            isOpen.wrappedValue = true
            #expect(harness.queue.isOpen && isOpen.wrappedValue)
            isOpen.wrappedValue = false
            #expect(!harness.queue.isOpen)
        }
    }
}
