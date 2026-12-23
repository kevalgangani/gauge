import Foundation

/// A look-ahead peak limiter: it delays the audio a little, so the gain is already down when a
/// peak comes out, and nothing it plays is louder than ``ceiling``.
///
/// For every frame:
/// 1. **Needed gain.** The gain that brings the frame's loudest channel to the ceiling, or 1.
///    One gain for all channels keeps the stereo image still.
/// 2. **Hold.** The lowest needed gain of the last ``lookahead`` + 1 frames and a hold time.
/// 3. **Recovery.** The gain falls to that at once and climbs back at a steady rate in decibels.
/// 4. **Smoothing.** Two moving averages in a row turn the falls and climbs into S-curves. Their
///    weights add up to 1 and together span ``lookahead`` + 1 frames, all of which step 2 has
///    already brought down for the peak now coming out. So the smoothed gain never lets it over.
///
/// The averages add whole numbers, so they carry no rounding error along: when nothing needs
/// limiting the gain is exactly 1 and the audio comes out bit for bit as it came in.
///
/// Sources: P. Hämäläinen, "Smoothing of the Control Signal Without Clipped Output in Digital
/// Peak Limiters" (DAFx-02, 2002) for the minimum followed by a smoothing filter of the same
/// length; D. Lemire, "Streaming Maximum-Minimum Filter Using No More than Three Comparisons per
/// Element" (2006) for the running minimum; Giannoulis, Massberg and Reiss, "Digital Dynamic
/// Range Compressor Design" (JAES 60(6), 2012) for working on the gain in decibels.
///
/// Storage is allocated by `init`; the other methods don't allocate or lock.
public final class PeakLimiter {
    /// How many frames late the audio comes out: 2.6 ms at 48 kHz, far below what is noticed
    /// against a picture (ITU-R BT.1359 puts that at 125 ms).
    ///
    /// It follows from two averages of 64 frames. Measured with a lone +12 dB peak over a quiet
    /// 1 kHz tone, the noise the gain change adds more than 2 kHz from the tone is 92 dB below
    /// it. Averages of 32 frames gave 76 dB, a faint tick; 128 frames doubled the delay for 102 dB.
    public static let lookahead = 2 * MovingSum.length - 2

    /// The loudest sample that comes out: 0.5 dB below full scale (10^(-0.5/20) is 0.944). It is
    /// written out because Swift would work out a call to `pow` on first use, behind a lock.
    ///
    /// The curve a converter draws between two samples can rise above both. Boosting speech,
    /// system sounds and pink noise by 12 dB into this limiter, it rose at most 0.64 dB in 99% of
    /// 10 ms stretches (measured at 8 times the sample rate), so half a decibel absorbs nearly
    /// all of it, and a loss of half a decibel isn't heard.
    public static let ceiling: Float = 0.944

    /// How long a peak holds the gain down after it has come out, in seconds: half a cycle at
    /// 20 Hz, the lowest pitch heard. Both halves of a wave peak, so a steady bass note keeps the
    /// gain still instead of being bent by it. Measured on a 50 Hz tone boosted by 12 dB, the
    /// distortion was 45 dB below the tone without the hold and 149 dB below with it.
    private static let holdTime = 0.025

    /// How fast the gain climbs back, in decibels a second: the mixer's largest boost (12 dB) is
    /// back within 0.4 s, the span over which loudness meters average "momentary" loudness (EBU
    /// Tech 3341), so a quiet passage after a loud one plays at full boost almost at once.
    private static let recoveryRate = 30.0

    /// The lowest gain, 36 dB down. ``AudioTapRenderer`` raises a full-scale sample by 24 dB at
    /// most, so more than this is a glitch in the app's audio: it is cut off at the ceiling rather
    /// than leaving the app silent for seconds while the gain climbs back.
    private static let lowestGain = 1.0 / 64

    /// The gain 1 as the averages count it. 30 bits is finer than a Float sample's 24.
    private static let unit = Double(1 << 30)
    /// What the second average adds up to when every gain in it is 1.
    private static let unity = Int64(1 << 30) * Int64(MovingSum.length * MovingSum.length)

    private let maximumChannels: Int
    /// The last ``lookahead`` frames, `maximumChannels` samples each.
    private let delayLine: UnsafeMutablePointer<Float>
    private var position = 0
    /// The channels of the last frame; the delay line holds old audio in the others.
    private var channelsInUse = 0

    private var needed = SlidingMinimum()
    private var firstAverage = MovingSum()
    private var secondAverage = MovingSum()
    /// The gain before smoothing.
    private var heldGain = 1.0
    /// What the gain is multiplied by each frame while it climbs back.
    private var climb = 1.0

    /// A limiter for frames of up to `maximumChannels` channels.
    public init(maximumChannels: Int, sampleRate: Double) {
        self.maximumChannels = max(maximumChannels, 1)
        delayLine = .allocate(capacity: self.maximumChannels * Self.lookahead)
        delayLine.initialize(repeating: 0, count: self.maximumChannels * Self.lookahead)
        setSampleRate(sampleRate)
        reset()
    }

    deinit {
        delayLine.deallocate()
        needed.deallocate()
        firstAverage.deallocate()
        secondAverage.deallocate()
    }

    /// Fits the hold and the recovery to `sampleRate`; audio on its way through is kept.
    public func setSampleRate(_ sampleRate: Double) {
        let rate = sampleRate.isFinite && sampleRate > 0 ? sampleRate : 48000
        climb = pow(10, Self.recoveryRate / 20 / rate)
        let hold = min(Self.holdTime * rate, Double(SlidingMinimum.capacity))
        needed.window = Self.lookahead + 1 + Int(hold)
    }

    /// Forgets the audio on its way through and any limiting.
    public func reset() {
        delayLine.update(repeating: 0, count: maximumChannels * Self.lookahead)
        position = 0
        channelsInUse = 0
        needed.clear()
        heldGain = 1
        firstAverage.fill(with: Int64(Self.unit))
        secondAverage.fill(with: Int64(Self.unit) * Int64(MovingSum.length))
    }

    /// Takes the next frame, one sample per channel, and puts the frame from ``lookahead`` frames
    /// ago in its place, limited. Samples that aren't finite count as silence, and channels past
    /// the maximum come out silent.
    public func process(_ frame: UnsafeMutablePointer<Float>, channels: Int) {
        let used = min(max(channels, 0), maximumChannels)
        for channel in used..<max(channels, used) { frame[channel] = 0 }
        guard used > 0 else { return }
        if used != channelsInUse { switchChannels(to: used) }

        var peak: Float = 0
        for channel in 0..<used {
            if !frame[channel].isFinite { frame[channel] = 0 }
            peak = max(peak, abs(frame[channel]))
        }
        let sum = nextGainSum(peak: peak)

        let delayed = delayLine + position * maximumChannels
        position = position + 1 == Self.lookahead ? 0 : position + 1
        if sum == Self.unity {
            for channel in 0..<used { swap(&frame[channel], &delayed[channel]) }
            return
        }
        let gain = Float(Double(sum) / Double(Self.unity))
        for channel in 0..<used {
            let sample = delayed[channel] * gain
            delayed[channel] = frame[channel]
            // The product can round to a hair over the ceiling, and `lowestGain` can leave more.
            frame[channel] = min(max(sample, -Self.ceiling), Self.ceiling)
        }
    }

    /// The smoothed gain for the frame coming out, times ``unity``, given the `peak` going in.
    private func nextGainSum(peak: Float) -> Int64 {
        let gain = peak > Self.ceiling ? max(Double(Self.ceiling) / Double(peak), Self.lowestGain) : 1
        heldGain = min(needed.push(gain), heldGain * climb)
        // Rounded down, so the averages never come out above the gain a peak needs.
        return secondAverage.push(firstAverage.push(Int64(heldGain * Self.unit)))
    }

    /// Silences the delay line of the channels that `used` adds, left over from when they last
    /// played.
    private func switchChannels(to used: Int) {
        if used > channelsInUse {
            for index in 0..<Self.lookahead {
                (delayLine + index * maximumChannels + channelsInUse)
                    .update(repeating: 0, count: used - channelsInUse)
            }
        }
        channelsInUse = used
    }
}

/// The smallest of the last ``window`` values. It keeps only the values that can still become the
/// smallest, oldest and smallest first, so a push costs about two steps on average.
private struct SlidingMinimum {
    /// The longest window: enough for the look-ahead and the hold at 192 kHz (4,927 frames), as a
    /// power of two. At higher rates the hold is shorter.
    static let capacity = 8192

    /// How many values, including the newest, the minimum is taken over.
    var window = 1 {
        didSet { window = min(max(window, 1), Self.capacity) }
    }
    private let values = UnsafeMutablePointer<Double>.allocate(capacity: capacity)
    private let times = UnsafeMutablePointer<Int>.allocate(capacity: capacity)
    private var first = 0
    private var count = 0
    private var now = 0

    func deallocate() {
        values.deallocate()
        times.deallocate()
    }

    mutating func clear() {
        count = 0
    }

    mutating func push(_ value: Double) -> Double {
        while count > 0, times[first] <= now - window {
            first = Self.wrapped(first + 1)
            count -= 1
        }
        while count > 0, values[Self.wrapped(first + count - 1)] >= value { count -= 1 }
        let slot = Self.wrapped(first + count)
        (values + slot).initialize(to: value)
        (times + slot).initialize(to: now)
        count += 1
        now += 1
        return values[first]
    }

    private static func wrapped(_ index: Int) -> Int { index & (capacity - 1) }
}

/// The sum of the last ``length`` values, exact because they are whole numbers.
private struct MovingSum {
    static let length = 64

    private let values = UnsafeMutablePointer<Int64>.allocate(capacity: length)
    private var oldest = 0
    private var sum: Int64 = 0

    func deallocate() {
        values.deallocate()
    }

    mutating func fill(with value: Int64) {
        values.initialize(repeating: value, count: Self.length)
        sum = value * Int64(Self.length)
    }

    mutating func push(_ value: Int64) -> Int64 {
        sum += value - values[oldest]
        values[oldest] = value
        oldest = (oldest + 1) % Self.length
        return sum
    }
}
