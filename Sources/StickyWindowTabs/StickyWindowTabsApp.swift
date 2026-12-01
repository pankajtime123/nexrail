import AppKit
import SwiftUI

@main
struct StickyWindowTabsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(
                settings: AppSettings.shared,
                windowManager: WindowManager.shared
            )
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var barController: FloatingBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        _ = SpaceManager.shared
        _ = WindowManager.shared
        barController = FloatingBarController.shared

        setupStatusItem()
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "macwindow.on.rectangle",
                accessibilityDescription: "StickyWindowTabs"
            )
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        self.statusItem = item
        self.statusMenu = menu
        rebuildMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        guard let menu = statusMenu else { return }
        menu.removeAllItems()

        let isHidden = barController?.isManuallyHidden ?? false
        let toggleItem = NSMenuItem(
            title: isHidden ? "Show Floating Tab Bar" : "Hide Floating Tab Bar",
            action: #selector(toggleBar),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let compactItem = NSMenuItem(
            title: "Compact Mode",
            action: #selector(toggleCompactMode),
            keyEquivalent: ""
        )
        compactItem.target = self
        compactItem.state = AppSettings.shared.compactMode ? .on : .off
        menu.addItem(compactItem)

        let modeMenu = NSMenu()
        for mode in BarMode.allCases {
            let modeItem = NSMenuItem(
                title: mode.label,
                action: #selector(selectBarMode(_:)),
                keyEquivalent: ""
            )
            modeItem.target = self
            modeItem.representedObject = mode.rawValue
            modeItem.state = AppSettings.shared.barMode == mode ? .on : .off
            modeMenu.addItem(modeItem)
        }
        let modeParent = NSMenuItem(title: "Tab Bar Mode", action: nil, keyEquivalent: "")
        modeParent.submenu = modeMenu
        menu.addItem(modeParent)

        let refreshItem = NSMenuItem(
            title: "Refresh Tabs",
            action: #selector(refreshWindows),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        menu.addItem(refreshItem)

        if AppSettings.shared.hasCustomPosition {
            let resetPosItem = NSMenuItem(
                title: "Reset Bar Position",
                action: #selector(resetBarPosition),
                keyEquivalent: ""
            )
            resetPosItem.target = self
            menu.addItem(resetPosItem)
        }

        menu.addItem(.separator())

        if !WindowManager.shared.hasAccessibilityPermission {
            let accessItem = NSMenuItem(
                title: "Grant Accessibility Access...",
                action: #selector(requestAccess),
                keyEquivalent: ""
            )
            accessItem.target = self
            menu.addItem(accessItem)
            menu.addItem(.separator())
        }

        let prefsItem = NSMenuItem(
            title: "Preferences...",
            action: #selector(openPreferences),
            keyEquivalent: ","
        )
        prefsItem.target = self
        menu.addItem(prefsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit StickyWindowTabs",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func toggleBar() {
        barController?.toggleVisibility()
    }

    @objc private func toggleCompactMode() {
        AppSettings.shared.compactMode.toggle()
    }

    @objc private func selectBarMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = BarMode(rawValue: raw) {
            AppSettings.shared.barMode = mode
        }
    }

    @objc private func refreshWindows() {
        SpaceManager.shared.refresh()
        WindowManager.shared.refresh()
    }

    @objc private func resetBarPosition() {
        barController?.resetPosition()
    }

    @objc private func requestAccess() {
        WindowManager.shared.requestAccessibilityPermission()
    }

    @objc private func openPreferences() {
        SettingsWindowController.shared.show()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
