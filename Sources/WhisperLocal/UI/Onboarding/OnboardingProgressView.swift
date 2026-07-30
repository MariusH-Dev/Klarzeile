import SwiftUI

struct OnboardingProgressView: View {
    let step: OnboardingStep

    var body: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingStep.allCases, id: \.rawValue) { item in
                Capsule()
                    .fill(item.rawValue <= step.rawValue ? Color.teal : Color.secondary.opacity(0.2))
                    .frame(width: item == step ? 38 : 18, height: 5)
            }
        }
        .padding(.top, 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Einrichtung")
        .accessibilityValue("Schritt \(step.rawValue + 1) von \(OnboardingStep.allCases.count)")
    }
}
