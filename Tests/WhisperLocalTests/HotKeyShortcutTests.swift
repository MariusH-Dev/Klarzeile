import Foundation
import Testing
@testable import Klarzeile

@Suite("Global shortcut configuration")
struct HotKeyShortcutTests {
    @Test("Default shortcut remains Command-Shift-Space")
    func defaultShortcut() {
        #expect(HotKeyShortcut.default.displayName == "⇧⌘Leertaste")
        #expect(HotKeyShortcut.default.isValid)
    }

    @Test("A primary modifier is required")
    func validatesModifiers() {
        let shiftOnly = HotKeyShortcut(
            keyCode: 0,
            modifiers: [.shift],
            keyLabel: "A"
        )
        let optionKey = HotKeyShortcut(
            keyCode: 0,
            modifiers: [.option],
            keyLabel: "A"
        )

        #expect(!shiftOnly.isValid)
        #expect(optionKey.isValid)
    }

    @Test("Shortcut survives persistence")
    func codableRoundTrip() throws {
        let shortcut = HotKeyShortcut(
            keyCode: 11,
            modifiers: [.control, .option],
            keyLabel: "B"
        )

        let data = try JSONEncoder().encode(shortcut)
        let decoded = try JSONDecoder().decode(HotKeyShortcut.self, from: data)

        #expect(decoded == shortcut)
        #expect(decoded.displayName == "⌃⌥B")
    }
}
