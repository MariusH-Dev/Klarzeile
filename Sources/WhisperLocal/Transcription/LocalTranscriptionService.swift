import Foundation
import WhisperKit

enum LocalTranscriptionError: LocalizedError {
    case modelMissing
    case invalidTokenizer
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        #if KLARZEILE_STORE || os(iOS)
        case .modelMissing:
            "Das mitgelieferte Whisper-Modell fehlt oder ist beschädigt. Bitte installiere Klarzeile erneut."
        case .invalidTokenizer:
            "Die mitgelieferten Sprachdaten sind beschädigt. Bitte installiere Klarzeile erneut."
        #else
        case .modelMissing:
            "Das ausgewählte Whisper-Modell ist noch nicht lokal installiert."
        case .invalidTokenizer:
            "Die Sprachdaten sind beschädigt. Bitte lade das Whisper-Modell erneut."
        #endif
        case .emptyTranscript:
            "In der Aufnahme wurde keine Sprache erkannt."
        }
    }
}

@MainActor
final class LocalTranscriptionService {
    #if KLARZEILE_STORE || os(iOS)
    nonisolated static let usesBundledModels = true
    #else
    nonisolated static let usesBundledModels = false
    #endif

    private let defaults: UserDefaults
    private let modelsDirectory: URL
    private let isBundled: Bool
    private var whisperKit: WhisperKit?
    private var loadedModel: WhisperModel?
    private var loadID = UUID()
    private var needsRepair: Set<WhisperModel> = []

    init(defaults: UserDefaults = .standard, modelsDirectory: URL? = nil, bundledModelsDirectory: URL? = nil) {
        self.defaults = defaults
        #if KLARZEILE_STORE || os(iOS)
        // Explicit cache fixtures exercise the direct edition's storage tests.
        // A shipped Store app always uses its immutable resources.
        #if DEBUG && !os(iOS)
        if let modelsDirectory, bundledModelsDirectory == nil {
            self.modelsDirectory = modelsDirectory
            self.isBundled = false
            return
        }
        #endif
        let resources = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        self.modelsDirectory = bundledModelsDirectory ?? resources.appending(path: "Models", directoryHint: .isDirectory)
        isBundled = true
        #else
        isBundled = false
        self.modelsDirectory = modelsDirectory ?? URL.applicationSupportDirectory
            .appending(path: "Klarzeile/Models", directoryHint: .isDirectory)

        try? FileManager.default.createDirectory(
            at: self.modelsDirectory,
            withIntermediateDirectories: true
        )
        #endif
    }

    func isInstalled(_ model: WhisperModel) -> Bool {
        !needsRepair.contains(model) && installation(for: model) != nil
    }

    func hasLocalFiles(_ model: WhisperModel) -> Bool {
        !isBundled && files(for: model).locations.contains { FileManager.default.fileExists(atPath: $0.path) }
    }

    func unload() {
        loadID = UUID()
        whisperKit = nil
        loadedModel = nil
    }

    /// Also remove interrupted downloads and their per-variant Hub metadata.
    /// Never pass a path supplied by UserDefaults to removeItem.
    func remove(_ model: WhisperModel) throws {
        guard !isBundled else { return }
        if loadedModel == model || loadedModel == nil { unload() }
        let locations = files(for: model).locations.filter { FileManager.default.fileExists(atPath: $0.path) }
        for directory in locations {
            guard directory.resolvingSymlinksInPath().path == directory.path else {
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        for directory in locations {
            try FileManager.default.removeItem(at: directory)
        }
        defaults.removeObject(forKey: modelPathKey(model))
        needsRepair.remove(model)
    }

    func prepare(_ model: WhisperModel) async throws {
        try Task.checkCancellation()
        guard loadedModel != model || whisperKit == nil else { return }
        guard let installed = installation(for: model) else {
            throw LocalTranscriptionError.modelMissing
        }
        unload()
        let id = loadID
        // WhisperKit falls back to the Hub on tokenizer parse errors even with
        // download: false. Reject broken local data before automatic preparation.
        let tokenizer: TokenizerWrapper
        do {
            tokenizer = try await AutoTokenizerWrapper.from(modelFolder: installed.tokenizer)
        } catch {
            try checkLoad(id)
            needsRepair.insert(model)
            throw LocalTranscriptionError.invalidTokenizer
        }
        try await load(model, from: installed.folder, id: id, tokenizer: tokenizer)
    }

    func download(
        _ model: WhisperModel,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try Task.checkCancellation()
        #if KLARZEILE_STORE || os(iOS)
        try await prepare(model)
        #else
        // The Hub can return a corrupt cached file when its metadata matches.
        // Keep resumable partial downloads unless loading the files actually failed.
        if needsRepair.contains(model) { try remove(model) }
        unload()
        let id = loadID
        let folder = try await WhisperKit.download(
            variant: model.rawValue,
            downloadBase: modelsDirectory
        ) { downloadProgress in
            guard !Task.isCancelled else { return }
            progress(downloadProgress.fractionCompleted)
        }

        // The tokenizer may still need downloading during the first load.
        try await load(model, from: folder, id: id)
        try checkLoad(id)
        // The iOS app container may move during an update.
        defaults.set(folder.lastPathComponent, forKey: modelPathKey(model))
        #endif
    }

    private func checkLoad(_ id: UUID) throws {
        try Task.checkCancellation()
        guard loadID == id else { throw CancellationError() }
    }

    private func load(_ model: WhisperModel, from folder: URL, id: UUID, tokenizer: TokenizerWrapper? = nil) async throws {
        try checkLoad(id)
        let candidate: WhisperKit
        do {
            #if KLARZEILE_STORE || os(iOS)
            guard let tokenizer else { throw LocalTranscriptionError.invalidTokenizer }
            candidate = try await BundledWhisperKit(folder: folder, tokenizer: tokenizer)
            #else
            candidate = try await WhisperKit(
                modelFolder: folder.path,
                tokenizerFolder: modelsDirectory,
                verbose: false,
                prewarm: true,
                load: true,
                download: false
            )
            #endif
        } catch {
            try checkLoad(id)
            needsRepair.insert(model)
            #if KLARZEILE_STORE || os(iOS)
            throw error as? LocalTranscriptionError ?? LocalTranscriptionError.modelMissing
            #else
            throw error
            #endif
        }
        try checkLoad(id)
        whisperKit = candidate
        loadedModel = model
        needsRepair.remove(model)
    }

    func transcribe(
        _ samples: [Float],
        model: WhisperModel,
        language: TranscriptionLanguage
    ) async throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { throw LocalTranscriptionError.emptyTranscript }
        try await prepare(model)
        guard loadedModel == model, let whisperKit else {
            throw LocalTranscriptionError.modelMissing
        }
        let id = loadID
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
        try checkLoad(id)
        let text = TranscriptFormatter.normalized(results.map(\.text))
        guard !text.isEmpty else {
            throw LocalTranscriptionError.emptyTranscript
        }
        return text
    }

    private func files(for model: WhisperModel) -> WhisperFiles {
        WhisperFiles(model: model, root: modelsDirectory)
    }

    private func installation(for model: WhisperModel) -> (folder: URL, tokenizer: URL)? {
        let files = files(for: model)
        if isBundled {
            guard files.hasModel, files.hasBundledTokenizer else { return nil }
            return (files.folder, files.tokenizer)
        }
        // Older Mac versions saved the absolute path. Only the final component
        // identifies the variant, and the current container determines the root.
        guard let path = defaults.string(forKey: modelPathKey(model)),
              URL(filePath: path).lastPathComponent == files.folder.lastPathComponent,
              files.hasModel, let tokenizer = files.localTokenizer else { return nil }
        return (files.folder, tokenizer)
    }

    private func modelPathKey(_ model: WhisperModel) -> String {
        "modelPath.\(model.rawValue)"
    }
}

private struct WhisperFiles {
    let root: URL
    let folder: URL
    let metadata: URL
    let tokenizer: URL
    var locations: [URL] { [folder, metadata, tokenizer] }

    init(model: WhisperModel, root: URL) {
        self.root = root.resolvingSymlinksInPath()
        let repo = self.root.appending(path: "models/argmaxinc/whisperkit-coreml")
        let name = "openai_whisper-\(model.rawValue)"
        folder = repo.appending(component: name)
        metadata = repo.appending(path: ".cache/huggingface/download").appending(component: name)
        let variant = model.rawValue.hasPrefix("large-v3") ? "large-v3" : model.rawValue
        tokenizer = self.root.appending(path: "models/openai/whisper-\(variant)")
    }

    var hasModel: Bool {
        let files = FileManager.default
        for component in ["MelSpectrogram", "AudioEncoder", "TextDecoder"] {
            let url = ModelUtilities.detectModelURL(inFolder: folder, named: component)
            guard files.isReadableFile(atPath: url.path) else { return false }
            if url.pathExtension == "mlmodelc" {
                guard let entries = try? files.contentsOfDirectory(atPath: url.path),
                      !entries.isEmpty else { return false }
            }
        }
        return true
    }

    var hasBundledTokenizer: Bool {
        ["tokenizer.json", "tokenizer_config.json"].allSatisfy {
            FileManager.default.isReadableFile(atPath: tokenizer.appending(path: $0).path)
        }
    }

    var localTokenizer: URL? {
        // Match WhisperKit's search order, including tokenizers bundled in the model.
        let nested = folder.appending(path: "models/openai").appending(component: tokenizer.lastPathComponent)
        let candidates = [tokenizer, root, folder, nested]
        let files = FileManager.default
        guard let directory = candidates.first(where: {
            files.fileExists(atPath: $0.appending(path: "tokenizer.json").path)
        }), files.isReadableFile(atPath: directory.appending(path: "tokenizer_config.json").path)
        else { return nil }
        return directory
    }
}

#if KLARZEILE_STORE || os(iOS)
// WhisperKit's default loadTokenizerIfNeeded() can download missing or malformed
// tokenizers even when model downloads are disabled. Never invoke it in the app.
private final class BundledWhisperKit: WhisperKit {
    private let localTokenizer: BundledWhisperTokenizer

    init(folder: URL, tokenizer: TokenizerWrapper) async throws {
        localTokenizer = try BundledWhisperTokenizer(tokenizer)
        try await super.init(WhisperKitConfig(
            modelFolder: folder.path, verbose: false, prewarm: true, load: true, download: false
        ))
    }

    override func loadTokenizerIfNeeded() async throws {
        // The large-v3 vocabulary has one extra language token. Check that the
        // tokenizer and the loaded decoder agree before handing over token IDs.
        guard textDecoder.logitsSize == localTokenizer.vocabularySize else {
            throw LocalTranscriptionError.invalidTokenizer
        }
        textDecoder.isModelMultilingual = true
        tokenizer = localTokenizer
    }
}

// WhisperKit 1.2 exposes its tokenizer protocol but not the initializer of its
// adapter. Wrap the exact, already parsed local tokenizer instead of reloading it.
private struct BundledWhisperTokenizer: WhisperTokenizer {
    private let base: TokenizerWrapper
    let specialTokens: SpecialTokens
    let allLanguageTokens: Set<Int>
    let vocabularySize: Int

    init(_ base: TokenizerWrapper) throws {
        self.base = base
        func token(_ name: String) throws -> Int {
            // Unknown symbols may resolve to the end token, so verify both ways.
            guard let id = base.convertTokenToId(name), base.convertIdToToken(id) == name else {
                throw LocalTranscriptionError.invalidTokenizer
            }
            return id
        }
        let end = try token("<|endoftext|>")
        let silence = (try? token("<|nospeech|>")) ?? (try? token("<|nocaptions|>"))
        guard let silence, let space = base.encode(text: " ", addSpecialTokens: false).first else {
            throw LocalTranscriptionError.invalidTokenizer
        }
        specialTokens = try SpecialTokens(
            endToken: end, englishToken: token("<|en|>"), noSpeechToken: silence,
            noTimestampsToken: token("<|notimestamps|>"), specialTokenBegin: end,
            startOfPreviousToken: token("<|startofprev|>"), startOfTranscriptToken: token("<|startoftranscript|>"),
            timeTokenBegin: token("<|0.00|>"), transcribeToken: token("<|transcribe|>"),
            translateToken: token("<|translate|>"), whitespaceToken: space
        )
        allLanguageTokens = Set(Constants.languages.values.compactMap { try? token("<|\($0)|>") })
        vocabularySize = try token("<|30.00|>") + 1
        guard allLanguageTokens.contains(specialTokens.englishToken) else {
            throw LocalTranscriptionError.invalidTokenizer
        }
    }

    func encode(text: String) -> [Int] { base.encode(text: text) }
    func decode(tokens: [Int]) -> String { base.decode(tokens: tokens) }
    func convertTokenToId(_ token: String) -> Int? { base.convertTokenToId(token) }
    func convertIdToToken(_ id: Int) -> String? { base.convertIdToToken(id) }

    // Klarzeile does not request word timestamps. Keep byte-level subwords
    // together for callers that ask for the tokenizer's word mapping.
    func splitToWordTokens(tokenIds: [Int]) -> (words: [String], wordTokens: [[Int]]) {
        var groups: [[Int]] = []
        for id in tokenIds {
            if groups.isEmpty || id >= specialTokens.specialTokenBegin ||
                base.convertIdToToken(id)?.hasPrefix("Ġ") == true {
                groups.append([id])
            } else {
                groups[groups.count - 1].append(id)
            }
        }
        return (groups.map { base.decode(tokens: $0) }, groups)
    }
}
#endif
