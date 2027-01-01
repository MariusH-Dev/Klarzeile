import Accessibility
import AVFoundation
import Combine
import SwiftUI

@main
struct KlarzeileApp: App {
    var body: some Scene {
        WindowGroup { DictationView() }
    }
}

private let ink = Color(red: 0.035, green: 0.104, blue: 0.187)
private let teal = Color(red: 0.01, green: 0.42, blue: 0.46)
private let mint = Color(red: 0.43, green: 0.96, blue: 0.81)
private let privacyURL = URL(string: "https://github.com/MariusH-Dev/Klarzeile/blob/main/PRIVACY.md")!
private let supportURL = URL(string: "https://github.com/MariusH-Dev/Klarzeile/blob/main/SUPPORT.md")!

struct DictationView: View {
    @State private var session = Dictation()
    @Environment(\.scenePhase) private var lifecycle
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmClear = false
    @FocusState private var editing: Bool
    private var accent: Color { colorScheme == .dark ? mint : teal }

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Image(systemName: "waveform").foregroundStyle(accent).accessibilityHidden(true)
                        Text("Klarzeile").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { session.showSettings = true } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.title3.weight(.medium))
                                .frame(width: 44, height: 44)
                                .background(Color(.secondarySystemGroupedBackground), in: Circle())
                        }
                        .accessibilityLabel("Einstellungen")
                        .disabled(!session.canChange)
                    }
                    if session.phase == .loading {
                        preparation
                    } else if session.phase == .modelSelection {
                        hero("Sprachmodell wählen", subtitle: "Tiny und Small sind in der App enthalten. Beide funktionieren offline.")
                    } else if !session.text.isEmpty || editing {
                        editor
                    } else {
                        recording
                    }
                    if let message = session.notice {
                        Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                        if session.needsPermission {
                            Button("Einstellungen öffnen") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }.frame(minHeight: 44)
                        }
                    }
                    if session.canChangeModels && !editing {
                        modelChoices
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") { editing = false }
                }
            }
        }
        .foregroundStyle(colorScheme == .dark ? Color.white : ink)
        .tint(accent)
        .overlay {
            if lifecycle != .active && !session.text.isEmpty {
                Color(.systemBackground).ignoresSafeArea()
                    .overlay(Label("Klarzeile", systemImage: "lock.fill").font(.title2.bold()))
            }
        }
        .sheet(isPresented: $session.showSettings) { settings }
        .confirmationDialog("Text verwerfen?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Text löschen", role: .destructive) { editing = false; session.discard() }
        }
        .task { session.prepareModel() }
        .onChange(of: lifecycle) { _, scene in
            if scene == .background { session.interrupted() }
            if scene == .active { session.refreshPermission() }
        }
        .onChange(of: session.notice) { _, notice in
            if lifecycle == .active, let notice { AccessibilityNotification.Announcement(notice).post() }
        }
        .onChange(of: session.phase) { _, phase in
            guard lifecycle == .active else { return }
            if phase == .recording { AccessibilityNotification.Announcement("Aufnahme läuft").post() }
            if phase == .ready, session.hasText { AccessibilityNotification.Announcement("Text bereit").post() }
        }
        .onReceive(audioEvents(AVAudioSession.interruptionNotification)) { note in
            if let value = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               value == AVAudioSession.InterruptionType.began.rawValue { session.interrupted() }
        }
        .onReceive(audioEvents(.AVAudioEngineConfigurationChange)) { note in
            if let engine = note.object as? AVAudioEngine { session.configurationChanged(engine) }
        }
        .onReceive(audioEvents(AVAudioSession.routeChangeNotification)) { _ in session.routeChanged() }
        .onReceive(audioEvents(AVAudioSession.mediaServicesWereLostNotification)) { _ in
            session.interrupted(mediaServicesLost: true)
        }
        .onReceive(audioEvents(AVAudioSession.mediaServicesWereResetNotification)) { _ in
            session.interrupted(mediaServicesLost: true)
        }
    }

    private func audioEvents(_ name: Notification.Name) -> some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: name).receive(on: DispatchQueue.main)
    }

    private func hero(_ title: String, subtitle: String, live: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(live ? "Aufnahme" : "Lokal auf deinem iPhone", systemImage: live ? "record.circle" : "lock.shield")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(live ? Color.orange : mint)
            if live {
                Text(session.startedAt, style: .timer)
                    .monospacedDigit().font(.system(.largeTitle, design: .rounded, weight: .bold))
            } else {
                Text(title).font(.system(.largeTitle, design: .rounded, weight: .bold))
            }
            Text(subtitle).font(.callout).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            AudioWave(bars: live && !reduceMotion ? session.bars : nil).frame(height: 74).padding(.top, 6)
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [ink, Color(red: 0.02, green: 0.2, blue: 0.28)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 28))
    }

    @ViewBuilder private var preparation: some View {
        hero("Whisper \(session.model.title)", subtitle: "Dein iPhone bereitet das Sprachmodell vor. Beim ersten Start kann das etwas dauern.")
        if session.isCancelling {
            ProgressView("Vorbereitung wird beendet …")
        } else {
            ProgressView("Sprachmodell wird vorbereitet …")
            Button("Vorbereitung abbrechen", role: .cancel) { session.cancelPreparation() }
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private var modelChoices: some View {
        VStack(alignment: .leading, spacing: 12) {
            if session.phase == .ready {
                Text("Sprachmodell").font(.headline).accessibilityAddTraits(.isHeader)
            }
            ForEach(WhisperModel.allCases) { option in
                let active = session.phase == .ready && session.model == option
                Button {
                    session.choose(option)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: active ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(active ? accent : .secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Whisper \(option.title)").font(.headline)
                            Text(option.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(15)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(active ? accent : .clear, lineWidth: 1.8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            if session.phase == .ready {
                Text("Beide Modelle sind in der App enthalten und funktionieren offline.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var recording: some View {
        let live = session.phase == .recording
        let busy = session.phase == .working
        hero(busy ? "Schreibe mit …" : (session.canRetry ? "Audio liegt bereit" : "Bereit zum Diktat"),
             subtitle: live ? "Tippe zum Beenden auf Stopp. Nach drei Minuten endet die Aufnahme automatisch." :
                "\(session.language.title) · Whisper \(session.model.title)", live: live)
        if live {
            primary("Stopp und transkribieren", icon: "stop.fill") { session.finish() }
            discardControl
        } else if session.isCancelling {
            ProgressView("Verarbeitung wird beendet …").frame(maxWidth: .infinity)
        } else if busy {
            ProgressView().frame(maxWidth: .infinity).accessibilityLabel("Transkription läuft")
            Button("Transkription abbrechen", role: .cancel) { session.cancelTranscription() }
                .frame(maxWidth: .infinity, minHeight: 44)
            Text("Beim Abbrechen bleibt die Aufnahme für einen neuen Versuch im Arbeitsspeicher.")
                .font(.callout).foregroundStyle(.secondary)
            discardControl
        } else if session.canRetry {
            primary("Aufnahme transkribieren", icon: "arrow.clockwise") { session.transcribe() }
            discardControl
        } else if session.phase == .permission {
            ProgressView("Mikrofon wird vorbereitet …")
            Button("Abbrechen", role: .cancel) { session.discard() }.frame(minHeight: 44)
        } else {
            primary("Aufnahme starten", icon: "mic.fill") {
                session.start()
            }
            Text("Dein Diktat bleibt im Arbeitsspeicher. Du entscheidest, ob du den Text kopieren oder teilen möchtest.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var discardControl: some View {
        Button("Aufnahme verwerfen", role: .destructive) { session.discard() }
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    private var editor: some View {
        @Bindable var session = session
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Dein Text").font(.title.bold())
                Spacer()
                Button { confirmClear = true } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }.accessibilityLabel("Text löschen")
            }
            TextEditor(text: $session.text).font(.title3).lineSpacing(5)
                .padding(12).frame(minHeight: 230).scrollContentBackground(.hidden)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                .privacySensitive()
                .focused($editing).accessibilityLabel("Diktat bearbeiten")
                .onChange(of: session.text) { _, _ in session.notice = nil }
            primary("Text kopieren", icon: "doc.on.doc") { editing = false; session.copy() }.disabled(!session.hasText)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                ShareLink(item: session.text) { Label("Teilen", systemImage: "square.and.arrow.up") }
                    .disabled(!session.hasText)
                    .frame(minHeight: 44)
                Spacer()
                Button("Neues Diktat") { confirmClear = true }.frame(minHeight: 44)
            }.font(.headline).padding(.vertical, 6)
        }
    }

    private func primary(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.headline)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity).padding(.vertical, 18).padding(.horizontal, 12)
                .foregroundStyle(.white).background(teal, in: RoundedRectangle(cornerRadius: 28))
        }.buttonStyle(.plain)
    }

    private var settings: some View {
        @Bindable var session = session
        return NavigationStack {
            Form {
                Section("Diktat") {
                    Picker("Sprache", selection: $session.language) {
                        ForEach(TranscriptionLanguage.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Whisper", selection: Binding(get: { session.model }, set: {
                        session.showSettings = false
                        session.choose($0)
                    })) {
                        ForEach(WhisperModel.allCases) {
                            Text($0.title).tag($0)
                        }
                    }.disabled(!session.canChangeModels)
                    if !session.canChangeModels {
                        Text("Für einen Modellwechsel zuerst das aktuelle Diktat abschließen und den Text sichern.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Datenschutz") {
                    Text("Klarzeile verarbeitet deine Stimme direkt auf dem iPhone. Die Spracherkennung funktioniert offline. Es werden keine Audiodateien gespeichert. Beim Kopieren können andere Apps den Text aus der Zwischenablage lesen. Teilen übergibt ihn an die gewählte App.")
                    Link("Datenschutzerklärung", destination: privacyURL)
                }
                Section("Hilfe") {
                    Link("Hilfe und Support", destination: supportURL)
                }
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Fertig") { session.showSettings = false } }
        }
    }
}

private struct AudioWave: View {
    let bars: [Float]?
    var body: some View {
        Canvas { context, size in
            let count = bars?.count ?? 42
            let step = size.width / CGFloat(count)
            let gradient = Gradient(colors: [mint, .cyan, Color(red: 0.05, green: 0.63, blue: 0.97)])
            for index in 0..<count {
                let t = Double(index) / Double(count - 1)
                let envelope = 0.56 * exp(-pow((t - 0.24) * 7, 2)) + 0.93 * exp(-pow((t - 0.66) * 6, 2))
                let level = bars.map { Double($0[index]) } ?? envelope * (0.25 + 0.75 * abs(cos(t * 37)))
                let height = max(4, size.height * level)
                let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: step * 0.56, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: step / 2),
                             with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            }
        }.accessibilityHidden(true)
    }
}
