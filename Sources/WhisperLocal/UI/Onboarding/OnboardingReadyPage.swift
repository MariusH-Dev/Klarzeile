import AppKit
import SwiftUI

struct OnboardingReadyPage: View {
    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)

            VStack(spacing: 7) {
                Text("Klarzeile ist bereit")
                    .font(.largeTitle.bold())
                Text("Saubere Transkripte. Auf deinem Mac.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                Text("⌘")
                Text("⇧")
                Text("Leertaste")
            }
            .font(.title3.monospaced().weight(.semibold))
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Befehlstaste, Umschalttaste und Leertaste")

            Text("Drücke den Kurzbefehl einmal zum Starten und erneut zum Beenden. Das Transkript erscheint anschließend direkt im aktiven Textfeld.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 470)
        }
        .padding(42)
    }
}
