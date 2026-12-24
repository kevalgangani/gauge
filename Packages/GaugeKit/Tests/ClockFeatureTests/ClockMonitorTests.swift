import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import ClockFeature

/// macOS puts a narrow no-break space before "AM" and "PM".
private func plain(_ text: String?) -> String? {
    text?.replacingOccurrences(of: "\u{202F}", with: " ")
}

@Suite @MainActor struct ClockMonitorTests {
    @Test func onlyTheLocalTimeIsOnByDefaultAndEveryItemKeepsRunningWhilePaused() throws {
        let harness = try ClockHarness(cities: ["America/New_York", "Nowhere/Unknown", "Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let monitor = harness.monitor
        #expect(ClockMonitor.id == "clock")
        #expect(monitor.isAvailable && monitor.startsWhilePaused)
        let items = monitor.menuBarItems
        #expect(items.map(\.id) == ["clock", "clock.city.America/New_York", "clock.city.Asia/Tokyo"])
        #expect(items.map(\.defaultEnabled) == [true, false, false])
        #expect(items.allSatisfy { !$0.dimsWhenPaused && $0.warningRule == nil })
        #expect(items[0].supportedStyles == [.text, .stack, .value])
        #expect(items[1].supportedStyles == [.stack, .text, .value])
        #expect(String(localized: items[0].title) == "Local time")
        #expect(String(localized: items[1].title) == "New York")
        #expect(monitor.historyCharts.isEmpty)
    }

    @Test func theLocalItemShowsTheChosenFormatOverItsCity() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.preferences.format = .dayAndTime
        let reading = try #require(harness.monitor.menuBarItems.first).reading()
        #expect(plain(reading.valueText) == "Wed 9:41 AM")
        #expect(plain(reading.spokenValue) == "Wed 9:41 AM")
        let pair = try #require(reading.pair)
        #expect(pair.top.valueText == "Los Angeles")
        #expect(plain(pair.bottom.valueText) == "9:41 AM")
        #expect(pair.top.symbol.isEmpty && pair.bottom.symbol.isEmpty)
    }

    @Test func aCityItemShowsItsTime() throws {
        let harness = try ClockHarness(cities: ["America/New_York"])
        defer { harness.store.cleanUp() }
        let reading = harness.monitor.menuBarItems[1].reading()
        #expect(plain(reading.valueText) == "12:41 PM")
        #expect(reading.pair?.top.valueText == "New York")
        #expect(plain(reading.pair?.bottom.valueText) == "12:41 PM")
    }

    /// The local time is on top of the dropdown, so the list is the chosen cities alone.
    @Test func worldClocksListTheChosenCities() throws {
        let harness = try ClockHarness(cities: ["America/New_York", "Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        let rows = harness.rows
        #expect(rows.map(\.name) == ["New York", "Tokyo"])
        #expect(rows.map(\.detail) == ["+3 hr", "+17 hr, tomorrow"])
        #expect(rows.map { plain($0.time) } == ["12:41 PM", "2:41 AM"])
        #expect(rows.map(\.isDay) == [true, false])
        #expect(rows.map(\.hour) == [12, 2])
        #expect(rows.map(\.minute) == [41, 41])
    }

    @Test func theTimeFollowsTheTickerWhileRunning() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.start(sampler: Sampler())
        try harness.clock.fire()
        #expect(harness.monitor.model.tickedAt == harness.clock.now)
        #expect(plain(harness.monitor.menuBarItems[0].reading().valueText) == "9:42 AM")
        harness.monitor.stop()
        #expect(harness.clock.pending.isEmpty)
    }

    @Test func aStoppedClockStartsAgain() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.start(sampler: Sampler())
        harness.monitor.stop()
        #expect(harness.monitor.model.tickedAt == nil)
        harness.clock.now += 3600
        harness.monitor.start(sampler: Sampler())
        #expect(harness.clock.pending.count == 1)
        #expect(harness.monitor.model.tickedAt == harness.clock.now)
        harness.monitor.stop()
    }

    @Test func closingTheDropdownLeavesTheMenuBarTicking() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.start(sampler: Sampler())
        harness.monitor.detailDidOpen()
        harness.monitor.detailDidClose()
        #expect(harness.clock.pending.count == 1)
        try harness.clock.fire()
        #expect(harness.monitor.model.tickedAt == harness.clock.now)
        harness.monitor.stop()
    }

    @Test func aTickingClockCanStillBeReleased() throws {
        weak var model: ClockModel?
        do {
            let harness = try ClockHarness()
            defer { harness.store.cleanUp() }
            harness.monitor.start(sampler: Sampler())
            model = harness.monitor.model
        }
        #expect(model == nil)
    }

    /// Stopped, as for a preview in Settings, it still shows the current time.
    @Test func aStoppedClockShowsTheTimeNow() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.clock.now += 3600
        #expect(plain(harness.monitor.menuBarItems[0].reading().valueText) == "10:41 AM")
    }

    @Test func anOpenDropdownTicksUntilItCloses() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.detailDidOpen()
        #expect(harness.clock.pending.count == 1)
        harness.monitor.detailDidClose()
        #expect(harness.clock.pending.isEmpty)
    }

    private func secondsToTheNextTick(_ harness: ClockHarness) throws -> TimeInterval {
        try #require(harness.clock.pending.first).date.timeIntervalSince(harness.clock.now)
    }

    /// Only a second hand on screen needs a tick a second.
    @Test func anOpenDropdownTicksEverySecondOnlyForTheSecondHand() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.start(sampler: Sampler())
        #expect(try secondsToTheNextTick(harness) == 48)
        harness.monitor.detailDidOpen()
        #expect(try secondsToTheNextTick(harness) == 1)
        harness.preferences.overviewStyle = .ring
        #expect(try secondsToTheNextTick(harness) == 48)
        harness.preferences.overviewStyle = .face
        harness.monitor.detailDidClose()
        #expect(try secondsToTheNextTick(harness) == 48)
        harness.monitor.stop()
    }

    /// The small face in Combined has no second hand, whether its block is open or not. The module's whole
    /// dropdown, which takes its place, has one.
    @Test func inCombinedItTicksEachMinute() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.summaryDidOpen()
        #expect(try secondsToTheNextTick(harness) == 48)
        harness.monitor.detailDidOpen()
        #expect(try secondsToTheNextTick(harness) == 48)
        harness.monitor.summaryDidClose()
        #expect(try secondsToTheNextTick(harness) == 1)
        harness.monitor.summaryDidOpen()
        harness.monitor.detailDidClose()
        #expect(try secondsToTheNextTick(harness) == 48)
        harness.monitor.summaryDidClose()
        #expect(harness.clock.pending.isEmpty)
    }

    /// Seconds are the menu bar's: an open ring shows none.
    @Test func aRingNotInTheMenuBarTicksEachMinute() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.preferences.showsSeconds = true
        harness.preferences.overviewStyle = .ring
        harness.monitor.detailDidOpen()
        #expect(try secondsToTheNextTick(harness) == 48)
        harness.monitor.detailDidClose()
    }

    @Test func theDropdownOpensOnTheCurrentMonth() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.model.month.step(by: 3, today: harness.clock.now, calendar: ClockFixtures.calendar(.gmt))
        harness.monitor.detailDidOpen()
        #expect(harness.monitor.model.month.isCurrent(today: harness.clock.now, calendar: ClockFixtures.calendar(.gmt)))
        harness.monitor.detailDidClose()
    }

    @Test func secondsTickEverySecond() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        harness.monitor.start(sampler: Sampler())
        harness.preferences.showsSeconds = true
        #expect(plain(harness.monitor.menuBarItems[0].reading().valueText) == "9:41:12 AM")
        let timer = try #require(harness.clock.pending.first)
        #expect(timer.date.timeIntervalSince(harness.clock.now) == 1)
        harness.monitor.stop()
    }

    @Test func changingTheCitiesReportsTheItemsChanged() throws {
        let harness = try ClockHarness()
        defer { harness.store.cleanUp() }
        var changes = 0
        harness.monitor.observeMenuBarItems { changes += 1 }
        harness.preferences.showsSeconds = true
        #expect(changes == 0)
        harness.preferences.cities = ["Asia/Tokyo"]
        #expect(changes == 1)
    }

    @Test func onlyTheLocalItemHasOptions() throws {
        let harness = try ClockHarness(cities: ["Asia/Tokyo"])
        defer { harness.store.cleanUp() }
        #expect(harness.monitor.settingsRows(in: .itemOptions(itemID: "clock")) != nil)
        #expect(harness.monitor.settingsRows(in: .itemOptions(itemID: "clock.city.Asia/Tokyo")) == nil)
        #expect(ClockDropdown.colorWells.map(\.id) == ["today", DropdownColorWell.sectionTitles.id])
    }
}
