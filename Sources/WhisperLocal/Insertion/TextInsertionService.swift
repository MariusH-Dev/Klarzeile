import AppKit
#if !KLARZEILE_STORE
import ApplicationServices
import OSLog
#endif

struct TextInsertionTarget: Equatable, @unchecked Sendable {
    #if !KLARZEILE_STORE
    let element: AXUIElement
    let processIdentifier: pid_t

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.processIdentifier == rhs.processIdentifier && CFEqual(lhs.element, rhs.element)
    }
    #endif
}

enum TextInsertionResult: Sendable {
    case accessibility
    case pasteboard
}

enum TextInsertionError: LocalizedError {
    case accessibilityPermissionMissing
    case noFocusedTextField
    case clipboardFailed
    case insertionFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionMissing:
            "Bitte erlaube Klarzeile die Bedienungshilfen, damit Text in andere Apps eingefügt werden kann."
        case .noFocusedTextField:
            "Beim Start der Aufnahme war kein Textfeld ausgewählt."
        case .clipboardFailed:
            "Kopieren fehlgeschlagen. Du findest das Diktat im Menü von Klarzeile."
        case .insertionFailed:
            "Der Text konnte nicht in die Ziel-App eingefügt werden."
        }
    }
}

@MainActor
final class TextInsertionService {
    private let pasteboard: NSPasteboard

    func copyToPasteboard(_ text: String) throws {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        guard pasteboard.setString(text, forType: .string) else {
            throw TextInsertionError.clipboardFailed
        }
    }

    #if KLARZEILE_STORE
    // Sandboxed builds never observe external apps or invoke Accessibility APIs.
    static let supportsAutomaticInsertion = false
    var isAccessibilityTrusted: Bool { false }

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    @discardableResult
    func requestAccessibilityPermission() -> Bool { false }
    func captureTarget() -> TextInsertionTarget? { nil }

    func insert(_ text: String, into target: TextInsertionTarget?) async throws -> TextInsertionResult {
        try copyToPasteboard(text)
        return .pasteboard
    }
    #else
    static let supportsAutomaticInsertion = true
    private let logger = Logger(
        subsystem: "dev.marius.klarzeile",
        category: "TextInsertion"
    )
    private let workspace: NSWorkspace
    init(
        pasteboard: NSPasteboard = .general,
        workspace: NSWorkspace = .shared
    ) {
        self.pasteboard = pasteboard
        self.workspace = workspace

        logger.notice("Initialized; Accessibility trusted: \(AXIsProcessTrusted())")
    }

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
        guard isAccessibilityTrusted else {
            logger.error("Target capture failed: Accessibility is not trusted")
            return nil
        }

        // A hotkey in our settings must never target a previously active app.
        guard let frontmost = workspace.frontmostApplication,
              let target = focusedSystemTarget(),
              Self.canInsert(into: target.processIdentifier, frontmost: frontmost.processIdentifier)
        else { return nil }
        return target
    }

    static func canInsert(into target: pid_t, frontmost: pid_t) -> Bool {
        target == frontmost && target > 0 && target != getpid()
    }

    func insert(_ text: String, into target: TextInsertionTarget?) async throws -> TextInsertionResult {
        // Every completed transcript remains available to the user, even when
        // Accessibility insertion is unavailable or a target app rejects it.
        try copyToPasteboard(text)

        guard isAccessibilityTrusted else {
            logger.error("Insertion stopped: Accessibility is not trusted")
            throw TextInsertionError.accessibilityPermissionMissing
        }
        guard let target else {
            logger.error("Insertion stopped: recording started without a focused target")
            throw TextInsertionError.noFocusedTextField
        }

        // AXSelectedText can return success for web-backed editors without
        // changing their visible content. A real Command-V is the reliable
        // cross-app path and still preserves the transcript in the clipboard.
        return try await pasteUsingKeyboard(into: target)
    }

    private func pasteUsingKeyboard(into target: TextInsertionTarget) async throws -> TextInsertionResult {
        let changeCount = pasteboard.changeCount
        guard let app = NSRunningApplication(processIdentifier: target.processIdentifier) else {
            logger.error("Keyboard paste failed: target PID \(target.processIdentifier) is no longer running")
            throw TextInsertionError.insertionFailed
        }

        guard app.isActive else { throw TextInsertionError.insertionFailed }
        try await Task.sleep(for: .milliseconds(80))

        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
            logger.error("Keyboard paste failed: could not create Command-V events")
            throw TextInsertionError.insertionFailed
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        // Never redirect a private transcript to an app or field that gained
        // focus during transcription, or paste a new clipboard item.
        guard app.isActive, focusedSystemTarget() == target,
              pasteboard.changeCount == changeCount else {
            throw TextInsertionError.insertionFailed
        }
        keyDown.postToPid(target.processIdentifier)
        keyUp.postToPid(target.processIdentifier)

        try? await Task.sleep(for: .milliseconds(180))
        return .pasteboard
    }

    private func focusedSystemTarget() -> TextInsertionTarget? {
        focusedTarget(from: AXUIElementCreateSystemWide())
    }

    private func focusedTarget(from ownerElement: AXUIElement) -> TextInsertionTarget? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            ownerElement,
            kAXFocusedUIElementAttribute as CFString,
            &value
        )
        guard status == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }

        let element = value as! AXUIElement
        var processIdentifier: pid_t = 0
        guard AXUIElementGetPid(element, &processIdentifier) == .success,
              processIdentifier != 0 else {
            return nil
        }

        return TextInsertionTarget(element: element, processIdentifier: processIdentifier)
    }
    #endif
}
