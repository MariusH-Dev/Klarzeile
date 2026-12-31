import Foundation
import Testing
@testable import Klarzeile

@MainActor
@Suite("Dictation lifetime and delivery")
struct DictationSessionTests {
    private let audio = RecordedAudio(samples: [0.125], duration: 0.1)

    @Test("Cancellation stops work before a delayed microphone start")
    func cancelBeforeStart() async {
        let session = DictationSession()
        var started = false
        var reset = false
        session.run { started = true } onCancel: { reset = true }
        session.cancel()
        while session.isBusy { await Task.yield() }
        #expect(!started)
        #expect(reset)
        #expect(!session.isCancelling)
    }

    @Test("Late results never reach the clipboard after discarding a dictation")
    func staleResult() async {
        let session = DictationSession()
        var suspended: CheckedContinuation<Void, Never>?
        var delivered = false
        var overlapping = false
        session.run {
            await withCheckedContinuation { suspended = $0 }
            session.offerRetry(audio)
            delivered = session.beginDelivery()
        } onCancel: {}
        while suspended == nil { await Task.yield() }
        session.cancel()
        session.run { overlapping = true } onCancel: {}
        suspended?.resume()
        while session.isBusy { await Task.yield() }
        #expect(!overlapping)
        #expect(!delivered)
        #expect(session.retry == nil)
    }

    @Test("Cancellation cannot claim to undo a completed clipboard change")
    func committedDelivery() async {
        let session = DictationSession()
        var cancelled = false
        session.run {
            #expect(session.beginDelivery())
            session.cancel()
            #expect(!session.isCancelling)
        } onCancel: { cancelled = true }
        while session.isBusy { await Task.yield() }
        #expect(!cancelled)
        #expect(!session.isDelivering)
    }

    @Test("Retry expires, can be explicitly discarded and is consumed by a new attempt")
    func retryLifetime() async throws {
        let session = DictationSession()
        session.offerRetry(audio, lifetime: .zero)
        while session.retry != nil { await Task.yield() }
        session.offerRetry(audio)
        #expect(session.retry?.samples == audio.samples)
        session.discardRetry()
        #expect(session.retry == nil)
        session.offerRetry(audio)
        session.run { #expect(session.retry == nil) } onCancel: {}
        while session.isBusy { await Task.yield() }
        #expect(session.retry == nil)
    }

    #if !KLARZEILE_STORE
    @Test("Only a focused external application can receive automatic text")
    func externalFocus() {
        let external = getpid() + 1
        #expect(!TextInsertionService.canInsert(into: getpid(), frontmost: getpid()))
        #expect(!TextInsertionService.canInsert(into: external, frontmost: getpid()))
        #expect(!TextInsertionService.canInsert(into: external, frontmost: external + 1))
        #expect(TextInsertionService.canInsert(into: external, frontmost: external))
    }
    #endif
}
