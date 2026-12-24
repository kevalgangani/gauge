import CAtomicFloat
import CoreAudio
import Foundation

/// Plays one app's audio through an output of its own at a gain of its own (macOS 14.2+).
///
/// It taps the app's processes with `mutedWhenTapped`, so macOS stops playing them directly,
/// creates a private aggregate device holding that tap and the chosen output, and renders the
/// tapped audio to the output in an IOProc with ``AudioTapRenderer``. Stopping it (or releasing
/// it) hands the app's audio straight back to macOS, and so does the end of Gauge itself: an app is silent
/// only while its tap is read, and a private device goes with its process. The first tap makes macOS ask for System
/// Audio Recording permission; until it's granted the audio is silent, so callers should only
/// route apps the user changed.
///
/// - **Tap kind.** When the app plays only to the chosen output and that output is one float
///   stream wider than stereo (a 5.1 interface), it taps that stream, keeping every channel at
///   full level. Otherwise it taps a stereo mixdown and makes up the level the mixdown loses on
///   a wide output (``AudioHardware/mixdownCompensation(devices:)``).
/// - **Format changes.** When the tap's format, or the output's sample rate or channels change
///   (a headset switching to call mode), it plays silence at once and calls
///   `onConfigurationChange` on the main queue; the owner then builds a new router.
@available(macOS 14.2, *)
public final class ProcessTapRouter: @unchecked Sendable {
    /// The processes tapped.
    public let processObjectIDs: [AudioObjectID]
    /// The output's uid.
    public let outputUID: String
    /// Whether it taps the output's own stream rather than a stereo mixdown.
    public private(set) var tapsDeviceStream = false

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var listeners: [AudioListenerToken] = []
    private let gain: OpaquePointer
    private let suspended: SuspendedFlag
    private let frames: OpaquePointer
    private let tapUUID = UUID()
    private let queue = DispatchQueue(label: "io.github.gauge.sound.tap", qos: .userInteractive)
    private static let teardown = DispatchQueue(label: "io.github.gauge.sound.teardown", qos: .utility)

    /// Starts routing the processes `processObjectIDs`, which play to `appDevices`, to the output
    /// `outputUID` at `gain` (0 silent, 1 unchanged, up to 4). Throws if Core Audio refuses a step.
    public init(
        processObjectIDs: [AudioObjectID], appDevices: [AudioObjectID], outputUID: String, gain: Float,
        onConfigurationChange: @escaping @Sendable () -> Void
    ) throws {
        self.processObjectIDs = processObjectIDs
        self.outputUID = outputUID
        guard let gain = gauge_atomic_float_create(Self.clamped(gain)),
            let suspended = SuspendedFlag(), let frames = gauge_atomic_counter_create()
        else { throw SystemKitError.commandFailed("gauge_atomic_create") }
        self.gain = gain
        self.suspended = suspended
        self.frames = frames
        do {
            let output = AudioHardware.deviceID(uid: outputUID)
            try createTap(output: output, appDevices: appDevices)
            try createAggregate()
            try startIO(output: output, appDevices: appDevices)
            watchConfiguration(onConfigurationChange)
        } catch {
            stop()
            throw error
        }
    }

    deinit {
        stop()
        gauge_atomic_float_destroy(gain)
        gauge_atomic_counter_destroy(frames)
    }

    /// Sets the gain, 0 (silent) to 4 (+12 dB, limited); takes effect within a buffer.
    public func setGain(_ value: Float) {
        gauge_atomic_float_store(gain, Self.clamped(value))
    }

    /// The frames of tapped audio played so far: a router whose count stops while its app plays
    /// is stuck (after sleep, for example) and should be replaced.
    public var renderedFrames: UInt64 { gauge_atomic_counter_load(frames) }

    /// Stops routing at once, so the app plays as before, then removes the tap and the aggregate
    /// device in the background (removing a tap can block when Core Audio is wedged).
    public func stop() {
        for listener in listeners { listener.cancel() }
        listeners = []
        let aggregate = aggregateID
        let tap = tapID
        let proc = procID
        if let proc { AudioDeviceStop(aggregate, proc) }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        guard proc != nil || aggregate != kAudioObjectUnknown || tap != kAudioObjectUnknown else { return }
        Self.teardown.async {
            if let proc { AudioDeviceDestroyIOProcID(aggregate, proc) }
            if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate) }
            if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        }
    }

    private static func clamped(_ value: Float) -> Float {
        value.isFinite ? min(max(value, 0), 4) : 1
    }

    // MARK: - Setup

    private func createTap(output: AudioObjectID?, appDevices: [AudioObjectID]) throws {
        if let output, Self.canTapStream(of: output, appDevices: appDevices) {
            let description = CATapDescription(processes: processObjectIDs, deviceUID: outputUID, stream: 0)
            if (try? create(description)) != nil {
                tapsDeviceStream = true
                return
            }
        }
        try create(CATapDescription(stereoMixdownOfProcesses: processObjectIDs))
    }

    /// Whether to tap `output`'s own stream: the app plays only there, and it is one float
    /// stream from channel 1 that is wider than stereo.
    static func canTapStream(of output: AudioObjectID, appDevices: [AudioObjectID]) -> Bool {
        guard !appDevices.isEmpty, appDevices.allSatisfy({ $0 == output }) else { return false }
        let streams = AudioHardware.outputStreams(of: output)
        guard streams.count == 1, let stream = streams.first else { return false }
        return stream.startingChannel == 1 && stream.channels > 2 && stream.isFloat
    }

    private func create(_ description: CATapDescription) throws {
        description.uuid = tapUUID
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        description.name = "Gauge"
        var id = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &id), "AudioHardwareCreateProcessTap")
        tapID = id
    }

    private func createAggregate() throws {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Gauge App Audio",
            kAudioAggregateDeviceUIDKey: "io.github.gauge.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: tapUUID.uuidString]
            ],
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        try check(
            AudioHardwareCreateAggregateDevice(description as CFDictionary, &id), "AudioHardwareCreateAggregateDevice")
        aggregateID = id
    }

    private func startIO(output: AudioObjectID?, appDevices: [AudioObjectID]) throws {
        guard let sampleRate = AudioHardware.sampleRate(of: aggregateID), sampleRate > 0 else {
            throw SystemKitError.commandFailed("the output has no sample rate")
        }
        let format =
            AudioHardware.tapFormat(tapID)
            ?? AudioTapFormat(channels: 2, isInterleaved: true, sampleRate: sampleRate)
        let measured = appDevices.isEmpty ? (output.map { [$0] } ?? []) : appDevices
        let compensation = tapsDeviceStream ? 1 : AudioHardware.mixdownCompensation(devices: measured)
        let renderer = AudioTapRenderer(
            tapChannels: format.channels, tapInterleaved: format.isInterleaved, sampleRate: sampleRate,
            compensation: compensation, gain: gauge_atomic_float_load(gain))
        let gain = gain
        let suspended = suspended.pointer
        let frames = frames
        var id: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&id, aggregateID, queue) { _, input, _, output, _ in
            let outputList = UnsafeMutableAudioBufferListPointer(output)
            guard gauge_atomic_float_load(suspended) == 0 else {
                Self.silence(outputList)
                return
            }
            let before = renderer.renderedFrames
            renderer.render(
                input: UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)), output: outputList,
                target: gauge_atomic_float_load(gain))
            gauge_atomic_counter_add(frames, UInt64(renderer.renderedFrames - before))
        }
        try check(status, "AudioDeviceCreateIOProcIDWithBlock")
        procID = id
        try check(AudioDeviceStart(aggregateID, id), "AudioDeviceStart")
    }

    /// What the route was built for: a change to any of it needs a new route.
    private struct Configuration: Equatable {
        let tap: AudioTapFormat?
        let sampleRate: Double?
        let outputChannels: Int
    }

    private static func configuration(tap: AudioObjectID, aggregate: AudioObjectID) -> Configuration {
        Configuration(
            tap: AudioHardware.tapFormat(tap), sampleRate: AudioHardware.sampleRate(of: aggregate),
            outputChannels: AudioHardware.outputStreams(of: aggregate).reduce(0) { $0 + $1.channels })
    }

    /// Watches the tap's format and the output's rate and channels; a real change (not a
    /// notification that repeats what it was built for) silences the route and tells the owner
    /// to rebuild it.
    private func watchConfiguration(_ onChange: @escaping @Sendable () -> Void) {
        let flag = suspended
        let tap = tapID
        let aggregate = aggregateID
        let built = Self.configuration(tap: tap, aggregate: aggregate)
        let handler: @Sendable () -> Void = {
            guard gauge_atomic_float_load(flag.pointer) == 0,
                Self.configuration(tap: tap, aggregate: aggregate) != built
            else { return }
            gauge_atomic_float_store(flag.pointer, 1)
            onChange()
        }
        listeners = [
            AudioHardware.listen(
                tap, kAudioTapPropertyFormat, scope: kAudioObjectPropertyScopeGlobal, handler: handler),
            AudioHardware.listen(
                aggregate, kAudioDevicePropertyNominalSampleRate, scope: kAudioObjectPropertyScopeGlobal,
                handler: handler),
            AudioHardware.listen(
                aggregate, kAudioDevicePropertyStreamConfiguration, scope: kAudioObjectPropertyScopeOutput,
                handler: handler),
        ]
    }

    /// The atomic "suspended" flag. The listeners share it, so it lives until the last of
    /// them is done, even if the route is released on another thread meanwhile.
    private final class SuspendedFlag: @unchecked Sendable {
        let pointer: OpaquePointer

        init?() {
            guard let pointer = gauge_atomic_float_create(0) else { return nil }
            self.pointer = pointer
        }

        deinit { gauge_atomic_float_destroy(pointer) }
    }

    /// Runs on the audio thread, so it goes by index, as ``AudioTapRenderer`` does.
    private static func silence(_ list: UnsafeMutableAudioBufferListPointer) {
        for index in 0..<list.count {
            let buffer = list[index]
            guard let data = buffer.mData else { continue }
            memset(data, 0, Int(buffer.mDataByteSize))
        }
    }

    private func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else { throw SystemKitError.kernel(operation: operation, code: status) }
    }
}
