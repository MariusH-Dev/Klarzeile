import Foundation
import Observation

protocol EnhancementService: Sendable {
    var isInstalled: Bool { get }
    func prepare(allowDownload: Bool, progressHandler: @escaping @Sendable (Double) -> Void) async throws
    func enhance(_ transcript: String) async throws -> String
}

@MainActor
@Observable
final class EnhancementController {
    private let service: any EnhancementService
    private var preparation: Task<Void, Never>?
    private(set) var phase: EnhancementPhase = .notInstalled
    private(set) var warning: String?
    var enabled: Bool {
        didSet {
            warning = nil
            if enabled, service.isInstalled { prepare() }
        }
    }

    init(service: any EnhancementService, enabled: Bool) {
        self.service = service
        self.enabled = enabled
        if enabled, service.isInstalled { prepare() }
    }

    /// Only the download button may start a network operation.
    func prepare(allowDownload: Bool = false) {
        guard phase != .ready, !phase.isBusy else { return }
        guard service.isInstalled || allowDownload else {
            phase = .notInstalled
            return
        }

        phase = allowDownload ? .downloading(0) : .loading
        preparation = Task { [weak self, service] in
            defer { self?.preparation = nil }
            do {
                try await service.prepare(allowDownload: allowDownload) { [weak self] progress in
                    Task { @MainActor in
                        guard let self, case .downloading = self.phase, progress.isFinite else { return }
                        self.phase = .downloading(min(1, max(0, progress)))
                    }
                }
                self?.phase = .ready
                self?.warning = nil
            } catch {
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }

    func enhance(_ transcript: String) async -> (text: String, originalText: String?) {
        guard enabled else { return (transcript, nil) }

        // Join a local warm-up, but never block dictation on a model download.
        if case .failed = phase { prepare() }
        if phase == .loading { await preparation?.value }
        guard enabled else { return (transcript, nil) }
        guard phase == .ready else {
            switch phase {
            case .notInstalled:
                warning = "Originaltext übernommen. Lade Gemma 4 in den Einstellungen."
            case .downloading:
                warning = "Originaltext übernommen. Der Download von Gemma 4 läuft noch."
            default:
                warning = "Originaltext übernommen. Gemma 4 konnte nicht geladen werden."
            }
            return (transcript, nil)
        }

        phase = .enhancing
        // An unusable response does not invalidate the loaded model.
        defer { phase = .ready }
        do {
            let result = try await service.enhance(transcript)
            warning = nil
            return enabled ? (result, transcript) : (transcript, nil)
        } catch {
            if enabled { warning = "Gemma 4 konnte diesen Text nicht verbessern. Originaltext übernommen." }
            return (transcript, nil)
        }
    }
}
