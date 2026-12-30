import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let engine = Engine()
    private let updates = Updates()
    private var statusItem: NSStatusItem?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(
            systemSymbolName: "rectangle.and.hand.point.up.left.fill", accessibilityDescription: "EdgePad")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        engine.start()
        if !engine.trusted || !UserDefaults.standard.bool(forKey: "hasOpened") { showSettings() }
        UserDefaults.standard.set(true, forKey: "hasOpened")
    }

    func applicationWillTerminate(_: Notification) { engine.stop() }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        showSettings()
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, key: String = "", on: Bool = false) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            item.state = on ? .on : .off
            menu.addItem(item)
        }
        add("Trackpad zones", #selector(toggle), on: engine.config.enabled)
        if !engine.trusted { add("Allow in Accessibility…", #selector(allow)) }
        menu.addItem(.separator())
        if let version = updates?.available { add("Update to EdgePad \(version)…", #selector(update)) }
        add("Settings…", #selector(showSettings), key: ",")
        add("Quit EdgePad", #selector(quit), key: "q")
    }

    @objc private func toggle() { engine.config.enabled.toggle() }
    @objc private func allow() { engine.askForPermission() }
    @objc private func update() { updates?.check() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func showSettings() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(engine: engine, updates: updates))
            host.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: host)
            window.title = "EdgePad"
            window.collectionBehavior = .moveToActiveSpace
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(host.view.fittingSize) // sized first, or it centres off screen
            window.center()
            self.window = window
        }
        engine.shareFingers(true)
        // macOS can refuse a plain activate() from a menu bar app, which leaves the window behind others.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_: Notification) { engine.shareFingers(false) }
}

if CommandLine.arguments.contains("--selftest") {
    SelfTest.run()
} else if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > index + 1 {
    SelfTest.snapshot(to: CommandLine.arguments[index + 1])
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
