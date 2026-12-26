import Foundation
import WhisperKit

enum LocalTranscriptionError: LocalizedError {
    case modelMissing
    case invalidTokenizer
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .modelMissing:
            "Das ausgewählte Whisper-Modell ist noch nicht lokal installiert."
        case .invalidTokenizer:
            "Die Sprachdaten sind beschädigt. Bitte lade das Whisper-Modell erneut."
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

    init(defaults: UserDefaults = .standard, modelsDirectory: URL? = nil) {
        self.defaults = defaults
        self.modelsDirectory = modelsDirectory ?? URL.applicationSupportDirectory
            .appending(path: "Klarzeile/Models", directoryHint: .isDirectory)

        try? FileManager.default.createDirectory(
            at: self.modelsDirectory,
            withIntermediateDirectories: true
        )
    }

    func isInstalled(_ model: WhisperModel) -> Bool {
        installation(for: model) != nil
    }

    func prepare(_ model: WhisperModel) async throws {
        guard loadedModel != model || whisperKit == nil else { return }
        guard let installed = installation(for: model) else {
            throw LocalTranscriptionError.modelMissing
        }
        // WhisperKit falls back to the Hub on tokenizer parse errors even with
        // download: false. Reject broken local data before automatic preparation.
        do {
            _ = try await AutoTokenizerWrapper.from(modelFolder: installed.tokenizer)
        } catch {
            throw LocalTranscriptionError.invalidTokenizer
        }
        try await load(model, from: installed.folder)
    }

    private func load(_ model: WhisperModel, from folder: URL) async throws {
        // Release the previous Core ML models before allocating their replacements.
        whisperKit = nil
        loadedModel = nil
        whisperKit = try await WhisperKit(
            modelFolder: folder.path,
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

        // The tokenizer may still need downloading during the first load.
        try await load(model, from: modelURL)
        defaults.set(modelURL.path, forKey: modelPathKey(model))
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

    private func installation(for model: WhisperModel) -> (folder: URL, tokenizer: URL)? {
        guard let path = defaults.string(forKey: modelPathKey(model)) else { return nil }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        let files = FileManager.default
        for component in ["MelSpectrogram", "AudioEncoder", "TextDecoder"] {
            let url = ModelUtilities.detectModelURL(inFolder: folder, named: component)
            guard files.isReadableFile(atPath: url.path) else { return nil }
            if url.pathExtension == "mlmodelc" {
                guard let entries = try? files.contentsOfDirectory(atPath: url.path),
                      !entries.isEmpty else { return nil }
            }
        }

        // Match WhisperKit's search order, including tokenizers bundled in the model.
        let variant = model == .largeTurbo ? "large-v3" : model.rawValue
        let repo = HubApiWrapper.Repo(id: "openai/whisper-\(variant)")
        let candidates = [
            HubApiWrapper(downloadBase: modelsDirectory).localRepoLocation(repo),
            modelsDirectory,
            folder,
            HubApiWrapper(downloadBase: folder).localRepoLocation(repo)
        ]
        guard let tokenizer = candidates.first(where: {
            files.fileExists(atPath: $0.appending(path: "tokenizer.json").path)
        }), files.isReadableFile(atPath: tokenizer.appending(path: "tokenizer_config.json").path)
        else { return nil }
        return (folder, tokenizer)
    }

    private func modelPathKey(_ model: WhisperModel) -> String {
        "modelPath.\(model.rawValue)"
    }
}
