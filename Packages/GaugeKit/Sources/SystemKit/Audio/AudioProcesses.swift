import CoreAudio
import Foundation

/// A process Core Audio knows as an audio client.
public struct AudioProcess: Sendable, Equatable {
    /// Its Core Audio process object, which a tap names.
    public let objectID: AudioObjectID
    /// Its process id.
    public let pid: pid_t
    /// Its bundle identifier, empty for a tool without one.
    public let bundleID: String
    /// Whether it is playing audio now.
    public let isPlaying: Bool
    /// The devices it is playing to now, which may be private ones (a call's voice processing)
    /// that the device list doesn't show.
    public let outputDeviceIDs: [AudioObjectID]
    /// Whether it is recording now.
    public let isRecording: Bool
    /// The devices it is recording from now.
    public let inputDeviceIDs: [AudioObjectID]

    /// Creates a process description.
    public init(
        objectID: AudioObjectID, pid: pid_t, bundleID: String, isPlaying: Bool, outputDeviceIDs: [AudioObjectID] = [],
        isRecording: Bool = false, inputDeviceIDs: [AudioObjectID] = []
    ) {
        self.objectID = objectID
        self.pid = pid
        self.bundleID = bundleID
        self.isPlaying = isPlaying
        self.outputDeviceIDs = outputDeviceIDs
        self.isRecording = isRecording
        self.inputDeviceIDs = inputDeviceIDs
    }
}

/// Lists the processes using audio (macOS 14.2 and later).
@available(macOS 14.2, *)
public enum AudioProcesses {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    /// Every process Core Audio lists, playing or not.
    public static func all() -> [AudioProcess] {
        let list = AudioHardware.address(kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal)
        let ids: [AudioObjectID] = (try? AudioHardware.array(system, list)) ?? []
        return ids.compactMap(process)
    }

    private static func process(_ id: AudioObjectID) -> AudioProcess? {
        func value<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector) -> T? {
            try? AudioHardware.value(id, AudioHardware.address(selector, kAudioObjectPropertyScopeGlobal))
        }
        guard let pid: pid_t = value(kAudioProcessPropertyPID) else { return nil }
        let running: UInt32 = value(kAudioProcessPropertyIsRunningOutput) ?? 0
        let recording: UInt32 = value(kAudioProcessPropertyIsRunningInput) ?? 0
        let bundleID = AudioHardware.string(
            id, AudioHardware.address(kAudioProcessPropertyBundleID, kAudioObjectPropertyScopeGlobal))
        return AudioProcess(
            objectID: id, pid: pid, bundleID: bundleID ?? "", isPlaying: running != 0,
            outputDeviceIDs: devices(id, kAudioObjectPropertyScopeOutput), isRecording: recording != 0,
            inputDeviceIDs: recording != 0 ? devices(id, kAudioObjectPropertyScopeInput) : [])
    }

    private static func devices(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) -> [AudioObjectID] {
        (try? AudioHardware.array(id, AudioHardware.address(kAudioProcessPropertyDevices, scope))) ?? []
    }

    /// Calls `handler` on the main queue when the process list changes.
    public static func listen(handler: @escaping @Sendable () -> Void) -> AudioListenerToken {
        AudioHardware.listen(
            system, kAudioHardwarePropertyProcessObjectList, scope: kAudioObjectPropertyScopeGlobal, handler: handler)
    }

    /// Calls `handler` on the main queue when `process` starts or stops playing or moves to
    /// other devices. It listens to "is running" as well, which some macOS versions change
    /// without announcing "is running output".
    public static func listen(process: AudioObjectID, handler: @escaping @Sendable () -> Void)
        -> [AudioListenerToken]
    {
        [
            AudioHardware.listen(
                process, kAudioProcessPropertyIsRunningOutput, scope: kAudioObjectPropertyScopeGlobal,
                handler: handler),
            AudioHardware.listen(
                process, kAudioProcessPropertyIsRunning, scope: kAudioObjectPropertyScopeGlobal, handler: handler),
            AudioHardware.listen(
                process, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput, handler: handler),
        ]
    }
}
