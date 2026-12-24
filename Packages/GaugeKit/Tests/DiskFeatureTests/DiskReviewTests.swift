import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import SystemKit
import Testing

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

    @Test func readPointsDownAndWritePointsUpAsInTheMenuBar() {
        let symbols = DiskOverview.rateSymbols
        #expect(symbols.read == "arrow.down" && symbols.write == "arrow.up")
    }

    @Test func theSavedReadAndWriteColoursStandWhereTheirRatesDo() async throws {
        let fixture = await fixture([boardStartup])
        fixture.customization.setColor(RGBAColor(hex: "#FF0000FF"), wellID: "read")
        fixture.customization.setColor(RGBAColor(hex: "#0000FFFF"), wellID: "write")
        let lines = DiskMonitor.activityChart.colored(by: fixture.customization.palette).lines
        #expect(lines.first?.color == fixture.customization.palette.color(DiskDropdown.read))
        let row = DiskDriveRow(
            label: "Disk", read: "1 MB/s", write: "1 MB/s",
            readColor: DiskActivity.driveColors(fixture.customization.palette).read,
            writeColor: DiskActivity.driveColors(fixture.customization.palette).write)
        let image = try #require(ViewRenderer.image(of: row.background(Color.white), width: 320, isDark: false))
        var reds: [Int] = []
        var blues: [Int] = []
        for x in 0..<image.pixelsWide {
            for y in 0..<image.pixelsHigh {
                guard let color = image.pixelColor(x: x, y: y) else { continue }
                if color.redComponent > 0.8, color.blueComponent < 0.3 { reds.append(x) }
                if color.blueComponent > 0.8, color.redComponent < 0.3 { blues.append(x) }
            }
        }
        try #require(!reds.isEmpty && !blues.isEmpty)
        #expect(reds.reduce(0, +) / reds.count < blues.reduce(0, +) / blues.count)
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
        #expect(!DiskVolumeRow.isFull(volume("Installer", kind: .diskImage, total: 1000, free: 10)))
        #expect(DiskVolumeRow.isFull(volume("Stick", kind: .external, total: 1000, free: 10)))
    }

    @Test func aShareHasASharesSymbol() {
        #expect(DiskVolumeRow.symbolName(of: boardNAS) == "server.rack")
        #expect(DiskVolumeRow.symbolName(of: boardBackup) == DiskMonitor.symbolName)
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
}
