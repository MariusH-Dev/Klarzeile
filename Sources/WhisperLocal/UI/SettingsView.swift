import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model

        TabView {
            Tab("Allgemein", systemImage: "gear") {
                Form {
                    Section("Diktat") {
                        Picker("Whisper-Modell", selection: Binding(
                            get: { model.selectedModel },
                            set: model.selectModel
                        )) {
                            ForEach(WhisperModel.allCases) { whisperModel in
                                VStack(alignment: .leading) {
                                    Text(whisperModel.title)
                                    Text(whisperModel.detail)
                                }
                                .tag(whisperModel)
                            }
                        }
                        .disabled(model.phase.isBusy)

                        Picker("Sprache", selection: $model.language) {
                            ForEach(TranscriptionLanguage.allCases) { language in
                                Text(language.title).tag(language)
                            }
                        }

                        if TextInsertionService.supportsAutomaticInsertion {
                            Toggle("Transkript automatisch einfügen", isOn: $model.insertAutomatically)
                        }
                        Text("Jedes fertige Transkript ersetzt den Inhalt der Zwischenablage. Mit ⌘V kannst du es einfügen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Section("Lokale Textverbesserung") {
                        Toggle("Enhance mit Gemma 4", isOn: $model.enhancementEnabled)
                        Text("Korrigiert Grammatik, entfernt Füllwörter und übernimmt Selbstkorrekturen. Der Text bleibt auf diesem Mac.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if model.enhancementEnabled {
                            EnhancementSettingsStatus()
                        }
                    }

                    Section("Kurzbefehl") {
                        LabeledContent("Aufnahme starten oder beenden") {
                            ShortcutRecorder(
                                shortcut: model.hotKeyShortcut,
                                onBegin: model.beginHotKeyCapture,
                                onChange: model.updateHotKeyShortcut,
                                onCancel: model.cancelHotKeyCapture
                            )
                            .frame(width: 210, height: 24)
                        }
                        Text("Klicke auf den Kurzbefehl und drücke anschließend die gewünschte Kombination. Verwende mindestens ⌘, ⌥ oder ⌃.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if model.hotKeyShortcut != .default {
                            Button("Standard wiederherstellen", action: model.resetHotKeyShortcut)
                        }

                        if let error = model.lastHotKeyError {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    Section("Startverhalten") {
                        LaunchAtLoginSetting()
                    }

                    Section("Einrichtung") {
                        Button("Einrichtungsassistent öffnen", systemImage: "wand.and.sparkles") {
                            openWindow(id: "onboarding")
                        }
                    }
                }
                .formStyle(.grouped)
                .padding()
            }

            Tab("Datenschutz", systemImage: "hand.raised.fill") {
                Form {
                    Section("Berechtigungen") {
                        PermissionRow(
                            title: "Mikrofon",
                            detail: "Für lokale Audioaufnahme",
                            isGranted: model.hasMicrophonePermission,
                            action: model.requestMicrophonePermission
                        )
                        if TextInsertionService.supportsAutomaticInsertion {
                            PermissionRow(
                                title: "Bedienungshilfen",
                                detail: "Zum Einfügen in das aktive Textfeld",
                                isGranted: model.hasAccessibilityPermission,
                                action: model.requestAccessibilityPermission
                            )
                        }
                    }

                    Section("Lokale Verarbeitung") {
                        Label("Kein Konto und keine Telemetrie", systemImage: "person.crop.circle.badge.xmark")
                        Label("Keine Audioaufnahmen auf der Festplatte", systemImage: "externaldrive.badge.xmark")
                        Label("Keine Cloud-API", systemImage: "icloud.slash")
                        Text("Klarzeile kopiert Texte nur auf diesem Mac. Andere Apps auf dem Mac können auf die Zwischenablage zugreifen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let url = URL(string: "https://github.com/MariusH-Dev/Klarzeile/blob/main/PRIVACY.md") {
                            Link("Datenschutzerklärung", destination: url)
                        }
                    }
                }
                .formStyle(.grouped)
                .padding()
            }
        }
        .scenePadding()
        .frame(width: 520, height: 410)
        .task {
            model.refreshPermissions()
            model.refreshLaunchAtLoginStatus()
        }
    }
}

private struct EnhancementSettingsStatus: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.enhancement.phase {
        case .notInstalled:
            Button("Gemma 4 laden", systemImage: "arrow.down.circle") {
                model.enhancement.prepare(allowDownload: true)
            }
        case let .downloading(progress):
            LabeledContent("Gemma 4 wird geladen") {
                ProgressView(value: progress > 0 ? progress : nil)
                    .frame(width: 120)
            }
        case .loading:
            Label("Gemma 4 wird vorbereitet …", systemImage: "ellipsis.circle")
                .foregroundStyle(.secondary)
        case .ready:
            Label("Gemma 4 ist lokal bereit", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .enhancing:
            Label("Transkript wird verbessert …", systemImage: "sparkles")
                .foregroundStyle(.teal)
        case let .failed(message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                Button("Download erneut prüfen") {
                    model.enhancement.prepare(allowDownload: true)
                }
            }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let isGranted: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isGranted {
                Label("Erlaubt", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button("Erlauben", action: action)
            }
        }
    }
}
