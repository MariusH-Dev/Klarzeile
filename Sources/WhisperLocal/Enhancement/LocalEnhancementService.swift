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

actor LocalEnhancementService {
    static let modelIdentifier = "mlx-community/gemma-4-e2b-it-4bit"
    static let installedDefaultsKey = "gemma4ModelInstalled"

    private let hubClient: HubClient
    private var modelContainer: ModelContainer?

    init() {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        let cacheDirectory = applicationSupport
            .appending(path: "Klarzeile/Models/Gemma4", directoryHint: .isDirectory)

        hubClient = HubClient(cache: HubCache(cacheDirectory: cacheDirectory))
    }

    nonisolated static func isInstalled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: installedDefaultsKey)
    }

    func prepare(
        progressHandler: @Sendable @escaping (Double) -> Void = { _ in }
    ) async throws {
        guard modelContainer == nil else {
            progressHandler(1)
            return
        }

        let container = try await LLMModelFactory.shared.loadContainer(
            from: #hubDownloader(hubClient),
            using: #huggingFaceTokenizerLoader(),
            configuration: LLMRegistry.gemma4_e2b_it_4bit,
            progressHandler: { progress in
                progressHandler(progress.fractionCompleted)
            }
        )

        modelContainer = container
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

        let output = try await session.respond(
            to: TranscriptEnhancementPrompt.userPrompt(for: transcript)
        )
        return try TranscriptEnhancementPrompt.sanitizedOutput(output, comparedTo: transcript)
    }
}
