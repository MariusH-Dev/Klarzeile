import Foundation
import WhisperKit

enum LocalTranscriptionError: LocalizedError {
    case modelMissing
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .modelMissing:
            "Das ausgewählte Whisper-Modell ist noch nicht lokal installiert."
        case .emptyTranscript:
            "In der Aufnahme wurde keine Sprache erkannt."
        }
    }
}

@MainActor
final class LocalTranscriptionService {
    private let defaults: UserDefaults
    private let modelsDirectory: URL
    private var whisperKit: WhisperKit?
    private var loadedModel: WhisperModel?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let applicationSupport = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        modelsDirectory = (applicationSupport ?? FileManager.default.temporaryDirectory)
            .appending(path: "Klarzeile/Models", directoryHint: .isDirectory)

        try? FileManager.default.createDirectory(
            at: modelsDirectory,
            withIntermediateDirectories: true
        )
    }

    func isInstalled(_ model: WhisperModel) -> Bool {
        guard let path = defaults.string(forKey: modelPathKey(model)) else { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    func prepare(_ model: WhisperModel) async throws {
        guard loadedModel != model || whisperKit == nil else { return }
        guard let path = defaults.string(forKey: modelPathKey(model)),
              FileManager.default.fileExists(atPath: path) else {
            throw LocalTranscriptionError.modelMissing
        }

        whisperKit = try await WhisperKit(
            modelFolder: path,
            tokenizerFolder: modelsDirectory,
            verbose: false,
            prewarm: true,
            load: true,
            download: false
        )
        loadedModel = model
    }

    func download(
        _ model: WhisperModel,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let modelURL = try await WhisperKit.download(
            variant: model.rawValue,
            downloadBase: modelsDirectory
        ) { downloadProgress in
            progress(downloadProgress.fractionCompleted)
        }

        defaults.set(modelURL.path, forKey: modelPathKey(model))
        whisperKit = nil
        loadedModel = nil
        try await prepare(model)
    }

    func transcribe(
        _ samples: [Float],
        model: WhisperModel,
        language: TranscriptionLanguage
    ) async throws -> String {
        try await prepare(model)
        guard let whisperKit else {
            throw LocalTranscriptionError.modelMissing
        }

        let options = DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: language.whisperCode,
            temperature: 0,
            usePrefillPrompt: language.whisperCode != nil,
            skipSpecialTokens: true,
            withoutTimestamps: true
        )
        let results = try await whisperKit.transcribe(
            audioArray: samples,
            decodeOptions: options
        )
        let text = TranscriptFormatter.normalized(results.map(\.text))
        guard !text.isEmpty else {
            throw LocalTranscriptionError.emptyTranscript
        }
        return text
    }

    private func modelPathKey(_ model: WhisperModel) -> String {
        "modelPath.\(model.rawValue)"
    }
}
