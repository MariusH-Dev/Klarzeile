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

    init(modelsDirectory: URL = URL.applicationSupportDirectory
        .appending(path: "Klarzeile/Models", directoryHint: .isDirectory)) {
        cache = HubCache(cacheDirectory: modelsDirectory.appending(path: "Gemma4", directoryHint: .isDirectory))
    }

    nonisolated var isInstalled: Bool { localDirectory != nil }
    // Include interrupted downloads and unreadable snapshots in storage management.
    nonisolated var hasLocalFiles: Bool {
        FileManager.default.fileExists(atPath: cache.cacheDirectory.path)
    }

    func deleteModel() throws {
        unload()
        guard hasLocalFiles else { return }
        // Only this app's dedicated Gemma directory. Never follow a snapshot link
        // or a revision from the cache to determine what should be removed.
        try FileManager.default.removeItem(atPath: cache.cacheDirectory.path)
    }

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
        try Task.checkCancellation()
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
        let container = try await LLMModelFactory.shared.loadContainer(
            from: #hubDownloader(hubClient),
            using: #huggingFaceTokenizerLoader(),
            configuration: configuration,
            progress: .download { progress in progressHandler(progress.fractionCompleted) }
        )
        try Task.checkCancellation()
        modelContainer = container
    }

    func unload() {
        modelContainer = nil
    }

    func enhance(_ transcript: String, language: TranscriptionLanguage) async throws -> String {
        try Task.checkCancellation()
        guard let modelContainer else {
            throw LocalEnhancementError.modelNotPrepared
        }

        let maximumTokens = max(96, min(1_024, transcript.count / 2 + 96))
        let session = ChatSession(
            modelContainer,
            instructions: TranscriptEnhancementPrompt.instructions(for: language),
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
            try Task.checkCancellation()
            switch event {
            case .chunk(let text):
                output += text
            case .info(let completion):
                // Never paste a partial dictation after hitting the token limit.
                guard case .stop = completion.stopReason else { throw LocalEnhancementError.invalidOutput }
                finished = true
            case .reasoning, .steering:
                // Only answer text belongs in the transcript.
                continue
            case .toolCall, .rejectedToolCall:
                throw LocalEnhancementError.invalidOutput
            }
        }
        try Task.checkCancellation()
        guard finished else { throw LocalEnhancementError.invalidOutput }
        return try TranscriptEnhancementPrompt.sanitizedOutput(output, comparedTo: transcript)
    }
}
