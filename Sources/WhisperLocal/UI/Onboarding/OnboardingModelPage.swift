import SwiftUI

struct OnboardingModelPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("Wähle dein Whisper-Modell")
                    .font(.title.bold())
                Text("Du kannst die Auswahl später jederzeit in den Einstellungen ändern.")
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 10) {
                ForEach(WhisperModel.allCases) { option in
                    ModelOptionButton(
                        model: option,
                        isSelected: model.selectedModel == option
                    ) {
                        model.selectedModel = option
                    }
                    .disabled(model.phase.isBusy)
                }
            }

            modelStatus
        }
        .padding(.horizontal, 56)
        .padding(.vertical, 24)
    }

    @ViewBuilder
    private var modelStatus: some View {
        #if KLARZEILE_STORE
        if case .loadingModel = model.phase {
            HStack {
                ProgressView().controlSize(.small)
                Text("Das mitgelieferte Modell wird für diesen Mac vorbereitet …")
            }
        } else if model.isModelInstalled {
            Label("Alle drei Modelle sind in der App enthalten.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else {
            Text("Wähle ein anderes Modell oder installiere Klarzeile erneut.")
                .foregroundStyle(.orange)
        }
        #else
        if case let .downloading(progress) = model.phase {
            VStack(spacing: 7) {
                ProgressView(value: progress > 0 ? progress : nil)
                Button(model.cancellingDownload ? "Wird abgebrochen …" : "Download abbrechen",
                       action: model.cancelDownload).disabled(!model.canCancelDownload)
                Text(model.statusDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        } else if case .loadingModel = model.phase {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Download abgeschlossen – Modell wird vorbereitet …")
                        .fontWeight(.medium)
                }
                Text("Klarzeile verarbeitet und optimiert jetzt die Modelldateien für diesen Mac. Das kann einige Minuten dauern. Bitte lass die App geöffnet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Download abgeschlossen. Das Modell wird vorbereitet. Dieser Vorgang kann einige Minuten dauern.")
        } else if case .failed(let message) = model.phase, !model.isModelInstalled {
            VStack(spacing: 7) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                Button("Erneut laden (\(model.selectedModel.downloadSize))", action: model.downloadSelectedModel)
            }
        } else if model.isModelInstalled {
            Label("Modell ist lokal installiert und einsatzbereit", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else if !model.phase.isBusy {
            VStack(spacing: 7) {
                Button("Modell laden (\(model.selectedModel.downloadSize))", systemImage: "arrow.down.circle.fill") {
                    model.downloadSelectedModel()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Text("Nur dieser Download benötigt Internet. Danach arbeitet Klarzeile offline.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        #endif
    }
}

private struct ModelOptionButton: View {
    let model: WhisperModel
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: model.systemImage)
                    .font(.title3)
                    .foregroundStyle(isSelected ? .teal : .secondary)
                    .frame(width: 30)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text(model.title)
                            .font(.headline)
                        if model.isRecommended {
                            Text("Empfohlen")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.teal)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.teal.opacity(0.12), in: .capsule)
                        }
                    }
                    Text(model.onboardingDetail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.teal : Color.secondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
            .padding(12)
            .contentShape(.rect)
            .background(
                isSelected ? Color.teal.opacity(0.09) : Color.secondary.opacity(0.05),
                in: .rect(cornerRadius: 12)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.teal.opacity(0.7) : .clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(isSelected ? "Ausgewählt" : "Nicht ausgewählt")
    }
}
