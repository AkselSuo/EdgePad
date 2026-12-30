import AppKit
import Sparkle

/// Finds and installs new versions from GitHub. Only downloaded copies have it: a copy built from
/// source has no address to check, because an update would replace it with someone else's build.
final class Updates: NSObject, ObservableObject {
    /// The newer version that is waiting, if any.
    @Published private(set) var available: String?
    @Published var checksAutomatically = false {
        didSet {
            guard checksAutomatically != controller.updater.automaticallyChecksForUpdates else { return }
            controller.updater.automaticallyChecksForUpdates = checksAutomatically
        }
    }

    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)

    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"

    init?(bundle: Bundle = .main) {
        guard bundle.infoDictionary?["SUFeedURL"] != nil else { return nil }
        super.init()
        controller.startUpdater()
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
    }

    /// Shows what is new and an Install button, or says that this is the latest version.
    func check() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }
}

extension Updates: SPUUpdaterDelegate {
    func updater(_: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { available = item.displayVersionString }
    func updaterDidNotFindUpdate(_: SPUUpdater, error _: any Error) { available = nil }
    func updater(
        _: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate _: SUAppcastItem, state _: SPUUserUpdateState
    ) {
        if choice == .skip { available = nil }
    }
}

/// A new version found in the background waits in the menu and the settings instead of opening a window.
extension Updates: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }
    func standardUserDriverShouldHandleShowingScheduledUpdate(_: SUAppcastItem, andInImmediateFocus _: Bool) -> Bool {
        false
    }
}
