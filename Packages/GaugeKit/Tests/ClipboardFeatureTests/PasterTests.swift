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
        #expect(mac.log == ["write", "released", "press"])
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
        #expect(mac.log == ["write", "released"])
        #expect(notices.shown == [.copied])
    }

    /// Another copy took its place: ⌘V would paste that one, and the notice would be wrong.
    @Test func whatIsCopiedMeanwhileIsNotPasted() async {
        mac.keysAreDown = true
        mac.whileWaiting = { [mac] _ in
            mac.keysAreDown = false
            mac.copy("b")
        }
        #expect(await paste([Clips.text("a")]) == .stopped(done: 0))
        #expect(mac.log == ["write", "released"])
        #expect(notices.shown.isEmpty)
    }

    @Test func keysThatCannotBePressedLeaveItCopied() async {
        mac.pressesKeys = false
        #expect(await paste([Clips.text("a")]) == .copied)
        #expect(notices.shown == [.copied])
    }

    @Test func aClipboardThatTakesNothingGetsNoKeys() async {
        mac.takesItems = false
        #expect(await paste([Clips.text("a")]) == .refused)
        #expect(paster.copy([Clips.text("a")], plainText: false) == .refused)
        #expect(mac.log == ["write", "write"])
        #expect(notices.shown.isEmpty)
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

    @Test func filesThatAreGoneAreRefused() async throws {
        let clip = try await Clips.withFiles(["a.txt"]) { try Clips.files($0) }
        #expect(await paste([clip]) == .refused)
        #expect(paster.copy([clip], plainText: false) == .refused)
        #expect(await paste([]) == .refused)
        #expect(await paste([clip, StoreHarness.picture()]) == .pasted)
        #expect(mac.written.count == 1)
    }

    // MARK: A mix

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
    /// Somebody copied something else, which isn't to be lost.
    @Test func aMixStopsWhenSomethingElseIsCopied() async { await stopsAfterOne { $0.copy("c") } }
    @Test func aMixStopsWhenKeysStayDown() async { await stopsAfterOne { $0.keysAreDown = true } }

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
        mac.hasAccessibility = true
        // Allowing it wouldn't help here, so nothing says so.
        mac.hasSecureInput = true
        #expect(await paste(mix) == .refused)
        mac.hasSecureInput = false
        mac.keysAreDown = true
        #expect(await paste(mix) == .refused)
        #expect(mac.written.isEmpty)
        #expect(notices.shown.count == 1)
    }
}
