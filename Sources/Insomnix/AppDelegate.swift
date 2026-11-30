import AppKit
import IOKit.pwr_mgt
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let lock = LockController()
    private let updater = Updater()
    private var statusItem: NSStatusItem?
    private var sleepAssertion: IOPMAssertionID = 0
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let awakeItem = NSMenuItem(title: "Keep Mac Awake", action: #selector(toggleAwake), keyEquivalent: "")
    private let displayItem = NSMenuItem(title: "Keep Display On", action: #selector(toggleDisplay), keyEquivalent: "")
    private let agentsItem = NSMenuItem(title: "Agents on the Lock Screen", action: #selector(toggleAgents), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()

        // The lock can disable system shortcuts (Spotlight, Mission Control)
        // only if the app is trusted for Accessibility.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        awakeItem.target = self
        menu.addItem(awakeItem)
        displayItem.target = self
        menu.addItem(displayItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Lock Screen", action: #selector(lockScreen), keyEquivalent: "").target = self
        agentsItem.target = self
        menu.addItem(agentsItem)
        menu.addItem(.separator())
        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Check for Updates…", action: #selector(Updater.checkForUpdates), keyEquivalent: "").target = updater
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Insomnix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        applySleepSettings()

        updater.isLocked = { [lock] in lock.isLocked }
        lock.onUnlock = { [updater] in updater.screenDidUnlock() }
        updater.start()

        // Test aid: `Insomnix --unlock-after 10` locks at launch and unlocks by itself.
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--unlock-after"),
           let seconds = arguments.dropFirst(index + 1).first.flatMap(Double.init) {
            lock.lock()
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                lock.unlock()
            }
        }
    }

    /// Holds or releases the sleep block to match the settings.
    private func applySleepSettings() {
        statusItem?.button?.image = MenuBarIcon.image(isAwake: Settings.keepsAwake)
        if sleepAssertion != 0 {
            IOPMAssertionRelease(sleepAssertion)
            sleepAssertion = 0
        }
        guard Settings.keepsAwake else {
            NightShiftScene.awakeSince = nil
            return
        }
        // A display block also blocks idle system sleep, the screen saver, and
        // the idle lock that follows them. A system block lets the display sleep.
        let block = Settings.keepsDisplayOn ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep
        IOPMAssertionCreateWithName(
            block as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Insomnix keeps the Mac awake" as CFString,
            &sleepAssertion)
        if NightShiftScene.awakeSince == nil { NightShiftScene.awakeSince = Date() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        statusLine.title = Settings.keepsAwake ? "Your Mac stays awake" : "Your Mac can sleep"
        awakeItem.state = Settings.keepsAwake ? .on : .off
        displayItem.state = Settings.keepsAwake && Settings.keepsDisplayOn ? .on : .off
        displayItem.isEnabled = Settings.keepsAwake
        agentsItem.state = Settings.showsAgents ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc private func toggleAwake() {
        Settings.keepsAwake.toggle()
        applySleepSettings()
    }

    @objc private func toggleDisplay() {
        Settings.keepsDisplayOn.toggle()
        applySleepSettings()
    }

    @objc private func toggleAgents() {
        Settings.showsAgents.toggle()
    }

    /// The system keeps the login item. The menu only reads and changes it.
    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSSound.beep()
        }
    }

    @objc private func lockScreen() {
        lock.lock()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        lock.isLocked ? .terminateCancel : .terminateNow
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        lock.appDidBecomeActive()
    }

    func applicationDidResignActive(_ notification: Notification) {
        lock.appDidResignActive()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        lock.screensDidChange()
    }
}
