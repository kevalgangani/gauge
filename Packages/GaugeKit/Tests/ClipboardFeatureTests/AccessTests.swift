import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins that macOS is never made to ask again and again, and how the user is led to allowing it.
@MainActor
@Suite struct AccessTests {
    typealias Harness = RecorderHarness

    private static let looking = MadeUpMac.Ticker(interval: 2, tolerance: 0.4)

    // MARK: Reading

    @Test(arguments: [PasteboardAccess.notAsked, .asks, .denied])
    func withoutAccessNothingIsRead(_ access: PasteboardAccess) async throws {
        try await Harness.run(access: access) { harness async throws in
            let counts = harness.mac.counts
            for text in ["a", "b"] { await harness.copy(text) }
            #expect(harness.mac.reads.isEmpty)
            #expect(harness.mac.counts == counts)
            #expect(harness.recorder.status == .needsAccess(access))
            #expect(harness.mac.tickers.contains(Self.looking))
            #expect(!harness.mac.tickers.contains { $0.interval == 0.5 })
        }
    }

    @Test func askingReadsOnce() async throws {
        try await Harness.run(access: .notAsked) { harness async throws in
            harness.mac.copy("a")
            harness.mac.whileAsking = { harness.mac.access = .asks }
            harness.recorder.askOnce()
            harness.recorder.askOnce()
            await harness.copy("b")
            harness.recorder.askOnce()
            #expect(harness.mac.questions == 1 && harness.mac.reads.isEmpty)
            #expect(harness.recorder.status == .needsAccess(.asks))
            #expect(try await harness.list().isEmpty)
        }
    }

    /// As with an empty clipboard. Then the next copy makes macOS ask.
    @Test func whenNothingIsAskedTheNextCopyIsRead() async throws {
        try await Harness.run(access: .notAsked) { harness async throws in
            harness.recorder.askOnce()
            harness.recorder.askOnce()
            for _ in 0..<2 { await harness.recorder.check() }
            #expect(harness.mac.questions == 1)
            harness.mac.whileAsking = { harness.mac.access = .asks }
            for text in ["a", "b"] { await harness.copy(text) }
            #expect(harness.mac.questions == 2 && harness.mac.reads.isEmpty)
            #expect(try await harness.list().isEmpty)
        }
    }

    /// The user declined before macOS could ask.
    @Test func closingTheSheetWithdrawsTheQuestion() async throws {
        try await Harness.run(isOn: false, access: .notAsked) { harness async throws in
            let tool = tool(harness)
            tool.isEnabled = true
            tool.access?.proceed()
            #expect(harness.mac.questions == 1)
            tool.isSettingUp = false
            await harness.copy("a")
            #expect(harness.mac.questions == 1)
            // Another time it can be asked for again.
            tool.isEnabled = false
            tool.isEnabled = true
            #expect(tool.access?.step == .explaining)
            tool.access?.proceed()
            #expect(harness.mac.questions == 2)
        }
    }

    /// As when the user resets what macOS remembers of Gauge.
    @Test func anAnswerEndsTheRequest() async throws {
        try await Harness.run(access: .notAsked) { harness async throws in
            harness.recorder.askOnce()
            harness.mac.access = .asks
            await harness.recorder.check()
            harness.mac.access = .notAsked
            await harness.copy("a")
            #expect(harness.mac.questions == 1)
            harness.recorder.askOnce()
            #expect(harness.mac.questions == 2)
        }
    }

    /// Some macOS says that it hasn't asked, and lets Gauge read all the same.
    @Test func whereNothingIsEnforcedItSaves() async throws {
        try await Harness.run(isOn: false, access: .notAsked) { harness async throws in
            let tool = tool(harness)
            harness.mac.givesOneForm = true
            harness.mac.copy("before")
            tool.isEnabled = true
            tool.access?.proceed()
            #expect(harness.recorder.status == .saving && tool.access?.step == .done)
            await harness.recorder.check()
            await harness.copy("after")
            #expect(try await harness.list() == ["after"])
            // Until Gauge quits.
            tool.isEnabled = false
            tool.isEnabled = true
            #expect(harness.recorder.status == .saving && harness.mac.questions == 1)
            // Or until macOS says something else, and then for good.
            harness.mac.access = .denied
            await harness.copy("denied")
            #expect(harness.recorder.status == .needsAccess(.denied))
            harness.mac.access = .notAsked
            await harness.recorder.check()
            #expect(harness.recorder.status == .needsAccess(.notAsked))
            #expect(try await harness.list() == ["after"])
        }
    }

    /// Only the sheet's button reads, and only where macOS hasn't asked.
    @Test(arguments: [PasteboardAccess.asks, .denied, .allowed])
    func thereIsOneQuestion(_ access: PasteboardAccess) async throws {
        try await Harness.run(access: access) { harness async throws in
            harness.recorder.askOnce()
            #expect(harness.mac.questions == 0)
        }
    }

    /// It may have asked since the last look.
    @Test func askingLooksFirst() async throws {
        try await Harness.run(access: .notAsked) { harness async throws in
            harness.mac.access = .asks
            harness.recorder.askOnce()
            #expect(harness.mac.questions == 0)
            #expect(harness.recorder.status == .needsAccess(.asks))
        }
    }

    @Test func itStartsByItselfOnceAllowed() async throws {
        try await Harness.run(access: .asks) { harness async throws in
            await harness.copy("before")
            harness.mac.access = .allowed
            await harness.recorder.check()
            #expect(harness.recorder.status == .saving)
            #expect(harness.mac.tickers.contains { $0.interval == 0.5 })
            await harness.copy("after")
            #expect(try await harness.list() == ["after"])
        }
    }

    /// The user can take it away at any time.
    @Test func itNoticesThatItIsNoLongerAllowed() async throws {
        try await Harness.run { harness async throws in
            harness.mac.access = .denied
            await harness.copy("a")
            #expect(harness.mac.reads.isEmpty)
            #expect(harness.recorder.status == .needsAccess(.denied))
            #expect(harness.mac.tickers.contains(Self.looking))
        }
    }

    @Test func whatMacOSSaysIsUnderstood() {
        guard #available(macOS 15.4, *) else { return }
        #expect(PasteboardAccess(.default) == .notAsked)
        #expect(PasteboardAccess(.ask) == .asks)
        #expect(PasteboardAccess(.alwaysAllow) == .allowed)
        #expect(PasteboardAccess(.alwaysDeny) == .denied)
    }

    /// All the real Mac does, on a pasteboard of the test's own.
    @Test func aRealPasteboardIsReadTheSameWay() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let mac = Mac(board: board)
        let front = ClipSource(bundleID: "com.example.front")
        let count = mac.changeCount()
        board.clearContents()
        board.setString("a", forType: .string)
        #expect(mac.changeCount() != count)
        guard case .copied(let copied) = mac.read(front, IgnoreRules()) else {
            Issue.record("Nothing was read")
            return
        }
        #expect(copied.text == "a" && copied.source == front)
        #expect(mac.source(front, IgnoreRules()) == front)
        #expect(mac.source(front, IgnoreRules(apps: ["com.example.front"])) == nil)
    }

    // MARK: The sheet

    private func tool(_ harness: Harness) -> Clipboard {
        Clipboard(settings: harness.settings, recorder: harness.recorder, readText: { _ in nil })
    }

    /// What the sheet says and offers.
    private func sheet(_ tool: Clipboard) async throws -> String {
        try await HostedView(tool.setup, width: 440).elements().map(\.spoken).joined(separator: " | ")
    }

    @Test func theSheetLeadsThroughTheSteps() async throws {
        try await Harness.run(isOn: false, access: .notAsked) { harness async throws in
            let tool = tool(harness)
            tool.isEnabled = true
            #expect(tool.isSettingUp && tool.access?.step == .explaining)
            var text = try await sheet(tool)
            #expect(text.contains("macOS will ask") && text.contains("Continue"))
            // The list in System Settings has a menu for each app, no switch.
            #expect(text.contains("choose Allow for Gauge in System Settings"))

            // An empty clipboard may raise no question.
            tool.access?.proceed()
            #expect(tool.access?.step == .waiting)
            harness.mac.whileAsking = { harness.mac.access = .asks }
            await harness.copy("a")
            #expect(tool.access?.step == .allowing)
            text = try await sheet(tool)
            #expect(text.contains("Choose Allow for Gauge under Paste from Other Apps"))
            tool.access?.openSystemSettings()
            #expect(harness.mac.settingsOpened == 1)

            harness.mac.whileWaiting = { _ in
                #expect(tool.isSettingUp && tool.access?.step == .done)
            }
            harness.mac.access = .allowed
            await harness.recorder.check()
            #expect(tool.access?.step == .done)
            text = try await sheet(tool)
            #expect(text.contains("Gauge now saves what you copy"))
            #expect(await waitUntil { !tool.isSettingUp })
            #expect(harness.mac.waits == [.seconds(3)])
            harness.mac.whileWaiting = { _ in }
        }
    }

    /// Otherwise it would be gone without a word.
    @Test func itSaysWhenTheStoreCantBeOpened() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "gauge-clipboard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        // Nothing can be put in a file.
        try Data().write(to: file)
        let mac = MadeUpMac()
        mac.access = .asks
        let settings = ClipboardSettings(defaults: TestDefaults().defaults)
        let store = ClipStore(directory: file.appending(path: "Clipboard"))
        let recorder = Recorder(mac: mac.mac, settings: settings, store: store, helper: PictureHelper(program: nil))
        let tool = Clipboard(settings: settings, recorder: recorder, readText: { _ in nil })
        tool.isEnabled = true
        await recorder.cleaning?.value
        #expect(tool.access?.step == .allowing)
        mac.access = .allowed
        await recorder.check()
        #expect(tool.isSettingUp && tool.access?.step == .cannotSave)
        let text = try await sheet(tool)
        #expect(text.contains("Gauge can't save right now") && text.contains("Done"))
        #expect(mac.waits.isEmpty)
        // It goes on when that is over.
        try FileManager.default.removeItem(at: file)
        mac.copy("a")
        await recorder.check()
        #expect(tool.access?.step == .done)
        await tool.flush()
        await recorder.cleaning?.value
    }

    /// Where macOS asked before, only the choice in System Settings is left.
    @Test(arguments: [PasteboardAccess.asks, .denied])
    func afterTheQuestionItIsTheSecondStep(_ access: PasteboardAccess) async throws {
        try await Harness.run(isOn: false, access: access) { harness async throws in
            let tool = tool(harness)
            tool.isEnabled = true
            #expect(tool.isSettingUp && tool.access?.step == .allowing)
        }
    }

    @Test func thereIsNoSheetWhenItIsAllowed() async throws {
        try await Harness.run(isOn: false) { harness async throws in
            let tool = tool(harness)
            tool.isEnabled = true
            #expect(harness.recorder.status == .saving && !tool.isSettingUp)
        }
    }

    /// It belongs to turning the tool on: it doesn't come up by itself at launch, or again once closed.
    @Test func itOpensOnlyWhenTheToolIsTurnedOn() async throws {
        try await Harness.run(access: .asks) { harness async throws in
            let tool = tool(harness)
            tool.apply()
            #expect(!tool.isSettingUp)
            tool.isEnabled = false
            tool.isEnabled = true
            #expect(tool.isSettingUp)
            tool.isSettingUp = false
            await harness.recorder.check()
            tool.isEnabled = true
            #expect(!tool.isSettingUp)
        }
    }

    @Test func itClosesWhenTheToolStops() async throws {
        try await Harness.run(isOn: false, access: .asks) { harness async throws in
            let tool = tool(harness)
            for isPaused in [false, true] {
                tool.isEnabled = true
                #expect(tool.isSettingUp)
                if isPaused { harness.recorder.isPaused = true } else { tool.isEnabled = false }
                #expect(!tool.isSettingUp)
            }
        }
    }
}
