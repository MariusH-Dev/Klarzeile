import AppKit
#if !KLARZEILE_STORE
import ApplicationServices
#endif
import Testing
@testable import Klarzeile

@Suite("Transcript delivery")
@MainActor
struct TextInsertionServiceTests {
    @Test("Completed transcript remains in the pasteboard")
    func copiesTranscriptToPasteboard() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let service = TextInsertionService(pasteboard: pasteboard)

        try service.copyToPasteboard("Ein sauberes Transkript")

        #expect(pasteboard.string(forType: .string) == "Ein sauberes Transkript")
    }

    @Test("Delivery without a focused target preserves the transcript")
    func deliveryWithoutTarget() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let service = TextInsertionService(pasteboard: pasteboard)

        #if KLARZEILE_STORE
        #expect(!TextInsertionService.supportsAutomaticInsertion)
        #expect(!service.isAccessibilityTrusted)
        #expect(service.captureTarget() == nil)
        let result = try await service.insert("Diktat", into: nil)
        #expect(result == .pasteboard)
        #else
        #expect(TextInsertionService.supportsAutomaticInsertion)
        await #expect(throws: TextInsertionError.self) {
            try await service.insert("Diktat", into: nil)
        }
        #endif
        #expect(pasteboard.string(forType: .string) == "Diktat")
    }

    #if !KLARZEILE_STORE
    @Test("Automatic paste requires both the original process and the original element")
    func destinationIdentity() {
        let element = AXUIElementCreateApplication(getpid())
        let initial = TextInsertionTarget(element: element, processIdentifier: getpid())
        let same = TextInsertionTarget(element: element, processIdentifier: getpid())
        let otherApp = TextInsertionTarget(element: element, processIdentifier: getpid() + 1)
        let otherElement = TextInsertionTarget(element: AXUIElementCreateSystemWide(), processIdentifier: getpid())
        #expect(initial == same)
        #expect(initial != otherApp)
        #expect(initial != otherElement)
    }
    #endif
}
