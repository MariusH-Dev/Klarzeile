import Foundation

enum WhisperModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case tiny
    case small
    case largeTurbo = "large-v3-v20240930_626MB"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tiny: "Tiny"
        case .small: "Small"
        case .largeTurbo: "Large v3 Turbo"
        }
    }

    var detail: String {
        switch self {
        case .tiny: "Sehr schnell, geringerer Speicherbedarf"
        case .small: "Empfohlen für Deutsch und Englisch"
        case .largeTurbo: "Beste Genauigkeit, höherer Speicherbedarf"
        }
    }

    var onboardingDetail: String {
        switch self {
        case .tiny: "Am schnellsten. Ideal für kurze Notizen und ältere Apple-Silicon-Macs."
        case .small: "Die beste Balance aus Genauigkeit, Geschwindigkeit und Speicherbedarf."
        case .largeTurbo: "Maximale Genauigkeit für anspruchsvolle Diktate und starke Macs."
        }
    }

    // Approximate decimal MB for the Core ML files plus the matching tokenizer.
    // Recheck these figures when changing the model variants or WhisperKit.
    var downloadSize: String {
        switch self {
        case .tiny: "ca. 80 MB"
        case .small: "ca. 490 MB"
        case .largeTurbo: "ca. 630 MB"
        }
    }

    var systemImage: String {
        switch self {
        case .tiny: "hare.fill"
        case .small: "scale.3d"
        case .largeTurbo: "sparkles"
        }
    }

    var isRecommended: Bool {
        self == .small
    }
}

enum OnboardingStep: Int, CaseIterable, Sendable {
    case welcome
    case model
    case enhance
    case permissions
    case ready

    var next: OnboardingStep? {
        OnboardingStep(rawValue: rawValue + 1)
    }

    var previous: OnboardingStep? {
        OnboardingStep(rawValue: rawValue - 1)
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

struct Transcript: Identifiable, Equatable, Sendable {
    let id: UUID
    let text: String
    let originalText: String?
    let createdAt: Date
    let duration: TimeInterval

    init(
        id: UUID = UUID(),
        text: String,
        originalText: String? = nil,
        createdAt: Date = .now,
        duration: TimeInterval
    ) {
        self.id = id
        self.text = text
        self.originalText = originalText
        self.createdAt = createdAt
        self.duration = duration
    }

    var wasEnhanced: Bool {
        originalText != nil
    }
}

enum AppPhase: Equatable, Sendable {
    case needsModel
    case loadingModel
    case ready
    case startingRecording
    case recording
    case transcribing
    case enhancing
    case downloading(Double)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .loadingModel, .startingRecording, .recording, .transcribing, .enhancing, .downloading:
            true
        case .needsModel, .ready, .failed:
            false
        }
    }

    static func modelDownloadPhase(for progress: Double) -> AppPhase {
        let clampedProgress = progress.isFinite ? min(max(progress, 0), 1) : 0
        return clampedProgress >= 0.999 ? .loadingModel : .downloading(clampedProgress)
    }
}

enum EnhancementPhase: Equatable, Sendable {
    case notInstalled
    case downloading(Double)
    case loading
    case ready
    case enhancing
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .downloading, .loading, .enhancing:
            true
        case .notInstalled, .ready, .failed:
            false
        }
    }
}
