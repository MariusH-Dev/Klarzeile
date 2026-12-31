import Testing
@testable import Klarzeile

@Suite("Transcript enhancement guardrails")
struct TranscriptEnhancementPromptTests {
    @Test("The prompt preserves the selected language", arguments: TranscriptionLanguage.allCases)
    func keepsLanguage(_ language: TranscriptionLanguage) {
        let instructions = TranscriptEnhancementPrompt.instructions(for: language)
        #expect(instructions.contains(language == .automatic ? "Sprache des Diktats" : language.title))
        #expect(instructions.contains("Übersetze nicht"))
    }

    @Test("Numbers must retain value, order and notation", arguments: [
        "Zahle 1.500 Euro bis Freitag um 9:00 Uhr.",
        "Zahle 150 Euro bis Freitag um 9:30 Uhr.",
        "Zahle 150 Euro bis Freitag.",
        "Zahle 9:00 Euro bis Freitag um 150 Uhr.",
        "Zahle -150 Euro bis Freitag um 9:00 Uhr.",
        "Zahle 150 % bis Freitag um 9:00 Uhr.",
    ])
    func rejectsAlteredNumbers(_ output: String) {
        #expect(throws: LocalEnhancementError.self) {
            try TranscriptEnhancementPrompt.sanitizedOutput(
                output, comparedTo: "Zahle 150 Euro bis Freitag um 9:00 Uhr."
            )
        }
    }

    @Test("A spoken correction may replace an earlier number")
    func numberCorrection() throws {
        let text = try TranscriptEnhancementPrompt.sanitizedOutput("9 Uhr", comparedTo: "8, nein 9 Uhr")
        #expect(text == "9 Uhr")
    }

    @Test("Protocol markup and excessive truncation fail safely", arguments: [
        "Wir treffen uns morgen.<turn|>",
        "<|channel>Wir treffen uns morgen.",
        "<think>Wir treffen uns morgen.</think>",
        "Wir treffen uns morgen.<end_of_turn>",
        "<transkript>Wir treffen uns morgen.</transkript>",
        "OK",
    ])
    func rejectsMalformedResponse(_ output: String) {
        #expect(throws: LocalEnhancementError.self) {
            try TranscriptEnhancementPrompt.sanitizedOutput(output, comparedTo: "Wir treffen uns morgen.")
        }
    }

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
