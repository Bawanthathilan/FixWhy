import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32
    var label: String

    static let standard = Shortcut(key: UInt32(kVK_ANSI_G), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥G")

    init(key: UInt32, modifiers: UInt32, label: String) {
        self.key = key
        self.modifiers = modifiers
        self.label = label
    }

    /// Needs ⌘, ⌃ or ⌥, so a normal letter can never become the shortcut.
    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.intersection([.command, .control, .option]).isEmpty,
              let character = event.charactersIgnoringModifiers?.uppercased(),
              let scalar = character.unicodeScalars.first, scalar.value > 32, scalar.value < 0xF700,
              scalar.value != 127 else { return nil }
        let map: [(NSEvent.ModifierFlags, Int, String)] = [
            (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
        ]
        let used = map.filter { flags.contains($0.0) }
        key = UInt32(event.keyCode)
        modifiers = UInt32(used.reduce(0) { $0 | $1.1 })
        label = used.map(\.2).joined() + character
    }
}

/// A shortcut that works in every app.
@MainActor
final class HotKey {
    private var reference: EventHotKeyRef?
    private static var action: () -> Void = {}

    init(action: @escaping () -> Void) {
        Self.action = action
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.action() }
            return noErr
        }, 1, &event, nil, nil)
    }

    /// Returns false when another app already owns the shortcut.
    func register(_ shortcut: Shortcut) -> Bool {
        unregister()
        let id = EventHotKeyID(signature: 0x4752_4D4C, id: 1)
        return RegisterEventHotKey(
            shortcut.key, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &reference) == noErr
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }
}
