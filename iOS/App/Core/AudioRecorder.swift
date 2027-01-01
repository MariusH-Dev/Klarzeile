import AVFoundation
import Foundation

enum AudioRecorderError: LocalizedError {
    case microphoneDenied
    case inputUnavailable
    case noAudioCaptured

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            "Der Mikrofonzugriff wurde nicht erlaubt."
        case .inputUnavailable:
            "Es wurde kein verwendbares Mikrofon gefunden."
        case .noAudioCaptured:
            "Es wurde kein Audiosignal aufgenommen."
        }
    }
}

struct RecordedAudio: Sendable {
    let samples: [Float]
    let sampleRate: Double

    // Keep conversion off the UI actor, especially when returning from an interruption.
    func whisperSamples() async throws -> [Float] {
        try Task.checkCancellation()
        let output = AudioResampler.resample(samples, from: sampleRate)
        try Task.checkCancellation()
        guard !output.isEmpty else { throw AudioRecorderError.noAudioCaptured }
        return output
    }
}

@MainActor
final class AudioRecorder {
    var levelHandler: (@MainActor @Sendable (Float) -> Void)?

    private var engine: AVAudioEngine?
    private var accumulator: SampleAccumulator?
    private var sourceSampleRate = 0.0
    private var routeSampleRate = 0.0
    private var inputID: String?
    var isRecording: Bool { accumulator != nil }

    func owns(_ source: AVAudioEngine) -> Bool {
        source === engine
    }

    var inputChanged: Bool {
        let session = AVAudioSession.sharedInstance()
        return !session.isInputAvailable || session.currentRoute.inputs.first?.uid != inputID
            || session.sampleRate != routeSampleRate
    }

    func start() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw AudioRecorderError.microphoneDenied
        }
        guard !isRecording else { return }

        let session = AVAudioSession.sharedInstance()
        guard session.isInputAvailable, let inputID = session.currentRoute.inputs.first?.uid else {
            throw AudioRecorderError.inputUnavailable
        }
        // Never reuse a graph invalidated by an input change or media-services reset.
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioRecorderError.inputUnavailable
        }

        // A late tap callback must never append to a subsequent dictation.
        let accumulator = SampleAccumulator()
        sourceSampleRate = format.sampleRate
        let tapBlock = makeAudioTapBlock(
            accumulator: accumulator,
            levelHandler: { [weak self, weak accumulator] level in
                guard let self, let accumulator, self.accumulator === accumulator else { return }
                self.levelHandler?(level)
            }
        )

        input.installTap(onBus: 0, bufferSize: 2_048, format: format, block: tapBlock)

        do {
            engine.prepare()
            try engine.start()
            self.engine = engine
            self.inputID = inputID
            self.routeSampleRate = session.sampleRate
            self.accumulator = accumulator
        } catch {
            input.removeTap(onBus: 0)
            engine.reset()
            throw error
        }
    }

    func discard(mediaServicesLost: Bool = false) {
        guard let engine else { return }
        if !mediaServicesLost {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        self.engine = nil
        accumulator = nil
        inputID = nil
    }

    func stop(mediaServicesLost: Bool = false) throws -> RecordedAudio {
        guard let accumulator else {
            throw AudioRecorderError.noAudioCaptured
        }

        discard(mediaServicesLost: mediaServicesLost)

        let rawSamples = accumulator.takeSamples()
        guard !rawSamples.isEmpty else {
            throw AudioRecorderError.noAudioCaptured
        }

        return RecordedAudio(samples: rawSamples, sampleRate: sourceSampleRate)
    }
}

// Build the AVAudio callback outside AudioRecorder's MainActor context. A
// closure created inside the actor-isolated start() method inherits that
// isolation even when it does not capture `self`; AVFAudio invokes it on a
// realtime queue and Swift 6 then terminates the process. This global factory
// guarantees a nonisolated callback while UI updates still hop to MainActor.
private func makeAudioTapBlock(
    accumulator: SampleAccumulator,
    levelHandler: @escaping @MainActor @Sendable (Float) -> Void
) -> AVAudioNodeTapBlock {
    { buffer, _ in
        let level = accumulator.append(buffer)
        Task { @MainActor in
            levelHandler(level)
        }
    }
}

final class SampleAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []

    func append(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return 0 }

        let frameCount = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        let stride = buffer.stride
        guard frameCount > 0, channelCount > 0 else { return 0 }

        var mono = [Float](repeating: 0, count: frameCount)
        var squareSum: Float = 0

        for frame in 0..<frameCount {
            var sample: Float = 0
            for channel in 0..<channelCount {
                sample += channelData[channel][frame * stride]
            }
            sample /= Float(channelCount)
            mono[frame] = sample
            squareSum += sample * sample
        }

        lock.withLock {
            samples.append(contentsOf: mono)
        }

        return min(sqrt(squareSum / Float(frameCount)) * 5, 1)
    }

    func takeSamples() -> [Float] {
        lock.withLock {
            defer { samples = [] }
            return samples
        }
    }
}
