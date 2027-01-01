import AppKit
import SwiftUI

struct MenuBarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HeaderView()
            StatusCard()

            if case .recording = model.phase {
                WaveformView(levels: model.audioLevels)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if model.isModelInstalled {
                PrimaryActionButton()
                if model.session.retry != nil {
                    Text("Für einen neuen Versuch bleibt die Aufnahme bis zu zwei Minuten im Speicher. Bei Erfolg wird der Text nur kopiert.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if model.phase == .recording || model.session.retry != nil ||
                    (model.session.isBusy && !model.session.isDelivering) {
                    Button(model.session.isCancelling ? "Wird verworfen …" : "Diktat verwerfen",
                           role: .destructive, action: model.discardDictation)
                        .disabled(model.session.isCancelling)
                }
            }

            #if !KLARZEILE_STORE
            if !model.isModelInstalled {
                ModelDownloadCard()
            }
            #endif

            if let transcript = model.latestTranscript {
                LatestTranscriptCard(transcript: transcript)
            }

            if let warning = model.enhancement.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if let warning = model.lastInsertionWarning {
                Label(warning, systemImage: "clipboard")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Divider()
            FooterView()
        }
        .padding(18)
        .frame(width: 370)
        .animation(.smooth(duration: 0.25), value: model.phase)
    }
}

private struct HeaderView: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform.badge.mic")
                .font(.title2)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.teal)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text("Klarzeile")
                    .font(.headline)
                Text("Saubere Transkripte. Auf deinem Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Label("Lokal", systemImage: "lock.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(.green.opacity(0.12), in: .capsule)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StatusCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: model.statusSymbol)
                .font(.title3)
                .symbolEffect(.pulse, isActive: model.phase.isBusy)
                .foregroundStyle(symbolColor)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(model.statusTitle)
                    .font(.subheadline.weight(.semibold))
                Text(model.statusDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(13)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var symbolColor: Color {
        switch model.phase {
        case .recording: .red
        case .failed: .orange
        case .ready: .teal
        case .enhancing: .teal
        case .needsModel, .startingRecording, .loadingModel, .transcribing, .downloading: .secondary
        }
    }
}

private struct PrimaryActionButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button(actionTitle, systemImage: actionSymbol) {
            model.toggleRecording()
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(actionTint)
        .frame(maxWidth: .infinity)
        .disabled(isDisabled)
    }

    private var actionTitle: String {
        switch model.phase {
        case .recording: "Aufnahme beenden"
        case .failed:
            if model.session.retry != nil { "Erneut transkribieren" }
            else if model.microphoneBlocked { "Mikrofoneinstellungen öffnen" }
            else { "Neue Aufnahme starten" }
        default: "Aufnahme starten"
        }
    }

    private var actionSymbol: String {
        switch model.phase {
        case .recording: "stop.fill"
        case .failed: "arrow.counterclockwise"
        default: "mic.fill"
        }
    }

    private var actionTint: Color {
        if case .recording = model.phase { return .red }
        return .teal
    }

    private var isDisabled: Bool {
        switch model.phase {
        case .ready, .recording, .failed: false
        case .needsModel, .startingRecording, .loadingModel, .transcribing, .enhancing, .downloading: true
        }
    }
}

#if !KLARZEILE_STORE
private struct ModelDownloadCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.selectedModel.title)
                        .font(.subheadline.weight(.semibold))
                    Text(model.selectedModel.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "cpu")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }

            if case let .downloading(progress) = model.phase {
                ProgressView(value: progress > 0 ? progress : nil)
                    .progressViewStyle(.linear)
            }
            if model.canCancelDownload {
                Button("Download abbrechen", action: model.cancelDownload)
            } else if model.cancellingDownload {
                Text("Download wird abgebrochen …")
            } else if !model.phase.isBusy {
                Button("Laden (\(model.selectedModel.downloadSize))", systemImage: "arrow.down.circle") {
                    model.downloadSelectedModel()
                }
                .buttonStyle(.bordered)
            }

            Text("Nur der Modelldownload benötigt Internet. Diktate und Texte werden nie übertragen.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(13)
        .background(.blue.opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

#endif

private struct LatestTranscriptCard: View {
    @Environment(AppModel.self) private var model
    let transcript: Transcript
    @State private var showOriginal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Letztes Diktat")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if transcript.wasEnhanced {
                    Label("Verbessert", systemImage: "sparkles")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.teal)
                }
                Spacer()
                Text(transcript.duration, format: .number.precision(.fractionLength(1)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                Text("s")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if transcript.wasEnhanced {
                Picker("Textfassung", selection: $showOriginal) {
                    Text("Verbessert").tag(false)
                    Text("Original").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            let visibleText = showOriginal ? transcript.originalText ?? transcript.text : transcript.text
            ScrollView {
                Text(visibleText)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 76)
            .id(visibleText)
            .onChange(of: transcript.id) { showOriginal = false }

            HStack(spacing: 16) {
                Button("Text kopieren", systemImage: "doc.on.doc") {
                    model.copyTranscript(visibleText)
                }
                Spacer()
                Button("Löschen", systemImage: "trash", role: .destructive) {
                    model.clearTranscript()
                }
                .help("Letztes Diktat aus der App entfernen. Die Zwischenablage bleibt unverändert.")
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(13)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 12))
    }
}

private struct FooterView: View {
    var body: some View {
        HStack {
            SettingsLink {
                Label("Einstellungen", systemImage: "gear")
            }
            .buttonStyle(.borderless)

            Spacer()

            Button("Beenden") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
        }
        .font(.caption)
    }
}

#Preview {
    MenuBarView()
        .environment(AppModel())
}
