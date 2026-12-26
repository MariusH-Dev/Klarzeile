import Testing
@testable import Klarzeile

@Suite("Transcript enhancement guardrails")
struct TranscriptEnhancementPromptTests {
    @Test("Transcript content is isolated in the user prompt")
    func createsPrompt() {
        let prompt = TranscriptEnhancementPrompt.userPrompt(for: "Hallo äh Welt")

        #expect(prompt.contains("<transkript>"))
        #expect(prompt.contains("Hallo äh Welt"))
        #expect(prompt.contains("</transkript>"))
    }

    @Test("Markdown fences and quotes are removed")
    func sanitizesPresentationNoise() throws {
        let fenced = try TranscriptEnhancementPrompt.sanitizedOutput(
            "```\nHallo Welt.\n```",
            comparedTo: "Hallo äh Welt."
        )
        let quoted = try TranscriptEnhancementPrompt.sanitizedOutput(
            "„Hallo Welt.“",
            comparedTo: "Hallo äh Welt."
        )

        #expect(fenced == "Hallo Welt.")
        #expect(quoted == "Hallo Welt.")
    }

    @Test("Incomplete code fences fail safely", arguments: ["```", "````", "`````", "```text"])
    func rejectsIncompleteFences(_ output: String) {
        #expect(throws: LocalEnhancementError.self) {
            try TranscriptEnhancementPrompt.sanitizedOutput(output, comparedTo: "Diktat")
        }
    }

    @Test("Empty model output is rejected")
    func rejectsEmptyOutput() {
        #expect(throws: LocalEnhancementError.self) {
            try TranscriptEnhancementPrompt.sanitizedOutput("   ", comparedTo: "Hallo")
        }
    }

    @Test("Implausibly long output is rejected")
    func rejectsRunawayOutput() {
        #expect(throws: LocalEnhancementError.self) {
            try TranscriptEnhancementPrompt.sanitizedOutput(
                String(repeating: "x", count: 401),
                comparedTo: "Kurz"
            )
        }
    }
}
