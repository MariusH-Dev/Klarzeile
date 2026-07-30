import Testing
@testable import Klarzeile

@Suite("Transcript formatting")
struct TranscriptFormatterTests {
    @Test("Segments are joined without duplicate whitespace")
    func normalizesWhitespace() {
        let result = TranscriptFormatter.normalized(["  Hallo ", " Welt.\n"])
        #expect(result == "Hallo Welt.")
    }
}
