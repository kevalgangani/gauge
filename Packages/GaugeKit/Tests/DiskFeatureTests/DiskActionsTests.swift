import SystemKit
import Testing

@testable import DiskFeature

/// Pins what the Disk dropdown's rows do and show, on a fake: no disk is touched.
@Suite @MainActor struct DiskActionsTests {
    private let backup = volume("Backup", kind: .external, driveID: 2)
    private let photos = volume("Photos", kind: .external, driveID: 3)
    private let music = volume("Music", kind: .external, driveID: 3)
    private let share = volume("Share", kind: .network)
    private let spare = UnmountedVolume(id: "disk6s1", name: "Spare", sizeBytes: 10, fileSystemKind: "exfat")

    private final class Spoken {
        var texts: [String] = []
    }

    private func snapshot(_ list: [Volume], at seconds: Int) -> VolumesSnapshot {
        VolumesSnapshot(volumes: list, unmounted: [spare], timestamp: origin + .seconds(seconds))
    }

    /// Actions on a model that has read the first of `lists` and reads the others next.
    private func actions(
        _ lists: [[Volume]]? = nil, system: FakeVolumeActions, spoken: Spoken = Spoken()
    ) async -> (DiskActions, DiskModel) {
        let lists = lists ?? Array(repeating: [startup(), backup, photos, music, share], count: 6)
        let model = DiskModel(
            reader: FakeDiskReader(volumes: lists.enumerated().map { .success(snapshot($1, at: $0)) }))
        await model.refreshVolumeList()
        let actions = DiskActions(
            model: model, system: system, diskUser: { $0 == 5 ? .app("Preview") : nil },
            announce: { spoken.texts.append($0) }, settleDelay: .zero)
        return (actions, model)
    }

    @Test func ejectingAnExternalDiskEjectsItAndReadsTheListAgain() async {
        let system = FakeVolumeActions()
        let (actions, model) = await actions([[startup(), backup], [startup()], [startup()]], system: system)
        await actions.eject(backup.id)?.value
        #expect(system.calls == [.eject("/Volumes/Backup")])
        #expect(model.volumes.map(\.name) == ["Macintosh HD"])
        #expect(actions.states.isEmpty)
    }

    @Test func aShareIsOnlyDisconnected() async {
        let system = FakeVolumeActions()
        let (actions, _) = await actions(system: system)
        await actions.eject(share.id)?.value
        #expect(system.calls == [.unmount("/Volumes/Share")])
    }

    /// Without a known disk, Gauge can't tell what else would go, so it takes only that volume.
    @Test func aVolumeOnAnUnknownDiskIsOnlyUnmounted() async {
        let system = FakeVolumeActions()
        let unknown = volume("Odd", kind: .external)
        let (actions, _) = await actions([[startup(), unknown], [startup()], [startup()]], system: system)
        await actions.eject(unknown.id)?.value
        #expect(system.calls == [.unmount("/Volumes/Odd")])
    }

    @Test func startupAndUnlistedVolumesAreNeverEjected() async {
        let system = FakeVolumeActions()
        let (actions, _) = await actions(system: system)
        #expect(actions.eject("/") == nil)
        #expect(actions.eject("/Volumes/Gone") == nil)
        #expect(actions.confirm("/") == nil)
        #expect(actions.mount("disk0s1") == nil)
        #expect(system.calls.isEmpty && actions.states.isEmpty)
    }

    @Test func otherVolumesOnTheDiskAreNamedFirst() async {
        let system = FakeVolumeActions()
        let spoken = Spoken()
        let (actions, _) = await actions(system: system, spoken: spoken)
        #expect(actions.eject(photos.id) == nil)
        #expect(actions.states == [photos.id: .confirming(others: ["Music"])])
        #expect(spoken.texts == ["Also ejects “Music”, on the same disk."])
        #expect(system.calls.isEmpty)
        actions.cancel(photos.id)
        #expect(actions.states.isEmpty)
        #expect(actions.confirm(photos.id) == nil)
        #expect(system.calls.isEmpty)

        #expect(actions.eject(photos.id) == nil)
        await actions.confirm(photos.id)?.value
        #expect(system.calls == [.eject("/Volumes/Photos")])
    }

    /// A volume that mounted on the disk after the question was asked is asked about too.
    @Test func aChangedDiskAsksAgain() async {
        let system = FakeVolumeActions()
        let third = volume("Third", kind: .external, driveID: 3)
        let (actions, model) = await actions(
            [[startup(), photos, music], [startup(), photos, music, third], [startup(), photos]], system: system)
        actions.eject(photos.id)
        await model.refreshVolumeList()
        #expect(actions.confirm(photos.id) == nil)
        #expect(actions.states == [photos.id: .confirming(others: ["Music", "Third"])])
        #expect(system.calls.isEmpty)
        await model.refreshVolumeList()
        await actions.confirm(photos.id)?.value
        #expect(system.calls == [.eject("/Volumes/Photos")])
    }

    @Test func aWorkingRowIsOffAndSoAreItsSiblings() async {
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let system = FakeVolumeActions(gate: gate)
        let (actions, _) = await actions(system: system)
        actions.eject(photos.id)
        let task = actions.confirm(photos.id)
        #expect(actions.states[photos.id] == .working)
        #expect(actions.isBusy(photos) && actions.isBusy(music) && !actions.isBusy(backup))
        #expect(actions.eject(photos.id) == nil && actions.eject(music.id) == nil)
        // Closing the dropdown forgets questions and failures, not work in progress.
        actions.detailDidClose()
        #expect(actions.states[photos.id] == .working)
        open.finish()
        await task?.value
        #expect(!actions.isBusy(music) && actions.states.isEmpty)
        #expect(system.calls.count == 1)
    }

    @Test func aFailureStaysOnItsRowUntilTheDropdownCloses() async {
        let system = FakeVolumeActions([.inUse(pid: 5, mountPoint: "/Volumes/Music"), nil])
        let spoken = Spoken()
        let (actions, _) = await actions(system: system, spoken: spoken)
        actions.eject(photos.id)
        await actions.confirm(photos.id)?.value
        // The file in use is on the disk's other volume.
        let reason = "Preview is using “Music”. Quit the app or close the files on that disk, then try again."
        #expect(actions.states == [photos.id: .failed(reason)])
        #expect(spoken.texts.last == reason)
        #expect(!actions.isBusy(photos))
        actions.detailDidClose()
        #expect(actions.states.isEmpty)
    }

    @Test func tryingAgainReplacesTheFailure() async {
        let system = FakeVolumeActions([.inUse(pid: nil, mountPoint: nil)])
        let (actions, _) = await actions(system: system)
        await actions.eject(backup.id)?.value
        #expect(actions.states == [backup.id: .failed("“Backup” is in use. Close its files, then try again.")])
        await actions.eject(backup.id)?.value
        #expect(actions.states.isEmpty)
        #expect(system.calls.count == 2)
    }

    /// Acting on another row takes back an open question, but a failure stays to be read.
    @Test func anotherRowKeepsItsFailureButNotItsQuestion() async {
        let system = FakeVolumeActions([.failed(code: 1)])
        let (actions, _) = await actions(system: system)
        await actions.eject(backup.id)?.value
        actions.eject(photos.id)
        actions.eject(music.id)
        #expect(
            actions.states == [
                backup.id: .failed("“Backup” couldn't be ejected."), music.id: .confirming(others: ["Photos"]),
            ])
        await actions.eject(share.id)?.value
        #expect(actions.states == [backup.id: .failed("“Backup” couldn't be ejected.")])
    }

    @Test func theFailureOfAVolumeThatWentAwayIsForgotten() async {
        let system = FakeVolumeActions([.failed(code: 1)])
        let (actions, model) = await actions([[startup(), backup], [startup()], [startup()]], system: system)
        model.onVolumeList = { _ in actions.volumesListed() }
        await actions.eject(backup.id)?.value
        #expect(actions.states.isEmpty)
    }

    @Test func mountingAsksForThePartition() async {
        let system = FakeVolumeActions([nil, .locked])
        let (actions, _) = await actions(system: system)
        await actions.mount(spare.id)?.value
        #expect(system.calls == [.mount("disk6s1")])
        #expect(actions.states.isEmpty)
        await actions.mount(spare.id)?.value
        #expect(actions.states == [spare.id: .failed("“Spare” is encrypted. Unlock it in Disk Utility first.")])
    }

    @Test func theFeatureForgetsFailuresWhenItsDropdownCloses() async throws {
        let system = FakeVolumeActions([.failed(code: 1)])
        let lists = (0..<4).map { Result<VolumesSnapshot, any Error>.success(volumes([startup(), backup], at: $0)) }
        let m = try diskMonitor(reader: FakeDiskReader(volumes: lists), volumeActions: system)
        m.detailDidOpen()
        await m.model.refreshVolumeList()
        await m.actions.eject(backup.id)?.value
        #expect(m.actions.states[backup.id] == .failed("“Backup” couldn't be ejected."))
        m.detailDidClose()
        #expect(m.actions.states.isEmpty)
    }
}
