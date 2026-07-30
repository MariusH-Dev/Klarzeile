import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var step: OnboardingStep = .welcome

    var body: some View {
        VStack(spacing: 0) {
            OnboardingProgressView(step: step)

            Group {
                switch step {
                case .welcome:
                    OnboardingWelcomePage()
                case .model:
                    OnboardingModelPage()
                case .enhance:
                    OnboardingEnhancementPage()
                case .permissions:
                    OnboardingPermissionsPage()
                case .ready:
                    OnboardingReadyPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            navigationBar
        }
        .frame(width: 660, height: 520)
        .background(.background)
    }

    private var navigationBar: some View {
        HStack {
            Button("Zurück", systemImage: "chevron.left", action: goBack)
                .disabled(step.previous == nil)

            Spacer()

            if step == .ready {
                Button("Klarzeile verwenden", systemImage: "checkmark", action: finish)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                Button("Weiter", systemImage: "chevron.right", action: goForward)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canContinue)
            }
        }
        .padding(20)
    }

    private var canContinue: Bool {
        switch step {
        case .welcome:
            true
        case .model:
            model.isModelInstalled && !model.phase.isBusy
        case .enhance:
            !model.enhancementEnabled
                || model.isEnhancementModelInstalled && model.enhancementPhase == .ready
        case .permissions:
            model.hasMicrophonePermission && model.hasAccessibilityPermission
        case .ready:
            true
        }
    }

    private func goBack() {
        guard let previous = step.previous else { return }
        withAnimation(.smooth) {
            step = previous
        }
    }

    private func goForward() {
        guard let next = step.next else { return }
        withAnimation(.smooth) {
            step = next
        }
    }

    private func finish() {
        model.completeOnboarding()
        dismissWindow(id: "onboarding")
    }
}
