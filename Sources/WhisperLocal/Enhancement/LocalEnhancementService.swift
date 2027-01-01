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
            #if KLARZEILE_STORE || os(iOS)
            "Die mitgelieferten Gemma-Dateien konnten nicht geladen werden. Bitte installiere Klarzeile erneut."
            #else
            "Gemma 4 ist noch nicht einsatzbereit."
            #endif
        case .invalidOutput:
            "Gemma 4 hat kein verwendbares Transkript erzeugt."
        }
    }
}

actor LocalEnhancementService: EnhancementService {
    #if KLARZEILE_STORE || os(iOS)
    static let usesBundledModels = true
    #else
    static let usesBundledModels = false
    #endif

    // Keep the expected snapshot layout and the tested weights in sync.
    private static let revision = "238767527555cb75a05732a84dff5d6ba0dd6809"
    private let modelsDirectory: URL
    private let isBundled: Bool
    private nonisolated var cache: HubCache {
        HubCache(cacheDirectory: modelsDirectory.appending(path: "Gemma4", directoryHint: .isDirectory))
    }
    private var modelContainer: ModelContainer?

    init(modelsDirectory: URL? = nil, bundledModelsDirectory: URL? = nil) {
        #if KLARZEILE_STORE || os(iOS)
        #if DEBUG && !os(iOS)
        if let modelsDirectory, bundledModelsDirectory == nil {
            self.modelsDirectory = modelsDirectory
            isBundled = false
            return
        }
        #endif
        let resources = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        self.modelsDirectory = bundledModelsDirectory ?? resources.appending(path: "Models", directoryHint: .isDirectory)
        isBundled = true
        #else
        self.modelsDirectory = modelsDirectory ?? URL.applicationSupportDirectory
            .appending(path: "Klarzeile/Models", directoryHint: .isDirectory)
        isBundled = false
        #endif
    }

    nonisolated var isInstalled: Bool { localDirectory != nil }
    // Include interrupted downloads and unreadable snapshots in storage management.
    nonisolated var hasLocalFiles: Bool {
        !isBundled && FileManager.default.fileExists(atPath: cache.cacheDirectory.path)
    }

    func deleteModel() throws {
        guard !isBundled else { return }
        unload()
        guard hasLocalFiles else { return }
        // Only this app's dedicated Gemma directory. Never follow a snapshot link
        // or a revision from the cache to determine what should be removed.
        try FileManager.default.removeItem(atPath: cache.cacheDirectory.path)
    }

    // Treat missing files and dangling snapshot symlinks as an incomplete install.
    // A previous launch's UserDefaults flag cannot establish readiness.
    private nonisolated var localDirectory: URL? {
        let files = ["config.json", "model.safetensors", "tokenizer.json", "tokenizer_config.json", "chat_template.jinja"]
        if isBundled {
            let directory = modelsDirectory.appending(path: "Gemma", directoryHint: .isDirectory)
            guard files.allSatisfy({ name in
                let file = directory.appending(path: name)
                guard let details = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
                return details.isRegularFile == true && (details.fileSize ?? 0) > 0
            }) else { return nil }
            return directory
        }
        guard let repo = Repo.ID(rawValue: LLMRegistry.gemma4_e2b_it_4bit.name) else { return nil }
        // Earlier versions downloaded main. Reuse an existing complete snapshot offline.
        let legacy = cache.resolveRevision(repo: repo, kind: .model, ref: "main")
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

        #if KLARZEILE_STORE || os(iOS)
        guard let directory = localDirectory else { throw LocalEnhancementError.modelNotPrepared }
        let container: ModelContainer
        do {
            // Keep Gemma's stop tokens, even though both sources are local.
            var configuration = LLMRegistry.gemma4_e2b_it_4bit
            configuration.id = .directory(directory)
            // A nil tokenizerSource means MLX reads from the same directory.
            guard configuration.tokenizerSource == nil else { throw LocalEnhancementError.modelNotPrepared }
            container = try await LLMModelFactory.shared.loadContainer(
                from: NoDownloads(), using: #huggingFaceTokenizerLoader(), configuration: configuration
            )
        } catch {
            try Task.checkCancellation()
            throw LocalEnhancementError.modelNotPrepared
        }
        #else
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
        #endif
        try Task.checkCancellation()
        modelContainer = container
    }

    func unload() {
        modelContainer = nil
    }

    #if KLARZEILE_STORE || os(iOS)
    // The configuration-aware MLX overload requires a Downloader. Reject any
    // unexpected remote request before creating a network client or cache.
    private struct NoDownloads: MLXLMCommon.Downloader {
        func download(
            id: String, revision: String?, matching patterns: [String], useLatest: Bool,
            progressHandler: @escaping @Sendable (Progress) -> Void
        ) async throws -> URL {
            throw LocalEnhancementError.modelNotPrepared
        }
    }
    #endif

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
