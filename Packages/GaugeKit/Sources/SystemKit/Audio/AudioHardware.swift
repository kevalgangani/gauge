import CoreAudio
import Foundation

/// Reads and changes audio devices through the Core Audio HAL (public API only).
///
/// Volume and mute use a device's main element when it has the control there, and
/// otherwise its channels (1 and 2 for stereo): many USB and Bluetooth devices only have
/// per-channel controls.
public enum AudioHardware {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let main = kAudioObjectPropertyElementMain
    /// The channel elements tried when a device has no main volume or mute control.
    static let channels: [AudioObjectPropertyElement] = [1, 2]

    // MARK: - Devices

    /// Every device, input and output, in the system's order.
    public static func devices() throws -> [AudioDevice] {
        let ids: [AudioObjectID] = try array(
            system, address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal))
        return ids.compactMap(device)
    }

    /// The device with `id`, or nil if it has gone.
    public static func device(_ id: AudioObjectID) -> AudioDevice? {
        guard let uid = string(id, address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal)) else {
            return nil
        }
        let name =
            string(id, address(kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal)) ?? uid
        let transport: UInt32? = try? value(
            id, address(kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal))
        return AudioDevice(
            id: id, uid: uid, name: name, transport: AudioTransport(code: transport ?? 0),
            hasOutput: hasStreams(id, .output), hasInput: hasStreams(id, .input))
    }

    /// The default device for `scope`.
    public static func defaultDevice(_ scope: AudioScope) throws -> AudioObjectID {
        try value(system, address(scope.defaultDeviceSelector, kAudioObjectPropertyScopeGlobal))
    }

    /// Makes `id` the default device for `scope`.
    public static func setDefaultDevice(_ id: AudioObjectID, scope: AudioScope) throws {
        try setValue(id, system, address(scope.defaultDeviceSelector, kAudioObjectPropertyScopeGlobal))
    }

    private static func hasStreams(_ id: AudioObjectID, _ scope: AudioScope) -> Bool {
        var address = address(kAudioDevicePropertyStreams, scope.propertyScope)
        var size: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size)
        return status == noErr && size > 0
    }

    // MARK: - Volume and mute

    /// The device's volume for `scope`, 0...1: the main control, or the average of its channels;
    /// nil when it has no volume control.
    public static func volume(_ id: AudioObjectID, scope: AudioScope) -> Float? {
        let values: [Float] = elements(id, kAudioDevicePropertyVolumeScalar, scope).compactMap {
            try? value(id, address(kAudioDevicePropertyVolumeScalar, scope.propertyScope, $0))
        }
        return AudioVolume.combined(values)
    }

    /// Sets the device's volume for `scope` on every control it has, clamped to 0...1.
    public static func setVolume(_ volume: Float, _ id: AudioObjectID, scope: AudioScope) throws {
        let clamped = AudioVolume.clamped(volume)
        let targets = settableElements(id, kAudioDevicePropertyVolumeScalar, scope)
        guard !targets.isEmpty else { throw SystemKitError.keyNotFound("volume") }
        for element in targets {
            try setValue(clamped, id, address(kAudioDevicePropertyVolumeScalar, scope.propertyScope, element))
        }
    }

    /// Whether the device is muted for `scope`; nil when it has no mute control.
    public static func isMuted(_ id: AudioObjectID, scope: AudioScope) -> Bool? {
        guard let element = elements(id, kAudioDevicePropertyMute, scope).first else { return nil }
        let muted: UInt32? = try? value(id, address(kAudioDevicePropertyMute, scope.propertyScope, element))
        return muted.map { $0 != 0 }
    }

    /// Mutes or unmutes the device for `scope` on every mute control it has.
    public static func setMuted(_ muted: Bool, _ id: AudioObjectID, scope: AudioScope) throws {
        let targets = settableElements(id, kAudioDevicePropertyMute, scope)
        guard !targets.isEmpty else { throw SystemKitError.keyNotFound("mute") }
        for element in targets {
            try setValue(UInt32(muted ? 1 : 0), id, address(kAudioDevicePropertyMute, scope.propertyScope, element))
        }
    }

    /// Whether the device's volume for `scope` can be changed.
    public static func canSetVolume(_ id: AudioObjectID, scope: AudioScope) -> Bool {
        !settableElements(id, kAudioDevicePropertyVolumeScalar, scope).isEmpty
    }

    /// Whether the device can be muted for `scope`.
    public static func canMute(_ id: AudioObjectID, scope: AudioScope) -> Bool {
        !settableElements(id, kAudioDevicePropertyMute, scope).isEmpty
    }

    /// The device's current data source for `scope`, for example ``audioDataSourceHeadphones``.
    public static func dataSource(_ id: AudioObjectID, scope: AudioScope) -> UInt32? {
        try? value(id, address(kAudioDevicePropertyDataSource, scope.propertyScope))
    }

    /// The main element if it has `selector`, else the channels that have it.
    private static func elements(
        _ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioScope
    ) -> [AudioObjectPropertyElement] {
        if has(id, address(selector, scope.propertyScope, main)) { return [main] }
        return channels.filter { has(id, address(selector, scope.propertyScope, $0)) }
    }

    private static func settableElements(
        _ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioScope
    ) -> [AudioObjectPropertyElement] {
        elements(id, selector, scope).filter { isSettable(id, address(selector, scope.propertyScope, $0)) }
    }

    // MARK: - Listening

    /// Calls `handler` on the main queue whenever `selector` changes on `id` in `scope`
    /// (every element), until the returned token is cancelled or released.
    public static func listen(
        _ id: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementWildcard,
        handler: @escaping @Sendable () -> Void
    ) -> AudioListenerToken {
        AudioListenerToken(object: id, address: address(selector, scope, element), handler: handler)
    }

    /// Listens for the device list and default output and input changing.
    public static func listenForDevices(handler: @escaping @Sendable () -> Void) -> [AudioListenerToken] {
        [
            kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice,
        ].map { listen(system, $0, scope: kAudioObjectPropertyScopeGlobal, handler: handler) }
    }

    // MARK: - Property helpers

    static func address(
        _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope,
        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func has(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        return AudioObjectHasProperty(id, &address)
    }

    private static func isSettable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(id, &address, &settable) == noErr && settable.boolValue
    }

    static func value<T: BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws
        -> T
    {
        var address = address
        var size = UInt32(MemoryLayout<T>.size)
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { pointer.deallocate() }
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        guard status == noErr else {
            throw SystemKitError.kernel(operation: "AudioObjectGetPropertyData", code: status)
        }
        return pointer.pointee
    }

    static func setValue<T: BitwiseCopyable>(
        _ value: T, _ id: AudioObjectID, _ address: AudioObjectPropertyAddress
    ) throws {
        var address = address
        let status = withUnsafePointer(to: value) { pointer in
            AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<T>.size), pointer)
        }
        guard status == noErr else {
            throw SystemKitError.kernel(operation: "AudioObjectSetPropertyData", code: status)
        }
    }

    static func array<T: BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) throws
        -> [T]
    {
        var address = address
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size)
        guard status == noErr else {
            throw SystemKitError.kernel(operation: "AudioObjectGetPropertyDataSize", code: status)
        }
        let count = Int(size) / MemoryLayout<T>.stride
        guard count > 0 else { return [] }
        let buffer = UnsafeMutablePointer<T>.allocate(capacity: count)
        defer { buffer.deallocate() }
        status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, buffer)
        guard status == noErr else {
            throw SystemKitError.kernel(operation: "AudioObjectGetPropertyData", code: status)
        }
        return Array(UnsafeBufferPointer(start: buffer, count: Int(size) / MemoryLayout<T>.stride))
    }

    static func string(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> String? {
        var address = address
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var result: Unmanaged<CFString>?
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &result)
        guard status == noErr, let result else { return nil }
        return result.takeRetainedValue() as String
    }
}

/// Pure volume maths shared by reads and writes.
public enum AudioVolume {
    /// One volume for a device from its controls' values: the main control's, or the
    /// channels' average; nil with no controls. Non-finite values are ignored.
    public static func combined(_ values: [Float]) -> Float? {
        let finite = values.filter(\.isFinite)
        guard !finite.isEmpty else { return nil }
        return clamped(finite.reduce(0, +) / Float(finite.count))
    }

    /// `volume` within 0...1; 0 for a non-finite value.
    public static func clamped(_ volume: Float) -> Float {
        guard volume.isFinite else { return 0 }
        return min(max(volume, 0), 1)
    }
}
