import AppKit
import OSLog
import SwiftUI

@main
struct CompBarApplication {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = CompBarDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
private final class CompBarDelegate: NSObject, NSApplicationDelegate {
    private let model = PrototypeModel()
    private var window: NSWindow?
    private var statusItem: NSStatusItem?
    private var recoveryShortcut: GlobalShortcut?

    func applicationDidFinishLaunching(_ notification: Notification) {
        recoveryShortcut = GlobalShortcut { [weak self] in self?.showRecoveryWindow() }
        model.recoveryShortcutAvailable = recoveryShortcut != nil
        Logger(subsystem: "io.github.thepigeonking.compbar", category: "Prototype")
            .notice("Started. Accessibility granted: \(MenuBarAccessibility.isTrusted). Recovery shortcut registered: \(self.model.recoveryShortcutAvailable)")
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Завершить CompBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appMenuItem = NSMenuItem()
        appMenuItem.submenu = appMenu
        let mainMenu = NSMenu()
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "CompBar"
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "rectangle.compress.vertical", accessibilityDescription: "CompBar")
            if button.image == nil { button.title = "▾" }
            button.toolTip = recoveryShortcut == nil ? "CompBar" : "CompBar (\(GlobalShortcut.displayName))"
            button.target = self
            button.action = #selector(handleStatusClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item

        let window = CompBarWindow(contentViewController: NSHostingController(rootView: PrototypeView(model: model)))
        window.title = "CompBar"
        window.styleMask = [.titled, .closable, .resizable]
        window.setContentSize(NSSize(width: 580, height: 480))
        window.contentMinSize = NSSize(width: 530, height: 380)
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        showWindow()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.checkAccess()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showRecoveryWindow()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        recoveryShortcut?.unregister()
        model.showAll()
    }

    @objc private func handleStatusClick(_ button: NSStatusBarButton) {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true) else {
            showWindow()
            return
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "Открыть CompBar", action: #selector(showWindow), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Показать всё", action: #selector(showAll), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Завершить CompBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q").target = NSApp
        let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom), in: button)
    }

    @objc private func showAll() {
        model.showAll()
    }

    private func showRecoveryWindow() {
        model.revealForRecovery()
        showWindow()
    }

    @objc private func showWindow() {
        NSApp.unhide(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.checkAccess()
        model.beginSearch(clear: true)
    }
}

@MainActor
private final class CompBarWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "q" {
            NSApp.terminate(self)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
