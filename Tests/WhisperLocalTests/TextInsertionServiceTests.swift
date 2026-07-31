import AppKit
import Testing
@testable import Klarzeile

@Suite("Transcript delivery")
@MainActor
struct TextInsertionServiceTests {
    @Test("Completed transcript remains in the pasteboard")
    func copiesTranscriptToPasteboard() throws {
        let pasteboard = NSPasteboard(name: .init("KlarzeileTests.\(UUID().uuidString)"))
        let service = TextInsertionService(pasteboard: pasteboard)

        try service.copyToPasteboard("Ein sauberes Transkript")

        #expect(pasteboard.string(forType: .string) == "Ein sauberes Transkript")
    }
}
