import AppKit
import Sparkle

/// Checks for updates with Sparkle. An update never starts and never
/// relaunches the app while the screen is locked: a relaunch would open the lock.
final class Updater: NSObject, SPUUpdaterDelegate {
    /// True while the lock screen is up.
    var isLocked: () -> Bool = { false }
    private var controller: SPUStandardUpdaterController?
    private var postponedInstall: (() -> Void)?

    private enum Refusal: LocalizedError {
        case locked

        var errorDescription: String? { "The screen is locked." }
    }

    func start() {
        // A bare binary, as in a development run, has no update feed.
        guard controller == nil, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
    }

    @objc func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// The lock calls this when it opens. An install that waited runs now.
    func screenDidUnlock() {
        postponedInstall?()
        postponedInstall = nil
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        if isLocked() { throw Refusal.locked }
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard isLocked() else { return false }
        postponedInstall = installHandler
        return true
    }
}
