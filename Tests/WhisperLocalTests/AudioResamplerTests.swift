import Foundation
import Testing
@testable import Klarzeile

@Suite("Audio resampling")
struct AudioResamplerTests {
    @Test("One second stays one second across multiple converter buffers", arguments: [8_000, 22_050, 44_100, 48_000, 96_000])
    func duration(_ rate: Int) throws {
        let input = Array(repeating: Float(0.25), count: rate)
        let output = AudioResampler.resample(input, from: Double(rate))

        try #require(output.count == 16_000)
        // The converter primes the filter with silence at both edges.
        #expect(output.dropFirst(128).dropLast(128).allSatisfy { abs($0 - 0.25) < 0.000_1 })
    }

    @Test("A short clip survives conversion, including its final syllable")
    func shortClip() throws {
        var input = Array(repeating: Float.zero, count: 12_327)
        for i in 11_327..<input.count { input[i] = 0.25 }
        let output = AudioResampler.resample(input, from: 22_050)

        try #require(output.count == 8_944)
        #expect(output.prefix(8_000).allSatisfy { abs($0) < 0.000_1 })
        #expect(output.suffix(512).dropLast(128).allSatisfy { abs($0 - 0.25) < 0.000_1 })
    }

    @Test("Speech frequencies pass while 12 kHz does not alias into 4 kHz")
    func aliasSuppression() throws {
        func rms(_ frequency: Double) throws -> Double {
            let input = (0..<48_000).map { Float(sin(2 * .pi * frequency * Double($0) / 48_000)) }
            let output = AudioResampler.resample(input, from: 48_000)
            try #require(output.count == 16_000)
            let middle = output.dropFirst(128).dropLast(128)
            let power = middle.reduce(0.0) { $0 + Double($1 * $1) }
            return sqrt(power / Double(middle.count))
        }

        #expect(try rms(1_000) > 0.65)
        #expect(try rms(12_000) < 0.01)
    }

    @Test("Invalid input never passes through as Whisper audio")
    func invalidInput() {
        #expect(AudioResampler.resample([], from: 48_000).isEmpty)
        for rate in [0.0, -1.0, .nan, .infinity, .leastNonzeroMagnitude] {
            #expect(AudioResampler.resample([1], from: rate).isEmpty)
            #expect(AudioResampler.resample([1], from: 48_000, to: rate).isEmpty)
        }
    }

    @Test("Audio already at 16 kHz is unchanged")
    func identity() {
        let input: [Float] = [0, 0.5, -0.5, 1]
        #expect(AudioResampler.resample(input, from: 16_000) == input)
    }
}
