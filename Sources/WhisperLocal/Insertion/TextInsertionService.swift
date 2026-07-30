import AppKit
import ApplicationServices
import Foundation

struct TextInsertionTarget: @unchecked Sendable {
    fileprivate let element: AXUIElement
    fileprivate let processIdentifier: pid_t
}

enum TextInsertionResult: Sendable {
    case accessibility
    case pasteboard
}

enum TextInsertionError: LocalizedError {
    case accessibilityPermissionMissing
    case noFocusedTextField
    case insertionFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionMissing:
            "Bitte erlaube Klarzeile die Bedienungshilfen, damit Text in andere Apps eingefügt werden kann."
        case .noFocusedTextField:
            "Beim Start der Aufnahme war kein Textfeld ausgewählt."
        case .insertionFailed:
            "Der Text konnte nicht in die Ziel-App eingefügt werden."
        }
    }
}

@MainActor
final class TextInsertionService {
    var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    func requestAccessibilityPermission() -> Bool {
        let promptKey = "AXTrustedCheckOptionPrompt"
        let options = [promptKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func captureTarget() -> TextInsertionTarget? {
        guard isAccessibilityTrusted else { return nil }

        let systemElement = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            systemElement,
            kAXFocusedUIElementAttribute as CFString,
            &value
        )

        guard status == .success, let value else { return nil }
        let element = value as! AXUIElement
        var processIdentifier: pid_t = 0
        AXUIElementGetPid(element, &processIdentifier)
        return TextInsertionTarget(element: element, processIdentifier: processIdentifier)
    }

    func insert(_ text: String, into target: TextInsertionTarget?) async throws -> TextInsertionResult {
        guard isAccessibilityTrusted else {
            throw TextInsertionError.accessibilityPermissionMissing
        }
        guard let target else {
            throw TextInsertionError.noFocusedTextField
        }

        let directStatus = AXUIElementSetAttributeValue(
            target.element,
            kAXSelectedTextAttribute as CFString,
            text as CFTypeRef
        )
        if directStatus == .success {
            return .accessibility
        }

        return try await pasteUsingKeyboard(text, into: target)
    }

    private func pasteUsingKeyboard(
        _ text: String,
        into target: TextInsertionTarget
    ) async throws -> TextInsertionResult {
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)

        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            throw TextInsertionError.insertionFailed
        }

        if let app = NSRunningApplication(processIdentifier: target.processIdentifier) {
            app.activate()
        }
        AXUIElementSetAttributeValue(
            target.element,
            kAXFocusedAttribute as CFString,
            kCFBooleanTrue
        )

        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
            snapshot.restore(to: pasteboard)
            throw TextInsertionError.insertionFailed
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)

        try? await Task.sleep(for: .milliseconds(350))
        snapshot.restore(to: pasteboard)
        return .pasteboard
    }
}

private struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init(pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in
                item.data(forType: type).map { (type, $0) }
            })
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        let restoredItems = items.map { values in
            let item = NSPasteboardItem()
            for (type, data) in values {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.clearContents()
        if !restoredItems.isEmpty {
            pasteboard.writeObjects(restoredItems)
        }
    }
}
