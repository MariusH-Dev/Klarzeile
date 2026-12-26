import Testing
@testable import Klarzeile

@Suite("Model download phases")
struct AppPhaseTests {
    @Test("Download progress is clamped")
    func clampsDownloadProgress() {
        #expect(AppPhase.modelDownloadPhase(for: -0.2) == .downloading(0))
        #expect(AppPhase.modelDownloadPhase(for: 0.5) == .downloading(0.5))
    }

    @Test("Pending microphone permission and capture lock model changes")
    func locksWhisperSelection() {
        #expect(AppPhase.startingRecording.isBusy)
        #expect(AppPhase.recording.isBusy)
        #expect(!AppPhase.ready.isBusy)
    }

    @Test("Indeterminate progress cannot reach a percentage conversion")
    func indeterminateProgress() {
        #expect(AppPhase.modelDownloadPhase(for: .nan) == .downloading(0))
    }

    @Test("Completed download enters model preparation")
    func entersPreparationAtCompletion() {
        #expect(AppPhase.modelDownloadPhase(for: 0.999) == .loadingModel)
        #expect(AppPhase.modelDownloadPhase(for: 1.2) == .loadingModel)
    }
}
