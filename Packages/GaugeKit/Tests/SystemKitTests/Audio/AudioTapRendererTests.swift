import CoreAudio
import Testing

@testable import SystemKit

/// Builds interleaved Float32 buffer lists and reads them back.
private final class Buffers {
    let list: UnsafeMutableAudioBufferListPointer
    private var storage: [UnsafeMutablePointer<Float>] = []

    /// One buffer per entry of `channels`, each `frames` frames long, filled with `values`
    /// (frame-major, repeated) or zero.
    init(channels: [Int], frames: Int, values: [Float] = [0]) {
        list = AudioBufferList.allocate(maximumBuffers: channels.count)
        for (index, count) in channels.enumerated() {
            let samples = frames * count
            let data = UnsafeMutablePointer<Float>.allocate(capacity: samples)
            for sample in 0..<samples { data[sample] = values[sample % values.count] }
            storage.append(data)
            list[index] = AudioBuffer(
                mNumberChannels: UInt32(count), mDataByteSize: UInt32(samples * MemoryLayout<Float>.size),
                mData: UnsafeMutableRawPointer(data))
        }
    }

    func samples(_ buffer: Int) -> [Float] {
        let count = Int(list[buffer].mDataByteSize) / MemoryLayout<Float>.size
        return Array(UnsafeBufferPointer(start: storage[buffer], count: count))
    }

    deinit {
        for data in storage { data.deallocate() }
        free(list.unsafeMutablePointer)
    }
}

struct AudioTapRendererTests {
    private let delay = PeakLimiter.lookahead

    private func renderer(channels: Int = 2, gain: Float = 1) -> AudioTapRenderer {
        AudioTapRenderer(tapChannels: channels, tapInterleaved: true, sampleRate: 48000, gain: gain)
    }

    @Test func unityGainCopiesTheAudioLateByTheLookahead() {
        let frames = 600
        let input = Buffers(channels: [2], frames: frames, values: [0.1, -0.2])
        let output = Buffers(channels: [2], frames: frames)
        renderer().render(input: input.list, output: output.list, target: 1)
        let samples = output.samples(0)
        #expect(samples.prefix(delay * 2).allSatisfy { $0 == 0 })
        #expect(Array(samples.dropFirst(delay * 2)) == Array(input.samples(0).prefix((frames - delay) * 2)))
    }

    @Test func gainRampsAcrossOneBufferThenHolds() {
        let frames = 512
        let input = Buffers(channels: [1], frames: frames, values: [0.5])
        let output = Buffers(channels: [1], frames: frames)
        let renderer = renderer(channels: 1)
        renderer.render(input: input.list, output: output.list, target: 0)
        #expect(renderer.currentGain == 0)
        renderer.render(input: input.list, output: output.list, target: 0)
        let samples = output.samples(0)
        // The first frame out went in `delay` frames before the ramp's end.
        #expect(abs(samples[0] - 0.5 * Float(delay) / Float(frames)) < 0.001)
        #expect(zip(samples, samples.dropFirst()).allSatisfy { $0 >= $1 })
        #expect(samples.suffix(frames - delay).allSatisfy { $0 == 0 })
    }

    @Test func aBoostIsLimitedJustBelowFullScale() {
        let frames = 2048
        let input = Buffers(channels: [1], frames: frames, values: [0.8, -0.8])
        let output = Buffers(channels: [1], frames: frames)
        renderer(channels: 1, gain: 4).render(input: input.list, output: output.list, target: 4)
        let samples = output.samples(0)
        #expect(samples.allSatisfy { abs($0) <= PeakLimiter.ceiling + 0.0001 })
        #expect(samples.suffix(512).allSatisfy { abs(abs($0) - PeakLimiter.ceiling) < 0.01 })
    }

    @Test func aLonePeakIsCaughtBeforeItComesOut() {
        let limiter = PeakLimiter(maximumChannels: 1, sampleRate: 48000)
        var loudest: Float = 0
        var sample: Float = 0
        for index in 0..<1000 {
            sample = index == 300 ? 3 : 0.1
            limiter.process(&sample, channels: 1)
            loudest = max(loudest, abs(sample))
        }
        #expect(loudest <= PeakLimiter.ceiling + 0.0001)
        #expect(loudest > 0.9)
    }

    @Test func theTapIsFoundAfterTheOutputsOwnMicrophone() {
        let input = Buffers(channels: [1, 2], frames: 400, values: [0.3])
        let mic = input.list[0].mData?.assumingMemoryBound(to: Float.self)
        for index in 0..<400 { mic?[index] = 0.9 }
        let output = Buffers(channels: [2], frames: 400)
        renderer().render(input: input.list, output: output.list, target: 1)
        #expect(output.samples(0).suffix(10).allSatisfy { $0 == 0.3 })
    }

    @Test func withNoBufferLikeTheTapItPlaysSilence() {
        let input = Buffers(channels: [1, 4], frames: 400, values: [0.3])
        let output = Buffers(channels: [2], frames: 400, values: [0.7])
        renderer().render(input: input.list, output: output.list, target: 1)
        #expect(output.samples(0).allSatisfy { $0 == 0 })
    }

    @Test func aOneChannelOutputGetsTheAverage() {
        let input = Buffers(channels: [2], frames: 400, values: [0.4, 0.2])
        let output = Buffers(channels: [1], frames: 400)
        renderer().render(input: input.list, output: output.list, target: 1)
        #expect(output.samples(0).suffix(10).allSatisfy { abs($0 - 0.3) < 0.0001 })
    }

    @Test func aOneChannelTapPlaysOnBothFrontChannelsOnly() {
        let input = Buffers(channels: [1], frames: 400, values: [0.4])
        let output = Buffers(channels: [3], frames: 400, values: [0.9])
        renderer(channels: 1).render(input: input.list, output: output.list, target: 1)
        #expect(Array(output.samples(0).suffix(3)) == [0.4, 0.4, 0])
    }

    @Test func outputChannelsPastTheTapAreSilent() {
        let input = Buffers(channels: [2], frames: 400, values: [0.4, 0.2])
        let output = Buffers(channels: [4], frames: 400, values: [0.9])
        renderer().render(input: input.list, output: output.list, target: 1)
        #expect(Array(output.samples(0).suffix(4)) == [0.4, 0.2, 0, 0])
    }

    @Test func outputFramesPastTheTapAreSilent() {
        let input = Buffers(channels: [2], frames: 300, values: [0.4])
        let output = Buffers(channels: [2], frames: 400, values: [0.9])
        renderer().render(input: input.list, output: output.list, target: 1)
        #expect(output.samples(0).suffix(200).allSatisfy { $0 == 0 })
    }

    @Test func renderedFramesCountTappedAudioOnly() {
        let renderer = renderer()
        let stereo = Buffers(channels: [2], frames: 128)
        let other = Buffers(channels: [1, 5], frames: 128)
        let output = Buffers(channels: [2], frames: 128)
        renderer.render(input: stereo.list, output: output.list, target: 1)
        renderer.render(input: other.list, output: output.list, target: 1)
        #expect(renderer.renderedFrames == 128)
    }

    @Test func theVolumeCurveIsThePositionSquared() {
        #expect(AudioVolumeCurve.gain(position: 0.5) == 0.25)
        #expect(AudioVolumeCurve.gain(position: 2) == 4)
        #expect(AudioVolumeCurve.gain(position: 3) == 4)
        #expect(AudioVolumeCurve.gain(position: -1) == 0)
        #expect(AudioVolumeCurve.gain(position: .nan) == 1)
        #expect(AudioVolumeCurve.isUnity(1.001))
        #expect(!AudioVolumeCurve.isUnity(1.05))
    }
}
