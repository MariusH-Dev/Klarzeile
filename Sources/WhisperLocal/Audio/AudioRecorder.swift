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
    let duration: TimeInterval
}

@MainActor
final class AudioRecorder {
    var levelHandler: (@MainActor @Sendable (Float) -> Void)?

    var interruptionHandler: (@MainActor @Sendable () -> Void)?
    private let engine = AVAudioEngine()
    private var configurationObserver: NSObjectProtocol?
    private var recordingID: UUID?
    private var accumulator: SampleAccumulator?
    private var sourceSampleRate = 0.0
    var isRecording: Bool { accumulator != nil }

    func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    func start() async throws {
        guard await requestPermission() else {
            throw AudioRecorderError.microphoneDenied
        }
        try Task.checkCancellation()
        // A second hotkey press may have arrived while permission was pending.
        guard !isRecording else { return }

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw AudioRecorderError.inputUnavailable
        }

        // A late tap callback must never append to a subsequent dictation.
        let accumulator = SampleAccumulator()
        sourceSampleRate = format.sampleRate
        let tapBlock = makeAudioTapBlock(
            accumulator: accumulator,
            levelHandler: levelHandler
        )

        input.installTap(onBus: 0, bufferSize: 2_048, format: format, block: tapBlock)

        do {
            engine.prepare()
            try engine.start()
            self.accumulator = accumulator
            let id = UUID()
            recordingID = id
            configurationObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.recordingID == id else { return }
                    self.interruptionHandler?()
                }
            }
        } catch {
            input.removeTap(onBus: 0)
            engine.reset()
            throw error
        }
    }

    func cancel() {
        guard isRecording else { return }
        stopEngine()
    }

    private func stopEngine() {
        recordingID = nil
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        engine.reset()
        accumulator = nil
    }

    func stop() throws -> RecordedAudio {
        guard let accumulator else {
            throw AudioRecorderError.noAudioCaptured
        }

        stopEngine()

        let rawSamples = accumulator.takeSamples()
        guard !rawSamples.isEmpty else {
            throw AudioRecorderError.noAudioCaptured
        }

        let duration = Double(rawSamples.count) / sourceSampleRate
        let samples = AudioResampler.resample(rawSamples, from: sourceSampleRate)
        guard !samples.isEmpty else {
            throw AudioRecorderError.noAudioCaptured
        }

        return RecordedAudio(samples: samples, duration: duration)
    }
}

// Build the AVAudio callback outside AudioRecorder's MainActor context. A
// closure created inside the actor-isolated start() method inherits that
// isolation even when it does not capture `self`; AVFAudio invokes it on a
// realtime queue and Swift 6 then terminates the process. This global factory
// guarantees a nonisolated callback while UI updates still hop to MainActor.
private func makeAudioTapBlock(
    accumulator: SampleAccumulator,
    levelHandler: (@MainActor @Sendable (Float) -> Void)?
) -> AVAudioNodeTapBlock {
    { buffer, _ in
        let level = accumulator.append(buffer)
        guard let levelHandler else { return }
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
