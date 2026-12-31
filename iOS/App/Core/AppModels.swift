import Foundation

enum WhisperModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case tiny
    case small

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tiny: "Tiny"
        case .small: "Small"
        }
    }

    // Approximate decimal MB for the Core ML files plus the matching tokenizer.
    // Recheck these figures when changing the model variants or WhisperKit.
    var downloadSize: String {
        switch self {
        case .tiny: "ca. 80 MB"
        case .small: "ca. 490 MB"
        }
    }
}

enum TranscriptionLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case automatic
    case german = "de"
    case english = "en"
    case french = "fr"
    case spanish = "es"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: "Automatisch"
        case .german: "Deutsch"
        case .english: "Englisch"
        case .french: "Französisch"
        case .spanish: "Spanisch"
        }
    }

    var whisperCode: String? {
        self == .automatic ? nil : rawValue
    }
}
