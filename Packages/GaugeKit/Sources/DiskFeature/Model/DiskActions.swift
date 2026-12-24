import GaugeCore
import Observation
import SwiftUI
import SystemKit
import os

/// Ejects, disconnects and mounts the volumes of the Disk dropdown, and keeps what each
/// row shows meanwhile: a spinner, a question or a failure.
///
/// Nothing is ever forced: a disk in use stays as it is, and its row says who is using it.
@MainActor
@Observable
final class DiskActions {
    /// What a row shows besides its volume; a row with nothing to show has no state.
    enum RowState: Equatable {
        /// macOS is working on it: a spinner, and the button is off.
        case working
        /// Ejecting the disk would eject the volumes `others` too: the row asks first.
        case confirming(others: [String])
        /// The last attempt failed, with the reason in words.
        case failed(String)
    }

    /// How long after a change the list is read once more: Disk Arbitration reports a mount
    /// or an eject to the Not Mounted list a moment after it is done.
    static let settleDelay: Duration = .seconds(1)

    /// Each row's state, by volume id: a mount point, or a BSD name under Not Mounted.
    private(set) var states: [String: RowState] = [:]

    @ObservationIgnored private let model: DiskModel
    @ObservationIgnored private let system: any VolumeActing
    @ObservationIgnored private let diskUser: @MainActor (pid_t) -> DiskUser?
    @ObservationIgnored private let announce: @MainActor (String) -> Void
    @ObservationIgnored private let settleDelay: Duration
    @ObservationIgnored private let logger = Log.logger(category: "disk")

    /// Acts on the volumes `model` lists through `system`. The rest is replaced only in tests:
    /// `diskUser` names a process, `announce` speaks through VoiceOver.
    init(
        model: DiskModel, system: any VolumeActing,
        diskUser: @escaping @MainActor (pid_t) -> DiskUser? = DiskUser.find,
        announce: @escaping @MainActor (String) -> Void = { AccessibilityNotification.Announcement($0).post() },
        settleDelay: Duration = DiskActions.settleDelay
    ) {
        self.model = model
        self.system = system
        self.diskUser = diskUser
        self.announce = announce
        self.settleDelay = settleDelay
    }

    /// What the row of the mounted `volume` offers; nil for no button.
    func action(for volume: Volume) -> VolumeAction? {
        VolumeAction(for: volume, among: model.volumes)
    }

    /// Whether `volume`, or another volume of the same disk, is being ejected, so its button is off.
    func isBusy(_ volume: Volume) -> Bool {
        states[volume.id] == .working
            || VolumeAction.siblings(of: volume, in: model.volumes).contains { states[$0.id] == .working }
    }

    /// Ejects the disk of the mounted volume `id` or disconnects its share, or first asks when
    /// other volumes on the disk would go too. Does nothing for a volume that offers neither.
    @discardableResult func eject(_ id: Volume.ID) -> Task<Void, Never>? {
        guard let volume = readyVolume(id) else { return nil }
        let others = VolumeAction.siblings(of: volume, in: model.volumes).map(\.name)
        guard others.isEmpty else {
            forgetQuestions()
            states[id] = .confirming(others: others)
            announce(VolumeActionText.question(others: others))
            return nil
        }
        return unmount(volume)
    }

    /// Answers the question of the volume `id`: ejects the disk with every volume on it. When
    /// other volumes were mounted or unmounted since it was asked, it asks again.
    @discardableResult func confirm(_ id: Volume.ID) -> Task<Void, Never>? {
        guard case .confirming(let asked) = states[id], let volume = readyVolume(id) else { return nil }
        let others = VolumeAction.siblings(of: volume, in: model.volumes).map(\.name)
        return others == asked || others.isEmpty ? unmount(volume) : eject(id)
    }

    /// Takes back the question of the volume `id`.
    func cancel(_ id: Volume.ID) {
        if case .confirming = states[id] { states[id] = nil }
    }

    /// Mounts the volume `id` of the Not Mounted section.
    @discardableResult func mount(_ id: UnmountedVolume.ID) -> Task<Void, Never>? {
        guard states[id] != .working, let volume = model.unmountedVolumes.first(where: { $0.id == id }) else {
            return nil
        }
        return run(.mount, id: id, name: volume.name) { [system] () async throws(VolumeActionError) in
            try await system.mount(bsdName: id)
        }
    }

    /// Forgets questions and failures: they were read, or the dropdown closed on them.
    func detailDidClose() {
        states = states.filter { $0.value == .working }
    }

    /// Forgets the state of volumes that are no longer listed, so one that comes back starts fresh.
    func volumesListed() {
        let listed = Set(model.volumes.map(\.id)).union(model.unmountedVolumes.map(\.id))
        states = states.filter { $0.value == .working || listed.contains($0.key) }
    }

    /// The listed volume `id` when its button works right now.
    private func readyVolume(_ id: Volume.ID) -> Volume? {
        guard let volume = model.volumes.first(where: { $0.id == id }), action(for: volume) != nil, !isBusy(volume)
        else { return nil }
        return volume
    }

    private func unmount(_ volume: Volume) -> Task<Void, Never>? {
        guard let action = action(for: volume) else { return nil }
        // Without a known disk its other volumes are unknown too, so only this one is unmounted.
        let ejectsDisk = action == .eject && volume.driveID != nil
        return run(action, id: volume.id, name: volume.name) { [system] () async throws(VolumeActionError) in
            try await system.unmount(mountPoint: volume.id, ejectingDisk: ejectsDisk)
        }
    }

    /// Drops an unanswered question: only one is asked at a time.
    private func forgetQuestions() {
        states = states.filter { if case .confirming = $0.value { false } else { true } }
    }

    /// Runs `work` while the row `id` shows a spinner. The spinner stays until the list was
    /// read again, so a finished row never offers its button once more.
    private func run(
        _ action: VolumeAction, id: String, name: String,
        _ work: @escaping @Sendable () async throws(VolumeActionError) -> Void
    ) -> Task<Void, Never> {
        forgetQuestions()
        states[id] = .working
        // What leaves its list when this works: the volume, and with an eject the others on its disk.
        var gone: Set<String> = [id]
        if action == .eject, let volume = model.volumes.first(where: { $0.id == id }) {
            gone.formUnion(VolumeAction.siblings(of: volume, in: model.volumes).map(\.id))
        }
        return Task {
            var worked = false
            do throws(VolumeActionError) {
                try await work()
                worked = true
            } catch {
                fail(error, action: action, id: id, name: name)
            }
            await refreshList(without: worked ? gone : [])
            if states[id] == .working { states[id] = nil }
        }
    }

    private func fail(_ error: VolumeActionError, action: VolumeAction, id: String, name: String) {
        logger.error("Volume action failed: \(String(describing: error), privacy: .private)")
        var user: DiskUser?
        var busyName: String?
        if case .inUse(let pid, let mountPoint) = error {
            user = pid.flatMap(diskUser)
            busyName = model.volumes.first { $0.id == mountPoint }?.name
        }
        let message = VolumeActionText.failure(error, action: action, name: name, busyName: busyName, user: user)
        states[id] = .failed(message)
        announce(message)
    }

    /// Reads the volume list now, for when monitoring is paused and no mount notification is
    /// observed, and once more when Disk Arbitration has caught up. A list held up by another
    /// disk isn't waited for: the volumes `gone` are taken out of the one shown.
    private func refreshList(without gone: Set<String>) async {
        model.invalidateVolumes()
        guard await model.refreshVolumeListWithinPatience() else { return model.unlist(gone) }
        try? await Task.sleep(for: settleDelay)
        if await !model.refreshVolumeListWithinPatience() { model.unlist(gone) }
    }
}
