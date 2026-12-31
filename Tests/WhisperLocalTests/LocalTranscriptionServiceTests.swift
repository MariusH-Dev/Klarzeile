import Foundation
import Testing
@testable import Klarzeile

@Suite("Whisper installation")
@MainActor
struct LocalTranscriptionServiceTests {
    @Test("An empty model folder or missing tokenizer requires an explicit download")
    func incompleteModel() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let service = fixture.service
        fixture.defaults.set(fixture.folder.path, forKey: "modelPath.small")
        #expect(!service.isInstalled(.small))

        try fixture.writeComponents()
        #expect(!service.isInstalled(.small))

        try fixture.writeTokenizer()
        #expect(!service.isInstalled(.small))
        try Data("invalid".utf8).write(to: fixture.tokenizer.appending(path: "tokenizer_config.json"))
        #expect(service.isInstalled(.small))
        await #expect(throws: LocalTranscriptionError.invalidTokenizer) {
            try await service.prepare(.small)
        }
        // A failed local load must expose the download/repair action on both platforms.
        #expect(!service.isInstalled(.small))
        #expect(service.hasLocalFiles(.small))
        try service.remove(.small)
        #expect(!service.hasLocalFiles(.small))
    }

    @Test("Saved Mac paths and relative iPhone names both use the current container")
    func mobilePaths() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        try fixture.writeComponents()
        try fixture.writeTokenizer()
        try Data("{}".utf8).write(to: fixture.tokenizer.appending(path: "tokenizer_config.json"))
        for path in [fixture.folder.path, fixture.folder.lastPathComponent] {
            fixture.defaults.set(path, forKey: "modelPath.small")
            #expect(fixture.service.isInstalled(.small))
        }
        fixture.defaults.set("openai_whisper-tiny", forKey: "modelPath.small")
        #expect(!fixture.service.isInstalled(.small))
    }

    @Test("Removal cleans interrupted downloads and metadata for only the chosen variant")
    func removeOneModel() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let files = FileManager.default
        let tiny = fixture.repo.appending(path: "openai_whisper-tiny")
        let metadata = fixture.repo.appending(path: ".cache/huggingface/download/openai_whisper-small")
        try files.createDirectory(at: tiny, withIntermediateDirectories: true)
        try files.createDirectory(at: metadata, withIntermediateDirectories: true)
        try Data([1]).write(to: metadata.appending(path: "encoder.incomplete"))
        try fixture.writeTokenizer()
        fixture.defaults.set(tiny.path, forKey: "modelPath.small")
        fixture.defaults.set(tiny.lastPathComponent, forKey: "modelPath.tiny")

        #expect(fixture.service.hasLocalFiles(.small))
        try fixture.service.remove(.small)
        #expect(!fixture.service.hasLocalFiles(.small))
        #expect(!files.fileExists(atPath: metadata.path))
        #expect(!files.fileExists(atPath: fixture.tokenizer.path))
        #expect(files.fileExists(atPath: tiny.path))
        #expect(fixture.defaults.string(forKey: "modelPath.small") == nil)
        #expect(fixture.defaults.string(forKey: "modelPath.tiny") == tiny.lastPathComponent)
        try fixture.service.remove(.small)
    }

    @Test("Removal refuses an indirect path to an unrelated folder")
    func refusesSymlink() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let files = FileManager.default
        let unrelated = fixture.models.appending(path: "other")
        let protectedFolder = unrelated.appending(path: "openai_whisper-small")
        try files.createDirectory(at: protectedFolder, withIntermediateDirectories: true)
        try files.createDirectory(at: fixture.repo.deletingLastPathComponent(), withIntermediateDirectories: true)
        try files.createSymbolicLink(at: fixture.repo, withDestinationURL: unrelated)
        #expect(throws: CocoaError.self) { try fixture.service.remove(.small) }
        #expect(files.fileExists(atPath: protectedFolder.path))
    }

    @Test("Large v3 Turbo has a distinct model folder and uses the large-v3 tokenizer")
    func removeTurbo() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let files = FileManager.default
        let model = fixture.repo.appending(path: "openai_whisper-\(WhisperModel.largeTurbo.rawValue)")
        let tokenizer = fixture.models.appending(path: "models/openai/whisper-large-v3")
        try files.createDirectory(at: model, withIntermediateDirectories: true)
        try files.createDirectory(at: tokenizer, withIntermediateDirectories: true)
        try fixture.writeTokenizer()
        #expect(fixture.service.hasLocalFiles(.largeTurbo))
        try fixture.service.remove(.largeTurbo)
        #expect(!files.fileExists(atPath: model.path))
        #expect(!files.fileExists(atPath: tokenizer.path))
        #expect(files.fileExists(atPath: fixture.tokenizer.path))
    }

    @Test("Cancelled loads stop before examining the model or starting network work")
    func cancelledLoad() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let service = fixture.service
        let task = Task { @MainActor in
            try await service.download(.small) { _ in Issue.record("Unexpected progress") }
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!service.hasLocalFiles(.small))
    }

    @MainActor
    private struct Fixture {
        let suite: String
        let defaults: UserDefaults
        let models: URL
        let service: LocalTranscriptionService
        var repo: URL { models.appending(path: "models/argmaxinc/whisperkit-coreml") }
        var folder: URL { repo.appending(path: "openai_whisper-small") }
        var tokenizer: URL { models.appending(path: "models/openai/whisper-small") }

        init() throws {
            let suite = UUID().uuidString
            let defaults = try #require(UserDefaults(suiteName: suite))
            let models = FileManager.default.temporaryDirectory.appending(path: suite)
            self.suite = suite
            self.defaults = defaults
            self.models = models
            service = LocalTranscriptionService(defaults: defaults, modelsDirectory: models)
        }

        func writeComponents() throws {
            for component in ["MelSpectrogram", "AudioEncoder", "TextDecoder"] {
                let bundle = folder.appending(path: "\(component).mlmodelc")
                try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
                try Data([1]).write(to: bundle.appending(path: "coremldata.bin"))
            }
        }

        func writeTokenizer() throws {
            try FileManager.default.createDirectory(at: tokenizer, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: tokenizer.appending(path: "tokenizer.json"))
        }

        func cleanUp() {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: models)
        }
    }
}
