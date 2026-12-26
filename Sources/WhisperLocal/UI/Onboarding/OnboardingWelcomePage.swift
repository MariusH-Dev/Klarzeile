import AppKit
import SwiftUI

struct OnboardingWelcomePage: View {
    var body: some View {
        VStack(spacing: 22) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 126, height: 126)
                .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Willkommen bei Klarzeile")
                    .font(.largeTitle.bold())

                Text("Saubere Transkripte. Auf deinem Mac.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 26) {
                OnboardingBenefitView(
                    title: "Privat",
                    detail: "Audio bleibt auf deinem Mac.",
                    systemImage: "lock.fill"
                )
                OnboardingBenefitView(
                    title: "Schnell",
                    detail: "Ein Hotkey startet dein Diktat.",
                    systemImage: "bolt.fill"
                )
                OnboardingBenefitView(
                    title: "Überall",
                    detail: "Text in der Zwischenablage.",
                    systemImage: "doc.on.clipboard"
                )
            }
        }
        .padding(42)
    }
}
