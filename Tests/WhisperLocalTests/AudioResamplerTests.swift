import Testing
@testable import Klarzeile

@Suite("Audio resampling")
struct AudioResamplerTests {
    @Test("48 kHz audio is reduced to 16 kHz")
    func downsampleLength() {
        let input = Array(repeating: Float(0.25), count: 48_000)
        let output = AudioResampler.resample(input, from: 48_000)

        #expect(output.count == 16_000)
        #expect(output.allSatisfy { abs($0 - 0.25) < 0.000_1 })
    }

    @Test("Audio already at 16 kHz is unchanged")
    func identity() {
        let input: [Float] = [0, 0.5, -0.5, 1]
        #expect(AudioResampler.resample(input, from: 16_000) == input)
    }
}
