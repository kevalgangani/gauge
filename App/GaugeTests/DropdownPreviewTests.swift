import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins when the preview in Settings tells a module that its detail is on screen: once when it
/// comes, once when it goes, and without taking a dropdown that is open along.
@MainActor
@Suite(.showsNothing, .serialized)
final class DropdownPreviewTests {
    private let defaults = TestDefaults().defaults
    private let feature = PreviewedFeature()
    private let related = SideFeature(itemIDs: [])
    private let model: SettingsModel
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered,
        defer: false)

    init() throws {
        let settings = SettingsStore(defaults: defaults)
        let sampler = Sampler()
        let features: [any Feature] = [feature, related]
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: QuietActivator())
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
    }

    isolated deinit {
        window.close()
    }

    /// Whether another window covers the test's, as the test says: what is really on screen decides
    /// that otherwise.
    private var isCovered = false

    private func showPreview() {
        window.contentView = NSHostingView(
            rootView: DropdownPreview(
                model: model, module: model.modules[0],
                canBeSeen: { [unowned self] in $0.isVisible && !self.isCovered }))
        window.orderFrontRegardless()
        window.contentView?.layoutSubtreeIfNeeded()
    }

    @Test func thePreviewOpensTheDetailOnceAndClosesItWithItsTab() async {
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        // Another tab takes its place.
        window.contentView = NSHostingView(rootView: Text(verbatim: "Alerts"))
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "close"] })
        // Heard as the picture, which reads once, and not as a dropdown, which stays live.
        #expect(feature.previewCalls == ["open", "close"])
        // Closing the window says nothing more: the next call is for the preview shown again.
        window.close()
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls.count > 2 })
        #expect(feature.calls == ["open", "close", "open"])
        #expect(feature.previewCalls == ["open", "close", "open"])
    }

    /// Closing the Settings window keeps its views, for when it is opened again.
    @Test func closingTheWindowClosesTheDetail() async {
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        window.close()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "close"] })
        window.orderFrontRegardless()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "close", "open"] })
    }

    /// The page of a tab is kept, hidden, while another one is open.
    @Test func whileItsPageIsHiddenNothingIsRead() async {
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        window.contentView?.isHidden = true
        #expect(feature.calls == ["open", "close"])
        window.contentView?.isHidden = false
        #expect(feature.calls == ["open", "close", "open"])
        // Built in advance, it has never been seen.
        window.contentView = nil
        let page = NSHostingView(
            rootView: DropdownPreview(model: model, module: model.modules[0], canBeSeen: { _ in true }))
        page.isHidden = true
        window.contentView = page
        page.layoutSubtreeIfNeeded()
        #expect(feature.calls == ["open", "close", "open", "close"])
    }

    /// Covered by another window, or on another Space, nobody sees what is read for it.
    @Test func whileTheWindowIsCoveredNothingIsRead() async {
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        for isCovered in [true, false] {
            self.isCovered = isCovered
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        #expect(feature.calls == ["open", "close", "open"])
    }

    /// The dropdown's own fields and buttons are drawn, but the keyboard goes past them.
    @Test func tabGoesPastThePreview() async throws {
        let page = VStack {
            TextField(text: .constant("before")) { Text(verbatim: "Before") }
            DropdownPreview(model: model, module: model.modules[0], canBeSeen: { _ in true })
            TextField(text: .constant("after")) { Text(verbatim: "After") }
        }
        let window = ActiveApp.Window(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: page)
        try await ActiveApp.pretending {
            try await ActiveApp.bringToFront(window)
            var focused: [String] = []
            for _ in 1...4 {
                try await ActiveApp.press("\t", code: 48, in: window)
                focused.append((window.firstResponder as? NSText)?.string ?? "something else")
            }
            #expect(Set(focused) == ["before", "after"])
        }
    }

    @Test func aDropdownThatIsOpenKeepsItsDetail() async {
        feature.detailDidOpen()
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "open"] })
        window.close()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "open", "close"] })
        #expect(feature.isDetailOpen)
        feature.detailDidClose()
        #expect(!feature.isDetailOpen)
    }

    /// Paused, a dropdown opens on the last values and nothing is read for it; the preview too.
    @Test func whilePausedOrOffNothingIsRead() async {
        model.togglePause()
        showPreview()
        // Shown and held, so what is missing isn't on its way.
        #expect(await waitUntil(each: window.layOut) { !self.model.controller.heldModules.isEmpty })
        #expect(feature.calls.isEmpty && !feature.isRunning)
        model.togglePause()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        model.setModuleEnabled(false, PreviewedFeature.id)
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "close"] })
    }

    /// The Clock goes on while monitoring is paused, so its preview does too.
    @Test func aModuleThatGoesOnWhilePausedIsReadThen() async {
        feature.startsWhilePaused = true
        model.togglePause()
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        #expect(feature.isRunning)
        model.togglePause()
        // Had resuming told it again, this close would come after a second open.
        window.close()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls.last == "close" })
        #expect(feature.calls == ["open", "close"])
    }

    /// A module that is stopped forgets its readings, and the preview would be empty while paused.
    @Test func pausingKeepsTheModuleAndItsLastReadings() async {
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        model.togglePause()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "close"] })
        #expect(feature.isRunning)
        model.togglePause()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "close", "open"] })
        #expect(feature.startCount == 1)
    }

    /// Nothing of the module is in the menu bar here, so without the preview nothing reads it, and
    /// one reading alone gives no rates and no processes.
    @Test func theModuleRunsWhileItsPreviewIsShown() async {
        model.updateMenuBar()
        #expect(!feature.isRunning && !related.isRunning)
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        #expect(feature.wasRunningWhenOpened)
        // Its dropdown has a line of the other module.
        #expect(related.isRunning)
        // Changing a setting reloads the menu bar, which must not stop it.
        model.updateMenuBar()
        #expect(feature.isRunning)
        window.close()
        #expect(await waitUntil(each: window.layOut) { !self.feature.isRunning && !self.related.isRunning })
        #expect(feature.startCount == 1)
    }

    /// Looking changes nothing: a module that runs only for its preview is told so before it starts,
    /// and that it is over only after it has stopped.
    @Test func aModuleThatRunsOnlyForItsPreviewIsToldToReadOnly() async {
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        #expect(feature.runs == ["read only", "start"])
        // The module it has a line of is only looked at too.
        #expect(related.isRunning)
        window.close()
        #expect(await waitUntil(each: window.layOut) { !self.feature.isRunning })
        #expect(feature.runs == ["read only", "start", "stop", "for real"])
    }

    /// It is needed for something else while its preview is open, such as an item just added.
    @Test func aModuleNeededForRealIsToldAtOnce() async {
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        var other: ModuleHold? = model.controller.holdRunning([PreviewedFeature.id])
        #expect(feature.runs == ["read only", "start", "for real"])
        withExtendedLifetime(other) {}
        other = nil
        #expect(feature.runs == ["read only", "start", "for real", "read only"])
    }

    /// Welcome runs the modules of the chosen cards, also those that are off, to show what they would look
    /// like. That is only a look until something else needs them.
    @Test func aModuleTriedInWelcomeReadsOnly() {
        model.setModuleEnabled(false, PreviewedFeature.id)
        var tried: ModuleHold? = model.controller.holdRunning([PreviewedFeature.id], evenIfOff: true)
        #expect(feature.runs == ["read only", "start"])
        // A use of it counts only once it is on.
        var used: ModuleHold? = model.controller.holdRunning([PreviewedFeature.id])
        #expect(feature.runs == ["read only", "start"])
        model.setModuleEnabled(true, PreviewedFeature.id)
        #expect(feature.runs == ["read only", "start", "for real"])
        withExtendedLifetime((tried, used)) {}
        used = nil
        #expect(feature.runs == ["read only", "start", "for real", "read only"])
        tried = nil
        #expect(feature.runs.suffix(2) == ["stop", "for real"])
    }

    @Test func thePreviewOfAModuleThatRunsAnywayChangesNothing() async {
        let other = model.controller.holdRunning([PreviewedFeature.id])
        showPreview()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        window.close()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open", "close"] })
        #expect(feature.runs == ["start"])
        withExtendedLifetime(other) {}
    }

    /// Paused, a module waits for resume, and still knows then that it is only looked at.
    @Test func resumedAModuleStillReadsOnly() async {
        model.togglePause()
        showPreview()
        #expect(await waitUntil(each: window.layOut) { !self.model.controller.heldModules.isEmpty })
        model.togglePause()
        #expect(await waitUntil(each: window.layOut) { self.feature.calls == ["open"] })
        #expect(feature.runs == ["read only", "start"])
    }

    /// The preview is the real dropdown: with its title bar's buttons and the lines of other modules.
    @Test func thePreviewHasWhatTheAppGivesADropdown() async throws {
        showPreview()
        let given = try #require(feature.environment)
        #expect(given.command?.title == "Open Something")
        #expect(given.openSettings != nil)
        #expect(given.related.summary(SideFeature.id)?.value == "17%")
        #expect(given.samplingInterval == model.controller.samplingInterval)
        // A key pressed in Settings must not run the picture's command.
        #expect(given.command?.shortcut == nil)
        given.command?.action()
        #expect(!feature.didRunCommand)
    }

    @Test func thePreviewIsAsWideAsItsColumn() {
        showPreview()
        let size = window.contentView?.fittingSize ?? .zero
        #expect(size.width == DropdownPreview.width)
        // 200 points of dropdown at 246/320 of their size.
        #expect(abs(size.height - 200 * 246 / 320) < 1)
    }

}

/// Counts its open details as the real modules do, and logs what it is told.
@MainActor
private final class PreviewedFeature: PlainFeature {
    static let id: FeatureID = "previewed"
    static let displayName: LocalizedStringResource = "Previewed"
    let menuBarItems: [MenuBarItem] = []
    var startsWhilePaused = false
    private(set) var calls: [String] = []
    /// What it was told as a picture in Settings.
    private(set) var previewCalls: [String] = []
    private(set) var startCount = 0
    private(set) var isRunning = false
    /// Its starts and stops, and whether they were only for a look.
    private(set) var runs: [String] = []
    private(set) var wasRunningWhenOpened = false
    private(set) var didRunCommand = false
    /// What the detail view was given last.
    private(set) var environment: DropdownProbe.Given?
    private var openDetails = DetailOpenCount()
    var isDetailOpen: Bool { openDetails.isOpen }

    var relatedModules: [RelatedModule] { [RelatedModule(sectionID: "side", featureID: SideFeature.id)] }
    var menuItems: [DropdownMenuItem] {
        let run = { @MainActor [weak self] in self?.didRunCommand = true }
        return [
            DropdownMenuItem(id: "open", title: "Open Something", shortcut: KeyboardShortcut("o"), action: { run() })
        ]
    }
    var detailView: AnyView {
        AnyView(
            ZStack {
                DropdownProbe { [weak self] in self?.environment = $0 }
                VStack {
                    TextField(text: .constant("inside")) { Text(verbatim: "Inside") }
                    Text(verbatim: "Row").focusable()
                }
            }
            .frame(width: 320, height: 200))
    }
    func start(sampler: Sampler) {
        startCount += 1
        isRunning = true
        runs.append("start")
    }
    func stop() {
        isRunning = false
        runs.append("stop")
    }
    func setReadOnly(_ isReadOnly: Bool) { runs.append(isReadOnly ? "read only" : "for real") }
    func previewDidOpen() {
        previewCalls.append("open")
        detailDidOpen()
    }
    func previewDidClose() {
        previewCalls.append("close")
        detailDidClose()
    }
    func detailDidOpen() {
        calls.append("open")
        wasRunningWhenOpened = isRunning
        openDetails.open()
    }
    func detailDidClose() {
        calls.append("close")
        _ = openDetails.close()
    }
}

/// A grey dropdown that reports what the app gave it.
private struct DropdownProbe: View {
    struct Given {
        let command: DropdownMenuItem?
        let openSettings: (@MainActor () -> Void)?
        let related: RelatedModulesAction
        let samplingInterval: Double
    }

    let report: @MainActor (Given) -> Void
    @Environment(\.dropdownCommand) private var command
    @Environment(\.openModuleSettings) private var openSettings
    @Environment(\.relatedModules) private var related
    @Environment(\.samplingInterval) private var samplingInterval

    var body: some View {
        report(
            Given(command: command, openSettings: openSettings, related: related, samplingInterval: samplingInterval))
        return Color.gray
    }
}
