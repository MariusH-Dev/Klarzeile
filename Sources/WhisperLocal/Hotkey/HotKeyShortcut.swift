import AppKit
import Carbon
import Foundation

struct HotKeyModifiers: OptionSet, Codable, Equatable, Hashable, Sendable {
    let rawValue: UInt8

    static let command = HotKeyModifiers(rawValue: 1 << 0)
    static let shift = HotKeyModifiers(rawValue: 1 << 1)
    static let option = HotKeyModifiers(rawValue: 1 << 2)
    static let control = HotKeyModifiers(rawValue: 1 << 3)

    init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    init(eventFlags: NSEvent.ModifierFlags) {
        var modifiers: HotKeyModifiers = []
        if eventFlags.contains(.command) { modifiers.insert(.command) }
        if eventFlags.contains(.shift) { modifiers.insert(.shift) }
        if eventFlags.contains(.option) { modifiers.insert(.option) }
        if eventFlags.contains(.control) { modifiers.insert(.control) }
        self = modifiers
    }

    var carbonValue: UInt32 {
        var value: UInt32 = 0
        if contains(.command) { value |= UInt32(cmdKey) }
        if contains(.shift) { value |= UInt32(shiftKey) }
        if contains(.option) { value |= UInt32(optionKey) }
        if contains(.control) { value |= UInt32(controlKey) }
        return value
    }

    var containsPrimaryModifier: Bool {
        contains(.command) || contains(.option) || contains(.control)
    }

    var symbols: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }

    var accessibilityDescription: String {
        var names: [String] = []
        if contains(.control) { names.append("Control") }
        if contains(.option) { names.append("Option") }
        if contains(.shift) { names.append("Umschalttaste") }
        if contains(.command) { names.append("Befehlstaste") }
        return names.joined(separator: ", ")
    }
}

struct HotKeyShortcut: Codable, Equatable, Hashable, Sendable {
    static let `default` = HotKeyShortcut(
        keyCode: UInt32(kVK_Space),
        modifiers: [.command, .shift],
        keyLabel: "Leertaste"
    )

    let keyCode: UInt32
    let modifiers: HotKeyModifiers
    let keyLabel: String

    var isValid: Bool {
        modifiers.containsPrimaryModifier && !keyLabel.isEmpty
    }

    var displayName: String {
        modifiers.symbols + keyLabel
    }

    var accessibilityDescription: String {
        [modifiers.accessibilityDescription, keyLabel]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    init(keyCode: UInt32, modifiers: HotKeyModifiers, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    init?(event: NSEvent) {
        let modifiers = HotKeyModifiers(eventFlags: event.modifierFlags)
        guard modifiers.containsPrimaryModifier else { return nil }

        keyCode = UInt32(event.keyCode)
        self.modifiers = modifiers
        keyLabel = Self.keyLabel(for: event)
        guard !keyLabel.isEmpty else { return nil }
    }

    private static func keyLabel(for event: NSEvent) -> String {
        switch Int(event.keyCode) {
        case kVK_Space: "Leertaste"
        case kVK_Return: "↩"
        case kVK_Tab: "⇥"
        case kVK_Delete: "⌫"
        case kVK_ForwardDelete: "⌦"
        case kVK_Home: "↖"
        case kVK_End: "↘"
        case kVK_PageUp: "⇞"
        case kVK_PageDown: "⇟"
        case kVK_LeftArrow: "←"
        case kVK_RightArrow: "→"
        case kVK_DownArrow: "↓"
        case kVK_UpArrow: "↑"
        case kVK_F1: "F1"
        case kVK_F2: "F2"
        case kVK_F3: "F3"
        case kVK_F4: "F4"
        case kVK_F5: "F5"
        case kVK_F6: "F6"
        case kVK_F7: "F7"
        case kVK_F8: "F8"
        case kVK_F9: "F9"
        case kVK_F10: "F10"
        case kVK_F11: "F11"
        case kVK_F12: "F12"
        default:
            event.charactersIgnoringModifiers?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased() ?? ""
        }
    }
}
