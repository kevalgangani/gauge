import CoreAudio
import Foundation

/// Copies an app's tapped audio to an output with a gain applied, on Core Audio's real-time
/// thread: storage is allocated up front, and nothing allocates or locks while it renders.
/// Buffer lists are read by index there: `for buffer in list` goes through `Collection`'s
/// witnesses and the Swift runtime's type lookups, which may lock.
///
/// - **Finding the tap.** An output that also records (a headset, a display with a microphone)
///   hands its own microphone to the IOProc as well. The tap is the last input buffer with the
///   tap's channel count (or its run of one-channel buffers, if it isn't interleaved). With
///   nothing matching it plays silence rather than risk the microphone.
/// - **Gain.** The gain moves to a new value across one buffer, so moving a slider doesn't click,
///   and is multiplied by the `compensation` given to `init`.
/// - **Limiter.** A ``PeakLimiter`` keeps boosted audio under full scale.
/// - **Channels.** Matching channels copy across; a one-channel output gets the average of every
///   channel (a headset in call mode); a one-channel tap plays on both front channels; output
///   channels with no source are silent.
/// - **Output.** Every output sample is written, silence where there is no tapped audio, because
///   Core Audio hands the buffer over with old audio still in it.
public final class AudioTapRenderer: @unchecked Sendable {
    /// The most channels handled; channels past this are silent.
    public static let maximumChannels = 64

    /// The tap's channel count.
    public let tapChannels: Int
    /// Whether the tap's samples come in one interleaved buffer.
    public let tapInterleaved: Bool
    private let compensation: Float
    private let limiter: PeakLimiter
    private let sources: UnsafeMutablePointer<UnsafeMutablePointer<Float>?>
    private let strides: UnsafeMutablePointer<Int>
    private let frame: UnsafeMutablePointer<Float>
    private var sourceCount = 0
    /// The gain applied at the end of the last buffer.
    public private(set) var currentGain: Float
    /// The frames of tapped audio rendered so far, to tell a running engine from a stuck one.
    public private(set) var renderedFrames = 0

    /// A renderer for a tap of `tapChannels` channels.
    ///
    /// `compensation` multiplies every sample: a stereo mixdown tap plays an app quieter on an
    /// output with more than two channels (it divides by the output's channel pairs), so the
    /// caller passes that back here.
    public init(tapChannels: Int, tapInterleaved: Bool, sampleRate: Double, compensation: Float = 1, gain: Float = 1) {
        self.tapChannels = max(tapChannels, 1)
        self.tapInterleaved = tapInterleaved
        self.compensation = compensation.isFinite ? min(max(compensation, 1), 4) : 1
        limiter = PeakLimiter(maximumChannels: Self.maximumChannels, sampleRate: sampleRate)
        sources = .allocate(capacity: Self.maximumChannels)
        sources.initialize(repeating: nil, count: Self.maximumChannels)
        strides = .allocate(capacity: Self.maximumChannels)
        strides.initialize(repeating: 0, count: Self.maximumChannels)
        frame = .allocate(capacity: Self.maximumChannels)
        frame.initialize(repeating: 0, count: Self.maximumChannels)
        currentGain = gain
    }

    deinit {
        sources.deallocate()
        strides.deallocate()
        frame.deallocate()
    }

    /// Starts afresh after the format changed: no held audio, no ramp.
    public func reset(sampleRate: Double) {
        limiter.setSampleRate(sampleRate)
        limiter.reset()
    }

    /// Renders `input` into `output` with the gain moving to `target`.
    public func render(
        input: UnsafeMutableAudioBufferListPointer, output: UnsafeMutableAudioBufferListPointer, target: Float
    ) {
        let sourceFrames = locateTap(in: input)
        let outputFrames = Self.frameCount(output)
        let frames = min(sourceFrames, outputFrames)
        let goal = target.isFinite ? min(max(target, 0), 4) : 1
        let start = currentGain
        let step = frames > 0 ? (goal - start) / Float(frames) : 0
        let outputChannels = Self.channelCount(output)
        for index in 0..<outputFrames {
            if index < frames {
                loadFrame(index, gain: (start + step * Float(index)) * compensation)
                limiter.process(frame, channels: sourceCount)
            }
            writeFrame(index, output: output, outputChannels: outputChannels, hasSource: index < frames)
        }
        currentGain = goal
        renderedFrames &+= frames
    }

    /// Finds the tap's channels in `input`; returns how many frames they hold (0 if none).
    private func locateTap(in input: UnsafeMutableAudioBufferListPointer) -> Int {
        sourceCount = 0
        let buffers = input.count
        if tapInterleaved || tapChannels == 1 {
            var match = -1
            for index in 0..<buffers where Int(input[index].mNumberChannels) == tapChannels {
                match = index
            }
            if match < 0, buffers == 1, input[0].mNumberChannels > 0 { match = 0 }
            guard match >= 0 else { return 0 }
            return addInterleaved(input[match])
        }
        var runEnd = -1
        for index in 0..<buffers where input[index].mNumberChannels == 1 {
            runEnd = index
        }
        guard runEnd + 1 >= tapChannels else { return 0 }
        var frames = Int.max
        for index in (runEnd + 1 - tapChannels)...runEnd {
            frames = min(frames, addInterleaved(input[index]))
        }
        return frames == .max ? 0 : frames
    }

    /// Adds every channel of `buffer` to the sources; returns its frame count.
    private func addInterleaved(_ buffer: AudioBuffer) -> Int {
        let channels = Int(buffer.mNumberChannels)
        guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { return 0 }
        for channel in 0..<channels where sourceCount < Self.maximumChannels {
            sources[sourceCount] = data + channel
            strides[sourceCount] = channels
            sourceCount += 1
        }
        return Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
    }

    private func loadFrame(_ index: Int, gain: Float) {
        for channel in 0..<sourceCount {
            frame[channel] = (sources[channel]?[index * strides[channel]] ?? 0) * gain
        }
    }

    private func writeFrame(
        _ index: Int, output: UnsafeMutableAudioBufferListPointer, outputChannels: Int, hasSource: Bool
    ) {
        var base = 0
        for position in 0..<output.count {
            let buffer = output[position]
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let total = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels
            if index < total {
                for channel in 0..<channels {
                    data[index * channels + channel] =
                        hasSource ? sample(forOutput: base + channel, of: outputChannels) : 0
                }
            }
            base += channels
        }
    }

    /// The sample for overall output channel `channel` of `outputChannels`, from this frame.
    private func sample(forOutput channel: Int, of outputChannels: Int) -> Float {
        guard sourceCount > 0 else { return 0 }
        if outputChannels == 1 {
            var sum: Float = 0
            for source in 0..<sourceCount { sum += frame[source] }
            return sum / Float(sourceCount)
        }
        if sourceCount == 1 { return channel < 2 ? frame[0] : 0 }
        return channel < sourceCount ? frame[channel] : 0
    }

    /// The number of channels across every buffer.
    static func channelCount(_ list: UnsafeMutableAudioBufferListPointer) -> Int {
        var channels = 0
        for index in 0..<list.count { channels += Int(list[index].mNumberChannels) }
        return channels
    }

    /// The most frames any buffer in the list holds.
    static func frameCount(_ list: UnsafeMutableAudioBufferListPointer) -> Int {
        var frames = 0
        for index in 0..<list.count {
            let buffer = list[index]
            guard buffer.mNumberChannels > 0 else { continue }
            frames = max(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / Int(buffer.mNumberChannels))
        }
        return frames
    }
}

/// The mixer's volume curve: slider position to gain.
public enum AudioVolumeCurve {
    /// The highest slider position: 200%.
    public static let maximumPosition = 2.0

    /// The gain for slider position `position` (0...2, 1 is unchanged): the position squared, so
    /// equal slider moves sound like equal steps. 50% is −12 dB, 200% is +12 dB.
    public static func gain(position: Double) -> Float {
        guard position.isFinite else { return 1 }
        let clamped = min(max(position, 0), maximumPosition)
        return Float(clamped * clamped)
    }

    /// Whether `position` plays at unchanged level, within a rounding hair.
    public static func isUnity(_ position: Double) -> Bool {
        abs(Double(gain(position: position)) - 1) < 0.005
    }
}
