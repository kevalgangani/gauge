import CoreAudio
import Foundation
import SystemKit

@testable import SoundFeature

/// A route that only records what it was asked.
@MainActor
final class FakeRoute: AppAudioRoute {
    let processObjectIDs: [AudioObjectID]
    let outputUID: String
    let appDevices: [AudioObjectID]
    let onConfigurationChange: @MainActor () -> Void
    private(set) var gain: Float
    private(set) var isStopped = false
    /// Whether the app's sound comes through: then it has played more each time somebody looks.
    var isHeard = false
    private var frames: UInt64 = 0
    var renderedFrames: UInt64 {
        get {
            if isHeard { frames += 512 }
            return frames
        }
        set { frames = newValue }
    }

    init(
        processObjectIDs: [AudioObjectID], appDevices: [AudioObjectID], outputUID: String, gain: Float,
        onConfigurationChange: @escaping @MainActor () -> Void
    ) {
        self.processObjectIDs = processObjectIDs
        self.appDevices = appDevices
        self.outputUID = outputUID
        self.gain = gain
        self.onConfigurationChange = onConfigurationChange
    }

    func setGain(_ gain: Float) { self.gain = gain }
    func stop() { isStopped = true }
}

/// Processes and routing held in memory.
@MainActor
final class FakeAppAudio: AppAudioSystem {
    var isSupported = true
    var running: [(process: AudioProcess, identity: AppIdentity)] = []
    var refusesRoutes = false
    /// Whether the sound of new routes comes through. One that doesn't is given up after five seconds, which
    /// a test can take on a slow Mac.
    var isHeard = false
    /// How many routes were asked for, refused ones too.
    private(set) var attempts = 0
    private(set) var routes: [FakeRoute] = []

    var live: [FakeRoute] { routes.filter { !$0.isStopped } }

    func processes() -> [AudioProcess] { running.map(\.process) }

    /// Processes that belong to no app.
    var unowned: Set<AudioObjectID> = []

    func identity(of process: AudioProcess) -> AppIdentity? {
        guard !unowned.contains(process.objectID) else { return nil }
        return running.first { $0.process == process }?.identity
    }

    func route(
        processObjectIDs: [AudioObjectID], appDevices: [AudioObjectID], outputUID: String, gain: Float,
        onConfigurationChange: @escaping @MainActor () -> Void
    ) throws -> any AppAudioRoute {
        attempts += 1
        if refusesRoutes { throw SystemKitError.commandFailed("refused") }
        let route = FakeRoute(
            processObjectIDs: processObjectIDs, appDevices: appDevices, outputUID: outputUID, gain: gain,
            onConfigurationChange: onConfigurationChange)
        route.isHeard = isHeard
        routes.append(route)
        return route
    }

    private var onChange: (@MainActor () -> Void)?
    var isListening: Bool { onChange != nil }

    func listen(_ handler: @escaping @MainActor () -> Void) { onChange = handler }
    func stopListening() { onChange = nil }

    /// Tells the listener something changed, as Core Audio does.
    func report() { onChange?() }

    func add(
        _ objectID: AudioObjectID, app id: String, name: String, playing: Bool = true, devices: [AudioObjectID] = [],
        bundleURL: URL? = nil
    ) {
        running.removeAll { $0.process.objectID == objectID }
        running.append(
            (
                AudioProcess(
                    objectID: objectID, pid: pid_t(objectID), bundleID: id, isPlaying: playing,
                    outputDeviceIDs: devices),
                AppIdentity(id: id, name: name, bundleURL: bundleURL)
            ))
    }
}
