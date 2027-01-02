import AppKit
import Foundation
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import CopyTextFeature

/// Pins what the shortcut does from the selection to the clipboard, on a made-up Mac.
@MainActor
@Suite struct CopyTextTests {
    @MainActor private final class MadeUpMac {
        var isAllowed = true
        var canCopyPicture = true
        var area: URL? = URL(filePath: "/made-up/area.png")
        var found: ReadText? = ReadText(lines: [.init(text: "Hello", frame: .zero)])
        var log: [String] = []
        var prepared: [[MixedScript]] = []
        var scripts: [MixedScript] = []
        var notices: [CopyTextNotice] = []
        var reading: AsyncStream<Void>?

        func mac() -> CopyText.Mac {
            CopyText.Mac(
                mayTakePictures: { self.isAllowed }, askForPermission: { self.log.append("ask") },
                chooseArea: {
                    self.log.append("choose")
                    return self.area
                },
                read: { _, scripts in
                    self.scripts = scripts
                    if let reading = self.reading { for await _ in reading {} }
                    guard let found = self.found else { throw CancellationError() }
                    return found
                },
                prepare: { self.prepared.append($0) },
                takePicture: { kind in
                    self.log.append("take \(kind)")
                    return self.area
                },
                copyPicture: { _ in
                    self.log.append("copy picture")
                    return self.canCopyPicture
                },
                discard: { _ in self.log.append("discard") },
                copy: { self.log.append("copy \($0)") },
                show: { self.notices.append($0) }, hide: { self.log.append("hide") })
        }
    }

    private let mac = MadeUpMac()
    private let defaults = TestDefaults().defaults

    private func tool(isEnabled: Bool = true) -> CopyText {
        let tool = CopyText(settings: CopyTextSettings(defaults: defaults), mac: mac.mac())
        tool.isEnabled = isEnabled
        return tool
    }

    @Test func theTextOfTheAreaIsCopiedAndThePictureDeleted() async {
        await tool().run()
        #expect(mac.log == ["choose", "copy Hello", "discard"])
        #expect(mac.notices == [.copied("Hello")])
    }

    /// Whoever keeps what is copied can say where it came from.
    @Test func whatItCopiesSaysItIsFromGauge() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let source = NSPasteboard.PasteboardType("org.nspasteboard.source")
        CopyText.copy("Hello", to: board, from: "com.example.gauge")
        #expect(board.string(forType: .string) == "Hello")
        #expect(board.string(forType: source) == "com.example.gauge")

        let picture = FileManager.default.temporaryDirectory.appending(path: "gauge-\(UUID().uuidString).png")
        try Data([1]).write(to: picture)
        defer { try? FileManager.default.removeItem(at: picture) }
        #expect(Screenshot.copy(picture, to: board, from: "com.example.gauge"))
        #expect(board.data(forType: .png) == Data([1]))
        #expect(board.string(forType: .string) == nil)
        #expect(board.string(forType: source) == "com.example.gauge")

        // Without being told, it is the app that runs.
        CopyText.copy("Hello", to: board)
        #expect(board.string(forType: source) == Bundle.main.bundleIdentifier)
    }

    /// Each time anew: nothing of the last time is in the way.
    @Test func itWorksAsOftenAsOneLikes() async {
        let tool = tool()
        for _ in 1...3 { await tool.run() }
        #expect(mac.log.filter { $0 == "copy Hello" }.count == 3)
        mac.area = nil
        await tool.run()
        mac.area = URL(filePath: "/made-up/area.png")
        await tool.run()
        #expect(mac.log.filter { $0 == "copy Hello" }.count == 4)
    }

    @Test func aCancelledSelectionChangesNothing() async {
        mac.area = nil
        await tool().run()
        #expect(mac.log == ["choose"])
        #expect(mac.notices.isEmpty)
    }

    @Test func withoutTextTheClipboardStaysAsItWas() async {
        mac.found = ReadText()
        await tool().run()
        mac.found = nil
        await tool().run()
        #expect(!mac.log.contains { $0.hasPrefix("copy") })
        #expect(mac.log.filter { $0 == "discard" }.count == 2)
        #expect(mac.notices == [.nothing, .failed])
    }

    @Test func theNoticeCanBeTurnedOff() async {
        let tool = tool()
        tool.settings.showsNotice = false
        await tool.run()
        #expect(mac.log.contains("copy Hello"))
        #expect(mac.notices.isEmpty)
    }

    @Test func withoutThePermissionItAsks() async {
        mac.isAllowed = false
        await tool().run()
        #expect(mac.log == ["ask"])
        #expect(mac.notices == [.needsPermission])
    }

    @Test func offItDoesNothingAndItsShortcutIsFree() async {
        let tool = tool(isEnabled: false)
        await tool.run()
        #expect(mac.log.isEmpty)
        #expect(tool.shortcuts.map { $0.isActive() } == [false])
        tool.isEnabled = true
        #expect(tool.shortcuts.map { $0.isActive() } == [true])
    }

    @Test func pressedTwiceItAsksForOneArea() async {
        let (stream, end) = AsyncStream<Void>.makeStream()
        mac.reading = stream
        let tool = tool()
        let first = Task { await tool.run() }
        #expect(await waitUntil { self.mac.log == ["choose"] })
        await tool.run()
        #expect(mac.log == ["choose"])
        // The user hears that it takes longer.
        #expect(await waitUntil { self.mac.notices == [.reading] })
        end.finish()
        await first.value
        #expect(mac.notices == [.reading, .copied("Hello")])
    }

    /// Nothing else would take its place, so "Reading the text…" would stay long after the text is copied.
    @Test func withTheNoticeOffTheOneAboutReadingGoesOnceTheTextIsCopied() async {
        let (stream, end) = AsyncStream<Void>.makeStream()
        mac.reading = stream
        let tool = tool()
        tool.settings.showsNotice = false
        let run = Task { await tool.run() }
        #expect(await waitUntil { self.mac.notices == [.reading] })
        #expect(!mac.log.contains("hide"))
        end.finish()
        await run.value
        #expect(mac.notices == [.reading])
        #expect(mac.log == ["choose", "copy Hello", "hide", "discard"])
    }

    @Test func itIsOffAtFirstAndKeepsItsSettings() {
        let settings = CopyTextSettings(defaults: defaults)
        #expect(!settings.isEnabled && !settings.joinsLines && settings.showsNotice)
        settings.isEnabled = true
        settings.joinsLines = true
        settings.showsNotice = false
        let again = CopyTextSettings(defaults: defaults)
        #expect(again.isEnabled && again.joinsLines && !again.showsNotice)
    }

    @Test func itLooksForTheChosenScripts() async {
        let tool = tool()
        tool.settings.mixedScripts = [.hindi]
        tool.settings[looksFor: .korean] = true
        tool.settings[looksFor: .hindi] = false
        await tool.run()
        #expect(mac.scripts == [.korean])
        #expect(CopyTextSettings(defaults: defaults).mixedScripts == [.korean])
        // None is a choice too.
        tool.settings[looksFor: .korean] = false
        #expect(CopyTextSettings(defaults: defaults).mixedScripts.isEmpty)
    }

    /// The first text a Mac reads takes long, so that is done while nobody waits.
    @Test func turningItOnPreparesTheReading() async {
        let tool = tool(isEnabled: false)
        tool.isEnabled = true
        #expect(await waitUntil { self.mac.prepared == [tool.settings.mixedScripts] })
        tool.isEnabled = true
        tool.isEnabled = false
        #expect(mac.prepared.count == 1)
    }

    /// macOS has a model of its own for each of these scripts, and prepares it at the first text in it. One
    /// that fails doesn't keep the others from being prepared.
    @Test func everyModelIsPrepared() async {
        var pictures: [String] = []
        var scripts: [MixedScript] = []
        await TextReadingHelper.prepare([.hindi, .thai]) { picture, wanted in
            if wanted.isEmpty { pictures.append(picture) } else { scripts += wanted }
            throw CancellationError()
        }
        #expect(scripts == [.hindi, .thai])
        let words = pictures.compactMap(TextReadingHelper.sampleWord)
        #expect(words.count == 3 && pictures.count == 3)
        for script in [0x41...0x7A, 0x900...0x97F, 0x600...0x6FF] as [ClosedRange<UInt32>] {
            #expect(words.contains { $0.unicodeScalars.allSatisfy { script.contains($0.value) } })
        }
        #expect(TextReadingHelper.sampleWord("/made-up/area.png") == nil)
    }

    /// The same words, and no more of a long text than its beginning.
    @Test func voiceOverSaysTheNotice() throws {
        #expect(CopyTextNotice.copied("\n Gate 12 \nB").spoken.text == "Text copied. Gate 12")
        #expect(CopyTextNotice.nothing.spoken.text == "No text found")
        #expect(CopyTextNotice.reading.spoken.text == "Reading the text… The first time, macOS needs up to a minute.")
        #expect(CopyTextNotice.reading.spoken.waits && !CopyTextNotice.nothing.spoken.waits)
        #expect(CopyTextNotice.copied(String(repeating: "word ", count: 400)).spoken.text.count < 250)
    }

    /// However long the text, the notice has room on the screen.
    @Test func aLongLineIsCut() {
        let notice = CopyTextNotice.copied("\n  " + String(repeating: "word ", count: 400) + "\nsecond")
        let size = NSHostingView(rootView: CopyTextNoticeView(notice: notice)).fittingSize
        #expect(size.width < 400 && size.height < 80)
        #expect(CopyTextNotice.firstLine(of: "\n  First \nSecond") == "First")
    }
}
