import Foundation
import Testing
@testable import Klarzeile

@Suite("Gemma on disk")
struct LocalEnhancementServiceTests {
    @Test("An absent snapshot does not cause a network retry")
    func cacheMiss() async {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let service = LocalEnhancementService(modelsDirectory: directory)
        #expect(!service.isInstalled)
        await #expect(throws: LocalEnhancementError.self) {
            try await service.prepare(allowDownload: false)
        }
    }

    @Test("An interrupted Gemma download can be deleted without touching Whisper or linked files")
    @MainActor
    func deletePartialCache() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        let gemma = root.appending(path: "Gemma4")
        try files.createDirectory(at: gemma, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let whisper = root.appending(path: "whisper.bin")
        let content = Data([1, 2, 3])
        try content.write(to: whisper)
        try content.write(to: gemma.appending(path: "partial.incomplete"))
        try files.createSymbolicLink(at: gemma.appending(path: "link"), withDestinationURL: whisper)

        let service = LocalEnhancementService(modelsDirectory: root)
        let controller = EnhancementController(service: service, enabled: false)
        #expect(!service.isInstalled)
        #expect(controller.canDeleteModel)
        await controller.deleteModel()
        #expect(!controller.hasLocalFiles)
        #expect(controller.phase == .notInstalled)
        #expect(controller.deletionError == nil)
        #expect(!files.fileExists(atPath: gemma.path))
        #expect(try Data(contentsOf: whisper) == content)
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
