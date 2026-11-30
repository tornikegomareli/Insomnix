import AppKit
import Carbon.HIToolbox
import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import OpenDirectory
import SwiftUI

final class LockController {
    private(set) var isLocked = false
    var onUnlock: () -> Void = {}
    private let model = LockModel()
    private var windows: [NSWindow] = []
    private var previousApp: NSRunningApplication?
    private var hotKeyToken: UnsafeMutableRawPointer?
    private var touchIDContext: LAContext?
    private var focusTask: Task<Void, Never>?

    init() {
        model.submit = { [unowned self] in checkPassword() }
    }

    func lock() {
        guard !isLocked else { return }
        isLocked = true
        previousApp = NSWorkspace.shared.frontmostApplication
        model.password = ""
        model.touchIDView = nil
        model.isUnlocking = false
        // Kiosk mode: no Dock, menu bar, app switching, force quit, or logout.
        NSApp.presentationOptions = [
            .hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching,
            .disableForceQuit, .disableSessionTermination, .disableHideApplication,
        ]
        showWindows(animated: true)
        disableSystemHotKeys()
        startTouchID()
        // A system prompt can take focus and keep it, and the app that was
        // active before the lock gets it back when the prompt closes.
        focusTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(0.5))
                if isLocked, !NSApp.isActive { takeFocus() }
            }
        }
    }

    func unlock() {
        guard isLocked else { return }
        isLocked = false
        onUnlock()
        focusTask?.cancel()
        touchIDContext?.invalidate()
        touchIDContext = nil
        model.isUnlocking = true
        enableSystemHotKeys()
        NSApp.presentationOptions = []
        previousApp?.activate()
        let closing = windows
        windows = []
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            closing.forEach { $0.animator().alphaValue = 0 }
        } completionHandler: {
            MainActor.assumeIsolated {
                closing.forEach { $0.close() }
                // The password stays visible during the fade. Skip the cleanup
                // if the screen locked again in the meantime.
                guard !self.isLocked else { return }
                self.model.password = ""
                self.model.touchIDView = nil
            }
        }
    }

    // MARK: App events

    func appDidBecomeActive() {
        guard isLocked else { return }
        // The system drops the hot key mode each time the app deactivates.
        disableSystemHotKeys()
    }

    func appDidResignActive() {
        guard isLocked else { return }
        takeFocus()
    }

    func screensDidChange() {
        guard isLocked else { return }
        showWindows(animated: false)
    }

    // macOS refuses `activate()` from an app in the background. Only the
    // deprecated call takes focus without a user click.
    private func takeFocus() {
        NSApp.activate(ignoringOtherApps: true)
        windows.first?.makeKeyAndOrderFront(nil)
    }

    // MARK: Windows

    private func showWindows(animated: Bool) {
        windows.forEach { $0.close() }
        windows = NSScreen.screens.enumerated().map { index, screen in
            makeWindow(on: screen, isPrimary: index == 0)
        }
        for window in windows {
            window.alphaValue = animated ? 0 : 1
            window.orderFrontRegardless()
        }
        takeFocus()
        guard animated else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.45
            windows.forEach { $0.animator().alphaValue = 1 }
        }
    }

    private func makeWindow(on screen: NSScreen, isPrimary: Bool) -> NSWindow {
        let window = LockWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.acceptsKey = isPrimary
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.appearance = NSAppearance(named: .darkAqua)

        let blur = NSVisualEffectView()
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        window.contentView = blur

        let content = NSHostingView(rootView: LockView(model: model, showsControls: isPrimary))
        content.frame = blur.bounds
        content.autoresizingMask = [.width, .height]
        blur.addSubview(content)

        window.setFrame(screen.frame, display: true)
        return window
    }

    // MARK: System shortcuts

    private func disableSystemHotKeys() {
        enableSystemHotKeys()
        hotKeyToken = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
    }

    private func enableSystemHotKeys() {
        guard let token = hotKeyToken else { return }
        PopSymbolicHotKeyMode(token)
        hotKeyToken = nil
    }

    // MARK: Authentication

    private func checkPassword() {
        let password = model.password
        guard !password.isEmpty, !model.isVerifying else { return }
        model.isVerifying = true
        Task {
            let isCorrect = await verifyLoginPassword(password)
            model.isVerifying = false
            if isCorrect {
                unlock()
            } else {
                model.password = ""
                model.failedAttempts += 1
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }
    }

    private func startTouchID() {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return }
        touchIDContext = context
        // Pairing the view with the context shows Touch ID inside the lock
        // screen. The standard alert would open below the shielding window.
        model.touchIDView = LAAuthenticationView(context: context, controlSize: .small)
        let id = ObjectIdentifier(context)
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "unlock the screen") { @Sendable success, error in
            let code = (error as? LAError)?.code
            Task { @MainActor in
                self.touchIDFinished(id: id, success: success, code: code)
            }
        }
    }

    private func touchIDFinished(id: ObjectIdentifier, success: Bool, code: LAError.Code?) {
        guard isLocked, let context = touchIDContext, ObjectIdentifier(context) == id else { return }
        if success {
            unlock()
            return
        }
        touchIDContext = nil
        model.touchIDView = nil
        switch code {
        case .authenticationFailed, .systemCancel, .userCancel:
            Task {
                try? await Task.sleep(for: .seconds(1))
                if isLocked, touchIDContext == nil { startTouchID() }
            }
        default:
            break  // Touch ID is locked out or unavailable. The password still works.
        }
    }
}

private final class LockWindow: NSWindow {
    var acceptsKey = false
    override var canBecomeKey: Bool { acceptsKey }
    override var canBecomeMain: Bool { acceptsKey }
}

@concurrent
private func verifyLoginPassword(_ password: String) async -> Bool {
    do {
        let node = try ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeAuthentication))
        let record = try node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
        try record.verifyPassword(password)
        return true
    } catch {
        return false
    }
}
