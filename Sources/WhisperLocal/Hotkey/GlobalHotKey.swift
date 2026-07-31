import Carbon
import Foundation

final class GlobalHotKey: @unchecked Sendable {
    private var hotKeyReference: EventHotKeyRef?
    private var eventHandlerReference: EventHandlerRef?
    private let action: @MainActor @Sendable () -> Void

    init(
        shortcut: HotKeyShortcut,
        action: @escaping @MainActor @Sendable () -> Void
    ) throws {
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<GlobalHotKey>
                    .fromOpaque(userData)
                    .takeUnretainedValue()
                Task { @MainActor in
                    hotKey.action()
                }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandlerReference
        )

        guard handlerStatus == noErr else {
            throw GlobalHotKeyError.registrationFailed(handlerStatus)
        }

        let identifier = EventHotKeyID(signature: 0x574C4F43, id: 1)
        let registrationStatus = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers.carbonValue,
            identifier,
            GetApplicationEventTarget(),
            0,
            &hotKeyReference
        )

        guard registrationStatus == noErr else {
            if let eventHandlerReference {
                RemoveEventHandler(eventHandlerReference)
            }
            throw GlobalHotKeyError.registrationFailed(registrationStatus, shortcut)
        }
    }

    deinit {
        if let hotKeyReference {
            UnregisterEventHotKey(hotKeyReference)
        }
        if let eventHandlerReference {
            RemoveEventHandler(eventHandlerReference)
        }
    }
}

enum GlobalHotKeyError: LocalizedError {
    case registrationFailed(OSStatus, HotKeyShortcut? = nil)

    var errorDescription: String? {
        switch self {
        case let .registrationFailed(status, shortcut):
            let name = shortcut?.displayName ?? "Der globale Kurzbefehl"
            return "\(name) konnte nicht registriert werden. Möglicherweise wird die Kombination bereits von einer anderen App verwendet (\(status))."
        }
    }
}
