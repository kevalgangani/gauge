import AppKit
import CoreAudio
import GaugeCore
import SystemKit

/// Who an audio process belongs to, as the mixer lists it.
struct AppIdentity: Equatable, Sendable {
    /// The app's bundle id: the key settings are saved under.
    let id: String
    /// The name to show, for example "Spotify".
    let name: String
    /// Where the app is, for its icon.
    let bundleURL: URL?
}

/// One app's audio being routed through Gauge.
@MainActor
protocol AppAudioRoute: AnyObject {
    /// The processes routed.
    var processObjectIDs: [AudioObjectID] { get }
    /// The output played through.
    var outputUID: String { get }
    /// The frames of the app's audio played so far; it stops counting when the route is stuck.
    var renderedFrames: UInt64 { get }
    /// Sets the gain, 0...4.
    func setGain(_ gain: Float)
    /// Stops routing; the app plays as before.
    func stop()
}

/// The audio processes and the routing of their audio. ``SystemAppAudio`` is the real one.
@MainActor
protocol AppAudioSystem: AnyObject {
    /// Whether per-app audio works here (macOS 14.2 and later).
    var isSupported: Bool { get }
    /// The processes using audio, playing or not, other than Gauge's own.
    func processes() -> [AudioProcess]
    /// The app `process` belongs to, or nil for one that isn't an app's.
    func identity(of process: AudioProcess) -> AppIdentity?
    /// Starts routing `processObjectIDs`, which play to `appDevices`, to `outputUID` at `gain`;
    /// `onConfigurationChange` is called when the route needs rebuilding for a new format.
    func route(
        processObjectIDs: [AudioObjectID], appDevices: [AudioObjectID], outputUID: String, gain: Float,
        onConfigurationChange: @escaping @MainActor () -> Void
    ) throws -> any AppAudioRoute
    /// Calls `handler` when processes come and go or start or stop playing, until
    /// ``stopListening()``.
    func listen(_ handler: @escaping @MainActor () -> Void)
    /// Stops ``listen(_:)``.
    func stopListening()
}

/// Core Audio's process list and process taps.
@MainActor
final class SystemAppAudio: AppAudioSystem {
    private var token: AudioListenerToken?
    private var processTokens: [AudioObjectID: [AudioListenerToken]] = [:]
    private var handler: (@MainActor () -> Void)?
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    var isSupported: Bool {
        if #available(macOS 14.2, *) { true } else { false }
    }

    func processes() -> [AudioProcess] {
        guard #available(macOS 14.2, *) else { return [] }
        return AudioProcesses.all().filter { $0.pid != ownPID }
    }

    /// The Dock app `process` plays for: the process itself, the app that started it (a browser
    /// for its audio helper), or the one macOS holds responsible for it (Safari or Mail for a
    /// WebKit process). Daemons and menu bar apps have none and are counted under Other Audio.
    func identity(of process: AudioProcess) -> AppIdentity? {
        let owner = ProcessOwner.regularAppOwner(
            of: process.pid, responsible: ProcessOwner.responsiblePID(for: process.pid),
            isRegularApp: { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular },
            parent: ProcessOwner.parentPID)
        guard let owner, let app = NSRunningApplication(processIdentifier: owner) else { return nil }
        let name = app.localizedName ?? app.bundleIdentifier ?? "\(owner)"
        return AppIdentity(id: app.bundleIdentifier ?? "pid.\(owner)", name: name, bundleURL: app.bundleURL)
    }

    func route(
        processObjectIDs: [AudioObjectID], appDevices: [AudioObjectID], outputUID: String, gain: Float,
        onConfigurationChange: @escaping @MainActor () -> Void
    ) throws -> any AppAudioRoute {
        // not a text: for the log.
        guard #available(macOS 14.2, *) else { throw SystemKitError.commandFailed("process taps need macOS 14.2") }
        let changed: @Sendable () -> Void = {
            DispatchQueue.main.async { MainActor.assumeIsolated { onConfigurationChange() } }
        }
        let router = try ProcessTapRouter(
            processObjectIDs: processObjectIDs, appDevices: appDevices, outputUID: outputUID, gain: gain,
            onConfigurationChange: changed)
        return TapRoute(router: router)
    }

    /// Listens to the process list and, for each process, whether it plays and where; a change
    /// to the list subscribes the new processes.
    func listen(_ handler: @escaping @MainActor () -> Void) {
        guard #available(macOS 14.2, *) else { return }
        self.handler = handler
        token = AudioProcesses.listen { MainActor.assumeIsolated { [weak self] in self?.processesChanged() } }
        subscribeProcesses()
    }

    func stopListening() {
        token?.cancel()
        token = nil
        for token in processTokens.values.flatMap({ $0 }) { token.cancel() }
        processTokens = [:]
        handler = nil
    }

    private func processesChanged() {
        subscribeProcesses()
        handler?()
    }

    private func subscribeProcesses() {
        guard #available(macOS 14.2, *) else { return }
        let ids = Set(AudioProcesses.all().map(\.objectID))
        for id in processTokens.keys where !ids.contains(id) {
            for token in processTokens.removeValue(forKey: id) ?? [] { token.cancel() }
        }
        for id in ids where processTokens[id] == nil {
            processTokens[id] = AudioProcesses.listen(process: id) {
                MainActor.assumeIsolated { [weak self] in self?.handler?() }
            }
        }
    }
}

/// A ``ProcessTapRouter`` as an ``AppAudioRoute``.
@available(macOS 14.2, *)
@MainActor
private final class TapRoute: AppAudioRoute {
    private let router: ProcessTapRouter

    init(router: ProcessTapRouter) {
        self.router = router
    }

    var processObjectIDs: [AudioObjectID] { router.processObjectIDs }
    var outputUID: String { router.outputUID }
    var renderedFrames: UInt64 { router.renderedFrames }
    func setGain(_ gain: Float) { router.setGain(gain) }
    func stop() { router.stop() }
}

/// No per-app audio: for tests and previews of the rest of the module.
@MainActor
final class NoAppAudio: AppAudioSystem {
    var isSupported: Bool { false }
    func processes() -> [AudioProcess] { [] }
    func identity(of process: AudioProcess) -> AppIdentity? { nil }

    func route(
        processObjectIDs: [AudioObjectID], appDevices: [AudioObjectID], outputUID: String, gain: Float,
        onConfigurationChange: @escaping @MainActor () -> Void
    ) throws -> any AppAudioRoute {
        throw SystemKitError.commandFailed("no per-app audio")  // not a text: for the log.
    }

    func listen(_ handler: @escaping @MainActor () -> Void) {}
    func stopListening() {}
}
