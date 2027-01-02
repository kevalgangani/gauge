import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what holds a press up and for how long: keys that are held, files that don't come, and other actions.
extension PasteQueueTests {
    // MARK: Held keys

    /// Presses Paste Next, and again after each of `taps`, and lets go of the keys after `release`, all in seconds.
    private func tap(_ harness: Harness, at taps: [Double], release: Double?) async {
        let (mac, began) = (harness.mac, harness.mac.time)
        mac.keysAreDown = true
        var left = taps
        mac.whileWaiting = { _ in
            let passed = began.duration(to: mac.time)
            while let next = left.first, passed >= .seconds(next) {
                left.removeFirst()
                harness.queue.press()
            }
            if let release, passed >= .seconds(release) { mac.keysAreDown = false }
        }
        await harness.queue.pasteNext()
        mac.whileWaiting = { _ in }
    }

    @Test func allTapsPasteOnceTheKeysAreReleased() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b", "c", "d", "e", "f")
            let began = harness.mac.time
            var times: [Duration] = []
            harness.mac.onPress = { times.append(began.duration(to: harness.mac.time)) }
            await tap(harness, at: [0.4, 0.8, 1.2, 1.6], release: 1.8)
            #expect(harness.written == ["a", "b", "c", "d", "e"] && harness.texts == ["f"])
            #expect(times == [1_800, 2_100, 2_400, 2_700, 3_000].map { .milliseconds($0) })
            #expect(harness.notices.isEmpty)
        }
    }

    @Test func keysHeldForTooLongChangeNothing() async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a", "b")
            let began = harness.mac.time
            await tap(harness, at: [5], release: nil)
            // 10 s after the last press.
            #expect(began.duration(to: harness.mac.time) == .seconds(15))
            #expect(harness.log.isEmpty && harness.notices.isEmpty && harness.texts == ["a", "b"])
            harness.mac.keysAreDown = false
            await harness.queue.pasteNext()
            #expect(harness.written == ["a"])
        }
    }

    /// The keys are held again right after the first item.
    @Test(arguments: [3.0, nil]) func aMixWaitsForTheKeysToo(release: Double?) async throws {
        try await Harness.run { harness async throws in
            try await harness.add(Clips.text("a"), StoreHarness.picture(), Clips.text("b"))
            let (mac, began) = (harness.mac, harness.mac.time)
            mac.onPress = { if harness.presses == 0 { mac.keysAreDown = true } }
            mac.whileWaiting = { _ in
                if let release, began.duration(to: mac.time) >= .seconds(release) { mac.keysAreDown = false }
            }
            await harness.queue.pasteAll()
            #expect(harness.presses == (release == nil ? 1 : 3) && harness.notices.isEmpty)
            #expect(harness.queue.entries.count == (release == nil ? 2 : 0))
        }
    }

    /// Nothing of it is wanted any more, so nothing is written or said.
    @Test(arguments: [true, false]) func clearingEndsTheWait(isClearing: Bool) async throws {
        try await Harness.run { harness async throws in
            await harness.line(up: "a")
            harness.mac.keysAreDown = true
            harness.mac.whileWaiting = { _ in
                if isClearing { harness.queue.clear() } else { harness.tool.isEnabled = false }
                harness.mac.hasAccessibility = false
            }
            await harness.queue.pasteNext()
            #expect(harness.log.isEmpty && harness.notices.isEmpty)
        }
    }

    // MARK: Files

    private func addFiles(_ harness: Harness, _ names: String...) async throws {
        for name in names {
            try await harness.add(try await Clips.withFiles([name]) { try Clips.files($0) })
        }
    }

    /// The disk they are on may come back.
    @Test func filesThatAreGoneAreMarkedAndPassedOver() async throws {
        try await Harness.run { harness async throws in
            let queue = harness.queue
            try await addFiles(harness, "a.txt", "b.txt")
            try await harness.add(Clips.text("c"), Clips.text("d"))
            let gone = Set(queue.entries.prefix(2).map(\.id))
            await queue.pasteNext()
            #expect(harness.written == ["c"] && harness.texts == ["a.txt", "b.txt", "d"])
            #expect(queue.missing == gone && harness.notices == [.filesGone])
            // The rows say it by now.
            await queue.pasteAll()
            #expect(harness.written == ["c", "d"] && harness.texts == ["a.txt", "b.txt"])
            #expect(harness.notices == [.filesGone])
            // Or it would look as if the keys did nothing.
            await queue.pasteNext()
            #expect(harness.notices == [.filesGone, .filesGone] && harness.presses == 2)
            queue.remove(try harness.entry(0).id)
            #expect(queue.missing.count == 1)
        }
    }

    @Test func filesThatComeBackArePasted() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                try await harness.add(try Clips.files(files), Clips.text("b"))
                harness.queue.files.find = { _, _ in [] }
                await harness.queue.pasteNext()
                #expect(harness.texts == ["a.txt"] && harness.queue.missing.count == 1)
                harness.queue.files.find = { await $0.foundFiles(telling: $1) }
                await harness.queue.pasteNext()
                #expect(harness.mac.written.last?.urls.count == 1)
                #expect(harness.queue.entries.isEmpty && harness.queue.missing.isEmpty)
            }
        }
    }

    /// Files that are gone aren't pasted with the rest, so they are no reason against it.
    @Test func whatIsMarkedKeepsPasteAllFromNothing() async throws {
        try await Harness.run { harness async throws in
            harness.mac.hasAccessibility = false
            harness.queue.isOpen = true
            try await addFiles(harness, "a.txt")
            try await harness.add(Clips.text("b"), Clips.text("c"))
            #expect(harness.queue.refusal == .needsAccessibility)
            await harness.queue.pasteNext()
            #expect(harness.queue.refusal == nil && harness.queue.missing.count == 1)
        }
    }

    @Test(arguments: [false, true]) func aDiskThatDoesNotAnswerIsWaitedForOnce(all: Bool) async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                let (queue, hang) = (harness.queue, Hang())
                // Also when the code waits for it for good.
                let rescue = Task {
                    try? await Task.sleep(for: .seconds(60))
                    hang.letGo()
                }
                defer { rescue.cancel() }
                try await harness.add(try Clips.files(files), Clips.text("b"), Clips.text("c"), Clips.text("d"))
                queue.files.find = { content, _ in await hang.wait(for: content) }
                harness.mac.passesDiskTime = true
                queue.press(all: all)
                // In line behind it, it would paste what comes after those files.
                await queue.press().value
                #expect(harness.written == (all ? ["b\nc\nd"] : []))
                #expect(queue.silent.count == 1 && queue.missing.isEmpty && harness.texts.first == "a.txt")
                #expect(harness.notices == (all ? [.filesLeftOut, .diskIsSilent] : [.diskIsSilent]))
                // Each time, and at once.
                await queue.pasteNext()
                #expect(harness.notices.last == .diskIsSilent && harness.notices.count == (all ? 3 : 2))
                #expect(harness.texts.first == "a.txt" && harness.mac.written.count == (all ? 1 : 0))
                #expect(harness.mac.waits.filter { $0 == FileLookup.step }.count == 8 && hang.count == 1)
                hang.letGo()
                #expect(await waitUntil { queue.silent.isEmpty })
                queue.files.find = { await $0.foundFiles(telling: $1) }
                harness.mac.passesDiskTime = false
                await queue.pasteNext()
                #expect(harness.mac.written.last?.urls.count == 1)
            }
        }
    }

    /// It answers long after the row is gone.
    @Test func clearingEndsTheWaitForADisk() async throws {
        try await Harness.run { harness async throws in
            let hang = Hang()
            let rescue = Task {
                try? await Task.sleep(for: .seconds(60))
                hang.letGo()
            }
            defer { rescue.cancel() }
            try await addFiles(harness, "a.txt")
            harness.queue.files.find = { content, _ in await hang.wait(for: content) }
            let pasting = harness.queue.press()
            #expect(await waitUntil { hang.count == 1 })
            harness.queue.clear()
            await pasting.value
            #expect(!rescue.isCancelled && harness.notices.isEmpty)
            hang.letGo()
            try await Task.sleep(for: .milliseconds(20))
            #expect(harness.queue.missing.isEmpty && harness.notices.isEmpty && harness.log.isEmpty)
        }
    }

    // MARK: Other actions

    /// A press that comes too late is for nothing, and the one after it isn't.
    @Test func aLatePressEndsNoLaterOne() async throws {
        try await Harness.run { harness async throws in
            try await harness.panel.open(with: "a", "b")
            let id = try harness.panel.id("b")
            try await Clips.withFiles(["x.txt"]) { files in
                try await harness.add(try Clips.files(files))
                let gate = Gate()
                harness.queue.files.find = { content, _ in
                    await gate.wait()
                    return await content.foundFiles()
                }
                harness.queue.press()
                #expect(await waitUntil { gate.waiting == 1 })
                await harness.panel.model.perform(.copy, on: [id])
                let second = harness.queue.press()
                gate.open()
                await second.value
                #expect(harness.mac.written.map(\.urls.count) == [0, 1] && harness.presses == 1)
                #expect(harness.queue.entries.isEmpty)
            }
        }
    }

    /// Closing the panel for the older one would end the newer one.
    @Test func anOlderPressGivesWayToAPasteInThePanel() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["panel.txt", "queue.txt"]) { files in
                let (model, hang, gate) = (harness.panel.model, Hang(), Gate())
                model.files.find = { content, _ in await hang.wait(for: content) }
                let clip = try await harness.store.store.save(Clips.files([files[0]]))
                try await harness.add(try Clips.files([files[1]]))
                harness.queue.files.find = { content, _ in
                    await gate.wait()
                    return await content.foundFiles()
                }
                await harness.panel.open()
                let older = harness.queue.press()
                #expect(await waitUntil { gate.waiting == 1 })
                let looked = hang.count
                let newer = Task { await model.perform(.paste, on: [clip.id]) }
                #expect(await waitUntil { hang.count > looked })
                gate.open()
                await older.value
                #expect(model.isOpen && harness.log.isEmpty && harness.queue.entries.count == 1)
                hang.letGo()
                await newer.value
                #expect(harness.presses == 1 && harness.mac.written.count == 1)
                #expect(harness.mac.written.first?.urls.first?.lastPathComponent == "panel.txt")
            }
        }
    }

    @Test func whatIsEditedMeanwhileIsPastedAsItIsNow() async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["a.txt"]) { files in
                try await harness.add(Clips.text("old"), try Clips.files(files))
                let gate = Gate()
                harness.queue.files.find = { content, _ in
                    await gate.wait()
                    return await content.foundFiles()
                }
                let pasting = harness.queue.press(all: true)
                #expect(await waitUntil { gate.waiting == 1 })
                _ = try await harness.store.store.replaceText(harness.entry(0).clip.id, with: "new")
                #expect(await waitUntil { harness.texts.first == "new" })
                gate.open()
                await pasting.value
                #expect(harness.written.first == "new" && harness.queue.entries.isEmpty)
            }
        }
    }
}
