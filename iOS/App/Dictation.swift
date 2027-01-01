import AVFoundation
import Observation
import UIKit

@MainActor @Observable
final class Dictation {
    enum Phase: Equatable { case loading, modelSelection, ready, permission, recording, working }
    private(set) var phase: Phase = .loading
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
    private var preparation: Task<Void, Never>?
    private var cutoff: Task<Void, Never>?
    private var transcription: Task<Void, Never>?
    private var pendingAudio: RecordedAudio?
    private var generation = UUID()
    private let recorder = AudioRecorder()
    private let service = LocalTranscriptionService()

    init() {
        let defaults = UserDefaults.standard
        language = defaults.string(forKey: "language").flatMap(TranscriptionLanguage.init(rawValue:)) ?? .german
        model = defaults.string(forKey: "mobileModel").flatMap(WhisperModel.init(rawValue:)) ?? .tiny
        recorder.levelHandler = { [weak self] value in
            guard let self, phase == .recording else { return }
            bars.removeFirst()
            bars.append(max(0, min(1, value)))
        }
    }

    var canRetry: Bool { pendingAudio != nil && phase == .ready }
    var canChange: Bool { phase == .ready || phase == .modelSelection }
    var canChangeModels: Bool { canChange && pendingAudio == nil && text.isEmpty }
    var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func choose(_ choice: WhisperModel) {
        guard canChangeModels, choice != model || phase == .modelSelection else { return }
        service.unload()
        model = choice
        phase = .loading
        prepareModel()
    }

    /// The first launch and a model switch follow the same local-only path.
    func prepareModel() {
        guard phase == .loading, preparation == nil else { return }
        let choice = model
        notice = nil
        needsPermission = false
        preparation = Task {
            defer {
                preparation = nil
                isCancelling = false
            }
            do {
                try Task.checkCancellation()
                try await service.prepare(choice)
                try Task.checkCancellation()
                // Recover the last working choice at launch if a switch fails.
                UserDefaults.standard.set(choice.rawValue, forKey: "mobileModel")
                phase = .ready
            } catch {
                service.unload()
                phase = .modelSelection
                if Task.isCancelled {
                    notice = "Vorbereitung abgebrochen. Wähle ein Sprachmodell aus."
                } else if (error as? CocoaError)?.code == .fileWriteOutOfSpace {
                    notice = "Zu wenig freier Speicher für die Vorbereitung. Schaffe Platz oder wähle Whisper Tiny."
                } else if let local = error as? LocalTranscriptionError {
                    notice = local.localizedDescription
                } else {
                    notice = "Whisper \(choice.title) konnte nicht gestartet werden. Versuche es erneut oder wähle das andere Modell."
                }
            }
        }
    }

    func cancelPreparation() {
        guard phase == .loading, !isCancelling else { return }
        isCancelling = true
        preparation?.cancel()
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
        guard phase != .loading, phase != .modelSelection, !isCancelling else { return }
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
