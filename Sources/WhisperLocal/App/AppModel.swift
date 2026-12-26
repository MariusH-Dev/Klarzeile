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
        static let hotKeyShortcut = "hotKeyShortcut"
    }

    private(set) var phase: AppPhase {
        didSet {
            recordingHUD.update(for: phase, shortcut: hotKeyShortcut.displayName)
        }
    }
    private var currentModel: WhisperModel
    var selectedModel: WhisperModel {
        get { currentModel }
        set {
            guard !phase.isBusy, newValue != currentModel else { return }
            currentModel = newValue
            defaults.set(newValue.rawValue, forKey: DefaultsKey.selectedModel)
            isModelInstalled = transcriptionService.isInstalled(newValue)
            phase = isModelInstalled ? .loadingModel : .needsModel
            if isModelInstalled {
                Task { [weak self] in await self?.prepareSelectedModel() }
            }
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
    let enhancement: EnhancementController
    var enhancementEnabled: Bool {
        get { enhancement.enabled }
        set {
            defaults.set(newValue, forKey: DefaultsKey.enhancementEnabled)
            enhancement.enabled = newValue
        }
    }
    private(set) var hasMicrophonePermission = false
    private(set) var hasAccessibilityPermission = false
    private(set) var isModelInstalled: Bool
    private(set) var lastInsertionWarning: String?
    private(set) var hotKeyShortcut: HotKeyShortcut
    private(set) var lastHotKeyError: String?
    private(set) var launchAtLoginStatus: LaunchAtLoginStatus
    private(set) var lastLaunchAtLoginError: String?
    var audioLevels = Array(repeating: Float.zero, count: 28)
    var transcripts: [Transcript] = []

    private let defaults: UserDefaults
    private let audioRecorder: AudioRecorder
    private let transcriptionService: LocalTranscriptionService
    private let insertionService: TextInsertionService
    private let recordingHUD: RecordingHUDController
    private let launchAtLoginService: LaunchAtLoginService
    private var hotKey: GlobalHotKey?
    private var insertionTarget: TextInsertionTarget?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let initialModel = defaults.string(forKey: DefaultsKey.selectedModel)
            .flatMap(WhisperModel.init(rawValue:)) ?? .small
        currentModel = initialModel
        language = defaults.string(forKey: DefaultsKey.language)
            .flatMap(TranscriptionLanguage.init(rawValue:)) ?? .german
        insertAutomatically = TextInsertionService.supportsAutomaticInsertion
            && (defaults.object(forKey: DefaultsKey.insertAutomatically) as? Bool ?? true)
        hasCompletedOnboarding = defaults.bool(forKey: DefaultsKey.hasCompletedOnboarding)
        enhancement = EnhancementController(
            service: LocalEnhancementService(),
            enabled: defaults.bool(forKey: DefaultsKey.enhancementEnabled)
        )
        hotKeyShortcut = defaults.data(forKey: DefaultsKey.hotKeyShortcut)
            .flatMap { try? JSONDecoder().decode(HotKeyShortcut.self, from: $0) }
            ?? .default
        lastInsertionWarning = nil
        lastHotKeyError = nil
        let initialLaunchAtLoginService = LaunchAtLoginService()
        launchAtLoginService = initialLaunchAtLoginService
        launchAtLoginStatus = initialLaunchAtLoginService.status
        lastLaunchAtLoginError = nil

        audioRecorder = AudioRecorder()
        let initialTranscriptionService = LocalTranscriptionService(defaults: defaults)
        transcriptionService = initialTranscriptionService
        insertionService = TextInsertionService()
        recordingHUD = RecordingHUDController()
        let initialModelInstalled = initialTranscriptionService.isInstalled(initialModel)
        isModelInstalled = initialModelInstalled
        phase = initialModelInstalled ? .loadingModel : .needsModel
        refreshPermissions()

        audioRecorder.levelHandler = { [weak self] level in
            self?.appendAudioLevel(level)
        }

        do {
            hotKey = try GlobalHotKey(shortcut: hotKeyShortcut) { [weak self] in
                self?.toggleRecording()
            }
        } catch {
            lastHotKeyError = error.localizedDescription
        }

        if initialModelInstalled {
            Task { [weak self] in
                await self?.prepareSelectedModel()
            }
        }
    }

    var canContinueAfterModelSetup: Bool {
        isModelInstalled && phase == .ready
    }

    var launchAtLoginEnabled: Bool {
        launchAtLoginStatus.isRequested
    }

    var statusTitle: String {
        switch phase {
        case .needsModel: "Modell erforderlich"
        case .loadingModel: "Modell wird vorbereitet …"
        case .ready: "Bereit"
        case .startingRecording: "Mikrofon wird gestartet …"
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
            "Drücke \(hotKeyShortcut.displayName) oder starte hier."
        case .startingRecording:
            "Prüfe bei Bedarf die Mikrofonfreigabe."
        case .recording:
            "Drücke erneut \(hotKeyShortcut.displayName), um die Aufnahme zu beenden."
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
        case .startingRecording, .transcribing, .loadingModel, .downloading: "ellipsis.circle"
        case .enhancing: "sparkles"
        case .failed: "exclamationmark.triangle.fill"
        case .needsModel: "arrow.down.circle"
        case .ready: "waveform"
        }
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
    }

    func refreshPermissions() {
        hasMicrophonePermission = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        hasAccessibilityPermission = insertionService.isAccessibilityTrusted
    }

    func updateHotKeyShortcut(_ shortcut: HotKeyShortcut) {
        guard shortcut.isValid else {
            restoreCurrentHotKey()
            return
        }

        let previousShortcut = hotKeyShortcut
        hotKey = nil

        do {
            hotKey = try makeHotKey(for: shortcut)
            hotKeyShortcut = shortcut
            if let data = try? JSONEncoder().encode(shortcut) {
                defaults.set(data, forKey: DefaultsKey.hotKeyShortcut)
            }
            lastHotKeyError = nil
        } catch {
            lastHotKeyError = error.localizedDescription
            hotKey = try? makeHotKey(for: previousShortcut)
        }
    }

    func beginHotKeyCapture() {
        hotKey = nil
    }

    func cancelHotKeyCapture() {
        restoreCurrentHotKey()
    }

    func resetHotKeyShortcut() {
        updateHotKeyShortcut(.default)
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginStatus = launchAtLoginService.status
    }

    func setLaunchAtLoginEnabled(_ isEnabled: Bool) {
        do {
            try launchAtLoginService.setEnabled(isEnabled)
            lastLaunchAtLoginError = nil
        } catch {
            lastLaunchAtLoginError = error.localizedDescription
        }
        refreshLaunchAtLoginStatus()
    }

    func openLoginItemSettings() {
        launchAtLoginService.openSystemSettings()
    }

    private func makeHotKey(for shortcut: HotKeyShortcut) throws -> GlobalHotKey {
        try GlobalHotKey(shortcut: shortcut) { [weak self] in
            self?.toggleRecording()
        }
    }

    private func restoreCurrentHotKey() {
        guard hotKey == nil else { return }
        do {
            hotKey = try makeHotKey(for: hotKeyShortcut)
            lastHotKeyError = nil
        } catch {
            lastHotKeyError = error.localizedDescription
        }
    }

    func toggleRecording() {
        switch phase {
        case .ready:
            beginRecording()
        case .recording:
            finishRecording()
        case .failed:
            guard isModelInstalled else {
                phase = .needsModel
                return
            }
            phase = .loadingModel
            Task { [weak self] in await self?.prepareSelectedModel() }
        case .needsModel, .loadingModel, .startingRecording, .transcribing, .enhancing, .downloading:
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

    func copyTranscript(_ text: String) {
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
            isModelInstalled = false
            phase = .failed(error.localizedDescription)
        }
    }

    private func beginRecording() {
        phase = .startingRecording
        insertionTarget = insertAutomatically ? insertionService.captureTarget() : nil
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
                    if enhancement.enabled { phase = .enhancing }
                    let enhanced = await enhancement.enhance(rawText)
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
            } catch TextInsertionError.clipboardFailed {
                lastInsertionWarning = TextInsertionError.clipboardFailed.localizedDescription
            } catch {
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

    private func appendAudioLevel(_ level: Float) {
        audioLevels.removeFirst()
        audioLevels.append(max(0.04, level))
        recordingHUD.update(levels: audioLevels)
    }
}
