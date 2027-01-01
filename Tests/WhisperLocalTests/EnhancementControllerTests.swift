import Testing
@testable import Klarzeile

@MainActor
@Suite("Gemma readiness")
struct EnhancementControllerTests {
    private actor Model: EnhancementService {
        nonisolated let isInstalled: Bool
        nonisolated var hasLocalFiles: Bool { isInstalled }
        private(set) var preparations: [Bool] = []
        private var failOnce: Bool
        private var failPreparation: Bool

        init(installed: Bool = true, failOnce: Bool = false, failPreparation: Bool = false) {
            isInstalled = installed
            self.failOnce = failOnce
            self.failPreparation = failPreparation
        }

        func prepare(allowDownload: Bool, progressHandler: @escaping @Sendable (Double) -> Void) async throws {
            preparations.append(allowDownload)
            await Task.yield()
            if failPreparation {
                failPreparation = false
                throw LocalEnhancementError.modelNotPrepared
            }
        }

        func unload() {}
        func deleteModel() {}

        func enhance(_ transcript: String, language: TranscriptionLanguage) throws -> String {
            if failOnce {
                failOnce = false
                throw LocalEnhancementError.invalidOutput
            }
            return "Bereinigt"
        }
    }

    private actor DelayedModel: EnhancementService {
        nonisolated let isInstalled: Bool
        nonisolated let hasLocalFiles = true
        private(set) var deleted = false
        nonisolated let started = AsyncStream.makeStream(of: Void.self)
        nonisolated let finished = AsyncStream.makeStream(of: Bool.self)
        nonisolated let unloaded = AsyncStream.makeStream(of: Void.self)

        init(installed: Bool) { isInstalled = installed }

        func prepare(allowDownload: Bool, progressHandler: @escaping @Sendable (Double) -> Void) async {
            if allowDownload {
                await pause()
                progressHandler(1)
            }
        }

        func enhance(_ transcript: String, language: TranscriptionLanguage) async -> String {
            await pause()
            return "Verspätete Antwort"
        }

        func unload() { unloaded.continuation.yield(()) }
        func deleteModel() { deleted = true }

        private func pause() async {
            started.continuation.yield(())
            // Simulate a library that still returns a result after cancellation.
            try? await Task.sleep(for: .seconds(5))
            finished.continuation.yield(Task.isCancelled)
        }
    }

    @Test("Stopping a download cancels work and ignores late callbacks", arguments: [true, false])
    func stopDownload(disable: Bool) async {
        let model = DelayedModel(installed: false)
        let controller = EnhancementController(service: model, enabled: true)
        var started = model.started.stream.makeAsyncIterator()
        var finished = model.finished.stream.makeAsyncIterator()
        var unloaded = model.unloaded.stream.makeAsyncIterator()
        controller.prepare(allowDownload: true)
        _ = await started.next()
        #expect(!controller.canDeleteModel)
        await controller.deleteModel()
        #expect(await !model.deleted)
        if disable {
            controller.enabled = false
        } else {
            controller.cancelDownload()
        }
        #expect(!controller.canDeleteModel)
        #expect(await finished.next() == true)
        _ = await unloaded.next()
        #expect(controller.phase == .notInstalled)
        #expect(controller.warning == nil)
        #expect(controller.enabled == !disable)
    }

    @Test("A quick off/on discards a late answer and releases the previous model")
    func staleAnswer() async {
        let model = DelayedModel(installed: true)
        let controller = EnhancementController(service: model, enabled: true)
        var started = model.started.stream.makeAsyncIterator()
        var finished = model.finished.stream.makeAsyncIterator()
        var unloaded = model.unloaded.stream.makeAsyncIterator()
        let answer = Task { await controller.enhance("Original") }
        _ = await started.next()
        #expect(!controller.canDeleteModel)
        controller.enabled = false
        controller.enabled = true
        let result = await answer.value
        #expect(await finished.next() == true)
        _ = await unloaded.next()
        #expect(result.text == "Original")
        #expect(result.originalText == nil)
        #expect(controller.warning == nil)
    }

    @Test("The first dictation joins one local load on relaunch")
    func relaunch() async {
        let model = Model()
        let controller = EnhancementController(service: model, enabled: true)
        #expect(controller.phase == .loading)
        controller.prepare()
        let result = await controller.enhance("Original")
        #expect(result.text == "Bereinigt")
        #expect(result.originalText == "Original")
        #expect(await model.preparations == [false])
        #expect(controller.phase == .ready)
        #expect(controller.warning == nil)
    }

    @Test("Enabling an installed model starts local preparation")
    func enableLater() async {
        let model = Model()
        let controller = EnhancementController(service: model, enabled: false)
        #expect(!controller.phase.isBusy)
        #expect(await model.preparations.isEmpty)
        controller.enabled = true
        #expect(await controller.enhance("Text").text == "Bereinigt")
        #expect(await model.preparations == [false])
    }

    @Test("An invalid response does not disable subsequent dictations")
    func outputRecovery() async {
        let model = Model(failOnce: true)
        let controller = EnhancementController(service: model, enabled: true)
        let first = await controller.enhance("Original")
        #expect(first.text == "Original")
        #expect(first.originalText == nil)
        #expect(controller.warning != nil)
        #expect(controller.phase == .ready)
        #expect(await controller.enhance("Neuer Text").text == "Bereinigt")
        #expect(controller.warning == nil)
        #expect(await model.preparations == [false])
    }

    @Test("A failed local preparation is retried on the next dictation without downloading")
    func loadRecovery() async {
        let model = Model(failPreparation: true)
        let controller = EnhancementController(service: model, enabled: true)
        #expect(await controller.enhance("Original").text == "Original")
        #expect(controller.warning != nil)
        #expect(await controller.enhance("Text").text == "Bereinigt")
        #expect(await model.preparations == [false, false])
    }

    @Test("An explicit download does not delay delivery of the original text")
    func downloading() async {
        let model = Model(installed: false)
        let controller = EnhancementController(service: model, enabled: true)
        controller.prepare(allowDownload: true)
        #expect(controller.phase == .downloading(0))
        let result = await controller.enhance("Text")
        #expect(result.text == "Text")
        #expect(result.originalText == nil)
        #expect(controller.warning?.contains("Download") == true)
    }

    @Test("No automatic multi-GB download and no stale warning after disabling")
    func missingModel() async {
        let model = Model(installed: false)
        let controller = EnhancementController(service: model, enabled: true)
        #expect(controller.phase == .notInstalled)
        #expect(await controller.enhance("Text").text == "Text")
        #expect(controller.warning != nil)
        controller.enabled = false
        #expect(controller.warning == nil)
        #expect(await model.preparations.isEmpty)
    }
}
