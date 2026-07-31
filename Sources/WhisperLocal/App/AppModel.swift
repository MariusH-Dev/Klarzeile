import AppKit
import AVFoundation
import Foundation
import Observation

@Observable
@MainActor
final class AppModel {
    private enum DefaultsKey {
        static let selectedModel = "selectedModel"
        static let language = "language"
        static let insertAutomatically = "insertAutomatically"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let enhancementEnabled = "enhancementEnabled"
    }

    var phase: AppPhase {
        didSet {
            recordingHUD.update(for: phase)
        }
    }
    var selectedModel: WhisperModel {
        didSet {
            defaults.set(selectedModel.rawValue, forKey: DefaultsKey.selectedModel)
        }
    }
    var language: TranscriptionLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: DefaultsKey.language)
        }
    }
    var insertAutomatically: Bool {
        didSet {
            defaults.set(insertAutomatically, forKey: DefaultsKey.insertAutomatically)
        }
    }
    var hasCompletedOnboarding: Bool {
        didSet {
            defaults.set(hasCompletedOnboarding, forKey: DefaultsKey.hasCompletedOnboarding)
        }
    }
    var enhancementEnabled: Bool {
        didSet {
            defaults.set(enhancementEnabled, forKey: DefaultsKey.enhancementEnabled)
            if enhancementEnabled, isEnhancementModelInstalled, enhancementPhase != .ready {
                prepareEnhancementModel()
            }
        }
    }
    private(set) var hasMicrophonePermission = false
    private(set) var hasAccessibilityPermission = false
    private(set) var isModelInstalled: Bool
    private(set) var isEnhancementModelInstalled: Bool
    private(set) var enhancementPhase: EnhancementPhase
    private(set) var lastEnhancementWarning: String?
    private(set) var lastInsertionWarning: String?
    var audioLevels = Array(repeating: Float.zero, count: 28)
    var transcripts: [Transcript] = []

    private let defaults: UserDefaults
    private let audioRecorder: AudioRecorder
    private let transcriptionService: LocalTranscriptionService
    private let insertionService: TextInsertionService
    private let enhancementService: LocalEnhancementService
    private let recordingHUD: RecordingHUDController
    private var hotKey: GlobalHotKey?
    private var insertionTarget: TextInsertionTarget?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initialModel = defaults.string(forKey: DefaultsKey.selectedModel)
            .flatMap(WhisperModel.init(rawValue:)) ?? .small
        selectedModel = initialModel
        language = defaults.string(forKey: DefaultsKey.language)
            .flatMap(TranscriptionLanguage.init(rawValue:)) ?? .german
        insertAutomatically = defaults.object(forKey: DefaultsKey.insertAutomatically) as? Bool ?? true
        hasCompletedOnboarding = defaults.bool(forKey: DefaultsKey.hasCompletedOnboarding)
        enhancementEnabled = defaults.bool(forKey: DefaultsKey.enhancementEnabled)
        let enhancementInstalled = LocalEnhancementService.isInstalled(defaults: defaults)
        isEnhancementModelInstalled = enhancementInstalled
        enhancementPhase = enhancementInstalled ? .loading : .notInstalled
        lastEnhancementWarning = nil
        lastInsertionWarning = nil

        audioRecorder = AudioRecorder()
        let initialTranscriptionService = LocalTranscriptionService(defaults: defaults)
        transcriptionService = initialTranscriptionService
        insertionService = TextInsertionService()
        enhancementService = LocalEnhancementService()
        recordingHUD = RecordingHUDController()
        let initialModelInstalled = initialTranscriptionService.isInstalled(initialModel)
        isModelInstalled = initialModelInstalled
        phase = initialModelInstalled ? .loadingModel : .needsModel
        refreshPermissions()

        audioRecorder.levelHandler = { [weak self] level in
            self?.appendAudioLevel(level)
        }

        do {
            hotKey = try GlobalHotKey { [weak self] in
                self?.toggleRecording()
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }

        if transcriptionService.isInstalled(selectedModel) {
            Task { [weak self] in
                await self?.prepareSelectedModel()
            }
        }

        if enhancementEnabled, enhancementInstalled {
            prepareEnhancementModel()
        }
    }

    var canContinueAfterModelSetup: Bool {
        isModelInstalled && phase == .ready
    }

    var statusTitle: String {
        switch phase {
        case .needsModel: "Modell erforderlich"
        case .loadingModel: "Modell wird vorbereitet …"
        case .ready: "Bereit"
        case .recording: "Ich höre zu …"
        case .transcribing: "Wird transkribiert …"
        case .enhancing: "Transkript wird bereinigt …"
        case .downloading: "Modell wird geladen …"
        case .failed: "Aktion fehlgeschlagen"
        }
    }

    var statusDetail: String {
        switch phase {
        case .needsModel:
            "Lade einmalig ein Modell. Danach funktioniert alles offline."
        case .loadingModel:
            "Core ML optimiert das Modell für diesen Mac."
        case .ready:
            "Drücke ⌘⇧Leertaste oder starte hier."
        case .recording:
            "Drücke erneut ⌘⇧Leertaste, um die Aufnahme zu beenden."
        case .transcribing:
            "Audio bleibt im Arbeitsspeicher und wird lokal verarbeitet."
        case .enhancing:
            "Gemma 4 korrigiert Grammatik, Füllwörter und Selbstkorrekturen lokal."
        case let .downloading(progress):
            progress > 0 ? "\(Int(progress * 100)) %" : "Der Download wird vorbereitet."
        case let .failed(message):
            message
        }
    }

    var statusSymbol: String {
        switch phase {
        case .recording: "waveform.circle.fill"
        case .transcribing, .loadingModel, .downloading: "ellipsis.circle"
        case .enhancing: "sparkles"
        case .failed: "exclamationmark.triangle.fill"
        case .needsModel: "arrow.down.circle"
        case .ready: "waveform"
        }
    }

    func selectedModelDidChange() {
        isModelInstalled = transcriptionService.isInstalled(selectedModel)
        phase = isModelInstalled ? .loadingModel : .needsModel
        guard isModelInstalled else { return }
        Task { [weak self] in
            await self?.prepareSelectedModel()
        }
    }

    func selectModel(_ model: WhisperModel) {
        guard selectedModel != model else { return }
        selectedModel = model
        selectedModelDidChange()
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
    }

    func refreshPermissions() {
        hasMicrophonePermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        hasAccessibilityPermission = insertionService.isAccessibilityTrusted
    }

    func toggleRecording() {
        switch phase {
        case .ready:
            beginRecording()
        case .recording:
            finishRecording()
        case .failed:
            phase = isModelInstalled ? .ready : .needsModel
        case .needsModel, .loadingModel, .transcribing, .enhancing, .downloading:
            break
        }
    }

    func downloadSelectedModel() {
        guard !phase.isBusy else { return }
        phase = .downloading(0)
        let model = selectedModel

        Task { [weak self] in
            guard let self else { return }
            do {
                try await transcriptionService.download(model) { [weak self] progress in
                    Task { @MainActor in
                        guard let self, self.selectedModel == model else { return }
                        guard case .downloading = self.phase else { return }
                        self.phase = AppPhase.modelDownloadPhase(for: progress)
                    }
                }
                guard selectedModel == model else { return }
                isModelInstalled = transcriptionService.isInstalled(model)
                phase = isModelInstalled ? .ready : .failed(LocalTranscriptionError.modelMissing.localizedDescription)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    func prepareEnhancementModel() {
        guard !enhancementPhase.isBusy else { return }

        enhancementPhase = isEnhancementModelInstalled ? .loading : .downloading(0)
        Task { [weak self] in
            guard let self else { return }
            do {
                try await enhancementService.prepare { [weak self] progress in
                    Task { @MainActor in
                        guard let self else { return }
                        if case .downloading = self.enhancementPhase {
                            self.enhancementPhase = .downloading(progress)
                        }
                    }
                }
                isEnhancementModelInstalled = true
                defaults.set(true, forKey: LocalEnhancementService.installedDefaultsKey)
                enhancementPhase = .ready
                lastEnhancementWarning = nil
            } catch {
                enhancementPhase = .failed(error.localizedDescription)
            }
        }
    }

    func requestMicrophonePermission() {
        Task { [weak self] in
            guard let self else { return }
            hasMicrophonePermission = await audioRecorder.requestPermission()
        }
    }

    func requestAccessibilityPermission() {
        insertionService.requestAccessibilityPermission()
        refreshPermissions()
    }

    func copyLatestTranscript() {
        guard let text = transcripts.first?.text else { return }
        do {
            try insertionService.copyToPasteboard(text)
            lastInsertionWarning = nil
        } catch {
            lastInsertionWarning = error.localizedDescription
        }
    }

    private func prepareSelectedModel() async {
        do {
            try await transcriptionService.prepare(selectedModel)
            phase = .ready
        } catch {
            phase = transcriptionService.isInstalled(selectedModel)
                ? .failed(error.localizedDescription)
                : .needsModel
        }
    }

    private func beginRecording() {
        insertionTarget = insertionService.captureTarget()
        lastInsertionWarning = nil
        audioLevels = Array(repeating: 0, count: audioLevels.count)

        Task { [weak self] in
            guard let self else { return }
            do {
                try await audioRecorder.start()
                phase = .recording
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func finishRecording() {
        do {
            let recording = try audioRecorder.stop()
            phase = .transcribing
            let model = selectedModel
            let selectedLanguage = language
            let target = insertionTarget
            insertionTarget = nil

            Task { [weak self] in
                guard let self else { return }
                do {
                    let rawText = try await transcriptionService.transcribe(
                        recording.samples,
                        model: model,
                        language: selectedLanguage
                    )
                    let enhanced = await enhancedTranscriptIfNeeded(rawText)
                    transcripts.insert(
                        Transcript(
                            text: enhanced.text,
                            originalText: enhanced.originalText,
                            duration: recording.duration
                        ),
                        at: 0
                    )
                    if transcripts.count > 10 {
                        transcripts.removeLast(transcripts.count - 10)
                    }

                    await deliverTranscript(enhanced.text, to: target)
                    phase = .ready
                } catch {
                    phase = .failed(error.localizedDescription)
                }
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func deliverTranscript(_ text: String, to target: TextInsertionTarget?) async {
        if insertAutomatically {
            do {
                _ = try await insertionService.insert(text, into: target)
                lastInsertionWarning = nil
            } catch {
                // insert() writes the transcript to the pasteboard before it
                // attempts Accessibility delivery, so users never lose text.
                lastInsertionWarning = "Text wurde ins Clipboard kopiert, konnte aber nicht automatisch eingefügt werden: \(error.localizedDescription)"
            }
        } else {
            do {
                try insertionService.copyToPasteboard(text)
                lastInsertionWarning = nil
            } catch {
                lastInsertionWarning = error.localizedDescription
            }
        }
    }

    private func enhancedTranscriptIfNeeded(_ transcript: String) async -> (
        text: String,
        originalText: String?
    ) {
        guard enhancementEnabled else {
            return (transcript, nil)
        }
        guard isEnhancementModelInstalled, enhancementPhase == .ready else {
            lastEnhancementWarning = "Gemma 4 war nicht bereit; das unbearbeitete Transkript wurde verwendet."
            return (transcript, nil)
        }

        phase = .enhancing
        enhancementPhase = .enhancing
        do {
            let result = try await enhancementService.enhance(transcript)
            enhancementPhase = .ready
            lastEnhancementWarning = nil
            return (result, transcript)
        } catch {
            enhancementPhase = .failed(error.localizedDescription)
            lastEnhancementWarning = "Enhance fehlgeschlagen; das unbearbeitete Transkript wurde verwendet."
            return (transcript, nil)
        }
    }

    private func appendAudioLevel(_ level: Float) {
        audioLevels.removeFirst()
        audioLevels.append(max(0.04, level))
        recordingHUD.update(levels: audioLevels)
    }
}
