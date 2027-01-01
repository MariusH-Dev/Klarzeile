import AppKit
import Observation
import SwiftUI

enum DictationNotice: String {
    case copied = "Kopiert · Mit ⌘V einfügen"
    case pasteRequested = "Einfügen ausgelöst"
    case copyFailed = "Kopieren fehlgeschlagen"
    case pasteFailed = "Einfügen fehlgeschlagen"
    case noSpeech = "Nichts erkannt"
    case transcriptionFailed = "Transkription fehlgeschlagen"
    case startFailed = "Mikrofon nicht verfügbar"
    case interrupted = "Aufnahme unterbrochen"
    case discarded = "Diktat verworfen"

    var isError: Bool {
        switch self {
        case .copied, .pasteRequested, .discarded: false
        default: true
        }
    }
}

@Observable
@MainActor
private final class RecordingHUDState {
    var phase: AppPhase = .ready
    var shortcut = ""
    var notice: DictationNotice?
    var levels = Array(repeating: Float.zero, count: 24)
}

@MainActor
final class RecordingHUDController {
    private let state = RecordingHUDState()
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?

    func present(_ notice: DictationNotice) {
        guard !state.phase.isBusy else { return }
        dismissal?.cancel()
        state.notice = notice
        show()
        AccessibilityNotification.Announcement(notice.rawValue).post()
        dismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(notice.isError ? 4 : 2)) }
            catch { return }
            self?.hide()
        }
    }

    func update(for phase: AppPhase, shortcut: String) {
        dismissal?.cancel()
        state.notice = nil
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
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func hide() {
        panel?.orderOut(nil)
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
                } else if let notice = state.notice {
                    if notice.isError {
                        Text("Details im Klarzeile-Menü").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
            Text(state.notice == nil ? state.shortcut : "")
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
        if let notice = state.notice { return notice.rawValue }
        return switch state.phase {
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
        if let notice = state.notice {
            Image(systemName: notice.isError ? "exclamationmark.triangle.fill" :
                    (notice == .discarded ? "trash" : "checkmark.circle.fill"))
                .foregroundStyle(notice.isError ? .orange : .teal)
                .font(.title2)
        } else if isRecording {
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
