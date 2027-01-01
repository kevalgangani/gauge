import AppKit
import GaugeTestSupport
import Testing
import os

@testable import ClipboardFeature

/// Pins what other apps find on the clipboard, on pasteboards of the tests' own.
@MainActor
@Suite struct ClipWritingTests {
    private func write(
        _ forms: [ClipForm], _ urls: [URL] = [], _ body: (NSPasteboard, Int?) throws -> Void
    ) rethrows {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("before", forType: .string)
        try body(board, Mac(board: board).write(forms, urls))
    }

    private let own = ClipForm(type: ClipReader.ownType.rawValue, data: Data())

    @Test func allFormsAreOneItem() throws {
        let forms = [Clips.form(.string, " a\n"), Clips.form(.rtf, "{\\rtf1 a}"), own]
        write(forms) { board, count in
            #expect(count == board.changeCount)
            #expect(board.pasteboardItems?.count == 1)
            #expect(board.string(forType: .string) == " a\n")
            #expect(board.data(forType: .rtf) == Data("{\\rtf1 a}".utf8))
            #expect(board.types?.contains(ClipReader.ownType) == true)
        }
    }

    @Test func eachFileIsAnItem() async throws {
        try await Clips.withFiles(["a b.txt", "ü.txt"]) { files in
            write([own], files) { board, _ in
                let found = board.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
                #expect(found.map(\.lastPathComponent) == ["a b.txt", "ü.txt"])
                #expect(board.string(forType: .string) != "before")
                #expect(board.types?.contains(ClipReader.ownType) == true)
            }
        }
    }

    /// ``Paster`` counts its own by that.
    @Test func eachWriteIsOneChange() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let before = board.changeCount
        #expect(Mac(board: board).write([Clips.form(.string, "a"), own], []) == before + 1)
        #expect(board.changeCount == before + 1)
    }

    /// The recorder leaves alone what came from the history.
    @Test func whatGaugeWroteIsNotSavedAgain() {
        write([Clips.form(.string, "a"), own]) { board, _ in
            #expect(ClipReader().read(board, front: ClipSource(), rules: IgnoreRules()) == .skipped)
        }
    }

    /// Gives its text once it is let go.
    private final class SlowApp: NSObject, NSPasteboardItemDataProvider {
        let gate = DispatchSemaphore(value: 0)
        let isAsked = OSAllocatedUnfairLock(initialState: false)

        func pasteboard(
            _ pasteboard: NSPasteboard?, item: NSPasteboardItem,
            provideDataForType type: NSPasteboard.PasteboardType
        ) {
            isAsked.withLock { $0 = true }
            gate.wait()
            item.setString("late", forType: type)
        }
    }

    @Test func readingAsideGivesTheSame() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("a", forType: .string)
        let (mac, rules) = (Mac(board: board), IgnoreRules())
        let front = ClipSource(name: "Front")
        let result = try #require(await mac.readAside?(front, rules))
        #expect(result == mac.read(front, rules) && result != .nothing)
    }

    /// The main thread stays free, and can write in the meantime.
    @Test func anAppThatDoesNotAnswerHoldsNoWriteUp() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let (app, item) = (SlowApp(), NSPasteboardItem())
        item.setDataProvider(app, forTypes: [.string])
        board.clearContents()
        board.writeObjects([item])
        try await StoreHarness.run { @MainActor harness in
            let settings = ClipboardSettings(defaults: TestDefaults().defaults)
            settings.isEnabled = true
            var mac = Mac(board: board)
            let real = mac.changeCount
            // The recorder passes over what is there when it starts.
            var hasStarted = false
            mac.access = { .allowed }
            mac.changeCount = { hasStarted ? real() : 0 }
            mac.every = { _, _, _ in {} }
            let recorder = Recorder(mac: mac, settings: settings, store: harness.store)
            recorder.apply()
            hasStarted = true
            #expect(recorder.owesCopy)
            // One that surely waits for the app when Gauge writes.
            let reading = Task { await mac.readAside?(ClipSource(), IgnoreRules()) }
            #expect(await waitUntil { app.isAsked.withLock { $0 } })
            await recorder.takeCopy()
            #expect(!recorder.owesCopy)
            #expect(mac.write([Clips.form(.string, "mine")], []) != nil)
            for _ in 0..<5 { app.gate.signal() }
            let late = await reading.value
            #expect(late == .skipped || late == .nothing)
            #expect(board.string(forType: .string) == "mine")
            await recorder.flush()
            await recorder.cleaning?.value
            let saved = try await harness.list()
            #expect(saved.isEmpty)
        }
    }
}
