import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins when something is pasted, when it is only copied, and when nothing is touched.
@MainActor
@Suite struct PasterTests {
    private let mac = MadeUpMac()
    private let settings = ClipboardSettings(defaults: TestDefaults().defaults)
    private let notices = Notices()
    private let paster: Paster
    private let mix = [Clips.text("a"), StoreHarness.picture()]

    @MainActor private final class Notices {
        var shown: [ClipboardNotice] = []
    }

    /// The app in front at first.
    private static let app: pid_t = 501

    init() {
        mac.front = Self.app
        paster = Paster(mac: mac.mac, settings: settings) { [notices] in notices.shown.append($0) }
    }

    private func paste(_ clips: [Copied], into app: pid_t? = Self.app) async -> Paster.Outcome {
        await paster.paste(clips, plainText: false, into: app)
    }

    /// What was written, without the marks.
    private var texts: [String] {
        mac.written.map { written in
            written.forms.filter { $0.type == NSPasteboard.PasteboardType.string.rawValue }
                .map { String(data: $0.data, encoding: .utf8) ?? "" }.joined()
        }
    }

    // MARK: One item

    @Test func itWritesClosesWaitsAndPresses() async {
        #expect(await paste([Clips.text("a")]) == .pasted)
        #expect(mac.log == ["released", "write", "press"])
        #expect(texts == ["a"])
        #expect(notices.shown.isEmpty)
    }

    @Test func heldKeysAreWaitedFor() async {
        mac.keysAreDown = true
        mac.whileWaiting = { [mac] _ in if mac.waits.count == 3 { mac.keysAreDown = false } }
        #expect(await paste([Clips.text("a")]) == .pasted)
        #expect(mac.waits.count == 3)
        #expect(mac.log.last == "press")
    }

    /// ⌘V with Shift or Option held does something else.
    @Test func heldKeysAreWaitedForOneSecondAtMost() async {
        mac.keysAreDown = true
        #expect(await paste([Clips.text("a")]) == .copied)
        #expect(mac.waits.reduce(.zero, +) == .seconds(1))
        #expect(mac.waits.allSatisfy { $0 <= .milliseconds(100) })
        #expect(mac.log == ["write"])
        #expect(notices.shown == [.copied])
    }

    @Test func withoutAccessibilityItOnlyCopies() async {
        mac.hasAccessibility = false
        #expect(!paster.canPaste)
        await onlyCopies()
    }

    @Test func withSecureInputItOnlyCopies() async {
        mac.hasSecureInput = true
        #expect(!paster.canPaste)
        await onlyCopies()
    }

    @Test func turnedOffItOnlyCopies() async {
        #expect(paster.canPaste)
        settings.pastes = false
        #expect(!paster.canPaste)
        await onlyCopies()
    }

    @Test func withoutAnotherAppInFrontItOnlyCopies() async {
        mac.front = nil
        await onlyCopies(into: nil)
        mac.front = getpid()
        await onlyCopies(into: getpid())
        mac.front = 502
        await onlyCopies()
    }

    /// Its panel can have the keyboard while another app is in front.
    @Test func whileGaugeHasTheKeyboardItOnlyCopies() async {
        mac.hasKeyWindow = true
        // The panel asks this while it is open.
        #expect(paster.canPaste)
        await onlyCopies()
    }

    /// Nothing is waited for when it couldn't be pasted anyway.
    private func onlyCopies(into app: pid_t? = Self.app) async {
        mac.log = []
        notices.shown = []
        mac.keysAreDown = true
        #expect(await paste([Clips.text("a")], into: app) == .copied)
        #expect(mac.log == ["write"])
        #expect(mac.waits.isEmpty)
        #expect(notices.shown == [.copied])
    }

    @Test func anotherAppInFrontGetsNothing() async { await changesWhileWaiting { $0.front = 502 } }
    @Test func secureInputThatComesOnStopsIt() async { await changesWhileWaiting { $0.hasSecureInput = true } }
    @Test func accessibilityTakenAwayStopsIt() async { await changesWhileWaiting { $0.hasAccessibility = false } }

    @Test func gaugesOwnWindowThatTakesTheKeyboardStopsIt() async {
        await changesWhileWaiting { $0.hasKeyWindow = true }
    }

    @Test func turnedOffMeanwhileItOnlyCopies() async {
        await changesWhileWaiting { [settings] _ in settings.pastes = false }
    }

    private func changesWhileWaiting(_ change: @escaping @MainActor (MadeUpMac) -> Void) async {
        mac.keysAreDown = true
        mac.whileWaiting = { [mac] _ in
            mac.keysAreDown = false
            change(mac)
        }
        #expect(await paste([Clips.text("a")]) == .copied)
        #expect(mac.log == ["released", "write"])
        #expect(notices.shown == [.copied])
    }

    /// The user asked for the paste, so it goes ahead.
    @Test func whatAnotherAppCopiesMeanwhileStopsNothing() async {
        mac.keysAreDown = true
        mac.whileWaiting = { [mac] _ in
            mac.keysAreDown = false
            mac.copy("b")
        }
        #expect(await paste([Clips.text("a")]) == .pasted)
        #expect(mac.log == ["released", "write", "press"])
        #expect(notices.shown.isEmpty)
    }

    /// Between the writing and ⌘V.
    @Test func aCopyInTheLastMomentIsReplacedOnce() async {
        var copies = 1
        mac.afterWrite = { [mac] in
            if copies > 0 { mac.copy("b") }
            copies -= 1
        }
        #expect(await paste([Clips.text("a")]) == .pasted)
        #expect(texts == ["a", "a"] && mac.log.filter { $0 != "released" } == ["write", "write", "press"])
        #expect(notices.shown.isEmpty)
        // Also when it came while the clipboard was empty.
        mac.log = []
        mac.whileEmpty = { [mac] in
            mac.whileEmpty = nil
            mac.copy("b")
        }
        #expect(await paste([Clips.text("a")]) == .pasted)
        #expect(mac.log.filter { $0 != "released" } == ["write", "write", "press"] && notices.shown.isEmpty)
        // ⌘V would paste the other one.
        (copies, mac.log) = (9, [])
        #expect(await paste([Clips.text("a")]) == .failed)
        #expect(mac.log.filter { $0 != "released" } == ["write", "write"] && notices.shown == [.failed])
    }

    @Test(arguments: [1, 2]) func whatIsCanceledDoesNothingAndSaysNothing(count: Int) async {
        mac.keysAreDown = true
        var pasting: Task<Paster.Outcome, Never>?
        mac.whileWaiting = { _ in pasting?.cancel() }
        pasting = Task { await paste(Array(mix.prefix(count))) }
        #expect(await pasting?.value == .refused)
        #expect(mac.log.isEmpty && notices.shown.isEmpty)
    }

    @Test func keysThatCannotBePressedLeaveItCopied() async {
        mac.pressesKeys = false
        #expect(await paste([Clips.text("a")]) == .copied)
        #expect(notices.shown == [.copied])
    }

    /// What was there before is gone then, so it isn't as if nothing was done.
    @Test func aClipboardThatTakesNothingSaysSo() async {
        mac.takesItems = false
        #expect(await paste([Clips.text("a")]) == .failed)
        #expect(paster.copy([Clips.text("a")], plainText: false) == .failed)
        #expect(await paste(mix) == .failed)
        #expect(!mac.log.contains("press"))
        #expect(notices.shown == [.failed, .failed, .failed])
    }

    @Test func twoAtOnceAreOne() async {
        mac.keysAreDown = true
        var second: Paster.Outcome?
        mac.whileWaiting = { [mac, paster] _ in
            mac.keysAreDown = false
            second = await paster.paste([Clips.text("b")], plainText: false, into: Self.app)
        }
        #expect(await paste([Clips.text("a")]) == .pasted)
        #expect(second == .refused)
        #expect(texts == ["a"])
        #expect(await paste([Clips.text("c")]) == .pasted)
    }

    /// The items are read again only when something was waited for. Reading can mean to look for files.
    @Test(arguments: [false, true]) func whatWasJustReadIsNotReadAgain(hasToWait: Bool) async {
        mac.keysAreDown = hasToWait
        mac.whileWaiting = { [mac] _ in mac.keysAreDown = false }
        var reads = 0
        let outcome = await paster.paste(
            [Clips.text("a")], plainText: false, into: Self.app,
            checks: Paster.Checks(latest: { _ in
                reads += 1
                return [Clips.text("b")]
            }))
        #expect(outcome == .pasted && reads == (hasToWait ? 1 : 0) && texts == [hasToWait ? "b" : "a"])
    }

    /// It is asked right before the writing, wherever that is done, and nothing is said.
    @Test(arguments: [true, false], [1, 2]) func whatIsNotWantedAnyMoreIsNotWritten(
        canPaste: Bool, count: Int
    ) async {
        mac.hasAccessibility = canPaste
        mac.keysAreDown = true
        var isWanted = true
        mac.whileWaiting = { [mac] _ in (mac.keysAreDown, isWanted) = (false, false) }
        // Without the permission no keys are waited for.
        if !canPaste { isWanted = false }
        let clips = count == 1 ? [Clips.text("a")] : [Clips.text("a"), Clips.found("a.txt")]
        let outcome = await paster.paste(
            clips, plainText: false, into: Self.app, checks: Paster.Checks(isWanted: { isWanted }))
        #expect(outcome == .overtaken && mac.written.isEmpty && notices.shown.isEmpty)
    }

    /// Nobody would learn of one of two notices.
    @Test(arguments: [false, true]) func oneNoticeSaysThatItWasCopiedInPart(stillIs: Bool) async {
        mac.hasAccessibility = false
        _ = await paster.paste(
            [Clips.text("a")], plainText: false, into: Self.app, checks: Paster.Checks(leavesOut: { true }))
        #expect(notices.shown == [.copiedInPart])
        mac.hasAccessibility = true
        mac.pressesKeys = false
        _ = await paster.paste(
            [Clips.text("a")], plainText: false, into: Self.app, checks: Paster.Checks(leavesOut: { stillIs }))
        #expect(notices.shown == [.copiedInPart, stillIs ? .copiedInPart : .copied])
    }

    // MARK: What is written

    @Test func itsOwnMarkIsOnTheClipboard() async {
        _ = await paste([Clips.text("a")])
        _ = paster.copy([Clips.text("a")], plainText: true)
        for written in mac.written {
            #expect(written.forms.map(\.type) == ["public.utf8-plain-text", ClipReader.ownType.rawValue])
        }
        #expect(mac.written.count == 2)
    }

    @Test func aHiddenItemIsMarkedAsPrivate() async {
        let mark = "org.nspasteboard.ConcealedType"
        _ = paster.copy([Clips.text("a"), Clips.secret("b")], plainText: false)
        _ = paster.copy([Clips.text("a")], plainText: false)
        #expect(mac.written.map { $0.forms.map(\.type).contains(mark) } == [true, false])
    }

    @Test func theSettingsCount() {
        let clips = [Clips.text("https://a.com/?gclid=1", [.html: "<b>a</b>"]), Clips.text("b")]
        settings.separator = .comma
        settings.plainText = true
        _ = paster.copy(clips, plainText: false)
        _ = paster.copy([clips[0]], plainText: false)
        settings.removesTracking = false
        _ = paster.copy([clips[0]], plainText: false)
        #expect(texts == ["https://a.com/, b", "https://a.com/", "https://a.com/?gclid=1"])
        #expect(mac.written.allSatisfy { $0.forms.count == 2 })
    }

    @Test func copyingPressesNothingAndSaysNothing() {
        #expect(paster.copy([Clips.text("a")], plainText: false) == .copied)
        #expect(mac.log == ["write"])
        #expect(notices.shown.isEmpty)
    }

    @Test func filesThatAreGoneAreRefused() async {
        let clip = Clips.gone
        #expect(await paste([clip]) == .refused)
        #expect(paster.copy([clip], plainText: false) == .refused)
        #expect(await paste([]) == .refused)
        #expect(await paste([clip, StoreHarness.picture()]) == .pasted)
        #expect(mac.written.count == 1)
    }
}

/// Items that don't go on the clipboard together.
extension PasterTests {
    @Test func aMixIsPastedOneAfterAnother() async {
        #expect(await paste(mix) == .pasted)
        #expect(mac.log == ["released", "write", "press", "released", "write", "press"])
        #expect(mac.waits == [.milliseconds(300)])
        #expect(mac.written.map { $0.forms[0].type } == ["public.utf8-plain-text", "public.png"])
        #expect(mac.written.allSatisfy { $0.forms.last?.type == ClipReader.ownType.rawValue })
        #expect(notices.shown.isEmpty)
    }

    @Test func aMixStopsWhenTheAppChanges() async { await stopsAfterOne { $0.front = 502 } }
    @Test func aMixStopsWithSecureInput() async { await stopsAfterOne { $0.hasSecureInput = true } }
    /// Neither before it starts nor between its parts.
    @Test func aMixGoesOnWhenAnotherAppCopies() async {
        mac.keysAreDown = true
        mac.whileWaiting = { [mac] _ in
            mac.keysAreDown = false
            mac.copy("c")
        }
        #expect(await paste(mix) == .pasted)
        #expect(mac.log == ["released", "write", "press", "released", "write", "press"])
        #expect(notices.shown.isEmpty)
    }

    @Test func aMixStopsWhenKeysStayDown() async { await stopsAfterOne { $0.keysAreDown = true } }

    @Test func aMixStopsWhenGaugeTakesTheKeyboard() async { await stopsAfterOne { $0.hasKeyWindow = true } }

    @Test func aMixStopsWhenTheClipboardTakesNoMore() async {
        mac.whileWaiting = { [mac] _ in mac.takesItems = false }
        #expect(await paste(mix) == .stopped(done: 1))
        #expect(notices.shown == [.failed])
    }

    /// Or there would be nothing between them.
    @Test func neighboringTextsInAMixAreOnePaste() async {
        settings.separator = .comma
        let clips = [
            Clips.text("a", [.rtf: "{}"]), Clips.text("https://b.com/?gclid=1"), StoreHarness.picture(),
            Clips.text("c"),
            Clips.text("#fa0"),
        ]
        #expect(await paste(clips) == .pasted)
        #expect(texts == ["a, https://b.com/", "", "c, #FFAA00"])
        #expect(mac.log.filter { $0 == "press" }.count == 3)
    }

    /// Items are counted, and a run of texts is pasted or not as a whole.
    @Test(arguments: [(1, 2), (2, 3)])
    func aStopCountsTheItemsOfWholeRuns(_ pastes: Int, _ done: Int) async {
        mac.whileWaiting = { [mac] _ in if mac.written.count == pastes { mac.front = 502 } }
        let clips = [Clips.text("a"), Clips.text("b"), StoreHarness.picture(), Clips.text("c"), Clips.text("d")]
        #expect(await paste(clips) == .stopped(done: done))
        #expect(mac.written.count == pastes)
    }

    @Test func textsAroundFilesThatAreGoneAreNeighbors() async {
        let gone = Clips.gone
        #expect(await paste([Clips.text("a"), gone, Clips.text("b"), StoreHarness.picture(), gone]) == .pasted)
        #expect(texts == ["a\nb", ""])
    }

    private func stopsAfterOne(_ change: @escaping @MainActor (MadeUpMac) -> Void) async {
        mac.whileWaiting = { [mac] _ in change(mac) }
        #expect(await paste(mix) == .stopped(done: 1))
        #expect(mac.log.filter { $0 != "released" } == ["write", "press"])
        #expect(notices.shown.isEmpty)
    }

    @Test func aMixCannotBeCopied() {
        #expect(paster.copy(mix, plainText: false) == .refused)
        #expect(mac.written.isEmpty)
    }

    @Test func aMixThatCannotBePastedTouchesNothing() async {
        mac.hasAccessibility = false
        #expect(await paste(mix) == .refused)
        #expect(notices.shown == [.needsAccessibility])
        notices.shown = []
        mac.hasAccessibility = true
        // Allowing it wouldn't help with any of these.
        mac.hasSecureInput = true
        #expect(await paste(mix) == .refused)
        mac.hasSecureInput = false
        settings.pastes = false
        #expect(await paste(mix) == .refused)
        settings.pastes = true
        mac.hasKeyWindow = true
        #expect(await paste(mix) == .refused)
        mac.hasKeyWindow = false
        #expect(await paste(mix, into: getpid()) == .refused)
        mac.keysAreDown = true
        #expect(await paste(mix) == .refused)
        #expect(mac.written.isEmpty)
        #expect(notices.shown == Array(repeating: .notTogether, count: 5))
    }
}
