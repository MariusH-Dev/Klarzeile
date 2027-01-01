#if KLARZEILE_STORE
import AVFoundation
import Foundation
import Testing
@testable import Klarzeile

@MainActor
@Suite("Read-only Store model resources", .serialized)
struct BundledModelTests {
    @Test("Missing resources never create a cache or report download progress")
    func missingResources() async throws {
        let absent = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let whisper = LocalTranscriptionService(bundledModelsDirectory: absent)
        let gemma = LocalEnhancementService(bundledModelsDirectory: absent)
        #expect(LocalTranscriptionService.usesBundledModels)
        #expect(LocalEnhancementService.usesBundledModels)
        #expect(!whisper.isInstalled(.small))
        #expect(!gemma.isInstalled)
        await #expect(throws: LocalTranscriptionError.modelMissing) {
            try await whisper.download(.small) { _ in Issue.record("Unexpected download") }
        }
        await #expect(throws: LocalEnhancementError.modelNotPrepared) {
            try await gemma.prepare(allowDownload: true) { _ in Issue.record("Unexpected download") }
        }
        #expect(!FileManager.default.fileExists(atPath: absent.path))
    }

    @Test("A damaged bundled tokenizer fails locally and cannot be removed")
    func invalidTokenizer() async throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appending(path: UUID().uuidString)
        let model = root.appending(path: "models/argmaxinc/whisperkit-coreml/openai_whisper-small")
        let tokenizer = root.appending(path: "models/openai/whisper-small")
        try fs.createDirectory(at: tokenizer, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }
        for component in ["MelSpectrogram", "AudioEncoder", "TextDecoder"] {
            let folder = model.appending(path: "\(component).mlmodelc")
            try fs.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data([1]).write(to: folder.appending(path: "coremldata.bin"))
        }
        try Data("{}".utf8).write(to: tokenizer.appending(path: "tokenizer.json"))
        try Data("invalid".utf8).write(to: tokenizer.appending(path: "tokenizer_config.json"))
        let service = LocalTranscriptionService(bundledModelsDirectory: root)
        #expect(service.isInstalled(.small))
        await #expect(throws: LocalTranscriptionError.invalidTokenizer) {
            try await service.download(.small) { _ in Issue.record("Unexpected download") }
        }
        #expect(!service.isInstalled(.small))
        #expect(!service.hasLocalFiles(.small))
        try service.remove(.small)
        #expect(fs.fileExists(atPath: model.path))
        #expect(fs.fileExists(atPath: tokenizer.path))
    }

    @Test("A broken bundled Gemma installation cannot be deleted or replaced by a download")
    func brokenGemma() async throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appending(path: UUID().uuidString)
        let directory = root.appending(path: "Gemma")
        try fs.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }
        let config = directory.appending(path: "config.json")
        try Data("{}".utf8).write(to: config)
        let service = LocalEnhancementService(bundledModelsDirectory: root)
        #expect(!service.isInstalled)
        #expect(!service.hasLocalFiles)
        await #expect(throws: LocalEnhancementError.modelNotPrepared) {
            try await service.prepare(allowDownload: true) { _ in Issue.record("Unexpected download") }
        }
        try await service.deleteModel()
        #expect(fs.fileExists(atPath: config.path))
    }

    @Test("Every bundled Whisper variant transcribes a synthetic German dictation",
          .enabled(if: ProcessInfo.processInfo.environment["KLARZEILE_BUNDLED_TEST_ROOT"] != nil))
    func whisperInference() async throws {
        let env = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try #require(env["KLARZEILE_BUNDLED_TEST_ROOT"]))
        let input = URL(fileURLWithPath: try #require(env["KLARZEILE_BUNDLED_TEST_AUDIO"]))
        let file = try AVAudioFile(forReading: input)
        let buffer = try #require(AVAudioPCMBuffer(
            pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)
        ))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData?[0])
        let raw = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        let samples = AudioResampler.resample(raw, from: file.processingFormat.sampleRate)
        let service = LocalTranscriptionService(bundledModelsDirectory: root)
        for variant in WhisperModel.allCases {
            try #require(service.isInstalled(variant), "Missing bundled model \(variant.rawValue)")
            let text = try await service.transcribe(samples, model: variant, language: .german)
            #expect(text.localizedCaseInsensitiveContains("Bahnhof"), "Whisper \(variant.rawValue)")
            #expect(text.localizedCaseInsensitiveContains("Berlin"), "Whisper \(variant.rawValue)")
            service.unload()
        }
    }

    @Test("Bundled Gemma handles a cold start and two local dictations",
          .enabled(if: ProcessInfo.processInfo.environment["KLARZEILE_BUNDLED_TEST_ROOT"] != nil))
    func gemmaInference() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["KLARZEILE_BUNDLED_TEST_ROOT"])
        let service = LocalEnhancementService(bundledModelsDirectory: URL(fileURLWithPath: path))
        try #require(service.isInstalled)
        try await service.prepare(allowDownload: false)
        for text in ["Wir treffen uns äh morgen um 9 Uhr.", "Das ist ein Test."] {
            let result = try await service.enhance(text, language: .german)
            #expect(!result.isEmpty)
            #expect(!result.contains("<turn|>"))
            #expect(!result.contains("äh"))
        }
        await service.unload()
    }
}
#endif
