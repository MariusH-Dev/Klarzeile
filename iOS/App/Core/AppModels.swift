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

    var detail: String {
        switch self {
        case .tiny: "Schnell für kurze Notizen"
        case .small: "Genauer für längere Texte"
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
