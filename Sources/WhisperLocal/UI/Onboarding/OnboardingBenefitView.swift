import SwiftUI

struct OnboardingBenefitView: View {
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.teal)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 112)
        .padding(14)
        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}
