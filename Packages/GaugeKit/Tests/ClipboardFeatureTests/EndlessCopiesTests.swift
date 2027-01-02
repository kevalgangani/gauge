import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// What becomes of a paste or copy while another app copies something all the time: it ends soon, nothing is written
/// over a copy that wasn't saved, and the user learns of it.
@MainActor
@Suite(.serialized) struct EndlessCopiesTests {
    enum Place: CaseIterable { case queue, panel }

    /// How long files take to be found: not at all, one look, or five.
    enum Kind: CaseIterable { case text, quickFiles, slowFiles }

    /// An app that copies, until a minute has passed. Nothing may take that long.
    @MainActor private final class Copier {
        static let most: Duration = .seconds(60)
        let harness: QueueHarness
        let disks = MadeUpDisks()
        let began: ContinuousClock.Instant
        /// How long after the start the first one was written.
        private(set) var wrote: Duration?
        private(set) var copies = 0
        private var lookups = 0
        private var steps = 0

        var passed: Duration { began.duration(to: harness.mac.time) }

        init(_ harness: QueueHarness, _ kind: Kind, every period: Int, until end: Duration = most) {
            self.harness = harness
            let mac = harness.mac
            began = mac.time
            harness.queue.files.find = disks.find
            harness.panel.model.files.find = disks.find
            mac.passesDiskTime = true
            var next = began
            mac.afterWrite = { [unowned self] in if wrote == nil { wrote = passed } }
            mac.whileWaiting = { [unowned self] duration in
                while next <= mac.time, passed < end {
                    next += .milliseconds(period)
                    copies += 1
                    mac.copy("new \(copies)")
                }
                guard duration == FileLookup.step else { return }
                steps += 1
                if kind == .slowFiles, steps % 5 != 0 { return }
                _ = await waitUntil(timeout: .seconds(1)) { self.disks.searches > self.lookups }
                lookups = disks.searches
                disks.allow(1, on: MadeUpDisks.share)
                _ = await waitUntil(timeout: .seconds(1)) {
                    harness.queue.files.isIdle && harness.panel.model.files.isIdle
                }
            }
            // It goes on already at the press.
            mac.copy("new")
        }

        func stop() { disks.letGo() }
    }

    private func item(_ kind: Kind) -> Copied { kind == .text ? Clips.text("a") : MadeUpDisks.item(1) }

    /// Runs `body` with an item in the queue or in the open panel.
    private func run(
        _ kind: Kind, in place: Place, every period: Int, until end: Duration = Copier.most,
        _ body: @MainActor (QueueHarness, Copier, Int64) async throws -> Void
    ) async throws {
        try await QueueHarness.run { harness in
            let id = try await harness.store.store.save(item(kind)).id
            // Each opening looks for files too, and can find out only in the middle of a paste that they aren't here.
            harness.panel.model.files.find = { content, _ in content.forms.map { _ in URL(filePath: "/") } }
            if place == .queue { try await harness.add(item(kind)) } else { await harness.panel.open() }
            let copier = Copier(harness, kind, every: period, until: end)
            defer { copier.stop() }
            try await body(harness, copier, id)
        }
    }

    private func paste(_ id: Int64, in place: Place, _ harness: QueueHarness) async {
        switch place {
        case .queue: await harness.queue.pasteNext()
        case .panel: await harness.panel.model.perform(.paste, on: [id])
        }
    }

    /// Whichever way it ends: what is written comes after a copy that was saved, and otherwise the user is told.
    @Test(arguments: Kind.allCases, [50, 90, 150, 250, 400, 1_000])
    func aPasteEndsSoon(_ kind: Kind, every period: Int) async throws {
        for place in Place.allCases {
            try await run(kind, in: place, every: period) { harness, copier, id in
                await paste(id, in: place, harness)
                let what: Comment =
                    "\(place): \(copier.passed), \(harness.notices), written \(harness.mac.written.count)"
                #expect(copier.passed <= .milliseconds(1_250), what)
                let isPasted = harness.presses == 1
                #expect(harness.notices == (isPasted ? [] : [.notPasted]), what)
                #expect(harness.mac.written.count == (isPasted ? 1 : 0), what)
                #expect(!harness.panel.requests.saysItLooks, what)
                // No copy is old enough to be read.
                if period < 100 { #expect(!isPasted, what) }
                if period >= 400, kind != .slowFiles { #expect(isPasted, what) }
                if kind == .slowFiles { #expect(!isPasted, what) }
                if place == .queue { #expect(harness.queue.entries.isEmpty == isPasted, what) }
                await harness.panel.recorder.flush()
                let saved = try await harness.store.list().filter { $0.hasPrefix("new") }
                if isPasted { #expect(!saved.isEmpty, what) }
            }
        }
    }

    /// Without Accessibility it would only be copied, which replaces a copy as well.
    @Test(arguments: Place.allCases) func whatIsOnlyCopiedEndsSoonToo(in place: Place) async throws {
        try await run(.text, in: place, every: 50) { harness, copier, id in
            harness.mac.hasAccessibility = false
            await paste(id, in: place, harness)
            #expect(copier.passed <= .milliseconds(1_250))
            #expect(harness.mac.written.isEmpty && harness.notices == [.notPasted])
        }
    }

    /// What was chosen to be copied in the panel.
    @Test(arguments: Kind.allCases) func aCopyEndsSoon(_ kind: Kind) async throws {
        try await run(kind, in: .panel, every: 50) { harness, copier, id in
            await harness.panel.model.perform(.copy, on: [id])
            #expect(copier.passed <= .milliseconds(1_250))
            #expect(harness.mac.written.isEmpty && harness.notices == [.failed])
        }
    }

    /// A picture is read for so long that the user is told, and copies never stop. Whichever way it fails, that is said
    /// once.
    @Test(arguments: [50, 150, nil], [true, false])
    func theEndOfALongReadingIsSaidOnce(every period: Int?, isClosed: Bool) async throws {
        try await QueueHarness.run { harness in
            let (model, mac, requests) = (harness.panel.model, harness.mac, harness.panel.requests)
            let id = try await harness.store.store.save(StoreHarness.picture()).id
            await harness.panel.open()
            var copier: Copier?
            model.readImage = { _ in
                _ = await waitUntil { requests.saysItLooks }
                if isClosed { model.didClose() }
                // Without an app that copies, the clipboard takes nothing.
                if let period { copier = Copier(harness, .text, every: period) } else { mac.takesItems = false }
                return "words"
            }
            defer { copier?.stop() }
            await model.perform(.copyImageText, on: [id])
            #expect(mac.written.isEmpty && harness.notices == [.failed] && !requests.saysItLooks)
            #expect(copier?.passed ?? .zero <= .milliseconds(1_250))
        }
    }

    /// An empty one comes from a phone while others were copied for a while. It is saved if it is filled in the time
    /// that is left for all of them. Otherwise nothing takes its place on the clipboard.
    @Test(arguments: Place.allCases, [100, nil]) func aPhonesCopyAfterOthersIsNotLost(
        in place: Place, filledAfter time: Int?
    ) async throws {
        try await run(.text, in: place, every: 50, until: .milliseconds(300)) { harness, copier, id in
            let (mac, copying) = (harness.mac, harness.mac.whileWaiting)
            var came: ContinuousClock.Instant?
            mac.whileWaiting = { duration in
                await copying(duration)
                guard copier.passed >= .milliseconds(300) else { return }
                if came == nil { mac.copy(.nothing) }
                let since = came ?? mac.time
                came = since
                if let time, since.duration(to: mac.time) >= .milliseconds(time) { mac.fill("phone") }
            }
            await paste(id, in: place, harness)
            #expect(copier.passed <= .milliseconds(1_250))
            #expect(harness.presses == (time == nil ? 0 : 1) && mac.written.count == harness.presses)
            #expect(harness.notices == (time == nil ? [.notPasted] : []))
            await harness.panel.recorder.flush()
            let saved = try await harness.store.list()
            #expect(saved.contains("phone") == (time != nil))
        }
    }

    /// The rest stays, with a word, in the queue and in the panel.
    @Test(arguments: Place.allCases) func theRestOfSeveralIsKept(in place: Place) async throws {
        try await QueueHarness.run { harness in
            let (text, picture) = (Clips.text("a"), StoreHarness.picture())
            let ids = [
                try await harness.store.store.save(picture).id, try await harness.store.store.save(text).id,
            ]
            var copier: Copier?
            harness.mac.onPress = { copier = copier ?? Copier(harness, .text, every: 50) }
            if place == .queue {
                try await harness.add(text, picture)
                await harness.queue.pasteAll()
                #expect(harness.queue.entries.map(\.clip.kind) == [.image])
            } else {
                await harness.panel.open()
                await harness.panel.model.perform(.paste, on: ids)
                #expect(harness.panel.model.selection.count == 1)
            }
            #expect(harness.mac.written.count == 1 && harness.notices == [.restNotPasted])
            #expect(try #require(copier).passed <= .milliseconds(1_250))
        }
    }

    /// All that is pressed meanwhile was meant for the same, and begins nothing later.
    @Test func thoseInLineEndWithIt() async throws {
        try await run(.text, in: .queue, every: 50) { harness, copier, _ in
            try await harness.add(Clips.text("b"))
            harness.queue.press()
            await harness.queue.pasteNext()
            #expect(copier.passed <= .milliseconds(1_250))
            #expect(harness.mac.written.isEmpty && harness.queue.entries.count == 2)
            #expect(harness.notices == [.notPasted])
        }
    }

    /// Once the copying is over, the next press pastes.
    @Test(arguments: Kind.allCases) func theNextPressWorks(_ kind: Kind) async throws {
        try await run(kind, in: .queue, every: 50, until: .seconds(2)) { harness, _, _ in
            await harness.queue.pasteNext()
            #expect(harness.mac.written.isEmpty)
            await harness.mac.mac.sleep(.seconds(3))
            await harness.queue.pasteNext()
            #expect(harness.presses == 1 && harness.queue.entries.isEmpty)
        }
    }

    /// The time in which keys are held isn't counted.
    @Test(arguments: [Kind.text, .quickFiles]) func heldKeysTakeNoTime(_ kind: Kind) async throws {
        try await run(kind, in: .queue, every: 1_000) { harness, _, _ in
            let (mac, copying) = (harness.mac, harness.mac.whileWaiting)
            let began = mac.time
            mac.keysAreDown = true
            mac.whileWaiting = { duration in
                await copying(duration)
                if began.duration(to: mac.time) >= .seconds(5) { mac.keysAreDown = false }
            }
            await harness.queue.pasteNext()
            #expect(harness.presses == 1 && harness.notices.isEmpty && harness.panel.requests.searches == 0)
        }
    }

    /// Each part of a mix can have a copy to wait for, as with an app that writes all that is copied anew.
    @Test func aLongMixWithARewriterIsPasted() async throws {
        try await QueueHarness.run { harness in
            for number in 1...12 {
                let isPicture = number.isMultiple(of: 2)
                try await harness.add(isPicture ? StoreHarness.picture(UInt8(number)) : Clips.text("\(number)"))
            }
            harness.mac.onPress = { harness.mac.rewrite() }
            await harness.queue.pasteAll()
            #expect(harness.presses == 12 && harness.queue.entries.isEmpty && harness.notices.isEmpty)
        }
    }

    /// From a phone: the clipboard has changed, and its content comes late or never.
    @Test(arguments: [200, 400, nil], [Kind.text, .quickFiles])
    func anEmptyCopyIsWaitedForAsBefore(filledAfter time: Int?, _ kind: Kind) async throws {
        for place in Place.allCases {
            try await QueueHarness.run { harness in
                let id = try await harness.store.store.save(item(kind)).id
                if place == .queue { try await harness.add(item(kind)) } else { await harness.panel.open() }
                let mac = harness.mac
                let files: @Sendable (Copied, FileWatch) async -> [URL?] = { content, _ in
                    content.forms.map { _ in URL(filePath: "/made-up") }
                }
                (harness.queue.files.find, harness.panel.model.files.find) = (files, files)
                let began = mac.time
                mac.whileWaiting = { _ in
                    if let time, began.duration(to: mac.time) >= .milliseconds(time) { mac.fill("phone") }
                }
                mac.copy(.nothing)
                await paste(id, in: place, harness)
                #expect(harness.presses == 1 && harness.notices.isEmpty && harness.panel.requests.searches == 0)
                await harness.panel.recorder.flush()
                #expect(try await harness.store.list().contains("phone") == (time != nil))
            }
        }
    }

    /// It deletes what there is, whatever is being copied.
    @Test func theHistoryIsClearedAllTheSame() async throws {
        try await run(.text, in: .queue, every: 50) { harness, copier, _ in
            let pasting = harness.queue.press()
            try await harness.panel.recorder.clearHistory()
            await pasting.value
            #expect(try await !harness.store.list().contains("a"))
            #expect(copier.passed <= .milliseconds(1_250))
        }
    }

    /// Otherwise a test of something endless would run until somebody ends it.
    @Test func madeUpTimeHasALimit() async {
        let mac = MadeUpMac()
        await withKnownIssue { for _ in 0..<MadeUpMac.mostWaits { await mac.mac.sleep(.milliseconds(1)) } }
    }
}

/// What becomes of it when Gauge is quit meanwhile.
extension EndlessCopiesTests {
    enum Quit: CaseIterable { case whileCopyIsYoung, whileKeysAreHeld }

    /// Gauge is quit right after a copy and a press. Nobody will save that copy any more, so it stays where it is.
    @Test(arguments: Quit.allCases, [PanelAction.paste, .copy])
    func quittingReplacesNoCopy(_ quit: Quit, _ action: PanelAction) async throws {
        try await QueueHarness.run { harness in
            let (mac, recorder) = (harness.mac, harness.panel.recorder)
            let id = try await harness.store.store.save(Clips.text("a")).id
            await harness.panel.open()
            var (waits, passed) = (0, Duration.zero)
            if quit == .whileCopyIsYoung { mac.copy("new") }
            mac.keysAreDown = quit == .whileKeysAreHeld && action == .paste
            mac.whileWaiting = { _ in
                waits += 1
                guard waits == 1 else { return }
                if quit == .whileKeysAreHeld { mac.copy("new") }
                mac.keysAreDown = false
                // It waits for no paste, or this would never end.
                let began = mac.time
                await recorder.flush()
                passed = began.duration(to: mac.time)
            }
            // Something has to be waited for.
            if quit == .whileKeysAreHeld, action == .copy { mac.copy("older") }
            await harness.panel.model.perform(action, on: [id])
            #expect(waits >= 1 && mac.written.isEmpty && passed == .zero)
            #expect(try await !harness.store.list().contains("new"))
        }
    }
}
