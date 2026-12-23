import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins Pause Monitoring: the sampler stops and running features are paused, dropdowns open
/// on the last values without sampling, and resuming resumes the features in place from a
/// fresh baseline. A feature turned on while paused starts only on resume.
@MainActor
@Suite(.serialized)
final class MonitoringPauseTests {
    private let defaults: UserDefaults
    private let settings: SettingsStore

    init() {
        defaults = UserDefaults(suiteName: Self.suiteName) ?? .standard
        defaults.removePersistentDomain(forName: Self.suiteName)
        settings = SettingsStore(defaults: defaults)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.MonitoringPauseTests"

    @Test func pausingStopsTheSamplerAndResumingResumesRunningFeatures() {
        let sampler = Sampler(interval: .seconds(60))
        let feature = CountingFeature()
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: sampler, activator: SilentActivator())
        controller.reload()
        sampler.start()
        #expect(controller.pause.isPaused == false)

        controller.pause.toggle()
        #expect(controller.pause.isPaused)
        #expect(!sampler.isRunning)
        #expect(feature.stopCount == 0)
        #expect(feature.pauses == [true])

        controller.pause.toggle()
        #expect(!controller.pause.isPaused)
        #expect(sampler.isRunning)
        // Resumed in place, not stopped and started (which would forget what it knew), from a
        // fresh baseline so the first value isn't averaged over the pause.
        #expect(feature.pauses == [true, false])
        #expect(feature.baselineResets == 1)
        #expect(feature.stopCount == 0)
        #expect(feature.startCount == 1)
        sampler.stop()
    }

    /// A module turned on while paused samples and looks up nothing until resume.
    @Test func aFeatureTurnedOnWhilePausedStartsOnResume() {
        let sampler = Sampler(interval: .seconds(60))
        let feature = CountingFeature()
        settings.setModuleEnabled(false, CountingFeature.id)
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: sampler, activator: SilentActivator())
        controller.reload()
        controller.pause.toggle()
        settings.setModuleEnabled(true, CountingFeature.id)
        controller.reload()
        #expect(feature.startCount == 0)
        controller.pause.toggle()
        #expect(feature.startCount == 1)
        #expect(feature.pauses.isEmpty)
        sampler.stop()
    }

    /// Turned on and off again while paused, it never starts.
    @Test func aFeatureTurnedOnAndOffWhilePausedNeverStarts() {
        let sampler = Sampler(interval: .seconds(60))
        let feature = CountingFeature()
        settings.setModuleEnabled(false, CountingFeature.id)
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: sampler, activator: SilentActivator())
        controller.reload()
        controller.pause.toggle()
        settings.setModuleEnabled(true, CountingFeature.id)
        controller.reload()
        settings.setModuleEnabled(false, CountingFeature.id)
        controller.reload()
        controller.pause.toggle()
        #expect(feature.startCount == 0)
        #expect(feature.stopCount == 0)
        sampler.stop()
    }

    /// A feature that acts rather than monitors starts at once, and is told when it's turned off.
    @Test func aFeatureThatStartsWhilePausedDoesNotWaitForResume() {
        let sampler = Sampler(interval: .seconds(60))
        let feature = CountingFeature()
        feature.startsWhilePaused = true
        settings.setModuleEnabled(false, CountingFeature.id)
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: sampler, activator: SilentActivator())
        controller.reload()
        controller.pause.toggle()
        settings.setModuleEnabled(true, CountingFeature.id)
        controller.reload()
        #expect(feature.startCount == 1)
        settings.setModuleEnabled(false, CountingFeature.id)
        controller.reload()
        #expect(feature.stopCount == 1)
        controller.pause.toggle()
        #expect(feature.startCount == 1)
        sampler.stop()
    }

    @Test func dropdownsOpenWithoutSamplingWhilePaused() async {
        let feature = CountingFeature()
        let controller = StatusBarController(
            features: [feature], settings: settings, sampler: Sampler(), activator: SilentActivator())
        controller.reload()
        try? await Task.sleep(for: .milliseconds(300))
        controller.pause.toggle()
        controller.toggleDropdown(itemID: CountingFeature.itemID)
        #expect(await settles { controller.shownDropdownIDs == [CountingFeature.itemID] })
        #expect(feature.openCount == 0)
        controller.toggleDropdown(itemID: CountingFeature.itemID)
        #expect(await settles { controller.shownDropdownIDs.isEmpty })
        #expect(feature.closeCount == 0)
        controller.pause.toggle()
    }

    /// Pause Monitoring is in the menu a right click opens.
    @Test func menuItemNamesTheNextAction() {
        let titles = [false, true].map { isPaused in
            StatusItemMenu.entries(command: nil, choices: [], selected: nil, isPaused: isPaused, itemTitle: "CPU")
                .map(\.title)
        }
        #expect(titles[0].contains("Pause Monitoring") && !titles[0].contains("Resume Monitoring"))
        #expect(titles[1].contains("Resume Monitoring") && !titles[1].contains("Pause Monitoring"))
    }

    /// Waits up to two seconds, letting the run loop turn, for `condition` to hold.
    private func settles(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
}

/// A feature that counts its lifecycle calls.
@MainActor
private final class CountingFeature: Feature {
    static let id: FeatureID = "counting"
    static let displayName: LocalizedStringResource = "Counting"
    static let symbolName = "circle"
    static let itemID = "counting.item"

    let isAvailable = true
    var startsWhilePaused = false
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var openCount = 0
    private(set) var closeCount = 0
    private(set) var pauses: [Bool] = []
    private(set) var baselineResets = 0

    var menuBarItems: [MenuBarItem] {
        let item = MenuBarItem(
            id: Self.itemID, title: Self.displayName, caption: Self.displayName, symbolName: Self.symbolName,
            tint: .gray, defaultEnabled: true,
            reading: { MenuBarReading(valueText: "1", fraction: nil, warningValue: nil) })
        return [item]
    }

    var detailView: AnyView { AnyView(Color.clear.frame(width: 100, height: 40)) }
    var settingsView: AnyView? { nil }
    func start(sampler: Sampler) { startCount += 1 }
    func stop() { stopCount += 1 }
    func setPaused(_ paused: Bool) { pauses.append(paused) }
    func resetBaseline() { baselineResets += 1 }
    func detailDidOpen() { openCount += 1 }
    func detailDidClose() { closeCount += 1 }
}

/// Opens dropdowns without activating the test host or moving focus.
@MainActor
private final class SilentActivator: DropdownActivating {
    func activateApp() {}
    func makeKey(_ window: NSWindow?) {}
    func returnFocus() {}
}
