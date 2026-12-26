import AppKit
import SwiftUI

struct OnboardingReadyPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)

            VStack(spacing: 7) {
                Text("Klarzeile ist bereit")
                    .font(.largeTitle.bold())
                Text("Saubere Transkripte. Auf deinem Mac.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            Text(model.hotKeyShortcut.displayName)
            .font(.title3.monospaced().weight(.semibold))
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
            .accessibilityLabel(model.hotKeyShortcut.accessibilityDescription)

            Text(model.insertAutomatically
                ? "Drücke den Kurzbefehl zum Starten und erneut zum Beenden. Lass das Textfeld ausgewählt, bis dein Diktat eingefügt ist."
                : "Drücke den Kurzbefehl zum Starten und erneut zum Beenden. Sobald die Anzeige verschwindet, füge dein Diktat mit ⌘V ein.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 470)

            LaunchAtLoginSetting()
                .frame(maxWidth: 470)
        }
        .padding(.horizontal, 42)
        .padding(.vertical, 24)
        .task {
            model.refreshLaunchAtLoginStatus()
        }
    }
}
