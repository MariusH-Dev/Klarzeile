import Foundation
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

enum LocalEnhancementError: LocalizedError {
    case modelNotPrepared
    case invalidOutput

    var errorDescription: String? {
        switch self {
        case .modelNotPrepared:
            "Gemma 4 ist noch nicht einsatzbereit."
        case .invalidOutput:
            "Gemma 4 hat kein verwendbares Transkript erzeugt."
        }
    }
}

actor LocalEnhancementService: EnhancementService {
    // Keep the expected snapshot layout and the tested weights in sync.
    private static let revision = "238767527555cb75a05732a84dff5d6ba0dd6809"
    private let cache: HubCache
    private var modelContainer: ModelContainer?

    init(cacheDirectory: URL = URL.applicationSupportDirectory
        .appending(path: "Klarzeile/Models/Gemma4", directoryHint: .isDirectory)) {
        cache = HubCache(cacheDirectory: cacheDirectory)
    }

    nonisolated var isInstalled: Bool { localDirectory != nil }

    // Treat missing files and dangling snapshot symlinks as an incomplete install.
    // A previous launch's UserDefaults flag cannot establish readiness.
    private nonisolated var localDirectory: URL? {
        guard let repo = Repo.ID(rawValue: LLMRegistry.gemma4_e2b_it_4bit.name) else { return nil }
        // Earlier versions downloaded main. Reuse an existing complete snapshot offline.
        let legacy = cache.resolveRevision(repo: repo, kind: .model, ref: "main")
        let files = ["config.json", "model.safetensors", "tokenizer.json", "tokenizer_config.json", "chat_template.jinja"]
        for revision in [Self.revision, legacy].compactMap({ $0 }) {
            guard let directory = try? cache.snapshotPath(repo: repo, kind: .model, commitHash: revision)
            else { continue }
            if files.allSatisfy({ FileManager.default.isReadableFile(atPath: directory.appending(path: $0).path) }) {
                return directory
            }
        }
        return nil
    }

    func prepare(
        allowDownload: Bool,
        progressHandler: @Sendable @escaping (Double) -> Void = { _ in }
    ) async throws {
        guard modelContainer == nil else { return }

        var configuration = LLMRegistry.gemma4_e2b_it_4bit
        if allowDownload {
            configuration.id = .id(configuration.name, revision: Self.revision)
        } else {
            guard let directory = localDirectory else { throw LocalEnhancementError.modelNotPrepared }
            // MLX resolves .directory without contacting the Hub. Keep Gemma's stop tokens.
            configuration.id = .directory(directory)
        }
        let hubClient = HubClient(host: HubClient.defaultHost, bearerToken: nil, cache: cache)
        modelContainer = try await LLMModelFactory.shared.loadContainer(
            from: #hubDownloader(hubClient),
            using: #huggingFaceTokenizerLoader(),
            configuration: configuration,
            progressHandler: { progress in progressHandler(progress.fractionCompleted) }
        )
    }

    func enhance(_ transcript: String) async throws -> String {
        guard let modelContainer else {
            throw LocalEnhancementError.modelNotPrepared
        }

        let maximumTokens = max(96, min(1_024, transcript.count / 2 + 96))
        let session = ChatSession(
            modelContainer,
            instructions: TranscriptEnhancementPrompt.instructions,
            generateParameters: GenerateParameters(
                maxTokens: maximumTokens,
                maxKVSize: 2_048,
                kvBits: 8,
                temperature: 0
            )
        )

        let stream = session.streamDetails(to: TranscriptEnhancementPrompt.userPrompt(for: transcript))
        var output = ""
        var finished = false
        for try await event in stream {
            switch event {
            case .chunk(let text):
                output += text
            case .info(let completion):
                // Never paste a partial dictation after hitting the token limit.
                guard case .stop = completion.stopReason else { throw LocalEnhancementError.invalidOutput }
                finished = true
            case .toolCall:
                throw LocalEnhancementError.invalidOutput
            }
        }
        guard finished else { throw LocalEnhancementError.invalidOutput }
        return try TranscriptEnhancementPrompt.sanitizedOutput(output, comparedTo: transcript)
    }
}
