import Carbon.HIToolbox
import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Two actions that put something on the clipboard: the one begun last is there in the end, whichever is done first.
extension PanelActionTests {
    /// A file item whose files aren't found before `hang` ends, and then texts, in a panel that is open.
    private func withSlowFile(
        _ texts: String..., body: @escaping @MainActor (Harness, Hang) async throws -> Void
    ) async throws {
        try await Harness.run { harness async throws in
            try await Clips.withFiles(["slow.txt"]) { files in
                let hang = Hang()
                harness.model.files.find = { content, _ in await hang.wait(for: content) }
                _ = try await harness.store.store.save(Clips.files(files))
                for text in texts { try await harness.store.save(text) }
                await harness.open()
                #expect(await waitUntil { hang.count == 1 })
                try await body(harness, hang)
                hang.letGo()
            }
        }
    }

    /// Two pictures whose texts are "1" and "2", and a text. The one with a number in `slow` is read only after the
    /// returned gate opens.
    private func savePictures(in harness: Harness, slow: String) async throws -> (ids: [Int64], gate: Gate) {
        let gate = Gate()
        let ids = [
            try await harness.store.store.save(StoreHarness.picture(1)).id,
            try await harness.store.store.save(StoreHarness.picture(2)).id,
        ]
        harness.model.readImage = { id in
            let text = id == ids[0] ? "1" : "2"
            if text == slow { await gate.wait() }
            return text
        }
        try await harness.open(with: "text")
        return (ids, gate)
    }

    @Test func theSecondOfTwoCopiesWins() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "a", "b")
            let (first, second) = ([try harness.id("a")], [try harness.id("b")])
            let busy = await harness.keepStoreBusy()
            let copies = [first, second].map { ids in Task { await model.perform(.copy, on: ids) } }
            try await Task.sleep(for: .milliseconds(30))
            harness.store.letGo()
            try await busy.value
            for copy in copies { await copy.value }
            #expect(harness.written.last == "b")
        }
    }

    @Test func aCopyThatIsDoneLateIsDropped() async throws {
        try await withSlowFile("b") { harness, hang in
            let model = harness.model
            let files = try #require(model.clips.first { $0.kind == .files }).id
            let slow = Task { await model.perform(.copy, on: [files]) }
            #expect(await waitUntil { hang.count == 2 })
            await model.perform(.copy, on: [try harness.id("b")])
            hang.letGo()
            await slow.value
            #expect(harness.written == ["b"])
        }
    }

    @Test(arguments: ["1", "2"]) func theSecondOfTwoPictureTextsWins(slow: String) async throws {
        try await Harness.run { harness async throws in
            let (ids, gate) = try await savePictures(in: harness, slow: slow)
            var copies: [Task<Void, Never>] = []
            for id in ids {
                copies.append(Task { await harness.model.perform(.copyImageText, on: [id]) })
                if slow == (id == ids[0] ? "1" : "2") { #expect(await waitUntil { gate.waiting == 1 }) }
            }
            // The quick one.
            await copies[slow == "1" ? 1 : 0].value
            gate.open()
            for copy in copies { await copy.value }
            #expect(harness.written == (slow == "1" ? ["2"] : ["1", "2"]))
        }
    }

    @Test(arguments: [false, true]) func aCopyAndAPictureTextTakeTurns(textIsFirst: Bool) async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let (ids, gate) = try await savePictures(in: harness, slow: "1")
            let text = [try harness.id("text")]
            if textIsFirst { await model.perform(.copy, on: text) }
            let reading = Task { await model.perform(.copyImageText, on: [ids[0]]) }
            #expect(await waitUntil { gate.waiting == 1 })
            if !textIsFirst { await model.perform(.copy, on: text) }
            gate.open()
            await reading.value
            #expect(harness.written == (textIsFirst ? ["text", "1"] : ["text"]))
        }
    }

    /// Gauge's own copy in between hides no other.
    @Test(arguments: [false, true]) func whatAnotherAppCopiedInBetweenStays(copies: Bool) async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            let (ids, gate) = try await savePictures(in: harness, slow: "2")
            let early = Gate()
            let read = model.readImage
            model.readImage = { id in
                if id == ids[0] { await early.wait() }
                return await read(id)
            }
            let first = Task { await model.perform(.copyImageText, on: [ids[0]]) }
            #expect(await waitUntil { early.waiting == 1 })
            let second = Task { await model.perform(.copyImageText, on: [ids[1]]) }
            #expect(await waitUntil { gate.waiting == 1 })
            early.open()
            await first.value
            if copies { harness.mac.copy("another app's") }
            gate.open()
            await second.value
            #expect(harness.written == (copies ? ["1"] : ["1", "2"]))
        }
    }

    @Test func aCopyIsDroppedOnceSomethingWasPasted() async throws {
        try await withSlowFile("b") { harness, hang in
            let model = harness.model
            let files = try #require(model.clips.first { $0.kind == .files }).id
            let slow = Task { await model.perform(.copy, on: [files]) }
            #expect(await waitUntil { hang.count == 2 })
            await model.perform(.paste, on: [try harness.id("b")])
            #expect(harness.mac.log.last == "press")
            hang.letGo()
            await slow.value
            #expect(harness.written == ["b"])
        }
    }

    @Test func aPasteIsDroppedOnceSomethingWasCopied() async throws {
        try await withSlowFile("b") { harness, hang in
            let model = harness.model
            let files = try #require(model.clips.first { $0.kind == .files }).id
            let slow = Task { await model.perform(.paste, on: [files]) }
            #expect(await waitUntil { hang.count == 2 })
            await model.perform(.copy, on: [try harness.id("b")])
            hang.letGo()
            await slow.value
            #expect(harness.written == ["b"] && harness.mac.log == ["write"] && model.isOpen)
        }
    }

    /// It put nothing on the clipboard.
    @Test func aPasteOfNothingDropsNoCopy() async throws {
        try await Harness.run { harness async throws in
            let (ids, gate) = try await savePictures(in: harness, slow: "1")
            let reading = Task { await harness.model.perform(.copyImageText, on: [ids[0]]) }
            #expect(await waitUntil { gate.waiting == 1 })
            harness.mac.hasAccessibility = false
            harness.model.selectAll()
            await harness.model.perform(.paste)
            #expect(harness.requests.notices == [.needsAccessibility])
            gate.open()
            await reading.value
            #expect(harness.written == ["1"])
        }
    }

    /// The clipboard is emptied before it refuses what is written.
    @Test func aCopyThatFailsDropsNoOther() async throws {
        try await Harness.run { harness async throws in
            let (ids, gate) = try await savePictures(in: harness, slow: "1")
            let reading = Task { await harness.model.perform(.copyImageText, on: [ids[0]]) }
            #expect(await waitUntil { gate.waiting == 1 })
            harness.mac.takesItems = false
            await harness.model.perform(.copy, on: [try harness.id("text")])
            harness.mac.takesItems = true
            gate.open()
            await reading.value
            #expect(harness.written == ["1"])
        }
    }

    /// The user asked for the paste, so it goes ahead.
    @Test(arguments: [false, true]) func anotherAppsCopyStopsNoPaste(isMix: Bool) async throws {
        try await withSlowFile("b") { harness, hang in
            let model = harness.model
            let files = try #require(model.clips.first { $0.kind == .files }).id
            let ids = isMix ? [try harness.id("b"), files] : [files]
            let pasting = Task { await model.perform(.paste, on: ids) }
            #expect(await waitUntil { hang.count == 2 })
            harness.mac.copy("another app's")
            hang.letGo()
            await pasting.value
            #expect(harness.mac.log.filter { $0 == "press" }.count == ids.count)
            #expect(harness.mac.written.map(\.urls.count) == (isMix ? [0, 1] : [1]))
            #expect(!model.isOpen && harness.requests.notices.isEmpty)
        }
    }

    /// ⌘2 is the older of the two, however long it waits for the results.
    @Test func aCopyAfterAQuickPasteWins() async throws {
        try await Harness.run { harness async throws in
            let model = harness.model
            try await harness.open(with: "pear 1", "pear 2", "other")
            let busy = await harness.keepStoreBusy()
            model.search = "pear"
            let pasting = Task { await model.quickPaste(2) }
            try await Task.sleep(for: .milliseconds(30))
            let copying = model.press(.copy)
            try await Task.sleep(for: .milliseconds(30))
            #expect(model.awaitsSelection)
            harness.store.letGo()
            try await busy.value
            await pasting.value
            await copying.value
            // Either may be done first. A paste would end with "press".
            #expect(harness.mac.log.last { $0 != "released" } == "write")
        }
    }

    /// A key takes its turn when it is pressed, not when its work begins: what comes right after it wins.
    @Test(arguments: [false, true]) func aCopyRightAfterAKeyThatPastesWins(_ isQuickPaste: Bool) async throws {
        try await WindowHarness.run { window async throws in
            let (model, harness) = (window.model, window.harness)
            try await window.open(with: "pear 1", "pear 2")
            let id = try harness.id("pear 1")
            let busy = await harness.keepStoreBusy()
            if isQuickPaste {
                #expect(try window.press("2", kVK_ANSI_2, .command))
            } else {
                try window.press("\r", kVK_Return)
            }
            let release = Task {
                try await Task.sleep(for: .milliseconds(50))
                harness.store.letGo()
            }
            // This takes its turn before anything else can run on the main thread.
            await model.perform(.copy, on: [id])
            try await release.value
            try await busy.value
            try await Task.sleep(for: .milliseconds(100))
            #expect(harness.mac.log.last { $0 != "released" } == "write")
        }
    }

    @Test func aPasteThatFailsDropsNoCopy() async throws {
        try await Harness.run { harness async throws in
            let (ids, gate) = try await savePictures(in: harness, slow: "1")
            let reading = Task { await harness.model.perform(.copyImageText, on: [ids[0]]) }
            #expect(await waitUntil { gate.waiting == 1 })
            harness.mac.takesItems = false
            await harness.model.perform(.paste, on: [try harness.id("text")])
            #expect(harness.requests.notices == [.failed])
            harness.mac.takesItems = true
            gate.open()
            await reading.value
            #expect(harness.written == ["1"])
        }
    }
}
