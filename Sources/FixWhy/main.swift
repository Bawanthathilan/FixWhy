import AppKit
import FixWhyCore
import SwiftUI

/// Takes typing and clicks without taking focus away from the app the user is writing in.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var item: NSStatusItem!
    private var settings: NSWindow?
    private var outsideClicks: Any?

    private lazy var panel: FloatingPanel = {
        let panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: PanelView.width, height: 200),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: true)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: PanelView(model: model) { [weak self] in self?.resize(to: $0) }.ignoresSafeArea())
        view.sizingOptions = []
        panel.contentView = view
        return panel
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = editMenu()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Mark.menuBar
        item.button?.toolTip = "Fix selected text. Right-click for more."
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        model.showPanel = { [weak self] in self?.showPanel() }
        model.showSettings = { [weak self] in self?.showSettings() }
        model.hidePanel = { [weak self] in self?.hidePanel() }
        NSApp.servicesProvider = self
        model.start()
    }

    func applicationWillTerminate(_ notification: Notification) { model.quit() }

    /// Called by "Fix with FixWhy" in the Services menu. The name matches NSMessage in Info.plist.
    @objc func fixText(_ board: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let text = board.string(forType: .string), !text.isBlank else { return }
        model.fixFromService(text)
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            item.menu = statusMenu()
            item.button?.performClick(nil)
            item.menu = nil
        } else if panel.isVisible {
            model.close()
        } else {
            model.fixSelection()
        }
    }

    // MARK: Panel

    private func showPanel() {
        guard !panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let size = panel.frame.size
        let x = min(max(mouse.x - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        // Leaves room below for the answer, which is taller than the waiting view.
        let top = max(min(mouse.y - 12, area.maxY - 6), min(area.minY + 620, area.maxY - 6))
        panel.setFrameOrigin(NSPoint(x: x, y: top - size.height))
        panel.makeKeyAndOrderFront(nil)
        // Reports clicks in other apps and on the desktop. Mouse clicks need no permission.
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.clickedOutside() }
        }
    }

    private func hidePanel() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        panel.orderOut(nil)
    }

    private func resize(to height: CGFloat) {
        guard height > 0, abs(height - panel.frame.height) > 0.5 else { return }
        var frame = panel.frame
        frame.origin.y += frame.height - height
        frame.size = NSSize(width: PanelView.width, height: height)
        panel.setFrame(frame, display: true)
    }

    // MARK: Menus and settings

    private func statusMenu() -> NSMenu {
        let menu = NSMenu()
        for prompt in model.usablePrompts {
            let entry = NSMenuItem(title: prompt.label, action: #selector(choosePrompt), keyEquivalent: "")
            entry.representedObject = prompt.id
            entry.state = prompt.id == model.activePrompt.id ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Edit Prompts…", action: #selector(openPrompts), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit FixWhy", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        for entry in menu.items where entry.action != #selector(NSApplication.terminate) { entry.target = self }
        return menu
    }

    @objc private func choosePrompt(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { model.activeID = id }
    }

    @objc private func openPrompts() { model.openPrompts() }

    @objc private func openSettings() {
        model.settingsPage = .general
        showSettings()
    }

    private func showSettings() {
        model.clickedOutside()
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "FixWhy"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    /// A menu bar app shows no main menu, but ⌘C, ⌘V and ⌘A in text fields only work when one exists.
    private func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll), keyEquivalent: "a")
        edit.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        let main = NSMenu(), holder = NSMenuItem()
        holder.submenu = edit
        main.addItem(NSMenuItem())
        main.addItem(holder)
        return main
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
