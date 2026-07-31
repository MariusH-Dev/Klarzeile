import AppKit
import ApplicationServices
import Foundation
import OSLog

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
    private let logger = Logger(
        subsystem: "dev.marius.klarzeile",
        category: "TextInsertion"
    )
    private let pasteboard: NSPasteboard
    private let workspace: NSWorkspace
    private var activationObserver: WorkspaceObserverToken?
    private var lastExternalProcessIdentifier: pid_t?

    init(
        pasteboard: NSPasteboard = .general,
        workspace: NSWorkspace = .shared
    ) {
        self.pasteboard = pasteboard
        self.workspace = workspace

        rememberExternalApplication(workspace.frontmostApplication)
        let observer = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication else { return }
            Task { @MainActor [weak self] in
                self?.rememberExternalApplication(application)
            }
        }
        activationObserver = WorkspaceObserverToken(
            center: workspace.notificationCenter,
            observer: observer
        )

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

        if let target = focusedSystemTarget(), target.processIdentifier != getpid() {
            lastExternalProcessIdentifier = target.processIdentifier
            logger.notice("Captured system target for PID \(target.processIdentifier)")
            return target
        }

        if let frontmostApplication = workspace.frontmostApplication,
           frontmostApplication.processIdentifier != getpid() {
            lastExternalProcessIdentifier = frontmostApplication.processIdentifier
        }

        guard let processIdentifier = lastExternalProcessIdentifier else {
            logger.error("Target capture failed: no external application remembered")
            return nil
        }
        guard let target = focusedTarget(for: processIdentifier) else {
            logger.error("Target capture failed: no focused element for PID \(processIdentifier)")
            return nil
        }
        logger.notice("Captured remembered target for PID \(processIdentifier)")
        return target
    }

    func copyToPasteboard(_ text: String) throws {
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            throw TextInsertionError.insertionFailed
        }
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
        return try await pasteUsingKeyboard(text, into: target)
    }

    private func pasteUsingKeyboard(
        _: String,
        into target: TextInsertionTarget
    ) async throws -> TextInsertionResult {
        guard let app = NSRunningApplication(processIdentifier: target.processIdentifier) else {
            logger.error("Keyboard paste failed: target PID \(target.processIdentifier) is no longer running")
            throw TextInsertionError.insertionFailed
        }

        // activate() can report false while macOS is still completing the
        // activation, so wait briefly for the observed app state as well.
        let didActivate = app.activate()
        logger.notice("Target activation for PID \(target.processIdentifier): \(didActivate)")
        for _ in 0..<10 where !app.isActive {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let currentElement = focusedTarget(for: target.processIdentifier)?.element ?? target.element
        let focusStatus = AXUIElementSetAttributeValue(
            currentElement,
            kAXFocusedAttribute as CFString,
            kCFBooleanTrue
        )
        logger.notice("Target focus status \(focusStatus.rawValue) for PID \(target.processIdentifier)")
        try? await Task.sleep(for: .milliseconds(80))

        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
            logger.error("Keyboard paste failed: could not create Command-V events")
            throw TextInsertionError.insertionFailed
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        logger.notice("Posted global Command-V for PID \(target.processIdentifier)")

        try? await Task.sleep(for: .milliseconds(180))
        return .pasteboard
    }

    private func focusedSystemTarget() -> TextInsertionTarget? {
        focusedTarget(from: AXUIElementCreateSystemWide())
    }

    private func focusedTarget(for processIdentifier: pid_t) -> TextInsertionTarget? {
        guard NSRunningApplication(processIdentifier: processIdentifier) != nil else { return nil }
        return focusedTarget(from: AXUIElementCreateApplication(processIdentifier))
    }

    private func focusedTarget(from ownerElement: AXUIElement) -> TextInsertionTarget? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            ownerElement,
            kAXFocusedUIElementAttribute as CFString,
            &value
        )
        guard status == .success, let value else { return nil }

        let element = value as! AXUIElement
        var processIdentifier: pid_t = 0
        guard AXUIElementGetPid(element, &processIdentifier) == .success,
              processIdentifier != 0 else {
            return nil
        }

        return TextInsertionTarget(element: element, processIdentifier: processIdentifier)
    }

    private func rememberExternalApplication(_ application: NSRunningApplication?) {
        guard let application,
              application.processIdentifier != getpid(),
              !application.isTerminated else {
            return
        }
        lastExternalProcessIdentifier = application.processIdentifier
    }
}

private final class WorkspaceObserverToken: @unchecked Sendable {
    private let center: NotificationCenter
    private let observer: NSObjectProtocol

    init(center: NotificationCenter, observer: NSObjectProtocol) {
        self.center = center
        self.observer = observer
    }

    deinit {
        center.removeObserver(observer)
    }
}
