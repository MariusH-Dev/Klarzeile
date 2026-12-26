import Foundation
import Testing
@testable import Klarzeile

@Suite("Whisper installation")
@MainActor
struct LocalTranscriptionServiceTests {
    @Test("An empty model folder or missing tokenizer requires an explicit download")
    func incompleteModel() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        let models = FileManager.default.temporaryDirectory.appending(path: suite)
        let folder = models.appending(path: "openai_whisper-small")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: models)
        }

        defaults.set(folder.path, forKey: "modelPath.small")
        let service = LocalTranscriptionService(defaults: defaults, modelsDirectory: models)
        #expect(!service.isInstalled(.small))

        for component in ["MelSpectrogram", "AudioEncoder", "TextDecoder"] {
            let bundle = folder.appending(path: "\(component).mlmodelc")
            try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
            try Data([1]).write(to: bundle.appending(path: "coremldata.bin"))
        }
        #expect(!service.isInstalled(.small))

        let tokenizer = models.appending(path: "models/openai/whisper-small")
        try FileManager.default.createDirectory(at: tokenizer, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: tokenizer.appending(path: "tokenizer.json"))
        #expect(!service.isInstalled(.small))
        try Data("invalid".utf8).write(to: tokenizer.appending(path: "tokenizer_config.json"))
        #expect(service.isInstalled(.small))
        await #expect(throws: LocalTranscriptionError.invalidTokenizer) {
            try await service.prepare(.small)
        }
    }
}
