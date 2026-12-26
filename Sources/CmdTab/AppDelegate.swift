import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var switcherWindowController: SwitcherWindowController?
    private var settingsWindowController: SettingsWindowController?
    private var shortcutMonitor: GlobalShortcutMonitor?
    private var settings = AppSettings()

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureMenuBarItem()

        let controller = SwitcherWindowController()
        switcherWindowController = controller

        PermissionManager.shared.requestStartupPermissions()
        startShortcutMonitor()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    @objc private func openSettings() {
        let controller = settingsWindowController ?? SettingsWindowController()
        settingsWindowController = controller
        NSApp.activate()
        controller.showWindow(nil)
        // macOS may decline the activation request, which leaves the window behind
        // the active app's windows; order it to the top either way.
        controller.window?.orderFrontRegardless()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    private func configureMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = settings.displayString
        item.button?.toolTip = "CmdTab"

        let menu = NSMenu()
        let updatesItem = NSMenuItem(
            title: "Check for Updates…",
            action: #selector(UpdateController.checkForUpdates),
            keyEquivalent: ""
        )
        updatesItem.target = UpdateController.shared
        menu.addItem(updatesItem)
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit CmdTab", action: #selector(quit), keyEquivalent: "q"))

        item.menu = menu
        statusItem = item
    }

    private func startShortcutMonitor() {
        let monitor = GlobalShortcutMonitor(settings: settings)
        monitor.isSwitcherVisible = { [weak self] in
            self?.switcherWindowController?.window?.isVisible == true
        }
        monitor.shouldPassShortcutToSystem = { [weak self] in
            self?.switcherWindowController?.shouldPassShortcutsToSystem == true
        }
        monitor.onCommand = { [weak self] command in
            self?.switcherWindowController?.handle(command)
        }
        monitor.start()
        shortcutMonitor = monitor
        reportShortcutMonitorStatus()
    }

    private func reportShortcutMonitorStatus() {
        guard shortcutMonitor?.isRunning != true else { return }

        let alert = NSAlert()
        alert.messageText = "CmdTab cannot see global keystrokes"
        alert.informativeText = "Grant Accessibility permission to CmdTab, then quit and reopen it if macOS does not apply the permission immediately."
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Cancel")
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            PermissionManager.shared.openAccessibilitySettings()
        }
    }
}
