import AVFoundation
import Testing
@testable import Klarzeile

@Suite("Microphone buffers")
struct AudioRecorderTests {
    @Test("Stereo channels are averaged frame by frame", arguments: [false, true])
    func stereoInput(interleaved: Bool) throws {
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 2,
            interleaved: interleaved
        ))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 3))
        buffer.frameLength = 3
        let channels = try #require(buffer.floatChannelData)
        let left: [Float] = [1, 0.5, -0.5]
        let right: [Float] = [0, -0.5, 0]
        for frame in left.indices {
            channels[0][frame * buffer.stride] = left[frame]
            channels[1][frame * buffer.stride] = right[frame]
        }

        let accumulator = SampleAccumulator()
        _ = accumulator.append(buffer)
        #expect(accumulator.takeSamples() == [0.5, 0, -0.25])
        #expect(accumulator.takeSamples().isEmpty)
    }
}
