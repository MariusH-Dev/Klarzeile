import AppKit
import Observation
import SwiftUI

@Observable
@MainActor
private final class RecordingHUDState {
    var phase: AppPhase = .ready
    var shortcut = ""
    var levels = Array(repeating: Float.zero, count: 24)
}

@MainActor
final class RecordingHUDController {
    private let state = RecordingHUDState()
    private var panel: NSPanel?

    func update(for phase: AppPhase, shortcut: String) {
        state.shortcut = shortcut
        state.phase = phase
        switch phase {
        case .recording, .transcribing, .enhancing:
            show()
        case .needsModel, .startingRecording, .loadingModel, .ready, .downloading, .failed:
            hide()
        }
    }

    func update(levels: [Float]) {
        state.levels = levels
    }

    private func show() {
        let panel = panel ?? makePanel()
        position(panel)
        guard !panel.isVisible else { return }

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = 1
        }
    }

    private func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
            }
        })
    }

    private func makePanel() -> NSPanel {
        let size = NSSize(width: 270, height: 64)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: RecordingHUDView(state: state))
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visibleFrame = screen.visibleFrame
        let origin = NSPoint(
            x: visibleFrame.midX - (panel.frame.width / 2),
            y: visibleFrame.maxY - panel.frame.height - 12
        )
        panel.setFrameOrigin(origin)
    }
}

private struct RecordingHUDView: View {
    let state: RecordingHUDState

    var body: some View {
        HStack(spacing: 13) {
            statusIcon
            VStack(alignment: .leading, spacing: 6) {
                Text(statusTitle)
                    .font(.caption.weight(.semibold))

                if isRecording {
                    compactWaveform
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
            Text(state.shortcut)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .frame(width: 270, height: 64)
        .background(.ultraThinMaterial)
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(.white.opacity(0.16), lineWidth: 1)
        }
        .compositingGroup()
        .clipShape(.rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(statusTitle)
    }

    private var isRecording: Bool {
        if case .recording = state.phase { return true }
        return false
    }

    private var statusTitle: String {
        switch state.phase {
        case .recording:
            "Aufnahme läuft"
        case .enhancing:
            "Transkript wird verbessert"
        default:
            "Wird transkribiert"
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        if isRecording {
            Image(systemName: "mic.fill")
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(.red, in: .circle)
                .symbolEffect(.pulse)
                .accessibilityHidden(true)
        } else {
            Image(systemName: state.phase == .enhancing ? "sparkles" : "waveform")
                .foregroundStyle(.teal)
                .font(.title3)
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
        }
    }

    private var compactWaveform: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(state.levels.suffix(24).enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(.red.opacity(0.85))
                    .frame(width: 3, height: max(3, CGFloat(level) * 16))
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}
