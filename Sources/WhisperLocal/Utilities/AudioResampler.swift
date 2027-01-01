import AVFoundation

enum AudioResampler {
    static let whisperSampleRate = 16_000.0

    /// Convert mono PCM with an anti-aliasing filter. The recorder treats an
    /// empty result as a failed capture, never as audio at the wrong rate.
    static func resample(
        _ input: [Float],
        from sourceSampleRate: Double,
        to targetSampleRate: Double = whisperSampleRate
    ) -> [Float] {
        guard !input.isEmpty,
              sourceSampleRate.isFinite, sourceSampleRate > 0,
              targetSampleRate.isFinite, targetSampleRate > 0 else { return [] }
        guard sourceSampleRate != targetSampleRate else { return input }

        let frames = (Double(input.count) * targetSampleRate / sourceSampleRate).rounded(.down)
        guard let count = AVAudioFrameCount(exactly: frames), count > 0,
              let source = AVAudioFormat(standardFormatWithSampleRate: sourceSampleRate, channels: 1),
              let target = AVAudioFormat(standardFormatWithSampleRate: targetSampleRate, channels: 1),
              let converter = AVAudioConverter(from: source, to: target),
              let feed = PCMInput(samples: input, format: source),
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: min(count, 4_096)),
              let samples = output.floatChannelData?[0] else { return [] }

        converter.sampleRateConverterQuality = AVAudioQuality.high.rawValue
        var result: [Float] = []
        result.reserveCapacity(Int(count))
        while result.count < count {
            output.frameLength = 0
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { requested, flag in
                feed.next(requested, flag)
            }
            guard status != .error, error == nil, output.frameLength > 0 else { return [] }
            let length = min(Int(output.frameLength), Int(count) - result.count)
            result.append(contentsOf: UnsafeBufferPointer(start: samples, count: length))
        }
        return result
    }
}

// One synchronous converter owns the cursor. Only its input callback mutates
// the reusable PCM buffer, keeping scratch memory independent of clip length.
private final class PCMInput: @unchecked Sendable {
    private let samples: [Float]
    private let buffer: AVAudioPCMBuffer
    private var offset = 0

    init?(samples: [Float], format: AVAudioFormat) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8_192) else { return nil }
        self.samples = samples
        self.buffer = buffer
    }

    func next(_ requested: AVAudioPacketCount, _ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        let count = min(Int(requested), Int(buffer.frameCapacity), samples.count - offset)
        guard count > 0, let channel = buffer.floatChannelData?[0] else {
            status.pointee = .endOfStream
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(count)
        samples.withUnsafeBufferPointer { source in
            channel.update(from: source.baseAddress!.advanced(by: offset), count: count)
        }
        offset += count
        status.pointee = .haveData
        return buffer
    }
}
