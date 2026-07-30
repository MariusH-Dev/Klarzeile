import SwiftUI

struct WaveformView: View {
    let levels: [Float]

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(.red.gradient)
                    .frame(width: 5, height: max(5, CGFloat(level) * 44))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 50)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mikrofonpegel")
        .accessibilityValue("Aufnahme läuft")
    }
}
