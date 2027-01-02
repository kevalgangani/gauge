import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Tells what another app makes of Gauge's own copy, which stops nothing, from what the user copies.
@MainActor
@Suite struct RewriteTests {
    typealias Harness = QueueHarness

    enum Change: CaseIterable {
        case same, sameLinkWithSpace, otherText, sameFiles, otherFiles, sameButPrivate, sameInIgnoredApp
        case sameWithoutAccess, samePaused, sameLater, secondTime
    }

    private static let file = URL(fileURLWithPath: "/made/up/a.txt")

    private func files(_ url: URL) -> Copied {
        var copied = Copied(files: [(url, Data(url.path.utf8))], source: ClipSource())
        copied.found = FoundFiles(files: [.there(url)])
        return copied
    }

    private func make(_ change: Change, _ harness: Harness) async {
        let mac = harness.mac
        switch change {
        case .same, .sameLinkWithSpace, .sameFiles: mac.rewrite()
        case .otherText: mac.copy("new")
        case .otherFiles: mac.copy(.copied(files(URL(fileURLWithPath: "/made/up/b/a.txt"))))
        case .sameButPrivate:
            mac.rewrite()
            mac.isMarked = true
        case .sameInIgnoredApp:
            harness.panel.settings.skippedApps = [mac.app.bundleID ?? ""]
            mac.rewrite()
        case .sameWithoutAccess:
            mac.access = .denied
            mac.rewrite()
        case .samePaused:
            harness.panel.recorder.isPaused = true
            mac.rewrite()
        case .sameLater:
            await mac.mac.sleep(.milliseconds(1_100))
            mac.rewrite()
        case .secondTime:
            mac.rewrite()
            await harness.panel.recorder.check()
            mac.rewrite()
        }
    }

    @Test(arguments: Change.allCases, [true, false])
    func onlyTheSameIsNoCopyOfTheUser(_ change: Change, byTimer: Bool) async throws {
        try await Harness.run { harness in
            let paster = harness.panel.model.paster
            let copied =
                switch change {
                case .sameFiles, .otherFiles: files(Self.file)
                case .sameLinkWithSpace: StoreHarness.copied(" https://example.com/a \n")
                default: Clips.text("a")
                }
            #expect(paster.copy([copied], plainText: false) == .copied)
            let turn = paster.takeTurn()
            await make(change, harness)
            if byTimer { await harness.panel.recorder.check() } else { #expect(await paster.takeCopy()) }
            let isSame = [.same, .sameLinkWithSpace, .sameFiles].contains(change)
            #expect(paster.hasUserCopied(since: turn) == !isSame)
            // Nothing of it is kept for longer. Only without access nobody has looked yet.
            if change == .sameWithoutAccess {
                await harness.mac.mac.sleep(.milliseconds(1_100))
                await harness.panel.recorder.check()
            }
            #expect(harness.panel.recorder.ownWrite == nil)
        }
    }

    /// Whoever asks before it could be read has to ask again.
    @Test func whatIsntReadYetIsOpen() async throws {
        try await Harness.run { harness in
            let paster = harness.panel.model.paster
            _ = paster.copy([Clips.text("a")], plainText: false)
            let turn = paster.takeTurn()
            harness.mac.copy("new")
            #expect(!paster.hasUserCopied(since: turn))
            #expect(await paster.takeCopy())
            #expect(paster.hasUserCopied(since: turn))
        }
    }

    /// What was copied before a press doesn't end it, whatever it turns out to be.
    @Test(arguments: [true, false]) func whatWasThereAtThePressCountsForNothing(isSame: Bool) async throws {
        try await Harness.run { harness in
            let paster = harness.panel.model.paster
            _ = paster.copy([Clips.text("a")], plainText: false)
            if isSame { harness.mac.rewrite() } else { harness.mac.copy("new") }
            let turn = paster.takeTurn()
            #expect(await paster.takeCopy())
            #expect(!paster.hasUserCopied(since: turn))
            harness.mac.copy("newer")
            #expect(await paster.takeCopy())
            #expect(paster.hasUserCopied(since: turn))
        }
    }

    /// The digest goes when it can't be needed any more, though nothing is copied.
    @Test func itIsForgottenAfterASecond() async throws {
        try await Harness.run { harness in
            let recorder = harness.panel.recorder
            _ = harness.panel.model.paster.copy([Clips.text("a")], plainText: false)
            await recorder.check()
            #expect(recorder.ownWrite != nil)
            await harness.mac.mac.sleep(.milliseconds(1_100))
            await recorder.check()
            #expect(recorder.ownWrite == nil)
            _ = harness.panel.model.paster.copy([Clips.text("a")], plainText: false)
            recorder.isPaused = true
            #expect(recorder.ownWrite == nil)
        }
    }
}
