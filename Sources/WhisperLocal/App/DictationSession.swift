import Foundation
import Observation

/// Owns the current operation and, only after failure, a short-lived in-memory retry.
/// A cancelled framework call can still complete. Do not start a second call on
/// the same Whisper instance or deliver its predecessor's result.
@MainActor
@Observable
final class DictationSession {
    private var operation: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private(set) var retry: RecordedAudio?
    private(set) var isCancelling = false
    private(set) var isDelivering = false
    var isBusy: Bool { operation != nil }

    func run(_ work: @escaping @MainActor () async -> Void, onCancel: @escaping @MainActor () -> Void) {
        guard operation == nil else { return }
        discardRetry()
        operation = Task { [weak self] in
            if !Task.isCancelled { await work() }
            guard let self else { return }
            operation = nil
            isDelivering = false
            isCancelling = false
            if Task.isCancelled { onCancel() }
        }
    }

    /// The clipboard change and attempted paste form one non-cancellable action.
    func beginDelivery() -> Bool {
        guard !isCancelling, !Task.isCancelled, operation != nil else { return false }
        isDelivering = true
        return true
    }

    func cancel() {
        guard operation != nil, !isDelivering, !isCancelling else { return }
        isCancelling = true
        operation?.cancel()
    }

    func offerRetry(_ audio: RecordedAudio, lifetime: Duration = .seconds(120)) {
        guard !isCancelling, !Task.isCancelled else { return }
        discardRetry()
        retry = audio
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: lifetime) } catch { return }
            self?.retry = nil
        }
    }

    func discardRetry() {
        expiry?.cancel()
        expiry = nil
        retry = nil
    }
}
