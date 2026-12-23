import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import DiskFeature

/// Presses the drawn buttons of the Disk dropdown, on a fake: no disk is touched.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct DiskVolumeButtonTests {
    private func button(_ label: String, in view: HostedView) async throws -> AccessibilityElement {
        try #require(try await view.elements().first { $0.isButton && $0.label == label })
    }

    /// Presses `button` and waits until `tookEffect`: the work it starts runs once the test lets go.
    private func press(
        _ label: String, in view: HostedView, until tookEffect: () -> Bool
    ) async throws {
        try await button(label, in: view).press()
        let deadline = ContinuousClock.now + .seconds(10)
        while !tookEffect(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func element(
        in view: HostedView, _ condition: (AccessibilityElement) -> Bool
    ) async throws -> AccessibilityElement {
        try #require(try await view.elements(until: { $0.contains(where: condition) }).first(where: condition))
    }

    @Test func aBusyDiskSaysSoUnderItsOwnRow() async throws {
        let fixture = DiskFixture(failures: [.inUse(pid: nil, mountPoint: nil)])
        await fixture.read()
        let view = HostedView(fixture.monitor.detailView)
        try await press("Eject Backup", in: view) { !fixture.system.calls.isEmpty }
        #expect(fixture.system.calls == [.eject("/Volumes/Backup")])
        let message = "“Backup” is in use. Close its files, then try again."
        _ = try await element(in: view) { $0.spoken == message }
        try await view.resizeToFit()
        let found = try await view.elements()
        let backup = try #require(found.first { $0.spoken.hasPrefix("Backup, ") })
        let share = try #require(found.first { $0.spoken.hasPrefix("Studio NAS, ") })
        let shown = try #require(found.first { $0.spoken == message })
        // Screen coordinates grow upwards.
        #expect(shown.frame.maxY <= backup.frame.minY, "\(shown.frame) \(backup.frame)")
        #expect(shown.frame.minY >= share.frame.maxY, "\(shown.frame) \(share.frame)")
    }

    @Test func ejectingADiskWithMoreVolumesAsksFirst() async throws {
        let photos = volume("Photos", kind: .external, driveID: 3)
        let music = volume("Music", kind: .external, driveID: 3)
        let fixture = DiskFixture([boardStartup, photos, music])
        await fixture.read()
        let view = HostedView(fixture.monitor.detailView)
        let question = "Also ejects “Music”, on the same disk."
        try await button("Eject Photos", in: view).press()
        _ = try await element(in: view) { $0.spoken == question }
        try await button("Cancel", in: view).press()
        #expect(fixture.monitor.actions.states.isEmpty && fixture.system.calls.isEmpty)
        try await button("Eject Photos", in: view).press()
        _ = try await element(in: view) { $0.label == "Eject All" }
        try await press("Eject All", in: view) { !fixture.system.calls.isEmpty }
        #expect(fixture.system.calls == [.eject("/Volumes/Photos")])
    }

    @Test func aShareIsDisconnectedAndAPartitionMounted() async throws {
        let fixture = DiskFixture()
        fixture.customization.setShown(true, sectionID: "notMounted")
        await fixture.read()
        let view = HostedView(fixture.monitor.detailView)
        try await press("Disconnect Studio NAS", in: view) { !fixture.system.calls.isEmpty }
        try await press("Mount Archive", in: view) { fixture.system.calls.count == 2 }
        #expect(fixture.system.calls == [.unmount("/Volumes/Studio NAS"), .mount("disk9s1")])
    }

    /// A paused dropdown is never told it opened or closed; its failures go with it all the same.
    @Test func aFailureDoesNotOutliveItsDropdown() async throws {
        let fixture = DiskFixture(failures: [.notPermitted])
        await fixture.read()
        let view = HostedView(fixture.monitor.detailView)
        try await press("Eject Backup", in: view) { !fixture.system.calls.isEmpty }
        _ = try await element(in: view) { $0.spoken == "macOS says you don't have permission to do this." }
        #expect(!fixture.monitor.actions.states.isEmpty)
        view.window.contentView = nil
        #expect(fixture.monitor.actions.states.isEmpty)
    }
}
