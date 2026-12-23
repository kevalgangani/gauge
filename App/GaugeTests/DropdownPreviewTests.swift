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
///
/// Serialized because every test shares one stable defaults suite, cleared in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class DropdownPreviewTests {
    private let defaults: UserDefaults
    private let feature = PreviewedFeature()
    private let model: SettingsModel
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered,
        defer: false)

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
        let settings = SettingsStore(defaults: defaults)
        let sampler = Sampler()
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        model = SettingsModel(
            features: [feature], settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
    }

    isolated deinit {
        window.close()
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.DropdownPreviewTests"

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
        #expect(await settles { self.feature.calls == ["open"] })
        // Another tab takes its place.
        window.contentView = NSHostingView(rootView: Text(verbatim: "Alerts"))
        #expect(await settles { self.feature.calls == ["open", "close"] })
        window.close()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(feature.calls == ["open", "close"])
    }

    /// Closing the Settings window keeps its views, for when it is opened again.
    @Test func closingTheWindowClosesTheDetail() async {
        showPreview()
        #expect(await settles { self.feature.calls == ["open"] })
        window.close()
        #expect(await settles { self.feature.calls == ["open", "close"] })
        window.orderFrontRegardless()
        #expect(await settles { self.feature.calls == ["open", "close", "open"] })
    }

    /// Covered by another window, or on another Space, nobody sees what is read for it.
    @Test func whileTheWindowIsCoveredNothingIsRead() async {
        showPreview()
        #expect(await settles { self.feature.calls == ["open"] })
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
        #expect(await settles { self.feature.calls == ["open", "open"] })
        window.close()
        #expect(await settles { self.feature.calls == ["open", "open", "close"] })
        #expect(feature.isDetailOpen)
        feature.detailDidClose()
        #expect(!feature.isDetailOpen)
    }

    /// Paused, a dropdown opens on the last values and nothing is read for it; the preview too.
    @Test func whilePausedOrOffNothingIsRead() async {
        model.togglePause()
        showPreview()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(feature.calls.isEmpty)
        model.togglePause()
        #expect(await settles { self.feature.calls == ["open"] })
        model.setModuleEnabled(false, PreviewedFeature.id)
        #expect(await settles { self.feature.calls == ["open", "close"] })
    }

    @Test func thePreviewIsAsWideAsItsColumn() {
        showPreview()
        let size = window.contentView?.fittingSize ?? .zero
        #expect(size.width == DropdownPreview.width)
        // 200 points of dropdown at 246/320 of their size.
        #expect(abs(size.height - 200 * 246 / 320) < 1)
    }

    private func settles(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
}

/// Counts its open details as the real modules do, and logs what it is told.
@MainActor
private final class PreviewedFeature: Feature {
    static let id: FeatureID = "previewed"
    static let displayName: LocalizedStringResource = "Previewed"
    static let symbolName = "circle"
    let isAvailable = true
    let menuBarItems: [MenuBarItem] = []
    private(set) var calls: [String] = []
    private var openDetails = DetailOpenCount()
    var isDetailOpen: Bool { openDetails.isOpen }

    var detailView: AnyView {
        AnyView(
            ZStack {
                Color.gray
                VStack {
                    TextField(text: .constant("inside")) { Text(verbatim: "Inside") }
                    Text(verbatim: "Row").focusable()
                }
            }
            .frame(width: 320, height: 200))
    }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {
        calls.append("open")
        openDetails.open()
    }
    func detailDidClose() {
        calls.append("close")
        _ = openDetails.close()
    }
}
