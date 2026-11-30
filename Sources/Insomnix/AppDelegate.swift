import AppKit
import IOKit.pwr_mgt

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let lock = LockController()
    private var statusItem: NSStatusItem?
    private var sleepAssertion: IOPMAssertionID = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = NightShiftScene.awakeSince  // The lock screen shows the time since launch.
        // Blocks idle display sleep, which also blocks idle system sleep,
        // the screen saver, and the idle lock that follows them.
        IOPMAssertionCreateWithName(
            kIOPMAssertPreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Insomnix keeps the Mac awake" as CFString,
            &sleepAssertion)

        // The lock can disable system shortcuts (Spotlight, Mission Control)
        // only if the app is trusted for Accessibility.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: "Insomnix")
        let menu = NSMenu()
        menu.addItem(withTitle: "Lock Screen", action: #selector(lockScreen), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Insomnix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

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
