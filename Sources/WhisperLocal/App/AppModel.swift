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
            session.discardRetry()
            transcriptionService.unload()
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
    private(set) var latestTranscript: Transcript?
    private(set) var microphoneBlocked = false
    let session = DictationSession()
    private var downloadTask: Task<Void, Never>?
    private var downloadID: UUID?
    private(set) var cancellingDownload = false
    var canCancelDownload: Bool { downloadTask != nil && !cancellingDownload }
    var hasModelFiles: Bool {
        // Refresh when a download or a cleanup changes the installation state.
        _ = phase
        return transcriptionService.hasLocalFiles(selectedModel)
    }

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

        audioRecorder.interruptionHandler = { [weak self] in
            self?.recordingInterrupted()
        }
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
            #if KLARZEILE_STORE
            "Wechsle das Modell in den Einstellungen oder installiere Klarzeile erneut."
            #else
            "Lade einmalig ein Modell. Danach funktioniert alles offline."
            #endif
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
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        hasMicrophonePermission = status == .authorized
        microphoneBlocked = status == .denied || status == .restricted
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
        guard !session.isBusy else { return }
        switch phase {
        case .ready:
            beginRecording()
        case .recording:
            finishRecording()
        case .failed:
            if let audio = session.retry {
                // A retry never pastes into the previously focused field.
                transcribe(audio, target: nil)
                return
            }
            guard isModelInstalled else {
                phase = .needsModel
                return
            }
            refreshPermissions()
            if microphoneBlocked {
                requestMicrophonePermission()
            } else {
                beginRecording()
            }
        case .needsModel, .loadingModel, .startingRecording, .transcribing, .enhancing, .downloading:
            break
        }
    }

    func downloadSelectedModel() {
        guard !phase.isBusy, !isModelInstalled else { return }
        session.discardRetry()
        phase = .downloading(0)
        let model = selectedModel
        let id = UUID()
        downloadID = id
        downloadTask = Task { [weak self] in
            guard let self else { return }
            defer {
                downloadID = nil
                downloadTask = nil
                cancellingDownload = false
            }
            do {
                try Task.checkCancellation()
                try await transcriptionService.download(model) { [weak self] progress in
                    Task { @MainActor in
                        guard let self, self.downloadID == id, !self.cancellingDownload else { return }
                        guard case .downloading = self.phase else { return }
                        self.phase = AppPhase.modelDownloadPhase(for: progress)
                    }
                }
                try Task.checkCancellation()
                isModelInstalled = transcriptionService.isInstalled(model)
                phase = isModelInstalled ? .ready : .failed(LocalTranscriptionError.modelMissing.localizedDescription)
            } catch {
                if Task.isCancelled {
                    transcriptionService.unload()
                    phase = .needsModel
                } else {
                    phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    func cancelDownload() {
        guard canCancelDownload else { return }
        cancellingDownload = true
        downloadTask?.cancel()
    }

    func removeSelectedModel() {
        guard !phase.isBusy, !session.isBusy else { return }
        session.discardRetry()
        do {
            try transcriptionService.remove(selectedModel)
            isModelInstalled = false
            phase = .needsModel
        } catch {
            isModelInstalled = transcriptionService.isInstalled(selectedModel)
            phase = .failed(error.localizedDescription)
        }
    }

    func requestMicrophonePermission() {
        refreshPermissions()
        if microphoneBlocked {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        Task { [weak self] in
            guard let self else { return }
            _ = await audioRecorder.requestPermission()
            refreshPermissions()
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
            recordingHUD.present(.copied)
        } catch {
            lastInsertionWarning = error.localizedDescription
            recordingHUD.present(.copyFailed)
        }
    }

    func clearTranscript() {
        latestTranscript = nil
        lastInsertionWarning = nil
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
        session.run { [weak self] in
            guard let self else { return }
            defer { refreshPermissions() }
            do {
                try await audioRecorder.start()
                try Task.checkCancellation()
                phase = .recording
            } catch {
                guard !Task.isCancelled else { return }
                insertionTarget = nil
                phase = .failed(error.localizedDescription)
                recordingHUD.present(.startFailed)
            }
        } onCancel: { [weak self] in self?.resetAfterCancel() }
    }

    func discardDictation() {
        if session.isBusy {
            session.cancel()
        } else if phase == .recording || session.retry != nil {
            resetAfterCancel()
        }
    }

    private func resetAfterCancel() {
        audioRecorder.cancel()
        insertionTarget = nil
        session.discardRetry()
        phase = isModelInstalled ? .ready : .needsModel
        recordingHUD.present(.discarded)
    }

    private func recordingInterrupted() {
        guard phase == .recording else { return }
        insertionTarget = nil
        if let audio = try? audioRecorder.stop() {
            session.offerRetry(audio)
        }
        phase = .failed("Das Mikrofon hat die Aufnahme unterbrochen. Der Text wurde nicht kopiert.")
        recordingHUD.present(.interrupted)
    }

    private func finishRecording() {
        let target = insertionTarget
        insertionTarget = nil
        do {
            transcribe(try audioRecorder.stop(), target: target)
        } catch {
            phase = .failed(error.localizedDescription)
            recordingHUD.present(.noSpeech)
        }
    }

    private func transcribe(_ audio: RecordedAudio, target: TextInsertionTarget?) {
        phase = .transcribing
        let model = selectedModel
        let selectedLanguage = language
        session.run { [weak self] in
            guard let self else { return }
            do {
                let rawText = try await transcriptionService.transcribe(
                    audio.samples, model: model, language: selectedLanguage
                )
                try Task.checkCancellation()
                if enhancement.enabled { phase = .enhancing }
                let enhanced = await enhancement.enhance(rawText, language: selectedLanguage)
                guard session.beginDelivery() else { return }
                latestTranscript = Transcript(
                    text: enhanced.text, originalText: enhanced.originalText, duration: audio.duration
                )
                let outcome = await deliverTranscript(enhanced.text, to: target)
                phase = .ready
                recordingHUD.present(outcome)
            } catch {
                guard !Task.isCancelled else { return }
                session.offerRetry(audio)
                phase = .failed(error.localizedDescription)
                if case LocalTranscriptionError.emptyTranscript = error {
                    recordingHUD.present(.noSpeech)
                } else {
                    recordingHUD.present(.transcriptionFailed)
                }
            }
        } onCancel: { [weak self] in self?.resetAfterCancel() }
    }

    private func deliverTranscript(_ text: String, to target: TextInsertionTarget?) async -> DictationNotice {
        lastInsertionWarning = nil
        do {
            if insertAutomatically, let target {
                _ = try await insertionService.insert(text, into: target)
                return .pasteRequested
            }
            try insertionService.copyToPasteboard(text)
            return .copied
        } catch TextInsertionError.clipboardFailed {
            lastInsertionWarning = TextInsertionError.clipboardFailed.localizedDescription
            return .copyFailed
        } catch {
            lastInsertionWarning = "Automatisches Einfügen fehlgeschlagen. Prüfe das letzte Diktat im Menü."
            return .pasteFailed
        }
    }

    private func appendAudioLevel(_ level: Float) {
        audioLevels.removeFirst()
        audioLevels.append(max(0.04, level))
        recordingHUD.update(levels: audioLevels)
    }
}
