import AppKit
import Foundation
import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import KeepAwakeFeature

/// Pins the module: its ids, what turns it off, the shortcut and the menu bar item.
@MainActor @Suite struct KeepAwakeMonitorTests {
    // MARK: Identity

    @Test func idsAreStableAndTheItemIsOffByDefault() throws {
        let monitor = try Harness().monitor
        #expect(KeepAwakeMonitor.id == "keepAwake")
        #expect(monitor.menuBarItems.map(\.id) == ["keepAwake"])
        #expect(monitor.menuBarItems.map(\.defaultEnabled) == [false])
        #expect(monitor.shortcuts.map(\.id) == ["keepAwake.toggle"])
        #expect(monitor.historyCharts.isEmpty)
        #expect(monitor.historyValues().isEmpty)
    }

    @Test func symbolsExist() {
        for name in [KeepAwakeMonitor.symbolName, KeepAwakeMonitor.offSymbolName] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    // MARK: What turns it off

    /// The app stops a module when its last item or the module is turned off.
    @Test func turningOffTheItemOrModuleEndsIt() throws {
        let test = try Harness()
        test.model.turnOn(.untilTurnedOff)
        test.monitor.stop()
        #expect(!test.model.isOn)
        #expect(test.isIdle)
        // Turned on again, the item starts off.
        test.monitor.start(sampler: test.sampler)
        #expect(!test.model.isOn)
        #expect(test.isIdle)
    }

    @Test func quittingGaugeEndsIt() throws {
        let test = try Harness()
        test.model.turnOn(.fiveHours)
        test.notifications.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(!test.model.isOn)
        #expect(test.isIdle)
    }

    /// Without an item nothing would show that the Mac is kept awake.
    @Test func doesNotTurnOnWithoutAnItem() throws {
        let test = try Harness(isStarted: false)
        test.monitor.shortcuts.first?.action()
        test.model.turnOn(.oneHour)
        #expect(!test.model.isOn)
        #expect(test.sleep.requests.isEmpty)
        #expect(test.isIdle)
    }

    // MARK: Pause Monitoring

    @Test func pausingMonitoringNeitherEndsItNorStopsItsChecks() throws {
        let test = try Harness(battery: .inUse(50))
        #expect(test.monitor.startsWhilePaused)
        test.model.turnOn(.oneHour)
        test.monitor.setPaused(true)
        #expect(test.sleep.heldKinds == [.system])
        test.clock.advance(by: .minutes(10))
        #expect(test.model.timeLeft == .minutes(50))
        test.power.set(.inUse(20))
        #expect(!test.model.isOn)
        #expect(test.model.notice == .stoppedForBattery(percent: 20))
    }

    @Test func resumingMonitoringLeavesItOn() throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        test.monitor.setPaused(true)
        test.monitor.resetBaseline()
        test.monitor.setPaused(false)
        #expect(test.model.timeLeft == .minutes(60))
        #expect(test.sleep.requests == [.system])
    }

    /// The shared sampler, which Pause Monitoring stops, isn't used.
    @Test func doesNotUseTheSampler() throws {
        let test = try Harness()
        test.sampler.start()
        let reads = test.power.readCount
        test.sampler.stop()
        test.sampler.start()
        #expect(test.power.readCount == reads)
        test.sampler.stop()
    }

    // MARK: Shortcut and notice

    @Test func theShortcutTurnsItOnUntilTurnedOffAndOff() throws {
        let test = try Harness()
        let toggle = try #require(test.monitor.shortcuts.first)
        toggle.action()
        #expect(test.model.duration == .untilTurnedOff)
        toggle.action()
        #expect(!test.model.isOn)
        test.model.turnOn(.oneHour)
        toggle.action()
        #expect(!test.model.isOn)
        #expect(test.sleep.mostHeld == 1)
        #expect(test.isIdle)
    }

    @Test func theNoticeStaysUntilTheDropdownCloses() throws {
        let test = try Harness(battery: .inUse(5))
        test.model.turnOn(.oneHour)
        test.monitor.detailDidOpen()
        #expect(test.model.notice == .batteryTooLow(percent: 5))
        // Its own dropdown closes while Combined still shows it.
        test.monitor.summaryDidOpen()
        test.monitor.detailDidClose()
        #expect(test.model.notice == .batteryTooLow(percent: 5))
        test.monitor.summaryDidClose()
        #expect(test.model.notice == nil)
    }

    @Test func aBatteryFoundAfterStartupIsNoticed() throws {
        let test = try Harness(battery: nil)
        #expect(!test.model.hasBattery)
        test.power.set(.inUse(70))
        test.monitor.detailDidOpen()
        #expect(test.model.hasBattery)
    }

    // MARK: Menu bar

    @Test func theCupFillsAndShowsTheTimeLeft() throws {
        let test = try Harness()
        var reading = KeepAwakeMonitor.menuBarReading(test.model)
        #expect(reading.symbolName == "cup.and.saucer")
        #expect(reading.valueLayout == .symbolOnly)
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "Off")

        test.model.turnOn(.untilTurnedOff)
        reading = KeepAwakeMonitor.menuBarReading(test.model)
        #expect(reading.symbolName == "cup.and.saucer.fill")
        #expect(reading.valueLayout == .symbolOnly)
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == "On")

        test.model.turnOn(.twoHours)
        test.clock.advance(by: .minutes(55))
        reading = KeepAwakeMonitor.menuBarReading(test.model)
        #expect(reading.symbolName == "cup.and.saucer.fill")
        #expect(reading.valueLayout == .symbolAndText)
        #expect(reading.valueText == KeepAwakeText.time(.minutes(65)))
        #expect(MenuBarLabel.accessibilityValueText(for: reading) == KeepAwakeText.spokenTime(.minutes(65)))
    }

    /// Every minute of the longest time, drawn as the menu bar draws it.
    @Test func theItemKeepsItsWidthWhileTheTimeCountsDown() throws {
        let test = try Harness()
        let item = try #require(test.monitor.menuBarItems.first)
        let options = MenuBarOptions(style: .value, showValue: true, warningEnabled: false, warningThreshold: 0)
        test.model.turnOn(.fiveHours)
        var widths: Set<CGFloat> = []
        var texts: Set<String> = []
        while test.model.isOn {
            let reading = item.reading()
            texts.insert(reading.valueText ?? "")
            let label = MenuBarLabel(item: item, reading: reading, options: options)
            widths.insert(NSHostingView(rootView: label).fittingSize.width)
            test.clock.advance(by: .minutes(1))
        }
        #expect(texts.count == 300)
        #expect(widths.count == 1, "\(widths.sorted())")
    }
}
