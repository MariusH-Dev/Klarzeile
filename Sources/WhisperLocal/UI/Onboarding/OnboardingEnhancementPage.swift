import SwiftUI

struct OnboardingEnhancementPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("Noch sauberer mit Gemma 4")
                    .font(.title.bold())
                Text("Optional und vollständig lokal auf deinem Mac.")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: $model.enhancementEnabled) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Transkripte automatisch verbessern")
                            .font(.headline)
                        Text("Grammatik korrigieren, Füllwörter entfernen und Selbstkorrekturen auflösen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                Divider()

                EnhancementCapability(
                    title: "Selbstkorrekturen",
                    example: "„ne, ich meine um 9 Uhr“ → „um 9 Uhr“",
                    systemImage: "arrow.trianglehead.2.clockwise.rotate.90"
                )
                EnhancementCapability(
                    title: "Füllwörter",
                    example: "Entfernt „äh“, „ähm“, „uh“ und „um“.",
                    systemImage: "text.badge.minus"
                )
                EnhancementCapability(
                    title: "Vier Sprachen",
                    example: "Deutsch, Englisch, Französisch und Spanisch.",
                    systemImage: "character.book.closed.fill"
                )
            }
            .padding(18)
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 14))

            if model.enhancementEnabled {
                enhancementStatus
            } else {
                Text("Du kannst Enhance später in den Einstellungen aktivieren.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 58)
        .padding(.vertical, 26)
    }

    @ViewBuilder
    private var enhancementStatus: some View {
        switch model.enhancement.phase {
        case let .downloading(progress):
            VStack(spacing: 7) {
                Button("Download abbrechen", action: model.enhancement.cancelDownload)
                ProgressView(value: progress > 0 ? progress : nil)
                Text(progress > 0 ? "Gemma 4 wird geladen: \(Int(progress * 100)) %" : "Download wird vorbereitet …")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Gemma 4 wird in den Arbeitsspeicher geladen …")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        case .ready:
            Label("Gemma 4 ist lokal installiert und bereit", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .enhancing:
            Label("Gemma 4 arbeitet gerade", systemImage: "sparkles")
                .foregroundStyle(.teal)
        case let .failed(message):
            VStack(spacing: 8) {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                #if KLARZEILE_STORE
                Button("Erneut versuchen") { model.enhancement.prepare() }
                #else
                downloadButton(title: "Erneut laden (ca. 3,6 GB)")
                #endif
            }
        case .notInstalled:
            #if KLARZEILE_STORE
            Text("Gemma ist beschädigt. Du kannst ohne Textverbesserung diktieren oder Klarzeile erneut installieren.")
                .foregroundStyle(.orange)
            #else
            VStack(spacing: 7) {
                downloadButton(title: "Gemma 4 einmalig laden")
                Text("Etwa 3,6 GB Download · danach kein Internet erforderlich")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #endif
        }
    }

    #if !KLARZEILE_STORE
    private func downloadButton(title: String) -> some View {
        Button(title, systemImage: "arrow.down.circle.fill") {
            model.enhancement.prepare(allowDownload: true)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
    #endif
}

private struct EnhancementCapability: View {
    let title: String
    let example: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.teal)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(example)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
