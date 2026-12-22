import AppKit
import ApplicationServices
import FixWhyCore

struct Selection {
    let text: String
    let app: NSRunningApplication
}

enum SelectionError: LocalizedError {
    case password, changed, notAllowed(app: String)

    var errorDescription: String? {
        switch self {
        case .password: "This is a password field, so FixWhy didn't read it."
        case .changed: "FixWhy couldn't replace the text here. The fixed text is copied. Paste it with ⌘V."
        case .notAllowed(let app): "macOS hasn't allowed FixWhy to read \(app)."
        }
    }
}

/// Reads and replaces the selected text in whichever app the user is writing in.
@MainActor
enum SelectionReader {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// macOS 27.3 moved this permission out of Accessibility, which is now only for assistive apps.
    static var permissionName: String {
        if #available(macOS 27.3, *) { "System & App Protection Override" } else { "Accessibility" }
    }

    static func askForPermission() {
        // This also makes macOS list FixWhy as an app that asked.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if #available(macOS 27.3, *) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
        }
    }

    static func read(from app: NSRunningApplication) async throws -> String? {
        let (element, status) = focusedElement(of: app)
        // Since macOS 27.3, people can allow some apps and not others, so this depends on the app being read.
        if status == .apiDisabled { throw SelectionError.notAllowed(app: app.localizedName ?? "this app") }
        if let element, attribute(kAXSubroleAttribute, of: element) == kAXSecureTextFieldSubrole {
            throw SelectionError.password
        }
        if let element, let text = attribute(kAXSelectedTextAttribute, of: element), !text.isBlank { return text }
        return CGPreflightPostEventAccess() ? await copySelection() : nil
    }

    /// Writes over the selection, but only if the same text is still selected in the same app.
    static func replace(_ selection: Selection, with text: String) async throws {
        selection.app.activate()
        for _ in 0..<20 where !selection.app.isActive { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(80))

        guard selection.app.isActive, try await read(from: selection.app) == selection.text,
              selection.app.isActive else {
            copy(text)
            throw SelectionError.changed
        }
        guard CGPreflightPostEventAccess() else {
            // Per-app permission may not include typing keys, so set the text directly.
            guard let element = focusedElement(of: selection.app).element,
                  AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString) == .success,
                  // Some apps report success and change nothing.
                  attribute(kAXSelectedTextAttribute, of: element) != selection.text else {
                copy(text)
                throw SelectionError.changed
            }
            return
        }
        let board = NSPasteboard.general
        let saved = snapshot(board)
        copy(text, temporary: true)
        let ours = board.changeCount
        press(9) // V
        try? await Task.sleep(for: .milliseconds(700))
        if board.changeCount == ours { restore(saved, to: board) }
    }

    static func copy(_ text: String, temporary: Bool = false) {
        let board = NSPasteboard.general
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Clipboard managers skip items with this marker.
        if temporary { item.setString("", forType: .init("org.nspasteboard.TransientType")) }
        board.writeObjects([item])
    }

    // MARK: Accessibility

    private static func focusedElement(of app: NSRunningApplication) -> (element: AXUIElement?, status: AXError) {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(root, kAXFocusedUIElementAttribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return (nil, status) }
        return ((value as! AXUIElement), status)
    }

    private static func attribute(_ name: String, of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? String
    }

    // MARK: Clipboard fallback for apps that don't share their selection

    private static func copySelection() async -> String? {
        // Shortcut keys that are still held down would turn ⌘C into something else.
        for _ in 0..<40 where !NSEvent.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            try? await Task.sleep(for: .milliseconds(25))
        }
        let board = NSPasteboard.general
        let saved = snapshot(board)
        let before = board.changeCount
        press(8) // C
        for _ in 0..<24 where board.changeCount == before { try? await Task.sleep(for: .milliseconds(25)) }
        guard board.changeCount != before else { return nil }
        let text = board.string(forType: .string)
        restore(saved, to: board)
        return text?.isBlank == false ? text : nil
    }

    private static func press(_ key: CGKeyCode) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    private typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]

    private static func snapshot(_ board: NSPasteboard) -> Snapshot {
        (board.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        }
    }

    private static func restore(_ snapshot: Snapshot, to board: NSPasteboard) {
        board.clearContents()
        board.writeObjects(snapshot.map { data in
            let item = NSPasteboardItem()
            data.forEach { item.setData($1, forType: $0) }
            return item
        })
    }
}
