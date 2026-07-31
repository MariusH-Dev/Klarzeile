import AppKit
import Carbon
import SwiftUI

struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: HotKeyShortcut
    let onBegin: () -> Void
    let onChange: (HotKeyShortcut) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.bezelStyle = .rounded
        button.target = context.coordinator
        button.action = #selector(Coordinator.toggleRecording(_:))
        button.onShortcut = context.coordinator.didRecord
        button.onCancel = context.coordinator.didCancel
        button.setShortcut(shortcut)
        button.setAccessibilityLabel("Globalen Kurzbefehl ändern")
        button.setAccessibilityHelp("Aktivieren und anschließend die gewünschte Tastenkombination drücken.")
        return button
    }

    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        context.coordinator.parent = self
        button.onShortcut = context.coordinator.didRecord
        button.onCancel = context.coordinator.didCancel
        if !button.isRecording {
            button.setShortcut(shortcut)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: ShortcutRecorder

        init(parent: ShortcutRecorder) {
            self.parent = parent
        }

        @objc func toggleRecording(_ sender: ShortcutRecorderButton) {
            if sender.isRecording {
                sender.cancelRecording()
            } else {
                parent.onBegin()
                sender.beginRecording()
            }
        }

        func didRecord(_ shortcut: HotKeyShortcut) {
            parent.onChange(shortcut)
        }

        func didCancel() {
            parent.onCancel()
        }
    }
}

@MainActor
final class ShortcutRecorderButton: NSButton {
    var onShortcut: ((HotKeyShortcut) -> Void)?
    var onCancel: (() -> Void)?
    private(set) var isRecording = false
    private var currentShortcut = HotKeyShortcut.default

    override var acceptsFirstResponder: Bool { true }

    func setShortcut(_ shortcut: HotKeyShortcut) {
        currentShortcut = shortcut
        guard !isRecording else { return }
        title = shortcut.displayName
        setAccessibilityValue(shortcut.accessibilityDescription)
    }

    func beginRecording() {
        isRecording = true
        title = "Tastenkombination drücken …"
        window?.makeFirstResponder(self)
    }

    func cancelRecording() {
        isRecording = false
        title = currentShortcut.displayName
        setAccessibilityValue(currentShortcut.accessibilityDescription)
        onCancel?()
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }

        if Int(event.keyCode) == kVK_Escape {
            cancelRecording()
            return
        }

        guard let shortcut = HotKeyShortcut(event: event) else {
            title = "⌘, ⌥ oder ⌃ mit Taste drücken"
            NSSound.beep()
            return
        }

        currentShortcut = shortcut
        isRecording = false
        title = shortcut.displayName
        setAccessibilityValue(shortcut.accessibilityDescription)
        onShortcut?(shortcut)
    }

    override func resignFirstResponder() -> Bool {
        if isRecording {
            cancelRecording()
        }
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, isRecording {
            cancelRecording()
        }
        super.viewWillMove(toWindow: newWindow)
    }
}
