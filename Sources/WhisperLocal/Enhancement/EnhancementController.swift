import Foundation
import Observation

protocol EnhancementService: Sendable {
    var isInstalled: Bool { get }
    var hasLocalFiles: Bool { get }
    func prepare(allowDownload: Bool, progressHandler: @escaping @Sendable (Double) -> Void) async throws
    func enhance(_ transcript: String, language: TranscriptionLanguage) async throws -> String
    func unload() async
    func deleteModel() async throws
}

@MainActor
@Observable
final class EnhancementController {
    private let service: any EnhancementService
    private var preparation: Task<Void, Never>?
    private var inference: Task<String, Error>?
    private var unloading: Task<Void, Never>?
    private var sessionID = UUID()
    private(set) var hasLocalFiles: Bool
    private(set) var isDeleting = false
    private(set) var deletionError: String?
    var canDeleteModel: Bool {
        hasLocalFiles && !phase.isBusy && unloading == nil && !isDeleting
    }
    private(set) var phase: EnhancementPhase = .notInstalled
    private(set) var warning: String?
    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            warning = nil
            if enabled {
                prepare()
            } else {
                stop()
            }
        }
    }

    init(service: any EnhancementService, enabled: Bool) {
        self.service = service
        self.hasLocalFiles = service.hasLocalFiles
        self.enabled = enabled
        if enabled, service.isInstalled { prepare() }
    }

    func cancelDownload() {
        guard case .downloading = phase else { return }
        stop()
    }

    func deleteModel() async {
        guard canDeleteModel else { return }
        isDeleting = true
        deletionError = nil
        warning = nil
        phase = .notInstalled
        do {
            try await service.deleteModel()
        } catch {
            deletionError = "Gemma 4 konnte nicht gelöscht werden. " + error.localizedDescription
        }
        hasLocalFiles = service.hasLocalFiles
        isDeleting = false
    }

    private func stop() {
        // A cancelled load can still emit progress or finish after a quick off/on.
        sessionID = UUID()
        preparation?.cancel()
        inference?.cancel()
        warning = nil
        phase = .notInstalled
        unloading = Task { [weak self, service, sessionID, unloading, preparation, inference] in
            await unloading?.value
            // Wait for pending file writes before allowing deletion or another download.
            await preparation?.value
            _ = await inference?.result
            await service.unload()
            guard self?.sessionID == sessionID else { return }
            self?.hasLocalFiles = service.hasLocalFiles
            self?.unloading = nil
        }
        preparation = nil
        inference = nil
    }

    /// Only the download button may start a network operation.
    func prepare(allowDownload: Bool = false) {
        guard enabled, !isDeleting, phase != .ready, !phase.isBusy else { return }
        guard service.isInstalled || allowDownload else {
            phase = .notInstalled
            return
        }

        phase = allowDownload ? .downloading(0) : .loading
        deletionError = nil
        sessionID = UUID()
        preparation = Task { [weak self, service, sessionID, unloading] in
            defer {
                if self?.sessionID == sessionID {
                    self?.preparation = nil
                    self?.hasLocalFiles = service.hasLocalFiles
                }
            }
            await unloading?.value
            guard !Task.isCancelled else { return }
            self?.unloading = nil
            do {
                try await service.prepare(allowDownload: allowDownload) { [weak self] progress in
                    Task { @MainActor in
                        guard let self, self.sessionID == sessionID,
                              case .downloading = self.phase, progress.isFinite else { return }
                        self.phase = .downloading(min(1, max(0, progress)))
                    }
                }
                guard !Task.isCancelled else { return }
                self?.phase = .ready
                self?.warning = nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }

    func enhance(
        _ transcript: String,
        language: TranscriptionLanguage = .automatic
    ) async -> (text: String, originalText: String?) {
        guard enabled else { return (transcript, nil) }

        // Join a local warm-up, but never block dictation on a model download.
        if case .failed = phase { prepare() }
        let session = sessionID
        if phase == .loading { await preparation?.value }
        guard session == sessionID, !Task.isCancelled else { return (transcript, nil) }
        guard phase == .ready else {
            switch phase {
            case .notInstalled:
                #if KLARZEILE_STORE
                warning = "Originaltext übernommen. Das mitgelieferte Gemma-Modell ist nicht verfügbar."
                #else
                warning = "Originaltext übernommen. Lade Gemma 4 in den Einstellungen."
                #endif
            case .downloading:
                warning = "Originaltext übernommen. Der Download von Gemma 4 läuft noch."
            default:
                warning = "Originaltext übernommen. Gemma 4 konnte nicht geladen werden."
            }
            return (transcript, nil)
        }

        phase = .enhancing
        let request = Task { [service] in
            try await service.enhance(transcript, language: language)
        }
        inference = request
        // An unusable response does not invalidate the loaded model.
        defer {
            if session == sessionID {
                inference = nil
                phase = .ready
            }
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await request.value
            } onCancel: {
                request.cancel()
            }
            guard session == sessionID, !Task.isCancelled else { return (transcript, nil) }
            warning = nil
            return (result, transcript)
        } catch {
            if session == sessionID, !Task.isCancelled {
                warning = "Gemma 4 konnte diesen Text nicht verbessern. Originaltext übernommen."
            }
            return (transcript, nil)
        }
    }
}
