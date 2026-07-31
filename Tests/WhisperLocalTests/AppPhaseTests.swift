import Testing
@testable import Klarzeile

@Suite("Model download phases")
struct AppPhaseTests {
    @Test("Download progress is clamped")
    func clampsDownloadProgress() {
        #expect(AppPhase.modelDownloadPhase(for: -0.2) == .downloading(0))
        #expect(AppPhase.modelDownloadPhase(for: 0.5) == .downloading(0.5))
    }

    @Test("Completed download enters model preparation")
    func entersPreparationAtCompletion() {
        #expect(AppPhase.modelDownloadPhase(for: 0.999) == .loadingModel)
        #expect(AppPhase.modelDownloadPhase(for: 1.2) == .loadingModel)
    }
}
