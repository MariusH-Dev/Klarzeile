import Foundation

enum AudioResampler {
    static let whisperSampleRate = 16_000.0

    static func resample(
        _ input: [Float],
        from sourceSampleRate: Double,
        to targetSampleRate: Double = whisperSampleRate
    ) -> [Float] {
        guard !input.isEmpty,
              sourceSampleRate > 0,
              targetSampleRate > 0,
              sourceSampleRate != targetSampleRate else {
            return input
        }

        let ratio = sourceSampleRate / targetSampleRate
        let outputCount = Int((Double(input.count) / ratio).rounded(.down))
        guard outputCount > 0 else { return [] }

        return (0..<outputCount).map { outputIndex in
            let sourcePosition = Double(outputIndex) * ratio
            let lowerIndex = min(Int(sourcePosition), input.count - 1)
            let upperIndex = min(lowerIndex + 1, input.count - 1)
            let fraction = Float(sourcePosition - Double(lowerIndex))
            return input[lowerIndex] + ((input[upperIndex] - input[lowerIndex]) * fraction)
        }
    }
}
