#if DIRECT
import AppKit
import Combine
import Sparkle

/// Updates for the direct download (the Mangle Direct target), through Sparkle. The App Store
/// build leaves this file out: the store does its own updating and rejects apps that don't.
///
/// The feed is `appcast.xml` on the latest GitHub release, which the Release workflow writes.
/// `Direct/Info.plist` has its address and the public key updates are checked against.
final class Updates: NSObject, ObservableObject {
    /// Made when the app finishes launching, which starts the daily checks.
    static let shared = Updates()

    private var controller: SPUStandardUpdaterController!

    /// Whether updates download and install on their own (on quit) rather than asking first.
    @Published var installsAutomatically = false {
        didSet { controller.updater.automaticallyDownloadsUpdates = installsAutomatically }
    }

    private override init() {
        super.init()
        // Not while hosting tests: Sparkle would start checking from inside the test run.
        controller = SPUStandardUpdaterController(
            startingUpdater: !AppDelegate.isHostingTests, updaterDelegate: nil, userDriverDelegate: self
        )
        installsAutomatically = controller.updater.automaticallyDownloadsUpdates
    }

    @objc func checkForUpdates(_ sender: Any?) {
        // Mangle has no Dock icon, so Sparkle's window would open behind the front app.
        NSApp.activate()
        controller.checkForUpdates(sender)
    }
}

extension Updates: @preconcurrency SPUStandardUserDriverDelegate {
    // A menu bar app has no Dock icon to badge, so Sparkle asks apps like it to say how they
    // show an update a scheduled check found. Mangle lets Sparkle show its window, in front.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if handleShowingUpdate { NSApp.activate() }
    }
}
#endif
