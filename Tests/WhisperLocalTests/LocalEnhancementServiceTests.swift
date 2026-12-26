import Foundation
import Testing
@testable import Klarzeile

@Suite("Gemma on disk")
struct LocalEnhancementServiceTests {
    @Test("An absent snapshot does not cause a network retry")
    func cacheMiss() async {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = LocalEnhancementService(cacheDirectory: directory)
        #expect(!service.isInstalled)
        await #expect(throws: LocalEnhancementError.self) {
            try await service.prepare(allowDownload: false)
        }
    }

    @Test("Local cold start and two real inferences",
          .enabled(if: ProcessInfo.processInfo.environment["KLARZEILE_TEST_GEMMA"] == "1"))
    @MainActor
    func installedGemma() async throws {
        let service = LocalEnhancementService()
        try #require(service.isInstalled)
        let controller = EnhancementController(service: service, enabled: true)
        for text in ["Wir treffen uns äh morgen um 9 Uhr.", "Das ist ein Test."] {
            let result = await controller.enhance(text)
            #expect(controller.phase == .ready)
            #expect(controller.warning == nil)
            #expect(result.originalText == text)
            #expect(!result.text.isEmpty)
            #expect(!result.text.contains("<turn|>"))
            #expect(!result.text.contains("äh"))
        }
    }
}
