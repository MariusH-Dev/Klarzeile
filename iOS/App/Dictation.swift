import AVFoundation
import Observation
import UIKit

@MainActor @Observable
final class Dictation {
    enum Phase: Equatable { case setup, loading, ready, permission, recording, working }
    private(set) var phase: Phase = .setup
    private(set) var progress: Double?
    private(set) var isCancelling = false
    private(set) var model: WhisperModel
    var language: TranscriptionLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "language") }
    }
    var text = ""
    var notice: String?
    var showSettings = false
    private(set) var needsPermission = false
    private(set) var bars = Array(repeating: Float(0), count: 36)
    private(set) var startedAt = Date.now
    private var installTask: Task<Void, Never>?
    private var cutoff: Task<Void, Never>?
    private var transcription: Task<Void, Never>?
    private var pendingAudio: RecordedAudio?
    private var generation = UUID()
    private let recorder = AudioRecorder()
    private let service: LocalTranscriptionService
    private let root: URL

    init() {
        let defaults = UserDefaults.standard
        language = defaults.string(forKey: "language").flatMap(TranscriptionLanguage.init(rawValue:)) ?? .german
        model = defaults.string(forKey: "mobileModel").flatMap(WhisperModel.init(rawValue:)) ?? .tiny
        root = URL.applicationSupportDirectory.appending(path: "Klarzeile/Models", directoryHint: .isDirectory)
        service = LocalTranscriptionService(modelsDirectory: root)
        recorder.levelHandler = { [weak self] value in
            guard let self, phase == .recording else { return }
            bars.removeFirst()
            bars.append(max(0, min(1, value)))
        }
    }

    var canRetry: Bool { pendingAudio != nil && phase == .ready }
    var installed: Bool { service.isInstalled(model) }
    var canChange: Bool { phase == .ready || phase == .setup }
    var canChangeModels: Bool { canChange && pendingAudio == nil && text.isEmpty }
    var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func choose(_ choice: WhisperModel) {
        guard canChangeModels, choice != model else { return }
        service.unload()
        model = choice
        UserDefaults.standard.set(choice.rawValue, forKey: "mobileModel")
        phase = .setup
        notice = nil
        needsPermission = false
        if installed { load(download: false) }
    }

    private func prepareDirectory() throws {
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    func load(download: Bool) {
        guard phase == .setup, download || installed else { return }
        let choice = model
        progress = download ? 0 : nil
        phase = .loading
        notice = nil
        let token = UUID()
        generation = token
        installTask = Task { [self] in
            defer {
                installTask = nil
                isCancelling = false
                progress = nil
            }
            do {
                try Task.checkCancellation()
                try prepareDirectory()
                if download {
                    try await service.download(choice) { [weak self] fraction in
                        Task { @MainActor in
                            guard let self, self.generation == token, self.phase == .loading,
                                  !self.isCancelling, fraction.isFinite else { return }
                            self.progress = min(1, max(self.progress ?? 0, fraction))
                        }
                    }
                } else {
                    try await service.prepare(choice)
                }
                try Task.checkCancellation()
                guard installed else { throw LocalTranscriptionError.modelMissing }
                phase = .ready
            } catch {
                service.unload()
                phase = .setup
                if Task.isCancelled {
                    notice = "Vorgang abgebrochen. Du kannst es erneut versuchen."
                } else if (error as? CocoaError)?.code == .fileWriteOutOfSpace {
                    notice = "Der Speicher reicht nicht aus. Schaffe Platz oder wähle ein kleineres Modell."
                } else if let local = error as? LocalTranscriptionError {
                    notice = local.localizedDescription
                } else if download {
                    notice = "Das Laden ist fehlgeschlagen. Prüfe Internetverbindung und freien Speicher und versuche es erneut."
                } else {
                    notice = "Das Modell konnte nicht geöffnet werden. Versuche es erneut oder lade es neu."
                }
            }
        }
    }

    func cancelDownload() {
        guard phase == .loading, !isCancelling else { return }
        isCancelling = true
        installTask?.cancel()
    }

    func removeModels() {
        guard canChangeModels else { return }
        service.unload()
        do {
            for choice in WhisperModel.allCases {
                try service.remove(choice)
            }
            // Also clear partial downloads and unindexed cache files.
            if FileManager.default.fileExists(atPath: root.path) {
                try FileManager.default.removeItem(at: root)
            }
            try prepareDirectory()
            notice = "Modelle und Sprachdaten gelöscht."
        } catch {
            notice = "Die Modelldateien konnten nicht vollständig entfernt werden. Versuche es erneut."
        }
        phase = .setup
        needsPermission = false
        showSettings = false
    }

    func refreshPermission() {
        if needsPermission, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
            needsPermission = false
            notice = nil
        }
    }

    func start() {
        guard phase == .ready, pendingAudio == nil, text.isEmpty else { return }
        notice = nil
        needsPermission = false
        phase = .permission
        let token = UUID()
        generation = token
        Task { [self] in
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            }
            // A background transition or cancellation can occur while iOS asks for permission.
            guard generation == token, phase == .permission else { return }
            guard UIApplication.shared.applicationState != .background else {
                interrupted()
                return
            }
            let permission = AVCaptureDevice.authorizationStatus(for: .audio)
            guard permission == .authorized else {
                needsPermission = permission == .denied
                notice = needsPermission ? "Erlaube den Mikrofonzugriff in den Einstellungen."
                    : "Der Mikrofonzugriff ist auf diesem iPhone eingeschränkt."
                phase = .ready
                return
            }
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.record, mode: .measurement, options: [.allowBluetoothHFP])
                try session.setActive(true)
                try recorder.start()
                startedAt = .now
                bars = Array(repeating: 0, count: bars.count)
                phase = .recording
                UIApplication.shared.isIdleTimerDisabled = true
                cutoff = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(180))
                    guard !Task.isCancelled, self?.generation == token else { return }
                    self?.finish()
                }
            } catch {
                endCapture()
                phase = .ready
                notice = "Das Mikrofon konnte nicht gestartet werden. Prüfe das angeschlossene Gerät und versuche es erneut."
            }
        }
    }

    private func endCapture(mediaServicesLost: Bool = false) {
        cutoff?.cancel()
        cutoff = nil
        recorder.discard(mediaServicesLost: mediaServicesLost)
        UIApplication.shared.isIdleTimerDisabled = false
        if !mediaServicesLost {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func routeChanged() {
        if phase == .recording, recorder.inputChanged { interrupted() }
    }

    func configurationChanged(_ engine: AVAudioEngine) {
        if phase == .recording, recorder.owns(engine), !engine.isRunning || recorder.inputChanged {
            interrupted()
        }
    }

    func interrupted(mediaServicesLost: Bool = false) {
        guard phase == .recording || phase == .permission else { return }
        generation = UUID()
        if phase == .recording {
            pendingAudio = try? recorder.stop(mediaServicesLost: mediaServicesLost)
            endCapture(mediaServicesLost: mediaServicesLost)
        }
        notice = pendingAudio == nil ? "Aufnahme unterbrochen. Starte ein neues Diktat."
            : "Aufnahme unterbrochen. Du kannst den aufgenommenen Teil noch transkribieren."
        phase = .ready
    }

    func finish() {
        guard phase == .recording else { return }
        do {
            pendingAudio = try recorder.stop()
            endCapture()
            phase = .ready
            transcribe()
        } catch {
            endCapture()
            notice = error.localizedDescription
            phase = .ready
        }
    }

    func transcribe() {
        guard phase == .ready, let audio = pendingAudio else { return }
        phase = .working
        notice = nil
        let choice = model
        let spokenLanguage = language
        transcription = Task {
            defer {
                transcription = nil
                isCancelling = false
                phase = .ready
            }
            do {
                let samples = try await audio.whisperSamples()
                try Task.checkCancellation()
                let output = try await service.transcribe(samples, model: choice, language: spokenLanguage)
                try Task.checkCancellation()
                text = output
                pendingAudio = nil
            } catch {
                if Task.isCancelled {
                    notice = pendingAudio == nil ? "Aufnahme verworfen." : "Verarbeitung abgebrochen. Die Aufnahme liegt noch im Arbeitsspeicher."
                } else {
                    notice = (error as? LocalTranscriptionError)?.localizedDescription
                        ?? "Transkription fehlgeschlagen. Du kannst es mit derselben Aufnahme erneut versuchen."
                }
            }
        }
    }

    func cancelTranscription() {
        guard phase == .working, !isCancelling else { return }
        isCancelling = true
        transcription?.cancel()
    }

    func discard() {
        guard phase != .loading, phase != .setup, !isCancelling else { return }
        generation = UUID()
        if phase == .recording { endCapture() }
        pendingAudio = nil
        text = ""
        if phase == .working {
            cancelTranscription()
        } else {
            phase = .ready
            notice = nil
        }
    }

    func copy() {
        guard hasText else { return }
        UIPasteboard.general.setItems([["public.utf8-plain-text": text]], options: [.localOnly: true])
        notice = "Auf diesem iPhone kopiert."
    }
}
