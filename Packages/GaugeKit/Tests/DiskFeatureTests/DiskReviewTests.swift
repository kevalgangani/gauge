import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import SystemKit
import Testing
import os

@testable import DiskFeature
@testable import GaugeUI

/// What the review of Disk found nothing to notice.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct DiskReviewTests {
    private func press(_ label: String, in view: HostedView) async throws {
        let found = try await view.elements()
        let button = try #require(found.first { $0.isButton && $0.label == label }, "\(found.map(\.spoken))")
        button.press()
    }

    private func wait(until done: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    private func fixture(_ list: [Volume]) async -> DiskFixture {
        let fixture = DiskFixture(list)
        await fixture.read()
        return fixture
    }

    @Test func combinedsSummaryShowsBothRatesOnOneLine() async throws {
        let fixture = await fixture([boardStartup])
        let spoken = try await fixture.spoken(fixture.monitor.combinedSummary)
        let text = spoken.joined(separator: " | ")
        #expect(text.contains("Read / write") && text.contains("1.8 MB/s / 344 kB/s"), "\(text)")
        #expect(text.contains("382.3 GB"), "\(text)")
    }

    /// The overview against one drawn here with the arrows of the menu bar item.
    @Test func readPointsDownAndWritePointsUpAsInTheMenuBar() async throws {
        let fixture = await fixture([boardStartup])
        let drawn = try picture(DiskOverview(model: fixture.monitor.model))
        func expected(read: String, write: String) throws -> Data {
            let rows = [
                OverviewRow(
                    id: "free", symbolName: DiskMonitor.symbolName, value: "382.3 GB",
                    label: "Free of 994.7 GB"),
                OverviewRow(id: "read", symbolName: read, value: "1.8 MB/s", label: "Read"),
                OverviewRow(id: "write", symbolName: write, value: "344 kB/s", label: "Write"),
            ]
            let color = DropdownPalette().color(DiskDropdown.used)
            return try picture(
                OverviewSection(rows: rows) {
                    RingView(
                        parts: [RingPart(fraction: boardStartup.usedFraction ?? 0, color: color)], valueText: "62%",
                        label: "Disk used")
                })
        }
        #expect(try drawn == expected(read: "arrow.down", write: "arrow.up"))
        #expect(try drawn != expected(read: "arrow.up", write: "arrow.down"))
    }

    /// In the drawn row of a drive, the dot of the read colour stands before the other.
    @Test func theSavedReadAndWriteColoursStandWhereTheirRatesDo() async throws {
        let fixture = await fixture([boardStartup])
        let palette = DropdownPalette(overrides: [
            "read": RGBAColor(red: 1, green: 0, blue: 0), "write": RGBAColor(red: 0, green: 0, blue: 1),
        ])
        let section = DiskActivity(model: fixture.monitor.model, mode: .perDisk, showsRates: false)
            .environment(\.dropdownPalette, palette)
        let image = try #require(ViewRenderer.image(of: section.background(Color.white), width: 320, isDark: false))
        var reds: [Int] = []
        var blues: [Int] = []
        // The drive's row is the last thing in the section.
        for y in (image.pixelsHigh - 60)..<image.pixelsHigh {
            for x in 0..<image.pixelsWide {
                guard let color = image.pixelColor(x: x, y: y) else { continue }
                if color.redComponent > 0.8, color.greenComponent < 0.3, color.blueComponent < 0.3 { reds.append(x) }
                if color.blueComponent > 0.8, color.redComponent < 0.3, color.greenComponent < 0.3 { blues.append(x) }
            }
        }
        try #require(!reds.isEmpty && !blues.isEmpty, "\(reds.count) \(blues.count)")
        #expect((reds.max() ?? 0) < (blues.min() ?? 0))
    }

    /// What a view draws, as bytes.
    private func picture(_ view: some View) throws -> Data {
        let image = try #require(ViewRenderer.image(of: view.background(Color.white), width: 320, isDark: false))
        return try #require(image.representation(using: .png, properties: [:]))
    }

    /// The pixels where a row's symbol stands.
    private func symbol(of view: some View) throws -> [String] {
        let image = try #require(ViewRenderer.image(of: view.background(Color.white), width: 320, isDark: false))
        return (0..<40).flatMap { x in
            (0..<40).map { y in image.pixelColor(x: x, y: y)?.description ?? "" }
        }
    }

    @Test func aFailedOrLockedMountSaysWhy() async throws {
        let fixture = DiskFixture(failures: [.locked])
        fixture.customization.setShown(true, sectionID: "notMounted")
        await fixture.read()
        let view = HostedView(fixture.monitor.detailView)
        try await press("Mount Archive", in: view)
        let message = "“Archive” is encrypted. Unlock it in Disk Utility first."
        let found = try await view.elements(until: { $0.contains { $0.spoken == message } })
        #expect(found.contains { $0.spoken == message }, "\(found.map(\.spoken))")
    }

    @Test func aDiskImageIsCalledOne() async throws {
        let image = volume("Installer", kind: .diskImage, total: 1000, free: 10)
        let fixture = await fixture([boardStartup, image])
        let spoken = try await fixture.spoken()
        #expect(spoken.contains { $0.hasPrefix("Installer, ") && $0.contains("Disk Image") }, "\(spoken)")
    }

    @Test func aDiskImageIsNeverRed() {
        let actions = DiskActions(model: DiskFixture().monitor.model, system: FakeVolumeActions())
        func red(_ kind: VolumeKind) -> Int {
            let row = DiskVolumeRow(volume: volume("Full", kind: kind, total: 1000, free: 10), actions: actions)
            return pixels(of: row) { red, green, blue in red > 0.8 && green < 0.4 && blue < 0.4 }
        }
        #expect(red(.external) > 0)
        #expect(red(.diskImage) == 0)
    }

    @Test func aShareHasASharesSymbol() throws {
        let actions = DiskActions(model: DiskFixture().monitor.model, system: FakeVolumeActions())
        func row(symbolName: String) -> some View {
            BarRow(name: "Studio NAS", value: "2.9 TB free", fraction: 0.6, color: .blue, symbolName: symbolName)
        }
        let drawn = try symbol(of: DiskVolumeRow(volume: boardNAS, actions: actions))
        #expect(try drawn == symbol(of: row(symbolName: "server.rack")))
        #expect(try drawn != symbol(of: row(symbolName: DiskMonitor.symbolName)))
    }

    @Test func whileADiskEjectsItsButtonGivesWayToASpinner() async throws {
        let (gate, release) = AsyncStream<Void>.makeStream()
        let system = FakeVolumeActions(gate: gate)
        let fixture = await fixture([boardStartup, boardBackup])
        let actions = DiskActions(model: fixture.monitor.model, system: system)
        let section = DiskVolumesSection(
            title: "Disks", volumes: [boardBackup], loadState: .ready, actions: actions)
        let view = HostedView(section)
        try await press("Eject Backup", in: view)
        try await wait { actions.states[boardBackup.id] == .working }
        let found = try await view.elements(until: { !$0.contains { $0.label == "Eject Backup" } })
        #expect(!found.contains { $0.label == "Eject Backup" }, "\(found.map(\.spoken))")
        #expect(found.contains { $0.role == NSAccessibility.Role.busyIndicator.rawValue }, "\(found.map(\.role))")
        release.finish()
    }

    @Test func rowsFromBeforeRepeatedFailuresAreDimmed() {
        func dark(_ state: LoadState) -> Int {
            let actions = DiskActions(model: DiskFixture().monitor.model, system: FakeVolumeActions())
            let section = DiskVolumesSection(title: "Disks", volumes: [boardBackup], loadState: state, actions: actions)
            return pixels(of: section) { red, green, blue in red < 0.35 && green < 0.35 && blue < 0.35 }
        }
        #expect(dark(.unavailable) < dark(.ready))
    }

    @Test func aListThatCannotBeReadShowsNoDataAndNoSpinner() async throws {
        let actions = DiskActions(model: DiskFixture().monitor.model, system: FakeVolumeActions())
        let section = DiskVolumesSection(title: "Disks", volumes: [], loadState: .unavailable, actions: actions)
        let found = try await HostedView(section).elements()
        #expect(found.contains { $0.spoken.contains("No data") }, "\(found.map(\.spoken))")
        #expect(!found.contains { $0.role == NSAccessibility.Role.busyIndicator.rawValue })
    }

    @Test func theRingWithoutAReadingSaysNoData() async throws {
        let model = DiskModel(reader: FakeDiskReader())
        await model.sample()
        let found = try await HostedView(DiskOverview(model: model)).elements()
        #expect(
            found.contains { $0.spoken.hasPrefix("Disk used") && $0.spoken.contains("No data") },
            "\(found.map(\.spoken))")
    }

    @Test func aClosedWindowIsNoticed() async throws {
        let fixture = DiskFixture(failures: [.notPermitted])
        await fixture.read()
        let view = HostedView(fixture.monitor.detailView)
        try await press("Eject Backup", in: view)
        let actions = fixture.monitor.actions
        try await wait { actions.states["/Volumes/Backup"] != .working && !fixture.system.calls.isEmpty }
        #expect(!fixture.monitor.actions.states.isEmpty)
        view.window.orderBack(nil)
        view.window.orderOut(nil)
        #expect(fixture.monitor.actions.states.isEmpty)
    }

    /// Thirty times "Installer" is no list to choose from.
    @Test func addItemOffersMountedOrChosenVolumesOnly() async {
        let fixture = DiskFixture([boardStartup, volume("Stick", kind: .external, uuid: "U-STICK")])
        fixture.monitor.preferences.knownVolumes = ["U-OLD": "Installer", "U-AWAY": "Away"]
        fixture.settings.setEnabled(true, itemID: "disk.volume.U-AWAY")
        await fixture.read()
        let volumes = fixture.monitor.menuBarItems.filter { $0.id.hasPrefix("disk.volume.") }
        #expect(volumes.map(\.id) == ["disk.volume.U-AWAY", "disk.volume.U-OLD", "disk.volume.U-STICK"])
        #expect(volumes.map(\.isOfferedToAdd) == [true, false, true])
    }

    @Test func aChosenDiskImageHasNoLimit() async {
        let fixture = DiskFixture([
            boardStartup, volume("Image", kind: .diskImage, uuid: "U-IMAGE"),
            volume("Stick", kind: .external, uuid: "U-STICK"),
        ])
        fixture.settings.setEnabled(true, itemID: "disk.volume.U-IMAGE")
        fixture.settings.setEnabled(true, itemID: "disk.volume.U-STICK")
        await fixture.read()
        let limited = fixture.monitor.menuBarItems.filter { $0.warningRule != nil }.map(\.id)
        #expect(!limited.contains("disk.volume.U-IMAGE"), "\(limited)")
        #expect(limited.contains("disk.volume.U-STICK"), "\(limited)")
    }

    /// Monitoring is paused: nothing tells the feature that its dropdown opened.
    @Test func aPausedDropdownReadsWhatWasNeverRead() async throws {
        let named = volume("Stick", kind: .external, total: 0, free: 0, uuid: "U-STICK", measured: false)
        let stick = volume("Stick", kind: .external, total: 1000, free: 250, uuid: "U-STICK")
        let reader = FakeDiskReader(
            volumes: [
                .success(volumes([boardStartup, named], at: 0)), .success(volumes([boardStartup, stick], at: 1)),
            ])
        let store = TestDefaults()
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: DiskPreferences(defaults: store.defaults))
        await monitor.model.listVolumes(measuringAll: false)
        let view = HostedView(monitor.detailView)
        let found = try await view.elements(until: { $0.contains { $0.spoken.contains("250 bytes free") } })
        #expect(found.contains { $0.spoken.contains("250 bytes free") }, "\(found.map(\.spoken))")
        #expect(reader.volumesReadCount == 2)
    }

    @Test func anImageThatIsAwayStillHasNoLimit() async {
        let fixture = DiskFixture([boardStartup, volume("Image", kind: .diskImage, uuid: "U-IMAGE")])
        fixture.settings.setEnabled(true, itemID: "disk.volume.U-IMAGE")
        await fixture.read()
        let later = DiskMonitor(
            reader: FakeDiskReader(), volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: fixture.settings, preferences: DiskPreferences(defaults: fixture.store.defaults))
        let item = later.menuBarItems.first { $0.id == "disk.volume.U-IMAGE" }
        #expect(item != nil && item?.warningRule == nil && item?.isPresent == false)
    }

    /// The list hangs on another disk from the first read after the eject.
    @Test func aStuckDiskDoesNotKeepAnotherEjectSpinning() async throws {
        let release = DispatchSemaphore(value: 0)
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let reader = FakeDiskReader(
            volumes: (0..<4).map { .success(volumes([boardStartup, boardBackup, boardNAS], at: $0)) },
            listGate: {
                let call = calls.withLock {
                    $0 += 1
                    return $0
                }
                if call > 1 { release.wait() }
            })
        let model = DiskModel(reader: reader, patience: .milliseconds(20))
        model.isDetailOpen = true
        await model.sample()
        let actions = DiskActions(model: model, system: FakeVolumeActions(), settleDelay: .zero)
        let eject = try #require(actions.eject(boardBackup.id))
        let finished = OSAllocatedUnfairLock(initialState: false)
        Task {
            await eject.value
            finished.withLock { $0 = true }
        }
        #expect(await waitUntil(timeout: .seconds(5)) { finished.withLock { $0 } })
        #expect(actions.states.isEmpty)
        #expect(model.volumes.map(\.name) == ["Macintosh HD", "Studio NAS"])
        for _ in 0..<4 { release.signal() }
    }

    @Test func aTickDoesNotWaitForAVolumeList() async {
        let release = DispatchSemaphore(value: 0)
        let reader = FakeDiskReader(
            volumes: [.success(volumes([boardStartup], at: 0))], listGate: { release.wait() })
        let store = TestDefaults()
        let monitor = DiskMonitor(
            reader: reader, volumeActions: FakeVolumeActions(), notificationCenter: NotificationCenter(),
            settings: SettingsStore(defaults: store.defaults),
            preferences: DiskPreferences(defaults: store.defaults))
        monitor.model.isDetailOpen = true
        let clock = ContinuousClock()
        // The model waits a second for a list before it goes on without it.
        let taken = await clock.measure { await monitor.tick() }
        #expect(taken < .milliseconds(900), "\(taken)")
        release.signal()
        #expect(await waitUntil { !monitor.model.volumes.isEmpty })
    }
}
