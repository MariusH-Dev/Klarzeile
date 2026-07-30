import SwiftUI

struct OnboardingPermissionsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Text("Zwei Berechtigungen, volle Kontrolle")
                    .font(.title.bold())
                Text("Klarzeile benötigt nur Zugriff auf das Mikrofon und das aktive Textfeld.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 12) {
                OnboardingPermissionRow(
                    title: "Mikrofon",
                    detail: "Nimmt dein Diktat lokal im Arbeitsspeicher auf.",
                    systemImage: "mic.fill",
                    isGranted: model.hasMicrophonePermission,
                    action: model.requestMicrophonePermission
                )

                OnboardingPermissionRow(
                    title: "Bedienungshilfen",
                    detail: "Fügt das Transkript in das zuvor aktive Textfeld ein.",
                    systemImage: "text.cursor",
                    isGranted: model.hasAccessibilityPermission,
                    action: model.requestAccessibilityPermission
                )
            }

            Button("Status erneut prüfen", systemImage: "arrow.clockwise") {
                model.refreshPermissions()
            }
            .buttonStyle(.borderless)

            Label(
                "Keine Aufnahme wird gespeichert, analysiert oder an einen Server gesendet.",
                systemImage: "lock.shield.fill"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 62)
        .padding(.vertical, 34)
        .task {
            model.refreshPermissions()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                model.refreshPermissions()
            }
        }
    }
}

private struct OnboardingPermissionRow: View {
    let title: String
    let detail: String
    let systemImage: String
    let isGranted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 15) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.teal)
                .frame(width: 34)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isGranted {
                Label("Erlaubt", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.green)
            } else {
                Button("Erlauben", action: action)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))
    }
}
